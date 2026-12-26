// tests/browser/app_still.js -- screens that hold still (task 17 part C): the browser side of tests/testthat/test-app-still.R.
//   node tests/browser/app_still.js <url> <project root> <hold file>
// Every screen is open at the same time, each in a page (Shiny session) of its own; all of them follow the one job.
//   1. no job, 15 s: nothing on the screen is drawn again; an open select stays open; selected text stays selected
//   2. every screen gets unsaved input; a report job is started on Results and held (running), made to fail, and then
//      run successfully: the page nodes stay, the input stays, and the error message stays until the next job starts
// Prints one line per check: "OK <check>: <text>" or "FAIL <check>: <reason>"; the R test reads them all.
const { chromium } = require('playwright');
const fs = require('fs'), path = require('path');
const [url, root, hold] = process.argv.slice(2);
const IDLE_MS = 15000;
const SCREENS = { data: 'data|data', setup: 'data|setup', classes: 'enrich|classes', texts: 'enrich|texts', batches: 'label|batches',
  coding: 'label|coding', design: 'design|', results: 'results|', settings: 'settings|' };
const FRAME = { ...Object.fromEntries(Object.keys(SCREENS).map((k) => [k, `#${k}-page`])), design: '#screen_design' };
let bad = 0;
const say = (ok, name, text) => { if (!ok) bad += 1; console.log(`${ok ? 'OK' : 'FAIL'} ${name}: ${String(text).replace(/\s+/g, ' ').slice(0, 400)}`); };

async function open(browser, name) {
  const p = await browser.newPage({ viewport: { width: 1400, height: 1000 } });
  await p.goto(url, { waitUntil: 'load', timeout: 120000 });
  await p.waitForFunction(() => window.Shiny && Shiny.shinyapp && Shiny.shinyapp.isConnected(), null, { timeout: 120000 });
  await p.evaluate(() => { window.__t = Date.now(); window.__log = [];
    new MutationObserver((ms) => { for (const m of ms) { window.__t = Date.now(); const e = m.target.nodeType === 1 ? m.target : m.target.parentElement;
      window.__log.push((e && e.closest('[id]') || { id: '?' }).id); } }).observe(document.body, { childList: true, characterData: true, subtree: true }); });
  await p.evaluate((g) => Shiny.setInputValue('wb_goto', g, { priority: 'event' }), SCREENS[name]);
  await p.waitForSelector(FRAME[name] + ' > *', { state: 'visible', timeout: 120000 });
  return p;
}
// drawn completely: no change for 6 s (longer than the 5 s file check); a page that never comes to rest is reported by check 1
const quiet = (p, ms = 6000) => p.waitForFunction((n) => Date.now() - window.__t > n, ms, { timeout: 45000, polling: 200 }).catch(() => null);
// mark the frame of the page (its first element) and every element in it; a redraw makes new, unmarked elements
const mark = (p, sel) => p.evaluate((s) => { window.__log = []; const f = document.querySelector(s); window.__f = f.firstElementChild; window.__n = [...f.querySelectorAll('*')]; }, sel);
const frameSame = (p, sel) => p.evaluate((s) => window.__f.isConnected && document.querySelector(s).firstElementChild === window.__f, sel);
const gone = (p) => p.evaluate(() => window.__n.filter((e) => !e.isConnected).length);
const redrawn = (p) => p.evaluate(() => [...new Set(window.__log)].join(', '));

// an open choice list: Shiny's own list (selectize), else the browser's own <select>
const LIST = { setup: '#setup-levels_used', texts: '#texts-prompt', batches: '#batches-size_x', classes: '#classes-edit_type', coding: '#coding-coder', settings: '#settings-provider',
  data: '#data-page select', design: '#design-preset', results: '#results-design' };
async function openList(p, name) {
  const s = p.locator(LIST[name]).first();
  if (await s.evaluate((e) => !!e.selectize)) await s.evaluate((e) => { e.selectize.focus(); e.selectize.open(); }); else await s.click();
  await p.waitForTimeout(400);
}
const isOpen = (p, name) => p.evaluate((s) => { const e = document.querySelector(s); if (!e) return false; if (e.selectize) return e.selectize.isOpen && e.selectize.$dropdown.is(':visible'); return e.matches(':open'); }, LIST[name]);
// text on the page, selected as with the mouse
const selectText = (p, sel) => p.evaluate((s) => { const t = document.querySelector(s + ' p') || document.querySelector(s + ' h1'); const r = document.createRange(); r.selectNodeContents(t);
  const g = getSelection(); g.removeAllRanges(); g.addRange(r); return g.toString(); }, sel);
const selected = (p) => p.evaluate(() => getSelection().toString());

// unsaved input per screen: [selector, value]; true / false = a checkbox
const FILL = {
  data: [], setup: [['#setup-fixes input[type=checkbox]:not([disabled])', true]],
  classes: [['#classes-edit_text', 'half a sentence'], ['#classes-edit_reason', 'not saved yet']],
  texts: [['#texts-page .wb-checks input[type=checkbox]:not([disabled])', false], ['input[name=texts-target][value=full]', true]],
  batches: [['#batches-pps', false], ['#batches-size', '77'], ['#batches-coders input[type=checkbox] >> nth=0', false]],
  coding: [['#coding-comment', 'not saved yet'], ['#coding-q', 'programvare']],
  design: [['#design-name', 'not_saved'], ['#design-dsl', 'majority\nfastText'], ['#design-llm_calls', '7']],
  results: [['input[name=results-rep_formats][value=pdf]', false], ['input[name=results-rep_formats][value=docx]', false], ['#results-show_ids', true], ['.wb-promote >> nth=0', true]],
  settings: [['#settings-external', false], ['#settings-keyring', true], ['#settings-apikey', 'typed, not a key']],
};
async function fill(p, name) { for (const [s, v] of FILL[name]) { const e = p.locator(s).first(); if (typeof v === 'boolean') await e.setChecked(v); else { await e.fill(v); await e.blur(); } } await quiet(p, 2500); }
async function kept(p, name) { const lost = [];
  for (const [s, v] of FILL[name]) { const e = p.locator(s).first(); const x = (await e.count()) ? (typeof v === 'boolean' ? await e.isChecked() : await e.inputValue()) : 'gone'; if (x !== v) lost.push(`${s} is ${x}, was ${v}`); }
  return lost; }
const bar = (p, st, ms = 120000) => p.waitForFunction((s) => { const b = document.querySelector('#jobbar'); return b && b.dataset.state === s; }, st, { timeout: ms, polling: 100 });

(async () => {
  const browser = await chromium.launch(); const P = {}; const names = Object.keys(SCREENS);
  const all = (f) => Promise.all(names.map((n) => f(n, P[n])));
  try {
    for (const n of names) P[n] = await open(browser, n);
    await all((n, p) => quiet(p));
    // what is opened on the way to the inputs: a class with its edit form, a layer, the New batch form
    await P.classes.locator('#classes-page a[onclick*="classes-class"]').first().click(); await P.classes.waitForSelector('#classes-edit_text', { timeout: 60000 });
    await P.batches.click('#batches-new'); await P.batches.locator('#batches-form .purp').first().click(); await P.batches.waitForSelector('#batches-size', { timeout: 60000 });
    LIST.batches = '#batches-overlap'; await all((n, p) => quiet(p));

    // ---- 1. no job ----
    const text = {};
    await all(async (n, p) => { await openList(p, n); await mark(p, FRAME[n]); text[n] = await selectText(p, FRAME[n]); });
    const op0 = {}; await all(async (n, p) => { op0[n] = await isOpen(p, n); });
    await new Promise((r) => setTimeout(r, IDLE_MS));
    for (const n of names) { const p = P[n];
      const same = await frameSame(p, FRAME[n]), g = await gone(p), d = await redrawn(p), t = await selected(p), o = await isOpen(p, n);
      say(same, `idle ${n} page node`, same ? 'the same node after 15 s' : 'another node after 15 s');
      say(g === 0 && d === '', `idle ${n} nothing drawn`, `${g} elements replaced; drawn: ${d || 'nothing'}`);
      say(op0[n] && o, `idle ${n} open select`, `${LIST[n]} open before: ${op0[n]}, after: ${o}`);
      say(text[n].length > 0 && t === text[n], `idle ${n} selected text`, `"${t}"`); }
    await all((n, p) => p.keyboard.press('Escape'));

    // ---- 2. unsaved input while a report job runs, fails and succeeds ----
    await all((n, p) => fill(p, n)); await all((n, p) => mark(p, FRAME[n]));
    const check = async (when) => { for (const n of names) { const l = await kept(P[n], n), same = await frameSame(P[n], FRAME[n]);
      say(same, `${when} ${n} page node`, same ? 'the same node' : 'another node'); if (FILL[n].length) say(!l.length, `${when} ${n} input`, l.join('; ') || `${FILL[n].length} kept`); } };
    const R = P.results, tpl = path.join(root, 'reports', 'design_report.qmd'), good = fs.readFileSync(tpl);
    fs.writeFileSync(hold, 'hold'); fs.writeFileSync(tpl, '---\ntitle: x\n---\n\n```{r}\nstop("no such figure in the test")\n```\n');
    await R.click('#results-rep_go'); await all((n, p) => bar(p, 'running')); await new Promise((r) => setTimeout(r, 3000)); await check('running');
    fs.unlinkSync(hold); await all((n, p) => bar(p, 'failed', 180000)); await R.waitForSelector('#results-job_outcome [role=alert]', { timeout: 20000 }); await quiet(R, 2500); await check('failed');
    await R.evaluate(() => { window.__log = []; window.__e = document.querySelector('#results-job_outcome pre'); });
    await new Promise((r) => setTimeout(r, 11000));
    const e = await R.evaluate(() => ({ same: window.__e.isConnected, text: window.__e.innerText, log: [...new Set(window.__log)].join(', ') }));
    say(e.same && /no such figure in the test/.test(e.text) && e.log === '', 'failed message stays', `${e.text} | drawn in 11 s: ${e.log || 'nothing'}`);
    // a file of the shown data really changes (another program writes it): the parts that show it are drawn again, the input stays
    const lay = fs.readdirSync(path.join(root, 'data', 'processed'), { recursive: true }).map(String).find((f) => /layers.titles\.\w+_v1.manifest\.json$/.test(f)); const lf = path.join(root, 'data', 'processed', lay);
    await P.classes.evaluate(() => { window.__log = []; }); fs.utimesSync(lf, new Date(), new Date(Date.now() + 5000));
    const seen = await P.classes.waitForFunction(() => window.__log.includes('classes-class_panel'), null, { timeout: 30000 }).then(() => true, () => false); await quiet(P.classes, 2500);
    const lk = await kept(P.classes, 'classes'); say(seen && !lk.length, 'data change classes input', `drawn again: ${seen}; ${lk.join('; ') || 'kept'}`);
    fs.writeFileSync(tpl, good); await R.click('#results-rep_go'); await bar(R, 'running');
    await R.waitForFunction(() => !document.querySelector('#results-job_outcome [role=alert]'), null, { timeout: 20000 });
    await R.waitForFunction(() => { const b = document.querySelector('#jobbar'); return b && b.dataset.state !== 'running'; }, null, { timeout: 240000 });
    const s = await R.locator('#jobbar').innerText(), st = await R.locator('#jobbar').getAttribute('data-state'); say(st === 'finished', 'report made', s);
    await all((n, p) => bar(p, 'finished')); await quiet(R, 2500); await check('finished');
    const out = await R.locator('#results-outputs').innerText(); say(/\.html/.test(out) && !/\.(pdf|docx)/.test(out), 'only the ticked format', out);
  } catch (e) { say(false, 'run', String(e.stack || e).split('\n').slice(0, 3).join(' | ')); }
  console.log(`DONE ${bad}`); await browser.close(); process.exit(bad ? 1 : 0);
})();
