const { test } = require('node:test');
const assert = require('node:assert/strict');
const { load, plain } = require('./load.cjs');

const shops = load('functions/api/shop-prices.js', { globals: { URL, encodeURIComponent } });

test('every shop has a search address for the card', () => {
  for (const shop of shops.SHOPS) assert.match(shop.searchUrl('Lightning Bolt'), /^https:\/\/.+Lightning%20Bolt/);
});

test('shops come back as links without offers', () => {
  const links = plain(shops.shopLinks('Sol Ring'));
  assert.deepEqual(links.map(s => s.id), ['cernyrytir', 'najada', 'blacklotus']);
  for (const shop of links) {
    assert.equal(shop.status, 'link');
    assert.deepEqual(shop.offers, []);
  }
  assert.equal(links[0].searchUrl, 'https://cernyrytir.cz/search?q=Sol%20Ring');
});
