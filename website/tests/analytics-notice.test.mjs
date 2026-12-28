// Both footers say what analytics records. Keep them in step with dist/analytics-contract.mjs.
// The docs app has no data-cta elements, so its notice doesn't mention clicks.
import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';

const read = async path => (await readFile(new URL(path, import.meta.url), 'utf8')).replace(/\s+/gu, ' ');

test('the landing page footer says what analytics records', async () => {
  const html = await read('../dist/index.html');
  const footer = html.slice(html.indexOf('<footer'), html.indexOf('</footer>'));
  assert.ok(footer.includes("This site uses cookieless analytics to record page views and exits, selected button and link clicks and page performance, with the referring domain and any campaign labels in the address. It's off if your browser sends Do Not Track or Global Privacy Control."));
});

test('the docs footer says what analytics records', async () => {
  const footer = await read('../../docs-site/src/components/footer.tsx');
  assert.ok(footer.includes("This site uses cookieless analytics to record page views and exits and page performance, with the referring domain and any campaign labels in the address. It's off if your browser sends Do Not Track or Global Privacy Control."));
});
