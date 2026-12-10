#!/usr/bin/env node
// Soupeři pro simulaci her: oficiální Commander precony z MTGJSON (https://mtgjson.com, decklisty
// a texty karet). Výstup je jeden zhuštěný JSON přibalený do KartickyCore, takže simulace běží
// v telefonu bez sítě a bez serveru.
//
//   node scripts/opponent-decks.mjs                 stáhne a přepíše OpponentDecks.json
//   node scripts/opponent-decks.mjs --since 2022    jen balíčky vydané od daného roku (výchozí 2020)
//
// Tvar výstupu (krátké klíče kvůli velikosti):
//   cards: [{ n jméno, m náklad, t typ, o text, p síla, h odolnost, l loajalita, k schopnosti, i identita, v cmc }]
//   decks: [{ id, name, set, released, commander: [index karty], main: [[index karty, počet]] }]
// Spouští se ručně, když vyjdou nové precony (pár dotazů, 150 ms mezi nimi).

import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const OUT = resolve(ROOT, 'swift/KartickyCore/Sources/KartickyCore/Resources/OpponentDecks.json');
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

/** Jedna karta balíčku z MTGJSON → zhuštěný záznam. U dvoustranných karet přední strana. */
function compact(card) {
  const record = { n: card.name, t: card.type ?? '' };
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

/** Řádky jedné zóny: jméno → { karta, počet }. Zadní strany (side b…) se přeskočí. */
function board(cards) {
  const rows = new Map();
  for (const card of cards ?? []) {
    if (card.side && card.side !== 'a') continue;
    const row = rows.get(card.name);
    if (row) row.count += card.count ?? 1;
    else rows.set(card.name, { card, count: card.count ?? 1 });
  }
  return rows;
}

const list = (await get('DeckList.json')).data
  .filter((deck) => deck.type === 'Commander Deck' && deck.releaseDate >= since && deck.releaseDate <= today)
  .sort((a, b) => a.releaseDate.localeCompare(b.releaseDate) || a.name.localeCompare(b.name));
console.log(`Commander precony od ${since}: ${list.length}`);

const cards = [];
const cardIndex = new Map();
const decks = [];
const seen = new Set();
const skipped = [];

function indexOf(card) {
  const known = cardIndex.get(card.name);
  if (known != null) return known;
  cards.push(compact(card));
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
    commander: [...commander.values()].map((row) => indexOf(row.card)),
    main: [...main.values()].map((row) => [indexOf(row.card), row.count]),
  });
}

mkdirSync(dirname(OUT), { recursive: true });
const output = {
  source: 'MTGJSON v5 (mtgjson.com): oficiální Commander precony',
  generated: today,
  cards,
  decks,
};
writeFileSync(OUT, `${JSON.stringify(output)}\n`);
console.log(`Balíčků ${decks.length}, různých karet ${cards.length}, ${(JSON.stringify(output).length / 1024).toFixed(0)} kB → ${OUT}`);
if (skipped.length) console.log(`Přeskočeno ${skipped.length}:\n  ${skipped.join('\n  ')}`);
