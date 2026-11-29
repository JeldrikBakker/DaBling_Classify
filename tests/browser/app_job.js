// tests/browser/app_job.js -- the browser side of tests/testthat/test-app-browser.R (task 16 part C): drives the REAL app
// (shiny::runApp in a temporary copy of the workbench with the fixture project) through Playwright / Chromium.
//   node tests/browser/app_job.js <url> <command> [args]
// Commands (each opens a fresh page, as a user who reloads or comes back):
//   run_design <name> <dsl file>   Design screen: rows + name, Run; waits until the job bar shows the job running
//   expect_running                 waits for the job bar of a running job with its "since" time (a re-attached job)
//   wait_done <seconds>            waits until no job runs; prints the job bar (finished) if shown
//   resume                         waits for the "Interrupted" line, prints it, presses Resume, waits until it is gone
// Prints one line "OK <command>: <text>" or "FAIL <command>: <reason>" (exit code 1); the R test reads it.
const { chromium } = require('playwright');
const fs = require('fs');

const [url, cmd, ...rest] = process.argv.slice(2);
const shot = process.env.WB_TEST_SHOT || '';

async function connected(page) {
  await page.goto(url, { waitUntil: 'load', timeout: 60000 });
  await page.waitForFunction(() => window.Shiny && Shiny.shinyapp && Shiny.shinyapp.isConnected(), null, { timeout: 60000 });
  await page.waitForSelector('#wb_header *', { timeout: 60000 });
}
const barText = async (page) => (await page.locator('#jobbar').count()) ? (await page.locator('#jobbar').innerText()).replace(/\s+/g, ' ').trim() : '(no job bar)';

(async () => {
  const browser = await chromium.launch();
  const page = await browser.newPage({ viewport: { width: 1400, height: 1000 } });
  try {
    await connected(page);
    let out = '';
    if (cmd === 'run_design') {
      const [name, dslFile] = rest;
      await page.evaluate(() => Shiny.setInputValue('wb_goto', 'design|', { priority: 'event' }));
      await page.waitForSelector('#design-dsl', { state: 'visible', timeout: 30000 });
      await page.fill('#design-dsl', fs.readFileSync(dslFile, 'utf8'));
      await page.fill('#design-name', name);
      await page.locator('#design-name').press('Tab');
      await page.waitForTimeout(1500);                        // the parsed design follows the inputs
      await page.click('#design-run');
      await page.waitForSelector('#jobbar[data-state="running"]', { timeout: 60000 });
      out = await barText(page);
    } else if (cmd === 'expect_running') {
      await page.waitForSelector('#jobbar[data-state="running"] .wb-job-since', { timeout: 30000 });
      out = await barText(page);
    } else if (cmd === 'wait_done') {
      const secs = Number(rest[0] || 300);
      await page.waitForFunction(() => !document.querySelector('#jobbar[data-state="running"]'), null, { timeout: secs * 1000, polling: 500 });
      out = await barText(page);
    } else if (cmd === 'resume') {
      await page.waitForSelector('.wb-job-interrupted', { timeout: 30000 });
      out = (await page.locator('.wb-job-interrupted').first().innerText()).replace(/\s+/g, ' ').trim();
      await page.click('.wb-job-interrupted .wb-job-resume');
      await page.waitForFunction(() => !document.querySelector('.wb-job-interrupted'), null, { timeout: 30000, polling: 300 });
    } else throw new Error('unknown command ' + cmd);
    if (shot) await page.screenshot({ path: shot, fullPage: false });
    console.log(`OK ${cmd}: ${out}`);
    await browser.close(); process.exit(0);
  } catch (e) {
    let bar = ''; try { bar = await barText(page); if (shot) await page.screenshot({ path: shot }); } catch (_) {}
    console.log(`FAIL ${cmd}: ${String(e.message).split('\n')[0]} | job bar: ${bar}`);
    await browser.close(); process.exit(1);
  }
})();
