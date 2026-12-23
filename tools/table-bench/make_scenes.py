#!/usr/bin/env python3
"""Syntetické fotky stolu pro měření rozpoznání v „Spočítat boj“.

Stáhne obrázky skutečných karet ze Scryfallu (jednou, do cache) a poskládá z nich scény, jaké
vzniknou u stolu: moje karty dole, soupeřovy naproti vzhůru nohama, tapnuté na šířku, aury
zastrčené pod bytostí, karty v obalech, fotka šikmo, odlesk, šum a rozmazání. Ke každé scéně
zapíše pravdu (JSON): jméno, strana, tapnutí a střed karty v souřadnicích Vision (0–1, y nahoru).

Použití (na Macu, potřebuje Pillow):
    python3 tools/table-bench/make_scenes.py --out ~/karticky-table-bench --scenes 40 --seed 1
"""

import argparse
import io
import json
import math
import os
import random
import time
import urllib.parse
import urllib.request

from PIL import Image, ImageDraw, ImageFilter, ImageEnhance

# Bytosti s různými rámečky (staré, moderní, borderless, showcase), aury a vybavení, pár zemí.
CREATURES = [
    "Grizzly Bears", "Serra Angel", "Llanowar Elves", "Shivan Dragon", "Giant Spider", "Wall of Omens",
    "Baneslayer Angel", "Tarmogoyf", "Goblin Guide", "Snapcaster Mage", "Thragtusk", "Solemn Simulacrum",
    "Sakura-Tribe Elder", "Birds of Paradise", "Craterhoof Behemoth", "Ghalta, Primal Hunger",
    "Elvish Mystic", "Savannah Lions", "Typhoid Rats", "Vampire Nighthawk", "Colossal Dreadmaw",
    "Ravenous Chupacabra", "Mulldrifter", "Eternal Witness", "Wood Elves", "Acidic Slime",
    "Siege Rhino", "Gilded Goose", "Questing Beast", "Old Gnawbone",
]
ATTACHMENTS = ["Rancor", "Pacifism", "Swiftfoot Boots", "Lightning Greaves", "Bonesplitter", "Ethereal Armor"]
LANDS = ["Forest", "Plains", "Island", "Swamp", "Mountain"]
# Cizojazyčné tisky (Jakub má italské a německé karty).
FOREIGN = [("Grizzly Bears", "it"), ("Serra Angel", "de"), ("Llanowar Elves", "it"), ("Giant Spider", "de")]

CARD_W, CARD_H = 488, 680  # obrázek „normal“ ze Scryfallu


def fetch(url, accept="application/json"):
    request = urllib.request.Request(url, headers={"User-Agent": "KartickyTableBench/1.0", "Accept": accept})
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read()


def card_image(cache, name, lang=None):
    """Obrázek karty (cache na disku). Mezi dotazy 100 ms, jak chce Scryfall."""
    key = f"{name}-{lang or 'en'}".replace("/", "_").replace(" ", "_").replace(",", "")
    path = os.path.join(cache, key + ".jpg")
    if not os.path.exists(path):
        if lang:
            query = urllib.parse.quote(f'!"{name}" lang:{lang}')
            data = json.loads(fetch(f"https://api.scryfall.com/cards/search?q={query}&include_multilingual=true"))
            card = data["data"][0]
        else:
            card = json.loads(fetch("https://api.scryfall.com/cards/named?exact=" + urllib.parse.quote(name)))
        time.sleep(0.1)
        with open(path[:-4] + ".json", "w") as handle:
            json.dump({"printed": card.get("printed_name") or card["name"]}, handle, ensure_ascii=False)
        uris = card.get("image_uris") or card["card_faces"][0]["image_uris"]
        with open(path, "wb") as handle:
            handle.write(fetch(uris["normal"], accept="image/*"))
        time.sleep(0.1)
    return Image.open(path).convert("RGBA").resize((CARD_W, CARD_H))


def fake_image(name, lang=None):
    """Zástupná karta bez sítě (jen na vyzkoušení skriptu): rámeček a jméno."""
    card = Image.new("RGBA", (CARD_W, CARD_H), (15, 15, 15, 255))
    draw = ImageDraw.Draw(card)
    draw.rectangle([22, 22, CARD_W - 22, CARD_H - 22], fill=(200, 180, 140, 255))
    draw.rectangle([40, 40, CARD_W - 40, 90], fill=(230, 220, 200, 255))
    draw.text((50, 55), name, fill=(0, 0, 0, 255))
    draw.rectangle([40, 100, CARD_W - 40, 380], fill=(90, 120, 160, 255))
    return card


def printed_name(cache, name, lang=None):
    """Vytištěné jméno (u cizích tisků přeložené), uložené vedle obrázku v cache."""
    key = f"{name}-{lang or 'en'}".replace("/", "_").replace(" ", "_").replace(",", "")
    path = os.path.join(cache, key + ".json")
    if os.path.exists(path):
        with open(path) as handle:
            return json.load(handle)["printed"]
    return name


def rounded(card, radius=22):
    mask = Image.new("L", card.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle([0, 0, card.size[0] - 1, card.size[1] - 1], radius, fill=255)
    card.putalpha(mask)
    return card


def sleeve(card, rng):
    """Obal: barevný okraj a lesklá fólie přes kartu."""
    color = rng.choice([(20, 20, 20), (120, 10, 10), (10, 40, 110), (230, 230, 230), (40, 90, 40)])
    pad = 14
    sleeved = Image.new("RGBA", (card.size[0] + 2 * pad, card.size[1] + 2 * pad), color + (255,))
    sleeved.alpha_composite(card, (pad, pad))
    gloss = Image.new("RGBA", sleeved.size, (255, 255, 255, 0))
    ImageDraw.Draw(gloss).polygon(
        [(0, sleeved.size[1] * 0.3), (sleeved.size[0], 0), (sleeved.size[0], sleeved.size[1] * 0.15), (0, sleeved.size[1] * 0.45)],
        fill=(255, 255, 255, 40),
    )
    sleeved.alpha_composite(gloss)
    return rounded(sleeved, 26)


def background(size, rng):
    kind = rng.choice(["wood", "mat", "cloth"])
    base = {"wood": (120, 80, 45), "mat": (25, 30, 45), "cloth": (30, 70, 40)}[kind]
    image = Image.new("RGB", size, base)
    draw = ImageDraw.Draw(image)
    if kind == "wood":
        for y in range(0, size[1], 6):
            shade = rng.randint(-18, 18)
            draw.line([(0, y), (size[0], y + rng.randint(-20, 20))], fill=tuple(max(0, min(255, c + shade)) for c in base), width=6)
    elif kind == "mat":
        for _ in range(40):
            x, y, r = rng.randint(0, size[0]), rng.randint(0, size[1]), rng.randint(100, 600)
            draw.ellipse([x - r, y - r, x + r, y + r], outline=(60, 70, 110), width=3)
    noise = Image.effect_noise(size, 18).convert("RGB")
    return Image.blend(image, noise, 0.08), kind


def place(canvas, card, center, angle):
    rotated = card.rotate(angle, expand=True, resample=Image.BICUBIC)
    canvas.alpha_composite(rotated, (int(center[0] - rotated.size[0] / 2), int(center[1] - rotated.size[1] / 2)))


def perspective(image, tilt, rng):
    """Fotka šikmo: horní okraj užší (pohled od mé strany stolu). Vrátí obrázek a funkci bodů."""
    w, h = image.size
    inset = tilt * w
    # Cílový lichoběžník → zdrojový obdélník (Pillow chce koeficienty zpětného zobrazení).
    dst = [(inset, 0), (w - inset, 0), (w, h), (0, h)]
    src = [(0, 0), (w, 0), (w, h), (0, h)]
    coeffs = _perspective_coeffs(dst, src)
    forward = _perspective_coeffs(src, dst)
    warped = image.transform((w, h), Image.PERSPECTIVE, coeffs, Image.BICUBIC)

    def project(point):
        a, b, c, d, e, f, g, hh = forward
        x, y = point
        den = g * x + hh * y + 1
        return ((a * x + b * y + c) / den, (d * x + e * y + f) / den)

    return warped, project


def _perspective_coeffs(target, source):
    import numpy

    matrix = []
    for (x, y), (u, v) in zip(target, source):
        matrix.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        matrix.append([0, 0, 0, x, y, 1, -v * x, -v * y])
    a = numpy.array(matrix, dtype=float)
    b = numpy.array(source, dtype=float).reshape(8)
    return list(numpy.linalg.solve(a, b))


def scene(index, cache, rng, out):
    width, height = 4032, 3024
    canvas_rgb, kind = background((width, height), rng)
    canvas = canvas_rgb.convert("RGBA")
    scale = rng.uniform(0.55, 0.8)  # velikost karty na fotce
    cw, ch = int(CARD_W * scale), int(CARD_H * scale)
    tags = {kind}
    sleeved = rng.random() < 0.4
    if sleeved:
        tags.add("obaly")
    truth = []

    def make(name, lang=None):
        card = rounded(card_image(cache, name, lang))
        if sleeved:
            card = sleeve(card, rng)
        return card.resize((int(card.size[0] * scale), int(card.size[1] * scale)), Image.LANCZOS)

    for seat in (0, 1):
        count = rng.randint(2, 5)
        names = rng.sample(CREATURES, count)
        if rng.random() < 0.3:
            foreign = rng.choice(FOREIGN)
            names[0] = foreign
            tags.add("cizí jazyk")
        row_y = height * (0.72 if seat == 0 else 0.28)
        spacing = width / (count + 1)
        if rng.random() < 0.5 and seat == 1:
            lands = rng.sample(LANDS, 2)
        else:
            lands = []
        for slot, entry in enumerate(names):
            name, lang = entry if isinstance(entry, tuple) else (entry, None)
            tapped = rng.random() < 0.3
            if tapped:
                tags.add("tapnuté")
            angle = (180 if seat == 1 else 0) + (90 if tapped else 0) + rng.uniform(-6, 6)
            center = (spacing * (slot + 1) + rng.uniform(-40, 40), row_y + rng.uniform(-60, 60))
            attached = None
            if rng.random() < 0.25:
                # Aura nebo vybavení zastrčené pod bytostí, vykukuje horní část.
                aura = rng.choice(ATTACHMENTS)
                offset = -0.28 * ch if seat == 0 else 0.28 * ch
                aura_center = (center[0], center[1] + offset)
                place(canvas, make(aura), aura_center, angle - (90 if tapped else 0))
                attached = aura
                truth.append({"name": aura, "seat": seat, "tapped": False, "center": aura_center, "under": name})
                tags.add("aury")
            place(canvas, make(name, lang), center, angle)
            truth.append({"name": name, "printed": printed_name(cache, name, lang), "lang": lang or "en", "seat": seat, "tapped": tapped, "center": center, "aura": attached})
        for slot, land in enumerate(lands):
            center = (width * (0.15 + 0.12 * slot), height * 0.08)
            place(canvas, make(land), center, 180 + rng.uniform(-5, 5))
            truth.append({"name": land, "seat": seat, "tapped": False, "center": center, "land": True})
            tags.add("země")

    image = canvas.convert("RGB")
    project = lambda point: point
    if rng.random() < 0.5:
        tilt = rng.uniform(0.05, 0.18)
        image, project = perspective(image, tilt, rng)
        tags.add("šikmo")
    if rng.random() < 0.4:
        # Odlesk lampy.
        glare = Image.new("L", image.size, 0)
        x, y = rng.randint(0, width), rng.randint(0, height)
        r = rng.randint(250, 600)
        ImageDraw.Draw(glare).ellipse([x - r, y - r // 2, x + r, y + r // 2], fill=170)
        glare = glare.filter(ImageFilter.GaussianBlur(120))
        image = Image.composite(Image.new("RGB", image.size, (255, 255, 240)), image, glare)
        tags.add("odlesk")
    if rng.random() < 0.4:
        image = ImageEnhance.Brightness(image).enhance(rng.uniform(0.45, 0.7))
        tags.add("šero")
    if rng.random() < 0.3:
        image = image.filter(ImageFilter.GaussianBlur(rng.uniform(1.5, 3)))
        tags.add("rozmazané")

    for card in truth:
        x, y = project(card["center"])
        # Vision: 0–1, počátek vlevo dole.
        card["vision"] = [x / width, 1 - y / height]
        del card["center"]
    name = f"scene-{index:03d}"
    image.save(os.path.join(out, name + ".jpg"), quality=85)
    with open(os.path.join(out, name + ".json"), "w") as handle:
        json.dump({"cards": truth, "tags": sorted(tags), "cardShortSide": cw / width}, handle, ensure_ascii=False, indent=1)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default=os.path.expanduser("~/karticky-table-bench"))
    parser.add_argument("--scenes", type=int, default=40)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("--fake", action="store_true", help="zástupné karty bez Scryfallu")
    args = parser.parse_args()
    if args.fake:
        global card_image
        card_image = lambda cache, name, lang=None: fake_image(name, lang)
    cache = os.path.join(args.out, "cards")
    scenes = os.path.join(args.out, "scenes")
    os.makedirs(cache, exist_ok=True)
    os.makedirs(scenes, exist_ok=True)
    rng = random.Random(args.seed)
    for index in range(args.scenes):
        scene(index, cache, rng, scenes)
        print(f"scéna {index + 1}/{args.scenes}", flush=True)


if __name__ == "__main__":
    main()
