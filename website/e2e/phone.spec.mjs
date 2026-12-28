import { expect, test as base } from '@playwright/test';

// Phone-width checks for the docs overlays, keyboard focus, landmarks and the install command.
// Tests fail on page errors and console errors. The browser's own "Failed to load resource"
// line is left out, because the 404 page is opened on purpose here.
const test = base.extend({
  failures: [async ({ page }, use) => {
    const problems = [];
    page.on('pageerror', error => {
      // WebKit reports a route prefetch cancelled by the next navigation as a page error.
      if (!error.message.endsWith('due to access control checks.')) problems.push(`pageerror: ${error.message}`);
    });
    page.on('console', message => {
      if (message.type() === 'error' && !message.text().startsWith('Failed to load resource')) problems.push(message.text());
    });
    for (const host of ['api.star-history.com', 'codecov.io']) {
      await page.route(`https://${host}/**`, route => route.fulfill({ status: 200, contentType: 'image/svg+xml', body: '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>' }));
    }
    await use(undefined);
    expect(problems).toEqual([]);
  }, { auto: true }],
});

test.use({ viewport: { width: 390, height: 780 } });

const docsPages = [
  '/docs', '/docs/getting-started', '/docs/studio', '/docs/aquarium', '/docs/displays', '/docs/camera', '/docs/agent-signals',
  '/docs/menu-bar', '/docs/troubleshooting', '/docs/building', '/docs/architecture', '/docs/security', '/docs/changelog',
];

// True when nothing else is painted over the middle of the element. A modal dialog turns off
// pointer events on the page, which would hide the header from the hit test, so turn them on.
const onTop = locator => locator.evaluate(node => {
  const header = document.getElementById('top');
  header.style.pointerEvents = 'auto';
  const box = node.getBoundingClientRect();
  const hit = document.elementFromPoint(box.x + box.width / 2, box.y + box.height / 2);
  header.style.pointerEvents = '';
  return node.contains(hit);
});

const searchButton = page => page.locator('#nd-subnav [data-search]');
const drawer = page => page.locator('#nd-sidebar-mobile');
const openButton = page => page.locator('#nd-subnav').getByRole('button', { name: 'Open Sidebar' });

test('the header does not cover the search input or its close button', async ({ page }) => {
  await page.goto('/docs');
  await searchButton(page).click();
  const dialog = page.getByRole('dialog');
  await expect(dialog.getByRole('combobox')).toBeVisible();
  await expect.poll(() => onTop(dialog.getByRole('combobox'))).toBe(true);
  await expect.poll(() => onTop(dialog.getByRole('button', { name: /close search/i }))).toBe(true);
});

test('the header does not cover the drawer theme toggle or close button', async ({ page }) => {
  await page.goto('/docs');
  await openButton(page).click();
  await expect(drawer(page)).toHaveAttribute('data-state', 'open');
  await expect.poll(() => onTop(drawer(page).getByRole('button', { name: 'Toggle Theme' }))).toBe(true);
  await expect.poll(() => onTop(drawer(page).getByRole('button', { name: 'Close Sidebar' }))).toBe(true);
});

for (const width of [390, 320]) {
  test(`the whole install command shows at ${width}px`, async ({ page }) => {
    await page.setViewportSize({ width, height: 780 });
    await page.goto('/');
    await page.evaluate(() => document.fonts.ready);
    for (const code of await page.locator('.cmd code').all()) {
      expect(await code.evaluate(node => {
        const box = node.getBoundingClientRect();
        const frame = node.closest('.cmd').getBoundingClientRect();
        return node.scrollWidth <= node.clientWidth + 1 && box.right <= frame.right && box.left >= frame.left;
      })).toBe(true);
      // Every word is in one piece: the command only wraps at spaces.
      expect(await code.evaluate(node => {
        const text = document.createTreeWalker(node, NodeFilter.SHOW_TEXT);
        const split = [];
        while (text.nextNode()) {
          for (const match of text.currentNode.data.matchAll(/\S+/g)) {
            const range = document.createRange();
            range.setStart(text.currentNode, match.index);
            range.setEnd(text.currentNode, match.index + match[0].length);
            if (range.getClientRects().length !== 1) split.push(match[0]);
          }
        }
        return split;
      })).toEqual([]);
    }
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
  });
}

for (const path of ['/', '/docs', '/no-such-page']) {
  test(`the header links of ${path} stay on one line at 320px`, async ({ page }) => {
    await page.setViewportSize({ width: 320, height: 780 });
    await page.goto(path);
    await page.evaluate(() => document.fonts.ready);
    const links = await page.locator('header nav a:visible').evaluateAll(nodes => nodes.map(node => {
      const range = document.createRange();
      range.selectNodeContents(node);
      const lines = new Set([...range.getClientRects()].map(rect => Math.round(rect.y)));
      const box = node.getBoundingClientRect();
      return { lines: lines.size, top: Math.round(box.y), right: box.right };
    }));
    expect(links).toHaveLength(2);
    expect(links.map(link => link.lines)).toEqual([1, 1]);
    expect(links[0].top).toBe(links[1].top);
    expect(links[1].right).toBeLessThanOrEqual(320);
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
  });
}

for (const scheme of ['light', 'dark']) {
  test(`the site 404 page fits a phone and links home and to the docs in ${scheme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: scheme });
    await page.setViewportSize({ width: 320, height: 780 });
    const response = await page.goto('/no/such/page');
    expect(response.status()).toBe(404);
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Page not found');
    await expect(page.getByRole('link', { name: 'Read the docs' })).toHaveAttribute('href', '/docs');
    expect(await page.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth)).toBeLessThanOrEqual(0);
    await page.getByRole('link', { name: 'Go to the home page' }).click();
    await expect(page).toHaveURL(/\/$/);
  });
}

for (const scheme of ['light', 'dark']) {
  test(`the docs 404 page offers search and the docs home in ${scheme} mode`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: scheme });
    const response = await page.goto('/docs/no-such-page');
    expect(response.status()).toBe(404);
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('Page not found');
    await expect.poll(() => page.evaluate(() => getComputedStyle(document.body).backgroundColor))
      .toBe(scheme === 'dark' ? 'rgb(14, 17, 23)' : 'rgb(255, 255, 255)');
    await page.locator('#nd-page [data-search-full]').click();
    await expect(page.getByRole('dialog').getByRole('combobox')).toBeVisible();
    await page.keyboard.press('Escape');
    await expect(page.getByRole('dialog')).toBeHidden();
    await page.getByRole('link', { name: 'Go to the docs home' }).click();
    await expect(page).toHaveURL(/\/docs$/);
    await expect(page.getByRole('heading', { level: 1 })).toHaveText('IdleScreen documentation');
  });
}

test('the docs sub-header sits under the site header at its full height', async ({ page }) => {
  await page.goto('/docs/building');
  const [header, subnav] = await Promise.all([page.locator('#top').boundingBox(), page.locator('#nd-subnav').boundingBox()]);
  expect(subnav.height).toBe(56);
  expect(Math.abs(subnav.y - header.y - header.height)).toBeLessThanOrEqual(1);
});

test('closing search gives focus back to what opened it', async ({ page }) => {
  await page.goto('/docs');
  const dialog = page.getByRole('dialog');
  const button = searchButton(page);
  const close = async action => {
    await expect(dialog.getByRole('combobox')).toBeFocused();
    await action();
    await expect(dialog).toBeHidden();
  };

  await button.click();
  await close(() => page.keyboard.press('Escape'));
  await expect(button).toBeFocused();

  await button.click();
  await close(() => dialog.getByRole('button', { name: /close search/i }).click());
  await expect(button).toBeFocused();

  await button.focus();
  await page.keyboard.press('Enter');
  await close(() => page.keyboard.press('Escape'));
  await expect(button).toBeFocused();

  const link = page.locator('#nd-page a[href="/docs/getting-started"]').first();
  await link.focus();
  await page.keyboard.press('Control+k');
  await close(() => page.keyboard.press('Escape'));
  await expect(link).toBeFocused();
});

test('every docs page and the 404 have one main landmark and one skip link to the article', async ({ page }) => {
  for (const path of [...docsPages, '/docs/no-such-page']) {
    await page.goto(path);
    await expect(page.getByRole('main'), path).toHaveCount(1);
    await expect(page.locator('main'), path).toHaveCount(1);
    await expect(page.getByRole('banner'), path).toHaveCount(1);
    const skip = page.getByRole('link', { name: /skip to content/i });
    await expect(skip, path).toHaveCount(1);
    await expect(skip, path).toHaveAttribute('href', '#nd-page');
    await skip.focus();
    await expect(skip, path).toBeInViewport();
    await page.keyboard.press('Enter');
    await expect(page.locator('article#nd-page'), path).toBeFocused();
  }
});

test('the open drawer keeps keyboard focus, and closing it restores the page', async ({ page }) => {
  // Fumadocs sets inert on its desktop controls until it has read the viewport width.
  await page.goto('/docs', { waitUntil: 'networkidle' });
  const inertCount = () => page.locator('[inert]').count();
  const before = await inertCount();
  const open = async () => {
    await openButton(page).click();
    await expect(drawer(page).getByRole('button', { name: 'Close Sidebar' })).toBeFocused();
  };
  const restored = async () => {
    await expect(drawer(page)).toBeHidden();
    await expect.poll(inertCount).toBe(before);
    await expect(openButton(page)).toBeFocused();
  };

  await open();
  for (const key of ['Tab', 'Shift+Tab']) {
    for (let i = 0; i < 25; i++) {
      await page.keyboard.press(key);
      // body is where focus sits while it's in the browser's own toolbar.
      expect(await page.evaluate(() => document.activeElement === document.body || !!document.activeElement.closest('#nd-sidebar-mobile'))).toBe(true);
    }
  }
  await page.keyboard.press('Escape');
  await restored();

  await open();
  await drawer(page).getByRole('button', { name: 'Close Sidebar' }).click();
  await restored();

  await open();
  await drawer(page).locator('a[href="/docs/camera"]').click();
  await expect(page).toHaveURL(/\/docs\/camera$/);
  await restored();
});

test('a failed copy shows a message under that command until the next click', async ({ page }) => {
  await page.goto('/');
  await page.evaluate(() => { navigator.clipboard.writeText = () => Promise.reject(new Error('denied')); });
  const messages = page.locator('.copy-error');
  await expect(messages).toHaveText(['', '']);
  await page.locator('[data-copy="#brew-command-2"]').click();
  await expect(messages).toHaveText(['', 'Select the command and copy it.']);
  await expect(messages.nth(1)).toHaveAttribute('role', 'status');
  const [command, message] = await Promise.all([page.locator('#install .cmd').boundingBox(), messages.nth(1).boundingBox()]);
  expect(message.y).toBeGreaterThanOrEqual(command.y + command.height);
  await page.locator('#install h2').click();
  await expect(messages).toHaveText(['', '']);
});

test.describe('without JavaScript', () => {
  test.use({ javaScriptEnabled: false });

  test('the Copy buttons do not show', async ({ page }) => {
    await page.goto('/');
    await expect(page.locator('.cmd code')).toHaveCount(2);
    await expect(page.locator('.copy:visible')).toHaveCount(0);
  });
});

test('every syntax colour in the docs is at least 4.5:1 on the code surface', async ({ page }) => {
  const low = [];
  for (const path of docsPages) {
    await page.goto(path);
    low.push(...await page.evaluate(path => {
      const luminance = value => {
        const [r, g, b] = value.match(/\d+(\.\d+)?/g).slice(0, 3).map(channel => {
          const c = Number(channel) / 255;
          return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
        });
        return 0.2126 * r + 0.7152 * g + 0.0722 * b;
      };
      return [...document.querySelectorAll('figure.shiki')].flatMap(figure => {
        const surface = luminance(getComputedStyle(figure).backgroundColor);
        return [...figure.querySelectorAll('code span')].filter(span => !span.children.length && span.textContent.trim()).flatMap(span => {
          const colour = getComputedStyle(span).color;
          const ratio = (Math.max(luminance(colour), surface) + 0.05) / (Math.min(luminance(colour), surface) + 0.05);
          return ratio < 4.5 ? [`${path} ${colour} ${ratio.toFixed(2)}`] : [];
        });
      });
    }, path));
  }
  expect([...new Set(low)]).toEqual([]);
});
