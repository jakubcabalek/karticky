#!/usr/bin/env node
// Trénink pilota: lokální webové rozhraní nad herním enginem Kartiček.
//
//   node tools/pilot-trainer/server.mjs            (z kořene repozitáře; otevře http://localhost:4790)
//
// Engine běží jako Swift program (`tools/pilot-trainer`, nad KartickyCore), server ho sestaví a mluví s ním
// po řádcích JSON. Partie se neukládá jako stav, ale jako balíčky + semínko + volby u rozhodnutí; každý krok
// ji engine přehraje od začátku. Opravy, otázky k dořešení a vložené balíčky se ukládají do PILOT_DATA
// (výchozí ~/karticky-pilot-data), takže přežijí restart a jsou mimo repozitář.
// Bez závislostí, jen Node 18+.

import { spawn, execFileSync } from 'node:child_process';
import { createHash, randomUUID } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync, renameSync } from 'node:fs';
import { createServer } from 'node:http';
import { homedir } from 'node:os';
import { dirname, join, extname } from 'node:path';
import { createInterface } from 'node:readline';
import { Buffer } from 'node:buffer';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const repo = join(here, '..', '..');
const port = Number(process.env.PORT || 4790);
const dataDir = process.env.PILOT_DATA || join(homedir(), 'karticky-pilot-data');
const args = new Set(process.argv.slice(2));

// ---------- Úložiště (JSON soubory, zápis přes dočasný soubor) ----------

mkdirSync(join(dataDir, 'decks'), { recursive: true });

function load(name, fallback) {
  const file = join(dataDir, name);
  if (!existsSync(file)) return fallback;
  try {
    return JSON.parse(readFileSync(file, 'utf8'));
  } catch (error) {
    console.error(`Nejde přečíst ${file}: ${error.message}`);
    return fallback;
  }
}

function save(name, value) {
  const file = join(dataDir, name);
  writeFileSync(file + '.tmp', JSON.stringify(value, null, 2));
  renameSync(file + '.tmp', file);
  if (['corrections.json', 'issues.json', 'bugreports.json'].includes(name)) scheduleSync();
}

// ---------- Automatické odeslání oprav na GitHub (větev pilot-training) ----------
//
// Opravy a vysvětlení karet jdou samy do větve `pilot-training` v repozitáři (jen data, žádný kód):
// corrections.json a issues.json píše tenhle server, status.json píše Claude, který je pravidelně
// zapracovává do enginu a pilota (PR do main) a zapisuje, v jakém PR je která položka.
// Vypnout: PILOT_SYNC=0 nebo --no-sync. Odesílá přes git a přihlášení, které má Mac pro tento repozitář.

const syncBranch = 'pilot-training';
const syncDir = join(dataDir, 'sync-repo');
const syncEnabled = process.env.PILOT_SYNC !== '0' && !args.has('--no-sync');
const sync = { enabled: syncEnabled, lastPush: null, lastError: null, status: {} };
let syncTimer = null;
let syncRunning = false;

function syncGit(...gitArgs) {
  return execFileSync('git', ['-C', syncDir, ...gitArgs], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }).trim();
}

function prepareSyncRepo() {
  if (existsSync(join(syncDir, '.git'))) return;
  const remote = execFileSync('git', ['-C', repo, 'ls-remote', '--heads', 'origin', syncBranch], { encoding: 'utf8' }).trim();
  if (remote) {
    execFileSync('git', ['-C', repo, 'fetch', 'origin', syncBranch], { stdio: 'ignore' });
    execFileSync('git', ['-C', repo, 'worktree', 'add', '-B', syncBranch, syncDir, `origin/${syncBranch}`], { stdio: 'ignore' });
  } else {
    execFileSync('git', ['-C', repo, 'worktree', 'add', '--detach', syncDir, 'HEAD'], { stdio: 'ignore' });
    syncGit('checkout', '--orphan', syncBranch);
    syncGit('rm', '-r', '-q', '--cached', '.');
    for (const entry of readdirSync(syncDir)) {
      if (entry !== '.git') execFileSync('git', ['-C', syncDir, 'clean', '-fdxq', '--', entry]);
    }
  }
}

function readSyncStatus() {
  const file = join(syncDir, 'status.json');
  if (!existsSync(file)) return;
  try {
    sync.status = JSON.parse(readFileSync(file, 'utf8'));
  } catch { /* poškozený status nevadí, příště se přepíše */ }
}

async function runSync() {
  if (!syncEnabled || syncRunning) return;
  syncRunning = true;
  try {
    prepareSyncRepo();
    // Co mezitím zapsal Claude (status.json), vezmi z GitHubu; opravy a otázky jsou vždy z tohoto Macu.
    try {
      syncGit('fetch', 'origin', syncBranch);
      syncGit('reset', '--hard', `origin/${syncBranch}`);
    } catch { /* větev ještě na GitHubu není */ }
    readSyncStatus();
    writeFileSync(join(syncDir, 'corrections.json'), JSON.stringify(store.corrections, null, 2) + '\n');
    writeFileSync(join(syncDir, 'issues.json'), JSON.stringify(store.issues, null, 2) + '\n');
    writeFileSync(join(syncDir, 'bugreports.json'), JSON.stringify(store.bugreports.slice(-200), null, 2) + '\n');
    writeFileSync(join(syncDir, 'README.md'), [
      '# Trénink pilota – fronta oprav',
      '',
      'Data z tréninkové appky (tools/pilot-trainer na větvi s kódem). Zapisuje je appka sama po každé opravě.',
      '',
      '- `corrections.json` – opravy tahů pilota (původní návrh, důvod, oprava, komentář, balíčky, seed, volby pro přehrání).',
      '- `issues.json` – karty a interakce k dořešení, s odpověďmi (pravidlo k ověření proti Oracle textu, nebo strategie).',
      '- `bugreports.json` – automaticky odehrané partie (autoplay): nepodporované karty, nejistý pilot a podezřelé situace.',
      '- `status.json` – zapisuje Claude: která položka je v kterém PR a jestli je zapracovaná.',
      '',
    ].join('\n'));
    syncGit('add', 'corrections.json', 'issues.json', 'bugreports.json', 'README.md');
    if (syncGit('status', '--porcelain')) {
      syncGit('-c', 'user.name=Trénink pilota', '-c', 'user.email=pilot-trainer@localhost', 'commit', '-q', '-m',
        `Trénink pilota: ${store.corrections.length} oprav, ${store.issues.filter((issue) => issue.answer).length} vysvětlení`);
    }
    syncGit('push', '-q', 'origin', `HEAD:${syncBranch}`);
    sync.lastPush = new Date().toISOString();
    sync.lastError = null;
  } catch (error) {
    sync.lastError = String(error.stderr || error.message).trim().split('\n').slice(-2).join(' ');
    console.error(`Odeslání oprav na GitHub selhalo: ${sync.lastError}`);
  } finally {
    syncRunning = false;
  }
}

function scheduleSync() {
  if (!syncEnabled) return;
  clearTimeout(syncTimer);
  syncTimer = setTimeout(runSync, 5000);
}

const store = {
  games: load('games.json', []),
  corrections: load('corrections.json', []),
  issues: load('issues.json', []),
  scryfall: load('scryfall-cards.json', {}),
  registry: load('registry.json', []),
  settings: load('settings.json', {}),
  images: load('card-images.json', {}),
  bugreports: load('bugreports.json', []),
};

// ---------- Verze enginu a pilota ----------

const engineDir = join(repo, 'swift', 'KartickyCore', 'Sources', 'KartickyCore', 'Engine');

function hashFiles(files) {
  const hash = createHash('sha256');
  for (const file of files) hash.update(readFileSync(file));
  return hash.digest('hex').slice(0, 10);
}

function git(...gitArgs) {
  try {
    return execFileSync('git', ['-C', repo, ...gitArgs], { encoding: 'utf8' }).trim();
  } catch {
    return null;
  }
}

function versions() {
  const engineFiles = readdirSync(engineDir).filter((name) => name.endsWith('.swift')).sort().map((name) => join(engineDir, name));
  // Rozhodování pilota: EngineAI*.swift, boj (výběr útoku a bloků), dohrávání dopředu a sám pilot.
  const pilotFiles = engineFiles.filter((path) =>
    /\/(EngineAI\w*|EngineCombat|EngineCombatDamage|EngineLookahead|EnginePilot\w*)\.swift$/.test(path),
  );
  const dirty = git('status', '--porcelain', '--', 'swift/KartickyCore') || '';
  return {
    commit: git('rev-parse', '--short', 'HEAD'),
    branch: git('rev-parse', '--abbrev-ref', 'HEAD'),
    engineDirty: dirty.length > 0,
    engine: hashFiles(engineFiles),
    pilot: hashFiles(pilotFiles),
    decksData: hashFiles(['OpponentDecks.json', 'DuelDecks.json', 'UpgradeCards.json'].map((name) => join(engineDir, '..', 'Resources', name))),
  };
}

let version = versions();

// ---------- Engine (Swift) ----------

function engineBinary() {
  if (process.env.PILOT_ENGINE_BIN) return process.env.PILOT_ENGINE_BIN;
  const packagePath = here;
  if (!args.has('--no-build')) {
    console.log('Sestavuji engine (swift build -c release) …');
    execFileSync('swift', ['build', '-c', 'release', '--package-path', packagePath], { stdio: 'inherit' });
  }
  return join(packagePath, '.build', 'release', 'pilot-trainer-engine');
}

const engine = (() => {
  const binary = engineBinary();
  const child = spawn(binary, [], { stdio: ['pipe', 'pipe', 'inherit'] });
  const waiting = new Map();
  let next = 1;
  createInterface({ input: child.stdout }).on('line', (line) => {
    let message;
    try {
      message = JSON.parse(line);
    } catch {
      console.error('Engine poslal nečitelný řádek:', line.slice(0, 200));
      return;
    }
    const pending = waiting.get(message.id);
    if (!pending) return;
    waiting.delete(message.id);
    if (message.ok) pending.resolve(message.result);
    else pending.reject(new Error(message.result));
  });
  child.on('exit', (code) => {
    console.error(`Engine skončil (kód ${code}).`);
    for (const pending of waiting.values()) pending.reject(new Error('Engine skončil'));
    process.exit(1);
  });
  // Engine vyřizuje jeden požadavek po druhém; fronta drží pořadí.
  let queue = Promise.resolve();
  return {
    call(cmd, payload = {}) {
      const run = () => new Promise((resolve, reject) => {
        const id = next++;
        waiting.set(id, { resolve, reject });
        child.stdin.write(JSON.stringify({ id, cmd, ...payload }) + '\n');
      });
      const result = queue.then(run, run);
      queue = result.catch(() => {});
      return result;
    },
  };
})();

// ---------- Balíčky ----------

let precons = [];

// Registr balíčků (registry.json): každý balíček má verze; partie a opravy ukládají přesný text verze,
// se kterou vznikly, takže nová verze ani smazání je nezmění.

const hashText = (text) => createHash('sha256').update(text).digest('hex').slice(0, 10);

function registryEntry(id) {
  return store.registry.find((item) => item.id === id);
}

function latest(entry) {
  return entry.versions.at(-1);
}

/// Balíčky v textu z repozitáře (tools/pilot-trainer/decks) a ze starší složky PILOT_DATA/decks jdou do registru jednou.
function migrateTextDecks() {
  let changed = false;
  for (const [dir, kind] of [[join(here, 'decks'), 'repo'], [join(dataDir, 'decks'), 'file']]) {
    if (!existsSync(dir)) continue;
    for (const file of readdirSync(dir).filter((name) => name.endsWith('.txt')).sort()) {
      const text = readFileSync(join(dir, file), 'utf8');
      const key = `${kind}:${file}`;
      if (store.registry.some((item) => item.source?.key === key) || (store.settings.deletedSources ?? []).includes(key)) continue;
      const name = text.match(/^#\s*(.+)$/m)?.[1].trim() ?? file.replace(/\.txt$/, '');
      const url = text.match(/(?:https?:\/\/)?(?:www\.)?(archidekt\.com\/decks\/\d+|moxfield\.com\/decks\/[\w-]+)/)?.[1];
      store.registry.push({
        id: file.replace(/\.txt$/, ''), name, createdAt: new Date().toISOString(),
        source: { key, kind, file, url: url ? `https://${url}` : null },
        versions: [{ version: 1, createdAt: new Date().toISOString(), text, textHash: hashText(text), format: null, commanders: [], cardCount: null, pending: true }],
      });
      changed = true;
    }
  }
  if (changed) save('registry.json', store.registry);
}

function deckRef(deckId) {
  if (deckId.startsWith('reg:') || deckId.startsWith('text:')) {
    const entry = registryEntry(deckId.replace(/^(reg|text):/, ''));
    if (!entry) throw httpError(404, `Balíček ${deckId} v registru není`);
    return { kind: 'text', name: entry.name, text: latest(entry).text };
  }
  return { kind: 'precon', id: deckId.replace(/^precon:/, '') };
}

function deckSnapshot(deckId) {
  const ref = deckRef(deckId);
  if (ref.kind === 'text') {
    const entry = registryEntry(deckId.replace(/^(reg|text):/, ''));
    const current = latest(entry);
    return {
      id: `reg:${entry.id}`, registryId: entry.id, version: current.version, name: entry.name, kind: 'text',
      text: current.text, textHash: hashText(current.text), url: entry.source?.url ?? null,
    };
  }
  const precon = precons.find((item) => item.id === ref.id);
  return { id: deckId, name: precon?.name ?? ref.id, kind: 'precon', preconId: ref.id, dataset: version.decksData };
}

// Obrázky karet pro herní stůl: odkazy na Scryfall CDN, jednou přes /cards/collection, uložené v PILOT_DATA.
// Celé karty (ne výřez ilustrace), aby zůstal řádek s autorem a copyrightem. Neznámé jméno (žeton) = null.
function imageOf(card) {
  const uris = card.image_uris ?? card.card_faces?.[0]?.image_uris;
  return uris ? { normal: uris.normal, small: uris.small, large: uris.large } : null;
}

async function cardImages(names) {
  const wanted = [...new Set(names)].filter((name) => name && !(name in store.images));
  for (const name of wanted) {
    if (store.scryfall[name]) store.images[name] = imageOf(store.scryfall[name]);
  }
  const rest = wanted.filter((name) => !(name in store.images));
  for (let start = 0; start < rest.length; start += 75) {
    const chunk = rest.slice(start, start + 75);
    try {
      const response = await fetch('https://api.scryfall.com/cards/collection', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json', 'User-Agent': 'KartickyPilotTrainer/1.0' },
        body: JSON.stringify({ identifiers: chunk.map((name) => ({ name: name.split(' // ')[0] })) }),
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const found = await response.json();
      const byFront = new Map((found.data ?? []).map((card) => [card.name.split(' // ')[0].toLowerCase(), card]));
      for (const name of chunk) {
        const card = byFront.get(name.split(' // ')[0].toLowerCase());
        store.images[name] = card ? imageOf(card) : null;
      }
      await new Promise((resolve) => setTimeout(resolve, 100));
    } catch (error) {
      console.error(`Obrázky karet ze Scryfallu nejdou (${error.message}); stůl ukáže karty bez obrázku.`);
      break;
    }
  }
  if (wanted.length) save('card-images.json', store.images);
  return Object.fromEntries(names.map((name) => [name, store.images[name] ?? null]));
}

// Karty, které nejsou v přibalených datech: jednou ze Scryfallu (/cards/collection), uložené v PILOT_DATA.
async function fetchMissing(names) {
  const wanted = names.filter((name) => !(name in store.scryfall));
  for (let start = 0; start < wanted.length; start += 75) {
    const chunk = wanted.slice(start, start + 75);
    try {
      const response = await fetch('https://api.scryfall.com/cards/collection', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json', Accept: 'application/json', 'User-Agent': 'KartickyPilotTrainer/1.0' },
        body: JSON.stringify({ identifiers: chunk.map((name) => ({ name })) }),
      });
      if (!response.ok) throw new Error(`HTTP ${response.status}`);
      const body = await response.json();
      for (const card of body.data ?? []) {
        store.scryfall[card.name] = card;
        const front = card.name.split(' // ')[0];
        if (front !== card.name && chunk.includes(front)) store.scryfall[front] = card;
      }
      for (const missing of body.not_found ?? []) if (missing.name) store.scryfall[missing.name] = null;
      await new Promise((resolve) => setTimeout(resolve, 100));
    } catch (error) {
      console.error(`Scryfall nedostupný (${error.message}); chybějící karty zůstanou v panelu k dořešení.`);
      return false;
    }
  }
  save('scryfall-cards.json', store.scryfall);
  await engine.call('addCards', { cards: Object.values(store.scryfall).filter(Boolean) });
  return true;
}

const prepared = new Map();

function snapshotRef(deck) {
  return deck.kind === 'text' ? { kind: 'text', name: deck.name, text: deck.text } : { kind: 'precon', id: deck.preconId };
}

async function prepareRef(ref) {
  const key = ref.kind === 'text' ? `text:${hashText(ref.name + '\n' + ref.text)}` : `precon:${ref.id}`;
  if (prepared.has(key)) return prepared.get(key);
  let info = await engine.call('prepare', { deck: ref });
  if (info.missing.length > 0 && !args.has('--offline')) {
    if (await fetchMissing(info.missing)) info = await engine.call('prepare', { deck: ref });
  }
  for (const name of info.missing) {
    recordIssue({
      kind: 'data', card: name, situation: `Balíček ${info.name}: karta není v přibalených datech ani ze Scryfallu`,
      detail: [], question: `Jaký je přesný anglický název a Oracle text karty „${name}“?`, decision: null, round: 0, seat: null,
    }, null);
  }
  prepared.set(key, info);
  return info;
}

const prepare = (deckId) => prepareRef(deckRef(deckId));

// ---------- Import balíčku ----------

const linkHelp = {
  archidekt: 'Na Archidektu otevři balíček → Export (Text) a vlož sem zkopírovaný seznam.',
  moxfield: 'Na Moxfieldu otevři balíček → More → Export → Copy for MTGA / plain text a vlož sem zkopírovaný seznam.',
};

/// Odkaz → text decklistu přes veřejné API (DeckLink z KartickyCore určí adresu a přečte odpověď).
async function textFromLink(input) {
  const link = await engine.call('link', { text: input });
  if (!link) return null;
  let response;
  try {
    response = await fetch(link.apiURL, { headers: { Accept: 'application/json', 'User-Agent': 'KartickyPilotTrainer/1.0' } });
  } catch (error) {
    throw Object.assign(httpError(502, `${link.label} nejde načíst (${error.message}). ${linkHelp[link.site]}`), { fallback: true, link });
  }
  const reasons = {
    401: 'balíček vyžaduje přihlášení', 403: `${link.label} automatické načtení odmítl`, 404: 'balíček neexistuje nebo není veřejný',
    410: 'balíček byl smazán', 429: `${link.label} je přetížený`,
  };
  if (!response.ok) {
    const reason = reasons[response.status] ?? `${link.label} odpověděl chybou ${response.status}`;
    throw Object.assign(httpError(502, `Odkaz nejde načíst: ${reason} (HTTP ${response.status}). ${linkHelp[link.site]}`), { fallback: true, link });
  }
  let json;
  try {
    json = await response.json();
  } catch {
    throw Object.assign(httpError(502, `Odpověď z ${link.label} neumím přečíst. ${linkHelp[link.site]}`), { fallback: true, link });
  }
  const linked = await engine.call('linkText', { site: link.site, linkId: link.id, json }).catch((error) => {
    throw Object.assign(httpError(502, `${error.message}. ${linkHelp[link.site]}`), { fallback: true, link });
  });
  return { link, ...linked };
}

async function previewText(text) {
  let preview = await engine.call('preview', { text });
  const unknown = [...new Set(preview.lines.filter((line) => !line.known).map((line) => line.name))];
  if (unknown.length && !args.has('--offline') && (await fetchMissing(unknown))) preview = await engine.call('preview', { text });
  return preview;
}

/// Uložený text verze: sekce Commander / Deck / Sideboard / Maybeboard, jedna karta na řádek.
function canonicalText(name, preview, commanders) {
  const chosen = new Set(commanders);
  const bySection = { commander: [], main: [], sideboard: [], maybeboard: [] };
  for (const line of preview.lines) {
    let section = line.section === 'tokens' || line.section === 'other' ? 'maybeboard' : line.section;
    if (section === 'main' && chosen.has(line.name) && !preview.commanders.length) section = 'commander';
    (bySection[section] ?? bySection.main).push(`${line.quantity} ${line.name}`);
  }
  const parts = [`# ${name}`];
  for (const [section, title] of [['commander', 'Commander'], ['main', 'Deck'], ['sideboard', 'Sideboard'], ['maybeboard', 'Maybeboard']]) {
    if (bySection[section].length) parts.push([title, ...bySection[section]].join('\n'));
  }
  return parts.join('\n\n') + '\n';
}

function deckWarnings(preview) {
  const unsupported = preview.lines.filter((line) => ['commander', 'main'].includes(line.section) && line.known && line.support !== 'full');
  return {
    partial: unsupported.filter((line) => line.support === 'partial').map((line) => line.name),
    none: unsupported.filter((line) => line.support === 'none').map((line) => line.name),
  };
}

/// „https://www.archidekt.com/decks/29037194/angels“ → „archidekt.com/decks/29037194“.
const deckPath = (url) => String(url).replace(/^https?:\/\/(www\.)?/, '').split(/[/?#]/).slice(0, 3).join('/').toLowerCase();

async function importPreview({ input, fileName }) {
  const raw = String(input ?? '').trim();
  if (!raw) throw httpError(400, 'Vlož odkaz nebo decklist.');
  let source = { kind: fileName ? 'file' : 'text', fileName: fileName ?? null, url: null };
  let text = raw;
  let name = fileName ? fileName.replace(/\.txt$/i, '') : (raw.match(/^#\s*(.+)$/m)?.[1].trim() ?? '');
  let linkFormat = null;
  const onlyLink = /^\S+$/.test(raw) && /archidekt\.com|moxfield\.com/i.test(raw);
  if (onlyLink) {
    const linked = await textFromLink(raw);
    if (!linked) throw Object.assign(httpError(400, 'Odkaz nepoznávám. Podporuju archidekt.com/decks/… a moxfield.com/decks/…, jinak vlož text decklistu.'), { fallback: true });
    text = linked.text;
    name = linked.name || name;
    linkFormat = linked.format;
    source = { kind: 'link', site: linked.link.site, url: linked.link.pageURL, key: `${linked.link.site}:${linked.link.id}` };
  } else if (/^https?:\/\//i.test(raw)) {
    throw Object.assign(httpError(400, 'Tenhle odkaz neumím načíst. Podporuju Archidekt a Moxfield; jinak vlož textový export decklistu.'), { fallback: true });
  }
  const preview = await previewText(text);
  if (linkFormat === 'commander' || preview.commanders.length) preview.format = 'commander';
  else if (linkFormat && !preview.format) preview.format = 'duel';
  // Stejný balíček = stejný klíč odkazu, nebo balíček z repozitáře se stejnou adresou (archidekt.com/decks/<id>).
  const sameLink = (item) => item.source?.key === source.key
    || (source.kind === 'link' && item.source?.url && deckPath(item.source.url) === deckPath(source.url));
  const existing = source.key ? store.registry.filter(sameLink).map((item) => ({ id: item.id, name: item.name, versions: item.versions.length })) : [];
  return { source, name: name || 'Nový balíček', text, preview, warnings: deckWarnings(preview), existing };
}

async function importSave({ name, text, source, format, commanders = [], omitted = [], target }) {
  if (!name?.trim()) throw httpError(400, 'Balíček potřebuje název.');
  // Vynechané řádky (vědomě) pryč z textu; ostatní nerozpoznané řádky musí být opravené.
  const dropped = new Set(omitted.map(Number));
  const kept = String(text).split('\n').filter((_, row) => !dropped.has(row)).join('\n');
  const preview = await previewText(kept);
  const unknown = preview.lines.filter((line) => !line.known);
  if (unknown.length || preview.unreadable.length) {
    throw httpError(400, `Nerozpoznané řádky: ${[...unknown, ...preview.unreadable].map((line) => line.raw.trim()).join(' | ')}. Oprav je, nebo je označ k vynechání.`);
  }
  const chosenFormat = format || preview.format;
  if (!chosenFormat) throw httpError(400, 'Vyber formát balíčku.');
  const commanderNames = preview.commanders.length ? preview.commanders : commanders;
  if (chosenFormat === 'commander' && !commanderNames.length) throw httpError(400, 'Vyber velitele.');
  const canonical = canonicalText(name.trim(), preview, chosenFormat === 'commander' ? commanderNames : []);
  const check = await previewText(canonical);
  const versionEntry = {
    createdAt: new Date().toISOString(), text: canonical, textHash: hashText(canonical), originalText: text,
    format: chosenFormat, commanders: chosenFormat === 'commander' ? commanderNames : [],
    cardCount: (check.counts.commander ?? 0) + (check.counts.main ?? 0), counts: check.counts,
    omitted: String(text).split('\n').filter((_, row) => dropped.has(row)), warnings: deckWarnings(check),
  };
  let entry = target ? registryEntry(target) : null;
  if (entry) {
    versionEntry.version = entry.versions.length + 1;
    entry.versions.push(versionEntry);
    entry.name = name.trim();
  } else {
    let id = name.trim().toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '').slice(0, 40) || 'balicek';
    while (registryEntry(id)) id += '-2';
    versionEntry.version = 1;
    entry = { id, name: name.trim(), createdAt: versionEntry.createdAt, source: source ?? { kind: 'text' }, versions: [versionEntry] };
    store.registry.push(entry);
  }
  save('registry.json', store.registry);
  return entry;
}

/// Doplní u balíčků z repozitáře údaje verze (formát, velitel, počty, upozornění) po prvním přečtení.
async function completeVersion(entry) {
  const current = latest(entry);
  if (!current.pending) return;
  const preview = await previewText(current.text);
  Object.assign(current, {
    format: preview.format ?? (preview.commanders.length ? 'commander' : null), commanders: preview.commanders,
    cardCount: (preview.counts.commander ?? 0) + (preview.counts.main ?? 0), counts: preview.counts, warnings: deckWarnings(preview),
    unknown: preview.lines.filter((line) => !line.known).map((line) => line.name),
  });
  delete current.pending;
  save('registry.json', store.registry);
}

function registrySummary(entry) {
  const current = latest(entry);
  return {
    id: `reg:${entry.id}`, registryId: entry.id, name: entry.name, source: entry.source, url: entry.source?.url ?? null,
    version: current.version, versions: entry.versions.map(({ version, createdAt, textHash, cardCount }) => ({ version, createdAt, textHash, cardCount })),
    format: current.format, commanders: current.commanders, cardCount: current.cardCount, counts: current.counts,
    warnings: current.warnings ?? { partial: [], none: [] }, unknown: current.unknown ?? [], createdAt: entry.createdAt,
  };
}

/// Jde dvojici spustit? Chyby a upozornění zvlášť pro balíček A a B.
function launchCheck(deckA, deckB) {
  const describe = (deckId) => {
    if (!deckId) return { error: 'Vyber balíček.' };
    if (deckId.startsWith('precon:')) {
      const precon = precons.find((item) => `precon:${item.id}` === deckId);
      if (!precon) return { error: 'Balíček neexistuje.' };
      return { format: precon.format === 'commander' ? 'commander' : 'duel', warnings: [], commanders: precon.commanders };
    }
    const entry = registryEntry(deckId.replace(/^(reg|text):/, ''));
    if (!entry) return { error: 'Balíček v registru není.' };
    const summary = registrySummary(entry);
    const warnings = [];
    if (summary.unknown.length) return { error: `Neznámé karty: ${summary.unknown.join(', ')}. Importuj novou verzi s opravou.` };
    if (summary.format === 'commander' && !summary.commanders.length) return { error: 'Commander balíček bez velitele: importuj novou verzi a vyber velitele.' };
    if (summary.format === 'commander' && summary.cardCount !== 100) warnings.push(`Má ${summary.cardCount} karet místo 100.`);
    if (summary.format === 'duel' && summary.cardCount < 60) warnings.push(`Má jen ${summary.cardCount} karet.`);
    if (summary.warnings.none.length) warnings.push(`Engine nerozumí ${summary.warnings.none.length} kartám (${summary.warnings.none.slice(0, 3).join(', ')}…): hrají jen jako tělo nebo zůstanou v ruce.`);
    if (summary.warnings.partial.length) warnings.push(`${summary.warnings.partial.length} karet engine hraje jen zčásti.`);
    return { format: summary.format, warnings, commanders: summary.commanders };
  };
  const a = describe(deckA);
  const b = describe(deckB);
  if (!a.error && !b.error && a.format && b.format && a.format !== b.format) {
    b.error = `Nejde spustit: balíček A je ${a.format === 'commander' ? 'Commander' : 'na 60 karet'}, tenhle ${b.format === 'commander' ? 'Commander' : 'na 60 karet'}. Engine hraje jen dva balíčky stejného druhu.`;
  }
  return { A: a, B: b, ok: !a.error && !b.error };
}

// ---------- Problémy k dořešení ----------

function issueKey(issue) {
  if (issue.kind === 'pilot') return `pilot:${issue.situation}`;
  return `${issue.kind}:${issue.card ?? issue.situation}`;
}

function recordIssue(issue, game) {
  const key = issueKey(issue);
  let entry = store.issues.find((item) => item.key === key);
  if (!entry) {
    entry = {
      id: randomUUID(), key, kind: issue.kind, card: issue.card, situation: issue.situation, detail: issue.detail,
      question: issue.question, createdAt: new Date().toISOString(), engine: version.engine, occurrences: [], answer: null,
    };
    store.issues.push(entry);
  }
  if (game && !entry.occurrences.some((item) => item.gameId === game.id && item.decision === issue.decision)) {
    entry.occurrences.push({ gameId: game.id, decision: issue.decision, round: issue.round, seat: issue.seat, at: new Date().toISOString() });
  }
  return entry;
}

// ---------- Partie ----------

function findGame(id) {
  const game = store.games.find((item) => item.id === id);
  if (!game) throw httpError(404, 'Partie neexistuje');
  return game;
}

async function runGame(game, { auto = 0, choices = game.choices, pauseOnIssues = true, light = false } = {}) {
  await Promise.all(game.decks.map((deck) => prepareRef(snapshotRef(deck))));
  const result = await engine.call('run', { decks: game.decks.map(snapshotRef), seed: game.seed, seat: game.seat, choices, auto, pauseOnIssues, light });
  // Historie všech rozhodnutí obou hráčů (s důvody) zůstane u partie i pro pozdější procházení.
  // Stůl u kroků (view) se neukládá: při otevření partie se přehraje znovu.
  game.history = result.history.map(({ view, ...step }) => step);
  // Volby = všechna rozhodnutí, která partie opravdu prošla (včetně automatických).
  game.choices = result.steps.map((step) => step.chosenId);
  game.updatedAt = new Date().toISOString();
  game.finished = result.finished;
  game.winner = result.winner;
  for (const issue of result.issues) recordIssue(issue, game);
  save('games.json', store.games);
  save('issues.json', store.issues);
  return result;
}

function gameSummary(game) {
  const { decks, ...rest } = game;
  return { ...rest, decks: decks.map(({ text, ...deck }) => deck) };
}

async function createGame({ deckA, deckB, seat = 0, seed }) {
  const check = launchCheck(deckA, deckB);
  if (!check.ok) throw Object.assign(httpError(400, check.A.error ?? check.B.error), { check });
  store.settings.lastPair = { deckA, deckB, seat: Number(seat) };
  save('settings.json', store.settings);
  const decks = [deckSnapshot(deckA), deckSnapshot(deckB)];
  const game = {
    id: randomUUID().slice(0, 8), createdAt: new Date().toISOString(), decks, seat: Number(seat),
    seed: Number.isFinite(Number(seed)) && seed !== '' && seed != null ? Number(seed) : Math.floor(Math.random() * 1e9),
    choices: [], engine: { ...version },
  };
  store.games.push(game);
  const result = await runGame(game);
  return { game: gameSummary(game), result };
}

// ---------- Autoplay: partie samy, z každé bug report ----------

const autoplay = { running: false, stop: false, total: 0, done: 0, current: null, error: null };

/// Dvojice pro autoplay: vybraná, nebo náhodná ze všech balíčků stejného druhu, které jde spustit.
function autoplayPair(mode, deckA, deckB) {
  if (mode !== 'random') return [deckA, deckB];
  const ids = [...store.registry.map((entry) => `reg:${entry.id}`), ...precons.map((deck) => `precon:${deck.id}`)];
  for (let attempt = 0; attempt < 50; attempt += 1) {
    const a = ids[Math.floor(Math.random() * ids.length)];
    const b = ids[Math.floor(Math.random() * ids.length)];
    if (launchCheck(a, b).ok) return [a, b];
  }
  return [deckA, deckB];
}

/// Důvod pilota, proč kartu nezahrál, který je zjevně v pořádku (nepatří mezi podezřelé).
function obviousPass(whyNot = '') {
  if (/nerozumí|Nemá bytost|nemá cíl|není cíl/i.test(whyNot)) return true;
  const threat = /největší ([\d.]+), práh ([\d.]+)/.exec(whyNot);
  return Boolean(threat && Number(threat[1]) <= Number(threat[2]));
}

/// Co je na dohrané partii podezřelé (z historie rozhodnutí a záznamu enginu).
function suspicious(result, names) {
  const notes = [];
  if (result.finished && result.winner == null) notes.push('Partie skončila limitem tahů bez vítěze.');
  if (!result.finished) notes.push(`Partie se nedohrála${result.pauseReason ? `: ${result.pauseReason}` : ''}.`);
  // Předání priority, i když šlo něco seslat. Vynechá zjevné důvody (engine kartu neumí, není cíl, removal
  // šetřený, když největší hrozba je pod prahem); stejná karta stejného hráče je jedna poznámka s koly.
  const passes = new Map();
  for (const step of result.history.filter((item) => item.kind === 'pass' && item.chosenId === 'pass')) {
    const castable = step.alternatives.filter((alt) => /^Seslat|^Zahrát|^Aktivovat/.test(alt.label) && !obviousPass(alt.whyNot));
    if (!castable.length) continue;
    const key = `${step.player}|${castable[0].label.replace(/ →.*$| \(x = \d+\)/g, '')}`;
    if (!passes.has(key)) passes.set(key, { step, alt: castable[0], rounds: [] });
    if (!passes.get(key).rounds.includes(step.round)) passes.get(key).rounds.push(step.round);
  }
  for (const { step, alt, rounds } of [...passes.values()].slice(0, 8)) {
    notes.push(`${rounds.length > 1 ? 'Kola' : 'Kolo'} ${rounds.join(', ')}: ${step.player} předal prioritu, i když mohl ${alt.label.toLowerCase()} (${alt.whyNot ?? 'bez důvodu'}).`);
  }
  // Hráč, který několik svých tahů po sobě nic nezahrál.
  for (let seat = 0; seat < names.length; seat += 1) {
    const turns = result.log.filter((turn) => turn.seat === seat);
    let idle = [];
    for (const turn of turns) {
      const acted = result.history.some((step) => step.round === turn.round && step.seat === seat && ['land', 'cast'].includes(step.kind) && step.chosenId !== 'pass');
      const played = turn.events.some((event) => event.startsWith(`${turn.player}: `) && /^(sesílá|země |hraje zemi|na bojiště přichází|útočí)/.test(event.slice(turn.player.length + 2)));
      if (!acted && !played) idle.push(turn.round); else idle = [];
      if (idle.length === 4) notes.push(`${names[seat]} 4 tahy po sobě nic nezahrál (kola ${idle[0]}–${idle[3]}).`);
    }
  }
  // Karty, které engine nehraje celé, jsou v engineIssues; tady by se jen opakovaly.
  return [...new Set(notes)].slice(0, 40);
}

async function autoplayGame(deckA, deckB, seat) {
  const decks = [deckSnapshot(deckA), deckSnapshot(deckB)];
  const game = {
    id: randomUUID().slice(0, 8), createdAt: new Date().toISOString(), decks, seat, autoplay: true,
    seed: Math.floor(Math.random() * 1e9), choices: [], engine: { ...version },
  };
  store.games.push(game);
  const issuesBefore = new Set(store.issues.map((issue) => issue.id));
  const result = await runGame(game, { auto: 5000, pauseOnIssues: false, light: true });
  const names = decks.map((deck) => deck.name);
  const fromGame = store.issues.filter((issue) => issue.occurrences.some((item) => item.gameId === game.id));
  const report = {
    id: randomUUID().slice(0, 8), at: new Date().toISOString(), gameId: game.id, seed: game.seed, seat,
    decks: decks.map(({ id, name, version: deckVersion }) => ({ id, name, version: deckVersion ?? null })),
    engine: { commit: version.commit, engine: version.engine, pilot: version.pilot },
    finished: result.finished, winner: result.winner != null ? names[result.winner] : null, rounds: result.log.length,
    decisions: result.history.length,
    engineIssues: fromGame.filter((issue) => issue.kind === 'engine').map((issue) => ({ id: issue.id, card: issue.card, situation: issue.situation, new: !issuesBefore.has(issue.id) })),
    pilotIssues: fromGame.filter((issue) => issue.kind === 'pilot').map((issue) => ({ id: issue.id, situation: issue.situation, new: !issuesBefore.has(issue.id) })),
    dataIssues: fromGame.filter((issue) => issue.kind === 'data').map((issue) => issue.card),
    suspicious: suspicious(result, names),
  };
  store.bugreports.push(report);
  save('bugreports.json', store.bugreports);
  return report;
}

async function runAutoplay({ count = 5, mode = 'selected', deckA, deckB, seat = 0 }) {
  if (autoplay.running) throw httpError(409, 'Autoplay už běží');
  Object.assign(autoplay, { running: true, stop: false, total: Math.max(1, Math.min(100, Number(count) || 5)), done: 0, current: null, error: null });
  (async () => {
    try {
      while (autoplay.done < autoplay.total && !autoplay.stop) {
        const [a, b] = autoplayPair(mode, deckA, deckB);
        autoplay.current = `${deckSnapshot(a).name} vs. ${deckSnapshot(b).name}`;
        await autoplayGame(a, b, Number(seat) || 0);
        autoplay.done += 1;
      }
    } catch (error) {
      autoplay.error = error.message;
      console.error('Autoplay:', error);
    } finally {
      autoplay.running = false;
      autoplay.current = null;
    }
  })();
  return autoplay;
}

// ---------- Opravy ----------

function correctionFrom(game, result, { kind, optionId, comment, expected }) {
  const pending = result.pending;
  const original = pending.options[pending.suggested];
  const chosen = optionId ? pending.options.find((option) => option.id === optionId) : null;
  return {
    id: randomUUID().slice(0, 8),
    createdAt: new Date().toISOString(),
    kind, // action = jiná legální akce, rules = chyba pravidel (správná akce chybí / špatný efekt)
    status: 'saved',
    statusHistory: [{ status: 'saved', at: new Date().toISOString(), pilot: version.pilot }],
    gameId: game.id,
    decision: pending.index,
    turn: pending.turn,
    round: pending.round,
    phase: pending.phase,
    decisionKind: pending.kind,
    seat: game.seat,
    player: pending.view.players[game.seat]?.name,
    decks: game.decks,
    seed: game.seed,
    engine: { commit: version.commit, branch: version.branch, engine: version.engine, engineDirty: version.engineDirty, decksData: version.decksData },
    pilot: { version: version.pilot },
    replay: { seed: game.seed, seat: game.seat, choices: game.choices.slice(0, pending.index), stopsAtDecision: pending.index },
    original: { ...original, reason: pending.reason },
    options: pending.options.map(({ id, label, target, score }) => ({ id, label, target, score })),
    correction: chosen ? { id: chosen.id, label: chosen.label, target: chosen.target } : null,
    comment: comment ?? '',
    expected: expected ?? null,
    state: pending.view,
  };
}

// Projeví se oprava v aktuálním pilotovi? Přehraje stav před rozhodnutím a podívá se, co pilot navrhne teď.
async function verifyCorrection(correction) {
  version = versions();
  const game = { ...findGame(correction.gameId) };
  game.choices = [...correction.replay.choices];
  await Promise.all(game.decks.map((deck) => prepareRef(snapshotRef(deck))));
  const result = await engine.call('run', { decks: game.decks.map(snapshotRef), seed: game.seed, seat: game.seat, choices: game.choices, auto: 0 });
  const check = { at: new Date().toISOString(), pilot: version.pilot, commit: version.commit };
  if (!result.pending || result.pending.index !== correction.decision || result.invalidChoice != null) {
    check.outcome = 'not-reproducible';
    check.note = 'Partie se s touto verzí enginu přehrála jinak, rozhodnutí už nevzniklo stejně.';
  } else {
    const suggestion = result.pending.options[result.pending.suggested];
    check.suggestion = suggestion.id;
    check.outcome = correction.correction && suggestion.id === correction.correction.id ? 'applied' : 'unchanged';
  }
  correction.lastCheck = check;
  if (check.outcome === 'applied' && correction.status !== 'applied') {
    correction.status = 'applied';
    correction.statusHistory.push({ status: 'applied', at: check.at, pilot: version.pilot, commit: version.commit });
  }
  save('corrections.json', store.corrections);
  return check;
}

function exportData() {
  version = versions();
  return {
    format: 'karticky-pilot-training-v1',
    exportedAt: new Date().toISOString(),
    current: version,
    howToReplay:
      'PilotTrainer.run(decks:seed:seat:choices:) v KartickyCore (Engine/EnginePilot.swift): balíčky z `decks` (text nebo precon id), ' +
      'semínko a sedadlo z `replay`, volby `replay.choices` → partie se zastaví u rozhodnutí `decision` se stejnými možnostmi.',
    corrections: store.corrections,
    issues: store.issues,
  };
}

// ---------- HTTP ----------

function httpError(status, message) {
  return Object.assign(new Error(message), { status });
}

async function body(request) {
  const chunks = [];
  for await (const chunk of request) chunks.push(chunk);
  const text = Buffer.concat(chunks).toString('utf8');
  return text ? JSON.parse(text) : {};
}

function send(response, status, value, headers = {}) {
  response.writeHead(status, { 'Content-Type': 'application/json; charset=utf-8', ...headers });
  response.end(JSON.stringify(value));
}

const types = { '.html': 'text/html; charset=utf-8', '.js': 'text/javascript; charset=utf-8', '.css': 'text/css; charset=utf-8' };

async function route(request, response) {
  const url = new URL(request.url, 'http://localhost');
  const parts = url.pathname.split('/').filter(Boolean);
  const method = request.method;

  if (parts[0] !== 'api') {
    const file = join(here, 'public', url.pathname === '/' ? 'index.html' : url.pathname.slice(1));
    if (!file.startsWith(join(here, 'public')) || !existsSync(file)) return send(response, 404, { error: 'Nenalezeno' });
    response.writeHead(200, { 'Content-Type': types[extname(file)] ?? 'application/octet-stream' });
    return response.end(readFileSync(file));
  }

  if (method === 'GET' && parts[1] === 'state') {
    return send(response, 200, {
      version, dataDir, sync, autoplay,
      bugreports: store.bugreports.slice(-100).reverse(),
      registry: store.registry.map(registrySummary).reverse(),
      precons: precons.map((deck) => ({ ...deck, id: `precon:${deck.id}`, kind: 'precon' })),
      lastPair: store.settings.lastPair ?? null,
      games: store.games.map(gameSummary).reverse(),
      corrections: store.corrections.slice().reverse(),
      issues: store.issues.slice().reverse(),
    });
  }

  if (method === 'GET' && parts[1] === 'deck' && parts[2]) {
    return send(response, 200, await prepare(decodeURIComponent(parts[2])));
  }

  // Karty balíčků partie přesně ve verzi, se kterou partie vznikla.
  if (method === 'GET' && parts[1] === 'game-cards' && parts[2]) {
    const game = findGame(parts[2]);
    const infos = await Promise.all(game.decks.map((deck) => prepareRef(snapshotRef(deck))));
    return send(response, 200, { cards: infos.flatMap((info) => info.cards) });
  }

  if (method === 'POST' && parts[1] === 'import' && parts[2] === 'preview') {
    return send(response, 200, await importPreview(await body(request)));
  }

  if (method === 'POST' && parts[1] === 'import' && parts[2] === 'save') {
    const entry = await importSave(await body(request));
    return send(response, 200, { deck: registrySummary(entry) });
  }

  // Smazání balíčku z registru. Partie a opravy mají vlastní kopii přesného decklistu, takže zůstanou celé;
  // smazaný balíček se odloží do registry-deleted.json (kdyby šel vrátit ručně).
  if (method === 'POST' && parts[1] === 'registry' && parts[2] && parts[3] === 'delete') {
    const id = decodeURIComponent(parts[2]);
    const entry = registryEntry(id);
    if (!entry) throw httpError(404, 'Balíček v registru není');
    store.registry = store.registry.filter((item) => item !== entry);
    // Balíček z repozitáře by se při startu znovu přidal: zapamatuj si, že je smazaný.
    if (entry.source?.key) store.settings.deletedSources = [...new Set([...(store.settings.deletedSources ?? []), entry.source.key])];
    if (store.settings.lastPair && [store.settings.lastPair.deckA, store.settings.lastPair.deckB].includes(`reg:${id}`)) delete store.settings.lastPair;
    const deleted = load('registry-deleted.json', []);
    deleted.push({ ...entry, deletedAt: new Date().toISOString() });
    save('registry-deleted.json', deleted);
    save('registry.json', store.registry);
    save('settings.json', store.settings);
    return send(response, 200, { deleted: id });
  }

  if (method === 'GET' && parts[1] === 'registry' && parts[2]) {
    const entry = registryEntry(decodeURIComponent(parts[2]));
    if (!entry) throw httpError(404, 'Balíček v registru není');
    return send(response, 200, { ...registrySummary(entry), versions: entry.versions });
  }

  if (method === 'GET' && parts[1] === 'launch-check') {
    return send(response, 200, launchCheck(url.searchParams.get('deckA'), url.searchParams.get('deckB')));
  }

  if (method === 'POST' && parts[1] === 'images') {
    const { names } = await body(request);
    return send(response, 200, await cardImages(Array.isArray(names) ? names.slice(0, 400).map(String) : []));
  }

  if (method === 'POST' && parts[1] === 'autoplay') {
    if (parts[2] === 'stop') {
      autoplay.stop = true;
      return send(response, 200, autoplay);
    }
    const input = await body(request);
    if (input.mode !== 'random') {
      const check = launchCheck(input.deckA, input.deckB);
      if (!check.ok) throw httpError(400, check.A.error ?? check.B.error);
    }
    return send(response, 200, await runAutoplay(input));
  }

  if (method === 'GET' && parts[1] === 'autoplay') return send(response, 200, autoplay);

  if (method === 'POST' && parts[1] === 'games' && !parts[2]) {
    return send(response, 200, await createGame(await body(request)));
  }

  if (parts[1] === 'games' && parts[2]) {
    const game = findGame(parts[2]);
    if (method === 'GET') return send(response, 200, { game: gameSummary(game), result: await runGame(game) });
    // Návrat ke stavu před rozhodnutím: nová partie se stejnými balíčky, semínkem a volbami do toho rozhodnutí.
    // Původní partie i s pokračováním zůstane uložená.
    if (method === 'POST' && parts[3] === 'fork') {
      const { to } = await body(request);
      const fork = {
        ...structuredClone(game), id: randomUUID().slice(0, 8), createdAt: new Date().toISOString(),
        forkOf: { gameId: game.id, decision: Number(to) }, engine: { ...version },
      };
      fork.choices = game.choices.slice(0, Math.max(0, Number(to)));
      store.games.push(fork);
      const result = await runGame(fork, { choices: fork.choices });
      return send(response, 200, { game: gameSummary(fork), result });
    }
    if (method === 'POST' && parts[3] === 'act') {
      const input = await body(request);
      const current = await runGame(game);
      let result;
      let correction = null;
      switch (input.action) {
        case 'confirm': {
          if (!current.pending) throw httpError(409, 'Partie nečeká na rozhodnutí');
          result = await runGame(game, { choices: [...game.choices, current.pending.options[current.pending.suggested].id] });
          break;
        }
        case 'correct': {
          if (!current.pending) throw httpError(409, 'Partie nečeká na rozhodnutí');
          const listed = current.pending.options.some((option) => option.id === input.optionId);
          // Vlastní sestava boje (attack:… / block:…): legálnost ověří engine při přehrání.
          const combat = current.pending.combat && /^(attack|block):/.test(String(input.optionId)) && String(input.optionId).startsWith(current.pending.combat.kind);
          if (!listed && !combat) throw httpError(400, 'Taková akce v seznamu enginu není');
          // Oprava na stejný tah, jaký pilot navrhl, by do tréninku přidala šum: to je „Potvrdit tah“.
          const sameMove = (id) => String(id).replace(/:(.*)$/, (_, rest) => `:${rest.split(',').filter(Boolean).sort().join(',')}`);
          if (combat && sameMove(input.optionId) === sameMove(current.pending.options[current.pending.suggested].id)) {
            throw httpError(400, 'Tohle je stejná sestava, jakou navrhl pilot. Pokud s ní souhlasíš, použij „Potvrdit tah“.');
          }
          const before = [...game.choices];
          correction = correctionFrom(game, current, { kind: 'action', optionId: input.optionId, comment: input.comment });
          result = await runGame(game, { choices: [...before, input.optionId] });
          if (result.invalidChoice === current.pending.index) {
            await runGame(game, { choices: before });
            throw httpError(400, 'Tahle sestava boje není podle pravidel legální (engine ji odmítl). Zkontroluj, kdo smí koho blokovat, a menace.');
          }
          const played = result.steps[current.pending.index];
          if (!correction.correction && played) correction.correction = { id: played.chosenId, label: played.chosenLabel, target: null, custom: true };
          store.corrections.push(correction);
          save('corrections.json', store.corrections);
          break;
        }
        case 'rules': {
          if (!current.pending) throw httpError(409, 'Partie nečeká na rozhodnutí');
          correction = correctionFrom(game, current, { kind: 'rules', comment: input.comment, expected: input.expected });
          store.corrections.push(correction);
          save('corrections.json', store.corrections);
          result = current;
          break;
        }
        case 'auto': {
          result = await runGame(game, { auto: Math.max(1, Math.min(20, Number(input.count) || 3)) });
          break;
        }
        case 'rewind': {
          const to = Math.max(0, Math.min(game.choices.length, Number(input.to)));
          result = await runGame(game, { choices: game.choices.slice(0, to) });
          break;
        }
        default:
          throw httpError(400, `Neznámá akce ${input.action}`);
      }
      return send(response, 200, { game: gameSummary(game), result, correction });
    }
  }

  if (method === 'POST' && parts[1] === 'corrections' && parts[2]) {
    const correction = store.corrections.find((item) => item.id === parts[2]);
    if (!correction) throw httpError(404, 'Oprava neexistuje');
    if (parts[3] === 'verify') return send(response, 200, { check: await verifyCorrection(correction), correction });
    if (parts[3] === 'status') {
      const { status, note } = await body(request);
      if (!['saved', 'applied'].includes(status)) throw httpError(400, 'Stav je saved nebo applied');
      correction.status = status;
      correction.statusHistory.push({ status, at: new Date().toISOString(), pilot: version.pilot, commit: version.commit, note: note ?? 'ručně' });
      save('corrections.json', store.corrections);
      return send(response, 200, { correction });
    }
  }

  // Vysvětlení karty rovnou ze stolu: založí (nebo najde) položku „Engine neumí vyhodnotit efekt“ a uloží odpověď.
  if (method === 'POST' && parts[1] === 'card-note') {
    const { card, text, type, gameId, decision, round } = await body(request);
    if (!card || !text?.trim()) throw httpError(400, 'Chybí karta nebo vysvětlení');
    const game = gameId ? store.games.find((item) => item.id === gameId) : null;
    const info = [...prepared.values()].flatMap((deck) => deck.cards).find((item) => item.name === card);
    const issue = recordIssue({
      kind: 'engine', card, situation: `Karta v partii: engine ${info?.support === 'none' ? 'kartě nerozumí' : 'hraje jen část textu'}`,
      detail: info?.unread ?? [], question: 'Co má karta udělat a jak se hraje?', decision: decision ?? null, round: round ?? 0, seat: game?.seat ?? null,
    }, game);
    issue.answer = {
      text: text.trim(), type: type === 'strategy' ? 'strategy' : 'rule', at: new Date().toISOString(), fromTable: true,
      ...(type === 'strategy'
        ? { context: { decks: game?.decks.map((deck) => deck.name), seat: game?.seat, round, gameId: game?.id, decision } }
        : { verify: 'pending', oracleText: info?.oracleText ?? null, unread: info?.unread ?? [] }),
    };
    save('issues.json', store.issues);
    return send(response, 200, { issue });
  }

  if (method === 'POST' && parts[1] === 'issues' && parts[2] && parts[3] === 'answer') {
    const issue = store.issues.find((item) => item.id === parts[2]);
    if (!issue) throw httpError(404, 'Položka neexistuje');
    const { text, type } = await body(request);
    if (!text) throw httpError(400, 'Chybí odpověď');
    const occurrence = issue.occurrences.at(-1);
    const game = occurrence ? store.games.find((item) => item.id === occurrence.gameId) : null;
    const info = issue.card && game ? [...prepared.values()].flatMap((deck) => deck.cards).find((card) => card.name === issue.card) : null;
    issue.answer = {
      text, type, at: new Date().toISOString(),
      // Pravidlo: k ověření proti Oracle textu a pravidlům. Strategie: platí v kontextu pozice a balíčku.
      ...(type === 'rule'
        ? { verify: 'pending', oracleText: info?.oracleText ?? null, unread: info?.unread ?? issue.detail }
        : { context: { decks: game?.decks.map((deck) => deck.name), seat: game?.seat, round: occurrence?.round, gameId: game?.id, decision: occurrence?.decision } }),
    };
    save('issues.json', store.issues);
    return send(response, 200, { issue });
  }

  if (method === 'GET' && parts[1] === 'export') {
    const data = exportData();
    save('export-latest.json', data);
    return send(response, 200, data, { 'Content-Disposition': `attachment; filename="pilot-training-${new Date().toISOString().slice(0, 10)}.json"` });
  }

  throw httpError(404, 'Neznámá adresa');
}

// Při startu stáhne status.json od Clauda a pošle, co se mezitím uložilo.
if (syncEnabled) setTimeout(runSync, 1000);

precons = await engine.call('decks');
await engine.call('addCards', { cards: Object.values(store.scryfall).filter(Boolean) });
migrateTextDecks();
for (const entry of store.registry) await completeVersion(entry);

createServer((request, response) => {
  route(request, response).catch((error) => {
    if (!error.status) console.error(error);
    send(response, error.status ?? 500, { error: error.message, fallback: error.fallback ?? false, check: error.check ?? null });
  });
}).listen(port, '127.0.0.1', () => {
  console.log(`Trénink pilota: http://localhost:${port}  (data: ${dataDir}, engine ${version.engine}, pilot ${version.pilot}, commit ${version.commit})`);
});
