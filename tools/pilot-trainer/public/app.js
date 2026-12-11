// Trénink pilota – klient. Bez knihoven: stav z /api/state, partie přes /api/games/…
// Stůl je pohled trénovaného hráče: jeho ruka, veřejné zóny obou hráčů; soupeřova ruka jen jako rubem nahoru.

const $ = (selector, root = document) => root.querySelector(selector);
const $$ = (selector, root = document) => [...root.querySelectorAll(selector)];
const state = {
  data: null, game: null, result: null, lastView: null, cards: new Map(), auto: false, busy: false,
  snapshot: null, openGraves: new Set(), import: null,
};

const kindNames = {
  mulligan: 'Mulligan', land: 'Země', cast: 'Kouzlo', pass: 'Předání priority', target: 'Cíl', counter: 'Protikouzlo',
  attack: 'Útok', block: 'Bloky',
};
const issueKinds = [
  ['engine', 'Engine neumí vyhodnotit efekt'],
  ['pilot', 'Pilot si není jistý, jak kartu použít'],
  ['data', 'Chybí data o kartě'],
];
const noReason = 'Pilot důvod neposkytl.';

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
  if (!response.ok) throw Object.assign(new Error(value.error || `HTTP ${response.status}`), value);
  return value;
}

function toast(text) {
  const box = $('#toast');
  box.textContent = text;
  box.hidden = false;
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => { box.hidden = true; }, 5000);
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
    if (state.result) renderDecision();
  }
}

// ---------- Načtení ----------

function allDecks() {
  const { registry, precons } = state.data;
  return [...registry, ...precons];
}

function deckLabel(deck) {
  const commanders = deck.commanders?.length ? ` – ${deck.commanders.join(' + ')}` : '';
  const version = deck.versions?.length > 1 ? ` (v${deck.version})` : '';
  return `${deck.name}${version}${commanders}`;
}

async function refresh() {
  state.data = await api('/api/state');
  const { version, registry, precons, games, corrections, issues, dataDir, lastPair } = state.data;
  $('#version').textContent = `engine ${version.engine}${version.engineDirty ? ' (neuložené změny)' : ''} · pilot ${version.pilot} · commit ${version.commit ?? '?'} (${version.branch ?? '?'})`;
  $('#data-dir').textContent = dataDir;
  const { sync } = state.data;
  $('#sync').innerHTML = !sync?.enabled ? 'Odesílání oprav vypnuté'
    : sync.lastError ? `<span class="bad-text" title="${escape(sync.lastError)}">Opravy se nepodařilo odeslat na GitHub</span>`
    : sync.lastPush ? `Opravy odeslané na GitHub ${new Date(sync.lastPush).toLocaleTimeString('cs-CZ', { hour: '2-digit', minute: '2-digit' })}` : 'Opravy se odešlou na GitHub po uložení';
  $('#corrections-count').textContent = corrections.length || '';
  $('#decks-count').textContent = registry.length || '';
  $('#issues-count').textContent = issues.filter((issue) => !issue.answer).length || '';
  const group = (label, items) => items.length ? `<optgroup label="${escape(label)}">${items.map((deck) =>
    `<option value="${escape(deck.id)}">${escape(deckLabel(deck))}</option>`).join('')}</optgroup>` : '';
  for (const id of ['deckA', 'deckB']) {
    const select = $(`#${id}`);
    const previous = select.value;
    select.innerHTML = group('Moje balíčky (registr)', registry)
      + group('Commander precony', precons.filter((deck) => deck.format === 'commander'))
      + group('Balíčky na 60 karet', precons.filter((deck) => deck.format !== 'commander'));
    if (previous && allDecks().some((deck) => deck.id === previous)) select.value = previous;
  }
  if (!refresh.defaults) {
    refresh.defaults = true;
    const has = (id) => allDecks().some((deck) => deck.id === id);
    if (lastPair && has(lastPair.deckA) && has(lastPair.deckB)) {
      $('#deckA').value = lastPair.deckA;
      $('#deckB').value = lastPair.deckB;
      $('#seat').value = String(lastPair.seat ?? 0);
    } else {
      if (registry[0]) $('#deckA').value = registry[0].id;
      if (has('precon:TheHostsOfMordor_LTC')) $('#deckB').value = 'precon:TheHostsOfMordor_LTC';
    }
  }
  $('#games').innerHTML = '<option value="">—</option>' + games.map((game) =>
    `<option value="${game.id}" ${state.game?.id === game.id ? 'selected' : ''}>${escape(game.id)} · ${escape(game.decks.map((deck) => deck.name).join(' vs. '))} · seed ${game.seed} · ${game.choices.length} rozhodnutí${game.forkOf ? ` (větev z ${game.forkOf.gameId} #${game.forkOf.decision + 1})` : ''}</option>`).join('');
  await checkLaunch();
  if (state.game && state.result) renderHistory();
  renderDecks();
  renderCorrections();
  renderIssues();
  renderReports();
}

// ---------- Spuštění testu ----------

function deckInfo(deck, check) {
  if (!deck) return '';
  const format = check?.format === 'commander' || deck.format === 'commander' ? 'Commander' : '60 karet';
  const count = deck.cardCount != null ? `${deck.cardCount} karet` : '';
  const link = deck.url ? ` · <a href="${escape(deck.url)}" target="_blank" rel="noopener">odkaz</a>` : '';
  return `
    <div class="small"><strong>${escape(deck.name)}</strong> · ${format}${count ? ` · ${count}` : ''}${link}</div>
    <div class="small muted">${deck.commanders?.length ? `Commander: ${escape(deck.commanders.join(' + '))}` : 'bez commandera'}</div>
    ${check?.error ? `<div class="small bad-text">Nejde spustit: ${escape(check.error)}</div>` : ''}
    ${(check?.warnings ?? []).map((warning) => `<div class="small warn-text">⚠ ${escape(warning)}</div>`).join('')}`;
}

async function checkLaunch() {
  const deckA = $('#deckA').value;
  const deckB = $('#deckB').value;
  if (!deckA || !deckB) return;
  const check = await api(`/api/launch-check?deckA=${encodeURIComponent(deckA)}&deckB=${encodeURIComponent(deckB)}`);
  const find = (id) => allDecks().find((deck) => deck.id === id);
  $('#deckA-info').innerHTML = deckInfo(find(deckA), check.A);
  $('#deckB-info').innerHTML = deckInfo(find(deckB), check.B);
  $('#launch').disabled = !check.ok;
}

for (const id of ['deckA', 'deckB']) $(`#${id}`).onchange = () => checkLaunch().catch((error) => toast(error.message));

async function loadCards(game) {
  const { cards } = await api(`/api/game-cards/${game.id}`);
  for (const card of cards) state.cards.set(card.name, card);
}

function show(payload) {
  state.game = payload.game;
  state.result = payload.result;
  state.snapshot = null;
  if (payload.result.pending) state.lastView = payload.result.pending.view;
  else if (payload.result.history?.length) state.lastView = payload.result.history.at(-1).view ?? state.lastView;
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
    // Výběr nahoře ukazuje balíčky otevřené partie (když v registru pořád jsou).
    payload.game.decks.forEach((deck, index) => {
      const select = $(index === 0 ? '#deckA' : '#deckB');
      if ([...select.options].some((option) => option.value === deck.id)) select.value = deck.id;
    });
    $('#seat').value = String(payload.game.seat);
    $('#seed').value = String(payload.game.seed);
    selectTab('game');
    await refresh();
  });
}

// ---------- Karty ----------

const cleanName = (name) => name.replace(/ \(daň.*$/, '');

// Obrázky karet ze serveru (ten je jednou zjistí přes Scryfall /cards/collection a uloží); po načtení se stůl překreslí.
const images = new Map();
const imageRequests = new Set();
async function ensureImages(names) {
  const missing = [...new Set(names.map(cleanName))].filter((name) => name && !images.has(name) && !imageRequests.has(name));
  if (!missing.length) return;
  missing.forEach((name) => imageRequests.add(name));
  try {
    const found = await api('/api/images', { body: { names: missing } });
    for (const [name, image] of Object.entries(found)) images.set(name, image);
    if (state.game) renderTable();
    if (!$('#tab-decks').hidden) renderDecks();
  } catch { /* bez obrázků zůstanou rámečky se jménem */ } finally {
    missing.forEach((name) => imageRequests.delete(name));
  }
}

function imageOf(name) {
  return images.get(cleanName(name))?.normal ?? cardMeta(name)?.image ?? null;
}

function viewNames(view) {
  const names = [];
  for (const player of view.players) {
    for (const card of [...player.battlefield, ...player.lands, ...(player.hand ?? [])]) names.push(card.name);
    names.push(...player.commandZone, ...player.graveyard);
  }
  return [...names, ...view.stack];
}

function cardMeta(name) {
  return state.cards.get(cleanName(name)) ?? state.cards.get(cleanName(name).split(' // ')[0]);
}

/// Jedna karta na stole: obrázek (když je), jinak rámeček se jménem; klepnutá je otočená.
function cardTile(card, { size = 'md', count = 1, highlight = false, targeted = false } = {}) {
  const name = typeof card === 'string' ? card : card.name;
  const meta = cardMeta(name);
  const detail = typeof card === 'string' ? (name.match(/\((daň[^)]*)\)/)?.[1] ?? '') : card.detail ?? '';
  const support = (typeof card === 'string' ? meta?.support : card.support) ?? 'full';
  const tapped = typeof card !== 'string' && card.tapped;
  const pt = detail.match(/^(-?\d+)\/(-?\d+)/)?.[0];
  const badges = detail.split(', ').filter((part) => part && part !== pt && part !== 'klepnutá');
  const image = imageOf(name);
  return `
    <div class="tile ${size} ${tapped ? 'tapped' : ''} ${highlight ? 'highlight' : ''} ${targeted ? 'targeted' : ''} support-${support}" data-card="${escape(cleanName(name))}" data-detail="${escape(detail)}">
      <div class="face ${image ? 'has-image' : 'text-card'}" ${image ? `style="background-image:url('${escape(image)}')"` : ''}>
        ${image ? '' : `<div class="tc-name">${escape(cleanName(name))}</div><div class="tc-cost">${escape(meta?.manaCost ?? '')}</div><div class="tc-type">${escape(meta?.typeLine ?? (detail.includes('žeton') ? 'Žeton' : ''))}</div>`}
        ${pt ? `<div class="pt">${escape(pt)}</div>` : ''}
        ${count > 1 ? `<div class="count-badge">×${count}</div>` : ''}
        ${support !== 'full' ? (explained(name) ? '<div class="support-badge done" title="Vysvětleno, čeká na zapracování do enginu">✓</div>'
          : `<div class="support-badge" title="${support === 'partial' ? 'Engine hraje jen část textu' : 'Engine kartě nerozumí'} – klikni a vysvětli">⚠</div>`) : ''}
        ${badges.length ? `<div class="badges">${badges.map((badge) => `<span>${escape(badge)}</span>`).join('')}</div>` : ''}
      </div>
    </div>`;
}

/// Karta už má vysvětlení od uživatele (položka k dořešení s odpovědí).
function explained(name) {
  return (state.data?.issues ?? []).some((issue) => issue.card === cleanName(name) && issue.answer);
}

/// Klik na kartu, které engine nerozumí (⚠): okno s textem karty a polem pro vysvětlení.
function openExplain(name) {
  const meta = cardMeta(name);
  const issue = (state.data?.issues ?? []).find((item) => item.card === name && item.kind === 'engine');
  const pending = state.result?.pending;
  const box = $('#explain');
  box.innerHTML = `
    <div class="modal-card">
      <div class="modal-head"><strong>${escape(name)}</strong> <span class="muted">${escape(meta?.manaCost ?? '')}</span><button class="link" id="explain-close">Zavřít</button></div>
      <div class="modal-body">
        ${imageOf(name) ? `<img src="${escape(imageOf(name))}" alt="">` : ''}
        <div>
          <div class="muted small">${escape(meta?.typeLine ?? '')}</div>
          ${meta?.oracleText ? `<p class="small oracle">${escape(meta.oracleText)}</p>` : ''}
          <div class="${meta?.support === 'none' ? 'bad-text' : 'warn-text'} small">${meta?.support === 'none' ? 'Engine kartě nerozumí vůbec.' : 'Engine hraje jen část textu.'}</div>
          ${meta?.unread?.length ? `<div class="small">Engine nečte:<ul>${meta.unread.map((line) => `<li>„${escape(line)}“</li>`).join('')}</ul></div>` : ''}
          ${issue?.answer ? `<div class="answer small"><span class="badge good">Už vysvětleno</span> ${escape(issue.answer.text)}</div>` : ''}
          <form id="explain-form">
            <label class="block">Co má karta udělat a jak ji hrát
              <textarea name="text" rows="4" placeholder="Např. Když Holy Cow vstoupí, vyber: 2 životy, nebo vyhoď kartu z ruky soupeře… Hraje se jako instant při útoku soupeře.">${escape(issue?.answer?.text ?? '')}</textarea></label>
            <select name="type"><option value="rule">Jak karta funguje (pravidlo, ověří se proti Oracle textu)</option><option value="strategy">Jak ji pilot má používat (strategie)</option></select>
            <button type="submit" class="primary">Uložit vysvětlení</button>
          </form>
        </div>
      </div>
    </div>`;
  box.hidden = false;
  $('#explain-close').onclick = () => { box.hidden = true; };
  box.onclick = (event) => { if (event.target === box) box.hidden = true; };
  $('#explain-form').onsubmit = (event) => {
    event.preventDefault();
    const form = event.target;
    guarded(async () => {
      await api('/api/card-note', { body: {
        card: name, text: form.text.value, type: form.type.value, gameId: state.game?.id,
        decision: pending?.index ?? null, round: pending?.round ?? state.lastView?.round ?? 0,
      } });
      box.hidden = true;
      toast(`Vysvětlení k ${name} uložené v „K dořešení“.`);
      await refresh();
      if (state.game) renderTable();
    });
  };
}

document.addEventListener('click', (event) => {
  const tile = event.target.closest('.tile.support-partial[data-card], .tile.support-none[data-card]');
  if (!tile || event.target.closest('#explain')) return;
  $('#preview').hidden = true;
  openExplain(tile.dataset.card);
});

function cardBack(size = 'sm', label = '') {
  return `<div class="tile ${size} back"><div class="face back-face">${label ? `<span>${escape(label)}</span>` : ''}</div></div>`;
}

/// Stejné karty (typicky základní země) ve stejném stavu jdou na jednu hromádku s počtem.
function grouped(cards) {
  const groups = [];
  for (const card of cards) {
    const last = groups.find((item) => item.card.name === card.name && item.card.tapped === card.tapped && item.card.detail === card.detail);
    if (last && !card.detail?.includes('/')) last.count += 1;
    else groups.push({ card, count: 1 });
  }
  return groups;
}

function showPreview(target) {
  const box = $('#preview');
  const name = target.dataset.card;
  const meta = cardMeta(name);
  const support = meta?.support === 'partial' ? '<div class="warn-text">⚠ Engine hraje jen část textu.</div>'
    : meta?.support === 'none' ? '<div class="bad-text">⚠ Engine kartě nerozumí.</div>' : '';
  box.innerHTML = `
    ${imageOf(name) ? `<img src="${escape(images.get(name)?.large ?? imageOf(name))}" alt="">` : ''}
    <div class="pv-text">
      <strong>${escape(name)}</strong> <span class="muted">${escape(meta?.manaCost ?? '')}</span>
      <div class="muted small">${escape(meta?.typeLine ?? '')}</div>
      ${target.dataset.detail ? `<div class="small">Teď: ${escape(target.dataset.detail)}</div>` : ''}
      ${meta?.oracleText ? `<p class="small oracle">${escape(meta.oracleText)}</p>` : ''}
      ${support}
      ${meta?.unread?.length ? `<div class="small muted">Engine nečte: ${escape(meta.unread.join(' | '))}</div>` : ''}
      <div class="tiny muted">Data o kartách: Scryfall</div>
    </div>`;
  box.hidden = false;
  const rect = target.getBoundingClientRect();
  const width = box.offsetWidth;
  const left = rect.right + 12 + width < window.innerWidth ? rect.right + 12 : Math.max(8, rect.left - width - 12);
  box.style.left = `${left}px`;
  box.style.top = `${Math.max(8, Math.min(window.innerHeight - box.offsetHeight - 8, rect.top - 40))}px`;
}

document.addEventListener('mouseover', (event) => {
  const target = event.target.closest('[data-card]');
  if (target) showPreview(target);
  else $('#preview').hidden = true;
});

// ---------- Stůl ----------

const phaseTrack = [
  ['mulligan', 'Mulligan'], ['start', 'Začátek tahu'], ['main1', '1. hlavní'], ['attack', 'Útok'], ['block', 'Bloky'],
  ['main2', '2. hlavní'], ['end', 'Konec'],
];

function phaseKey(phase) {
  if (phase === 'mulligan') return 'mulligan';
  if (phase.startsWith('boj: útok')) return 'attack';
  if (phase.startsWith('boj: blok')) return 'block';
  if (phase.startsWith('2.')) return 'main2';
  if (phase.startsWith('1.') || phase.startsWith('hlavní')) return 'main1';
  return null;
}

function renderPlayerArea(player, { mine, active, marks = {} }) {
  const creatures = player.battlefield.filter((card) => /^-?\d+\/-?\d+/.test(card.detail ?? ''));
  const others = player.battlefield.filter((card) => !creatures.includes(card));
  const grave = player.graveyard;
  const handCards = mine
    ? (player.hand ?? []).map((card) => cardTile(card, { size: 'hand', highlight: marks.card === card.name })).join('')
    : Array.from({ length: Math.min(player.handCount, 12) }, () => cardBack('sm')).join('') + (player.handCount > 12 ? `<span class="muted">+${player.handCount - 12}</span>` : '');
  const row = (cards, label, empty) => `
    <div class="bf-row">
      <span class="row-label">${label}</span>
      <div class="cards">${cards.length ? grouped(cards).map(({ card, count }) => cardTile(card, { count, targeted: marks.target === card.name })).join('') : `<span class="empty">${empty}</span>`}</div>
    </div>`;
  // Bytosti v přední řadě, artefakty a enchantmenty vedle nich, země vzadu (u soupeře nahoře).
  const front = `
    <div class="bf-row">
      <span class="row-label">Bytosti a další</span>
      <div class="cards">${creatures.length ? grouped(creatures).map(({ card, count }) => cardTile(card, { count, targeted: marks.target === card.name })).join('') : '<span class="empty">žádné bytosti</span>'}
        ${others.length ? `<span class="row-gap"></span>${grouped(others).map(({ card, count }) => cardTile(card, { count, targeted: marks.target === card.name })).join('')}` : ''}</div>
    </div>`;
  const side = `
    <div class="side-zones">
      <div class="pile">
        <span class="zone-label">Knihovna</span>
        ${cardBack('md', String(player.libraryCount))}
      </div>
      <div class="pile grave">
        <span class="zone-label">Hřbitov (${grave.length})</span>
        <div class="grave-column" title="Nejnovější nahoře">
          ${grave.length ? grave.slice().reverse().map((name, index) => `<div class="grave-card ${index === 0 ? 'newest' : ''}" data-card="${escape(cleanName(name))}">
            ${imageOf(name) ? `<img src="${escape(imageOf(name))}" alt="">` : '<span class="grave-thumb"></span>'}<span>${escape(name)}</span></div>`).join('')
            : '<div class="empty small">prázdný</div>'}
        </div>
      </div>
      <div class="pile">
        <span class="zone-label">Velitel</span>
        ${player.commandZone.length ? player.commandZone.map((name) => cardTile(name, { size: 'md', highlight: marks.card === cleanName(name) })).join('') : '<div class="tile md empty-slot"><div class="face"><small>v zóně není</small></div></div>'}
      </div>
    </div>`;
  const header = `
    <div class="player-bar ${active ? 'active' : ''}">
      <span class="life" title="životy">${player.life}</span>
      <strong>${escape(player.name)}</strong>
      ${mine ? '<span class="badge">trénovaný pilot</span>' : '<span class="badge muted-badge">soupeř</span>'}
      ${active ? '<span class="badge good">na tahu</span>' : ''}
      ${player.poison ? `<span class="stat">☠ ${player.poison} jedu</span>` : ''}
      <span class="stat">mana ${player.manaAvailable}${player.manaColors ? ` ${manaPips(player.manaColors)}` : ''}</span>
      <span class="stat">ruka ${player.handCount}</span>
      ${player.alive ? '' : '<span class="badge bad">vyřazen</span>'}
    </div>`;
  const battlefield = `
    <div class="battlefield">
      ${mine ? front + row(player.lands, 'Země', 'žádné země') : row(player.lands, 'Země', 'žádné země') + front}
    </div>`;
  const hand = `<div class="hand ${mine ? 'mine' : 'theirs'}">${handCards || '<span class="empty">prázdná ruka</span>'}</div>`;
  return mine
    ? `<div class="seat me"><div class="seat-main">${battlefield}${side}</div>${hand}${header}</div>`
    : `<div class="seat opponent">${header}${hand}<div class="seat-main">${battlefield}${side}</div></div>`;
}

function manaPips(colors) {
  return [...colors].map((color) => `<span class="pip pip-${color}">${color}</span>`).join('');
}

function renderTable() {
  const { game, result } = state;
  const step = state.snapshot;
  const view = step?.view ?? result.pending?.view ?? state.lastView;
  const table = $('#table');
  if (!view) { table.innerHTML = '<p class="muted pad">Stůl zatím není k dispozici.</p>'; return; }
  const me = view.players[game.seat];
  const opponents = view.players.filter((player) => player.seat !== game.seat);
  const pending = step ? null : result.pending;
  // Karta z návrhu pilota svítí žlutě, jeho cíl červeně (u historie podle toho, co pilot navrhl).
  const proposed = pending ? pending.options[pending.suggested]
    : step ? { card: step.suggestedId.startsWith('cast:') ? step.suggestedId.slice(5).split(':')[0] : null, target: step.suggestedTarget } : null;
  const marks = { card: proposed?.card ?? null, target: proposed?.target ? proposed.target.replace(/ \([^()]*\)$/, '') : null };
  ensureImages(viewNames(view));
  const current = phaseKey(view.phase);
  table.innerHTML = `
    ${opponents.map((player) => renderPlayerArea(player, { mine: false, active: view.activeSeat === player.seat, marks })).join('')}
    <div class="center-strip">
      <div class="phases">${phaseTrack.map(([key, label]) => `<span class="phase ${key === current ? 'now' : ''}">${label}</span>`).join('')}</div>
      <div class="turn-info">Kolo ${view.round} · tah ${view.turn} hráče <strong>${escape(view.players[view.activeSeat]?.name ?? '')}</strong> · ${escape(view.phase)}
        ${view.monarch != null ? ` · 👑 monarcha: ${escape(view.players[view.monarch].name)}` : ''}</div>
      <div class="stack"><span class="zone-label">Zásobník</span>${view.stack.length ? view.stack.map((name) => cardTile(name, { size: 'sm' })).join('') : '<span class="empty">prázdný</span>'}</div>
    </div>
    ${renderPlayerArea(me, { mine: true, active: view.activeSeat === game.seat, marks })}`;
  const banner = $('#snapshot-banner');
  if (step) {
    banner.hidden = false;
    banner.innerHTML = `Prohlížíš stůl <strong>před rozhodnutím</strong> hráče ${escape(step.player)} · kolo ${step.round} · ${escape(step.phase)}:
      ${escape(kindNames[step.kind] ?? step.kind)} → ${escape(step.chosenLabel)} <button id="back-live">Zpět na aktuální stav</button>`;
    $('#back-live').onclick = () => { state.snapshot = null; renderGame(); };
  } else {
    banner.hidden = true;
  }
}

function renderGame() {
  const { game, result } = state;
  if (!game) return;
  const deckNames = game.decks.map((deck) => `${deck.name}${deck.version ? ` v${deck.version}` : ''}`);
  $('#game-head').innerHTML = `
    <div><strong>${escape(deckNames[0])}</strong> vs. <strong>${escape(deckNames[1])}</strong> · seed ${game.seed} · partie ${escape(game.id)}
    ${game.forkOf ? `<span class="muted">(větev z ${escape(game.forkOf.gameId)}, před rozhodnutím #${game.forkOf.decision + 1})</span>` : ''}</div>
    ${result.finished ? `<div class="banner">Partie skončila: ${result.winner != null ? `vyhrál ${escape(deckNames[result.winner])}` : 'nerozhodně (limit tahů)'}</div>` : ''}`;
  renderTable();
  renderDecision();
  renderHistory();
}

// ---------- Rozhodnutí ----------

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
  const others = pending.options.filter((_, index) => index !== pending.suggested);
  box.innerHTML = `
    <h2>Rozhodnutí #${pending.index + 1} · ${escape(kindNames[pending.kind] ?? pending.kind)}</h2>
    <div class="muted small">${escape(pending.view.players[pending.seat].name)} · tah ${pending.turn} · kolo ${pending.round} · ${escape(pending.phase)}</div>
    ${result.pauseReason ? `<div class="banner warn">Automatické hraní zastaveno. ${escape(result.pauseReason)} – zapsáno v „K dořešení“.</div>` : ''}
    ${result.invalidChoice != null ? `<div class="banner warn">Volba u rozhodnutí #${result.invalidChoice + 1} v téhle verzi enginu neexistuje, partie se zastavila tam.</div>` : ''}
    <div class="proposal">
      <div class="label">Co chce zahrát</div>
      <div class="action">${optionLine(suggestion)}</div>
      ${suggestion.target ? '<div class="muted small">Cíl vybírá engine až při vyhodnocení; tohle je jeho cíl v aktuální pozici.</div>' : ''}
      <div class="label">Proč</div>
      <p class="reason">${escape(pending.reason || noReason)}</p>
      <div class="factors">${suggestion.factors.map((factor) => `<span class="chip">${escape(factor)}</span>`).join('')}</div>
      ${others.length ? `<details class="alts"><summary>Zvažované jiné možnosti (${others.length})</summary>
        ${others.map((option) => `<div class="alt">${optionLine(option)}<div class="small muted">Proč ne: ${escape(option.whyNot ?? noReason)}</div></div>`).join('')}</details>` : ''}
    </div>
    ${pending.combat ? `<div class="small muted">Do boje můžeš zasáhnout: „Opravit tah“ → vlastní sestava ${pending.combat.kind === 'attack' ? 'útočníků' : 'blokařů'}.</div>` : ''}
    <div class="actions">
      <button id="confirm" class="primary">Potvrdit tah</button>
      <button id="fix">Opravit tah</button>
      ${autoButton}
    </div>
    <form id="fix-form" class="fix" hidden>
      <div class="label">Vyber jinou legální akci (${others.length} dalších ze seznamu enginu)</div>
      ${pending.options.map((option, index) => index === pending.suggested ? '' : `
        <label class="option"><input type="radio" name="option" value="${escape(option.id)}"> <span>${optionLine(option)}
        ${option.factors.length ? `<br><small class="muted">${escape(option.factors.join(' · '))}</small>` : ''}</span></label>`).join('')}
      ${pending.combat ? combatBuilder(pending) : ''}
      <label class="option rules"><input type="radio" name="option" value="__rules"> <span><strong>Chyba pravidel</strong> – správná akce v seznamu chybí nebo engine špatně vyhodnocuje efekt</span></label>
      <label class="block" id="expected-wrap" hidden>Očekávaný výsledek podle pravidel
        <textarea name="expected" rows="3" placeholder="Např. Swords to Plowshares má vyhnat bytost a její ovladač získá životy rovné její síle."></textarea></label>
      <label class="block">Proč je tvůj tah lepší (komentář pro pilota)
        <textarea name="comment" rows="3" placeholder="Např. Ten removal si nech na commandera, tuhle bytost můžeme blokovat."></textarea></label>
      <button type="submit" class="primary">Uložit opravu a zahrát</button>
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
  form.addEventListener('change', (event) => {
    if (event.target.matches('[data-combat-unit]')) form.querySelector('input[value="__combat"]').checked = true;
    $('#expected-wrap').hidden = form.option.value !== '__rules';
  });
  form.onsubmit = (event) => {
    event.preventDefault();
    let choice = form.option.value;
    if (!choice) { toast('Vyber akci nebo „Chyba pravidel“.'); return; }
    if (choice === '__combat') choice = combatChoice(pending);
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

// ---------- Vlastní sestava boje ----------

/// „attack:12>1,15>1“ / „block:7>12“ → mapa bytost → cíl.
function parseCombat(id) {
  const map = new Map();
  for (const part of String(id).replace(/^(attack|block):/, '').split(',').filter(Boolean)) {
    const [unit, target] = part.split('>').map(Number);
    map.set(unit, target);
  }
  return map;
}

function combatBuilder(pending) {
  const { combat } = pending;
  const preset = parseCombat(pending.options[pending.suggested].id);
  const attack = combat.kind === 'attack';
  return `
    <div class="option combat-builder">
      <label><input type="radio" name="option" value="__combat"> <strong>Vlastní sestava ${attack ? 'útoku' : 'bloků'}</strong></label>
      ${attack ? '' : `<div class="small muted">Útočí: ${combat.attackers.map((item) => escape(item.name)).join(', ')}${combat.menace.length ? ' · menace: potřebuje aspoň dva blokaře' : ''}</div>`}
      <table class="combat-table">${combat.units.map((unit) => `
        <tr><td data-card="${escape(unit.name)}">${escape(unit.name)} <span class="muted">${unit.power}/${unit.toughness}</span></td>
          <td><select data-combat-unit="${unit.id}">
            <option value="">${attack ? 'neútočí' : 'neblokuje'}</option>
            ${unit.targets.map((target) => `<option value="${target.id}" ${preset.get(unit.id) === target.id ? 'selected' : ''}>${attack ? 'útočí na' : 'blokuje'} ${escape(target.name)}</option>`).join('')}
          </select></td></tr>`).join('')}
      </table>
      <div class="small muted">Engine sestavu ověří podle pravidel; nelegální odmítne a partie zůstane stát.</div>
    </div>`;
}

function combatChoice(pending) {
  const parts = $$('[data-combat-unit]').filter((select) => select.value !== '').map((select) => `${select.dataset.combatUnit}>${select.value}`);
  return `${pending.combat.kind}:${parts.sort().join(',')}`;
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

// ---------- Historie ----------

/// Rozhodnutí obou hráčů proložená automatickými kroky podle pravidel (záznam enginu), po kolech.
function renderHistory() {
  const { result, game } = state;
  const history = result.history ?? [];
  const log = result.log ?? [];
  const corrections = new Map((state.data?.corrections ?? []).filter((item) => item.gameId === game.id && item.kind === 'action').map((item) => [item.decision, item]));
  const stepHtml = (step, position) => {
    const correction = step.watched ? corrections.get(step.index) : null;
    return `
    <div class="step ${step.watched ? 'watched' : 'opponent'} ${step.corrected ? 'corrected' : ''} ${state.snapshot === step ? 'viewing' : ''}">
      <div class="step-head">
        <span class="badge ${step.watched ? '' : 'muted-badge'}">${escape(step.player)}</span>
        <strong>${escape(kindNames[step.kind] ?? step.kind)}</strong>${step.watched ? ` <span class="muted">#${step.index + 1}</span>` : ''}
        <span class="muted small">${escape(step.phase)}</span>
        ${step.corrected ? '<span class="badge warn">opraveno</span>' : ''}
      </div>
      <div><span class="label-inline">Co chce zahrát:</span> ${escape(step.suggestedLabel)}${step.suggestedTarget ? ` <span class="target">→ ${escape(step.suggestedTarget)}</span>` : ''}</div>
      <div class="small"><span class="label-inline">Proč:</span> ${escape(step.reason || noReason)}</div>
      ${step.corrected ? `<div class="fixline"><span class="label-inline">Zahráno místo toho:</span> ${escape(step.chosenLabel)}${correction?.comment ? `<div class="small">„${escape(correction.comment)}“</div>` : ''}</div>` : ''}
      ${step.alternatives?.length ? `<details class="alts small"><summary>Zvažoval i (${step.alternatives.length})</summary>${step.alternatives.map((alt) =>
        `<div>${escape(alt.label)} – <span class="muted">${escape(alt.whyNot ?? noReason)}</span></div>`).join('')}</details>` : ''}
      <div class="step-actions">
        ${step.view ? `<button class="link" data-show="${position}">Ukázat stůl</button>` : ''}
        ${step.watched ? `<button class="link" data-rewind="${step.index}">Vrátit se před toto rozhodnutí</button>` : ''}
      </div>
    </div>`;
  };
  const auto = (text) => `<div class="auto-step">⚙ ${escape(text)}</div>`;
  const event = (text) => `<div class="event">${escape(text)}</div>`;
  const parts = [];
  const mulligans = history.map((step, position) => ({ step, position })).filter(({ step }) => step.round === 0);
  if (mulligans.length) parts.push(`<details open class="round"><summary>Před hrou – mulligan</summary>${mulligans.map(({ step, position }) => stepHtml(step, position)).join('')}</details>`);
  const lastRounds = log.length - 3;
  log.forEach((turn, offset) => {
    const steps = history.map((step, position) => ({ step, position })).filter(({ step }) => step.round === turn.round);
    const lines = [auto('Začátek tahu → odtapnutí permanentů, údržba, lízání karty')];
    turn.events.forEach((text, index) => {
      for (const { step, position } of steps.filter(({ step }) => step.logEvent === index)) lines.push(stepHtml(step, position));
      lines.push(event(text));
    });
    for (const { step, position } of steps.filter(({ step }) => step.logEvent >= turn.events.length)) lines.push(stepHtml(step, position));
    parts.push(`<details class="round" ${offset >= lastRounds ? 'open' : ''}><summary>Kolo ${turn.round} – ${escape(turn.player)} (jeho ${turn.number}. tah)</summary>${lines.join('')}</details>`);
  });
  $('#history').innerHTML = `<h3>Historie partie (${history.length} rozhodnutí obou hráčů)</h3>
    <div class="muted small">⚙ = automatický krok podle pravidel. „Ukázat stůl“ zobrazí bojiště, ruku a hřbitovy v okamžiku rozhodnutí.</div>
    <div class="history-list">${parts.join('') || '<p class="muted">Zatím nic.</p>'}</div>`;
  const list = $('.history-list');
  if (!state.snapshot) list.scrollTop = list.scrollHeight;
  for (const button of $$('[data-rewind]', $('#history'))) {
    button.onclick = () => openGame(state.game.id, Number(button.dataset.rewind));
  }
  for (const button of $$('[data-show]', $('#history'))) {
    button.onclick = () => {
      state.snapshot = history[Number(button.dataset.show)];
      renderTable();
      renderHistoryMarks();
      $('#table').scrollIntoView({ behavior: 'smooth', block: 'start' });
    };
  }
}

function renderHistoryMarks() {
  const history = state.result.history ?? [];
  for (const button of $$('[data-show]', $('#history'))) {
    button.closest('.step').classList.toggle('viewing', history[Number(button.dataset.show)] === state.snapshot);
  }
}

// ---------- Balíčky ----------

function renderDecks() {
  const query = $('#deck-search').value.trim().toLowerCase();
  const list = state.data.registry.filter((deck) => !query
    || deck.name.toLowerCase().includes(query) || deck.commanders.some((name) => name.toLowerCase().includes(query)));
  $('#deck-list').innerHTML = list.length ? list.map((deck) => `
    <article class="item deck-item">
      ${deck.commanders[0] ? cardTile(deck.commanders[0], { size: 'sm' }) : ''}
      <div class="deck-body">
        <div class="item-head"><strong>${escape(deck.name)}</strong> · ${deck.format === 'commander' ? 'Commander' : deck.format === 'duel' ? '60 karet' : 'formát neurčen'}
          · ${deck.cardCount ?? '?'} karet · verze ${deck.version}${deck.versions.length > 1 ? ` z ${deck.versions.length}` : ''}</div>
        <div class="small">${deck.commanders.length ? `Commander: ${escape(deck.commanders.join(' + '))}` : '<span class="muted">bez commandera</span>'}
          ${deck.url ? ` · <a href="${escape(deck.url)}" target="_blank" rel="noopener">${escape(deck.url)}</a>` : ` · <span class="muted">${escape(deck.source?.kind === 'repo' ? 'z repozitáře' : 'vložený text')}</span>`}</div>
        ${deck.unknown?.length ? `<div class="small bad-text">Neznámé karty: ${escape(deck.unknown.join(', '))}</div>` : ''}
        ${deck.warnings.none.length ? `<div class="small warn-text">Engine nerozumí: ${escape(deck.warnings.none.join(', '))}</div>` : ''}
        ${deck.warnings.partial.length ? `<div class="small muted">Engine hraje jen zčásti (${deck.warnings.partial.length}): ${escape(deck.warnings.partial.slice(0, 8).join(', '))}${deck.warnings.partial.length > 8 ? '…' : ''}</div>` : ''}
        <div class="actions">
          <button data-use="${escape(deck.id)}" data-slot="deckA">Použít jako A</button>
          <button data-use="${escape(deck.id)}" data-slot="deckB">Použít jako B</button>
          <button data-reimport="${escape(deck.registryId)}">Nová verze</button>
          <button class="danger-outline" data-delete="${escape(deck.registryId)}">Smazat</button>
        </div>
      </div>
    </article>`).join('') : `<p class="muted">${query ? 'Nic neodpovídá hledání.' : 'Registr je prázdný. Importuj balíček.'}</p>`;
  for (const button of $$('[data-use]')) {
    button.onclick = () => {
      $(`#${button.dataset.slot}`).value = button.dataset.use;
      selectTab('game');
      checkLaunch().catch((error) => toast(error.message));
    };
  }
  // Mazání na dvě kliknutí (bez dialogu prohlížeče).
  for (const button of $$('[data-delete]')) {
    button.onclick = () => {
      if (!button.dataset.armed) {
        button.dataset.armed = '1';
        button.textContent = 'Opravdu smazat? Klikni znovu';
        setTimeout(() => { delete button.dataset.armed; button.textContent = 'Smazat'; }, 4000);
        return;
      }
      guarded(async () => {
        const deck = state.data.registry.find((item) => item.registryId === button.dataset.delete);
        await api(`/api/registry/${encodeURIComponent(button.dataset.delete)}/delete`, { body: {} });
        for (const id of ['deckA', 'deckB']) if ($(`#${id}`).value === deck.id) $(`#${id}`).value = '';
        toast(`Balíček ${deck.name} smazán. Uložené partie a opravy s ním zůstaly.`);
        await refresh();
      });
    };
  }
  for (const button of $$('[data-reimport]')) {
    button.onclick = () => {
      const deck = state.data.registry.find((item) => item.registryId === button.dataset.reimport);
      openImport({ target: deck.registryId, input: deck.url ?? '' });
    };
  }
}

$('#deck-search').oninput = () => renderDecks();
$('#import-open').onclick = () => openImport({});

function openImport({ target = null, input = '' }) {
  state.import = { target, stage: 'input', input, error: null };
  renderImport();
  $('#import').scrollIntoView({ behavior: 'smooth' });
}

function renderImport() {
  const box = $('#import');
  const imp = state.import;
  if (!imp) { box.hidden = true; return; }
  box.hidden = false;
  const targetDeck = imp.target ? state.data.registry.find((deck) => deck.registryId === imp.target) : null;
  if (imp.stage === 'input') {
    box.innerHTML = `
      <h2>${targetDeck ? `Nová verze: ${escape(targetDeck.name)}` : 'Importovat balíček'}</h2>
      <p class="small muted">Vlož veřejný odkaz (Archidekt nebo Moxfield) nebo celý decklist, např. „1 Sol Ring“ na řádek. Nebo nahraj .txt.</p>
      <textarea id="import-input" rows="8" placeholder="https://archidekt.com/decks/…  nebo  1 Sol Ring">${escape(imp.input)}</textarea>
      ${imp.error ? `<div class="banner warn">${escape(imp.error)}${imp.fallback ? '<br><strong>Vlož místo odkazu textový export decklistu.</strong>' : ''}</div>` : ''}
      <div class="actions">
        <button id="import-load" class="primary">Načíst náhled</button>
        <label class="button">Nahrát .txt <input id="import-file" type="file" accept=".txt,text/plain" hidden></label>
        <button id="import-cancel">Zrušit</button>
      </div>`;
    const load = (input, fileName) => guarded(async () => {
      imp.input = input;
      try {
        const preview = await api('/api/import/preview', { body: { input, fileName } });
        Object.assign(imp, { stage: 'preview', error: null, ...preview, omitted: new Set(), fixes: {}, format: preview.preview.format ?? '', commander: '' });
        if (!imp.target && preview.existing?.length) imp.target = null;
      } catch (error) {
        imp.error = error.message;
        imp.fallback = error.fallback;
      }
      renderImport();
    });
    $('#import-load').onclick = () => load($('#import-input').value);
    $('#import-file').onchange = async (event) => {
      const file = event.target.files[0];
      if (file) load(await file.text(), file.name);
    };
    $('#import-cancel').onclick = () => { state.import = null; renderImport(); };
    return;
  }
  const { preview, warnings } = imp;
  const sections = [['commander', 'Commander'], ['main', 'Hlavní balíček'], ['sideboard', 'Sideboard (nehraje se)'], ['maybeboard', 'Maybeboard (nehraje se)'], ['tokens', 'Tokeny (nehrají se)'], ['other', 'Další sekce (nehrají se)']];
  const bad = [...preview.lines.filter((line) => !line.known), ...preview.unreadable];
  const supportMark = (line) => !line.known ? '<span class="badge bad">neznámá</span>' : line.support === 'none' ? '<span class="badge warn">engine nerozumí</span>' : line.support === 'partial' ? '<span class="badge muted-badge">zčásti</span>' : '';
  box.innerHTML = `
    <h2>Náhled importu</h2>
    <div class="grid2">
      <label class="block">Název <input id="imp-name" value="${escape(imp.name)}"></label>
      <div class="small muted">${imp.source.kind === 'link' ? `Zdroj: <a href="${escape(imp.source.url)}" target="_blank" rel="noopener">${escape(imp.source.url)}</a>` : imp.source.kind === 'file' ? `Soubor ${escape(imp.source.fileName)}` : 'Vložený text'}</div>
    </div>
    <div class="grid2">
      <label class="block">Formát
        <select id="imp-format">
          <option value="" ${!imp.format ? 'selected' : ''}>— vyber —</option>
          <option value="commander" ${imp.format === 'commander' ? 'selected' : ''}>Commander</option>
          <option value="duel" ${imp.format === 'duel' ? 'selected' : ''}>60 karet (duel)</option>
        </select>
        <span class="small muted">${escape(preview.formatNote ?? '')}</span>
      </label>
      ${imp.format === 'commander' && !preview.commanders.length ? `
        <label class="block">Commander (v decklistu není označený)
          <select id="imp-commander"><option value="">— vyber —</option>${preview.commanderCandidates.map((name) => `<option ${imp.commander === name ? 'selected' : ''}>${escape(name)}</option>`).join('')}</select></label>`
        : `<div class="small">${preview.commanders.length ? `Commander: <strong>${escape(preview.commanders.join(' + '))}</strong>` : ''}</div>`}
    </div>
    <div class="small">Počty: ${Object.entries(preview.counts).map(([key, value]) => `${escape(sections.find(([id]) => id === key)?.[1] ?? key)} ${value}`).join(' · ')}</div>
    ${bad.length ? `<div class="banner warn">Nerozpoznané řádky (${bad.length}): oprav název, nebo řádek vědomě vynech.
      ${bad.map((line) => `<div class="fix-row"><code>${escape(line.raw)}</code>
        <input data-fix-row="${line.row}" value="${escape(imp.fixes[line.row] ?? line.raw)}">
        <label><input type="checkbox" data-omit-row="${line.row}" ${imp.omitted.has(line.row) ? 'checked' : ''}> vynechat</label></div>`).join('')}
      <button id="imp-recheck">Zkontrolovat opravy</button></div>` : ''}
    ${warnings.none.length || warnings.partial.length ? `<div class="small warn-text">Engine je zná, ale neumí odehrát celé: ${escape([...warnings.none, ...warnings.partial].join(', '))}. Uložit jde i tak.</div>` : ''}
    <div class="sections">${sections.map(([key, title]) => {
      const lines = preview.lines.filter((line) => line.section === key);
      return lines.length ? `<div class="section"><div class="label">${title} (${lines.reduce((sum, line) => sum + line.quantity, 0)})</div>${lines.map((line) => `<div class="small">${line.quantity} ${escape(line.name)} ${supportMark(line)}</div>`).join('')}</div>` : '';
    }).join('')}</div>
    ${imp.existing?.length ? `<div class="banner">Tenhle odkaz už v registru je: ${imp.existing.map((deck) => `<label><input type="radio" name="imp-target" value="${escape(deck.id)}" ${imp.target === deck.id ? 'checked' : ''}> uložit jako novou verzi „${escape(deck.name)}“ (teď ${deck.versions} verzí)</label>`).join(' ')}
      <label><input type="radio" name="imp-target" value="" ${!imp.target ? 'checked' : ''}> uložit jako samostatný balíček</label></div>` : ''}
    <div class="actions">
      <button id="imp-save" class="primary">${imp.target ? 'Uložit novou verzi' : 'Uložit do registru'}</button>
      <button id="imp-back">Zpět</button>
    </div>`;
  $('#imp-format').onchange = (event) => { imp.format = event.target.value; imp.name = $('#imp-name').value; renderImport(); };
  if ($('#imp-commander')) $('#imp-commander').onchange = (event) => { imp.commander = event.target.value; };
  $('#imp-name').oninput = (event) => { imp.name = event.target.value; };
  for (const input of $$('[data-fix-row]')) input.oninput = () => { imp.fixes[input.dataset.fixRow] = input.value; };
  for (const box2 of $$('[data-omit-row]')) box2.onchange = () => { if (box2.checked) imp.omitted.add(Number(box2.dataset.omitRow)); else imp.omitted.delete(Number(box2.dataset.omitRow)); };
  for (const radio of $$('[name="imp-target"]')) radio.onchange = () => { imp.target = radio.value || null; renderImport(); };
  const fixedText = () => imp.text.split('\n').map((line, row) => imp.fixes[row] ?? line).join('\n');
  if ($('#imp-recheck')) $('#imp-recheck').onclick = () => guarded(async () => {
    const source = imp.source;
    const preview2 = await api('/api/import/preview', { body: { input: fixedText() } });
    Object.assign(imp, { text: preview2.text, preview: preview2.preview, warnings: preview2.warnings, fixes: {}, source });
    renderImport();
  });
  $('#imp-back').onclick = () => { imp.stage = 'input'; renderImport(); };
  $('#imp-save').onclick = () => guarded(async () => {
    const { deck } = await api('/api/import/save', { body: {
      name: $('#imp-name').value, text: fixedText(), source: imp.source, format: imp.format,
      commanders: imp.commander ? [imp.commander] : [], omitted: [...imp.omitted], target: imp.target,
    } });
    state.import = null;
    renderImport();
    toast(`Uloženo: ${deck.name} (verze ${deck.version}, ${deck.cardCount} karet)`);
    await refresh();
  });
}

// ---------- Opravy ----------

function renderCorrections() {
  const list = state.data.corrections;
  const current = state.data.version.pilot;
  $('#corrections').innerHTML = list.length ? list.map((item) => {
    const applied = item.status === 'applied';
    const remote = state.data.sync?.status?.corrections?.[item.id];
    const appliedIn = applied ? item.statusHistory.filter((entry) => entry.status === 'applied').at(-1) : null;
    return `
    <article class="item">
      <div class="item-head">
        <span class="badge ${applied ? 'good' : 'warn'}">${applied ? `Promítnutá do pilota ${escape(appliedIn?.pilot ?? '')}` : 'Jen uložená'}</span>
        <span class="badge">${item.kind === 'rules' ? 'Chyba pravidel' : 'Jiná akce'}</span>
        ${remote ? `<span class="badge ${remote.state === 'merged' ? 'good' : ''}">${escape(({ 'in-pr': 'Zapracovává se', merged: 'Zapracováno v enginu', wontfix: 'Nezapracuje se' })[remote.state] ?? remote.state)}${remote.pr ? ` · <a href="https://github.com/jakubcabalek/karticky/pull/${remote.pr}" target="_blank" rel="noopener">PR ${remote.pr}</a>` : ''}</span>${remote.note ? ` <span class="small muted">${escape(remote.note)}</span>` : ''}` : ''}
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
        <div class="item-head">${issue.card ? `<strong>${escape(issue.card)}</strong> · ` : ''}${escape(issue.situation)}
          ${(() => { const remote = state.data.sync?.status?.issues?.[issue.id]; return remote ? `<span class="badge ${remote.state === 'merged' ? 'good' : ''}">${escape(({ 'in-pr': 'Zapracovává se', merged: 'Engine už kartu umí', wontfix: 'Nezapracuje se' })[remote.state] ?? remote.state)}${remote.pr ? ` · <a href="https://github.com/jakubcabalek/karticky/pull/${remote.pr}" target="_blank" rel="noopener">PR ${remote.pr}</a>` : ''}</span>` : ''; })()}</div>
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

// ---------- Autoplay a bug reporty ----------

function renderAutoplayStatus(status) {
  const running = status?.running;
  $('#autoplay-start').hidden = !!running;
  $('#autoplay-stop').hidden = !running;
  $('#autoplay-status').innerHTML = running
    ? `Hraje se ${status.done + 1}. z ${status.total}${status.current ? `: ${escape(status.current)}` : ''} …`
    : status?.error ? `<span class="bad-text">Chyba: ${escape(status.error)}</span>`
    : status?.total ? `Hotovo ${status.done} z ${status.total} partií.` : '';
}

function renderReports() {
  const reports = state.data.bugreports ?? [];
  $('#reports-count').textContent = '';
  renderAutoplayStatus(state.data.autoplay);
  $('#reports').innerHTML = reports.length ? reports.map((report) => {
    const problems = report.engineIssues.length + report.pilotIssues.length + report.dataIssues.length + report.suspicious.length;
    return `
    <article class="item report">
      <div class="item-head">
        <span class="badge ${problems ? 'warn' : 'good'}">${problems ? `${problems} nálezů` : 'bez nálezů'}</span>
        <strong>${escape(report.decks.map((deck) => deck.name).join(' vs. '))}</strong>
        · seed ${report.seed} · ${report.rounds} kol · ${report.finished ? (report.winner ? `vyhrál ${escape(report.winner)}` : 'remíza (limit tahů)') : 'nedohráno'}
        <span class="muted small">${new Date(report.at).toLocaleString('cs-CZ')}</span>
      </div>
      ${report.engineIssues.length ? `<div class="small"><span class="label-inline">Engine neumí:</span> ${report.engineIssues.map((issue) => `${escape(issue.card)}${issue.new ? ' <span class="badge warn">nové</span>' : ''}`).join(', ')}</div>` : ''}
      ${report.dataIssues.length ? `<div class="small"><span class="label-inline">Chybí data:</span> ${escape(report.dataIssues.join(', '))}</div>` : ''}
      ${report.pilotIssues.length ? `<div class="small"><span class="label-inline">Pilot si nebyl jistý:</span> ${report.pilotIssues.map((issue) => escape(issue.situation)).join(' · ')}</div>` : ''}
      ${report.suspicious.length ? `<details class="small"><summary>Podezřelé situace (${report.suspicious.length})</summary><ul>${report.suspicious.map((note) => `<li>${escape(note)}</li>`).join('')}</ul></details>` : ''}
      <div class="actions"><button data-open-report="${escape(report.gameId)}">Otevřít partii a projít ji</button></div>
    </article>`;
  }).join('') : '<p class="muted">Zatím žádné reporty. Spusť autoplay.</p>';
  for (const button of $$('[data-open-report]')) button.onclick = () => openGame(button.dataset.openReport);
}

async function pollAutoplay() {
  const status = await api('/api/autoplay');
  renderAutoplayStatus(status);
  if (status.running) {
    if (status.done !== pollAutoplay.lastDone) { pollAutoplay.lastDone = status.done; await refresh(); }
    setTimeout(pollAutoplay, 2000);
  } else {
    pollAutoplay.lastDone = null;
    await refresh();
  }
}

$('#autoplay-form').onsubmit = (event) => {
  event.preventDefault();
  const form = event.target;
  guarded(async () => {
    await api('/api/autoplay', { body: { count: form.count.value, mode: form.mode.value, deckA: $('#deckA').value, deckB: $('#deckB').value, seat: $('#seat').value } });
    pollAutoplay();
  });
};
$('#autoplay-stop').onclick = () => guarded(async () => { renderAutoplayStatus(await api('/api/autoplay/stop', { body: {} })); });

// ---------- Záložky a start ----------

function selectTab(name) {
  for (const button of $$('[data-tab]')) button.setAttribute('aria-selected', String(button.dataset.tab === name));
  for (const section of $$('.tab')) section.hidden = section.id !== `tab-${name}`;
}

for (const button of $$('[data-tab]')) button.onclick = () => selectTab(button.dataset.tab);

$('#new-game').onsubmit = (event) => {
  event.preventDefault();
  const form = event.target;
  guarded(async () => {
    try {
      const payload = await api('/api/games', { body: { deckA: form.deckA.value, deckB: form.deckB.value, seat: form.seat.value, seed: form.seed.value } });
      await loadCards(payload.game);
      show(payload);
    } catch (error) {
      if (error.check) {
        const find = (id) => allDecks().find((deck) => deck.id === id);
        $('#deckA-info').innerHTML = deckInfo(find(form.deckA.value), error.check.A);
        $('#deckB-info').innerHTML = deckInfo(find(form.deckB.value), error.check.B);
      }
      throw error;
    }
    await refresh();
  });
};

$('#games').onchange = (event) => { if (event.target.value) openGame(event.target.value); };

refresh().then(() => { if (state.data.autoplay?.running) pollAutoplay(); }).catch((error) => toast(error.message));
