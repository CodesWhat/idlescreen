import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';

const read = name => readFile(new URL(`../dist/${name}`, import.meta.url), 'utf8');
const [page, index, sitemap] = await Promise.all(['404.html', 'index.html', 'sitemap.xml'].map(read));
const footer = html => html.slice(html.indexOf('<footer'), html.indexOf('</footer>'))
  .replaceAll('href="./"', 'href="/"').replaceAll('src="./', 'src="/');

test('the 404 page is kept out of search engines and the sitemap', () => {
  assert.match(page, /<meta name="robots" content="noindex">/);
  assert.doesNotMatch(page, /rel="canonical"/);
  assert.doesNotMatch(sitemap, /404/);
});

test('the 404 page links home and to the docs', () => {
  assert.match(page, /<h1 [^>]*>Page not found<\/h1>/);
  assert.match(page, /href="\/">Go to the home page</);
  assert.match(page, /href="\/docs">Read the docs</);
});

test('the 404 page loads everything from the root, with nothing inline', () => {
  // It is served at any depth, so a relative address would break.
  assert.doesNotMatch(page, /\s(?:href|src)="(?!\/|https:|#)/);
  assert.doesNotMatch(page, /<style\b|\sstyle="|\son[a-z]+="/);
  for (const [, attributes] of page.matchAll(/<script\b([^>]*)>/g)) assert.match(attributes, /src=/);
  assert.doesNotMatch(page, /—/);
});

test('the 404 page carries the landing page footer', () => {
  assert.equal(footer(page), footer(index));
});
