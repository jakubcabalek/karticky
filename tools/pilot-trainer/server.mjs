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
}

const store = {
  games: load('games.json', []),
  corrections: load('corrections.json', []),
  issues: load('issues.json', []),
  scryfall: load('scryfall-cards.json', {}),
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
  const pilotFiles = ['EngineAI.swift', 'EngineLookahead.swift', 'EnginePilot.swift'].map((name) => join(engineDir, name));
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

function textDecks() {
  const decks = [];
  for (const [dir, source] of [[join(here, 'decks'), 'repo'], [join(dataDir, 'decks'), 'data']]) {
    if (!existsSync(dir)) continue;
    for (const file of readdirSync(dir).filter((name) => name.endsWith('.txt')).sort()) {
      const text = readFileSync(join(dir, file), 'utf8');
      const name = text.match(/^#\s*(.+)$/m)?.[1].trim() ?? file.replace(/\.txt$/, '');
      decks.push({ id: `text:${file.replace(/\.txt$/, '')}`, kind: 'text', name, text, source, textHash: createHash('sha256').update(text).digest('hex').slice(0, 10) });
    }
  }
  return decks;
}

function deckRef(deckId) {
  if (deckId.startsWith('text:')) {
    const deck = textDecks().find((item) => item.id === deckId);
    if (!deck) throw new Error(`Balíček ${deckId} není`);
    return { kind: 'text', name: deck.name, text: deck.text };
  }
  return { kind: 'precon', id: deckId.replace(/^precon:/, '') };
}

function deckSnapshot(deckId) {
  const ref = deckRef(deckId);
  if (ref.kind === 'text') {
    return { id: deckId, name: ref.name, kind: 'text', text: ref.text, textHash: createHash('sha256').update(ref.text).digest('hex').slice(0, 10) };
  }
  const precon = precons.find((item) => item.id === ref.id);
  return { id: deckId, name: precon?.name ?? ref.id, kind: 'precon', preconId: ref.id, dataset: version.decksData };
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
      for (const card of body.data ?? []) store.scryfall[card.name] = card;
      await new Promise((resolve) => setTimeout(resolve, 100));
    } catch (error) {
      console.error(`Scryfall nedostupný (${error.message}); chybějící karty zůstanou v panelu k dořešení.`);
      return false;
    }
  }
  save('scryfall-cards.json', store.scryfall);
  await engine.call('addCards', { cards: Object.values(store.scryfall) });
  return true;
}

const prepared = new Map();

async function prepare(deckId) {
  if (prepared.has(deckId)) return prepared.get(deckId);
  let info = await engine.call('prepare', { deck: deckRef(deckId) });
  if (info.missing.length > 0 && !args.has('--offline')) {
    if (await fetchMissing(info.missing)) info = await engine.call('prepare', { deck: deckRef(deckId) });
  }
  for (const name of info.missing) {
    recordIssue({
      kind: 'data', card: name, situation: `Balíček ${info.name}: karta není v přibalených datech ani ze Scryfallu`,
      detail: [], question: `Jaký je přesný anglický název a Oracle text karty „${name}“?`, decision: null, round: 0, seat: null,
    }, null);
  }
  prepared.set(deckId, info);
  return info;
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

async function runGame(game, { auto = 0, choices = game.choices } = {}) {
  await Promise.all(game.decks.map((deck) => prepare(deck.id)));
  const result = await engine.call('run', {
    decks: game.decks.map((deck) => (deck.kind === 'text' ? { kind: 'text', name: deck.name, text: deck.text } : { kind: 'precon', id: deck.preconId })),
    seed: game.seed, seat: game.seat, choices, auto,
  });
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
  await Promise.all(game.decks.map((deck) => prepare(deck.id)));
  const result = await engine.call('run', {
    decks: game.decks.map((deck) => (deck.kind === 'text' ? { kind: 'text', name: deck.name, text: deck.text } : { kind: 'precon', id: deck.preconId })),
    seed: game.seed, seat: game.seat, choices: game.choices, auto: 0,
  });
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
      version, dataDir,
      decks: [...textDecks().map(({ text, ...deck }) => deck), ...precons.map((deck) => ({ ...deck, id: `precon:${deck.id}`, kind: 'precon' }))],
      games: store.games.map(gameSummary).reverse(),
      corrections: store.corrections.slice().reverse(),
      issues: store.issues.slice().reverse(),
    });
  }

  if (method === 'GET' && parts[1] === 'deck' && parts[2]) {
    return send(response, 200, await prepare(decodeURIComponent(parts[2])));
  }

  if (method === 'POST' && parts[1] === 'decks') {
    const { name, text } = await body(request);
    const safe = String(name || '').trim().replace(/[^\p{L}\p{N} _-]/gu, '').slice(0, 60);
    if (!safe || !text) throw httpError(400, 'Balíček potřebuje jméno a seznam karet');
    writeFileSync(join(dataDir, 'decks', `${safe}.txt`), text);
    prepared.delete(`text:${safe}`);
    return send(response, 200, await prepare(`text:${safe}`));
  }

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
          if (!current.pending.options.some((option) => option.id === input.optionId)) throw httpError(400, 'Taková akce v seznamu enginu není');
          correction = correctionFrom(game, current, { kind: 'action', optionId: input.optionId, comment: input.comment });
          store.corrections.push(correction);
          save('corrections.json', store.corrections);
          result = await runGame(game, { choices: [...game.choices, input.optionId] });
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

precons = await engine.call('decks');
await engine.call('addCards', { cards: Object.values(store.scryfall) });

createServer((request, response) => {
  route(request, response).catch((error) => {
    if (!error.status) console.error(error);
    send(response, error.status ?? 500, { error: error.message });
  });
}).listen(port, '127.0.0.1', () => {
  console.log(`Trénink pilota: http://localhost:${port}  (data: ${dataDir}, engine ${version.engine}, pilot ${version.pilot}, commit ${version.commit})`);
});
