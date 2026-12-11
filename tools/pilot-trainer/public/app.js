// Trénink pilota – klient. Bez knihoven: stav z /api/state, partie přes /api/games/…

const $ = (selector, root = document) => root.querySelector(selector);
const state = { data: null, game: null, result: null, lastView: null, cards: new Map(), auto: false, busy: false };

const kindNames = { land: 'Země', cast: 'Kouzlo', attack: 'Útok', block: 'Bloky' };
const issueKinds = [
  ['engine', 'Engine neumí vyhodnotit efekt'],
  ['pilot', 'Pilot si není jistý, jak kartu použít'],
  ['data', 'Chybí data o kartě'],
];

function escape(text) {
  return String(text ?? '').replace(/[&<>"']/g, (char) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[char]);
}

async function api(path, options = {}) {
  const response = await fetch(path, {
    method: options.body ? 'POST' : 'GET',
    headers: { 'Content-Type': 'application/json' },
    ...options,
    body: options.body ? JSON.stringify(options.body) : undefined,
  });
  const value = await response.json();
  if (!response.ok) throw new Error(value.error || `HTTP ${response.status}`);
  return value;
}

function toast(text) {
  const box = $('#toast');
  box.textContent = text;
  box.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { box.hidden = true; }, 4000);
}

async function guarded(work) {
  if (state.busy) return;
  state.busy = true;
  document.body.classList.add('busy');
  try {
    await work();
  } catch (error) {
    toast(error.message);
    state.auto = false;
  } finally {
    state.busy = false;
    document.body.classList.remove('busy');
    renderDecision();
  }
}

// ---------- Načtení ----------

async function refresh() {
  state.data = await api('/api/state');
  const { version, decks, games, corrections, issues, dataDir } = state.data;
  $('#version').textContent = `engine ${version.engine}${version.engineDirty ? ' (neuložené změny)' : ''} · pilot ${version.pilot} · commit ${version.commit ?? '?'} (${version.branch ?? '?'})`;
  $('#data-dir').textContent = dataDir;
  $('#corrections-count').textContent = corrections.length || '';
  const open = issues.filter((issue) => !issue.answer).length;
  $('#issues-count').textContent = open || '';
  for (const id of ['deckA', 'deckB']) {
    const select = $(`#${id}`);
    if (select.options.length) continue;
    const own = decks.filter((deck) => deck.kind === 'text');
    const commander = decks.filter((deck) => deck.kind === 'precon' && deck.format === 'commander');
    const duel = decks.filter((deck) => deck.kind === 'precon' && deck.format !== 'commander');
    const group = (label, items) => `<optgroup label="${escape(label)}">${items.map((deck) =>
      `<option value="${escape(deck.id)}">${escape(deck.name)}${deck.commanders?.length ? ` – ${escape(deck.commanders.join(' + '))}` : ''}</option>`).join('')}</optgroup>`;
    select.innerHTML = group('Tvoje balíčky', own) + group('Commander precony', commander) + group('Balíčky na 60 karet', duel);
  }
  if (!refresh.defaults) {
    refresh.defaults = true;
    const giada = decks.find((deck) => deck.id === 'text:giada-angels');
    const mordor = decks.find((deck) => deck.id === 'precon:TheHostsOfMordor_LTC');
    if (giada) $('#deckA').value = giada.id;
    if (mordor) $('#deckB').value = mordor.id;
  }
  $('#games').innerHTML = '<option value="">—</option>' + games.map((game) =>
    `<option value="${game.id}" ${state.game?.id === game.id ? 'selected' : ''}>${escape(game.id)} · ${escape(game.decks.map((deck) => deck.name).join(' vs. '))} · seed ${game.seed} · ${game.choices.length} rozhodnutí${game.forkOf ? ` (větev z ${game.forkOf.gameId} #${game.forkOf.decision + 1})` : ''}</option>`).join('');
  renderCorrections();
  renderIssues();
}

async function loadCards(game) {
  for (const deck of game.decks) {
    const info = await api(`/api/deck/${encodeURIComponent(deck.id)}`);
    for (const card of info.cards) state.cards.set(card.name, card);
  }
}

function show(payload) {
  state.game = payload.game;
  state.result = payload.result;
  if (payload.result.pending) state.lastView = payload.result.pending.view;
  $('#game-area').hidden = false;
  $('#empty-game').hidden = true;
  renderGame();
}

async function openGame(id, decision) {
  await guarded(async () => {
    let payload = await api(`/api/games/${id}`);
    if (decision != null && decision < payload.game.choices.length) {
      payload = await api(`/api/games/${id}/fork`, { body: { to: decision } });
      toast(`Nová větev partie ${payload.game.id} ze stavu před rozhodnutím #${decision + 1}`);
    }
    await loadCards(payload.game);
    show(payload);
    selectTab('game');
    await refresh();
  });
}

// ---------- Partie ----------

function cardTitle(name) {
  const card = state.cards.get(name);
  if (!card) return name;
  const support = card.support === 'full' ? '' : card.support === 'partial' ? '\n\n⚠ Engine hraje jen část textu.' : '\n\n⚠ Engine kartě nerozumí.';
  const unread = card.unread?.length ? `\nNečte: ${card.unread.join(' | ')}` : '';
  return `${card.name} ${card.manaCost}\n${card.typeLine}\n\n${card.oracleText}${support}${unread}`;
}

function cardChip(card) {
  const name = typeof card === 'string' ? card : card.name;
  const support = typeof card === 'string' ? state.cards.get(name.replace(/ \(daň.*$/, ''))?.support : card.support;
  return `<span class="card ${card.tapped ? 'tapped' : ''} support-${support ?? 'full'}" title="${escape(cardTitle(name.replace(/ \(daň.*$/, '')))}">${escape(name)}${card.detail ? ` <small>${escape(card.detail)}</small>` : ''}</span>`;
}

function zone(label, cards, empty = '—') {
  return `<div class="zone"><span class="zone-label">${escape(label)}</span>${cards.length ? cards.map(cardChip).join('') : `<span class="muted">${empty}</span>`}</div>`;
}

function renderPlayer(player, mine) {
  return `
    <div class="player-head">
      <strong>${escape(player.name)}</strong>${mine ? ' <span class="badge">trénovaný pilot</span>' : ''}
      <span class="stat">❤ ${player.life}</span>${player.poison ? `<span class="stat">☠ ${player.poison}</span>` : ''}
      <span class="stat">ruka ${player.handCount}</span><span class="stat">knihovna ${player.libraryCount}</span>
      <span class="stat">mana ${player.manaAvailable}${player.manaColors ? ` (${player.manaColors})` : ''}</span>
      ${player.alive ? '' : '<span class="badge bad">vyřazen</span>'}
    </div>
    ${zone('Velitel', player.commandZone, 'na bojišti / jinde')}
    ${zone('Bojiště', player.battlefield)}
    ${zone('Země', player.lands)}
    ${mine ? zone('Ruka', player.hand ?? []) : `<div class="zone"><span class="zone-label">Ruka</span><span class="muted">${player.handCount} skrytých karet</span></div>`}
    ${zone('Hřbitov', player.graveyard)}`;
}

function renderGame() {
  const { game, result } = state;
  if (!game) return;
  const view = result.pending?.view ?? state.lastView;
  const deckNames = game.decks.map((deck) => deck.name);
  $('#game-head').innerHTML = `
    <div><strong>${escape(deckNames[0])}</strong> vs. <strong>${escape(deckNames[1])}</strong> · seed ${game.seed} · partie ${escape(game.id)}
    ${game.forkOf ? `<span class="muted">(větev z ${escape(game.forkOf.gameId)}, před rozhodnutím #${game.forkOf.decision + 1})</span>` : ''}</div>
    ${view ? `<div class="turn">Tah ${view.turn} hráče ${escape(view.players[view.activeSeat].name)} · kolo ${view.round} · <strong>${escape(view.phase)}</strong>${view.monarch != null ? ` · monarcha: ${escape(view.players[view.monarch].name)}` : ''}</div>` : ''}
    ${result.finished ? `<div class="banner">Partie skončila: ${result.winner != null ? `vyhrál ${escape(deckNames[result.winner])}` : 'nerozhodně (limit tahů)'}</div>` : ''}`;
  if (view) {
    const me = view.players[game.seat];
    const opponent = view.players[1 - game.seat];
    $('#opponent').innerHTML = renderPlayer(opponent, false);
    $('#me').innerHTML = renderPlayer(me, true);
    $('#middle').innerHTML = `
      ${zone('Stack', view.stack, 'prázdný')}
      <div class="events"><span class="zone-label">Tento tah</span>${view.events.map((event) => `<div>${escape(event)}</div>`).join('') || '<span class="muted">—</span>'}</div>`;
  }
  $('#log').innerHTML = (result.log ?? []).map((turn) => `
    <div class="log-turn"><strong>Kolo ${turn.round} – ${escape(turn.player)} (tah ${turn.number})</strong>
    ${turn.events.map((event) => `<div>${escape(event)}</div>`).join('')}</div>`).join('');
  renderDecision();
  renderHistory();
}

function optionLine(option) {
  return `${escape(option.label)}${option.target ? ` <span class="target">→ cíl: ${escape(option.target)}</span>` : ''}${option.score != null ? ` <span class="score">${option.score.toFixed(1)}</span>` : ''}`;
}

function renderDecision() {
  const box = $('#decision');
  const { result, game } = state;
  if (!result || !game) { box.innerHTML = ''; return; }
  const pending = result.pending;
  const autoButton = `<button id="auto" class="${state.auto ? 'danger' : ''}">${state.auto ? 'Zastavit' : 'Pokračovat automaticky'}</button>`;
  if (!pending) {
    box.innerHTML = `<h2>Rozhodnutí</h2><p>${result.finished ? 'Partie je u konce.' : 'Partie nečeká na rozhodnutí.'}</p>`;
    return;
  }
  const suggestion = pending.options[pending.suggested];
  box.innerHTML = `
    <h2>Rozhodnutí #${pending.index + 1} · ${escape(kindNames[pending.kind] ?? pending.kind)}</h2>
    <div class="muted small">${escape(pending.view.players[pending.seat].name)} · tah ${pending.turn} · kolo ${pending.round} · ${escape(pending.phase)}</div>
    ${result.pauseReason ? `<div class="banner warn">Automatické hraní zastaveno. ${escape(result.pauseReason)} – zapsáno v „K dořešení“.</div>` : ''}
    ${result.invalidChoice != null ? `<div class="banner warn">Volba u rozhodnutí #${result.invalidChoice + 1} v téhle verzi enginu neexistuje, partie se zastavila tam.</div>` : ''}
    <div class="proposal">
      <div class="label">Návrh pilota</div>
      <div class="action">${optionLine(suggestion)}</div>
      ${suggestion.target ? '<div class="muted small">Cíl vybírá engine až při vyhodnocení; tohle je jeho cíl v aktuální pozici.</div>' : ''}
      <div class="label">Zdůvodnění</div>
      <p class="reason">${escape(pending.reason)}</p>
      <div class="muted small">Pilot text nepíše; zdůvodnění je složené z jeho skóre a faktorů:</div>
      <div class="factors">${suggestion.factors.map((factor) => `<span class="chip">${escape(factor)}</span>`).join('') || '<span class="muted small">faktory nejsou k dispozici</span>'}</div>
    </div>
    <div class="actions">
      <button id="confirm" class="primary">Potvrdit tah</button>
      <button id="fix">Opravit tah</button>
      ${autoButton}
    </div>
    <form id="fix-form" class="fix" hidden>
      <div class="label">Vyber jinou legální akci (${pending.options.length - 1} dalších ze seznamu enginu)</div>
      ${pending.options.map((option, index) => index === pending.suggested ? '' : `
        <label class="option"><input type="radio" name="option" value="${escape(option.id)}"> <span>${optionLine(option)}
        ${option.factors.length ? `<br><small class="muted">${escape(option.factors.join(' · '))}</small>` : ''}</span></label>`).join('')}
      <label class="option rules"><input type="radio" name="option" value="__rules"> <span><strong>Chyba pravidel</strong> – správná akce v seznamu chybí nebo engine špatně vyhodnocuje efekt</span></label>
      <label class="block" id="expected-wrap" hidden>Očekávaný výsledek podle pravidel
        <textarea name="expected" rows="3" placeholder="Např. Swords to Plowshares má vyhnat bytost a její ovladač získá životy rovné její síle."></textarea></label>
      <label class="block">Komentář pro pilota
        <textarea name="comment" rows="3" placeholder="Např. Ten removal si nech na commandera, tuhle bytost můžeme blokovat."></textarea></label>
      <button type="submit" class="primary">Uložit opravu</button>
    </form>`;
  $('#confirm').onclick = () => guarded(async () => {
    show(await api(`/api/games/${game.id}/act`, { body: { action: 'confirm' } }));
  });
  $('#fix').onclick = () => { $('#fix-form').hidden = !$('#fix-form').hidden; };
  $('#auto').onclick = () => {
    if (state.auto) { state.auto = false; renderDecision(); return; }
    state.auto = true;
    autoLoop();
  };
  const form = $('#fix-form');
  form.addEventListener('change', () => {
    $('#expected-wrap').hidden = form.option.value !== '__rules';
  });
  form.onsubmit = (event) => {
    event.preventDefault();
    const choice = form.option.value;
    if (!choice) { toast('Vyber akci nebo „Chyba pravidel“.'); return; }
    guarded(async () => {
      if (choice === '__rules') {
        if (!form.expected.value.trim()) throw new Error('Popiš očekávaný výsledek.');
        const payload = await api(`/api/games/${game.id}/act`, { body: { action: 'rules', comment: form.comment.value, expected: form.expected.value } });
        show(payload);
        toast('Chyba pravidel uložená. Partie čeká na stejném rozhodnutí.');
      } else {
        const payload = await api(`/api/games/${game.id}/act`, { body: { action: 'correct', optionId: choice, comment: form.comment.value } });
        show(payload);
        toast(`Oprava uložená, zahráno: ${payload.correction.correction.label}`);
      }
      await refresh();
    });
  };
}

async function autoLoop() {
  renderDecision();
  while (state.auto) {
    let stop = false;
    await guarded(async () => {
      const payload = await api(`/api/games/${state.game.id}/act`, { body: { action: 'auto', count: 2 } });
      show(payload);
      stop = payload.result.finished || !!payload.result.pauseReason || !payload.result.pending;
    });
    if (stop) state.auto = false;
    await new Promise((resolve) => setTimeout(resolve, 150));
  }
  await refresh();
  renderDecision();
}

function renderHistory() {
  const steps = state.result?.steps ?? [];
  const corrected = new Set(state.data?.corrections.filter((item) => item.gameId === state.game.id).map((item) => item.decision));
  $('#history').innerHTML = `<h3>Rozhodnutí v partii (${steps.length})</h3>` + steps.slice().reverse().map((step) => `
    <div class="step ${step.corrected ? 'corrected' : ''}">
      <div><strong>#${step.index + 1}</strong> kolo ${step.round} · ${escape(step.phase)}
      ${corrected.has(step.index) ? '<span class="badge">oprava</span>' : ''}</div>
      <div>${escape(step.chosenLabel)}</div>
      ${step.corrected ? `<div class="muted small">pilot navrhoval: ${escape(step.suggestedLabel)}</div>` : ''}
      <button class="link" data-rewind="${step.index}">Vrátit se před toto rozhodnutí</button>
    </div>`).join('');
  for (const button of document.querySelectorAll('[data-rewind]')) {
    button.onclick = () => openGame(state.game.id, Number(button.dataset.rewind));
  }
}

// ---------- Opravy ----------

function renderCorrections() {
  const list = state.data.corrections;
  const current = state.data.version.pilot;
  $('#corrections').innerHTML = list.length ? list.map((item) => {
    const applied = item.status === 'applied';
    const appliedIn = applied ? item.statusHistory.filter((entry) => entry.status === 'applied').at(-1) : null;
    return `
    <article class="item">
      <div class="item-head">
        <span class="badge ${applied ? 'good' : 'warn'}">${applied ? `Promítnutá do pilota ${escape(appliedIn?.pilot ?? '')}` : 'Jen uložená'}</span>
        <span class="badge">${item.kind === 'rules' ? 'Chyba pravidel' : 'Jiná akce'}</span>
        <strong>${escape(item.player)}</strong> · ${escape(item.decks.map((deck) => deck.name).join(' vs. '))} · seed ${item.seed} · kolo ${item.round} · ${escape(item.phase)} · rozhodnutí #${item.decision + 1}
      </div>
      <div class="grid2">
        <div><div class="label">Pilot navrhl</div>${optionLine(item.original)}<p class="reason small">${escape(item.original.reason)}</p></div>
        <div><div class="label">${item.kind === 'rules' ? 'Očekávaný výsledek' : 'Oprava'}</div>${item.correction ? optionLine(item.correction) : escape(item.expected)}</div>
      </div>
      ${item.comment ? `<blockquote>${escape(item.comment)}</blockquote>` : ''}
      <div class="muted small">Uloženo ${new Date(item.createdAt).toLocaleString('cs-CZ')} · engine ${escape(item.engine.engine)} · pilot ${escape(item.pilot.version)}${item.pilot.version === current ? ' (aktuální)' : ` (aktuální je ${escape(current)})`} · commit ${escape(item.engine.commit)}
      ${item.lastCheck ? ` · ověřeno ${new Date(item.lastCheck.at).toLocaleString('cs-CZ')}: ${({ applied: 'pilot už volí opravenou akci', unchanged: 'pilot pořád navrhuje původní akci', 'not-reproducible': 'stav se s touto verzí nepřehraje stejně' })[item.lastCheck.outcome]}` : ''}</div>
      <div class="actions">
        <button data-open="${item.gameId}" data-decision="${item.decision}">Otevřít stav před rozhodnutím</button>
        ${item.kind === 'action' ? `<button data-verify="${item.id}">Ověřit proti aktuálnímu pilotovi</button>` : `<button data-mark="${item.id}" data-status="${applied ? 'saved' : 'applied'}">${applied ? 'Označit jako jen uloženou' : 'Označit jako promítnutou'}</button>`}
      </div>
    </article>`;
  }).join('') : '<p class="muted">Zatím žádné opravy.</p>';
  for (const button of document.querySelectorAll('#corrections [data-open]')) {
    button.onclick = () => openGame(button.dataset.open, Number(button.dataset.decision));
  }
  for (const button of document.querySelectorAll('#corrections [data-verify]')) {
    button.onclick = () => guarded(async () => {
      const { check } = await api(`/api/corrections/${button.dataset.verify}/verify`, { body: {} });
      toast(({ applied: 'Promítnutá: aktuální pilot už volí opravenou akci.', unchanged: 'Jen uložená: aktuální pilot pořád navrhuje původní akci.', 'not-reproducible': 'Stav se s touto verzí enginu nepřehrál stejně.' })[check.outcome]);
      await refresh();
    });
  }
  for (const button of document.querySelectorAll('#corrections [data-mark]')) {
    button.onclick = () => guarded(async () => {
      await api(`/api/corrections/${button.dataset.mark}/status`, { body: { status: button.dataset.status } });
      await refresh();
    });
  }
}

// ---------- K dořešení ----------

function renderIssues() {
  const issues = state.data.issues;
  $('#issues').innerHTML = issueKinds.map(([kind, title]) => {
    const items = issues.filter((issue) => issue.kind === kind);
    return `<h2>${escape(title)} <span class="count">${items.filter((item) => !item.answer).length || ''}</span></h2>` + (items.length ? items.map((issue) => `
      <article class="item ${issue.answer ? 'answered' : ''}">
        <div class="item-head">${issue.card ? `<strong>${escape(issue.card)}</strong> · ` : ''}${escape(issue.situation)}</div>
        ${issue.detail?.length ? `<div class="detail">${issue.detail.map((line) => `<div>„${escape(line)}“</div>`).join('')}</div>` : ''}
        <p class="question">${escape(issue.question)}</p>
        <div class="small">${issue.occurrences.length ? issue.occurrences.map((occurrence) => `<button class="link" data-open="${occurrence.gameId}" data-decision="${occurrence.decision}">partie ${escape(occurrence.gameId)} · rozhodnutí #${occurrence.decision + 1} · kolo ${occurrence.round}</button>`).join(' ') : '<span class="muted">při načtení balíčku</span>'}</div>
        ${issue.answer ? `
          <div class="answer"><span class="badge ${issue.answer.type === 'rule' ? 'warn' : 'good'}">${issue.answer.type === 'rule' ? 'Pravidlo – k ověření proti Oracle textu a pravidlům' : 'Strategická rada'}</span>
          <p>${escape(issue.answer.text)}</p>
          ${issue.answer.context ? `<div class="muted small">Platí pro: ${escape((issue.answer.context.decks ?? []).join(' vs. '))}, kolo ${issue.answer.context.round ?? '?'}, partie ${escape(issue.answer.context.gameId ?? '')}</div>` : ''}
          ${issue.answer.oracleText ? `<div class="muted small">Oracle: ${escape(issue.answer.oracleText)}</div>` : ''}</div>` : `
          <form class="answer-form" data-issue="${issue.id}">
            <textarea name="text" rows="2" placeholder="Tvoje odpověď"></textarea>
            <select name="type"><option value="rule">Vysvětluje pravidlo (ověřit proti Oracle textu)</option><option value="strategy">Strategická rada (platí v této pozici a balíčku)</option></select>
            <button type="submit">Uložit odpověď</button>
          </form>`}
      </article>`).join('') : '<p class="muted">Nic.</p>');
  }).join('');
  for (const button of document.querySelectorAll('#issues [data-open]')) {
    button.onclick = () => openGame(button.dataset.open, Number(button.dataset.decision));
  }
  for (const form of document.querySelectorAll('#issues form[data-issue]')) {
    form.onsubmit = (event) => {
      event.preventDefault();
      guarded(async () => {
        await api(`/api/issues/${form.dataset.issue}/answer`, { body: { text: form.text.value, type: form.type.value } });
        await refresh();
      });
    };
  }
}

// ---------- Záložky a start ----------

function selectTab(name) {
  for (const button of document.querySelectorAll('[data-tab]')) button.setAttribute('aria-selected', String(button.dataset.tab === name));
  for (const section of document.querySelectorAll('.tab')) section.hidden = section.id !== `tab-${name}`;
}

for (const button of document.querySelectorAll('[data-tab]')) button.onclick = () => selectTab(button.dataset.tab);

$('#new-game').onsubmit = (event) => {
  event.preventDefault();
  const form = event.target;
  guarded(async () => {
    const payload = await api('/api/games', { body: { deckA: form.deckA.value, deckB: form.deckB.value, seat: form.seat.value, seed: form.seed.value } });
    await loadCards(payload.game);
    show(payload);
    await refresh();
  });
};

$('#games').onchange = (event) => { if (event.target.value) openGame(event.target.value); };

refresh().catch((error) => toast(error.message));
