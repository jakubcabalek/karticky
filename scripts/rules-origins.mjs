#!/usr/bin/env node
// Kdy a kde se která schopnost nebo pojem z encyklopedie poprvé objevila na kartě.
// Pro každé heslo z swift/Karticky/Resources/RulesReference.json (schopnosti, herní akce, pojmy)
// najde na Scryfallu nejstarší papírový tisk karty s tím klíčovým slovem a zapíše
// swift/Karticky/Resources/RulesOrigins.json: { "Fading": { "card", "set", "code", "date" } }.
// Spustit po nové edici s novým klíčovým slovem (potřebuje síť na api.scryfall.com):
//   node scripts/rules-origins.mjs
// Starší klíčová slova Scryfall přiřazuje i kartám z doby, kdy se tak ještě nejmenovala
// (Oracle text je dnešní), proto aplikace píše „poprvé na kartě“, ne „zavedeno“.

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const resources = join(root, 'swift/Karticky/Resources');
const reference = JSON.parse(readFileSync(join(resources, 'RulesReference.json'), 'utf8'));
const titles = [...new Set(reference.entries.filter((e) => ['ability', 'action', 'term'].includes(e.category)).map((e) => e.title))];

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function first(query) {
  const url = new URL('https://api.scryfall.com/cards/search');
  url.search = new URLSearchParams({ q: `${query} game:paper`, unique: 'prints', order: 'released', dir: 'asc' }).toString();
  // Vyhledávání má na Scryfallu přísnější limit (2 dotazy za sekundu), při 429 počkat a zkusit znovu.
  let response;
  let wait = 550;
  for (let attempt = 0; ; attempt += 1) {
    await sleep(wait);
    response = await fetch(url, { headers: { 'User-Agent': 'Karticky/1.0', Accept: 'application/json' } });
    if (response.status !== 429 || attempt >= 8) break;
    wait = (Number(response.headers.get('retry-after')) || 10) * 1000 + 500;
  }
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`${query}: Scryfall ${response.status}`);
  const card = (await response.json()).data?.[0];
  return card ? { card: card.name, set: card.set_name, code: card.set, date: card.released_at } : null;
}

const origins = {};
for (const title of titles) {
  const quoted = `"${title.toLowerCase()}"`;
  const found = (await first(`keyword:${quoted}`)) ?? (await first(`o:${quoted}`));
  if (found) origins[title] = found;
  process.stdout.write(found ? '.' : `\n– ${title}: nic\n`);
}
const sorted = Object.fromEntries(Object.entries(origins).sort(([a], [b]) => a.localeCompare(b)));
writeFileSync(join(resources, 'RulesOrigins.json'), `${JSON.stringify(sorted, null, 1)}\n`);
console.log(`\nRulesOrigins.json: ${Object.keys(sorted).length} z ${titles.length} hesel`);
