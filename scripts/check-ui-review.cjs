// Validate the generated local reports without desktop/browser UI control.
const { chromium } = require('playwright');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const assert = require('node:assert/strict');
(async () => {
  const root = path.resolve(process.argv[2]);
  const browser = await chromium.launch({ channel: 'chrome', headless: true });
  const checks = [];
  try {
    for (const width of [1280, 375]) {
      const page = await browser.newPage({ viewport: { width, height: 900 } });
      const errors = []; page.on('pageerror', e => errors.push(e.message));
      await page.goto(pathToFileURL(path.join(root, 'index.html')).href);
      assert.equal(await page.locator('.shot').count(), 8);
      for (const img of await page.locator('.shot img').all()) {
        await img.scrollIntoViewIfNeeded();
        await img.evaluate(el => el.decode());
        assert(await img.evaluate(el => el.naturalWidth > 0));
      }
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
      await page.locator('.shot').first().click();
      assert(await page.locator('#viewer').evaluate(el => el.open));
      await page.locator('#close').click();
      assert.equal(await page.locator('#viewer').evaluate(el => el.open), false);
      await page.locator('a.primary').click();
      assert(page.url().endsWith('/regression/index.html'));
      await page.locator('#search').fill('预设');
      assert(await page.locator('.step:visible').count() > 0);
      await page.locator('#status-filter').selectOption('failed');
      assert.equal(await page.locator('.step:visible').count(), 0);
      await page.locator('#reset').click();
      await page.locator('.shot').first().click();
      assert(await page.locator('#viewer').evaluate(el => el.open));
      await page.locator('#close').click();
      assert.equal(errors.length, 0, errors.join('\n'));
      assert(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth + 1));
      await page.screenshot({ path: path.join(root, `report-${width}.png`) });
      checks.push({ width, status: 'passed', checks: 'offline images, responsive width, enlarge/close, report link, search, filter, reset, no JS errors' });
      await page.close();
    }
    fs.writeFileSync(path.join(root, 'report-checks.json'), JSON.stringify(checks, null, 2));
    console.log(JSON.stringify(checks));
  } finally { await browser.close(); }
})().catch(e => { console.error(e); process.exitCode = 1; });
