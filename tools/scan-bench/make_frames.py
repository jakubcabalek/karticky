#!/usr/bin/env python3
"""Syntetické snímky živé kamery pro ScanBench.

Stáhne náhodné tisky známých karet ze Scryfallu (en, it, de; starší i nové) a z každého udělá pět snímků
4K na výšku, jak je vidí kamera: karta v rámečku, trochu nakloněná, v obalu, na dřevě nebo tmavé podložce,
s odleskem, šerem, rozmazáním a šumem. Vedle uloží všechny tisky těch karet (cards.json) a pravdu (truth.json).

    python3 tools/scan-bench/make_frames.py --out ~/karticky-scan-bench --cards 120 --seed 1
(potřebuje Pillow a numpy)
"""
import argparse
import io
import json
import multiprocessing
import os
import random
import time
import urllib.error
import urllib.parse
import urllib.request

import numpy
from PIL import Image, ImageChops, ImageDraw, ImageEnhance, ImageFilter

NAMES = """Lightning Bolt|Sol Ring|Llanowar Elves|Counterspell|Swords to Plowshares|Dark Ritual|Giant Growth|Serra Angel
Shivan Dragon|Birds of Paradise|Wrath of God|Path to Exile|Cultivate|Rampant Growth|Command Tower|Arcane Signet|Lightning Greaves
Swiftfoot Boots|Solemn Simulacrum|Eternal Witness|Mulldrifter|Gray Merchant of Asphodel|Beast Within|Chaos Warp|Cyclonic Rift
Rhystic Study|Smothering Tithe|Fact or Fiction|Brainstorm|Ponder|Duress|Terror|Doom Blade|Go for the Throat|Naturalize|Disenchant
Pacifism|Rancor|Fireball|Shock|Negate|Divination|Elvish Mystic|Farseek|Kodama's Reach|Harmonize|Baneslayer Angel|Snapcaster Mage
Thragtusk|Siege Rhino|Tarmogoyf|Goblin Guide|Young Pyromancer|Liliana Vess|Jace Beleren|Chandra, Torch of Defiance|Garruk Wildspeaker
Atraxa, Praetors' Voice|Edgar Markov|Muldrotha, the Gravetide|Krenko, Mob Boss|Ghalta, Primal Hunger|Questing Beast|Delver of Secrets
Fire // Ice|Bonecrusher Giant|Murderous Rider|Fabled Passage|Evolving Wilds|Terramorphic Expanse|Steam Vents|Blood Crypt|Reliquary Tower
Bojuka Bog|Rogue's Passage|Forest|Island|Swamp|Deadly Dispute|Infernal Grasp|Consider|Play with Fire|Cut Down|Get Lost|No More Lies
Monstrous Rage|Slickshot Show-Off|Novice Inspector|Up the Beanstalk|Faerie Mastermind|Sheoldred, the Apocalypse|Orcish Bowmasters
The One Ring|Delighted Halfling|Roaming Throne|Esper Sentinel|Ragavan, Nimble Pilferer|Fury|Solitude|Grief|Bitterblossom"""
NAMES = [name for line in NAMES.splitlines() for name in line.split("|")]
WIDTH, HEIGHT = 2160, 3840


def fetch(url, accept="application/json"):
    for attempt in range(6):
        # Hledání snese Scryfall nejvýš dvakrát za vteřinu.
        time.sleep(0.6 if "/cards/search" in url else 0.12)
        try:
            request = urllib.request.Request(url, headers={"User-Agent": "KartickyScanBench/1.0", "Accept": accept})
            with urllib.request.urlopen(request, timeout=60) as response:
                return response.read()
        except urllib.error.HTTPError as error:
            if error.code != 429 or attempt == 5:
                raise
            time.sleep(max(35, int(error.headers.get("Retry-After") or 0)))


def printings(cache, name):
    """Všechny papírové tisky karty ve všech jazycích (nejnovější první, jak je dostane aplikace)."""
    path = os.path.join(cache, name.replace("/", "_") + ".json")
    if not os.path.exists(path):
        query = urllib.parse.urlencode({
            "q": f'!"{name}" lang:any', "unique": "prints", "include_multilingual": "true", "order": "released", "dir": "desc"})
        url, cards = f"https://api.scryfall.com/cards/search?{query}", []
        # Základních zemí jsou tisíce; na zkoušku stačí první stránky.
        while url and len(cards) < 1000:
            page = json.loads(fetch(url))
            cards += page["data"]
            url = page.get("next_page") if page.get("has_more") else None
        with open(path, "w") as handle:
            json.dump(cards, handle)
    with open(path) as handle:
        return json.load(handle)


def picture(cache, card):
    path = os.path.join(cache, card["id"] + ".png")
    if not os.path.exists(path):
        images = card.get("image_uris") or card["card_faces"][0]["image_uris"]
        data = fetch(images["png"], "image/*")
        with open(path, "wb") as handle:
            handle.write(data)
    return path


def background(rng):
    kind = rng.choice(["dřevo", "tmavá podložka", "světlý stůl"])
    base = {"dřevo": (120, 80, 45), "tmavá podložka": (22, 24, 30), "světlý stůl": (205, 200, 190)}[kind]
    small = Image.new("RGB", (WIDTH // 4, HEIGHT // 4), base)
    draw = ImageDraw.Draw(small)
    if kind == "dřevo":
        for y in range(0, HEIGHT // 4, 5):
            shade = rng.randint(-18, 18)
            draw.line([(0, y), (WIDTH // 4, y + rng.randint(-8, 8))], fill=tuple(c + shade for c in base), width=5)
    return small.resize((WIDTH, HEIGHT), Image.BILINEAR), kind


def frame(card, back, rng, look):
    """Jeden snímek: karta kolem středu, zešikmená, s vadami podle `look`."""
    card_h = int(HEIGHT * 0.45 * rng.uniform(0.94, 1.04))
    card_w = int(card_h * card.size[0] / card.size[1])
    angle = numpy.radians(look["angle"] + rng.uniform(-1.5, 1.5))
    cx, cy = WIDTH / 2 + rng.uniform(-60, 60), HEIGHT * 0.45 + rng.uniform(-60, 60)
    squeeze = look["tilt"] + rng.uniform(-0.01, 0.01)
    corners = []
    for sx, sy in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
        x, y = sx * card_w / 2 * (1 + squeeze * sy), sy * card_h / 2
        corners.append((cx + x * numpy.cos(angle) - y * numpy.sin(angle), cy + x * numpy.sin(angle) + y * numpy.cos(angle)))
    w, h = card.size
    rows, values = [], []
    for (x, y), (u, v) in zip(corners, ((0, 0), (w, 0), (w, h), (0, h))):
        rows += [[x, y, 1, 0, 0, 0, -u * x, -u * y], [0, 0, 0, x, y, 1, -v * x, -v * y]]
        values += [u, v]
    coefficients = numpy.linalg.solve(numpy.array(rows, float), numpy.array(values, float))
    warped = card.transform((WIDTH, HEIGHT), Image.PERSPECTIVE, list(coefficients), Image.BICUBIC)
    image = back.copy()
    image.paste(warped, (0, 0), warped)
    if look["glare"]:
        spot = Image.new("L", (WIDTH // 8, HEIGHT // 8), 0)
        x = (look["glare"][0] + rng.uniform(-0.04, 0.04)) * WIDTH / 8
        y = (look["glare"][1] + rng.uniform(-0.04, 0.04)) * HEIGHT / 8
        ImageDraw.Draw(spot).ellipse([x - 40, y - 16, x + 40, y + 16], fill=200)
        spot = spot.filter(ImageFilter.GaussianBlur(12)).resize((WIDTH, HEIGHT), Image.BILINEAR)
        image.paste((255, 255, 245), (0, 0), spot)
    if look["dim"]:
        image = ImageEnhance.Brightness(image).enhance(look["dim"])
    # Ostření a pohyb ruky se snímek od snímku liší.
    image = image.filter(ImageFilter.GaussianBlur(rng.uniform(*look["blur"])))
    noise = Image.effect_noise((WIDTH // 2, HEIGHT // 2), 14).resize((WIDTH, HEIGHT)).convert("RGB")
    return ImageChops.add(image, noise, 1, -128)


def make(job):
    number, path, out, seed = job
    rng = random.Random(seed)
    card = Image.open(path).convert("RGBA")
    back, kind = background(rng)
    tags = [kind]
    if rng.random() < 0.4:
        tags.append("obal")
        pad = 16
        sleeve = Image.new("RGBA", (card.size[0] + 2 * pad, card.size[1] + 2 * pad), rng.choice([(15, 15, 15), (110, 15, 15), (20, 45, 110)]) + (255,))
        sleeve.alpha_composite(card, (pad, pad))
        card = sleeve
    look = {"angle": rng.uniform(-5, 5), "tilt": rng.uniform(-0.05, 0.05), "glare": None, "dim": None, "blur": (0.8, 2.5)}
    if rng.random() < 0.3:
        look["glare"] = (rng.uniform(0.3, 0.7), rng.uniform(0.25, 0.65))
        tags.append("odlesk")
    if rng.random() < 0.3:
        look["dim"] = rng.uniform(0.35, 0.6)
        tags.append("šero")
    if rng.random() < 0.3:
        look["blur"] = (2.5, 5)
        tags.append("neostré")
    files = []
    for step in range(6):
        name = f"frames/{number:03d}-{step}.jpg"
        frame(card, back, rng, look).save(os.path.join(out, name), quality=88)
        files.append(name)
    return files, tags


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", default="~/karticky-scan-bench")
    parser.add_argument("--cards", type=int, default=120)
    parser.add_argument("--seed", type=int, default=1)
    args = parser.parse_args()
    out = os.path.expanduser(args.out)
    cache = os.path.join(out, "cache")
    for folder in (cache, os.path.join(out, "frames")):
        os.makedirs(folder, exist_ok=True)
    rng = random.Random(args.seed)
    everything, chosen = {}, []
    names = NAMES * (args.cards // len(NAMES) + 1)
    for name in names[: args.cards]:
        cards = [card for card in printings(cache, name) if "paper" in card["games"] and card["name"].split(" // ")[0] in name]
        everything.update({card["id"]: card for card in cards})
        # Jakub má hodně italských a německých karet.
        lang = rng.choice(["en", "en", "it", "de"])
        real = [card for card in cards if card["image_status"] in ("highres_scan", "lowres") and card["lang"] in ("en", "it", "de")
                and not card.get("oversized") and card["layout"] != "art_series"]
        if real:
            chosen.append(rng.choice([card for card in real if card["lang"] == lang] or real))
    jobs = [(number, picture(cache, card), out, args.seed * 1000 + number) for number, card in enumerate(chosen)]
    truth = []
    with multiprocessing.Pool(max(1, (os.cpu_count() or 2) - 2)) as pool:
        for card, (files, tags) in zip(chosen, pool.imap(make, jobs)):
            year = int(card["released_at"][:4])
            age = "do 2014" if year < 2015 else "2015–2022" if year < 2023 else "od 2023"
            truth.append({"id": card["id"], "frames": files, "tags": tags + [age, "jazyk " + card["lang"]]})
    with open(os.path.join(out, "cards.json"), "w") as handle:
        json.dump(list(everything.values()), handle)
    with open(os.path.join(out, "truth.json"), "w") as handle:
        json.dump(truth, handle, ensure_ascii=False, indent=1)
    print(f"{len(truth)} karet, {sum(len(item['frames']) for item in truth)} snímků v {out}")


if __name__ == "__main__":
    main()
