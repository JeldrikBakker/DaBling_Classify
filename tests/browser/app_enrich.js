// tests/browser/app_enrich.js -- class enrichment on the Enrich screen (task 17 part D): the browser side of
// tests/testthat/test-app-enrich.R.   node tests/browser/app_enrich.js <url> <project root> <hold file> <codes>
// config/config.yml is project fx, ship.yml a read-only project. WB_SHOTS=<folder> also saves screenshots.
// Prints one line per check: "OK <check>: <text>" or "FAIL <check>: <reason>".
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [url, root, hold, codes] = process.argv.slice(2);
let bad = 0;
const say = (ok, name, text) => { if (!ok) bad += 1; console.log(`${ok ? 'OK' : 'FAIL'} ${name}: ${String(text).replace(/\s+/g, ' ').slice(0, 400)}`); };
const cf = (f) => { const p = path.join(root, 'config', f); return fs.existsSync(p) ? fs.readFileSync(p, 'utf8') : ''; };
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const until = async (f, ms = 120000) => { const t = Date.now(); while (!(await f())) { if (Date.now() - t > ms) return false; await sleep(200); } return true; };
const ready = async (p) => { await p.waitForFunction(() => window.Shiny && Shiny.shinyapp && Shiny.shinyapp.isConnected(), null, { timeout: 120000 }); await p.waitForSelector('#data-projects_table', { timeout: 120000 }); };
const go = async (p, g, sel) => { await p.evaluate((x) => Shiny.setInputValue('wb_goto', x, { priority: 'event' }), g); await p.waitForSelector(sel, { state: 'visible', timeout: 60000 }); await sleep(1500); };
const enrich = (p) => go(p, 'enrich|classes', '#classes-llm_estimate');
async function open(p, file) { await go(p, 'data|data', '#data-page > *'); await p.evaluate(() => { window.__old = true; }); await p.locator(`#data-projects_table tr[data-file="${file}"] .wb-project-open`).click();
  await p.waitForFunction(() => !window.__old, null, { timeout: 60000 }); await ready(p); }
const has = (p, sel, re, ms = 90000) => p.waitForFunction(([s, r]) => { const e = document.querySelector(s); return e && new RegExp(r).test(e.innerText); }, [sel, re], { timeout: ms }).then(() => true, () => false);
const txt = (p, s) => p.locator(s).innerText();
const shot = async (p, n) => { if (process.env.WB_SHOTS) await p.screenshot({ path: path.join(process.env.WB_SHOTS, n + '.png'), fullPage: true }); };

(async () => {
  const browser = await chromium.launch(); const p = await browser.newPage({ viewport: { width: 1280, height: 900 }, deviceScaleFactor: process.env.WB_SHOTS ? 2 : 1 });
  try {
    await p.goto(url, { waitUntil: 'load', timeout: 120000 }); await ready(p); await enrich(p); const own = cf('config.yml');
    const m = await p.inputValue('#classes-llm_model'); say(m === 'test:1b', 'model of Settings', m);
    await p.click('#classes-llm_estimate'); say(await has(p, '#classes-llm_est', `Full run: ${codes} codes, 0 answers in the cache, ${codes} new calls`), 'estimate', await txt(p, '#classes-llm_est')); await shot(p, 'estimate');
    await p.click('#classes-llm_trial'); say(await has(p, '#classes-llm_last', 'Last trial'), 'trial', await txt(p, '#classes-llm_last').catch(() => 'no result')); await shot(p, 'trial');
    say(cf('config.yml') === own, 'after the trial', 'config.yml byte-identical');
    await p.waitForFunction(() => { const e = document.querySelector('#jobbar'); return !e || e.dataset.state !== 'running'; }, null, { timeout: 30000 });
    await p.click('#classes-llm_estimate'); const rest = codes - 10; await has(p, '#classes-llm_est', '10 answers in the cache'); await p.click('#classes-llm_full'); await p.waitForSelector('#classes-llm_max', { state: 'visible' }); await sleep(600);
    // a dialog is on top of the page, and Cancel, Escape and Start work (the workbench loads no Bootstrap)
    const over = await p.evaluate(() => { const b = document.querySelector('#classes-llm_go').getBoundingClientRect(); const e = document.elementFromPoint(b.x + b.width / 2, b.y + b.height / 2); return !!e && !!e.closest('#classes-llm_go'); });
    const gone = () => p.waitForSelector('#shiny-modal', { state: 'detached', timeout: 5000 }).then(() => true, () => false), again = async () => { await p.click('#classes-llm_full'); await p.waitForSelector('#classes-llm_max', { state: 'visible' }); await sleep(600); };
    await p.click('#shiny-modal [data-dismiss=modal], #shiny-modal [data-bs-dismiss=modal]'); const c1 = await gone(); await again(); await p.keyboard.press('Escape'); const c2 = await gone(); await again();
    say(over && c1 && c2, 'dialog', `on top: ${over}, Cancel closes: ${c1}, Escape closes: ${c2}`);
    const box = await txt(p, '.modal-content'); say((await p.inputValue('#classes-llm_max')) === String(rest) && /blocked in every run until/.test(box), 'confirmation', box); await shot(p, 'confirm');
    await p.fill('#classes-llm_max', String(rest - 1)); await sleep(600); await p.click('#classes-llm_go'); say(await has(p, '#shiny-notification-panel', 'Not started: the estimate is', 10000), 'maximum below the estimate', await txt(p, '#shiny-notification-panel').catch(() => ''));
    fs.writeFileSync(hold, 'hold'); await p.fill('#classes-llm_max', String(rest)); await sleep(600); await p.click('#classes-llm_go');
    say(await gone(), 'Start closes the dialog', 'closed');
    const files = () => { const d = path.join(root, 'data', 'processed', 'fx'); return fs.readdirSync(d).filter((f) => /^class_enrich_v0\.3_/.test(f)); };
    await until(() => files().length === 1); await open(p, 'ship.yml'); say(/\(project fx\)/.test(await txt(p, '#jobbar')), 'ship is open, the job of fx runs', await txt(p, '#jobbar')); const ship = cf('ship.local.yml');
    fs.unlinkSync(hold); say(await until(() => /class_enrich: data\/processed\/fx\/class_enrich_v0\.3_/.test(cf('config.yml')), 60000), 'the job changed the config of fx', (cf('config.yml').match(/enrich_model.*/) || ['no enrich_model'])[0]);
    await sleep(2500); await enrich(p); say(cf('ship.local.yml') === ship && (await txt(p, '#classes-llm_last')) === '' && !fs.existsSync(path.join(root, 'data', 'processed', 'ship')), 'nothing in ship', 'config unchanged, no run, no layer');
    await open(p, 'config.yml'); await enrich(p); say(await has(p, '#classes-llm_last', 'Stored in data/processed/fx/class_enrich_v0.3_'), 'back in fx', await txt(p, '#classes-llm_last')); await shot(p, 'stored');
    // a fresh clone: the manifests are there, the content is not
    const ld = path.join(root, 'data', 'processed', 'fx', 'layers'); for (const d of fs.readdirSync(ld)) for (const f of fs.readdirSync(path.join(ld, d))) if (f.endsWith('.parquet')) fs.unlinkSync(path.join(ld, d, f));
    say(await has(p, '#classes-unbuilt', 'has not been built on this machine', 30000), 'layers without content', await txt(p, '#classes-unbuilt').catch(() => '')); await shot(p, 'unbuilt');
    await p.click('#classes-apply'); say(await has(p, '#classes-layers', 'LLM'), 'Apply layers', await txt(p, '#classes-layers').catch(() => ''));
  } catch (e) { say(false, 'run', String(e.stack || e).split('\n').slice(0, 4).join(' | ')); }
  console.log(`DONE ${bad}`); await browser.close(); process.exit(bad ? 1 : 0);
})();
