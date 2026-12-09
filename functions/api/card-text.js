// Cloudflare Pages Function: Czech translation of a card's rules text and a plain-language
// "Co dělá" explanation, made by Claude from Scryfall's English Oracle text.
// GET /api/card-text?oracleId=<Scryfall oracle id>
// → { oracleId, name, nameCs, faces: [{ name, nameCs, typeLine, typeLineCs, oracleText, textCs }],
//     explanation, machineTranslated: true, model, promptVersion, createdAt }
//
// Every card is translated once for all users: the result is kept by oracle id, prompt version
// and a hash of the Oracle text (a new errata means a new translation). It lives in the KV
// namespace CARD_TEXT when it is bound, otherwise in Cloudflare's edge cache.
// The API key (ANTHROPIC_API_KEY) is a Pages secret and never leaves the server.
// Only cards that exist on Scryfall are translated, so nobody can use this to run their own prompts.

import Anthropic from '@anthropic-ai/sdk';

export const PROMPT_VERSION = 1;
export const MODEL = 'claude-opus-5-5';
const SCRYFALL = 'https://api.scryfall.com';
const USER_AGENT = 'Karticky/0.2 (MTG collection app; +https://karticky-9w4.pages.dev)';
const EDGE_CACHE_SECONDS = 30 * 24 * 60 * 60;
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const isOracleId = value => UUID.test(String(value ?? ''));

const text = value => (typeof value === 'string' ? value.trim() : '');

/** One entry per card face (split, transform, adventure …), or one for a normal card. */
export const cardFaces = card => {
  const faces = Array.isArray(card?.card_faces) && card.card_faces.length ? card.card_faces : [card ?? {}];
  return faces.map(face => ({
    name: text(face.name) || text(card?.name),
    typeLine: text(face.type_line) || (faces.length === 1 ? text(card?.type_line) : ''),
    oracleText: text(face.oracle_text) || (faces.length === 1 ? text(card?.oracle_text) : ''),
  }));
};

/** Short hex hash of what is translated, so a changed Oracle text gets a fresh translation. */
export const textHash = async (name, faces) => {
  const bytes = new TextEncoder().encode(JSON.stringify([name, faces]));
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  return Array.from(digest.slice(0, 8), byte => byte.toString(16).padStart(2, '0')).join('');
};

export const cacheKey = (oracleId, hash) => `card-text:v${PROMPT_VERSION}:${oracleId.toLowerCase()}:${hash}`;

export const SYSTEM_PROMPT = `Jsi zkušený hráč Magic: The Gathering a překladatel do češtiny. Pomáháš českému hráči, který má karty v italštině, němčině a angličtině a chce jim rozumět.

Dostaneš oficiální anglický Oracle text jedné karty (jméno, typový řádek a text pravidel každé strany karty). Vrať:
1. Překlad jména do češtiny (nameCs). Volný, ale věrný smysl a atmosféru; vlastní jména postav a míst (Jace, Urza, Dominaria) nepřekládej.
2. Překlad typového řádku (typeLineCs): Creature = Tvor, Legendary = Legendární, Artifact = Artefakt, Enchantment = Očarování, Land = Země, Basic = Základní, Planeswalker = Planeswalker, Instant = Instant, Sorcery = Sorcery, Battle = Bitva, Tribal/Kindred = Kindred, Equipment = Vybavení, Aura = Aura. Podtypy tvorů přelož (Human Wizard = Člověk Čaroděj), podtypy zemí (Forest, Island …) a planeswalkerů nech anglicky.
3. Překlad textu pravidel (textCs) – přesný, nic nevynechávej ani nepřidávej, zachovej odstavce (\\n). Symboly many a další ({T}, {W}, {2}, {X}, {E} …) nech přesně tak, jak jsou. Klíčová slova schopností přelož a za první výskyt dej anglický originál do závorky, např. „Létání (flying)“, „Dotek smrti (deathtouch)“, „Bdělost (vigilance)“. Herní pojmy: battlefield = bojiště, graveyard = hřbitov, library = knihovna, hand = ruka, exile = vyhoštění / vyhosť, tap/untap = tapni/odtapni, spell = kouzlo, ability = schopnost, counter (žeton) = žeton, counter (zrušit kouzlo) = zruš, token = token, sacrifice = obětuj, draw = lízni si, discard = odhoď, mana value = hodnota many, power/toughness = síla/odolnost, damage = poškození, life = životy, opponent = soupeř, controller = ovládající hráč, end step = konec kola, upkeep = údržba, combat = boj. Oslovuj hráče ve 2. osobě jednotného čísla jako originál („lízni si kartu“).
4. Vysvětlení „Co dělá“ (explanation): 2–4 krátké věty obyčejnou češtinou pro hráče, který kartu drží poprvé. Co karta ve hře udělá, kdy a proč je dobrá, na co si dát pozor. Bez opakování celého textu, bez hodnocení ceny, bez markdownu.

Když karta nemá text pravidel (např. základní země nebo vanilla tvor), textCs nech prázdný a vysvětli, k čemu karta je. Odpovídej jen ve formátu JSON podle schématu.`;

export const RESULT_SCHEMA = {
  type: 'object',
  properties: {
    nameCs: { type: 'string' },
    faces: {
      type: 'array',
      items: {
        type: 'object',
        properties: {
          nameCs: { type: 'string' },
          typeLineCs: { type: 'string' },
          textCs: { type: 'string' },
        },
        required: ['nameCs', 'typeLineCs', 'textCs'],
        additionalProperties: false,
      },
    },
    explanation: { type: 'string' },
  },
  required: ['nameCs', 'faces', 'explanation'],
  additionalProperties: false,
};

export const userPrompt = (name, faces) => JSON.stringify({
  card: name,
  faces: faces.map(face => ({ name: face.name, typeLine: face.typeLine, oracleText: face.oracleText })),
  note: faces.length > 1 ? `Karta má ${faces.length} strany; v poli faces vrať překlad každé strany ve stejném pořadí.` : undefined,
});

/** Joins Claude's answer with the original faces; throws when the answer does not fit the card. */
export const buildResult = ({ oracleId, name, faces, answer, model, createdAt }) => {
  const translated = Array.isArray(answer?.faces) ? answer.faces : [];
  if (translated.length !== faces.length) throw new Error(`Expected ${faces.length} faces, got ${translated.length}`);
  const explanation = text(answer?.explanation);
  if (!explanation) throw new Error('Missing explanation');
  return {
    oracleId,
    name,
    nameCs: text(answer.nameCs) || name,
    faces: faces.map((face, index) => ({
      ...face,
      nameCs: text(translated[index]?.nameCs) || face.name,
      typeLineCs: text(translated[index]?.typeLineCs) || face.typeLine,
      textCs: text(translated[index]?.textCs),
    })),
    explanation,
    machineTranslated: true,
    model,
    promptVersion: PROMPT_VERSION,
    createdAt,
  };
};

const json = (body, status = 200, cacheSeconds = 0) => new Response(JSON.stringify(body), {
  status,
  headers: {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': cacheSeconds ? `public, max-age=${cacheSeconds}` : 'no-store',
    'access-control-allow-origin': '*',
  },
});

const scryfallCard = async (oracleId, fetchImpl) => {
  const query = encodeURIComponent(`oracleid:${oracleId}`);
  const response = await fetchImpl(`${SCRYFALL}/cards/search?q=${query}&unique=cards&include_extras=true`, {
    headers: { accept: 'application/json', 'user-agent': USER_AGENT },
  });
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`Scryfall ${response.status}`);
  const body = await response.json();
  return body?.data?.[0] ?? null;
};

/** Asks Claude for the translation. `client` is an Anthropic client (a fake one in tests). */
export const translate = async (client, name, faces) => {
  const response = await client.beta.messages.create({
    model: MODEL,
    max_tokens: 16000,
    betas: ['server-side-fallback-2026-07-01'],
    fallbacks: 'default',
    output_config: { effort: 'low', format: { type: 'json_schema', schema: RESULT_SCHEMA } },
    system: SYSTEM_PROMPT,
    messages: [{ role: 'user', content: userPrompt(name, faces) }],
  });
  if (response.stop_reason === 'refusal') throw new Error(`Refused: ${response.stop_details?.category ?? 'unknown'}`);
  if (response.stop_reason === 'max_tokens') throw new Error('Answer cut off');
  const answer = response.content.find(block => block.type === 'text')?.text;
  if (!answer) throw new Error('Empty answer');
  return { answer: JSON.parse(answer), model: response.model ?? MODEL };
};

export const handle = async ({ request, env = {}, waitUntil = () => {}, fetchImpl = fetch, client, cache, now = () => new Date() }) => {
  const oracleId = new URL(request.url).searchParams.get('oracleId') ?? '';
  if (!isOracleId(oracleId)) return json({ error: 'Chybí nebo je špatné oracleId.' }, 400);

  let card;
  try {
    card = await scryfallCard(oracleId, fetchImpl);
  } catch {
    return json({ error: 'Scryfall teď neodpovídá, zkus to za chvíli.' }, 502);
  }
  if (!card) return json({ error: 'Karta na Scryfallu není.' }, 404);

  const name = text(card.name);
  const faces = cardFaces(card);
  const key = cacheKey(oracleId, await textHash(name, faces));
  const cacheUrl = `https://card-text.cache/${key}`;

  const stored = env.CARD_TEXT ? await env.CARD_TEXT.get(key, 'json') : null;
  if (stored) return json(stored, 200, 86400);
  const edge = cache ? await cache.match(cacheUrl) : null;
  if (edge) return json(await edge.json(), 200, 86400);

  if (!env.ANTHROPIC_API_KEY) return json({ error: 'Překlad zatím není zapnutý.' }, 503);
  let result;
  try {
    const { answer, model } = await translate(client ?? new Anthropic({ apiKey: env.ANTHROPIC_API_KEY }), name, faces);
    result = buildResult({ oracleId, name, faces, answer, model, createdAt: now().toISOString() });
  } catch (error) {
    console.error('card-text', oracleId, error instanceof Anthropic.APIError ? `${error.status} ${error.message}` : String(error));
    return json({ error: 'Překlad se nepovedl, zkus to za chvíli.' }, 502);
  }

  if (env.CARD_TEXT) waitUntil(env.CARD_TEXT.put(key, JSON.stringify(result)));
  if (cache) waitUntil(cache.put(cacheUrl, json(result, 200, EDGE_CACHE_SECONDS)));
  return json(result, 200, 86400);
};

export const onRequestGet = context => handle({
  request: context.request,
  env: context.env,
  waitUntil: promise => context.waitUntil(promise),
  cache: typeof caches === 'undefined' ? undefined : caches.default,
});
