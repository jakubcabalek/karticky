const { test } = require('node:test');
const assert = require('node:assert/strict');
const { load, plain } = require('./load.cjs');

class APIError extends Error {}
const Anthropic = Object.assign(function Anthropic() { throw new Error('No real client in tests'); }, { APIError });
const cardText = load('functions/api/card-text.js', {
  dependencies: { '@anthropic-ai/sdk': { default: Anthropic, __esModule: true } },
  globals: { URL, Response, TextEncoder, crypto, JSON, console, fetch: () => { throw new Error('No network in tests'); } },
});

const ORACLE_ID = '4457ed35-7c10-48c8-9776-456485fdf070';
const bolt = { name: 'Lightning Bolt', type_line: 'Instant', oracle_text: 'Lightning Bolt deals 3 damage to any target.' };
const giant = {
  name: 'Bonecrusher Giant // Stomp',
  card_faces: [
    { name: 'Bonecrusher Giant', type_line: 'Creature — Giant', oracle_text: 'Whenever Bonecrusher Giant becomes the target of a spell, Bonecrusher Giant deals 2 damage to that spell\'s controller.' },
    { name: 'Stomp', type_line: 'Instant — Adventure', oracle_text: 'Damage can\'t be prevented this turn. Stomp deals 2 damage to any target.' },
  ],
};
const answer = {
  nameCs: 'Blesk',
  faces: [{ nameCs: 'Blesk', typeLineCs: 'Instant', textCs: 'Blesk způsobí 3 poškození libovolnému cíli.' }],
  explanation: 'Levné a rychlé poškození.',
};

const fakeScryfall = card => async url => {
  assert.match(url, /oracleid%3A/);
  return card ? new Response(JSON.stringify({ data: [card] })) : new Response('{}', { status: 404 });
};
const fakeClient = (reply, calls = []) => ({
  beta: { messages: { create: async params => { calls.push(params); return reply; } } },
});
const reply = (body, extra = {}) => ({ model: 'claude-opus-5-5', stop_reason: 'end_turn', content: [{ type: 'text', text: JSON.stringify(body) }], ...extra });
const request = id => new Request(`https://karticky.test/api/card-text?oracleId=${id}`);

test('oracle ids must be UUIDs', () => {
  assert.equal(cardText.isOracleId(ORACLE_ID), true);
  assert.equal(cardText.isOracleId('bolt'), false);
  assert.equal(cardText.isOracleId(undefined), false);
});

test('a normal card has one face, a two-faced card keeps both in order', () => {
  assert.deepEqual(plain(cardText.cardFaces(bolt)), [{ name: 'Lightning Bolt', typeLine: 'Instant', oracleText: 'Lightning Bolt deals 3 damage to any target.' }]);
  assert.deepEqual(plain(cardText.cardFaces(giant)).map(face => face.name), ['Bonecrusher Giant', 'Stomp']);
});

test('the cache key changes with the Oracle text and the prompt version', async () => {
  const faces = cardText.cardFaces(bolt);
  const hash = await cardText.textHash('Lightning Bolt', faces);
  assert.match(hash, /^[0-9a-f]{16}$/);
  assert.equal(await cardText.textHash('Lightning Bolt', faces), hash);
  assert.notEqual(await cardText.textHash('Lightning Bolt', [{ ...faces[0], oracleText: 'Errata' }]), hash);
  assert.equal(cardText.cacheKey(ORACLE_ID.toUpperCase(), hash), `card-text:v${cardText.PROMPT_VERSION}:${ORACLE_ID}:${hash}`);
});

test('the answer must have one translation per face and an explanation', () => {
  const faces = cardText.cardFaces(giant);
  assert.throws(() => cardText.buildResult({ oracleId: ORACLE_ID, name: giant.name, faces, answer }), /Expected 2 faces/);
  assert.throws(() => cardText.buildResult({ oracleId: ORACLE_ID, name: bolt.name, faces: cardText.cardFaces(bolt), answer: { ...answer, explanation: ' ' } }), /explanation/);
});

test('a translated card is marked as machine translation and stored for everyone', async () => {
  const kv = new Map();
  const env = { ANTHROPIC_API_KEY: 'key', CARD_TEXT: { get: async key => (kv.has(key) ? JSON.parse(kv.get(key)) : null), put: async (key, value) => { kv.set(key, value); } } };
  const pending = [];
  const calls = [];
  const response = await cardText.handle({
    request: request(ORACLE_ID), env, waitUntil: promise => pending.push(promise),
    fetchImpl: fakeScryfall(bolt), client: fakeClient(reply(answer), calls), now: () => new Date('2026-12-09T10:00:00Z'),
  });
  await Promise.all(pending);
  assert.equal(response.status, 200);
  const body = await response.json();
  assert.equal(body.machineTranslated, true);
  assert.equal(body.nameCs, 'Blesk');
  assert.equal(body.faces[0].oracleText, bolt.oracle_text);
  assert.equal(body.faces[0].textCs, answer.faces[0].textCs);
  assert.equal(body.createdAt, '2026-12-09T10:00:00.000Z');
  assert.equal(kv.size, 1);
  assert.equal(calls[0].model, 'claude-opus-5-5');
  assert.equal(calls[0].output_config.format.type, 'json_schema');
  assert.match(calls[0].messages[0].content, /Lightning Bolt deals 3 damage/);

  // Second request: from the store, Claude is not asked again.
  const again = await cardText.handle({ request: request(ORACLE_ID), env, fetchImpl: fakeScryfall(bolt), client: fakeClient(null, calls) });
  assert.equal(calls.length, 1);
  assert.equal((await again.json()).nameCs, 'Blesk');
});

test('errors: bad id, unknown card, no key, refusal', async () => {
  assert.equal((await cardText.handle({ request: request('bolt') })).status, 400);
  assert.equal((await cardText.handle({ request: request(ORACLE_ID), fetchImpl: fakeScryfall(null) })).status, 404);
  assert.equal((await cardText.handle({ request: request(ORACLE_ID), fetchImpl: fakeScryfall(bolt) })).status, 503);
  const refused = await cardText.handle({
    request: request(ORACLE_ID), env: { ANTHROPIC_API_KEY: 'key' }, fetchImpl: fakeScryfall(bolt),
    client: fakeClient(reply({}, { stop_reason: 'refusal', stop_details: { category: null } })),
  });
  assert.equal(refused.status, 502);
});
