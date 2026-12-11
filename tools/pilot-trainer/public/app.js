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
  const { version, games, corrections, issues, dataDir } = state.data;
  // Server s registrem balíčků posílá vlastní balíčky v `registry` (id reg:…) a precony zvlášť.
  const decks = state.data.decks ?? [
    ...(state.data.registry ?? []).map((deck) => ({ ...deck, kind: 'text' })),
    ...(state.data.precons ?? []),
  ];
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
    const giada = decks.find((deck) => deck.id === 'text:giada-angels' || deck.id === 'reg:giada-angels');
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
  ensureImages([...state.cards.keys()]);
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

// ---------- Herní stůl ----------

const images = new Map();
const imageRequests = new Set();

// Obrázky karet ze serveru (ten je jednou stáhne ze Scryfallu a uloží); po načtení se stůl překreslí.
async function ensureImages(names) {
  const missing = [...new Set(names)].filter((name) => name && !images.has(name) && !imageRequests.has(name));
  if (!missing.length) return;
  missing.forEach((name) => imageRequests.add(name));
  try {
    const found = await api('/api/images', { body: { names: missing } });
    for (const [name, image] of Object.entries(found)) images.set(name, image);
    renderGame();
  } catch { /* bez obrázků zůstanou rámečky se jménem */ } finally {
    missing.forEach((name) => imageRequests.delete(name));
  }
}

const baseName = (name) => String(name).replace(/ \(daň.*$/, '');
// Jméno hráče bez dovětku v závorce („Giada – andělé (Jakubův balíček, …)“ → „Giada – andělé“).
const shortName = (name) => String(name).replace(/ \([^()]*\)$/, '');
function shortenNames(text, view) {
  return view.players.reduce((value, player) => value.split(player.name).join(shortName(player.name)), String(text));
}

// „3/2, klepnutá, nemoc z vyvolání, žeton“ → síla/odolnost, žeton a zbytek jako štítky.
function parseDetail(detail) {
  const parts = (detail ?? '').split(', ').filter(Boolean);
  const pt = parts.find((part) => /^-?\d+\/-?\d+$/.test(part));
  const token = parts.includes('žeton');
  const tags = parts.filter((part) => part !== pt && part !== 'žeton' && part !== 'klepnutá');
  return { pt, token, tags };
}

function isCreature(card) {
  const info = state.cards.get(baseName(card.name));
  return info ? /Creature/.test(info.typeLine) : !!parseDetail(card.detail).pt;
}

function highlightNames() {
  const pending = state.result?.pending;
  if (!pending) return { suggested: null, target: null };
  const option = pending.options[pending.suggested];
  return { suggested: option.card ?? null, target: option.target ? option.target.replace(/ \([^()]*\)$/, '') : null };
}

// Jedna karta na stole: obrázek ze Scryfallu, nebo rámeček se jménem (žetony, karty bez obrázku).
function tableCard(card, size = 'board') {
  const name = baseName(card.name);
  const info = state.cards.get(name);
  const image = images.get(name);
  const { pt, token, tags } = parseDetail(card.detail);
  const marks = highlightNames();
  const classes = ['tcard', `sz-${size}`, card.tapped ? 'tapped' : '', `support-${card.support ?? info?.support ?? 'full'}`,
    marks.suggested === name ? 'suggested' : '', marks.target === name ? 'targeted' : ''].filter(Boolean).join(' ');
  const face = image
    ? `<img src="${escape(image.normal)}" alt="${escape(name)}" loading="lazy">`
    : `<div class="frame ${token ? 'token' : ''}"><div class="fname">${escape(name)}</div><div class="ftype">${escape(info?.typeLine ?? (token ? 'Žeton' : ''))}</div>
       <div class="ftext">${escape((info?.oracleText ?? '').slice(0, 140))}</div></div>`;
  const tax = card.name !== name ? card.name.slice(name.length).trim() : '';
  return `<div class="${classes}" data-name="${escape(name)}" data-detail="${escape(card.detail ?? '')}">
      <div class="inner">${face}
        ${pt ? `<span class="pt">${escape(pt)}</span>` : ''}
        ${card.support && card.support !== 'full' ? `<span class="warn-dot" title="Engine kartu nehraje celou">!</span>` : ''}
      </div>
      ${tags.length || tax || token ? `<div class="tags">${token ? '<span>žeton</span>' : ''}${tags.map((tag) => `<span>${escape(tag)}</span>`).join('')}${tax ? `<span>${escape(tax)}</span>` : ''}</div>` : ''}
    </div>`;
}

// Stejné země vedle sebe do jednoho sloupku (Plains ×5), jako se pokládají na stůl.
function landStacks(lands) {
  const groups = new Map();
  for (const land of lands) {
    const key = `${land.name}|${land.tapped}|${land.detail ?? ''}`;
    if (!groups.has(key)) groups.set(key, []);
    groups.get(key).push(land);
  }
  return [...groups.values()].map((group) => `<div class="stack-pile" style="--n:${group.length}">
      ${group.map((land) => tableCard(land, 'land')).join('')}
      ${group.length > 1 ? `<span class="pile-count">×${group.length}</span>` : ''}
    </div>`).join('');
}

function row(cards, size, empty) {
  return cards.length ? cards.map((card) => tableCard(card, size)).join('') : `<span class="row-empty">${escape(empty)}</span>`;
}

// Hřbitov je veřejná zóna: celý obsah vidí oba hráči (nahoře naposledy odložená karta).
function graveyard(names) {
  if (!names.length) return '<div class="grave-open"><div class="pile-label">Hřbitov 0</div><span class="row-empty">prázdný</span></div>';
  return `<div class="grave-open"><div class="pile-label">Hřbitov ${names.length}</div>
      <div class="grave-cards">${names.slice().reverse().map((name, index) => {
        const image = images.get(baseName(name));
        return `<div class="grave-card ${index === 0 ? 'newest' : ''}" data-name="${escape(baseName(name))}">
          ${image ? `<img src="${escape(image.small ?? image.normal)}" alt="" loading="lazy">` : '<span class="grave-thumb"></span>'}
          <span>${escape(name)}</span></div>`;
      }).join('')}</div></div>`;
}

function sidePiles(player, mine) {
  return `<div class="piles">
      <div class="pile-row">
        ${player.commandZone.length ? `<div class="pile"><div class="pile-label">Velitel</div>${player.commandZone.map((name) => tableCard({ name }, 'pile')).join('')}</div>` : ''}
        <div class="pile"><div class="pile-label">Knihovna ${player.libraryCount}</div><div class="back pile-back"></div></div>
      </div>
      ${graveyard(player.graveyard)}
    </div>`;
}

function playerBar(player, mine, active, hiddenHand = '') {
  return `<div class="pbar ${mine ? 'mine' : ''} ${active ? 'active' : ''}">
      <span class="pname" title="${escape(player.name)}">${escape(shortName(player.name))}</span>
      ${mine ? '<span class="badge">trénovaný pilot</span>' : ''}
      ${active ? '<span class="badge turn-badge">na tahu</span>' : ''}
      <span class="life">❤ ${player.life}</span>
      ${player.poison ? `<span class="poison">☠ ${player.poison}</span>` : ''}
      <span class="mana">mana ${player.manaAvailable}${player.manaColors ? ` <span class="pips">${player.manaColors.split('').map((c) => `<i class="pip pip-${c}">${c}</i>`).join('')}</span>` : ''}</span>
      <span class="muted">ruka ${player.handCount}</span>
      ${player.alive ? '' : '<span class="badge bad">vyřazen</span>'}
      ${hiddenHand}
    </div>`;
}

function renderSide(player, mine, active) {
  const creatures = player.battlefield.filter(isCreature);
  const others = player.battlefield.filter((card) => !isCreature(card));
  const hand = mine
    ? `<div class="hand">${(player.hand ?? []).map((card) => tableCard(card, 'hand')).join('') || '<span class="row-empty">prázdná ruka</span>'}</div>`
    : `<div class="hidden-hand" title="Soupeřova ruka zůstává skrytá">${Array.from({ length: player.handCount }, () => '<div class="back hand-back"></div>').join('')}</div>`;
  const lands = `<div class="row lands">${landStacks(player.lands) || '<span class="row-empty">žádné země</span>'}</div>`;
  // Bytosti v přední řadě, ostatní permanenty (artefakty, enchantmenty …) vedle nich, země vzadu.
  const front = `<div class="row creatures">${row(creatures, 'board', 'žádné bytosti')}${others.length ? `<span class="row-gap"></span>${row(others, 'board', '')}` : ''}</div>`;
  const field = `<div class="field"><div class="rows">${mine ? front + lands : lands + front}</div>${sidePiles(player, mine)}</div>`;
  return mine
    ? `${field}${playerBar(player, mine, active)}${hand}`
    : `${playerBar(player, mine, active, hand)}${field}`;
}

function viewNames(view) {
  const names = [];
  for (const player of view.players) {
    for (const card of [...player.battlefield, ...player.lands, ...(player.hand ?? [])]) names.push(baseName(card.name));
    for (const name of [...player.commandZone, ...player.graveyard]) names.push(baseName(name));
  }
  for (const item of view.stack) names.push(baseName(typeof item === 'string' ? item : item.name));
  return names;
}

function renderGame() {
  const { game, result } = state;
  if (!game) return;
  const view = result.pending?.view ?? state.lastView;
  const deckNames = game.decks.map((deck) => deck.name);
  $('#game-head').innerHTML = `
    <div><strong>${escape(deckNames[0])}</strong> vs. <strong>${escape(deckNames[1])}</strong> · seed ${game.seed} · partie ${escape(game.id)}
    ${game.forkOf ? `<span class="muted">(větev z ${escape(game.forkOf.gameId)}, před rozhodnutím #${game.forkOf.decision + 1})</span>` : ''}</div>
    ${result.finished ? `<div class="banner">Partie skončila: ${result.winner != null ? `vyhrál ${escape(deckNames[result.winner])}` : 'nerozhodně (limit tahů)'}</div>` : ''}`;
  if (view) {
    const me = view.players[game.seat];
    const opponent = view.players[1 - game.seat];
    $('#opponent').innerHTML = renderSide(opponent, false, view.activeSeat === opponent.seat);
    $('#me').innerHTML = renderSide(me, true, view.activeSeat === me.seat);
    $('#middle').innerHTML = `
      <div class="phase-strip">
        <span class="turn-big">Kolo ${view.round} · tah ${view.turn} · na tahu ${escape(shortName(view.players[view.activeSeat].name))}</span>
        <span class="phase-big">${escape(view.phase)}</span>
        ${view.monarch != null ? `<span class="badge">monarcha: ${escape(view.players[view.monarch].name)}</span>` : ''}
      </div>
      <div class="mid-grid">
        <div class="stack-zone"><div class="pile-label">Stack</div>${view.stack.length ? view.stack.map((item) => tableCard(typeof item === 'string' ? { name: item } : item, 'pile')).join('') : '<span class="row-empty">prázdný</span>'}</div>
        <div class="events"><div class="pile-label">Tento tah</div>${view.events.map((event) => `<div>${escape(shortenNames(event, view))}</div>`).join('') || '<span class="muted">—</span>'}</div>
      </div>`;
    ensureImages(viewNames(view));
  }
  $('#log').innerHTML = (result.log ?? []).map((turn) => `
    <div class="log-turn"><strong>Kolo ${turn.round} – ${escape(turn.player)} (tah ${turn.number})</strong>
    ${turn.events.map((event) => `<div>${escape(event)}</div>`).join('')}</div>`).join('');
  renderDecision();
  renderHistory();
}

// Náhled karty při najetí myší: velký obrázek a jak jí engine rozumí.
function showPreview(target) {
  const box = $('#preview');
  const name = target?.dataset.name;
  if (!name) { box.hidden = true; return; }
  const info = state.cards.get(name);
  const image = images.get(name);
  const support = !info ? '' : info.support === 'full' ? '' : info.support === 'partial'
    ? `<div class="pv-warn">⚠ Engine hraje jen část textu.${info.unread?.length ? `<br>Nečte: ${escape(info.unread.join(' | '))}` : ''}</div>`
    : '<div class="pv-warn">⚠ Engine kartě nerozumí.</div>';
  box.innerHTML = `${image ? `<img src="${escape(image.large ?? image.normal)}" alt="">` : ''}
    <div class="pv-text"><strong>${escape(name)}</strong> ${escape(info?.manaCost ?? '')}<br><span class="muted">${escape(info?.typeLine ?? '')}</span>
    ${!image && info?.oracleText ? `<p>${escape(info.oracleText)}</p>` : ''}
    ${target.dataset.detail ? `<div class="muted">${escape(target.dataset.detail)}</div>` : ''}${support}</div>`;
  box.hidden = false;
}
document.addEventListener('mouseover', (event) => showPreview(event.target.closest?.('[data-name]')));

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

document.addEventListener('mousemove', (event) => {
  const box = $('#preview');
  if (box.hidden) return;
  const width = box.offsetWidth, height = box.offsetHeight;
  const left = event.clientX + 20 + width > innerWidth ? event.clientX - width - 20 : event.clientX + 20;
  box.style.left = `${Math.max(8, left)}px`;
  box.style.top = `${Math.max(8, Math.min(innerHeight - height - 8, event.clientY - height / 2))}px`;
});
