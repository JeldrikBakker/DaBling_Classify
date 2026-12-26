# Validation on the reference machine

_Task 15 part C. The workbench was rebuilt (tasks 08b–15) in a Linux container with R 4.6.1, without Ollama and without
a route from Docker builds to CRAN. This list is what has to be checked on the reference machine before the workbench
is handed over. Each item: what to do, what to expect, and what to do when it differs. Record the outcome of every item
(date, result, the run folder or log) at the end of this file, and every deviation in `docs/DECISIONS.md`._

**Reference machine:** Windows, 64 GB RAM, 16 cores, a GPU, R **4.5.3** (the version `renv.lock` pins), Quarto CLI,
Ollama at `http://localhost:11434` with `qwen3:14b`. Run R with a UTF-8 locale (`Dutch_Netherlands.utf8` as on the
original runs, or `LC_ALL=C.UTF-8` in a shell); since D-C4 no result depends on which UTF-8 locale.

**General rule when something differs:** do not re-reference to make it pass (D-C1). Keep the run folder, note the item
number, the files and the size of the difference, and stop for the reviewer. Re-referencing needs a documented cause
and the diff shown in DECISIONS, on the reviewer's decision.

---

## 0. A fresh container: setup script, then the quick gate

The environment of 2026-11-24 started from an empty container (no R, no packages, no data) and lost every untracked
file of the old one (DECISIONS, "Environment rebuilt"). The rebuild is now a script.

1. In a fresh Ubuntu 24.04 container (the cloud environment "DaBling_Classification" runs it at start):
   `bash scripts/setup_container.sh` — R 4.6.1 with the reference BLAS / LAPACK, Quarto 1.5.57, the renv library, the raw
   data (SHA-256 checked), the unit tables, the per-class counts.
2. `LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R --gate quick`.
   - *Expected:* `GATE PASSED: 48 checks, 0 failed`; `Rscript -e 'sessionInfo()'` names `blas/libblas.so.3` (not
     OpenBLAS); `runs/lockbox_access.jsonl` (tracked in git) gives "Test set used: 3×" before any new promotion.
   - *If it differs:* a failed step of the script stops it (`set -e`): note the step. A gate check failing on a fresh
     container is a finding about the environment, not the code: compare `sessionInfo()` (BLAS, package versions) with
     the container of 2026-11-24 (DECISIONS) before anything else.

## 1. Clone and restore

1. `git clone https://github.com/JeldrikBakker/DaBling_Classify.git` into a fresh folder; check out `main`.
2. In the project folder: `Rscript -e "renv::restore(prompt = FALSE)"` (Rtools45 installed; README, "On Windows").
   - *Expected:* every package of `renv.lock` installs for R 4.5.3, without excluding or pre-installing anything; no
     package is upgraded or downgraded. On Windows `.Rprofile` takes the packages from a dated Posit Package Manager
     snapshot that has a `duckdb` binary (task 17 part A; about 10 minutes on GitHub's Windows runner).
   - *If it differs:* note the package and the message; if it is `duckdb`, check that
     `getOption("renv.config.repos.override")` shows the snapshot (R started in the project folder?). Never run `renv::snapshot()` to "fix" the lockfile (README of task 08: a partial snapshot once removed
     most packages). A version that cannot be installed at all: stop, note it.
3. `Rscript -e "sessionInfo()"` — R 4.5.3, the locale is UTF-8.
4. Copy the raw data into the root (`train_norwaydata_2026-01-13.parquet`, `test_norwaydata_2026-01-13.parquet`) or run
   `Rscript scripts/00_fetch_data.R`; both are checked against `config/data_checksums.tsv`.
   - *If a checksum differs:* the data is not the data of the committed runs. Stop.
5. ESCO: `Rscript scripts/prepare_esco.R` (or copy `data/raw/esco/` and `data/processed/esco*` from the container's
   transport archive).
6. Copy from the transport archive what git does not hold: `cache/llm/` (12,562 call records + 17,157 embeddings),
   `data/processed/`, `splits/` if absent, and `runs/` (the run folders the reports and the lockbox log refer to).

## 2. The offline suite

`Rscript -e "testthat::test_dir('tests/testthat')"` (about 20–30 minutes).

- *Expected:* 0 failed, 0 errors. The count is testthat's, warnings included; on the container the final count was
  **5,262** with the last Legacy test still in, and the re-run of part C on the merged commit is in DECISIONS (task 15
  part C). A different total with 0 failed / 0 errors is not a failure by itself (`docs/instruction_book_notes.md`:
  totals count warnings); explain it.
- Tests that need the real data or ESCO skip when the data is absent (count the skips).
- *If a test fails:* note the file and test. A failure in a test of text handling (normalisation, tokenisation,
  sorting) points at a platform difference: D-C3 / D-C4 promised locale independence; report it, do not patch around it.

- One R process per test file, several at a time, with a summary per file (task 17):
  `Rscript scripts/17_suite.R --jobs 3`.
- **Windows, December 2026:** green on GitHub's Windows runner since task 17 part E+G (results below).

## 3. The quick gate and the full gate (R 4.5.3 on Windows against references made on two platforms)

```
Rscript scripts/11_regression_gate.R --gate quick
Rscript scripts/11_regression_gate.R --gate full --runner design
```

- *Expected:* quick gate **48 checks, 0 failed**; full gate **166 checks, 0 failed** (about 2 hours; M3 is trained with
  `thread = 1`).
- **Where to look first if a check fails — the references were not all made on one platform:**
  - M0a and the label-free ladder: references from the original Windows runs (task 08) — Windows should reproduce
    these at least as closely as Linux did (Linux: byte-identical).
  - **M0b: the gate holds within one platform; between platforms the difference is reported** (D-C1, reviewer
    2026-11-29). The M0b reference is now the Linux run `tests/reference/20261124_192237_1f5cc5` (R 4.6.1, gcc 13.3,
    glibc 2.39, reference BLAS 3.12.0; its `environment.json` says so). On Windows the gate sees another software
    platform and prints M0b's checks as "(other platform) … reported, not gated"; the summary line counts them. **Write
    down the reported figures** (top-1 codes that differ of 10,000, aggregate max |diff|): so far 96 (Linux, lost
    container, against Windows) and 122 (this container against Windows), aggregate metrics up to 0.0016. For a
    comparison with the former Windows reference itself (kept, not gated): `Rscript scripts/11_regression_gate.R --gate
    full --methods M0b_tfidf_logreg --reference tests/reference_windows --runs M0b_tfidf_logreg=runs/<the new M0b run>`
    — Windows against Windows should be close to identical; if not, that is the finding to report.
  - **Compiled packages:** binaries and source builds gave the same M0b result on Linux (task 16 part B); the gate's
    M0b difference across platforms comes from the floating-point path of the LiblineaR fit, not from how a package was
    installed. Every run folder now records its platform (`environment.json`: CPU, OS, R, compiler and flags, libc,
    BLAS / LAPACK) — copy it into the results table when a check moves.
  - **The CPU model is recorded and shown, not part of the platform** (D-C1, reviewer, task 16 part C): the gate's
    "environment (info)" line names it when it differs; when a check **fails** while the CPU model differs from the
    reference's, the gate prints "`<method>`: CPU differs from the reference: check this first (reference …, this run …)".
    Do that first: the Windows machine's CPU is not the container's (Intel Xeon @ 2.10 GHz), and a vectorised BLAS or a
    `-march` build can make the CPU select the arithmetic.
  - **M3:** the reference is the deterministic `thread = 1` run made on Linux (`tests/reference/20261016_073254_3328ae`).
    **Windows against Linux at `thread = 1` has never been tested** (DECISIONS, task 08b closing). A difference within
    the M3 tolerance (aggregate 1e-3, ≤ 1 % top-1 codes) passes; a larger one is a finding about fastText across
    platforms, not a broken engine — run M3 twice on Windows (`thread = 1`): if the two Windows runs are identical, the
    platform difference is documented and the reviewer decides on a second reference.
  - Strict checks (1e-8, identical codes) failing on M1/M2a: compare `predictions_full` scores; float noise up to
    ~1e-15 from the BLAS summation order is absorbed by D-C2's rounding to 12 significant digits. Anything larger:
    stop.
- The gate writes nothing but its run folders (D-C5): `git status` must show no change in `splits/` or
  `data/processed/` afterwards.

## 4. ESCO parity (R 4.5.3)

```
for m in M0a_majority M1_stem_maxcode M2a_kw_maxcode M2a_full_maxcode M0b_tfidf_logreg; do
  Rscript scripts/02_harness.R --config config/esco_isco.yml --method $m --full --regression
done
```

The loop above is for a Linux shell. In cmd, typed at the prompt (in a `.bat` file: `%%m`):

```bat
for %m in (M0a_majority M1_stem_maxcode M2a_kw_maxcode M2a_full_maxcode M0b_tfidf_logreg) do Rscript scripts/02_harness.R --config config/esco_isco.yml --method %m --full --regression
```

- *Expected* weighted accuracy: M0a **0.0918** (and its HARD CHECK "OK"), M1_stem_maxcode **0.3509**, M2a_kw_maxcode
  **0.3887**, M2a_full_maxcode **0.4224**, M0b **0.6100**. 0 LLM calls.
- *If it differs:* as item 3.

## 5. R 4.5.3 against R 4.6.1

The container results (tasks 08b–15) were produced with R 4.6.1; the lockfile and the reference machine use 4.5.3.
Items 2–4 are the comparison; in addition:

1. A design run on dev with the deliverable preset in sample mode, on both versions if the container is still
   available: `Rscript scripts/13c_design_run.R --config config/norway_nace.yml --preset deliverable --sample 10000`.
   Compare the run folders' `result.json` metrics per row. *Expected:* identical, apart from M3 rows if fastText
   differs across platforms (item 3).
2. `Rscript scripts/01c_health_setup.R --config config/norway_nace.yml --reproduce` — the sealed splits are reproduced
   byte-identically (exit 0) on Windows; repeat with `config/esco_isco.yml`.
   - *If it differs:* a `seen_in_train` difference on a few rows is the case of 2026-10-15 (texts ending in U+00A0,
     ucrt vs glibc), fixed by D-C3; seeing it again means D-C3 does not hold on Windows. Stop.

## 6. The Norwegian deliverable through the GUI, screen 1 to the report

Start `Rscript -e "shiny::runApp()"` and open it in a browser.

1. **Data:** the list **Project** shows the files in `config/`; press **Open** at `norway_nace`. The page reloads, the
   header says `norway_nace` and the file is now `config/norway_nace.local.yml`, a working copy (a `config/config.yml` that
   was already there stays as it is and is in the list too). If the data are not there yet, the page names the two
   `.parquet` files and the folder they belong in. `git status` stays clean. Then the status card shows train 440,746 · dev 44,080 · test 110,182 (locked),
   283,490 unique texts of 440,729, test texts seen in train 40 %, "Test set used: 3×" (or the current count).
   - *Switching:* open the first project again and come back: each keeps its own lock, runs, labels and model. Also do it
     while a job runs: the note above the files names the job and its project, and the bar at the top does the same.
2. **Setup:** the health check runs as the background job (status bar with stage and elapsed time); the sealed setup
   stays; **Next** locks.
3. **Enrich › Classes:** the layers listed with version, cost and seen flag; the class table shows records and unique
   texts per class (from the precomputed counts; opening takes < 3 s, task 15 part B).
4. **Label › Batches:** existing batches and rounds; the reference-index state.
5. **Design:** choose the preset *Norwegian deliverable*, check "What will run" and the cost box, **Run** on dev; the rows
   colour as they run; the status box shows the current row, step and ETA.
6. **Results:** the table matches the design run's `result.json` files; choose the best row; promote it **only if the
   reviewer wants a counted test use** (the reason field is mandatory; the counter goes up by one). Without a promotion,
   the report shows "not validated".
7. **Make report** (HTML, PDF, Word): the three files land in `reports/out/`; open the HTML, follow the **Other formats**
   links to the PDF and the Word file (they must open: fixed in task 15 part B).
8. Measure the opening time of every screen (first opening after a restart). *Expected:* each < 3 s on this machine;
   container figures: Data 2.4 s, Batches 2.3 s, Results 2.2 s, the others ≤ 0.8 s.

- *If something differs:* note screen, action and the message in the status bar; the same action by script
  (`R/screens_cli.R`, `scripts/15_screens.R`) is the comparison — if the script gives the expected result and the GUI
  does not, it is a GUI defect (the parity test should have caught it: report it).

## 7. `renv::restore()` from a production export's lockfile

The exports of task 14b (Norway fastText, ESCO logreg) were lost with the container on 2026-11-24 and are not rebuilt
(reviewer). An export needs a promotion: promote a row on screen 5 with a reason (**counted**, one more use of the test
set; ESCO's logreg is the cheap choice: 1.6 MB), then **Export for production**.

1. Copy the ESCO export folder outside the project; in it: `Rscript -e "renv::restore(lockfile = 'renv.lock')"`
   in a fresh library (`renv::init(bare = TRUE)` first, or `RENV_PATHS_LIBRARY` pointing at an empty folder).
   - *Expected:* only the packages of the export's lockfile (no shiny); R version as in the lockfile.
2. `Rscript predict_cli.R input.csv output.csv` with a CSV of a few ESCO texts (the README of the export gives the
   columns), or in R: `source("export.R"); predict_new(c("software developer", "nurse"))`.
   - *Expected:* the output contract (`doc_id, code, score, rank`) plus `score_calibrated`, `route`, `threshold_used`.
3. The export validation of task 14b on this machine: in the workbench session, `export_validate()` on the promotion
   run (or the export test `tests/testthat/test-export-production.R`, which uses the same clean-session runner).
   *Expected:* identical codes, ranks, scores and routes against the promotion's stored predictions (task 14b: 741
   ESCO records, 10,000 Norwegian records, max differences 0).
- *If restore fails:* note the package; the lockfile is written from the workbench's own lockfile restricted to the
  declared packages (v2 rule 8) — a missing dependency is a declaration gap: report which block it belongs to.

## 8. Docker build of the ESCO export

In the ESCO export folder: `docker build -t esco-export .` then
`docker run --rm -v "%cd%":/data esco-export /data/input.csv /data/output.csv`.

- *Expected:* the image builds (`rocker/r-ver:<R version of the lockfile>`, system libraries, `renv::restore()`), the
  container predicts the CSV, and the predictions equal those of item 7 for the same texts.
- **Not done in the container:** the base image was pulled and the apt step ran, but the build container had no route
  to CRAN, so `renv::restore()` failed and no image was built (task 14b). This item is the first real build.
- *If the build fails:* the step and its log; a missing system library is added to the Dockerfile template
  (`R/export_production.R`), with the reviewer's approval, as an engine change on its own branch.

## 9. PDF through Typst on Windows

`Rscript scripts/14c_report.R --config config/norway_nace.yml --design aggregate_check_v1 --formats html,pdf,docx`

- *Expected:* three files in `reports/out/`; the PDF (Typst, bundled with Quarto: no LaTeX) has about 9 pages for this
  design; tables are not cut off; Norwegian characters (æ ø å) render; the HTML's **Other formats** links open the PDF
  and the Word file next to it.
- *If it differs:* a Quarto version older than 1.4 has no Typst; note `quarto --version`. Fonts missing on Windows show
  as boxes: note which characters.

## 10. Ollama as provider, with the cache

1. **Settings:** provider *Ollama (local)*; **Refresh models** lists `qwen3:14b`; **Test connection** makes **one** chat
   call of about 60 tokens and shows reachable, latency, JSON schema accepted, and the model fingerprint.
   - This is the one real call of this list. **Permitted by the reviewer (2026-11-24)** under the token rule: budget
     1 call, ~60 tokens; record the tokens and the fingerprint in the results table.
2. **Cache rerun with 0 calls:** the class enrichment v0.1 of task 05 (623 codes) from the cache. `scripts/03_class_enrich.R`
   rewrites its output file, and a cached rerun changes that file's `from_cache` column — **so run it in a copy of the
   project** (a second clone with `cache/llm/` and `data/processed/` copied in), never in the working project:
   `Rscript scripts/03_class_enrich.R --config config/norway_nace.yml --prompt class_enrich_v0.1`.
   - *Expected:* `DONE ...: 623 codes | calls=0 cache=623 invalid=0`; the content columns of the output equal
     `data/processed/class_enrich_v0.1.parquet` of the working project.
   - *If calls > 0:* the cache key differs on this machine (model name, parameters or prompt text); stop it before it
     spends (Ctrl-C) and report the first key that missed — Ollama keeps the historical key byte for byte
     (`llm_cache_key()`), so a miss is a finding.
3. **Fingerprint:** `runs/hardware.json` of a new run records the Ollama version and the `qwen3:14b` digest. The cached
   Ollama class-enrichment records carry `model_digest` `bdbd181c33f2ed1b31c972991882db3cf4d192569092138a7d29e973cd9debe8`
   (all 1,140 cached Ollama records that carry a digest have this one; the 9,389 older text-enrichment records carry
   none); a different digest means a different model build: cached answers stay valid as
   records, but new calls are not comparable with them.

4. **Class enrichment from the app, a trial of 10 Norwegian codes** (task 17 part D): the clicks, the expected result and
   how to undo it are in `docs/tasks/task_17_part_D_report.md`. 10 real calls to the local model, no layer is made.

## 11. Background jobs on Windows: app closed, job killed, sleep, a server as a service

_Task 16 part C. The supervisor runs detached from the app (task 16 part A): on Linux in a session of its own (`setsid`),
on Windows as an unsupervised process (no `setsid` there). Checked in the container by `tests/testthat/test-app-browser.R`
(the real app in Chromium: (a) the app killed during a design run, (b) the job tree killed, then Resume; both results
identical to an uninterrupted run). Not yet checked on Windows._

1. **The browser test on Windows** (needs Node.js; once: `npm install playwright` and `npx playwright install chromium`
   in the project folder): `Rscript -e "setwd('tests/testthat'); testthat::test_file('test-app-browser.R')"`.
   *Expected:* 0 failed. Without Node the test is skipped: then do 2 by hand.
2. **By hand, on Norway in sample mode:** start the app (`Rscript -e "shiny::runApp(launch.browser = TRUE)"` in its own
   console window), run a design on dev with three or more rows; while it runs, **close the console window** (the app
   process ends). Start the app again. *Expected:* the status bar shows the job running "since <start time>", with its
   stage; it finishes and the result is in the Results table. Then start another design run and end its R processes in
   Task Manager (the supervisor `Rscript` and its child `R`). *Expected:* the status bar shows "Interrupted: ... At the
   interruption: ..." with **Resume** / **Discard**; Resume finishes the run in the same run folder. _GitHub's Windows runner, task 17 part E+G: the job went on
   and finished after the console ended by itself, after Ctrl+C and after its window was closed; the Task Manager case is covered by
   `test-resume.R` there. On this machine: not checked._ *If the job dies with
   the console window:* Windows ended the whole process tree — note it (item number, how the app was started) and stop
   for the reviewer; the supervisor's start (`.job_start_supervisor()` in `R/jobs.R`) then needs a Windows detach.
3. **Sleep and power settings.** A machine that sleeps freezes the job (it continues on waking); one that hibernates with
   a restart, shuts down or installs updates ends it (the app shows it as interrupted; Resume continues from the last
   checkpoint, task 16 part B). For long runs (the full gate ~2 h, promotions, searches) set *Settings > System > Power >
   When plugged in, put my device to sleep after: Never* (or `powercfg /change standby-timeout-ac 0`), and set the
   *active hours* of Windows Update to cover the run. *Expected:* a design run started before a 15-minute sleep finishes
   after waking with the same result as without the sleep (the run folder's `result.json` files); note the elapsed time
   (the sleep is in it).
4. **The app served as a service** (Shiny Server, Posit Connect, or a Windows service through e.g. NSSM): set **no idle
   timeout** for the app's R process (Shiny Server `app_idle_timeout 0;`, Connect *Idle Timeout* at its maximum), so the
   status bar does not go away while a user waits; and check that **stopping or restarting the service does not end the
   job** — a service manager may end the whole process tree (NSSM: set `AppKillProcessTree 0`). *Expected:* as in 2, the
   restarted service shows the job running "since"; when it does not, note the service manager and its setting, and stop
   for the reviewer.

## 12. What is not on this list

- The colleague tests (trunk test, coder test, design test): `docs/trunk_test.md`.
- A real unlabelled population file for a project: none exists yet; the path is tested on the fixture and on ESCO
  (task 15 part A2).

---

## Results (fill in on the reference machine)

| Item | Date | Result | Run folder / log | Deviation (DECISIONS entry) |
|---|---|---|---|---|
| 0 Fresh container, setup script, quick gate | | | | |
| 1 Clone and restore | 2026-12-24 | **Failed** (`png` spelling, F2); worked around by hand; `duckdb` built from source in 23 min. Fixed in task 17 part A, verified on GitHub's Windows runner, **not yet on this machine** | findings of 24 Dec | task 17 part A |
| 2 Offline suite | | | | |
| 3 Quick gate / full gate | | | | |
| 4 ESCO parity | | | | |
| 5 R 4.5.3 vs 4.6.1 | | | | |
| 6 GUI, screen 1 to report | 2026-12-24 | ESCO instead of Norway: screens 1, 2, 4, 5 work, 7 design rows on dev (233 records); **no report** (F21); further findings F1–F27. Screen 3 and a promotion not tested | findings of 24 Dec | task 17 parts B–F |
| 7 restore from an export | | | | |
| 8 Docker build | | | | |
| 9 Typst PDF | 2026-12-24 | **Failed**, as every format (F21); failed again on 25 December; cause proven and fixed on the runner (8.3 temp path, part B), **not yet on this machine** | findings of 24 Dec | task 17 part B |
| 10 Ollama, cache, one call | | | | |
| 11 Background jobs on Windows (browser test, by hand, sleep, service) | | | | |

### Windows, December 2026

- **The reference machine, 24 December** (commit `5c0cc33c`, R 4.5.3, ESCO): `docs/tasks/bevindingen_windows_24dec.md`.
  Items not in the table's result column were not done.
- **GitHub's Windows runner, 25 December** (run `51707175969`; not the reference machine, so it fills no row above):
  restore, the ESCO design run, the browser test of item 11.1 (22 / 0, not skipped) and the production-export tests pass.
  The report failed, and the offline suite had 31 failures and 21 errors in 15 of 59 files; the causes are in
  DECISIONS, task 17 part A. Items 11.2–11.4 (closing the console window, sleep, a service) are still open, and one
  test there says a job may stop when the app *ends normally*: do 11.2 also by closing the app with Ctrl-C.
- **The same runner after part B** (run `51762320273`): the report works in all three formats and the locked test set's
  refusal is confirmed; the suite has 28 failures and 5 errors in 4 of 59 files (DECISIONS, task 17 part B). **On the
  reference machine the report still has to be checked** (item 9; its short temp path is `GEBRUI~1`).
- **The same runner after part C** (run `51821831455`): with no job running no screen is drawn again, and unsaved input
  survives a report job that runs, fails and succeeds (real app in Chromium, all nine screens). The suite has 27 failures
  and 5 errors in the same 4 files, now of 61. **Not yet seen on the reference machine.**
- **The same runner after part F** (run `51838338400`): the project list, working copies and switching pass in the real
  app (38 / 0, not skipped); the suite has 26 failures and 5 errors in 4 of 63 files. **On the reference machine:** still
  to do, item 6.1 with the existing `config/config.yml`.
- **The same runner after part E+G** (run `51909986343`): the suite is green for the first time, 67 files, 6,349 expectations, 0 failed. A background job survives the end of the app, Ctrl+C and a closed
  cmd window (runs `51899791108`, `51900565240`). **On the reference machine:** nothing of parts C, D, E and F has been seen yet;
  the full list is in `docs/tasks/task_17_part_EG_report.md`.
