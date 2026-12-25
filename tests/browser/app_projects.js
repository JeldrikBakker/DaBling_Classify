// tests/browser/app_projects.js -- choosing a project (task 17 part F): the browser side of tests/testthat/test-app-projects.R.
//   node tests/browser/app_projects.js <url> <project root> <hold file>
// config/config.yml is project fx (the user's own), ship.yml a read-only project, gone.yml one without its data files.
// A held setup job and a waiting health check of fx run while ship is opened and locked; then back to fx, and to gone.
// Prints one line per check: "OK <check>: <text>" or "FAIL <check>: <reason>".
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [url, root, hold] = process.argv.slice(2);
let bad = 0;
const say = (ok, name, text) => { if (!ok) bad += 1; console.log(`${ok ? 'OK' : 'FAIL'} ${name}: ${String(text).replace(/\s+/g, ' ').slice(0, 400)}`); };
const cf = (f) => { const p = path.join(root, 'config', f); return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : ''; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (f, ms = 120000) => { const t = Date.now(); while (!(await f())) { if (Date.now() - t > ms) return false; await sleep(200); } return true; };
const ready = async (p) => { await p.waitForFunction(() => window.Shiny && Shiny.shinyapp && Shiny.shinyapp.isConnected(), null, { timeout: 120000 }); await p.waitForSelector('#data-projects_table', { timeout: 120000 }); };
const go = async (p, g, sel) => { await p.evaluate((x) => Shiny.setInputValue('wb_goto', x, { priority: 'event' }), g); await p.waitForSelector(sel + ' > *', { state: 'visible', timeout: 60000 }); await sleep(1500); };
const current = (p) => p.locator('#data-projects_table tr[data-current=yes]').getAttribute('data-file');
async function open(p, file, becomes) {
  await go(p, 'data|data', '#data-page'); await p.evaluate(() => { window.__old = true; });
  await p.locator(`#data-projects_table tr[data-file="${file}"] .wb-project-open`).click();
  await p.waitForFunction(() => !window.__old, null, { timeout: 60000 }); await ready(p); const c = await current(p); say(c === becomes, `open ${file}`, `${c} is open; header: ${await p.locator('#wb_header').innerText()}`);
}
const txt = (p, s) => p.locator(s).innerText();
const lock = async (p, file) => { await go(p, 'data|setup', '#setup-page'); await p.evaluate(() => Shiny.setInputValue('wb_setup_next', Math.random(), { priority: 'event' })); return until(() => /locked: (yes|true)/.test(cf(file)), 60000); };

(async () => {
  const browser = await chromium.launch(); const p = await browser.newPage({ viewport: { width: 1400, height: 1000 } });
  try {
    await p.goto(url, { waitUntil: 'load', timeout: 120000 }); await ready(p);
    const ship = cf('ship.yml'), gone = cf('gone.yml');
    say((await current(p)) === 'config.yml', 'start', `${await current(p)} is open`);
    // two jobs of fx: one runs (held), one waits
    fs.writeFileSync(hold, 'hold'); await go(p, 'data|setup', '#setup-page'); await p.locator('#setup-fixes input[type=checkbox]:not([disabled])').first().check(); await p.waitForSelector('#setup-apply:not([disabled])'); await p.click('#setup-apply');
    await p.waitForSelector('#jobbar[data-state=running]', { timeout: 60000 }); await go(p, 'data|data', '#data-page'); await p.click('#data-health_run'); await p.waitForSelector('#jobqueue', { timeout: 30000 });
    await p.waitForFunction(() => { const e = document.querySelector('#data-projects_jobs'); return e && (e.innerText.match(/\(fx\)/g) || []).length === 2; }, null, { timeout: 20000 });
    say(true, 'note about the jobs', await txt(p, '#data-projects_jobs'));
    await open(p, 'ship.yml', 'ship.local.yml'); say(cf('ship.local.yml') === ship, 'working copy', 'byte for byte the source');
    await p.waitForSelector('#jobbar[data-state=running]', { timeout: 30000 }); const b = await txt(p, '#jobbar'); say((b.match(/\(project fx\)/g) || []).length === 2, 'job bar in ship', b);
    fs.unlinkSync(hold); const v2 = await until(() => /splits_version: '?v?2|splits_version: v2/.test(cf('config.yml')), 90000); say(v2, 'setup job of fx', `config.yml: ${(cf('config.yml').match(/splits_version.*/) || ['no splits_version'])[0]}`);
    const hd = (n) => { const d = path.join(root, 'data', 'processed', n, 'health'); return fs.existsSync(d) ? Math.max(...fs.readdirSync(d).map((f) => fs.statSync(path.join(d, f)).mtimeMs)) : 0; }; const h0 = hd('fx');
    const h = await until(() => hd('fx') > h0, 90000); await p.waitForFunction(() => { const e = document.querySelector('#jobbar'); return !e || e.dataset.state !== 'running'; }, null, { timeout: 90000 }); await sleep(2500);
    say(h && hd('ship') === 0, 'waiting health check of fx', `new result for fx: ${h}, any for ship: ${hd('ship') > 0}`); say(cf('ship.local.yml') === ship, 'ship after the jobs of fx', 'unchanged');
    say(await lock(p, 'ship.local.yml') && cf('ship.yml') === ship, 'lock ship', 'ship.local.yml locked, ship.yml byte-identical'); const shipLocked = cf('ship.local.yml');
    await go(p, 'settings|', '#settings-page'); await sleep(3000);
    await go(p, 'results|', '#results-page'); say(!/own_v1/.test(await p.locator('#results-page').innerHTML()), 'results of ship', 'no design of fx');
    await go(p, 'label|batches', '#batches-page'); say(!/audit/i.test(await p.locator('#batches-batches').innerText()), 'batches of ship', 'no batch of fx');
    await open(p, 'config.yml', 'config.yml'); await go(p, 'results|', '#results-page'); say(/own_v1/.test(await p.locator('#results-page').innerHTML()), 'results of fx', 'own_v1');
    await go(p, 'label|batches', '#batches-page'); say(/audit/i.test(await p.locator('#batches-batches').innerText()), 'batches of fx', await txt(p, '#batches-batches'));
    await go(p, 'settings|', '#settings-page'); await sleep(3000);
    say(await lock(p, 'config.yml'), 'lock fx', (cf('config.yml').match(/splits_version.*/) || [''])[0]); const fxLocked = cf('config.yml');
    await open(p, 'ship.local.yml', 'ship.local.yml'); await go(p, 'data|setup', '#setup-page'); say((await p.locator('#setup-unlock').count()) === 1 && cf('ship.local.yml') === shipLocked, 'back to ship', 'its own locked setup');
    await open(p, 'config.yml', 'config.yml'); await go(p, 'data|setup', '#setup-page'); say((await p.locator('#setup-unlock').count()) === 1 && cf('config.yml') === fxLocked, 'back to fx', await txt(p, '#setup-page .wb-panel >> nth=0'));
    // a project without its data files: named, and no screen fails
    await open(p, 'gone.yml', 'gone.local.yml'); await p.waitForSelector('#data-missing [role=alert]', { timeout: 30000 }); const m = await txt(p, '#data-missing');
    say(/train_x\.parquet/.test(m) && /test_x\.parquet/.test(m) && /elsewhere/.test(m), 'missing files', m);
    const S = { 'data|setup': '#setup-page', 'enrich|classes': '#classes-page', 'enrich|texts': '#texts-page', 'label|batches': '#batches-page', 'label|coding': '#coding-page', 'design|': '#screen_design', 'results|': '#results-page', 'settings|': '#settings-page', 'data|data': '#data-page' };
    for (const [g, s] of Object.entries(S)) { await go(p, g, s); await sleep(1500);
      const x = await p.evaluate((q) => ({ up: Shiny.shinyapp.isConnected(), grey: !!document.querySelector('#shiny-disconnected-overlay'), err: [...document.querySelectorAll(q + ' .shiny-output-error')].map((e) => e.id + ': ' + e.innerText).join('; ') }), s); say(x.up && !x.grey && !x.err, `gone, screen ${g}`, x.err || 'drawn, connected'); }
    // the files arrive while the page is open
    fs.mkdirSync(path.join(root, 'elsewhere'), { recursive: true }); fs.copyFileSync(path.join(root, 'train.parquet'), path.join(root, 'elsewhere', 'train_x.parquet')); fs.copyFileSync(path.join(root, 'test.parquet'), path.join(root, 'test_x.parquet'));
    await p.waitForFunction(() => !document.querySelector('#data-missing [role=alert]') && document.querySelectorAll('#data-page select').length > 4, null, { timeout: 30000 }).then(() => say(true, 'files put in place', 'read'), () => say(false, 'files put in place', 'not read'));
    say(cf('gone.yml') === gone && cf('ship.yml') === ship, 'read-only files', 'byte-identical at the end');
  } catch (e) { say(false, 'run', String(e.stack || e).split('\n').slice(0, 4).join(' | ')); }
  console.log(`DONE ${bad}`); await browser.close(); process.exit(bad ? 1 : 0);
})();
