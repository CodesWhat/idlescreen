import assert from 'node:assert/strict';
import test from 'node:test';
import { readFile } from 'node:fs/promises';

const CANONICAL = 'https://idlescreen.codeswhat.com/';
const read = name => readFile(new URL(`../dist/${name}`, import.meta.url), 'utf8');
const html = await read('index.html');

function jsonLd() {
  const blocks = [...html.matchAll(/<script type="application\/ld\+json">([\s\S]*?)<\/script>/g)];
  assert.equal(blocks.length, 1, 'expected exactly one JSON-LD block');
  return JSON.parse(blocks[0][1]);
}

test('JSON-LD parses as a SoftwareApplication with the required fields', () => {
  const data = jsonLd();
  assert.equal(data['@context'], 'https://schema.org');
  assert.equal(data['@type'], 'SoftwareApplication');
  assert.equal(data.name, 'IdleScreen');
  assert.equal(data.operatingSystem, 'macOS 26 (Tahoe)');
  assert.equal(data.url, CANONICAL);
  assert.equal(data.downloadUrl, 'https://github.com/CodesWhat/idlescreen/releases/latest');
  assert.match(data.license, /MIT/);
  assert.equal(data.offers.price, '0');
  assert.equal(data.publisher.name, 'CodesWhat');
  assert.match(data.publisher.url, /^https:\/\/codeswhat\.com/);
});

test('JSON-LD carries no version that a release could leave stale', () => {
  assert.equal(jsonLd().softwareVersion, undefined);
});

test('social meta uses absolute URLs and a card image', () => {
  const metas = [...html.matchAll(/<meta (?:property|name)="((?:og|twitter):[^"]+)" content="([^"]*)"/g)];
  const byName = Object.fromEntries(metas.map(([, name, content]) => [name, content]));
  for (const key of ['og:url', 'og:image', 'twitter:image']) {
    assert.match(byName[key], /^https:\/\/idlescreen\.codeswhat\.com\//, `${key} must be absolute`);
  }
  assert.equal(byName['og:url'], CANONICAL);
  assert.equal(byName['twitter:card'], 'summary_large_image');
  assert.equal(byName['og:image'], byName['twitter:image']);
});

test('canonical link, sitemap and robots agree', async () => {
  assert.match(html, /<link rel="canonical" href="https:\/\/idlescreen\.codeswhat\.com\/">/);
  assert.match(await read('sitemap.xml'), /<loc>https:\/\/idlescreen\.codeswhat\.com\/<\/loc>/);
  assert.match(await read('robots.txt'), /Sitemap: https:\/\/idlescreen\.codeswhat\.com\/sitemap\.xml/);
});

test('llms.txt names the product, the install command and the source', async () => {
  const llms = await read('llms.txt');
  assert.match(llms, /^# IdleScreen/);
  assert.match(llms, /brew install --cask codeswhat\/tap\/idlescreen/);
  assert.match(llms, /github\.com\/CodesWhat\/idlescreen/);
  // The aquarium layouts are presets to start from, not layouts anyone edits.
  assert.match(llms, /four built-in layouts/);
  assert.doesNotMatch(llms, /editable layouts/);
});

test('copy has no em dashes', () => {
  assert.doesNotMatch(html, /—/);
});

test('current install guidance uses the case-correct released app path', async () => {
  assert.match(html, /\/Applications\/IdleScreen\.app/);
  assert.doesNotMatch(html, /\/Applications\/idlescreen\.app/);
  for (const name of ['getting-started', 'agent-signals']) {
    const content = await readFile(new URL(`../../docs-site/content/docs/${name}.mdx`, import.meta.url), 'utf8');
    assert.match(content, /\/Applications\/IdleScreen\.app/);
    assert.doesNotMatch(content, /\/Applications\/idlescreen\.app/);
  }
});

test('requirements state macOS 26 support and that macOS 27 is untested', () => {
  assert.match(html, /macOS 26 \(Tahoe\) on Apple silicon/);
  assert.match(html, /macOS 27 has not been tested yet/);
  assert.match(html, /github\.com\/CodesWhat\/idlescreen\/issues/);
});

test('install instructions register IdleScreen before opening Screen Saver settings', async () => {
  const [readme, gettingStarted] = await Promise.all(
    ['README.md', 'docs-site/content/docs/getting-started.mdx'].map(path =>
      readFile(new URL('../../' + path, import.meta.url), 'utf8')),
  );
  assert.match(readme, /href="https:\/\/idlescreen\.codeswhat\.com\/docs\/getting-started">Documentation<\/a>/);
  assert.match(readme, /macOS-26-111111[^"]*" alt="macOS 26"/);
  for (const [surface, copy] of [['README', readme], ['Getting started', gettingStarted], ['Website', html]]) {
    assert.match(copy, /Finish Mac Setup[\s\S]*?General[\s\S]*?Finish Mac Setup[\s\S]*?Register IdleScreen[\s\S]*?Open Screen Saver settings[\s\S]*?System Settings under Wallpaper and Screen Saver/, surface);
  }
});

test('every uninstall instruction says to uninstall the agent hooks first', async () => {
  const [readme, gettingStarted, agentSignals, cask] = await Promise.all(
    ['README.md', 'docs-site/content/docs/getting-started.mdx', 'docs-site/content/docs/agent-signals.mdx', 'scripts/generate-homebrew-cask.sh'].map(path =>
      readFile(new URL('../../' + path, import.meta.url), 'utf8')),
  );
  for (const [surface, copy] of [['README', readme], ['Getting started', gettingStarted], ['Website', html]]) {
    const uninstall = copy.indexOf('brew uninstall --cask idlescreen');
    assert.ok(uninstall > 0, surface);
    assert.match(copy.slice(0, uninstall), /Settings → Agent Overlays[\s\S]*?Uninstall hooks/, surface);
  }
  assert.match(cask, /Before you uninstall, click Uninstall hooks in Settings > Agent Overlays/);
  assert.match(cask, /Finish Mac Setup[\s\S]*?General[\s\S]*?Register IdleScreen[\s\S]*?Open Screen Saver settings/);
  // HookConfigurationManager marks its entries with this installation id.
  assert.match(agentSignals, /`idlescreen-v1`/);
});

test('agent signal examples invoke the bundled command from a fresh install', async () => {
  const docs = await readFile(new URL('../../docs-site/content/docs/agent-signals.mdx', import.meta.url), 'utf8');
  const helper = '/Applications/IdleScreen.app/Contents/Helpers/idlescreenctl';
  assert.doesNotMatch(docs, /^idlescreenctl\s/m);
  for (const command of ['hook', 'status', 'clear', 'clear-all']) {
    assert.ok(docs.split('\n').some(line => line === helper + ' ' + command || line.startsWith(helper + ' ' + command + ' ')), command);
  }
  const examples = docs.split('\n').filter(line => line.startsWith(helper));
  for (const line of examples) {
    const args = line.match(/"[^"]*"|\S+/g);
    const groups = args.flatMap((arg, index) => (arg === '--app-group' ? [args[index + 1]] : []));
    assert.deepEqual(groups, ['group.com.idlescreen.shared'], line);
  }
});

test('the README links to release records on the active development branch', async () => {
  const readme = await readFile(new URL('../../README.md', import.meta.url), 'utf8');
  for (const name of ['ROADMAP', 'PROJECT_STATUS']) {
    assert.ok(readme.includes(`](https://github.com/CodesWhat/idlescreen/blob/dev/v0.1/docs/${name}.md)`));
  }
});

test('the download follows published releases and both GA records agree', async () => {
  const [readme, roadmap, status] = await Promise.all(
    ['README.md', 'docs/ROADMAP.md', 'docs/PROJECT_STATUS.md'].map(path =>
      readFile(new URL('../../' + path, import.meta.url), 'utf8')),
  );
  const releases = 'https://github.com/CodesWhat/idlescreen/releases/';
  assert.ok(readme.includes('](' + releases + 'latest)'));
  assert.doesNotMatch(readme, /Current release: .*\/releases\/tag\//);
  const releaseExit = status.split(/^## /m).find(section => section.startsWith('Current release exit\n'));
  assert.ok(releaseExit, 'missing release exit section');
  const published = releaseExit.match(/The latest release is\s+\[(v[\d.]+)\]\(([^)]+)\) build (\d+),\s+published (\w+ \d+, \d{4})/);
  assert.ok(published, 'missing published version, build or date');
  const [, version, url, build, date] = published;
  assert.equal(url, releases + 'tag/' + version);
  const sha = releaseExit.match(/from\s+`([a-f0-9]{40})`/)?.[1];
  assert.ok(sha, 'missing published source commit');
  const defaultBranch = status.split('\n').find(line => line.startsWith('| Default branch |'));
  assert.ok(defaultBranch?.includes(`the ${version} GA tag at \`${sha.slice(0, 8)}\``));
  for (const asset of ['DMG', 'Candidate manifest', 'SPDX SBOM']) {
    const assetRecord = releaseExit.split('\n').find(line => line.startsWith(`- ${asset}: `));
    assert.match(assetRecord ?? '', /: `[a-f0-9]{64}`$/, `missing ${asset} digest`);
  }
  const latest = roadmap.split(/^## /m).find(section => section.includes(' shipped on '));
  assert.ok(latest?.startsWith(version + '\n'));
  assert.ok(latest.includes('Build ' + build + ' shipped on ' + date));
  assert.ok(latest.includes('](' + url + ')'));
  assert.ok(latest.includes('](PROJECT_STATUS.md#current-release-exit)'));
});
