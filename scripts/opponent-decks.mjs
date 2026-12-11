#!/usr/bin/env node
// Soupeři pro simulaci her z MTGJSON (https://mtgjson.com, decklisty a texty karet):
//   OpponentDecks.json  oficiální Commander precony,
//   DuelDecks.json      oficiální turnajové balíčky na 60 karet (Challenger Decky pro Standard a Pioneer,
//                       Modern Event Deck) pro souboje ve Standardu, Pioneeru a Modernu.
// Oba jsou zhuštěné JSONy přibalené do KartickyCore, takže simulace běží v telefonu bez sítě a bez serveru.
//
//   node scripts/opponent-decks.mjs                 stáhne a přepíše OpponentDecks.json
//   node scripts/opponent-decks.mjs --since 2022    jen balíčky vydané od daného roku (výchozí 2020)
//
// Tvar výstupu (krátké klíče kvůli velikosti):
//   cards: [{ n jméno, m náklad, t typ, o text, p síla, h odolnost, l loajalita, k schopnosti, i identita, v cmc,
//             y layout vícestranné karty, b druhá strana { n, t, m, o, p, h, l } }]
//   decks: [{ id, name, set, released, commander: [index karty], main: [[index karty, počet]], format? }]
// Spouští se ručně, když vyjdou nové precony (pár dotazů, 150 ms mezi nimi).

import { mkdirSync, writeFileSync } from 'node:fs';
import { gunzipSync } from 'node:zlib';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const RESOURCES = resolve(ROOT, 'swift/KartickyCore/Sources/KartickyCore/Resources');
const OUT = resolve(RESOURCES, 'OpponentDecks.json');
const DUEL_OUT = resolve(RESOURCES, 'DuelDecks.json');
/** Typ balíčku v MTGJSON → formát, ve kterém se hrál. */
const DUEL_TYPES = { 'Challenger Deck': 'standard', 'Pioneer Challenger Deck': 'pioneer', 'Modern Event Deck': 'modern' };
const API = 'https://mtgjson.com/api/v5';
const args = process.argv.slice(2);
const sinceIndex = args.indexOf('--since');
const since = `${sinceIndex >= 0 ? args[sinceIndex + 1] : '2020'}-01-01`;
const today = new Date().toISOString().slice(0, 10);

const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

async function get(path) {
  for (let attempt = 1; ; attempt += 1) {
    try {
      const response = await fetch(`${API}/${path}`, { headers: { 'User-Agent': 'Karticky/1.0 (opponent decks)' } });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      return await response.json();
    } catch (error) {
      if (attempt >= 4) throw new Error(`${path}: ${error.message}`);
      await sleep(1000 * attempt);
    }
  }
}

/**
 * Decklisty MTGJSON mají jen stranu a (jméno „A // B“, druhá strana jen jako `otherFaceIds`). Druhou stranu
 * doplní AtomicCards (jednou stažené, klíč je celé jméno, strany podle `side`).
 */
let atomic;
async function addBacks(records) {
  const missing = records.filter((record) => record.n.includes(' // ') && !record.b);
  if (missing.length === 0) return;
  if (!atomic) {
    const response = await fetch(`${API}/AtomicCards.json.gz`, { headers: { 'User-Agent': 'Karticky/1.0 (opponent decks)' } });
    if (!response.ok) throw new Error(`AtomicCards.json.gz: HTTP ${response.status}`);
    atomic = JSON.parse(gunzipSync(Buffer.from(await response.arrayBuffer())).toString('utf8')).data;
  }
  let filled = 0;
  for (const record of missing) {
    const back = (atomic[record.n] ?? []).find((card) => card.side === 'b');
    if (!back) continue;
    record.b = face(back);
    filled += 1;
  }
  console.log(`Druhé strany: ${filled} z ${missing.length}`);
}

/** Druhá strana karty (MTGJSON side b): jméno strany, typ, cena, text, síla, odolnost, věrnost. */
function face(card) {
  const record = { n: card.faceName ?? card.name, t: card.type ?? '' };
  if (card.manaCost) record.m = card.manaCost;
  if (card.text) record.o = card.text;
  if (card.power != null) record.p = String(card.power);
  if (card.toughness != null) record.h = String(card.toughness);
  if (card.loyalty != null) record.l = String(card.loyalty);
  return record;
}

/**
 * Jedna karta balíčku z MTGJSON → zhuštěný záznam. U vícestranných karet přední strana, druhá strana v `b`
 * a druh karty (transform, modal_dfc, adventure, split, prepare …) v `y`.
 */
function compact(card, back) {
  const record = { n: card.name, t: card.type ?? '' };
  if (card.layout && card.layout !== 'normal') record.y = card.layout;
  if (back) record.b = face(back);
  if (card.manaCost) record.m = card.manaCost;
  if (card.text) record.o = card.text;
  if (card.power != null) record.p = String(card.power);
  if (card.toughness != null) record.h = String(card.toughness);
  if (card.loyalty != null) record.l = String(card.loyalty);
  if (card.keywords?.length) record.k = card.keywords;
  if (card.colorIdentity?.length) record.i = card.colorIdentity.join('');
  const value = card.manaValue ?? card.convertedManaCost;
  if (value) record.v = value;
  return record;
}

/** Řádky jedné zóny: jméno → { karta, počet, druhá strana }. Druhá strana (side b) se nepočítá jako další karta. */
function board(cards) {
  const rows = new Map();
  const backs = new Map();
  for (const card of cards ?? []) {
    if (card.side === 'b' && !backs.has(card.name)) backs.set(card.name, card);
  }
  for (const card of cards ?? []) {
    if (card.side && card.side !== 'a') continue;
    const row = rows.get(card.name);
    if (row) row.count += card.count ?? 1;
    else rows.set(card.name, { card, count: card.count ?? 1, back: backs.get(card.name) });
  }
  return rows;
}

const deckList = (await get('DeckList.json')).data;
const list = deckList
  .filter((deck) => deck.type === 'Commander Deck' && deck.releaseDate >= since && deck.releaseDate <= today)
  .sort((a, b) => a.releaseDate.localeCompare(b.releaseDate) || a.name.localeCompare(b.name));
console.log(`Commander precony od ${since}: ${list.length}`);

let cards = [];
let cardIndex = new Map();
const decks = [];
const seen = new Set();
const skipped = [];

function indexOf(card, back) {
  const known = cardIndex.get(card.name);
  if (known != null) return known;
  cards.push(compact(card, back));
  cardIndex.set(card.name, cards.length - 1);
  return cards.length - 1;
}

for (const item of list) {
  const deck = (await get(`decks/${item.fileName}.json`)).data;
  await sleep(150);
  const commander = board(deck.commander);
  const main = board(deck.mainBoard);
  const total = [...commander.values(), ...main.values()].reduce((sum, row) => sum + row.count, 0);
  if (commander.size === 0 || commander.size > 2 || total !== 100) {
    skipped.push(`${item.name} (${item.code}): velitelů ${commander.size}, karet ${total}`);
    continue;
  }
  // Sběratelské edice a přetisky mají stejný seznam: jednou stačí.
  const signature = [...commander.keys(), '|', ...[...main.entries()].map(([name, row]) => `${name}×${row.count}`).sort()].join(';');
  if (seen.has(signature)) {
    skipped.push(`${item.name} (${item.code}): stejný seznam už je`);
    continue;
  }
  seen.add(signature);
  decks.push({
    id: item.fileName,
    name: item.name,
    set: item.code,
    released: item.releaseDate,
    commander: [...commander.values()].map((row) => indexOf(row.card, row.back)),
    main: [...main.values()].map((row) => [indexOf(row.card, row.back), row.count]),
  });
}

mkdirSync(dirname(OUT), { recursive: true });
const output = {
  source: 'MTGJSON v5 (mtgjson.com): oficiální Commander precony',
  generated: today,
  cards,
  decks,
};
await addBacks(cards);
writeFileSync(OUT, `${JSON.stringify(output)}\n`);
console.log(`Balíčků ${decks.length}, různých karet ${cards.length}, ${(JSON.stringify(output).length / 1024).toFixed(0)} kB → ${OUT}`);
if (skipped.length) console.log(`Přeskočeno ${skipped.length}:\n  ${skipped.join('\n  ')}`);

// Turnajové balíčky na 60 karet (bez sideboardu: engine hraje jednu hru, ne zápas na tři).
cards = [];
cardIndex = new Map();
const duelDecks = [];
const duelList = deckList
  .filter((deck) => DUEL_TYPES[deck.type] && deck.releaseDate <= today)
  .sort((a, b) => a.releaseDate.localeCompare(b.releaseDate) || a.name.localeCompare(b.name));
for (const item of duelList) {
  const deck = (await get(`decks/${encodeURIComponent(item.fileName)}.json`)).data;
  await sleep(150);
  const main = board(deck.mainBoard);
  const total = [...main.values()].reduce((sum, row) => sum + row.count, 0);
  if (total < 60) {
    console.log(`Přeskočeno ${item.name} (${item.code}): karet ${total}`);
    continue;
  }
  duelDecks.push({
    id: item.fileName,
    name: item.name,
    set: item.code,
    released: item.releaseDate,
    format: DUEL_TYPES[item.type],
    commander: [],
    main: [...main.values()].map((row) => [indexOf(row.card, row.back), row.count]),
  });
}
const duelOutput = {
  source: 'MTGJSON v5 (mtgjson.com): Challenger Decky a Modern Event Deck',
  generated: today,
  cards,
  decks: duelDecks,
};
await addBacks(cards);
writeFileSync(DUEL_OUT, `${JSON.stringify(duelOutput)}\n`);
console.log(`Balíčků na 60 karet ${duelDecks.length}, různých karet ${cards.length}, ${(JSON.stringify(duelOutput).length / 1024).toFixed(0)} kB → ${DUEL_OUT}`);
