// Cloudflare Pages Function: links to Czech shops' card search for a card.
// GET /api/shop-prices?name=Lightning%20Bolt
// → { name, shops: [{ id, name, searchUrl, status: 'link', offers: [] }] }
//
// 9. 12. 2026: shops are no longer fetched. Najada and Blacklotus forbid robots on their search
// (robots.txt), and Černý rytíř is now a JavaScript app whose prices come only from its internal,
// undocumented API. The app shows a "search in shop" link a person opens instead.
// Offers (status 'ok', [{ title, price, currency, inStock, url }]) come back only once a shop
// gives us a product feed or its permission; the response shape stays ready for that.

const CACHE_SECONDS = 24 * 60 * 60;

// Human search pages (checked 9. 12. 2026).
export const SHOPS = [
  { id: 'cernyrytir', name: 'Černý rytíř', searchUrl: name => `https://cernyrytir.cz/search?q=${encodeURIComponent(name)}` },
  { id: 'najada', name: 'Najada', searchUrl: name => `https://www.najada.games/kusove-karty/magic-the-gathering/prodej-kusovek/vyhledavani?q=${encodeURIComponent(name)}` },
  { id: 'blacklotus', name: 'Blacklotus', searchUrl: name => `https://www.blacklotus.cz/vyhledavani/?string=${encodeURIComponent(name)}` },
];

export const shopLinks = name => SHOPS.map(shop => ({ id: shop.id, name: shop.name, searchUrl: shop.searchUrl(name), status: 'link', offers: [] }));

const json = (body, status = 200, maxAge = 0) => new Response(JSON.stringify(body), {
  status,
  headers: {
    'content-type': 'application/json; charset=utf-8',
    'access-control-allow-origin': '*',
    'cache-control': maxAge > 0 ? `public, max-age=${maxAge}` : 'no-store',
  },
});

export const onRequestGet = async ({ request }) => {
  const name = (new URL(request.url).searchParams.get('name') ?? '').trim();
  if (name.length < 2 || name.length > 141) return json({ error: 'Použij ?name=Název karty' }, 400);
  return json({ name, shops: shopLinks(name) }, 200, CACHE_SECONDS);
};
