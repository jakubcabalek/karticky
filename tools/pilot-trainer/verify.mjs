#!/usr/bin/env node
// Ověření celé smyčky tréninku nad skutečným enginem (bez prohlížeče, přes stejné API jako UI):
// partie → návrh pilota → oprava jinou legální akcí → pokračování z opraveného tahu → návrat před rozhodnutí
// → restart serveru → uložená oprava a export → nepodporovaná karta zapsaná v „K dořešení“.
//
//   node tools/pilot-trainer/verify.mjs [--deckA text:giada-angels] [--deckB precon:TheHostsOfMordor_LTC] [--seed 7]
//
// Spouští vlastní server (port 4799) se stejnými daty jako běžný (PILOT_DATA), takže oprava pak je vidět i v UI.

import { spawn } from 'node:child_process';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const here = dirname(fileURLToPath(import.meta.url));
const option = (name, fallback) => {
  const index = process.argv.indexOf(`--${name}`);
  return index > 0 ? process.argv[index + 1] : fallback;
};
const deckA = option('deckA', 'text:giada-angels');
const deckB = option('deckB', 'precon:TheHostsOfMordor_LTC');
const seed = Number(option('seed', '7'));
const port = Number(option('port', '4799'));
const base = `http://127.0.0.1:${port}`;
const report = [];
const say = (line) => { report.push(line); console.log(line); };

function startServer(extra = []) {
  const child = spawn(process.execPath, [join(here, 'server.mjs'), ...extra], { env: { ...process.env, PORT: String(port) }, stdio: ['ignore', 'pipe', 'inherit'] });
  return new Promise((resolve, reject) => {
    child.stdout.on('data', (chunk) => {
      process.stdout.write(chunk);
      if (String(chunk).includes('Trénink pilota: http')) resolve(child);
    });
    child.on('exit', (code) => reject(new Error(`server skončil (${code})`)));
  });
}

async function api(path, body) {
  const response = await fetch(base + path, body ? { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) } : {});
  const value = await response.json();
  if (!response.ok) throw new Error(`${path}: ${value.error}`);
  return value;
}

const fail = (message) => { say(`❌ ${message}`); process.exitCode = 1; };
const describe = (pending) => {
  const option = pending.options[pending.suggested];
  return `rozhodnutí #${pending.index + 1}, kolo ${pending.round}, tah ${pending.turn} hráče ${pending.view.players[pending.view.activeSeat].name}, ${pending.phase}`;
};

let server = await startServer(process.argv.includes('--no-build') ? ['--no-build'] : []);
try {
  // 1. Partie a návrh pilota.
  let { game, result } = await api('/api/games', { deckA, deckB, seat: 0, seed });
  say(`Partie ${game.id}: ${game.decks.map((deck) => deck.name).join(' vs. ')}, seed ${game.seed}, trénovaný pilot: ${game.decks[0].name}`);
  // Do první volby kouzla, kde má pilot víc kouzel na výběr (auto po jednom rozhodnutí).
  let guard = 0;
  while (result.pending && !(result.pending.kind === 'cast' && result.pending.options.filter((item) => item.id !== 'pass').length >= 2) && guard++ < 60) {
    ({ result } = await api(`/api/games/${game.id}/act`, { action: 'confirm' }));
  }
  if (!result.pending) throw new Error('Partie skončila bez volby mezi dvěma kouzly');
  const pending = result.pending;
  const suggestion = pending.options[pending.suggested];
  const alternative = pending.options.find((item, index) => index !== pending.suggested && item.id !== 'pass' && item.card !== suggestion.card);
  say(`\nRozhodnutí: ${describe(pending)}`);
  say(`Ruka pilota: ${pending.view.players[0].hand.map((card) => card.name).join(', ')}; mana ${pending.view.players[0].manaAvailable} (${pending.view.players[0].manaColors})`);
  say(`Soupeř: ${pending.view.players[1].life} životů, ruka ${pending.view.players[1].handCount} skrytých karet, bojiště: ${pending.view.players[1].battlefield.map((card) => card.name).join(', ') || '—'}`);
  say(`Návrh pilota: ${suggestion.label}${suggestion.target ? ` → cíl ${suggestion.target}` : ''} (skóre ${suggestion.score ?? '—'}; ${suggestion.factors.join(', ')})`);
  say(`Zdůvodnění: ${pending.reason}`);
  say(`Legální možnosti enginu: ${pending.options.map((item) => item.label).join(' | ')}`);
  if (pending.view.players[1].hand != null) fail('Soupeřova ruka je v pohledu vidět');

  // 2. Oprava jinou legální akcí.
  const comment = 'Ten removal si nech na commandera, tuhle bytost můžeme blokovat.';
  const corrected = await api(`/api/games/${game.id}/act`, { action: 'correct', optionId: alternative.id, comment });
  const step = corrected.result.steps[pending.index];
  say(`\nOprava: ${alternative.label} (komentář „${comment}“), oprava ${corrected.correction.id}`);
  if (!step || step.chosenId !== alternative.id || !step.corrected) fail('Opravená akce se nezahrála');
  const turnLog = corrected.result.log.find((turn) => turn.round === pending.round + 1) ?? corrected.result.log.at(-1);
  const played = corrected.result.log.flatMap((turn) => turn.events).some((event) => event.includes(`sesílá ${alternative.card}`));
  say(`Pokračování: krok #${step.index + 1} = „${step.chosenLabel}“ (pilot navrhoval „${step.suggestedLabel}“); v záznamu ${played ? 'je' : 'NENÍ'} „sesílá ${alternative.card}“`);
  if (!played) fail('V záznamu partie chybí seslání opravené karty');
  if (corrected.result.pending) say(`Další rozhodnutí z opraveného stavu: ${describe(corrected.result.pending)} – návrh ${corrected.result.pending.options[corrected.result.pending.suggested].label}`);
  void turnLog;

  // 3. Návrat ke stavu před rozhodnutím (větev partie).
  const fork = await api(`/api/games/${game.id}/fork`, { to: pending.index });
  const again = fork.result.pending;
  const same = again && again.index === pending.index && again.options[again.suggested].id === suggestion.id
    && JSON.stringify(again.options.map((item) => item.id)) === JSON.stringify(pending.options.map((item) => item.id));
  say(`\nNávrat před rozhodnutí #${pending.index + 1}: větev ${fork.game.id} ${same ? 'má stejný stav, stejné možnosti i stejný návrh' : 'SE LIŠÍ'}`);
  if (!same) fail('Přehrání před rozhodnutím nedává stejný stav');

  // 4. Restart serveru: oprava a export zůstanou.
  server.kill();
  await new Promise((resolve) => server.once('exit', resolve));
  server = await startServer(['--no-build']);
  const state = await api('/api/state');
  const saved = state.corrections.find((item) => item.id === corrected.correction.id);
  const exported = await api('/api/export');
  const inExport = exported.corrections.find((item) => item.id === corrected.correction.id);
  say(`\nPo restartu: oprava ${saved ? 'nalezena' : 'CHYBÍ'} (stav „${saved?.status === 'applied' ? 'promítnutá' : 'jen uložená'}“), v exportu ${inExport ? 'je' : 'NENÍ'}`);
  if (!saved || !inExport) fail('Oprava po restartu chybí');
  else {
    const keys = ['decks', 'seed', 'engine', 'pilot', 'replay', 'original', 'correction', 'comment', 'state'];
    const missing = keys.filter((key) => inExport[key] == null);
    say(`Export obsahuje: ${keys.filter((key) => !missing.includes(key)).join(', ')}${missing.length ? `; chybí ${missing.join(', ')}` : ''}`);
    say(`Engine ${inExport.engine.engine} (commit ${inExport.engine.commit}), pilot ${inExport.pilot.version}, replay: seed ${inExport.replay.seed}, ${inExport.replay.choices.length} voleb`);
  }
  const check = await api(`/api/corrections/${corrected.correction.id}/verify`, {});
  say(`Ověření proti aktuálnímu pilotovi: ${check.check.outcome} (pilot teď navrhuje ${check.check.suggestion ?? '—'})`);

  // 5. Nepodporovaná karta: automatické hraní se zastaví a v „K dořešení“ je záznam s odkazem na rozhodnutí.
  let auto = await api(`/api/games/${game.id}`);
  guard = 0;
  while (auto.result.pending && !auto.result.pauseReason && guard++ < 80) {
    auto = await api(`/api/games/${game.id}/act`, { action: 'auto', count: 5 });
  }
  const issues = (await api('/api/state')).issues.filter((issue) => issue.kind === 'engine' && issue.occurrences.some((item) => item.gameId === game.id));
  say(`\nAutomatické hraní: ${auto.result.pauseReason ? `zastaveno – ${auto.result.pauseReason}` : auto.result.finished ? 'partie dohrána' : 'bez zastavení'}`);
  if (issues.length === 0) fail('Žádná nepodporovaná karta nezapsána');
  for (const issue of issues.slice(0, 3)) {
    const occurrence = issue.occurrences.find((item) => item.gameId === game.id);
    say(`K dořešení [engine]: ${issue.card} – ${issue.situation}; otázka: ${issue.question}; odkaz: partie ${occurrence.gameId}, rozhodnutí #${occurrence.decision + 1}, kolo ${occurrence.round}`);
  }
  if (issues[0]) {
    const occurrence = issues[0].occurrences.find((item) => item.gameId === game.id);
    const opened = await api(`/api/games/${game.id}/fork`, { to: occurrence.decision });
    say(`Odkaz otevře stav: ${opened.result.pending ? describe(opened.result.pending) : 'konec partie'}`);
  }
  const data = (await api('/api/state')).issues.filter((issue) => issue.kind === 'data');
  if (data.length) say(`K dořešení [chybí data]: ${data.map((issue) => issue.card).join(', ')}`);
  const unsure = (await api('/api/state')).issues.filter((issue) => issue.kind === 'pilot');
  if (unsure.length) say(`K dořešení [pilot si není jistý]: ${unsure.length}× (např. ${unsure[0].situation})`);
  say(process.exitCode ? '\nVÝSLEDEK: něco selhalo' : '\nVÝSLEDEK: celá smyčka prošla');
} finally {
  server.kill();
}
