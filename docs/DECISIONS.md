# DECISIONS

Methodological and setup decisions a reviewer might question. Newest first.

## 2026-10-16 — Task 09 part B, decisions of the review

- **Blank texts are not unique texts; they are reported apart (card and profile agree).** A blank text is NA, empty or white
  space only (the task-01 profile's own definition). The status card now leaves blanks out of both the unique count and the
  total and shows them as a separate "N blank": **283,490 unique of 440,729 texts, 17 blank** (15 NA + 2 white-space-only).
  The profile counts **286,587** exact distinct texts of the same 440,729 non-blank rows. Both exclude blanks, so the
  denominator is identical; the remaining 3,097 difference is only the normalisation (white space 766, case 382, trailing
  punctuation 1,949 once the empty key is no longer counted). No non-blank text normalises to the empty key (0 found). This
  supersedes the earlier "283,491 / 440,746" (which counted the 17 blanks as one empty key). Test: `test-shell-build.R`.
- **Wording:** Dutch keeps "beheerder / codeur" for the Batches and Coding sub-tabs. German: a blocked step is
  **"blockiert"** (was "gesperrt"), the locked test set stays **"gesperrt"**.

## 2026-10-16 — Task 09 part B: i18n; project name; "unique texts" on the status card

- **Interface language is a user setting, data language a project setting.** The choice is stored per user in
  `tools::R_user_dir("classification-workbench", "config")/settings.json` (`WB_USER_SETTINGS` overrides the path for tests);
  a missing/corrupt file or an unknown language means English. The page is built in the stored language; the shell switches
  at once, the **Legacy modules switch at the next page load** (a notification says so): they are one static container
  because their start-up `updateSelectInput()` calls (config list, prompts, text variants) are lost when the UI is rebuilt
  after the server has started (tried and rolled back). `R/i18n.R`: `i18n(key, ...)` (named so because `t()` is the transpose),
  tables `inst/i18n/{en,nl,de}.json`, English is the reference and the fallback; a key missing in another language falls back
  to English and is **logged once** per session; an unknown key returns itself (and is logged once).
- **Scope of the translations:** English is complete (216 keys, 123 of them `ui.*` = every label, heading, button and notification
  that used to be hard-coded in `R/mod_*.R`). Dutch and German (112 keys each) cover the stepper, screen and sub-tab titles,
  Previous/Next, the status card, the job bar, the restart dialog, all help texts and the primary buttons of the legacy modules;
  the other `ui.*` labels fall back to English. **The German table is to be checked by a native speaker**, and the Dutch one is
  the reviewer's to check; both start from the mockup's own stepper strings.
- **No hard-coded UI strings** (`test-i18n.R` + `tests/testthat/helper-i18n-scan.R`): the R parser walks `R/mod_*.R`,
  `R/shell.R` and `app.R` and fails on any string constant that reaches a text-bearing call (headings, buttons, labels,
  notifications, `need()`, table `metric` names) unless it is a technical id (lower-case/digits/`_.:/#%-`), a CSS/layout argument,
  a language autonym (English / Nederlands / Deutsch) or inside `i18n()`/`ns()`. 138 offenders were converted
  mechanically (the English text is the key's value, so behaviour is unchanged); a second test proves the scanner is not
  vacuous. Keys built from names (`step.<s>`, `title.<s>`, `sub.<screen>.<sub>`, `placeholder.<task>`) are checked separately.
- **project.name** is an optional field of `config/schema.yml` (`project: name:`); `validate_project()` requires non-empty
  text when given; the header shows it and falls back to the config file's name. Set to `norway_nace`, `esco_isco`,
  `esco_none` in the committed configs. (This also fixes the header showing "Project: config" for the local copy.)
- **The 404 was the favicon:** the browser asked `/favicon.ico` (the console line "Failed to load resource ... 404"; Playwright
  does not report favicon requests as responses, which is why a network log showed nothing). The shell now sends
  `<link rel="icon">` (the project's `dabling_icon.png`) and a `<title>`; a headless-browser walk through all screens, both
  languages and Legacy then logs no HTTP or console error.
- **"Unique texts" on the status card is normalised: 283,491 of 440,746; the task-01 profile counts raw: 286,587.** Both are
  right for what they count. The profile (`scripts/01_profile.R`, `docs/01_data_profile_summary.md`: "distinct texts 286 587",
  154 142 duplicate records = 34.97 %) counts exact strings of the 440,729 non-blank activity texts. The card counts distinct
  `proj_normalise_text()` keys (D-C3: NFC, lower-case, white space collapsed, trailing punctuation stripped) over all 440,746
  rows, so 15 NA and 2 blank rows form one empty key. Reproduced from the data: 286,589 exact distinct strings incl. the
  empty ones = 286,587 non-blank + 2; trim and white-space collapse remove 766 of them, lower-casing 382 more, stripping
  trailing punctuation 1,950 more -> 283,491 (3,098 fewer). **Why normalised:** it is the key the `seen_in_train` flag and the
  duplicate/leakage logic use, so "unique" on the card means "texts the workbench treats as the same text"; the unit of work
  of v2 rule 2 will be defined in task 10 on this key, and that task should also decide whether blank texts are counted.
  The mockup's 286,587 is the raw profile figure.
- Tests: `test-i18n.R` (9), project.name cases in `test-project.R`.

## 2026-10-16 — Task 09 part A: shell and job manager

- **Job manager (`R/jobs.R`, no shiny).** One background job app-wide via `job_run()` (callr); a second start is refused
  with an error of class `wb_job_busy`. The child reports through files: `runs/jobs/<id>/status.json` (stage, progress,
  the run folder(s) it produces; `job_progress()` / `job_note_run()` are no-ops outside a job, so scripts and the CLI are
  unaffected), `runs/gui_job.pid` (app-wide: pid, action, start, **process create time**, job dir) and a `job.pid` inside
  the run folder. **Cancel** kills the process tree and writes `ABORTED` into the run folder (a failed job gets it too);
  **restart detection** (`job_find_orphan()` / `job_resolve_orphan()`) offers wait / terminate; a stale pid file (process
  gone) is removed and its run marked ABORTED. `job_poll()` collects output and detects the end; `job_status()` gives
  action, stage, elapsed, ETA, progress for the status bar.
- **Fixed on the way:** the previous `find_live_job()` asked Windows' `tasklist` and therefore could not detect a live job
  on Linux; it now uses `ps` and compares the create time, so a recycled pid is not taken for the job (tested).
  `job_start()` (no callers left) is gone. Hooks in the engine: `start_run()` calls `job_note_run()`, `log_stage()` calls
  `job_progress()` (guarded, no-ops without a job) - the only engine edits; quick gate afterwards.
- **Progress and ETA are not invented:** a benchmark job's progress = methods finished / methods selected, with the stage
  text from `log_stage`; ETA = elapsed x (1-p)/p once p > 2 %, else "ETA -". Enrichment and rendering report the stage only.
- **Every long GUI action goes through the manager:** benchmark, enrichment (classes, texts) and report rendering (the
  render ran synchronously inside the observer before). Profiling and splits in the Project module stay synchronous
  (they are not in the task's list); they only check `job_busy()`. The `gui_*` functions stay callable synchronously, which
  the parity test uses (no callr process in that test).
- **Shell (`R/shell.R`, `app.R`, `inst/www/workbench.css` copied from the mockup):** header (brand, project, interface
  language, Legacy, Settings), stepper with per-step state (done / current / to do / blocked), status card, job bar,
  Previous/Next bar and five placeholder screens; sub-tab order Data > Setup > Classes > Texts > Batches > Coding > Design >
  Results. Screens 1-5 are built in tasks 10-14; Settings arrives in part C. **Legacy** (header) holds the old Project,
  Enrichment, Labelling and Benchmark modules in one static container (state survives navigation).
- **Status card definitions (until task 10):** *sets* = train file rows (incl. dev), dev, test (from the sealed manifest,
  as in the mockup); *unique texts* = distinct normalised primary texts of the train file (`proj_normalise_text`) over
  its rows; *seen in train* = share of `seen_in_train` in the sealed test ids; *open flags* = 0 (health check is task 10);
  *test set used* = distinct run ids with a real test read - regression-gate runs (scope "regression") and sample-mode runs
  excluded, so one run counts once, not twice. Step states: data done when the splits are sealed; enrich when the class
  enrichment layer exists; results when a finished run exists; later steps are blocked until the data step is done.
- **Observed:** the shell shows "Project: config" when the default `config/config.yml` copy is loaded (the name is the
  file's basename); a project chosen in Legacy > Project & data shows its own name. Deviation to settle in task 10.
- `R/i18n.R` and `inst/i18n/en.json` exist in a minimal form (key lookup, English fallback logged once); the Dutch and
  German tables, persistence of the user setting and the "no hard-coded string" test are part B. The mockup's own NL/DE
  stepper strings are the starting point.
- Tests: `test-jobs.R` (9, real callr processes: run, single job, progress/ETA, cancel -> ABORTED, failure, orphan,
  stale and recycled pid, no-ops), `test-shell-build.R` (8: navigation order, bars, status card, project state, counter,
  app.R builds). The jobs test went green at the first attempt, so no switch to Opus was needed. A headless-browser
  walk-through (stepper, Previous/Next through all sub-tabs, Legacy tabs, language switch) found no errors beyond one 404
  for a static resource (not investigated).

## 2026-10-16 — External-LLM policy per project (`llm.external_allowed`)

- **Decision (reviewer): the policy lives in the project config, not in the code.** `config/schema.yml` gains
  `llm.external_allowed` (bool, **default false**) and `llm.external_reason` (**required, non-empty text when
  `external_allowed` is true**). `validate_project()` enforces both (non-logical value or missing/blank reason -> error);
  `proj_external_allowed(cfg)` is the accessor the task-09 provider layer must call before any request to a provider that
  is not a local Ollama (OpenAI, a remote `openai_compat` base URL, ...). A project without the field is treated as false.
- **Set to true (with reason):** `config/norway_nace.yml` - "public open data, published by SSB on MinIO for WP10";
  `config/esco_isco.yml` and `config/esco_none.yml` - "public ESCO data". `config/example.yml` shows `false`.
- **CLAUDE.md:** "only for public demo data" replaced by "only for projects with `llm.external_allowed: true`"; the
  per-project policy is a new bullet under LLM discipline. An allowed project still needs the per-task permission and
  token estimate of the token rule before any call.
- **Mockup deviation to report in task 09:** the Settings mockup has a plain checkbox "Data may be sent to an external
  provider"; with this decision it must also ask for the reason when switched on (the yaml requires it).
- Tests: `test-project.R` (+2: field semantics, the three committed configs and `example.yml`). Quick gate after the
  change: PASSED, 48 checks. No LLM call involved.

## 2026-10-16 — OpenAI connectivity test (2 calls max, permission given for this test only)

- **Scope/permission:** the reviewer allowed at most two calls: `GET /v1/models` (no model call) and **one** chat
  completion. Done exactly so; no further calls. `OPENAI_API_KEY` was present in the environment (never printed or
  stored). Token estimate before the call: ~550 prompt + 150-210 completion tokens, `max_tokens` 600.
- **Models:** 135 ids returned. Chat-capable small tiers: `gpt-4.1-nano`, `gpt-4o-mini`, `gpt-5-nano`, `gpt-5.4-nano`
  (+ dated variants), newer families `gpt-5.x`/`gpt-6`. **Tested: `gpt-4.1-nano` (`gpt-4.1-nano-2025-04-14`).** Chosen
  as the smallest tier that accepts `temperature 0` and `seed`: the `gpt-5*-nano` models are reasoning models and
  do not take a temperature, so a call there could have wasted one of the two calls.
- **Call:** `doc_enrich_v0.3` (system + user, unchanged text), one Norwegian text from the cached subsample (orgnr
  993235040, 235 characters, `input_language` no), `response_format = json_schema` strict with the v0.2/v0.3 schema
  (`main_activity`, `normalised_text`, `keywords`, `ancillary`, `input_language`), temperature 0, seed 1.
- **Result:** HTTP 200, **latency 2.68 s** (Qwen3:14b local, cached record: 2.68 s), **555 prompt + 144 completion
  tokens** (Qwen3: 510 + 211), finish `stop`, no reasoning tokens, `cached_tokens` 0. **JSON valid** with exactly the
  five schema fields, all non-empty, correct types. **Bokmål: yes** (no Nynorsk markers; `virksomheten`, `driver`,
  `tilbyr`, `innen`, `samt`; `input_language` = "no").
- **Content vs the cached Qwen3 answer (not identical, as expected; same fields filled):** `main_activity` practically the
  same. `normalised_text`: both cover the four stated activities; gpt-4.1-nano also folds the premises letting
  ("framleie og utleie av egne lokaler") into the sentence, Qwen3 leaves it only in `ancillary`. `keywords`: Qwen3 three
  descriptive phrases; gpt-4.1-nano three short terms ("seil", "tekstiler", "maritime sektor"), dropping the consulting
  and Italian-language activities. `ancillary`: Qwen3 only the premises clause (as a string in the cache record);
  gpt-4.1-nano a list of two, one of which ("konsulentbistand innen kultur og språk") is not boilerplate. One text
  only - no quality conclusion; the keyword coverage and the ancillary rule would need a labelled comparison first.
- **Cost (one call extrapolated):** the API returns no prices; at the published list price as I know it, **USD 0.10 per
  1M input and 0.40 per 1M output tokens (not re-verified today)**, this call cost USD 0.000113, i.e. about
  **USD 0.113 per 1 000 texts** (input 0.056 + output 0.058); 10 000 texts ~ USD 1.1, the 99 874-document test ~ USD 11.
  Caveats: one text of average-to-short length; ~480 of the 555 prompt tokens are the fixed system prompt (a prompt-cache or
  batch discount was not tested and would lower the input share); price per token must be checked against the current
  price list before any real use. For reference the Qwen3 route costs no money but ~2.7 s per text on the local GPU.
- No code was built for this; the data policy for any real use of an external API (public demo data only, CLAUDE.md
  known problem 6) is unchanged.

## 2026-10-16 — Task 08b closing: M3 reference replaced (thread = 1), re-referencing rule

- **Decision (reviewer): the M3 reference is the deterministic thread = 1 run.** `tests/reference/20260905_172209_0af0f2`
  (the original Windows run) was replaced by `tests/reference/20261016_073254_3328ae` (the thread = 1 run whose
  twin 20261016_073257_b95dad is bit-identical; same file set as the other references, no predictions, no model files).
  **Cause:** the Windows reference was ONE realisation of a multithreaded fastText training (Hogwild SGD, 8 threads,
  not reproducible), so it can never serve as a reproducibility reference - not even on the same machine.
  **Recorded run-to-run variation of multithreaded training (8 threads, same seed, this machine):** top-1 codes differ in
  **2.9 %** of the evaluation documents between two runs; accuracy **0.7216-0.7247** (Windows run 0.7230); the
  difference to the Windows run was 3.4-3.7 %. Benchmarks may stay multithreaded and report this variation.
- **Diff shown (old Windows reference -> new thread = 1 reference, full test):** accuracy 0.7230 -> 0.7214 (-0.0016), top-5
  0.9241 -> 0.9216, top-10 0.9591 -> 0.9582, macro-F1 0.5392 -> 0.5446, weighted-F1 0.7188 -> 0.7178; top-1 codes differ in
  595 of 10 000 eval docs (5.95 %) and in 4 497 of 99 874 full-test docs (4.5 %); all 20 files of the reference folder
  change (metrics, curves, confusion, per-division, eval_docs, cost, hardware, session info). The M3 fit time changes
  59 s (32 threads) -> 790 s (1 thread, 4-core Linux).
- **Gate criteria unchanged for M0b and M3** (aggregate metrics 1e-3, <= 1 % differing top-1); per-class values and the
  calibration/coverage curves stay informational, not gated, for these two. Windows vs Linux at thread = 1 is untested.
- **D-C1, addition - re-referencing rule:** a reference in `tests/reference` may only be replaced with a **documented cause**
  and the **diff shown** (which files/fields, how many rows, the headline numbers old -> new) in DECISIONS.md, on the
  reviewer's explicit decision. Never to make a failing gate pass silently. Done so far: M1 curve files (D-C2 artefact,
  part D) and M3 (this entry).
- **Full gate, final run (after the re-reference; `--gate full`, 4 224 s; runs started 08:06-09:16):** **PASSED, 70 of 70
  checks.** M0a, M1_stem_maxcode, M2a_full_maxcode strict (metrics/curves maxabs 0; codes and ranks identical on 99 874
  docs; scores <= 5e-13). M0b: aggregate max diff 0.0008 (tol 1e-3), bootstrap 0.0004, strata 0.0008, top-1 differs
  in 96 of 10 000 eval docs (0.96 %). M3 (thread = 1): **reproduces its new reference exactly** (all diffs 0; top-1
  0 of 10 000 and 0 of 99 874) - a third independent run, 1 h later. ESCO parity (full, `config/esco_isco.yml`,
  `--regression`, 0 LLM calls): M0a 0.0918, M1_stem 0.3509, M2a_full 0.3644, M0b 0.6100, unchanged; `test-gui-parity.R`
  20 expectations pass; offline suite 97 tests, 0 failed. `splits/` and `data/processed/` untouched by all runs.

## 2026-10-16 — Task 08b part E (addendum): reviewer decision on the gates, M3 thread = 1

- **D-C1 final.** Strict methods (M0a, M1_stem_maxcode, M2a_full_maxcode): metrics 1e-8; codes, rank orderings, split
  ids and hashes identical; calibration/coverage curves 1e-3. **M0b and M3** (platform-sensitive): **aggregate metrics
  within 1e-3** (`eval_metrics.json` without the `per_division` keys, `eval_bootstrap.json`, `strata.json`) and
  **at most 1 % differing top-1 codes**; per-class values, confusion counts and the calibration/coverage curves are
  reported but not gated for these two. This replaces the earlier proposal (bootstrap interval, 2 % / 5 %).
- **Two gates** (`--gate quick|full`, CLAUDE.md, README): *quick* = M0a, M1_stem_maxcode, M2a_full_maxcode after every
  part that touches the engine; *full* = plus M0b and M3 at the end of every task and before promotion or delivery,
  together with the ESCO parity run and `test-gui-parity.R`.
- **M3 is trained with `thread = 1` in the gate** (`--m3-thread 1`; `cfg$m3$thread`). The bundled fastText binary has no
  `-seed` option (passing one aborts); its internal seed is the constant default, so the seed is fixed by construction.
  **Determinism verified:** two independent full runs with thread = 1 (20261016_073254_3328ae and 20261016_073257_b95dad,
  run concurrently) give a bit-identical `ft_model.bin` (md5), identical `predictions_full` (998 740 rows),
  `predictions`, `eval_docs`, `coverage_curve`, `per_division`, `confusion` and identical JSON metrics (tolerance 0).
  Fit time 790 s (thread = 1) vs 361 s (8 threads, here) vs 59 s (the Windows 32-thread reference).
- **Deviation of the thread = 1 run from the Windows reference (trained with 8 threads):** accuracy 0.7214 vs 0.7230
  (-0.0016), top-5 -0.0025, top-10 -0.0009, macro-F1 +0.0054, weighted-F1 -0.0010; largest aggregate difference 0.0081
  (the macro-F1 family) against the 1e-3 criterion; **top-1 differs in 595 of 10 000 eval docs (5.95 %) and in 4 497 of
  99 874 full-test docs (4.5 %)** against the 1 % criterion. **The M3 check of the full gate therefore FAILS against the
  current reference** - not because the engine changed, but because the reference is one realisation of a multithreaded
  training (for comparison, two 8-thread runs here differ from each other in 2.9 % of the top-1 codes). Benchmarks may
  stay multithreaded; the run-to-run variation is the reported figure (top-1 2.9 %, accuracy 0.7216-0.7247).
  **Decision pending:** replace the M3 reference by the deterministic thread = 1 run (the gate is then exact on this
  platform; Windows vs Linux at thread = 1 is untested), or relax the M3 criteria.
- Full-gate status with this session's runs: M0a, M1, M2a strict PASS; M0b PASS (aggregate max diff 0.0008, top-1
  0.96 %); M3 FAIL as above (60 of 65 checks pass).

## 2026-10-16 — Task 08b part E: complete gate, `scripts/11_regression_gate.R` (D-C1 amendment for M0b/M3)

- **The standard gate is `scripts/11_regression_gate.R`** (README): it runs `02_harness.R --full --regression` per
  method (or compares existing runs with `--runs`), compares with `tests/reference`, prints PASS/FAIL per check and
  exits 1 on any failure. Originals' `predictions_full.parquet` are used when still on disk.
- **Result, Norwegian full, Linux/R 4.6.1, 4 cores:** M0a, M1_stem_maxcode, M2a_full_maxcode: all 45 checks pass at the
  D-C1 tolerances (metrics maxabs 0; curves 0; codes/ranks identical on 99 874 docs; scores <= 5e-13).
  **M0b and M3 cannot meet 1e-8 by construction** and are checked against the reference bootstrap intervals:
  - **M0b_tfidf_logreg** (3 750 s: vec 113 + tune 1 153 + fit 2 389; the Windows/32-thread reference fit took 1 667 s).
    vocab 108 258 and best_cost 30 identical, dev accuracy identical to 1e-4, headline accuracy 0.7037 = 0.7037,
    top-5 -0.0003, top-10 -0.0001, macro-F1 +0.0002. **Top-1 differs in 96 of 10 000 eval docs (0.96 %) and in 738 of
    99 874 full-test docs (0.74 %)**; strict D-C1 would see max |diff| 0.14 in per-division values (a few classes).
    *Control:* on this machine the pre-08b engine (commit 7cffe6e) and the current engine give the same M0b model
    (sample 20 000: top-1 differs in 1 doc = the D-C2 tie, scores <= 5e-13). So the deviation from the Windows
    reference is not caused by 08b; the likely cause is LiblineaR's tolerance-stopped solver reacting to last-bit
    floating-point differences between platforms (not tested directly: no Windows machine here).
  - **M3_fasttext** (8 threads Hogwild SGD): two runs here with the same seed differ from each other in 2.90 % of the
    eval-doc top-1 codes (accuracy 0.7247 vs 0.7216); against the reference 3.74 % and 3.37 %
    (3 019 / 99 874 and 2 832 / 99 874 on the full test); accuracy 0.7230 (ref) vs 0.7247 / 0.7216, all headline
    metrics inside the reference 95 % bootstrap intervals (largest diff macro-F1 +0.0030).
  - **Proposed amendment of D-C1 (reviewer to confirm):** for M0b and M3 the gate requires (a) identical key structure,
    (b) headline metrics inside the reference bootstrap interval, (c) top-1 disagreement <= 2 % (M0b) / 5 % (M3), and
    reports the actual deviations. All other methods stay strict.
- **ESCO parity (second dataset, `config/esco_isco.yml`, full mode, sealed `splits/esco_isco`, no LLM calls):**
  M0a 0.0918, M1_stem_maxcode 0.3509, M2a_full_maxcode 0.3644 (0 calls, 0 tokens; enrichment from cache), M0b 0.6100,
  i.e. the documented ladder 0.092 / 0.351 / 0.364 / 0.610 (DECISIONS 2026-09-06). `test-gui-parity.R` (CLI core vs GUI,
  incl. the ESCO project) passes. No ESCO run folders were committed, so there is no byte-level ESCO reference.
- **Lesson:** a script that R is executing (`Rscript scripts/02_harness.R`) must not be edited while it runs: R reads
  the file lazily, and an edit after `DONE` produced a parse error ("unexpected comma", exit status 1)
  in the two long runs; the run folders were complete.
- `tests/reference_prev` removed after the gate was green (recoverable from commit eed84be). `scripts/11_tie_report.R`
  renamed `scripts/12_tie_report.R`.

## 2026-10-16 — Task 08b part D: harness hygiene (D-C5)

- **D-C5 The harness reads, never writes, canonical data.** In full mode `run_benchmark()` loads the canonical
  splits (`splits_load()`), verifies them against the sealed `content_sha256` in `manifest.json`
  (train ids, dev ids, test `orgnr/div2/seen_in_train`, and the recomputed `eval_subsample`) and **stops with
  "SPLITS INTEGRITY"** on any deviation or when the manifest is missing/unsealed. It no longer writes
  `splits/` or `data/processed/` (class text and Klass-note tables are rebuilt in memory; a copy goes to the
  run folder). The previous behaviour overwrote the canonical splits and derived tables on every run.
  Sample mode still generates throw-away splits inside the run folder.
- **New splits only on request, as a NEW version:** `scripts/02_harness.R --regenerate-splits <version>` calls
  `regenerate_splits()` -> `splits/versions/<version>/` (sealed; never overwrites; the run is not started) and a
  run uses it with `--splits-version <version>`. The GUI's `gui_make_splits()` already followed this pattern.
- **Why content hashes instead of parquet bytes.** The old manifest `sha256` hashed the parquet *files*; bytes
  depend on the arrow writer (version, compression, metadata), so the same split hashed differently on another
  machine (observed: train/dev ids identical in content, different bytes), and the test hash was taken before
  `test_ids.parquet` was rewritten with `seen_in_train` - it never matched the file. `content_sha256` hashes the
  decoded rows in a canonical text form (tab-separated, doubles `%.17g`). The old values are kept as
  `sha256_parquet_bytes_legacy`.
- **Sealing (one-time):** `splits_seal()` recorded the content hashes of the existing sets as they are:
  `splits/`, `splits/esco_isco`, `splits/esco_none` and the two `splits/versions/seed*` sets. `splits/` and
  the subsample were verified to equal what the engine regenerates (the full-mode run reproduces the sealed
  subsample hash). `splits_seal()` refuses to run twice.
- **Gate runs:** `--regression` logs scope `"regression"` (the original scope in `what`); `rv_lockbox()` ignores
  them. Cleanup of the local, untracked `runs/lockbox_access.jsonl` (backup kept in the session scratchpad):
  **42 lines (21 full-mode runs of M0a/M1_stem_maxcode/M2a_full_maxcode, 2 scopes each)** were removed, not the 5
  expected - every full-mode entry in that file stems from this environment's gate runs. 132 `*_sample` lines
  from the test suite remain (they do not count in the "full" view). The real counter of the Windows machine was
  never part of this checkout.
- **UTF-8 config:** `load_config()` reads the YAML with `readLines(encoding = "UTF-8")` + `yaml.load`, so
  `config/norway_nace.yml` (prompt_language "Norwegian Bokmål") loads under the bare `C` locale (tested in a
  `LC_ALL=C` subprocess); `txt_check_locale()` still warns.
- Tests: `tests/testthat/test-splits-readonly.R` (8); the fixture parity test now creates its splits explicitly.

## 2026-10-16 — Task 08b part C: noise-robust scores (D-C2) and the revised gate (D-C1)

- **D-C2 Scores are rounded to 12 significant digits once, right after `predict()`** (`canonicalise_predictions()`
  in `R/contract.R`, applied in `run_benchmark()` to the subsample, full, excluded and dev predictions; the
  cosine and logreg top-k are also chosen on rounded scores). Rows are re-ranked per document by
  **score descending, then code ascending** (radix, NA last); document order and columns are kept; the
  function is idempotent. Everything downstream (calibration bins, coverage thresholds, ranks) therefore
  sees noise-free input. Test: `tests/testthat/test-canonicalise.R`; impact report: `scripts/12_tie_report.R`.
- **D-C1 (revised).** Metrics within **1e-8**; predicted codes, rank orderings, split ids and content hashes
  **byte-identical**; calibration and coverage curves within **1e-3** (see the known exception below).
  Timing/hardware/session fields excluded; parquet/JSON file md5 is never used.
- **Ties created by rounding, full test (99 874 docs), measured on the original Windows predictions:**

  | method | top-k entries | exact ties in raw scores | NEW ties from rounding | of which change the order | top-1 changed |
  |---|---|---|---|---|---|
  | M0a_majority | 99 874 | 0 | 0 | 0 | 0 |
  | M0b_tfidf_logreg | 998 740 | 2 | 5 | 2 (2 docs) | **2** |
  | M1_stem_maxcode | 929 683 | 162 266 | 0 | 0 | 0 |
  | M2a_full_maxcode | 960 589 | 42 750 | 0 | 0 | 0 |
  | M3_fasttext | 998 740 | 21 474 | 0 | 0 | 0 |

  Max score change from rounding 5e-13. The 2 M0b top-1 changes are probabilities equal within 1e-12;
  the M0b reference must be refreshed for them in part E (effect on the 10 000-doc metrics unknown until then).
- **Result after D-C2 (Norwegian, full):** M1 under `C.UTF-8` and `nl_NL.utf8` gives identical predictions
  (scores identical, maxabs 0); versus the Windows predictions codes/rankings identical. Metrics of M0a, M1,
  M2a identical to `tests/reference_prev` (maxabs 0); M0a and M2a curves identical too (`<=1.3e-9`).
- **Known exception (M1 only, a reference artefact, not a regression):** in the pre-08b M1 run 3 documents
  had a cosine of 1 + 2e-16, which put them in a separate calibration bin 11 (`before.table.*11`) and made them
  the first three points of the coverage curve (threshold 1.0). Rounding makes them exactly 1.0, i.e. bin 10
  (n 95 -> 98, w 678.6 -> 718.9; the bin-11 keys disappear). `coverage_curve` JSON differs <= 2.5e-4,
  `reliability` <= 1.7e-3, and **91 of 10 000 `coverage_curve.parquet` threshold values (the first 0.06 % of
  coverage) differ by up to 0.033**.
- **Decision (reviewer):** the old M1 reference contained an **artefact** - a cosine of 1 + 2e-16 forming its own
  calibration bin and the first coverage points; a cosine cannot exceed 1, and D-C2 corrects it. The M1 reference
  files `eval_calibration.json`, `reliability.json`, `coverage_curve.json` and `coverage_curve.parquet` in
  `tests/reference/20260904_192652_6e8cb3/` were **refreshed from run 20261016_053907_0abca8**; the 1e-3 curve
  tolerance of D-C1 stays. `tests/reference_prev` (pre-08b copy) is kept until part E is green.

## 2026-10-16 — Task 08b part A: locale independence of all text handling (D-C4)

- **D-C4 One rule for the whole engine** (`R/text_locale.R`): lower-casing `txt_lower` (stringi/ICU,
  project language code, fixed default `en_US`); sorting/ordering `txt_sort`/`txt_order`
  (`method = "radix"`, code-point order, NA last); factor levels, `table`, `split` on character keys
  via `txt_factor`/`txt_table`/`txt_split`; word tokenisation `txt_tokenizer(locale)`; every tie broken
  by an explicit key (most-frequent label then smallest code in M0a; report tables `-N` then key).
  `unique()` and data.table `by=` are order-of-appearance and locale-free; sorted distinct sets use
  `txt_sort(unique(x))`. `load_engine()` sources it first and `txt_check_locale()` **warns** (never
  fails) when LC_CTYPE is not UTF-8, because reading non-ASCII YAML/data still needs UTF-8.
- **Root cause of the C.UTF-8 drift (found by diffing tokens per document, not assumed):** it was **not**
  `itoken()`. In text2vec 0.6.6 `itoken(preprocessor = identity)` has no lower-casing, and
  `create_vocabulary()` already ties-breaks by `setkeyv(term_count, term)` (C-locale radix). The drift
  came from **`text2vec::word_tokenizer`**, i.e. `stringi::stri_split_boundaries(type = "word")` with the
  *session default locale*: under C.UTF-8 that is `en_US_POSIX`, whose break rules split `m.v` / `b.la`
  into two tokens; under `nl_NL` they stay one token (18 extra rows, 542 changed ranks, 16 top-1 codes,
  scores up to 0.25). Base `tolower` in `.stem_tokenizer` and `.ft_norm` was replaced as well, although
  it was not the cause. **Pitfall:** stringi silently ignores pseudo-locales (`"root"`, `"und"`, `""`) and falls back to the session
  default, so a **real** locale (project `language.code`, else `en_US`) is always passed.
- **Not changed:** `R/utils_*.R` and `R/legacy/` (base-prototype code that `load_engine()` does not
  source); `SnowballC::wordStem` (C code, verified locale-independent on the test strings).
- **Proof (Norwegian, full):** M1_stem_maxcode under `C.UTF-8` vs `nl_NL.utf8`: 929 683 rows each, codes
  and rankings identical, scores identical (maxabs 0). Same for M2a_full_maxcode (960 589 rows). Against the
  original Windows predictions: codes and rankings identical, scores <= 3.3e-16; M0a identical (tolerance 0).
  Metrics identical to `tests/reference_prev` (maxabs 0); the only remaining >1e-8 differences are the
  known M1 calibration/coverage curve ones, handled by D-C2 (part C).

## 2026-10-16 — Task 08b part B: Unicode-safe text key (D-C3)

- **D-C3 `proj_normalise_text()` is locale-independent.** stringi, explicit: NFC -> `stri_trans_tolower`
  with the project language code (`cfg$language$code`, "root" if absent) -> NFC -> every
  `\p{White_Space}`/`\p{Z}` (incl. U+00A0, U+202F, U+3000) to one plain space -> trim -> strip trailing
  `\p{P}\p{S}`/space. Before: base `tolower`, `\s` and `[[:punct:][:space:]]`, whose behaviour on NBSP
  depends on the OS/locale (Windows ucrt vs glibc). Tests: `tests/testthat/test-normalise.R`.
- **`seen_in_train` regenerated** (`splits/test_ids.parquet`): exactly **2 of 110 182** test rows change,
  both FALSE -> TRUE: orgnr 951192147 and 930777080. Train and dev ids are identical. Neither row is in
  `eval_subsample` (10 000) or `eval_subsample_v1_incl00`, so no benchmark number moves.
- **Why exactly these two rows flipped (checked):** both pairs differ only by a trailing U+00A0 after the
  final full stop. 930777080: the *test* text ends in U+00A0 and the matching train texts do not.
  951192147: the test text is plain ASCII and its matching *train* text ends in U+00A0. The Windows
  key kept the NBSP (`\\s` without UCP and TRE `[[:space:]]` do not match it), so the keys differed;
  glibc and the new key strip it. The normalisation covers this deliberately: any `\\p{White_Space}` /
  `\\p{Z}` (incl. U+00A0) is collapsed, trimmed, and stripped when trailing after punctuation.
- **tests/reference needs no update:** M0a, M1_stem_maxcode and M2a_full_maxcode re-run with the new
  key give metrics identical to `tests/reference_prev` (the pre-08b copy); the only M1 deviations are the
  known float-noise ones in calibration/coverage curves, addressed by D-C2 (part C).

## 2026-10-15 — Environment move to Linux/R 4.6.1; regression gate D-C1

- **D-C1 Regression gate.** After any engine or environment change: all metrics equal within **1e-8**;
  **byte-identical** (data, `all.equal(tolerance = 0)` on the ids) for split ids, hashes, predicted
  codes and rank orderings. Timing/hardware fields (`eval_cost`, `hardware`, `run_meta`, `summary`,
  `session_info`) are excluded; parquet/JSON *file* md5 is not used (writer metadata differs).
- **Environment:** Ubuntu 24.04, R **4.6.1** (lockfile says 4.5.3; apt offers no 4.5; accepted),
  packages restored from Posit Package Manager Linux binaries (noble); a few (Matrix 1.7-4, rpart,
  nlme, ...) were built from source because no binary of that exact version exists.
- **Locale is part of the environment.** Run with `LC_ALL=nl_NL.utf8` (the reference machine was
  `Dutch_Netherlands.utf8`; generate with `locale-gen nl_NL.UTF-8`). With the container default
  (`C`) YAML configs containing non-ASCII fail to load; with `C.UTF-8` M1_stem_maxcode drifts
  (18 extra prediction rows, 16 top-1 codes, scores up to 0.25 off) - tokenisation is locale dependent.
- **Result (Norwegian, full, `config/norway_nace.yml`):** M0a: all data identical (tolerance 0).
  M1_stem_maxcode and M2a_full_maxcode: `eval_metrics`, per-division, bootstrap, confusion identical;
  predicted codes and rankings identical, scores differ <= 3.4e-16 (BLAS summation order). That float
  noise moves some isotonic bins / coverage-curve points beyond 1e-8 for M1 (`eval_calibration`
  `n/w` of bins 10/11 and `reliability.mean_pred10`; `coverage_curve` 16 of 4000 points up to 1.2e-4);
  cause: `calibrate.R` isotonic step / `coverage.R` thresholds on near-tied scores. M2a: 0 deviations.
- **Split flag deviation:** `seen_in_train` differs for 2 of 110 182 test rows vs the committed split
  (texts ending in U+00A0). Cause: `proj_normalise_text()` whitespace handling differs between
  Windows ucrt and glibc. Committed splits were restored (`git checkout splits`); the harness
  **rewrites `splits/` and `data/processed/` on every run** - restore them after gate runs.
- **LLM:** M2a_full_maxcode reproduced with 0 LLM calls, 0 tokens (Ollama not reachable here);
  `cache/llm` unchanged at 10 529 files.
- Raw-data hashes (`config/data_checksums.tsv`) were computed at first download (no earlier record).

## 2026-09-06 — Task 08 Part C: generic class prompt, docs, parity; second dataset's ladder completed

- **D-B28 The class-enrichment prompt is generic; the label-free ladder runs on the second dataset.**
  - **Point 8** — `prompts/class_enrich_v0.2.md` removes the keyword **floor** ("as many as the title
    and notes support, at most 25; never repeat or pad") and takes the **classification name, the unit
    domain and the output language from the project config** (`classification.name`,
    `classification.domain`, `language.prompt_language`) — the prompt text itself is dataset-neutral.
    `scripts/03_class_enrich.R` is now config/prompt-driven (`--config` / `--prompt`): codes come from
    `build_class_text()` (the codes that occur in the data), notes are attached only when the project
    has a Klass notes file, else "None". The M2a assembly (`build_m2a_class_text` /
    `class_text_from_notes`) now writes the project's **default-variant** column and works **without
    notes** (`codes_notes_from_titles`), so `run_benchmark` builds M2a for any project. Ran v0.2 on
    **ESCO** (417 fresh calls over 420 ISCO codes, **0 invalid JSON**, 282k tokens, 22.4 min → cached);
    added **M2a_kw (0.344)** and **M2a_full (0.364)** to the ESCO run and report, completing the
    label-free ladder there (M0a 0.092 → M1_nb 0.111 → M1_nb_maxcode 0.124 → M1_stem 0.351 → M2a_kw
    0.344 → M2a_full 0.364; supervised M0b 0.610). The **Norwegian v0.1 artefact is untouched**;
    Norway M2a_full re-verified **byte-identical** (acc 0.3708) after the M2a refactor. The doc-enrich
    (M2b/M2c) prompt takes language via `render_user({language})` from the config too; the committed
    Norwegian `doc_enrich_v0.3` spells the language out (reference) and the text side is not run for ESCO.
  - **Point 9** — `README.md` gains a "Projects" section (the concept, how to create a project through
    the intake, what a config declares); `CLAUDE.md` gains the **genericity hard rule** (nothing
    dataset-specific outside `config/`, the Klass provider and the fixture; method ids are identifiers).
  - **Point 10** — `test-gui-parity.R` gains the **ESCO** project (sample-mode CLI vs GUI parity);
    `test-configs.R` loads **every** `config/*.yml`, validates it against the schema, and builds document
    text and class text without error.
- **Acceptance criteria.** (1) The genericity grep over the **live engine** (`R/*.R` minus the Klass
  provider) is **clean**; the only remaining dataset-specific text is in `config/*.yml`, `R/klass_notes.R`
  (Klass provider), the tests' fixture, the gated Norway-analysis chunks of the report, and the one-off
  Norwegian reproducibility scripts in `scripts/`. (2) All four Norwegian regression methods reproduce
  **byte-identically** from `config/norway_nace.yml` and the canonical splits sha256 is unchanged.
  (3) A second, non-NACE dataset goes **file → report through the GUI without a code change** — the
  genericity fixes are complete, so a fresh project now needs no engine edit (ESCO's full ladder,
  including the M2a rung, runs and renders). (4) `classification.source = none` works. (5) The intake
  writes a config `validate_project()` accepts that a script runs without the GUI.

## 2026-09-06 — Task 08 Part B: data-intake tab + a second (non-NACE) dataset end-to-end

- **D-B27 The Project & data tab is a data-intake flow on the engine.** `R/intake.R` holds the
  testable core — read a preview (csv/parquet, path or upload), infer a column mapping, build a
  schema-conforming project config from the intake choices (`intake_build_config`), save it as
  `config/<name>.yml` (`intake_save_config`, validated), a **generic profiler** (`profile_project`,
  the task-01 profiler made dataset-agnostic: row counts, label distribution via the target rule,
  per-role text stats, cross-split leakage), and `make_project_splits` (respects a `split` column,
  else the two files). `R/mod_project.R` is a thin GUI over these (existing projects open from the
  selector); `R/gui_actions.R` adds `gui_new_project` / `gui_profile_project` / `gui_project_splits`.
  Acceptance met: the intake writes a config `validate_project()` accepts and a script runs it without
  the GUI (`tests/testthat/test-intake.R`).
- **Second dataset — candidates considered (point 5).** Requirement: public, labelled, non-NACE,
  ideally a survey-answer coding set; synthetic BOTU only as a last-resort smoke test.
  - *ISCO/COICOP labelled survey answers* — the ideal, but public **microdata is confidential** and not
    downloadable; SurveyCodings.org offers coding *tools*, not labelled answers.
  - *Class dictionaries* (ISCO-08 structure, `occupationMeasurement::isco_08_en`, COICOP titles) — one
    text per code ⇒ **degenerate splits** (no multiple documents per class), rejected.
  - *AG News* (the prototype demo) — public + labelled but **topic** classification, not official-
    statistics coding, not WP10; rejected.
  - *Synthetic BOTU* — the fallback smoke test, not needed here.
  - **Chosen: ESCO occupations → ISCO-08** (`danieldux/ESCO` on Hugging Face, `esco_occupations.jsonl`).
    It won because it is public, labelled, non-NACE, official-statistics-relevant, has **many
    occupations per code** (real imbalance), a **different language** (English) and **entirely different
    column names** — exactly what a genericity test needs. Provenance: URL
    `https://huggingface.co/datasets/danieldux/ESCO/resolve/main/esco_occupations.jsonl`, fetched
    2026-09-06, sha256 `dec242a73229a58c…`, 3017 records. `scripts/prepare_esco.R` builds document =
    occupation (+ description), label = 4-digit ISCO code (target rule truncates to the 2-digit
    sub-major group, as NACE→2-digit), class titles = official ISCO group titles → 2276 train / 741
    test, 436 codes, 43 groups. The config was created **through the intake** (`config/esco_isco.yml`);
    the data are gitignored (`data/raw/`, `data/processed/`), only the config is committed.
- **Point 6 — ran the ladder + M0b on ESCO full-mode and rendered the report; genericity bugs found
  (each missed in Part A), all fixed:**
  1. Full-mode splits + class text were written to the shared `root/splits` / `data/processed/` → now
     **project-scoped** (`cfg$paths$splits` / `cfg$paths$class_text`; default = the old shared paths, so
     Norway stays byte-identical).
  2. `run_benchmark`/`gui_run_benchmark` defaulted `text_variant = "activity_purpose"` (nonexistent for
     other projects) → default to `cfg$text$default_variant`.
  3. `M0b` required an `m0b` config section (tf-idf ngram) → `fit_m0b` now defaults the params (Norway
     sets them, so unchanged); the intake also writes an `m0b` block.
  4. `gui_render_report` **ignored** its `run_dirs` argument and always rendered every run (mixing
     projects) → it now passes `execute_params(runs=…)`; `resolve_report_runs(NULL)` filters to the
     newest run's project so an unfiltered report is coherent.
  5. `benchmark_report.qmd` was pervasively Norway-specific → "83 divisions" made dynamic; the setup
     table reads the run's **project** manifest (from the run's own `config.yml`); confusion / per-label
     / reliability use `find_any` (variant-agnostic); the enrichment-ladder, 2×2 text-design, ablation,
     learning-curve and register error-analysis chunks are gated behind `norway_report`; the paired and
     hardcoded-test-parquet chunks are guarded. The ESCO report renders with the generic panels only
     (43 labels, ESCO splits, no Norwegian methods).
  6. The benchmark tab's Text-field selector was hard-wired to the NACE variants → an app-wide
     `active_cfg` now flows from the Project tab to the Benchmark tab, which offers the **active
     project's** variants and runs the active project's config.
  7. Paths were assumed root-relative → `proj_path()` accepts absolute paths too (relative unchanged).
  8. The **LLM class-enrichment rung** (M2a) needs a generic class prompt; the committed
     `class_enrich_v0.1` is Norwegian (NACE/Bokmål). This prompt-genericity gap is deferred to Part C
     point 8 (a generic `v0.2`, run on the second dataset), as the task specifies. ESCO ladder (weighted
     acc): M0a 0.092, M1_nb 0.111, M1_nb_maxcode 0.124, M1_stem_maxcode 0.351, M0b 0.610.
- **Point 7 — `classification.source = none` works.** `config/esco_none.yml` (created via the intake)
  loads, profiles, splits and runs the **supervised** methods (M0a 0.092, M0b 0.610); the **label-free**
  methods (which score against class texts) are refused by the engine with a clear reason and **greyed
  out** in the benchmark picker (`available_methods()$needs_class_text` + the shared `active_cfg`).
- **Norway byte-identity preserved throughout:** every engine change kept relative-path behaviour, so
  the Norwegian M0a stays md5-identical and the canonical splits sha256 is unchanged.

## 2026-09-06 — Task 08 Part A: project abstraction + config-driven engine (genericity restored)

- **D-B26 A project is a config; the engine reads columns and rules from it.** `config/schema.yml`
  documents every field; `R/project.R::validate_project()` enforces it and the `proj_*()` accessors are
  the single place the engine reads a project's id/label/text columns, target rule, class-text variants,
  stemmer, stopwords and prompt language. The engine keeps two **internal canonical columns** — `orgnr`
  (id) and `div2` (derived eval label) — onto which a project maps its own columns (`data.id_col`,
  `labels.target_rule`); these two names are dataset-neutral placeholders, not in the genericity grep set.
- **Refactored to read from config (point 2):** `doc_text` rule → `proj_doc_text()` (the D-B6 fold
  generalised: first role as-is, second skipped when identical, further roles appended when non-empty —
  verified byte-identical to the old `build_doc_text_variant`); `splits.R` id/label/target + seen/unseen
  (`proj_normalise_text`); `class_text.R` builds `text_<key>` columns from `classification.*.title_variants`;
  the cosine methods select the class-text column and stopwords **by variant key** and take the stemmer from
  `language.stemmer`; `run_benchmark` reads the role columns from config; the `{language}` prompt slot is
  filled from `language.prompt_language` (additive — committed prompts that spell out the language have no
  slot, so cache keys are unchanged).
- **Grep (point 2) — remaining dataset-specific occurrences, all justified:** (a) `R/klass_notes.R` — the
  **Klass provider** (SN2025 note parsing, `text_nb/text_en`, Bokmål), explicitly exempt; (b) method **ids**
  `M1_nb`, `M1_en`, `*_maxcode` — historical identifiers runs/tests key on (logic is config-driven); (c)
  `config/norway_nace.yml` — the project config, exempt; (d) the tests' **fixture** and the fixture-derived
  test configs, exempt; (e) one-off `scripts/*.R` (task 00/01/04/05/07/08, `gen_results_*`) that produced the
  already-committed Norwegian artefacts — reproducibility scripts, not the engine/GUI runtime. The live
  engine (`R/*.R` minus the Klass provider) is otherwise clean; the enrichment-tab class-text preview was
  made generic (shows every `text_*` column).
- **Regression gate (point 3): 4/4 byte-identical.** Running `M0a_majority`, `M1_nb_maxcode`,
  `M1_stem_maxcode`, `M2a_full_maxcode` in full mode from `config/norway_nace.yml` reproduces the committed
  runs' `eval_metrics.json` **byte-for-byte** (md5-identical).
- **YAML gotcha found + guarded.** Unquoted `no` is YAML 1.1 boolean `false`, so `stopwords: no` silently
  became `FALSE` and disabled stopwords (M1 acc 0.284 → 0.261 on the first run). Fixed by quoting `"no"` in
  `norway_nace.yml`; `validate_project()` now rejects a non-string `language.stopwords` with a message that
  names the trap. `config/norway_nace.yml` and `config/schema.yml` are committed exceptions to the
  `config/*.yml` gitignore (they carry no secrets).

## 2026-09-06 — Report link served over http (browser-safe)

- **D-B25 The "open report" link is served over http, not `file://`.** The rendered report lives on
  disk, and the GUI link used a bare `href="benchmark_report.html"` which the browser resolved to a
  `file://` URL — blocked from an http page, so it opened two empty popups (RStudio viewer + browser)
  and never the report. Fix: `app.R` registers `shiny::addResourcePath("reports", <root>/reports)` at
  start-up, the link is now `/reports/<file>.html` with `target="_blank"`, and a `downloadButton`
  offers the same file (browser-safe fallback via a `downloadHandler` that copies the rendered HTML).
  Verified headless against a running app (not the RStudio viewer): `GET /reports/benchmark_report.html`
  returns **200** with the full 1 631 039-byte report; the app root also serves 200.

## 2026-09-05 — Dashboard & report performance (precomputed views + paired-bootstrap cache)

- **D-B24 Views are precomputed once; paired bootstraps are cached.** The Results panels and the
  report re-derived every view from the raw per-doc predictions on each read, and the 32 paired
  bootstraps (`B=1000`) were re-run on every render / GUI interaction (~35 s each). In the GUI that
  paired bootstrap ran on the single Shiny thread, which is what made the confusion panel "hang" — it
  waited behind the bootstrap. Fixes:
  - **P1** `finish_run()` writes six small JSON views per run (strata / per_division / confusion_top20
    / coverage_curve / reliability / block00.json) via `build_run_views()`; the `rv_` functions read
    only these. An old run with no JSON builds it once on first read, then reuses it. Written at
    `digits = 10` (faithful to the raw double). The full confusion stays available as
    `confusion.parquet`; view artefacts live in the (gitignored) run folders.
  - **P2** each paired bootstrap is cached under `runs/paired_cache/<hash>.json`, keyed on
    `(run A, run B, metric, B, seed, valid divisions)`; `cached_paired_bootstrap()` reads the cache and
    computes only on a miss. `valid_divisions` defaults to run A's `eval_metrics` so the GUI and the
    report produce the **same key** and share cache entries. The report's run resolution and the exact
    pair list now live in `report_views.R` (`resolve_report_runs`, `report_run_index`, `report_pairs`)
    so `scripts/09_perf_precompute.R` primes exactly the runs / keys the report reads.
  - **P3** measured on this machine (28 full runs): report render **1045.3 s → 13.4 s** (well under the
    1-minute target); confusion view ~12 ms → ~4 ms; the paired panel (the freeze's real cause)
    ~34 530 ms live → ~10 ms on a cache hit. Details in `docs/perf_dashboard.md`.
  - **P4** the change must not move a single number — it only relocates computation. `scripts/
    10_report_repro_check.R` diffs every table cell of the before/after renders: **IDENTICAL, 0
    differences across 11 tables**. (Plots are base64 images, not compared; the report's per-division /
    confusion tables are still computed inline from parquet.)

## 2026-09-05 — Dashboard hardening (background-job hygiene, robust results panels)

- **D-B23 One background job at a time, app-wide, and no half-written run can wedge a panel.** The
  Benchmark tab could be broken three ways: Run with no method selected, several runs started back to
  back, or an app restart while a `callr` process was still writing a run folder. Fixes:
  - **F1** `R/proc_guard.R::abort_incomplete_runs()` marks every timestamped run folder that has no
    `summary.json` (and no marker yet) with an `ABORTED` file; run after killing orphans and at app
    start. On the machine this round it marked **9** half-written folders after 7 orphaned `callr`
    workers (children of a dead VS Code R session) were terminated.
  - **F2** a shared `job` reactiveValues plus a pid file (`runs/gui_job.pid`) enforce **one** GUI job
    at a time: a status bar `busy: <action> since <time>` shows on every tab, all Run buttons are
    disabled while a job runs (`shinyjs::toggleState` gated on `job_busy()`), and at start
    `find_live_job()` detects a job still alive from a previous session (tasklist by pid) and offers
    **wait** or **terminate** (terminate also aborts its folder).
  - **F3** the Benchmark Run button is enabled only with ≥1 method selected; `output$methodpick`
    says *"Select at least one method above to enable Run."* when none is.
  - **F4** the shared report views (`R/report_views.R`) now guard on `.run_ok(dir)` — present
    `eval_metrics.json` **and** no `ABORTED` marker — so an incomplete/aborted folder is **skipped
    with a visible `run <id>: incomplete (aborted)` note** (a note row in tables, a note in plots)
    instead of erroring or leaving an eternal spinner. This holds for comparison, seen/unseen,
    paired, per-division, confusion, 00-block and the coverage/reliability plots. Each `rv_` function
    has a test against an empty **and** an ABORTED run-map (`tests/testthat/test-report-views.R`).
    Full suite **45/0** (16 benign warnings: `git`/`ollama` absent in the parity temp dir).
  - **F5** "Render report" **always** gives feedback. A `rstate` reactive holds `idle` → `busy` →
    the `gui_render_report()` result. The link area shows *"Not rendered yet."* **only** in `idle`
    (before the first click); a click flips it to a spinner (`busy`), then to the link+path on
    success or a red `render failed: <message>` on failure. `gui_render_report()` is wrapped in
    `tryCatch` so even a thrown error becomes an error-with-message, never a silent no-op; a click
    with no runs selected warns instead of rendering an empty report.
  - **F6** every registered method now carries a **human-readable label** (`register_method`'s label
    field), e.g. `M2a_full_maxcode` → *"+ LLM keywords, notes and examples"*, `M1_nb` → *"Title
    similarity (TF-IDF cosine)"*. The GUI and the report show `name (id)` — the readable name leads,
    the technical id stays visible (the method picker puts the id in small grey text under the name;
    tables put it in parentheses, the kable/DT equivalent of a tooltip). `.method_label()` in
    `report_views.R` reads the label from the registry (`available_methods()`); the report sources
    `load_engine()` so those names resolve there too, falling back to the bare id if the registry is
    absent. **Run folders, `summary.json$method`, the lockbox and every test still key on the id** —
    only the display changed. Labels asserted in `test-report-views.R`.

## 2026-09-05 — Single explicit engine load order (Shiny autoload bug fix)

- **D-B22 One load order in one place.** Shiny's `runApp()` auto-sources `R/` **alphabetically**
  (`loadSupport`), which loaded `method_fasttext.R` (it calls `register_method()` at source time)
  **before** `registry.R` → error. Fix: `R/_disable_autoload.R` disables that auto-loading, and
  `R/load_engine.R::load_engine()` sources the engine in one fixed order — registry + helpers first,
  then the `method_*.R` files, then `gui_actions` and the `mod_*.R` modules last. **`app.R`,
  `scripts/*.R` and the full-engine tests all call `load_engine()`** instead of keeping their own
  source lists, so the order lives in exactly one place. Verified headless: `load_engine()` runs
  clean (11 methods register) and `shiny::shinyAppDir(".")` returns a valid app object; full test
  suite 130/0. (Also fixed the Benchmark method picker: `available_methods()` returns a data.table,
  not ids.)
- **renv out-of-sync resolved.** `renv::status()` showed one real mismatch — **RColorBrewer**
  recorded as `1.1.3` but installed as `1.1-3` (a bad version string from an earlier `renv::record`).
  `renv::snapshot(type = "all")` rewrote the lockfile to match the installed library (RColorBrewer
  1.1.3 → 1.1-3, plus 5 previously-unrecorded installed packages, 167 → 172). The remaining
  `renv::status` "inconsistent (used = n)" note lists recommended R packages (MASS, survival, …) and
  test/dev tools (testthat, waldo, …) that are correctly recorded but not auto-detected as direct
  dependencies — benign, left as is.

## 2026-09-05 — Task 04 Part C: Benchmark tab, shared core, reproducibility proof

- **D-B21 The harness core is a shared `run_benchmark()`** (`R/run_benchmark.R`). `scripts/02_harness.R`
  is now a thin CLI wrapper that parses args and calls it; `gui_run_benchmark()` calls the same
  function. So the GUI and the CLI cannot drift apart, and the **parity test**
  (`tests/testthat/test-gui-parity.R`) guards the wiring (config, seed, order): a CLI-core run and a
  `gui_run_benchmark()` run produce **byte-identical `eval_metrics.json`** — verified on the synthetic
  fixture (M0a, M1_nb) and on the real data in sample mode (M0a, M0b, M1_nb), **PASS 5 / FAIL 0**.
- **`R/report_views.R`: read-only run-folder views shared by the Benchmark tab and the Quarto report**
  (`rv_comparison`, `rv_strata`, `rv_per_division`, `rv_confusion`, `rv_block00`, `rv_coverage_plot`,
  `rv_reliability_plot`, `rv_paired`, `rv_lockbox`). The GUI panels and the report's comparison /
  seen-unseen tables now call the same functions.
- **Benchmark tab (`R/mod_benchmark.R`).** A method picker showing each registry method's
  `needs_labels` / `needs_llm` flags; run any selected subset (`sample N` or `full`, with text-field
  and predict-text variants) — each selected method becomes its own run folder via
  `gui_run_benchmark()` in a `callr` background process. Results panels read the selected run folders
  (comparison with CIs + cost, seen/unseen, paired difference between two chosen runs, coverage,
  reliability, per-division, confusion, 00-block), a run browser for earlier runs, a *render report*
  button, and the **lockbox counter** (test-set evaluations per method from
  `runs/lockbox_access.jsonl`).
- **Report `resolve_runs` now keeps only `mode == "full"` runs** so the sample-mode parity/GUI-test
  runs (which are newer) don't shadow the full runs in the report tables.

## 2026-09-05 — Task 04 Part B: Enrichment tab

- **D-B20 The Enrichment tab drives the LLM enrichment through `gui_enrich_classes()` /
  `gui_enrich_texts()`; every enrichment is a run folder** with the prompt text (`prompt.md`),
  the model digest (via the copied `hardware.json` `ollama_model` block), and the LLM statistics
  (`llm_stats.json`) — exactly as from the script. The heavy calls are cached, so a GUI run is
  fast and its run folder honestly shows all-cache stats. **The canonical one-time cost record is
  preserved**: `.gui_enrich_run()` backs up `runs/*_metrics.json`, lets the script rewrite it with
  this run's stats, copies those into the run folder, then restores the canonical file (so the
  documented 55.9-min / 623-call one-time cost is never overwritten by a cached re-run).
- **Three panels** (`R/mod_enrichment.R`): (a) division descriptions from `class_text.parquet`
  (nb/en + `n_codes`); (b) enrich divisions — class-side prompt picker (handles "no class prompt
  yet" gracefully), cached run, before/after per division from the enrichment artefact; (c) enrich
  text data — `doc_enrich` prompt picker, target = evaluation subsample by default, **full test
  only behind an explicit confirmation showing the projected ~44.5 h** from the throughput
  measurement; shows cache-hit rate, calls, tokens, seconds/record, failure count, and twenty
  random input→output examples. Actions run in a `callr` background process (non-freezing,
  cancellable); nothing is computed in the module.
- **Review decision:** the app keeps loading the method files at startup (one line in the README).

## 2026-09-05 — Task 04 Part A: dashboard structure over the engine

- **D-B19 The Shiny app is a thin shell over the engine; nothing is computed in the GUI.** The
  old prototype modules (`modules-data.R`, `modules-enrichment.R`, `modules-scoring.R`,
  `modules-settings.R` — which carried the CLAUDE.md problems: threshold tuning on eval labels,
  seeds from all labels, OpenAI transport) are **moved to `R/legacy/` and sourced nowhere**
  (grep-proven; `test-gui-build.R` asserts it).
- **`R/gui_actions.R`: one function per GUI action** (`gui_load_project`, `gui_make_splits`,
  `gui_run_benchmark`, `gui_render_report`, `gui_enrich_classes`, `gui_enrich_texts`). Each wraps
  existing engine functions and (for the computing ones) goes through `start_run()`/`finish_run()`,
  so a GUI action produces exactly the artefacts a script run would. The CLI scripts call the same
  functions, so GUI and CLI cannot drift apart.
- **`app.R`: `navbarPage` with four tabs** — Project & data, Enrichment, Labelling (phase-2
  placeholder), Benchmark — keeping the module structure `R/mod_*.R`. Enrichment/Benchmark are
  stubs here, built in Parts B/C.
- **Project & data tab (`R/mod_project.R`).** Read-only overview: config selector, data paths +
  row counts, the `docs/01_data_profile_summary.md` profile, the splits manifest (counts, seed,
  hashes), the evaluation-subsample summary (n, sum of weights, smallest/largest division), the
  valid-division setting (00 excluded), and a read-only test-id table. One action:
  **regenerate splits with a new seed** → `gui_make_splits()` writes a **new versioned set** under
  `splits/versions/seed<seed>_<ts>/` and **never overwrites the canonical `splits/`** (verified:
  the canonical manifest's md5 is unchanged after a regen). It runs in a **`callr` background
  process** so the UI never freezes, streams its log live, and **Cancel** kills it and marks the
  run folder `ABORTED`. `splits/versions/` is gitignored.

## 2026-09-05 — Ollama model fingerprint captured per run

- **D-B18 The exact Ollama model identity is recorded in `runs/hardware.json` on every run.**
  `R/hardware.R::ensure_hardware_fingerprint()` refreshes an `ollama_model` block via
  `ollama show` + `/api/tags` at the start of each harness run: **`qwen3:14b`, quantisation
  **Q4_K_M**, parameters **14.8B**, architecture qwen3, context length 40960, manifest digest
  `bdbd181c33f2ed1b31c972991882db3cf4d192569092138a7d29e973cd9debe8`. This makes every LLM run
  (M2a class enrichment, M2b/M2c text enrichment, task-01 throughput) reproducible down to the
  exact quantised weights, not just the tag. Robust if Ollama is down (NA fields).

## 2026-09-05 — Task 07 Part B: learning curve and the complete main table

- **D-B17 Learning curve (M3 & M0b) on nested stratified train subsets** {10,000, 50,000,
  100,000, all = 359,559}, **full-size settings, no re-tuning** (a known simplification, agreed
  with the reviewer). Evaluated on the full valid test (weight 1 = population, 83 divisions),
  bootstrap CIs (B=1000); seen share reported per subset (seen = test activity text occurs in the
  training subset, so it falls as the subset shrinks). `scripts/08_learning_curve.R`,
  `data/processed/learning_curve.parquet`, figure `reports/figures/learning_curve.png`. The
  "all" point reuses the stored M3/M0b activity_purpose runs (identical fit).
  - **M3 beats M0b at every training size**, on top-1 and top-10, and the gap is **larger at
    small sizes** (top-1 +0.062 at 10k → +0.025 at 359k): fastText is the more data-efficient
    supervised model. Top-1 by size — M0b 0.573 / 0.651 / 0.676 / 0.706; M3 0.635 / 0.697 / 0.712
    / 0.731. Top-10 — M0b 0.856 / 0.907 / 0.923 / 0.939; M3 0.900 / 0.943 / 0.952 / 0.961.
  - **Break-even vs the label-free M2a_full_maxcode** (top-1 0.3666, top-10 0.7342): both
    supervised methods already exceed it at the **smallest tested size (10,000 labels)** on both
    metrics, so the label-free method is overtaken with **fewer than 10,000 labelled records**;
    the exact crossing is below the tested range (4-point curve — read with caution).
  - **Seen share** rises 0.223 → 0.277 → 0.303 → 0.353 with training size; M3 is better on
    **unseen** records at every size (e.g. at 10k: M3 unseen 0.575 vs M0b 0.502), reinforcing the
    Part-A finding that char n-grams generalise to novel text.
- **Main table complete.** `docs/results_task07.md` carries the full method list (M0a, M0b, M1
  variants, M2a_kw/full, M2c_kw best enriched, M3) plus the fastText ablation and the learning
  curve, and the Intermediate-Report blocks **NL-1 (accuracy)** and **NL-2 (cost)** in one block.
  (NL-1/NL-2 are interpreted as the results table and the cost table; the exact IR layout can be
  adjusted if the reviewer's template differs.) M3 is the top row on top-1 (0.7230), ahead of M0b
  (0.7037); the best label-free rung remains M2a_full/M2c_kw (~0.37).


- **D-B16 Route = (a) CRAN `fastText` 1.0.8** (bundled facebook binary, **no compilation**),
  installed with `renv::install("fastText")` and recorded in `renv.lock`. The registry method
  `M3_fasttext` (`R/method_fasttext.R`) calls `fastText::fasttext_interface()` for supervised
  training and `predict-prob`; output goes through the standard contract and harness.
  **autotune is not usable** in this wrapper (its `autotune_*` args fall through to the CLI usage
  text and produce no model), so per the task fallback the settings come from a small **dev grid**.
- **Input & fit.** D-B6 text (activity+purpose), **lower-cased**, single-line; labels = 2-digit
  division, **00 excluded**. The harness fits on **train-core = 359,559** records (dev carved out,
  the same convention M0b uses — not the literal 396,666, since dev is held out for tuning) and
  tunes on **dev = 39,957**; test is never touched in fitting.
- **Tuning (dev grid, `scripts/07_fasttext_tune.R`).** Fixed `dim=100, lr=0.5, bucket=2e6,
  loss=softmax`; grid `epoch∈{5,15,25} × wordNgrams∈{1,2} × (minn,maxn)∈{(0,0),(3,6)}`. Char
  n-grams clearly help (dev acc 0.72–0.73 with (3,6) vs 0.69–0.70 without). **Chosen: epoch=15,
  wordNgrams=2, minn/maxn=3/6** (dev acc **0.7314**). Grid + choice in
  `data/processed/fasttext_tuning.json`; per-run settings + `ft_train_log.txt` in the run folder.
- **M3 results (full test, activity_purpose, weighted, 83 divisions).** acc **0.7230**, top-5
  0.9241, top-10 **0.9591**, macro-F1 **0.5392**; fastText fit **55 s**, model on disk **891 MB**
  (char n-grams), predict **0.32 s/1,000**. **M3 beats the supervised M0b** (0.7037): paired
  M3−M0b on the subsample acc **+0.0193** CI[+0.0119,+0.0268], top-10 +0.0212, macro-F1 +0.0359
  (all sign 1.000); on the full test acc **+0.0244** CI[+0.0223,+0.0265]. The edge is on **unseen**
  records (M3 0.660 vs M0b 0.630; ≈ equal on seen, 0.835 vs 0.834) — char n-grams generalise to
  novel text. M3 is also better calibrated/routable (ECE 0.052→0.017, coverage@≥90% **0.604** vs
  M0b 0.524). Text-field ablation: **purpose adds nothing** (activity_purpose−activity +0.0007,
  CI straddles 0), **name helps** (+name +0.0083, sign 1.000; acc 0.7312). This makes fastText the
  strongest supervised row and lets the report relate to Statistics Norway's own use of fastText.

## 2026-09-05 — Task 06 Part C: the 2×2 design (M2b / M2c) and text-side cost-benefit

- **D-B15 Text representations and methods.** Three enriched document-text builders
  (`R/text_enrich.R`, tested): `T_kw` = main_activity + keywords; `T_norm` = normalised_text;
  `T_all` = main_activity + keywords + normalised_text. **`ancillary` never enters any text**
  (acceptance test `test-text-enrich.R`). M2b/M2c reuse the *fitted* division-side model
  (`M1_stem_maxcode` / `M2a_full_maxcode`) and only change the **prediction** text via the
  harness `--predict-text` flag — **no new fit**, and only the subsample is predicted (enrichment
  exists there only; full-valid/00 predictions are skipped in that mode).
- **The 2×2 (weighted subsample, top-1).** raw/raw 0.3327, raw/M2a_full 0.3708, enriched-kw/raw
  0.3383, enriched-kw/M2a_full 0.3804. **Enriched-best text = `kw`** (highest top-1 in the M2c
  column). Paired (B=1000): the **division effect** is large and robust (+0.0381 top-1 / +0.1558
  top-10 at raw text; +0.0421 / +0.1979 at enriched text, sign 1.000). The **text effect** is
  marginal on top-1 (+0.0056 at raw div, CI straddles 0; +0.0096 at M2a div, sign 0.99) and
  **robustly negative on top-10** (−0.0547 / −0.0127, sign 1.000): keyword text is shorter and
  concentrates top-1 slightly at the cost of ranked recall. The two effects **roughly add**
  (diagonal +0.0477 vs sum of mains +0.0437 → interaction +0.0040). Seen/unseen: enrichment
  helps seen and unseen about equally (~+0.01 each), **not** preferentially unseen (the
  hypothesised effect is absent here).
- **D-B15b The supervised model is compared on RAW text only.** `M0b` is **not** fitted on
  enriched text: training-side enrichment would need **396,666 LLM calls** (the whole train
  split), far outside budget. The report states the resulting asymmetry — the supervised
  reference sees raw text while M2b/M2c see enriched text — but since text-side enrichment
  barely moves top-1 and hurts top-10, the asymmetry does not materially flatter the lexical/LLM
  methods.
- **D-B15c Cost-benefit: text-side enrichment does not earn its cost at this text length.** The
  best enriched cell (M2c_kw) gains **+0.0096 top-1 and −0.0127 top-10** over raw × M2a_full, for
  **8,891 subsample LLM calls (4.4 h)** — ≈ +0.001 top-1 per 1,000 calls, and top-10 *worse*.
  Projected text-side cost: full valid test **≈44.5 h**, whole register **≈213 h**, versus the
  one-time **623-call / 55.9-min** division side that delivered +0.038 top-1. Conclusion: at
  register text length (short activity clauses), spend the LLM budget on the **division side**;
  text-side enrichment is not worth ~48× the cost for a marginal, recall-negative top-1 change.

## 2026-09-05 — Task 06 Part B: text-side enrichment of the subsample + representativeness

- **D-B14 Text enrichment runs on the evaluation subsample only (10,000 records), unique texts.**
  `doc_enrich_v0.3` (v02 schema) on the 10,000 subsample records via **9,379 unique texts**
  (`scripts/05_text_enrich_subsample.R`, sequential `num_parallel=1`, cached/resumable). Cost:
  **8,891 fresh calls + 488 cache, 1 invalid JSON**, **5,783,059 tokens**, **4.25 h** wall-clock
  (1.70 s/record). Artefact `data/processed/doc_enrich_v0.3_subsample.parquet` — one row per
  subsample record with `main_activity, normalised_text, keywords_text, ancillary_text,
  input_language, n_keywords, valid_json, prompt_version, model_digest` (the 1 invalid record has
  NA fields and `valid_json=FALSE`). `ancillary` is stored separately and, per the acceptance
  criterion, never enters a document text (enforced + tested in Part C).
  - **Projected cost of text-side enrichment (unique texts, 1.70 s/call):** full valid test
    ≈ **94,065** unique texts ≈ **44.5 h**; whole register (train+test) ≈ **449,509** unique
    texts ≈ **213 h** (an upper bound — sum of per-split unique counts, not the cross-split union).
    This is the price of the text side, versus the one-time 623-call (55.9 min) division side.
- **D-B14b The subsample is representative.** The stored full-test predictions of `M0b`,
  `M1_stem_maxcode` and `M2a_full_maxcode`, restricted to the 99,874 valid test records
  (weight 1), give weighted top-1 / top-10 / macro-F1 that fall **inside the subsample's 95%
  bootstrap CI in all 3×3 = 9 comparisons** (e.g. M2a_full acc: full-test 0.3666 within subsample
  0.3708 CI[0.3607, 0.3812]). So the 2×2 cells measured on the 10,000-record subsample are a
  sound stand-in for the full valid test.

## 2026-09-05 — Task 05 Part C: LLM division-side enrichment (M2a)

- **D-B13 M2a = LLM-enriched class side, no per-record LLM at predict time.** One cached
  `qwen3:14b` call per unique four-digit code (`prompts/class_enrich_v0.1.md`; think off,
  temperature 0, seed 1, num_ctx 2048 with the guard). Input = division title, code title,
  the code's **includes** notes; the **excludes** notes are passed separately as `Excluded: …`
  (D-B12(4)) so the model knows what not to add. Output (keywords, typical_descriptions,
  excluded) stored in `data/processed/class_enrich_v0.1.parquet`; the LLM `excluded` field is
  stored, **never** used in a class vector.
  - **Enrichment cost (one-time):** 623 calls, **647,652 tokens** (389,360 prompt + 258,292
    completion), **≈55.9 min** wall-clock. Invalid JSON: **0** in the final artefact (one code
    returned invalid on the first pass and valid on the deterministic retry). 123 codes had
    their includes-notes truncated at the 1500-char cap. A cached re-run is free (~6 s). (The
    metrics json's wall-clock was corrected to the one-time generation cost, not the cached
    re-run; the token counts are exact per-call sums read back from the cache.)
  - **Representations (both stemmed, max over codes):** `M2a_kw_maxcode` = title + keywords;
    `M2a_full_maxcode` = title + includes-notes + keywords + typical_descriptions (never the
    excludes text nor the LLM `excluded`). Keywords are attached per unique code to all of that
    code's title-variant vectors.
  - **Results (full test, activity_purpose, weighted, 83 divisions).** M2a_kw: acc 0.3415,
    top-5 0.6347, top-10 0.7186, macro-F1 0.2241. **M2a_full: acc 0.3708, top-5 0.6424, top-10
    0.7282, macro-F1 0.2448 — the best label-free (cosine) rung on every metric.**
  - **Paired (B=1000).** `M2a_kw − M1_stem`: top-5 **+0.1267**, top-10 **+0.1463** (sign 1.000)
    but accuracy +0.0088 CI[−0.0017,+0.0193] (not robust) — **keywords buy recall**.
    `M2a_full − M2a_kw`: accuracy **+0.0294**, macro-F1 **+0.0207** (sign 1.000) — **includes-
    notes + descriptions buy precision**. `M2a_full − M1_notes_incl`: accuracy **+0.0504**,
    top-5 **+0.0690**, macro-F1 **+0.0370**, weighted-F1 **+0.0518** (all sign 1.000).
  - **Bottom line.** The division-side ladder (label-free) climbs 0.2705 → 0.2840 → 0.3327 →
    0.3205 → 0.3415 → **0.3708** top-1 and 0.4686 → … → **0.7282** top-10. The supervised M0b
    (0.7037 top-1) is still ahead on top-1, but M2a_full closes much of the gap with no labels
    and a one-time division-side LLM cost. Biggest single free lift is stemming/normalisation;
    LLM keywords add both recall and precision.

## 2026-09-04 — D-B12: granularity, terminology, includes/excludes split, Part C pre-registration

- **D-B12(1) Classification granularity = NACE level 4 (the register's 623 codes).** The
  register column `nace_21_code` is the NACE **four-digit group** (`DD.DD`); everywhere in
  code, docs and the report "five-digit / 5-digit code" is replaced by **"four-digit code
  (NACE group)"**. (SN2025's true five-digit national level, 738 codes, is a finer level the
  register does not use; it is only named as such when describing the Klass file itself.)
  Implementation detail worth noting: the max-over-codes representation builds **704**
  code-title vectors from the **623** unique codes because 81 codes carry more than one
  `nace_21_name_nb` spelling in the register; division aggregation is unaffected.
- **D-B12(2) Two-stage design (recall shortlist → top-1 re-ranker) = phase 1b, deferred.**
  The notes rungs' recall/precision split (D-B11) motivates it, but it is not built now.
- **D-B12(3) Includes/excludes split (point 6b).** `R/klass_notes.R` splits each code's notes
  at the first excludes heading (`Ekskluderer` | `Omfatter ikke` | `Ekskl.`) into `notes_incl`
  and `notes_excl`; **557 of 623 codes (89.4%)** have an excludes part (median 50 tokens). The
  excludes text is kept as a separate field in `data/processed/class_notes_split.parquet` and
  **never receives positive weight** in a class vector. New rung `M1_notes_incl_maxcode` =
  `M1_notes_maxcode` but title + **includes-notes only**.
  - **Evidence (full test, activity_purpose, paired B=1000).** `M1_notes_incl_maxcode −
    M1_notes_maxcode`: accuracy **+0.0228** CI[+0.0151, +0.0308], macro-F1 **+0.0173**
    CI[+0.0091, +0.0258], weighted-F1 **+0.0231** CI[+0.0144, +0.0315] (all sign 1.000), while
    top-5 **+0.0019** (sign 0.69) and top-10 **−0.0048** (sign 0.92) are unchanged — dropping
    the excludes text recovers precision at **no cost to recall**, confirming the excludes
    vocabulary was the top-1 culprit in D-B11. `M1_notes_incl_maxcode − M1_stem_maxcode`:
    accuracy **−0.0122** CI[−0.0218, −0.0027], but top-5 **+0.0654** / top-10 **+0.0947** (both
    sign 1.000). Absolute: acc 0.3205, top-5 0.5735, top-10 0.6671, macro-F1 0.2078.
  - So the best **top-1** cosine rung stays `M1_stem_maxcode`; the best **ranked-recall** rung
    is now `M1_notes_incl_maxcode` (recall of notes, without the excludes noise).
- **D-B12(4) Part C pre-registration (applied when Part C runs).** (a) The LLM prompt's notes
  input is the **includes** part only; the excludes part is passed separately as
  `Excluded: ...` so the model knows what not to add. (b) The LLM output field `excluded` is
  **stored, never used** in any class text. (c) `M2a_full` class text = title + includes-notes
  + keywords + typical_descriptions (no excludes, no LLM `excluded`).

## 2026-09-04 — Task 05 Part B: SN 2025 official notes (the one permitted download)

- **D-B10 Klass fetch, versioned and never re-fetched silently.** The Norwegian standard
  **SN 2025** (national NACE Rev. 2.1) with explanatory notes at all levels, in Bokmål, was
  fetched once from Statistics Norway's Klass API and stored raw under `data/raw/klass/`.
  - **URL:** `https://data.ssb.no/api/klass/v1/versions/3218?language=nb`
  - **Fetch date:** 2026-09-04
  - **Classification:** id `6` "Standard for næringsgruppering (SN)";
    **version** id `3218` "Næringsgruppering (SN) 2025", validFrom `2025-01-01`,
    lastModified `2026-06-17`, published `nb, nn, en`.
  - **File:** `data/raw/klass/sn2025_v3218_nb.json` (1 698 447 bytes)
  - **SHA-256:** `9290858861d6f9dad4ab4cadc039c3f4b98dccb38ab2bf823a9564d11849febd`
  - **Contents:** 1785 classification items — level 1 = 22 sections, level 2 = 87 divisions,
    level 3 = 287 groups, level 4 = 651 four-digit, level 5 = 738 five-digit; each item has
    `code, parentCode, level, name, shortName, notes` (notes are the "Omfatter" / "Omfatter
    ikke" = includes/excludes texts). This file is committed and treated as read-only
    reference; any refresh gets a new version id and a new DECISIONS entry.
- **D-B11 Notes variant `M1_notes_maxcode` = stemmed max-over-codes with class text =
  `title + SN2025 notes`** (notes ancestor-filled when a code has none; `R/klass_notes.R`,
  wired via `cfg$.class_codes_notes`). **It is NOT promoted to standard.** Full test,
  activity_purpose, paired vs `M1_stem_maxcode` (B=1000):
  - top-5 **+0.0635** CI[+0.0537, +0.0733], top-10 **+0.0995** CI[+0.0889, +0.1096] — large
    robust **ranked-recall** gains (correct division far more often in the shortlist);
  - top-1 accuracy **−0.0351** CI[−0.0454, −0.0248], macro-F1 **−0.0296** CI[−0.0408, −0.0186],
    weighted-F1 **−0.0339** CI[−0.0452, −0.0228] — robust **precision-at-1** losses.
  Absolute: acc 0.2976 vs 0.3327, top-10 0.6718 vs 0.5724, macro-F1 0.1905 vs 0.2201.
  **Cause (honest):** raw notes share much vocabulary across divisions and include the
  *Omfatter ikke* (excludes) text, which injects neighbouring-activity terms into a code's
  vector — good for getting the answer into the top-k, bad for ranking it first. The best
  top-1 cosine rung therefore stays `M1_stem_maxcode`; the notes help recall/routing. This is
  exactly what the LLM step (Part C) is meant to fix — keep the scope of a code (its notes)
  without the excludes vocabulary and without cross-division blur.

## 2026-09-04 — Task 05 Part A: cost fix + stemming rung of the division-side ladder

- **D-A1 `seconds_per_1000_docs` denominator = unique documents, not prediction rows.**
  `R/cost.R` divided the predict-stage seconds by `nrow(pred)` (= documents × top-k rows),
  understating per-document predict time by ~k (≈9× at top-10). Fixed: `cost_summary()` takes
  `n_docs` (unique documents) and the harness passes `uniqueN(pred$doc_id)`; the same
  denominator now also drives `llm_calls_per_doc` (matters for M2a). The stored `eval_cost.json`
  of **all existing runs was re-derived in place** from their own stored stage timings +
  `predictions.parquet` document count (no method was re-run); field `n_predict` (rows) was
  replaced by `n_docs`. The report reads the corrected field.
- **D-A2 Stemming variant `M1_stem_maxcode` = lexical normalisation (lower-case + Snowball),
  else identical to `M1_nb_maxcode`.** Tokeniser = `word_tokenizer(tolower(x))` then
  `SnowballC::wordStem(·, "norwegian")`, applied identically to documents, four-digit code titles
  and the stopword list (so they share one vocabulary). **Lower-casing is part of the step**:
  the Snowball algorithm is defined on lower-cased input, and stemming alone did **not** fix
  the task-03 failure — `M1_nb_maxcode` (and plain `M1_nb`) are case-sensitive, so the probe
  `"Holdingselskap."` (capitalised, as a real register entry) never matched the lower-case
  title token even after both stem to `holdingselskap`. With lower-case + stem the five spot
  checks resolve: **`"Holdingselskap." → div 64`** (0.48), `"Borettslag." → div 97` (0.44),
  `"Frisering og skjønnhetspleie." → 96` (0.69), `"Regnskap og bokføring." → 69` (0.62),
  `"Oppføring av bygninger." → 41` (1.00).
  - **Evidence (full test, activity_purpose, 83 divisions, paired bootstrap B=1000):**
    `M1_stem_maxcode − M1_nb_maxcode` accuracy **+0.0486** CI[+0.0403, +0.0565],
    macro-F1 **+0.0505** CI[+0.0408, +0.0616], weighted-F1 **+0.0615** CI[+0.0525, +0.0698]
    (all sign 1.000). Absolute: w-acc 0.3327 vs 0.2840, top-10 0.5724 vs 0.4886,
    macro-F1 0.2201 vs 0.1696. This "free" lexical-normalisation rung is a large, robust gain
    and is the baseline every later LLM rung must beat.
  - **Caveat (honest bookkeeping):** the rung folds two changes — case-folding and stemming —
    that this task does not disentangle; both are standard, minimal text normalisation. It is
    recorded so a later reviewer knows the maxcode→stem gain is *normalisation*, not morphology
    alone. `SnowballC` 0.7.1 added to `renv.lock`.

## 2026-09-04 — D-B9: standard class representation for TF-IDF cosine = max-over-codes

- **Decision.** The standard class representation for the TF-IDF cosine method is the
  **maximum cosine over the individual four-digit code (NACE group) titles within a division**
  (`M1_nb_maxcode`), **not** the single concatenated division title (`M1_nb`). The
  code-level titles are emitted by `build_class_text()` (`class_codes_text.parquet`) and
  passed to the method through `cfg$.class_codes`; the harness sets this field. The method
  fits vocabulary + IDF on **train documents + four-digit code (NACE group) titles only** (same no-leakage
  rule as M1), scores each document against every code, then takes the per-division max.
- **Evidence (full test, activity_purpose, 83 divisions, paired division-stratified
  bootstrap B=1000).** `M1_nb_maxcode − M1_nb`: weighted accuracy **+0.0135**
  CI[+0.0068, +0.0203] (sign 1.000); weighted-F1 **+0.0231** CI[+0.0157, +0.0302]
  (sign 1.000); macro-F1 **−0.0019** CI[−0.0123, +0.0089] (sign 0.639, i.e. no robust
  difference). Absolute: w-acc 0.2840 vs 0.2705, top-5 0.4382 vs 0.4173, top-10 0.4886 vs
  0.4686, macro-F1 0.1696 vs 0.1715. Since official-statistics evaluation is on the natural
  (weighted) distribution, the robust weighted gains with no macro penalty make max-over-codes
  the default.
- **`M1_nb` (concatenated division title) is kept as the reported comparability baseline /
  ablation**, not removed — it is the simplest class representation and the paired contrast
  documents the value of the finer titles.
- **Known limitation (both variants).** Plain surface-token cosine abstains when a short
  document's only token is absent from the class titles (spot check: `"Holdingselskap."` →
  NA because division 64's title is the plural `"Holdingselskaper"`; `"Borettslag."` → NA).
  Max-over-codes widens the surface-token set but does not solve morphology; stemming/lemmas
  are a candidate future decision, deferred to keep comparability with the committed runs.

## 2026-09-04 — Harness decisions from the data profile (task 02, reviewer-approved)

These govern the harness built in task 02.

- **D-B1 No deduplication.** Every evaluation reports, by default, two strata plus the
  total: test records whose activity text occurs verbatim in train (**"seen"**) and those
  where it does not (**"unseen"**). (Profile: ~39% of test rows are "seen".)
- **D-B2 Class description (lexical method)** = concatenation of `nace_21_name_nb` of all
  full-depth codes within a division (from the parquet). `nace_21_name_en` as a comparison
  variant. SSB Klass API explanatory notes come later, as non-LLM class enrichment.
- **D-B3 Prompt language = Norsk bokmål.** The `language` field is logged per record;
  Nynorsk records get the same prompt (the model writes in the language of the input).
- **D-B4 Macro-F1** over the 84 divisions present in the test truth; weighted-F1 as the
  second measure.
- **D-B5 Evaluation subsample:** all test records of divisions with < 200 test records;
  larger divisions capped proportionally; weights restored to population proportions.
- **D-B6 Document text (all methods)** = `company_activity`, followed by `company_purpose`
  when it is non-empty and not identical to the activity.

## 2026-09-04 — Evaluation harness, part B (task 02)

- **Valid truth divisions = one config parameter** (`eval.valid_divisions`), default `null`
  → all 84 divisions present in the test truth. **Macro-F1 denominator is 84** (stated in
  the report). Excluding division "00" is a one-line config change (see open point below).
- **Metrics** (`R/metrics.R`): accuracy, top-5, top-10, macro-F1 (over the 84), weighted-F1,
  per-division precision/recall/F1 with support — each in an **unweighted** and a
  **weighted** form (subsample weights); weighted is the headline. Also computed per
  **seen/unseen** stratum (D-B1), macro over the divisions present in each stratum.
- **Uncertainty** (`R/bootstrap.R`): percentile bootstrap, **B = 1000, seed 1**, resampling
  documents **stratified by true division**, for every headline metric. **Paired bootstrap**
  resamples document ids once and evaluates both methods, returning estimate, 95% CI and the
  share of resamples with the same sign.
- **Calibration** (`R/calibrate.R`): isotonic regression of top-1 correctness on the top-1
  score, **fit on dev only** (Platt/logistic fallback for tiny dev; constant fallback for a
  constant-score baseline). `fit_calibration()` refuses any split other than "dev" (unit
  tested). Reliability (10 bins), ECE and Brier reported before and after, on test.
- **Routing/coverage** (`R/coverage.R`): documents ordered by calibrated top-1 score;
  cumulative weighted accuracy vs coverage; coverage reachable at ≥95% and ≥90% accuracy.
- **Cost** (`R/cost.R`): wall-clock per stage, predict seconds per 1 000 docs, LLM calls +
  tokens + calls/doc, hardware fingerprint — first-class comparison columns.
- **Hard check enforced in the harness:** weighted top-1 accuracy of M0a **equals** the
  population share of the largest division (0.18410), verified to 1e-8 each run.

## 2026-09-04 — M1 (TF-IDF cosine) and ablations (task 03 part B)

- **M1 ports the base `tfidf_similarity()`** into `R/method_tfidf_cosine.R` with the two
  CLAUDE.md fixes: (1) vocabulary + IDF are fitted on **train documents + class texts only**
  and then applied to any documents scored (dev/test never enter the fit); (2) the row-by-row
  `scores_long_dt()` is vectorised (top-k via `apply(order)` on the small dense doc × class
  score matrix; the document-term matrix stays sparse). Both are proven offline
  (`test-method-m1.R`): re-scoring the same documents is bit-identical, and an eval-only token
  is out-of-vocabulary.
- **Variants** (own method ids): `M1_nb` (Norwegian class titles, main) and `M1_en` (English
  titles — a language-mismatch control, expected to be far worse). Division `00` is dropped
  from the class candidate set (via `cfg$.valid_div`).
- **Text-field ablation** (a run-level `--text-variant`, recorded in the run summary):
  `activity`, `activity_purpose` (= D-B6, main), `activity_purpose_name`. Run for both
  `M1_nb` and `M0b`, three each.
- **Documents with no vocabulary overlap** get a single `NA` prediction (no false top-k), and
  are handled by metrics/calibration as incorrect rather than dropped.

## 2026-09-04 — D-B8: M0b tuning procedure (reviewer-approved)

Uniform tuning procedure for M0b and all its variants:

- **Cost grid tuned on a stratified train subsample of 100 000 records** (fixed seed), not on
  the full train — the full-train grid loop cost ~38 min. Grid extended to
  **[1, 3, 10, 30, 100]** (the earlier chosen value 10 sat at the old grid's edge).
- **Only the final fit uses the full train** (with the chosen cost).
- **Logistic regression stays** the reported supervised baseline (comparability with Poland);
  no SVM.
- **Caveat:** the regularisation optimum under subsample tuning may differ slightly from the
  full-data optimum. To make this visible, the **dev accuracy per grid point** is recorded in
  `model_tuning.json` and shown in the report, so we can see how flat the optimum is.
- Applies to every M0b run, including the text-field variants, so all M0b runs share one
  procedure.

## 2026-09-04 — D-B7: division "00" ("Uoppgitt") excluded from evaluation and training

Reviewer decision (resolves the open point below). Division `00` = "Uoppgitt" (not stated)
is not an economic activity but the **absence of a label** (10 308 test records, ~9.4%; real
companies, mostly holdings/real estate).

- **Excluded from the truth** in evaluation: it enters no accuracy, F1, calibration or
  coverage. Macro-F1 denominator becomes **83** (test) — implemented via
  `eval.exclude_divisions: ["00"]`; valid divisions = truth divisions minus the excluded set
  (86 in train, 83 in test).
- **Excluded from the training labels** of supervised methods (M0b onward): a model is never
  taught to predict "unclassified".
- **Records are kept in the data.** `00` records stay in the test files and receive
  predictions like any other record; they are summarised in a separate descriptive block
  ("what do methods predict for unclassified companies?", task 03 part B), never in a metric.
- **Rationale:** learning to predict "00" would both reward a non-answer and, because these
  firms overlap semantically with holdings/real estate (divisions 64/68), pollute those
  classes. But discarding them loses the real production question a register faces.
- **Subsample consequence:** the evaluation subsample and weights are re-derived on the valid
  population (110 182 − 10 308 = **99 874** test records); the previous subsample is kept as
  `splits/eval_subsample_v1_incl00.parquet`.

## 2026-09-04 — OPEN POINT (RESOLVED by D-B7 above): division "00" = "Uoppgitt"

Code `00.00` has Norwegian title **"Uoppgitt"** (unspecified) and no English title. It is a
large residual/"unknown" bucket of **real but unclassified** businesses (sampled activity
texts are overwhelmingly holding/investment companies), not a genuine economic activity.

- Counts: train **41 230** (dev 4 123 / train-core 37 107), test **10 308** (~9.4% of test),
  eval subsample **695**.
- Division "00" is one of the 87 train divisions and one of the 84 test divisions, so it
  currently counts toward the macro-F1 denominator (84).

**No decision yet.** Because "00" is a non-class, excluding it from the truth may be the
right call, but it is 9.4% of test and would change every metric. Part B therefore makes
the set of **valid truth divisions a single config parameter** (`eval.valid_divisions`),
defaulting to all 84; excluding "00" is a one-line change (`eval.valid_divisions` = the 83
others) with no rebuild. To be decided with the reviewer after seeing Part B numbers.

## 2026-09-04 — Evaluation harness, part A (task 02)

- **Splits.** `dev` = 10% of train, **stratified on the 2-digit division** (>=1 doc per
  division), fixed seed from config. The `train` split is **train-minus-dev** (train-core):
  models fit on train-core, dev is reserved for tuning. Test is written once and marked
  `test_readonly: true` in `splits/manifest.json` (which also records per-split and
  per-division counts, the seed, and a SHA-256 of each id list). The official train/test
  files are never modified.
- **Seen/unseen normalisation (D-B1).** A test record is `seen_in_train` when its
  normalised activity text occurs in the **full** train set. Normalisation =
  lower-case → collapse internal whitespace → strip trailing punctuation/whitespace
  (`R/doc_text.R::normalise_activity`). Measured full-set seen share **39.7%**, consistent
  with the task-01 profile (exact 38.99% / normalised near-dup 39.28%); the small excess is
  the trailing-punctuation stripping.
- **Evaluation subsample (D-B5).** All test records of divisions with < 200 test records
  are taken in full; larger divisions are capped proportionally to hit a target of ~10 000
  (result **n = 9 998**). Each record's weight = (population count in its division) /
  (sampled count in its division), so **sum of weights = 110 182** (the full test
  population) — a hard invariant. Written to `splits/eval_subsample.parquet`.
- **Output contract** (`R/contract.R`): every method's predict returns
  `data.table(doc_id, code, score, rank)` with rank 1..k contiguous, score non-increasing
  within a document, and code a valid division or NA. `validate_contract()` gates every
  prediction.
- **Test-set lockbox.** Every predict/metrics read of test is appended to
  `runs/lockbox_access.jsonl` (run id, method, scope, date) — the evaluation access counter.
- **M0a majority baseline** predicts the single most frequent training division (rank 1
  only) for every document; on full data the majority is division **68** (share 0.1841).
- **Artefact scope.** Canonical `splits/` and `data/processed/class_text.parquet` come from
  **full** runs only; `--sample` runs write their splits/class-text inside the run folder so
  they can never clobber the official split. Timestamped run folders are gitignored
  (reproducible from the seed via `scripts/02_harness.R`).

## 2026-09-04 — Enrichment prompt v0.3 (task 01 / S0, reviewer-approved; not yet run)

`prompts/doc_enrich_v0.3.md` is identical to v0.2 with one sentence appended to the
`ancillary` description: when a description consists *only* of boilerplate-style clauses
(e.g. a company whose sole stated activity is holding shares or owning real estate), that
clause **is** the primary activity — it goes in `main_activity` and `keywords`, and
`ancillary` is left empty. This fixes the v0.2 failure mode where holding/real-estate-only
firms could end up with empty or duplicated keywords (see v0.2 examples 11–13).

**Validation plan:** v0.3 is validated on **500 documents** once the harness is in place,
with an automatic check reporting: share of documents with empty `keywords`, share with
empty `main_activity`, and share of documents that have a non-empty `ancillary` but no
`keywords`.

**Validation result (2026-09-05, task 06 Part A).** Run on 500 random evaluation-subsample
records (D-B6 text, seed 1; `scripts/04_text_enrich_validate.R`), qwen3:14b, think off, temp 0,
num_ctx 2048, sequential + cached. **483 fresh calls + 17 cache, 0 invalid JSON**; 1.72 s/record
mean (median 1.59, p90 2.57), 306,523 tokens. Pre-registered checks (denominator = 500 valid):
**empty keywords 0.0%, empty main_activity 0.0%, ancillary-non-empty-&-keywords-empty 0.0%** —
the v0.2 boilerplate failure mode is gone (the holding/borettslag/investering probes all get a
non-empty `main_activity` + `keywords` with empty `ancillary`). Added task-06 checks: NACE/code
leak in `normalised_text` **0.2% (1/500)** — a **false positive** ("Nødmeldingssentral 110",
the emergency number, not a classification code; the model never mentions NACE); output not
Bokmål (stopword heuristic) **0.0%**. Keyword count mean 2.30, median 2, range 1–11 (0 records
with zero keywords). **No systematic problem → v0.3 stands; no v0.4.** Examples in
`docs/task06_enrichment_examples.md`, metrics in `runs/task06_v0.3_validate.json`.

## 2026-09-04 — Enrichment prompt v0.2 (task 01 / S0, reviewer-approved)

After human review of the v0.1 examples, three corrections define `doc_enrich_v0.2`
(`prompts/doc_enrich_v0.2.md`); v0.2 supersedes v0.1 for enrichment:

- **(a) Output normalised to Bokmål**, also for Nynorsk (or other) input, because the
  NACE class titles used downstream are in Bokmål. `input_language` is still reported
  separately (ISO 639-1).
- **(b) Keywords have no lower bound and exclude generic terms.** Use as many as the
  text supports (two is fine); never invent terms to reach a count; drop generic business
  words ("virksomhet", "tjenester", "drift", "selskap") and unstated professions/
  synonyms.
- **(c) Primary activity separated from boilerplate statutory clauses.** New
  `main_activity` field holds the primary activity; a new `ancillary` list holds standard
  clauses (holding shares, investing in real estate, "activities naturally related to
  this"), kept out of `keywords`.

Schema for v0.2 lives in `R/llm_ollama.R::enrich_schema_v02()`.

## 2026-09-04 — Concurrency and num_ctx (task 01 / S0, reviewer-approved)

Measured the same 100 test documents (D-B6, cache bypassed) against Ollama restarted
with `OLLAMA_NUM_PARALLEL` = 1 / 4 / 8, client concurrency matched. Full numbers in
`runs/task01_throughput/concurrency/summary.json`.

| num_parallel | docs/sec | speedup | rows differing vs sequential (of 100) |
|---|---|---|---|
| 1 | 0.65 | 1.0x | 0 (reference) |
| 4 | 1.48 | 2.3x | 52 |
| 8 | 2.21 | 3.4x | 57 |

- **Determinism does not survive parallelism.** At `num_parallel` 4 and 8, ~half the raw
  outputs differ byte-for-byte from the sequential run (batched inference changes
  floating-point reduction order). All 100 stayed valid JSON at every level — only
  reproducibility breaks, not correctness. At par8 the GPU is near-saturated
  (15.9 / 16.3 GiB VRAM).
- **Decision:** the highest setting whose output is byte-for-byte identical to sequential
  is **`num_parallel = 1`**. The harness runs enrichment at **`num_parallel = 1`** so the
  cache and the "reruns are free / reproducible" guarantee hold. Parallelism is recorded
  as a 2.3–3.4x throughput option only if a future task explicitly accepts
  non-reproducible enrichment for speed.
- **`num_ctx` lowered to 2048** (inputs are <= ~341 tokens; see the profile). A context
  guard in `R/llm_ollama.R` (`guard_context`) errors if estimated prompt+input tokens
  plus a completion reserve would exceed `num_ctx`; with these inputs it never triggers.

## 2026-09-04 — LLM provider and cache (task 01 / S0)

- **Transport:** `R/llm_ollama.R` targets Ollama's **native** `/api/chat` (not the
  OpenAI-compatible `/v1`), so it can set `think: false`, pass the JSON schema via
  `format`, and set `options` (`temperature`, `seed`, `num_ctx`).
- **Reused from the base `R/utils_openai.R`:** the digest-keyed cache idea and the
  lenient JSON parse (strip code fences, extract the largest `{...}` block, validate).
- **Reused from dabling `R/embed-provider.R`:** the `httr2` call shape
  (`req_timeout` + `req_error(is_error = FALSE)` + `resp_body_json(simplifyVector = FALSE)`)
  and the `%||%` helper.
- **Reused from dabling `tests/testthat/test-llm-client.R`:** the `normalize_api_base`
  contract (trim + strip trailing slashes; error on empty), unit-tested offline.
- **Changed from the base:** the cache is **one JSON file per key** under `cache/llm/`
  (key = sha1 of prompt-template version + model + temperature + seed + num_ctx + think +
  system + user), instead of the base's single rewritten parquet — O(1) writes, and a
  cache hit performs zero LLM calls. Retry once on malformed JSON, then count as invalid.

## 2026-09-04 — Base prototype provenance (task 01)

The project is scaffolded by extending a base R/Shiny prototype delivered as a zip
archive in the project root. The archive is **not** committed to git: it carries its
own `.git` history and `.Rhistory` from the prototype, which do not belong in this
repository's history. It is recorded here instead and covered by `.gitignore` (`*.zip`).

- **File:** `10867983.zip`
- **Size:** 234,331 bytes
- **SHA-256:** `694b4ce3f7fd71b3df5d05b69a6af18b175133346d4edf34b016b63c1f3d055b`
- **Unpacked to:** `10867983/10867983/` (the archive contained a nested top-level folder);
  kept pristine, read-only, and gitignored. Its `app.R` and `R/*.R` were **copied**
  (not moved) into the project root and `R/`.

## 2026-09-04 — renv library population (task 01)

The base's `packages.R` loads packages via a loop, so renv's static scanner did not
discover `arrow`, `DT`, `shiny`, `shinyWidgets`, `testthat`. These were installed into
the project library explicitly and the lockfile was snapshotted with `type = "all"`.
`arrow` was pinned at the current CRAN binary (25.0.1) rather than the system library's
24.0.0.

## Task 09 part C: provider layer and Settings screen

- **Cache-key guard first.** `tests/testthat/test-llm-invariants.R` (f700e29) pins the Ollama cache key (golden sha1), the golden `/api/chat` request and the coverage of the real 10,529-entry cache (9,999 of the 10,000 subsample docs hit) *before* the provider layer was touched. The Ollama route of `llm_cache_key()` is the historic `cache_key()`, byte for byte; only openai/openai_compat get a new key (`provider` + model + prompt version + temperature + seed + max_tokens + system + user). A model or provider change is therefore a new cache layer, never a silent reuse.
- **Policy at transport level.** `llm_assert_allowed()` refuses an external provider (anything but local Ollama) when `llm.external_allowed` is not true, before any request is built (error class `wb_external_refused`). The legacy Ollama transports (`ollama_chat_once`, `run_chat_batch`, `enrich_document`, `class_enrich`, `text_enrich`) carry the same guard on a cache miss (outside the tryCatch, so a refusal is never swallowed); cache hits stay free. Listing models sends no project data and is not blocked by the switch; test connection and throughput are (they send text) and need the confirmation dialog.
- **API key.** Order: standard environment variable -> variable named by `api_key_env` in the yaml -> dashboard (session, or OS keyring if the optional `keyring` package works) . The screen shows only "key found (source)". A dashboard key reaches a background job through the child environment (`WB_LLM_SESSION_KEY`, via `job_run(env=)`), never a file, status.json or log; `.llm_scrub()` removes it from error messages; a test scans run folders/logs for leaks. `keyring` is optional: without it the checkbox is disabled with a note and the key is session-only.
- **Effective config.** Provider/model/embedding picks made on the screen are a *user setting* (`llm_choice[[project]]`) overlaid by `llm_effective_cfg()`; the project yaml is only changed by the external-data switch (`proj_set_external()`, a surgical edit of the two `llm:` lines, comments preserved; the change shows as a git diff on the tracked file). A reason is required when enabling.
- **Hardware record.** `hardware.json` gets `llm_provider` (provider, model, endpoint host, external, note); the Ollama digest is only queried for Ollama.
- **Throughput.** `runs/throughput/<project>_<provider>_<model>.json` (gitignored) with hardware fingerprint; 100 texts sampled from the TRAIN file with the run seed; cost only when `llm.price_per_mtok` is configured, else tokens only. A fresh checkout shows "no measurement for this environment yet". The token figure in the confirmation is an estimate (previous measurement, else 700 tokens/text from the one measured doc_enrich call), labelled as such.
- **Deviations from the mockup/spec.** Added a reason field next to the external switch (required by the policy), and a "Use key" button for the password field. "Seed supported" in Test connection means: the seed parameter was sent and the provider accepted it; determinism itself needs two identical calls and is not claimed. `max_tokens` is sent on the OpenAI route. German strings are marked for review by a native speaker.

## Task 09 closing (after part C)

- **D-C6: the M0a HARD CHECK.** The "FAIL" on small fixtures was not new: it appeared identically on the commit before part C (c64ab42, 0.164021 vs 0.206349 on the fixture). Cause: the check compared M0a's weighted accuracy with the population share of the *largest division of the evaluation population*, while M0a predicts the largest division of *train*; on small samples these differ. Redefined as *weighted accuracy == population share of the predicted division* (on full data the predicted division is the largest one, so full-data results are unchanged: the gates pass at 1e-8). `summary.json` gets `pop_share_predicted` next to `pop_share_largest`. A failed hard check now **stops the run** (error, `ABORTED` marker in the run folder), also in sample mode; test in `test-splits-readonly.R` (a perverse M0a that predicts two divisions).
- **keyring** is an optional dependency, recorded in `renv.lock` (keyring 1.4.1 + filelock, inserted without reformatting the file); the code only uses it behind `requireNamespace`. Only a real OS store counts as a keyring (`macos`, `wincred`, `secret service`, `kwallet`); keyring's `env`/`file` fallbacks are treated as unavailable, so the key stays session-only and is labelled so. On this container the backend is `env`, hence "keyring not available".
- **German table marked** with a `_meta` key in `de.json` ("te controleren door moedertaalspreker"); the loader drops `_meta*` keys, so it is never a UI string (test).
- **Visual check of Settings** (headless Chromium, against `docs/design/workbench_mockup.html`). Fixed: h1/h2 size and weight, two-column grid, inline model pickers (CSS in `inst/www/workbench.css`). Header and stepper were brought in line with the mockup on the reviewer's decision (white header, current step underlined, no filled pill; CSS only). Remaining deviations: (2) extra controls not in the mockup, kept on purpose (reviewer decision): reason field + "Save to project config", "Use key", "Refresh models", the keyring-unavailable note, the model-list error line; (3) "Test connection" and "Use key" sit directly under each other without the mockup's `.action` spacing; (4) the mockup's demo numbers in the status card are sample data.
- **Bug found by the visual check (part A):** `project_server` redefined `active_cfg` as a local function, so `set_active()` failed with "unused argument (cfg)" and a project loaded in the Legacy module never reached the app-wide active config (status card, Settings). Renamed the local function (`local_cfg`); regression test in `test-settings-module.R`. Also: the "(none)" placeholder of an empty model list is no longer stored as a model pick.
- **Gates (end of task 09).** Quick gate (before the closing edits): 48 checks, 0 failed. Full gate after all engine edits: 70 checks, 0 failed (M0b/M3 identical to reference on this machine: 0 of 10,000 top-1 codes differ). ESCO full ladder (`config/esco_isco.yml`, `--regression`, sealed splits, 0 LLM calls): M0a 0.0918, M1_stem_maxcode 0.3509, M2a_full_maxcode 0.3644, M0b 0.6100 = the documented ladder. Offline suite 1,179 expectations, 0 failed; `test-gui-parity.R` 20 expectations, 0 failed, none skipped.
- **Deliberate deviations from the mockup (Settings), reviewer-approved:** the reason field with "Save to project config" (the policy requires `llm.external_reason`), "Use key" (a password field needs an explicit action), "Refresh models", the keyring-unavailable note and the model-list error line (honest status instead of an empty picker). Everything else on the screen follows the mockup.

## Task 10 — screen 1 and the unique-text table: plan decisions (reviewer, 2026-10-20)

- **D-D1 (blank texts).** Blank primary texts (NA or white space only) are not unique texts; they are counted and flagged apart (status card "· N blank", health check). Recorded under this id so task 10 can refer to it.
- **D-D2 (two levels).** The unit of work has two keys. `unit` = the exact model input (the unique combination of the raw mapped text roles): weights, record ids, label distributions and predictions attach to it. `text_key` = the D-C3 normalised primary text: counting, overlap, seen/`train_count`, frequency view, ambiguity and labelling group on it. Reason (measured): with the normalised text as model input 201 of the 10,000 evaluation-subsample records (1,856 of 110,182 test records) would receive a different input and the Norwegian figures would move. Normalised model input is a later preprocessing experiment.
- **D-D3 (fitting).** All existing methods fit on the expanded records (`fit_weights = "expand"`), reproducing today's training table exactly (train-core records in `orgnr` order); `native` weights are a later per-method change, each with its own gate.
- **D-D4 (uncertainty).** The bootstrap stays records-within-division (it mirrors the record-level sampling design and reproduces the references). A cluster bootstrap on `text_key` comes later as a separately reported variant: identical texts are perfectly correlated, so the record bootstrap understates the uncertainty.
- **D-D5 (storage).** The harness builds the unit tables in memory (D-C5: it writes neither `splits/` nor `data/processed/`); the data step writes the versioned artefact. When an artefact is present the harness compares it with what it built itself: a difference is a **fatal HARD CHECK**, not a warning.
- **Gates per part** (now the standard in CLAUDE.md): A quick, B full + ESCO + parity, C quick, D full + ESCO + parity + item 18. No LLM calls in task 10 (token budget 0).
- CLAUDE.md: the external-LLM policy, the token rule, the quick/full gate definitions with the re-referencing rule and the repository-relative root were restored (an older copy had been uploaded); v2 rule 8 stays.

## Task 10 part A — out-of-core intake and column roles

- **Source layer (`R/sources.R`).** Every source is a handle on a DBI connection plus a FROM-clause; columns, the ten-row preview, counts, group-by counts and the labelled share are SQL run where the data lives (DuckDB over csv/txt/parquet; the database itself for SQL). Only `src_read_cols()` reads a full column, and only mapped columns. DuckDB runs with `memory_limit = 1GB` and spills to the session temp directory beyond that.
- **Formats that cannot be lazy, said so in the screen:** xlsx is read whole by `readxl` (Excel itself stops near one million rows) and registered in DuckDB; rds/RData are R serialisations and are loaded once **in a separate R process** that writes a parquet copy under `data/processed/_sources/` (gitignored, keyed by the file's sha256); the app process only sees the parquet.
- **csv/txt detection** from the first 64 KB: delimiter (`, ; tab |`), header (a non-numeric first row), encoding (UTF-8, Latin-1, UTF-16 — what DuckDB decodes natively; others are refused with a message). All columns are read as text (ids keep leading zeros); empty and the literal `NA` are missing. All adjustable in the Add-file dialog.
- **SQL**: drivers duckdb (built in), sqlite and odbc (only when RSQLite / odbc are installed); a table or a query; credentials only as the NAMES of environment variables (`user_env`, `password_env`). A database has no content hash: the recorded hash is of the source definition (driver, database, table/query), marked `hash_of` accordingly. Queries use `LIMIT`; a database without `LIMIT` (SQL Server) is not supported yet.
- **Memory bound (stated, tested).** On the Norwegian train file (440,746 rows, 54 MB parquet) the intake operations (columns, preview, count, labelled count, two group-bys, a distinct count of the primary text) raise the peak resident memory of a fresh R process by **≈140 MB**; loading the table with `arrow::read_parquet` raises it by **≈470 MB**. The test asserts < 250 MB and < 50 % of a full load (Linux VmHWM / Windows peak working set; skipped where the platform reports no peak).
- **Config fields (additive, `config/schema.yml`):** `files:` (path or sql block, role, kind, options, sha256, rows, added; `period` + `code_version` required for a reference file), `data.covariates` (col, type, `available_at_coding`), `data.time_col`, `data.id_generated`, `labels.kind` (single | multi | hierarchical) with `labels.multi` / `labels.levels`. `validate_project()` enforces them; at most one train and one test file (the engine reads one per role) and they must equal `paths.train` / `paths.test`, which stay what the harness reads. `norway_nace.yml` and the two ESCO configs gained a `files:` block (sha256 and rows recorded) and explicit empty `covariates` / `time_col` for Norway; all three validate and the dashboard writer round-trips them identically.
- **Not yet in the engine (deliberately):** a generated id (`data.id_generated`) is supported by intake and validation; the harness reads ids by column name, so the engine side comes with the unit builder in part B. A `dev` file role is accepted by intake; the harness still carves dev from train — wiring a supplied dev set is part D (setup). The name/identifier rule (production policy only) is shown on screen; it is enforced where the information policy is set (part D).
- **Saving.** Every validated change on the Data screen is saved at once to `config/<project>.yml` (the mockup's "Saved automatically as …"); a change that does not validate is refused with the reason and nothing is written. The writer adds a two-line header; **comments of a hand-written config are not kept** once the dashboard saves it (field meanings live in `config/schema.yml`). The values round-trip exactly (tested on the three committed configs).
- **Screen deviations from the mockup:** a "Records with a label" line under the files table (task item 4: count and share per file); the Add-file dialog offers both a path on this machine and an upload (uploads are copied to `data/uploads/<project>/`, gitignored); covariate type is a second select next to the role (the mockup folds it into the role text); a "text (more)" role for further text columns. Classification, extra descriptions and data health follow in parts C and D.
- **Packages:** duckdb 1.5.6, DBI 1.3.0, readxl 1.6.0 (+ cellranger, rematch) recorded in `renv.lock` (inserted, file not reformatted). A PPM binary was used; a source build of duckdb takes very long.

## Task 10 part A — reviewer decisions (2026-10-21)

- Comments in project configs are lost when the dashboard saves them; `config/example.yml` and `config/schema.yml` are the documented reference. The memory bound stays as stated (< 250 MB and < 50 % of a full load).

## Task 10 part B — the unique-text table as the engine's unit of work

- **`R/units.R`.** `units_build()` reduces a file's records to units (unique raw tuple of the mapped text roles; `unit_id` = sha1 of the tuple, NA kept apart from ""), with `n` (records), the record -> unit map, the raw-label distribution, `text_key` (D-C3) and `blank` (D-D1). `units_record_text()` gives every record its document text through its unit; `predict_units()` predicts each distinct document text once and expands back; `build_eval_table_units()` gives one evaluation row per (document text, true label, seen) with `weight` = sum of the records' weights and `n_sample`; `units_train_count()` the number of train-file records with the same `text_key`; `units_frequency()` the frequency view (weight, units, label entropy in bits at the evaluation level, top label and share).
- **The name / identifier role is not part of the unit key** (deviation from the D-D2 wording "the mapped text roles"; reason measured): with it, the 440,746 Norwegian train records give 440,548 units — the identifier makes almost every record unique and the table would carry no weights. Without it: **356,915 units** (train file) and **94,401** (test file). A text variant that includes the name (production policy only) builds its text per record and still predicts once per distinct text, so its model input is unchanged.
- **Harness flow.** Splits stay record-level and sealed. The units of the train and test file are built in memory; the document text of every record comes through its unit; all methods fit on the expanded records (`fit_weights = "expand"`, D-D3); predictions (evaluation sample, full valid test set, excluded codes, dev for calibration) are computed per distinct text and expanded. The reported metrics (`eval_metrics.json`, `per_division.parquet`) are computed on the unit table; the bootstrap (D-D4), calibration, coverage curve and the record-level artefacts (`eval_docs.parquet`, `confusion.parquet`, `coverage_curve.parquet`) use the records expanded from the same predictions. New per run: `eval_units.parquet` and `eval_units.json` (counts, artefact status, max |difference| between unit and record metrics).
- **Three fatal HARD CHECKS added to every run:** (1) metrics on the unit table vs on the records, max |diff| ≤ 1e-12; (2) `train_count > 0` equals the sealed `seen_in_train` for every test record; (3) a stored unit table for the same file content and mapping must equal the harness's own build (D-D5; a table built for another file version or mapping is reported `stale` and not used).
- **Row order of the prediction files.** `predict_units()` returns the rows in input-document order. The cosine methods used to list documents without any score (an `NA` prediction) last, so for those methods the ROW ORDER of `predictions*.parquet` changes; the content per (doc_id, rank) is identical and the gate joins on (doc_id, rank). All other artefacts are built through `merge()` and are unchanged.
- **`n` in the metrics** is the number of evaluation records also on the unit table (sum of `n_sample`); "unweighted" counts every evaluation record once (a unit row counts `n_sample` times).
- **Data step and status card.** `scripts/01b_units.R` (also the status card's **Compute** button, as a job) writes `data/processed/<project>/units/` (gitignored): units, members and labels per file plus `manifest.json` (counts, content hashes, file sha256, mapping hash, overlap). The status card reads its "unique texts" and the overlap from this manifest only; without it, or when it was built for another file content or mapping, it shows "not yet computed" with the button. Norway: 283,490 unique texts of 440,729 non-blank train records, 17 blank; test records whose text occurs in train 43,751 of 110,182 (39.7 %). The data step takes ≈ 42 s for Norway (≈ 1 s for ESCO). The first status-card read hashes the train file once (≈ 0.3 s for 54 MB) and caches it per size + mtime.
- **v2 rule 8.** `register_method()` takes `fit_weights` and `declares`; every registered method declares its files and packages (`declare_methods()`); a test fits AND predicts M0a, M0b and M1_stem_maxcode in a clean R process that sources only the declared files and attaches only the declared packages, and checks the predictions equal the full engine's. Generated ids (`data.id_generated`) are read as `<file name>:<row>` by `proj_read_records()`.
- **D-D6 (reviewer decision (b), 2026-10-21): what is reported.** The first full M0a run with metrics reported from the unit table passed the gate but moved `per_division.parquet` by up to 6.37e-12 (a weighted support of ~4,500 summed in another order; relative 2.2e-15). Decision: the **reported** metrics stay computed on the expanded evaluation records (byte-identical to the references); the same metrics on the unit table are computed in **every** run and must agree within a relative difference |a − b| / max(1, |b|) ≤ 1e-12, else the run stops (fatal HARD CHECK; an absolute threshold is wrong for weighted counts of this size). **Why units are reported only from task 12:** until then every evaluation sample is drawn at record level, so the record table exists and keeps the regression history exact; task 12 introduces evaluations drawn on units (audit and gold batches with inclusion probabilities, v2 rule 3) for which no record table exists — there the unit table is the only correct basis and becomes the reported one. The equality check proves meanwhile that the switch changes nothing but the last bits.
- **Gate results part B (choice b), on branch `task10-partB-wip`, then merged:** full gate **70 checks, 0 failed**; `per_division.parquet` back to max |diff| 0 for M0a, M1_stem_maxcode and M2a_full_maxcode; codes, rank orderings and predictions_full identical for M0a, M1, M2a and M3; M0b exactly as in the task-09 full gate (96 of 10,000 top-1 codes differ from the platform reference, aggregate 8e-4 — the documented platform sensitivity, unchanged by part B). All five Norwegian runs: stored unit tables **verified**; 10,000 evaluation records = 9,439 unit rows, 9,379 distinct predicted texts (87,085 distinct texts for the 99,874 valid test records); unit vs record metrics max relative difference 2.2e-15 (absolute 1.0e-11). ESCO ladder (`--regression`, stored unit tables verified, 741 evaluation records = 741 unit rows, 739 distinct texts, difference 0): M0a 0.0918, M1_stem_maxcode 0.3509, M2a_full_maxcode 0.3644, M0b 0.6100 = the documented ladder. Offline suite 1,585 expectations, 0 failed; `test-gui-parity.R` 28, 0 failed, none skipped. 0 LLM calls.

## Task 10 part C — classification block and extra descriptions (branch `task10-partC`)

- **Branch rule** (CLAUDE.md, reviewer 2026-10-22): engine parts are built, gated and merged-on-green from their own branch. The remote branch `task10-partB-wip` could not be deleted from this environment (the git proxy refuses ref deletion; the GitHub API answers 403); the local branch is deleted. It has to be removed in the GitHub interface.
- **`R/classification.R`.** The skeleton (codes, parent, level, short title per variant) from four sources: `from_data` (one out-of-core GROUP BY over the train file: the fine code and its title columns; the evaluation label of `labels.target_rule` is the parent level), `file` (code, title, parent; levels follow the parent chain), `api` (the Klass provider reads a stored snapshot; `classification_fetch_klass()` fetches a version ONCE and records path, sha256 and time; Eurostat RAMON is a stub that says so), `none`. Level names come from `classification.level_names` (Norway: division, group); otherwise "level n".
- **Label validation** (raw label counts per file, out of core): codes not in the skeleton (with record counts), codes without a title, labels on more than one level, and the not-a-class codes (`labels.exclude_codes` / `eval.exclude_divisions`, raw or at target level). Norway, from the data: 87 divisions · 623 groups; all label codes exist; `00.00` marked not-a-class. Against the Klass SN2025 snapshot: 22 · 87 · 287 · 651 · 738 codes over five levels; 622 of the 623 register codes are Klass level-4 codes, `00.00` is the not-a-class code.
- **Sample-classes table** at the evaluation level (code, title, train-file records, sorted by records; "show all"). With the classification from the data a division has no title of its own: the table says how many group codes it holds instead of borrowing one of their titles (the mockup shows Klass division titles; they appear when the source is the Klass snapshot).
- **Extra description sources** (`classification.descriptions`): notes (a Klass json split into includes/excludes with the D-B12 splitter, or a table with code + notes | includes + excludes), keyword lists (code, keyword), documents (txt, md, docx; pdf only with the optional `pdftools`). The document splitter is heading-based: a paragraph that STARTS with a code of the skeleton opens that code's section and the following paragraphs belong to it until the next such heading; a code mentioned inside a paragraph (e.g. an exclusion "see 46.38") is not an assignment (this refines "by code mention" so cross-references do not pull passages to the wrong code). Each source records file, kind, sha256, date, coverage (codes covered / total, and the best-covered level) and the path of its parsed per-code passages (`data/processed/<project>/descriptions/<sha16>.parquet`, gitignored). They are not used by any method yet; screen 2 turns them into layers. Norway: the Klass notes cover 622 of 623 groups (the mockup's figure).
- **Deliberately unchanged:** the class texts the methods use are still built by `R/class_text.R` from the data (and `R/klass_notes.R` for the notes methods). Choosing `file` or `api` on screen 1 changes the skeleton, the validation and the class table, not yet the methods' class texts — that belongs with the layers of screen 2 (task 11). The harness does not read `level_names`, `api.snapshot` or `descriptions`.
- **Config:** `classification.level_names`, `classification.api.{snapshot, sha256, fetched}`, `classification.descriptions` (validated); `norway_nace.yml` gains `level_names: [division, group]`.
- **Gates part C (on the branch):** quick gate 48 checks, 0 failed; offline suite 1,721 expectations, 0 failed (`test-classification.R` 46). Merged into `main` fast-forward. 0 LLM calls; no network (the Klass source reads the stored snapshot).
- **Klass snapshot as optional title source (reviewer, after part C):** `classification.from_data.title_snapshot: {path, key}` fills only the titles the data lacks (Norway: the 86 division titles; `00` stays without one) from a stored Klass snapshot, for that variant key; the skeleton records `title_source` per code (data / klass snapshot). Klass `shortName` is used (the spec asks for short titles). No network call. Methods' class texts unchanged.
- Gates (title source, branch `task10-partC2`): quick gate 48/48, offline suite 1,735 expectations, 0 failed; merged into `main`.

## Task 10 part D — health check and Setup (branch `task10-partD`)

- **Health check (`R/health.R`, `scripts/01c_health_setup.R`, a job from the Data screen).** Reads the unit tables (built first when missing or stale), the label counts and the skeleton; writes `data/processed/<project>/health/health.json` (gitignored) with the measurements and a flag list (green / amber / red / grey); every flag text and its consequence are i18n keys with parameters. A stored result counts only for the data and mapping it was computed on. The status card's **open flags = red + amber** of that result ("—" when there is none). Thresholds (`cfg$health`, defaults): overlap red from 10 % of test records, amber above 0; rare classes below 50 (and 100) training records; blank texts amber above 1 %; short = fewer than 3 tokens; language amber when more than 5 % of a 1,000-text weighted sample is detected as another language; covariate missing amber above 20 %; codes outside the classification red; classes only in test red, only in train amber; inconsistent labels amber.
- **Language (measured honestly).** textcat cannot separate Norwegian Bokmål from Danish on these short texts (75–79 % "Danish" on a sample, also with the ECIMCI profiles). A top language that is confusable with the setting (a fixed list: nb/nn/no ↔ Danish, Swedish; …) gives a **grey "uncertain"** flag with the distribution, not counted as open; a mapped language column, when present, replaces the detector. Norway has a `language` column in the data that is not mapped (`language_col: null`); mapping it would give the mockup's "96 % Bokmål, 4 % Nynorsk" — a reviewer decision.
- **Codes outside the classification** are checked on the train material only when the classification comes from the data (it is built from train; codes that occur only in test are reported as such, not as "outside").
- **Setup fixes (`R/setup.R`).** Each Apply writes a NEW sealed version under `<splits>/versions/<v…>` (never overwriting, version 1 = the canonical set untouched) with id lists, evaluation subsample, manifest (fixes, parameters, seed, layout, content hashes) and a diff against its base (`diff.json`, `diff_per_class.parquet`): **groupwise** (normalised texts are groups; blank texts are singletons; groups are shuffled with the seed within their majority-label stratum and taken while the running total stays nearest the target share — test share = the original, then dev = `dev_fraction`; refuses when a set would be empty), **temporal** (test from a cutoff date, default the quantile that keeps the test share; records without a time stay in train and are counted; dev stratified as in `make_splits`), **inconsistent** (texts with more than one label in train/dev are excluded from test), **eval_sample** (stratified with a minimum per class: each class gets max(minimum, its proportional share), all of it when smaller; weight = population / sample), **reference_exclude** (reference records whose text occurs in test, listed in the version). Group-wise and temporal are mutually exclusive. Deduplication with weights is not a fix: it is the unit of work and shown as applied.
- **Engine (this part changes how versions are read, not version 1).** A version that reassigns records across the files has `layout: pooled`: `splits_load()` reads both files (ids must be unique across them), assigns sets from the id lists and verifies their content hashes; the harness then looks texts up over both files, and the `train_count` HARD CHECK counts over the version's train set (for version 1 = the whole train file, as before). A version's own evaluation-sample rule is recorded in its manifest and used when the harness recomputes the sample. The harness uses the version locked in `cfg$setup` unless one is named (`--splits-version`); "v1" is the canonical set. The seen flag in a new version keeps the D-B1 semantics exactly (normalised primary text in the version's train incl. dev; the empty text included).
- **Evaluation rules** (`setup_set_rules`): `eval.levels_used`, `eval.exclude_divisions`, `bootstrap.B`, `calibrate.method`, `reference_use` (lookup / example pool / extra train), `policy.information` (research | production). Settings that change the splits or the evaluation sample (target level, sample size, minimum per class) never act on version 1: the target level changes `labels.target_rule` (only levels with a rule are offered: from the data, the target level and the fine code) and version 1 then no longer reproduces — the lock refuses until a version is made; sample settings are stored in `setup.eval_sample` and act through Apply. Advice next to the sample size: ±1.96·√(0.25/n) (worst case; 10,000 → ±1.0 pt).
- **Information policy (v2 rule 6) enforced in the config:** under `research` the default text variant may not use the name / identifier role (`validate_project`). Designs (task 13) carry the policy per run.
- **Lock (Next on Setup).** Creates the canonical splits when a project has none (the default path, sealed), verifies the chosen version and its evaluation sample under the current rules, and records `setup.{locked, splits_version, locked_at, test_records, test_sha256}`. Unlock is explicit; the test-set counter keeps counting.
- **Deviations from the mockup:** "Next: Classes →" (the shell's next target is the first sub-tab of Enrich) where the mockup says "Next: Enrich →"; a "Splits used" selector under Apply (the mockup has none; after Apply the new version is selected); sample settings sit in the small-classes row and are repeated as advice in the rules panel; "Unlock" next to the locked line.
- **Real-data check of a pooled version (not a gate; run in a gitignored scratch copy of the splits, `--regression`):** the group-wise re-split of Norway takes 29 s; train 396,666 → 407,576, dev 44,080 → 38,011, test 110,182 → 105,341; 85 classes changed; test records seen in train 3.8e-5 (the 4 records with an empty text, D-B1 semantics: the empty text counts as seen); M1_stem_maxcode runs on it (weighted accuracy 0.3228 — a label-free method, so not a memorisation figure; for comparison only, not a promoted result).
- **Bug caught before merge:** showing the Setup screen wrote `config/norway_nace.yml` (the "levels used" select's first value reached an observer without a "changed?" guard; the hand-written config lost its comments). Restored from git; every rule observer now compares with the current value first; a test asserts that displaying Setup with its defaults leaves the config file byte-identical.
- **Gates part D (on the branch, end of task 10):** item 18 — `scripts/01c_health_setup.R --reproduce` gives the sealed splits byte-identically for **Norway and ESCO** (train, dev, test, eval_subsample content hashes equal); offline suite **1,987** expectations, 0 failed (`test-health-setup.R` 58); `test-gui-parity.R` 28, 0 failed, none skipped; full gate **70 checks, 0 failed**; ESCO ladder M0a 0.0918, M1_stem_maxcode 0.3509, M2a_full_maxcode 0.3644, M0b 0.6100 (documented). 0 LLM calls.
- **Language column mapped (reviewer, after task 10):** `norway_nace.yml` maps `language_col: language` (role language). The health check takes the language figure from it: **Bokmål 96 %, Nynorsk 4 % — green** (was grey "uncertain" from textcat). The harness does not read the language column; the unit-table mapping hash does not include it, so stored unit tables stay valid.
  Gates: quick gate 48/48, offline suite 1,987 expectations, 0 failed (branch `task10-language`, merged).

## Task 11 part A — the layer framework (branch `task11-partA`)

- **Reviewer decisions (plan):** weight 1 = concatenation (reproduces the ladder); weights ≠ 1 and negative evidence = a weighted sum of per-layer tf-idf vectors, as new rungs, never silent. Stemming is a tokenizer setting of a rung, not a layer. `notes_full_legacy` exists only to reproduce M1_notes_maxcode and is not selectable in new designs. The historical layers are migrated as "seen" with a reference to their earlier inspection; new layers go through the lock. Layer contents are gitignored, their manifests are tracked.
- **Baseline for the six unreferenced rungs (extension of `tests/reference`, not re-referencing):** run on commit **a08271d** (`main`, before any task-11 change) with `--regression`: M1_nb 0.2705 (`20261022_195146_544e32`), M1_en 0.0206 (`…195406_cbb648`), M1_nb_maxcode 0.2840 (`…195625_4cc86c`), M1_notes_maxcode 0.2976 (`…195842_c4658c`), M1_notes_incl_maxcode 0.3205 (`…200124_5d6882`), M2a_kw_maxcode 0.3415 (`…200406_e8265a`) — equal to `docs/results_task05.md` / `results_task03.md` at four decimals. Copied into `tests/reference/` without predictions (the predictions stay under `runs/<id>/` on this machine for the gate's full comparison). The **full gate now covers the whole ladder** (M0a, M0b, M3 and the eight label-free rungs); `--gate ladder` runs the eight rungs alone; CLAUDE.md updated.
- **`R/layers.R`.** Layer = id, kind, key, content (code, div, text), source, version, cost, inspection (automated checks + 20 examples + seen_by / seen_at / seen_basis), weight, declares. Builders: titles per title variant (`titles.<key>`), Klass notes (`notes_includes`, `notes_excludes`, legacy `notes_full_legacy`, all from `build_class_codes_notes`), LLM class enrichment (`llm_keywords`, `llm_typical`, `llm_excluded` from one run, sharing its cost record from `classification.enrich_cost`). `layer_compose()` builds the table a cosine rung reads: one vector per class (the unique titles per class joined by "; ", as `build_class_text`) or the code rows in the engine's code order with the non-empty parts joined by ". " in the fixed order title → notes → keywords → typical descriptions; a code without any extra text keeps its title as it is (a missing title stays missing — the historical M2a builder would have written the string "NA"; no project has a missing title). `LADDER` defines the eight rungs; `register_layer_method()` registers them under their historical ids.
- **Proof of identity before any run:** for every rung, the composed table is `identical()` to the historical builders' table — Norway 8/8, ESCO 5/5 (it has no second title variant and no notes), fixture 4/4 (tested in `test-layers.R`).
- **Harness.** Builds the layers in memory, matches each to its stored version by content hash and takes the inspection state from that manifest; in full mode a build that differs from every stored version is fatal (HARD CHECK), in sample mode the latest version's state is inherited (the sampled build cannot match). Writes `layers_used.json` per run (kind, version, seen, hash). `class_notes_split.parquet` is still written for the reports.
- **Seen lock:** `layer_compose()` refuses a layer that is not seen ("LAYER LOCK"), and refuses negative evidence as positive text. Marking seen happens only on the Classes tab after the layer's inspection panel was opened (by user, date, basis) or by `layer_mark_seen()`.
- **Migration (stored as v1 with manifests):** Norway — `titles.nb`, `titles.en`, `notes_full_legacy`, `notes_includes`, `llm_keywords`, `llm_typical` seen by "migration (task 11 part A)", basis "inspected in task 05 (docs/task05_class_enrichment_examples.md, docs/task05_klass_coverage.md; reviewer approval 2026-09-05)" (titles: "given: the register's own titles"); `notes_excludes` and `llm_excluded` **left unseen** (they become negative evidence in part B and need their own inspection). ESCO — `titles.en` and the LLM layers v0.2 seen with basis "task 08 (DECISIONS D-B28): automated checks only — 0 invalid JSON over 420 codes; **no recorded example review**" (needed for the ESCO ladder; flagged for the reviewer); `llm_excluded` unseen. Cost records: Norway 623 calls, 647,652 tokens, 55.9 min (`docs/results_task05.md`); ESCO 417 calls, ≈282k tokens, 22.4 min (D-B28), now in `classification.enrich_cost` of both configs.
- **Inspection checks** (stored per version): empty texts, language (the health check's honest rule: Norwegian is "uncertain" against textcat's Danish), padding (terms per code; codes repeating a word), codes and the classification's name in the output, terms shared between classes, codes taking terms of their own excludes notes in positively (> 3 shared words). Shared terms are counted per **word** (≥ 3 letters, stopwords removed) across divisions: Norwegian `llm_keywords` 1,506 (top: "produksjon" 27 classes, "utstyr" 22, "industri" 20) — the mockup's 1,208 used another unit; part C defines the overlap matrix properly.
- **Classes tab (`R/mod_classes.R`):** class table (records, unique texts, the description from the switched-on layers with tokens and layer count, a "needs" hint: < 50 records → synthetic examples, < 30 tokens → enrichment, ≥ 5,000 records → cleaning), layer table (source · version, cost, overlap, inspected, on/off — locked layers cannot be switched on; legacy and negative layers are never switchable), Apply layers as a job, inspection panel. The switched-on set is stored as `enrich.active_layers` (the project's default composition; runs choose per design in task 13). The first display builds and inspects the layers (≈ 40 s for Norway); caching is a later improvement. Human edits, new classes and synthetic generation from the class table come with parts B and D.
- **ESCO / no classification:** the Classes tab works on `esco_isco.yml` without a code change; with `classification.source: none` it shows the reason instead of an empty layer table.
- **Gates part A (branch `task11-partA`):** ladder gate **128 checks, 0 failed** — all eight rungs byte-identical to `tests/reference` (0 of 10,000 top-1 codes differ, `predictions_full` codes and ranks identical over 99,874 documents, max score difference 0 or 5e-13 = the D-C2 rounding); quick gate 48/48; offline suite 2,134 expectations — one error on the first run (`test-gui-parity.R` builds its own fixture project without layers: the seen lock refused, as designed; the test now stores and marks its layers), after the fix `test-gui-parity.R` 28, 0 failed, none skipped. 0 LLM calls.
- **Reviewer decisions after part A (2026-10-22):** (1) the ESCO `llm_keywords` and `llm_typical` layers (v1) go back to **unseen** until the reviewer has judged their 20 inspection examples (manifest field `inspection.review`); until then the ESCO M2a rungs (`M2a_kw_maxcode`, `M2a_full_maxcode` on `esco_isco.yml`) are refused with LAYER LOCK, and the ESCO ladder in a full gate runs M0a, M1_stem and M0b only. Tested in `test-layers.R`. (2) The Classes tab shows a progress message ("Building class texts and layers…") until its build is done — the build starts only after that message reached the browser (`session$onFlushed`). In part D the inspection views are stored when a layer is built and the tab only reads.

## Task 11 part B — new layers (branch `task11-partB`)

- **Data terms (`R/data_terms.R`).** Per class, over document frequencies of lower-cased words (≥ 3 characters, stopwords removed, **unstemmed** — the terms are written as class text and a stemming rung stems them like any text): log-odds against the rest with an informative Dirichlet prior (Monroe et al. 2008; α0 = 1000 spread by corpus share) and the 2×2 chi-square, positive association only. Kept when z ≥ 1.96, χ² ≥ 3.84 and ≥ 3 class documents; top 25 by z (ties by term). All settable under `enrich.data_terms`. The layer is per class: every code of a class carries its class's terms. **Source: the train core only** (split = train of the locked splits; never dev, never test): the harness passes its own train core, `layer_train_core()` reproduces it for Apply layers, and the full-mode content hash ties the two (a different core is a fatal HARD CHECK). Tested by planting tokens in dev and test records. The "+reference" of the task is not used: no project has a labelled reference file yet. The prototype's frequency seeds (`R/utils_seeding.R`) stay for the old GUI path and are not used by any rung.
- **Negative evidence.** score(doc, code) = cos(doc, positive code text) − w · cos(doc, negative code text), then the max over codes. The negative texts live in the same tf-idf space, whose vocabulary and IDF come from train + **positive** texts only, so w = 0 reproduces the positive rung exactly (tested). A code without negative text has a zero vector. A document whose best net score is ≤ 0 gets no prediction (the existing all-zero rule): negative evidence can raise the abstention rate, which is reported. w = 0.5 is the rung's pre-declared value; `scripts/11b_layer_rungs_dev.R --neg-weights` sweeps it **on dev only**. Rungs: `M1_notes_incl_neg_maxcode` (notes excludes), `M2a_full_neg_maxcode` (notes excludes + LLM excluded). Negative kinds cannot be composed as positive text, and a positive kind cannot be used as negative evidence (both tested).
- **Human layer (`R/layers_human.R`).** Edits (text, synonyms, exclusion, new class) with user, date and reason in `data/processed/<project>/layers/human_edits.json` (tracked: it is the provenance); a removal is kept in the file (who, when). Text and synonyms → positive layer `human`; exclusions → negative layer `human_excluded`; a **new class is stored but does not enter a layer** — it changes the label space, which is a task-13 design decision. Both layers go through the seen lock. Class panel on the Classes tab: examples from **train and dev only**, each with its set (the function refuses `test`; a test plants a text in test records and proves it never appears), the class's edits and the edit form.
- **Embeddings (`R/layers_embed.R`).** Class concept = the embedding of the class's seen positive description (titles, includes notes when seen). Contrastive keyword selection: candidates are the class's top-50 data terms; score = cos(term, own class) − max cos(term, other class); top 15 with a positive score. Cache `cache/llm/embed/` keyed by model + text; cost record (calls, tokens, seconds, cache share); a cached rerun makes 0 calls (tested with `embed_fake`, a deterministic hashed-trigram embedding). The layer is built only by an explicit call (`layers_embed_build`), never by the harness, which reads the stored version. `embed_estimate()` gives inputs, cache hits, calls and an estimated token count (≈ 4 characters per token) before any call. **Not built for Norway:** no approval asked yet, and this container has no Ollama (the reference machine does).
- **Hierarchy weights.** For the one-vector representation: class vector = L2(Σ_l w_l · L2(tf-idf(level-l text))), levels from the top (the class title, new layer `titles_top.<key>` from the skeleton's top level — for Norway the Klass-snapshot division titles of task 10C) down to the code titles. Presets `equal`, `1-2-3`, `2-4-8` (w_l = 1, l, 2^l) and `custom` (`enrich.hierarchy_custom`), named by the rung and written to `layers_used.json` (never a silent default). **With two levels, 1-2-3 and 2-4-8 give the same direction (1:2) and identical predictions** (tested); they differ from three levels on. Weighting **note inheritance** by level is not built: the notes come from the nearest ancestor as one text (`build_class_codes_notes`); per-level note vectors are a change to that builder, proposed for part C.
- **Harness.** Builds `data_terms` only when the rung uses it (from its own train core) and reads `embeddings` from the stored version; every other run is unchanged (quick gate). `layers_used.json` records the rung's negative weight and hierarchy preset.
- **New stored versions (Apply layers, 0 LLM calls):** Norway `titles_top.nb` v1, `data_terms` v1; ESCO `data_terms` v1 (ESCO has no top-level titles). All existing versions matched (no new version of any part-A layer). Unseen: the reviewer's examples are in `docs/task11_partB_layer_examples.md`.
- **Dev experiments** (`scripts/11b_layer_rungs_dev.R`): fit on the train core, evaluate on dev, paired bootstrap; runs under `runs/dev/` (not in the benchmark run browser, no lockbox use). Results: `docs/results_task11.md`.
- **Fixture:** `M1_dt_maxcode` scores accuracy 1.0 on the fixture. Checked as possible leakage: the train core contains no dev or test record; the fixture is trivially separable (every test text occurs in train; M0b 0.9947). Not a leak.
- **Reviewer decisions on part B (2026-10-23):**
  1. ESCO LLM layers v0.2 (`llm_keywords`, `llm_typical`) **discarded** after the example review (language: 2 of 20 not English; padding; terms of neighbouring codes; `excluded` empty in all 20): manifests marked `discarded`, unseen; `layer_mark_seen()` refuses a discarded version. They are regenerated **after part C** as v0.3 with: the output language taken from the project config, enforced in the prompt **and** checked by language detection on the output; "typically 5–15 keywords" with no upper bound as a target; `excluded` mandatory, naming the neighbouring code. Permission is asked then (≈ 420 calls). Until then the ESCO gate runs without M2a.
  2. **Correction — notes includes on dev vs test.** The part-B report compared dev with the test references using the **unweighted** accuracy of the evaluation subsample (M1_stem 0.3064, M1_notes_incl 0.3087: +0.2 pp). The reported figure is the inclusion-weighted one: 0.3327 vs 0.3205, incl − stem = −0.0122 (`docs/results_task05.md`). Dev (−0.0194, CI [−0.0281, −0.0112]) and test **agree in sign**; there is no discrepancy. Corrected in `docs/results_task11.md`.
  3. No stopword list in advance for the data terms; the dev comparison comes first.
  4. Embeddings for Norway: approved via OpenAI, the smallest embedding model, ≤ 100 calls; calls and tokens reported.
  6. **For task 15:** the fixture is trivially separable (every test text occurs in train, M0b 0.9947, the data-terms rung 1.0); the fixture must get unseen test texts so that a method's behaviour on new texts is tested offline.
- **Embeddings for Norway (approved: OpenAI, smallest model, ≤ 100 calls):** `text-embedding-3-small` via `scripts/11c_embeddings.R` (dry run first, refuses above `--max-calls`). Estimate 23 calls / ≈ 92k tokens; **actual 23 calls, 120,772 tokens** (the API's count; the 4-characters-per-token rule underestimated Norwegian by 31 %), 28 s, 2,803 inputs (87 class concepts + 2,716 candidate terms), cache share 0; a rerun makes 0 calls (2,803/2,803 cached). Stored as `embeddings` v1, **unseen**. 81 of 87 classes get terms (8 empty codes = 6 classes, incl. 00); 0 terms shared between classes (by construction: a positive contrast means closer to its own class than to any other). The contrastive selection drops the statute wording the data terms pick up (class 36: data terms "skaffe medlemmene medlemmer … forsvarlig privat", embeddings "vannforsyning vannverk vann vatn").
- **Bug fixed — provider resolution by partial matching.** `llm_resolve()` read `l$openai$base_url`; R's `$` partially matches `openai_compat` when a project has no `openai` block, so provider `openai` silently took the compat URL (here `http://localhost:11434/v1`) and its key variable. Now exact (`[[ ]]`), tested. The first embedding attempt failed on this before any request reached a provider (0 calls).
- **Layer review (chat, 2026-10-24) and dev comparisons.** Marked seen by "reviewer (chat review 2026-10-24)": `data_terms` v1 (known property: statute/boilerplate words in classes 36, 84, 66, 58, 21; no stopword list), `llm_excluded` v1 (v0.3 restricts exclusions to real neighbouring codes), `embeddings` v1. `titles_top.nb` v1 **not** seen (abbreviated `shortName`); the snapshot holds full names, so `classification.from_data.title_snapshot.name_field` (`shortName` default | `name`) was added and Norway set to `name` → v2 (full names) seen. `notes_excludes` de-duplicated to one row per code (704 rows = 623 codes × title variants; the notes depend on the code only; v2 = v1 de-duplicated, verified identical) → v2 seen. The part-A ladder layers keep 704 rows (byte identity).
- **Results (full dev, `docs/results_task11.md`):** negative evidence hurts at every weight (w = 0.25 / 0.5 / 1: −0.6 / −1.1 / −2.6 pp on the includes rung; −0.7 / −1.5 / −3.0 pp on M2a_full; all CIs < 0) → not used further. Hierarchy weights lose accuracy (equal −2.5 pp, 1-2-3 −0.8 pp; macro-F1 flat). Data terms +21.4 pp over M1_stem (0.547), embeddings +11.9 pp (0.452): **checked for leakage** (no dev record in the core; +19.1 pp also on dev texts not in the train core) — a supervised signal. **Rungs using `data_terms` or `embeddings` are now `needs_labels = TRUE`** (`LAYER_LABEL_DERIVED`); they compete with M0b/M3, not with the label-free ladder.
- **The dev script's seen/unseen split:** "seen" = the D-C3-normalised dev text occurs in the train core (19.7 % of dev). M0b cannot run in the dev script (its fit tunes on dev); its test reference is quoted instead.

## Task 11 part C — overlap control (branch `task11-partC`)

- **Overlap matrix (`R/overlap.R`):** words × classes (≥ 3 letters/digits, lower-cased, stopwords removed, unstemmed), per layer and per combination (with the layers each word comes from). The mockup's "1,208 shared terms; eiendom 11, drift 23" is reproduced by no unit (words × classes 1,506 / 5 / 16; words × codes 1,869 / 10 / 21; keyword phrases 584) and is treated as illustrative.
- **Resolutions** are tables (term, action keep/drop/downweight/llm_assign, factor, class) stored inside the layer version (`<id>_v<n>/resolutions/<name>.json`, tracked), never overwritten, hash-checked on load (factors stored at 12 significant digits so the JSON round trip is exact). Drop and llm_assign act on the layer's text (word boundaries, case-insensitive); down-weight scales the word's tokenized column in the composed class matrix (one weight per term in a concatenated text — it acts wherever the word occurs in the class text, titles included) and re-normalises. A resolution only removes or weakens words of a seen layer, so it needs **no new seen step**; each run records it (name, version, sha256, counts) in `layers_used.json`. Rungs name it: `resolve = list(<layer> = <name>)`. Generating llm_assign tables (one LLM call per word) is not built: it needs approval and a token estimate.
- **Harness:** a layer a rung names that the harness does not build itself is read from its stored version (generalises the embeddings case). `layers_used.json` is written once without, and once with the rung's parameters after all layers are attached. The Classes tab shows every stored layer, and under an opened layer the overlap block (summary, the 30 most shared words with a choice each, factor, name, Save; stored resolutions; the switched-on combination's shared words).
- **Experiment (pre-declared, no LLM calls):** `drop_shared` and `downweight_shared` (1/n_classes) on Norwegian `llm_keywords` v1, paired against `M2a_kw_maxcode` on full dev (`docs/results_task11.md`): drop −5.0 pp accuracy; down-weight ±0 accuracy, +1.25 pp macro-F1; **the 68→64 attractor strengthens** (902 → 2,376 / 1,770 records): the words that identify 68 are themselves shared, a class-blind rule removes them from 68 as well. Proposal for the reviewer: an assignment rule (LLM, ≈ 1,506 calls; or label-free by title match) before any resolution is used in a design.

## Task 11 part C2 — graded weights (branch `task11-partC2`)

- **Reviewer decisions on parts B and C (2026-10-24):** (1) negative evidence and hierarchy weights stay registered as **measured negative results, not selectable in designs** (`selectable = FALSE` on the rung; tested). Mechanism: a global subtraction penalises the words a document legitimately shares with the excluded neighbouring activity. Idea for task 13: the excludes as a **tie-breaker between the top-2 candidates** (a combiner), not as a layer. (2) Data-terms and embedding rungs are supervised (`needs_labels`); their comparison with M0b/M3 on the same split follows in task 13. (3) No hard assignment of overlap (drop / down-weight / assign): membership of a word in a class is graded → part C2.
- **Weighting step (`R/weighting.R`):** per layer part, the code text's counts × layer weight λ_l × W[class, term], summed over parts, then the rung's tf-idf (vocabulary and IDF unchanged: train + composed texts). Without `weighting`/`layer_weights` the old path is untouched and `layer_compose` attaches nothing (ladder byte-identical; with all weights 1 the weighted path equals the unweighted rung within 1e-12, tested). Max-over-codes rungs only.
  - **class_idf:** W = 1/f(k), f ∈ {k, √k}, k = classes whose weighted-layer text contains the (stemmed) term.
  - **relatedness:** W[c, w] = softmax_c(cos(e_w, concept_c) / T), concept = embedding of the class description (titles + includes, as the embeddings layer; never labelled examples); stems take the max over their surface words; words without letters get 1/C; T is a run parameter (rung default 0.05; the dev script can sweep it). Raw softmax probabilities are used (a word spread over many classes gets ≈ 1/C everywhere, a word concentrated in one class ≈ 1 there); the row L2 normalisation removes the overall scale. Embeddings from the cache only (`embed_cache_only`): a missing word stops the run with the count.
  - **Excludes as a positive layer** only with an explicit `layer_weights` < 1 (λ = 1 or no weight is refused; tested).
- **Embedding cache precision (found in C2):** `cache_put` writes JSON with jsonlite's default of 4 decimals; the 2,803 OpenAI embeddings of part B were cached rounded. A fresh build and a cached rebuild then differ: from the cache, 5 of 87 classes of `embeddings` v1 get a slightly different selection (v1 itself was built from the unrounded values; runs read the stored v1, so no run is affected). Embeddings now have their own cache write at full precision (`digits = NA`) and are always taken from the stored round trip (fresh = rerun by construction). Re-fetching the 2,803 rounded entries is proposed to the reviewer.
- **Results (full dev, `docs/results_task11.md`):** excludes λ 0.10 / 0.25: +0.3 pp accuracy over includes-only (small, CI > 0), λ 0.5 −0.8 pp; class-level IDF 1/√k: +2.4 pp (includes), +1.6 pp (keywords), +0.35 pp (M2a_full); 1/k ±0; **class-level IDF strengthens 68→64** (keywords 902 → 1,321 / 1,868), as the hard resolutions did. The relatedness weights wait for the word embeddings (estimate: 15,981 unique words, 14,354 to embed, ≈ 61k tokens at 3 characters per token, 29 calls of 512).
- **Dev script:** `--baseline a,b` pairs every rung against every baseline.
- **C2 results (reviewer approval 2026-10-25: 35 embedding calls).** Calls and tokens by the API: 35 calls, 188,305 tokens (re-fetch 6 / 120,772; words 29 / 67,533). OpenAI reproducibility: re-fetched vectors differ from the earlier ones (87 unrounded class concepts: 24 identical within 1e-4, max 5.7e-3, cosine ≥ 0.99816) — not bit-reproducible; `embeddings` v1 stays the stored version. Cache entries now carry `precision: "full"`; entries without it were cached rounded. **Relatedness weights: clear positive pattern on dev** — +4.3 / +4.7 / +3.3 pp (includes T 0.05 / keywords T 0.05 / full T 0.1), and the 68→64 attractor weakens (902 → 518 on keywords). Rung defaults: T = 0.05 (`M1_notes_incl_rel_maxcode`, `M2a_kw_rel_maxcode`); `M2a_full_rel_maxcode` set to the dev optimum T = 0.1. Chosen on dev; read once on test in task 13. The project's model id: `enrich.embeddings.model_id` in `norway_nace.yml`.

## Task 11 part D — Texts tab, compounds, text layers, synthetic examples (branch `task11-partD`)

- **Cleaning steps (`R/preprocess.R`):** registered with `declares` (lowercase, stem, lemmatise, compound_split, ngram) and an availability test; lemmatisation (udpipe) is registered but unavailable here (package and language models absent) and refuses. Preview on ten train-core texts; **Apply cleaning** is a job that fits the compound splitter on the train core and stores it (`data/processed/<project>/prep/`, manifest with the splits version). A step that learns is fitted on train by the code: the rung `M1_stem_split_maxcode` fits its splitter on the train core inside its fit (tested: dev/test words never enter).
- **Compound splitter:** corpus-based after Koehn & Knight (2003), no external dictionary: word frequencies of the train core (letters only, frequency ≥ 5); 2–3 parts of ≥ 3 letters, each a known word, linking letters "s"/"e"; the split with the highest geometric mean of part frequencies wins only if it beats the word's own frequency (so frequent lexicalised compounds such as "regnskapsføring" stay whole). Vectorised over joints and linking letters and cached per distinct word (the first, per-word version needed 487 s per 20k documents; the vectorised one 32 s). Coverage on Norwegian dev: 8.8 % of 1.02 M word tokens and 54 % of 33,555 word types are split; of the 15,979 dev word types unknown to train, 58 % split into known parts.
- **Text layers (`R/text_layers.R`):** `T_kw` (main activity + keywords), `T_norm` (normalised text), `T_all` (both + normalised), built from the stored v0.3 enrichment of the evaluation subsample (no new calls), stored as versions with inspection (20 examples with their set, "test (evaluation subsample)", no labels shown). The ancillary **field** is never part of a text (tested); its **content** is: the LLM's normalised sentence restates ancillary clauses in 1,816 of 10,000 `T_norm` texts (42 `T_kw`) — the prompt asks the normalised text to keep every factual statement, which conflicts with the ancillary idea; a prompt-version question for the reviewer. Classification-agnostic prompt check (names, systems, code patterns, ≥ 3 class titles) passes `doc_enrich_v0.3` and refuses classifying prompts (tested). Cost projection before the click: unique texts of the target, cache hits by the prompt's cache key (9,378 of 9,379 cached for the evaluation subsample), hours and tokens from the stored throughput measurement (`runs/task01_throughput`, measured on doc_enrich_v0.1 — stated on screen). "Enrich texts" is disabled in this task.
- **Prompts live in the code root** (`ENGINE_ROOT`, set by `load_engine`), not in a project folder.
- **Synthetic examples (`R/synthetic.R`, prompt `synthetic_v1.0`):** one call per class from the class description (title, includes, excludes; never a real document text); cache-first; de-duplicated against every real text of train **and** test (every text role and the default document text, D-C3 normalised) — a match is leakage, dropped and counted per file; stored as layer kind `synthetic` with `review: pending, usable: false` — `layer_compose` refuses it (task 12 reviews; training only). Fixture config: `llm.external_allowed: true`, reason "synthetic test fixture, no real data", `prompt_language: Norwegian Bokmål`. **Fixture run (approved, OpenAI gpt-4.1-nano):** 8 calls, 2,624 tokens (API; estimate 4,071), 11.8 s, 0 failures; 80 examples, 0 leakage, 0 duplicates, 80 kept (`runs/dev/20261023_161034_synthetic_fixture.json`). Content shows why review is required: neighbouring activities slip in (01: forestry, fishing; 62: selling computers, training; 68: renovating buildings), and the fixture's one-word description "Naeringsmidler" drifted to trade in dietary supplements.
- **Texts tab (`R/mod_texts.R`):** cleaning (steps, preview, Apply), enrichment (target, prompt, agnostic check, projection, disabled Enrich button with the reason), the text layers with inspection and mark-seen. i18n en/nl/de (`texts.*`).
- **Classes tab reads only (reviewer request after part A, done in part D):** `layers_load_project()` loads every stored class-side layer at its latest version with the inspection stored at Apply time; the tab never builds (tested by replacing `layers_build` with a failing function). Norway: 11 stored layers read in 0.4 s; the class table (records and unique texts per class from the unit table) still takes ≈ 8 s — a candidate for the unit manifest.
- **Finding (not changed):** `scripts/02_harness.R` defaults `--text-variant` to `activity_purpose` (Norwegian) instead of the project's `text.default_variant`; ESCO runs must pass `--text-variant primary_secondary` (as all earlier ESCO runs did). A rule-1 point for a later engine part.
- **Gates part D = end of task 11 (branch `task11-partD`):** full gate **166 checks, 0 failed** (M0a, M0b, M3 and the eight ladder rungs byte-identical / within D-C1; M0b 96 of 10,000 top-1 codes = the documented platform sensitivity; M3 0 differences); ESCO (`--text-variant primary_secondary --full --regression`): M0a 0.0918, M1_stem_maxcode 0.3509, M0b 0.6100 = documented; M2a_full refused with LAYER LOCK (ESCO LLM layers discarded); `test-gui-parity.R` 28, 0 failed, none skipped; offline suite 2,634 expectations, 0 failed, 0 skipped. LLM/embedding calls in task 11 parts C2/D: 35 embedding calls (188,305 tokens) and 8 chat calls on the fixture (2,624 tokens), both approved.

## After task 11 — reviewer decisions (2026-10-25)

- **OpenAI embedding reproducibility (measured in C2):** re-fetching the same inputs from `text-embedding-3-small` does not return the same vectors. 87 class-concept vectors stored unrounded in `embeddings` v1 versus a re-fetch: 24 of 87 identical within 1e-4, median max |difference| 1.3e-4, max 5.7e-3, cosine ≥ 0.99816 (median 0.999999); 2,803 vectors re-fetched against their 4-decimal cache: 594 within 1e-4, median 1.4e-4, p99 4.1e-3, max 0.030. Consequence: a layer built from a provider's embeddings is reproducible through its **stored version**, not by rebuilding; the cache keeps full precision since C2.
- **The relatedness temperature was chosen on dev** (T = 0.05 for the includes and keyword rungs, 0.1 for M2a_full, from the sweep 0.02 / 0.05 / 0.1 / 0.2). The dev figures are therefore optimistic; the test figure is read once, in task 13.
- **doc_enrich v0.4 (defined, not run):** `normalised_text` no longer repeats the ancillary clauses (v0.3 did so in 1,816 of 10,000 texts). Not run on Norway: text enrichment did not pay for itself on the short Norwegian texts; v0.3 stays the reference layer; v0.4 is for the first long-text case. Classification-agnostic check passes (tested).
- **Default text variant from the project config (v2 rule 1):** `proj_default_text_variant(cfg)` = `text.default_variant`, else the project's first variant, else an error. `scripts/02_harness.R` and `scripts/11_regression_gate.R` no longer default `--text-variant` to the Norwegian `activity_purpose`; the engine fallbacks in `run_benchmark`, `gui_actions` and the task-11 code use the helper. Verified: ESCO through the harness without `--text-variant` runs `primary_secondary`, M1_stem_maxcode 0.3509 (documented). Left as they are: the task-05/07 report rows in `report_views.R` / `scripts/gen_results_task0x.R` (explicit Norwegian comparisons by name) and the legacy Benchmark tab's variant list (`mod_benchmark.R`) — both to be generalised when those screens are rebuilt.
- **Split vocabulary as a preprocessing artefact (reviewer item 3).** Profiling showed that the 90× cost of the split rung was **not the splitting** (0.5 s per 20k distinct words; all 123k train words in ≈ 3 s) but the per-document reassembly of the tokens (`unlist` inside an `lapply` over 360k documents: 98.6 % of the time). Fixed by one vectorised pass (index, `sequence`, one `split`); tested to give the identical tokens as before. In addition, Apply cleaning now stores the **split vocabulary** next to the compound model: every distinct word of the project's texts (train and test file, stored class-side layers) → its split (Norway: 158,613 words, 88,981 split), with the model hash and `declares` in `prep/manifest.json` (tracked; `*.rds` / `*.parquet` gitignored). The rung fits its model on its train documents as before and uses the stored table **only when the stored model is the same model** (equal hash of the train frequencies and parameters), otherwise it computes the splits (same result; tested: identical predictions with and without the table). Norway: the split rung's fit takes 36 s in the harness ("split table stored"); on dev the whole rung (fit + predict) 49 s instead of 2,873 s (plain stemming: 31 s); dev results unchanged (0.3632, same CIs).
- **Found on the way:** `scripts/11b_layer_rungs_dev.R` takes its valid classes from the train split (core 359,559 records), the harness and `layer_train_core` from the test truth (359,557): two records of a class that does not occur in test. Not changed now (the reported dev results were made this way); the dev script therefore computes the splits instead of using the stored table. To align when the dev script becomes part of the design screen (task 13).
- **Disclosure:** the speed check above ran the split rung through the full harness once (`runs/20261023_191451_54b7f4`, `--regression`, not counted in the lockbox), which evaluates on the locked test set; its test figure is not used anywhere. Speed checks belong in sample mode.

## Lockbox rule — the regression loophole closed (after task 11, branch `lockbox-promotion`)

- **Why:** the task-11 speed check ran a non-promoted rung through the full harness with `--regression`, which reads the locked test set without counting (disclosed above). `--regression` was meant for the gates only.
- **Rule (`lockbox_check()` in `R/run_benchmark.R`, before any data is read):** a full run is either a **regression** — allowed only for a method with a reference run in `tests/reference` (read from the code root: M0a, M0b, M3, M1_stem, M2a_full and the six newer ladder rungs; the ESCO parity runs use only these methods) — or a **promotion**, which requires `promote = "<reason>"` (CLI `--promote "<reason>"`, GUI: the reason field on the Benchmark tab; a full run without it is refused there with a notice). A promotion is logged with scope `"promotion"`, `what` (subsample / full_valid) and the reason, and counts in the lockbox (`rv_lockbox`); `--regression` and `--promote` exclude each other. Anything else is refused with a pointer to sample mode or dev. Tested in `test-lockbox.R` (refusals leave no run folder and no lockbox line; the CLI refuses before a run starts; promotions are logged and counted, regressions are not). Fixture tests that run non-reference rungs in full mode now pass `promote = "fixture test"`; CLAUDE.md updated.
- **Open point for task 13 — dev script vs harness, valid classes:** `scripts/11b_layer_rungs_dev.R` takes the valid classes from the train split (train core 359,559 records); the harness and `layer_train_core()` take them from the test truth (359,557) — a difference of **2 records** of a class absent from test. The reported dev results were made this way; the two are aligned when the dev script becomes part of the design screen (task 13).

## Task 12 part A — batches and sampling designs (branch `task12-partA`)

- **Reviewer decisions on the plan (2026-10-24):** (1) the acceptance test that reads test labels to validate the estimator is a look at the test set: its own lockbox scope `audit-validation`, counted (part D). (2) Four purposes; `eval` folded into `audit` (population, or the test split when everything is labelled) — noted in the spec. (3) Batch manifests and label files are tracked in git (provenance, not regenerable), labels as append-only small files read as one dataset; coders are pseudonymous ids (`coder_01`…) in the repository, real names only in the local user setting `coder_names` (the repository is shared in WP10). (4) Train batches on Norway use cross-fitted scores (2 folds) as their own run; "scores on training data are out-of-fold" is now a rule in CLAUDE.md. (5) The coder test runs on the reference machine; coder identity via a login field on the card, defaulting to the Settings user (part B).
- **Batch object (`R/labelling.R`):** id, project, purpose, the uses the purpose allows, design (kind, parameters, seed, planned / expected / realised size), score source, mode, round, units (pi, stratum, records), coders, overlap, gold share, codebook version (default: hash of the skeleton), created by / at; files `manifest.json`, `units.parquet` (with `weight = n / pi` when pi is stored), `assignments.parquet`, `events.jsonl` under `labels/<project>/batches/<id>/`. Never overwritten: the manifest carries the files' sha256 and `batch_read()` refuses a changed file; status changes are appended events. Purpose rules: blind forced for audit, gold and synthetic-review (any other mode is refused); an audit needs pi in (0, 1] for every unit; a train batch never carries pi or a weight; a gold set comes from a FINISHED audit (pi kept) or is hand-picked (no pi); a synthetic layer version gets one review batch. Every audit is fresh: units of earlier audit and gold batches are excluded from the frame; train batches exclude every unit already in a batch.
- **Sampling designs (`R/sampling.R`), on the unit table, weight w = n_records / pi (Hajek):**
  - **Stratified by predicted class** with a minimum per class; allocation proportional to the stratum's record mass (largest remainder; at least the minimum, at most N_h), shared by the draw and the size advice. **Within a stratum proportional to size** (pi = min(1, c_h · n_records), Poisson sampling, exact pi) — a deviation from "stratified" as plain SRS, chosen because Norway's test units range from 1 to 1,496 records (11 units hold 5.5 % of the records; 99 % have ≤ 3): an audit of 1,200 from M3's predictions has design effect **7.03** with equal-probability units (half-width ±7.1 pt) and **1.74** proportional to size (±3.7 pt). SRS within strata stays available (`pps = FALSE`; pi = n_h / N_h exactly).
  - **Threshold-weighted:** pi = 1 below the routing threshold t; the remaining budget above t proportional to n_records × g(s), g falling linearly from 1 at t to g_min (0.05) at score 1; Poisson sampling. When the target is smaller than the units below t (Norway, M3, t = 0.8, 1,200), one scale for all units (pi > 0 everywhere, so the estimator stays unbiased) and `pi_one_below_threshold = FALSE` is recorded: ±5.5 pt, design effect 3.71.
  - **Targeted train designs:** uncertainty (smallest margin top-1 − top-2, or closest to a threshold), disagreement between two score sources, rare predicted classes, random; combined by shares, filled in that order without replacement; no pi.
  - **Size advice:** expected half-width 1.96·√(p(1−p)/n_eff), n_eff the Kish effective size of the expected sample (Σπw)²/Σπw², overall and per class (only for classes with ≥ 10 expected units; the number of classes below is reported — a half-width for 0.2 expected units is not a number).
  - Tested on a synthetic frame: exact pi per design, allocation sums, pi = 1 below t when the size allows, Hajek estimator unbiased over 300 draws (SRS and PPS), PPS has the smaller design effect.
- **Assignment:** coders from `labels.coders`; an overlap fraction is coded by two different coders; gold items (from finished audit / gold batches) mixed in per coder, flagged; a queue per coder in random order.
- **Out-of-fold scores (`R/crossfit.R`, `scripts/12a_crossfit.R`):** k folds **by unit** (identical texts never straddle folds), stratified by the unit's label; fold j predicted by a model fitted on the others; tuning on dev as in the harness; test never read (no lockbox line; tested); stored under `runs/crossfit/<id>/`. Norway, M0b, sample 10,000: 9,373 records / 8,383 units, 66 s.
- **Batches tab (`R/mod_batches.R`):** batch table (purpose, design, size · records, coders · overlap, agreement — from part C, status), New batch with the four purpose cards in plain language, design per purpose (score source = the project's full runs for audits, its cross-fit runs for train batches), live size advice, coders (display names from the local setting), overlap, gold share, Create as a job via `batch_from_spec()` (one entry point for GUI, scripts and tests); iteration panel placeholder. i18n en/nl/de.
- **Norway and ESCO without a code change:** score sources (Norway 140 full runs, ESCO 24), frames (Norway M3: 87,405 units / 99,874 records / 79 predicted classes in 3 s; ESCO 739 / 741), size advice. No real batch was written: batches are tracked provenance; the first real batches are the coder test's.
- **Full cross-fit on Norway (after the part-A merge):** M0b_tfidf_logreg, 2 folds by unit over the whole train core: 359,557 records / 301,420 units, **3,721 s** (folds 2,115 s and 1,570 s; each fold tunes C on dev as in the harness), run `runs/crossfit/20261024_033744_2d3116` (local, gitignored with runs/). Out-of-fold frame: median top-1 score 0.62; 52,874 units have a margin top-1 − top-2 below 0.1 — the pool for uncertainty batches. Test never read.

## Task 12 part B — the coding card, label provenance, pools, the `coding` purpose (branch `task12-partB`)

- **Reviewer decisions on part A (2026-10-24):** (1) PPS within strata is the audit default; SRS is an option, with its design effect in the advice. (2) Minimum per class 5 by default; the advice shows the half-width with and without the minimum. (3) A fifth purpose `coding`: manual coding of routed records (score < t), no probability sample, never a quality figure, labels go to the reference set and the train pool, mode free (suggestions allowed and recorded). The audit frame is the auto-coded part (score ≥ t); "pi = 1 below t" is dropped as an audit rule. Spec (`spec_scherm3_labelen.md`) and CLAUDE.md v2 rule 3 updated.
- **Audit population (`audit_population()`):** with a threshold, units with score1 ≥ t; without one, the whole frame (a project that does not route audits everything). The threshold design is now pi ∝ n_records · g(s) on that part only (g = 1 at t, linear to g_min = 0.05 at score 1); it refuses a frame with scores below t. The design records `population_units`. The part-A figure "±5.5 pt, design effect 3.71" (whole frame) is superseded.
- **Norway, M3 full run `20261023_174449_a87597`, t = 0.8, 1,200 units, p = 0.5 (worst case), advice only, nothing drawn:** frame 87,405 units / 99,874 records; auto part 47,551 / 58,144; routed 39,854 / 41,730. Stratified PPS: ±4.8 pt (deff 2.87) with min 5, ±4.6 pt (2.69) without; stratified SRS: ±8.6 pt (9.23) / ±8.3 pt (8.61); threshold design ±5.6 pt (3.91). The design effect on the auto part is higher than on the whole frame (1.74) because the large units concentrate there. At an accuracy near 0.9 the half-widths are about 0.6 × these.
- **`coding` batches (`design_coding()`):** the routed units, largest first (record mass first, so a capped batch covers the most records), excluding units already in a batch; pi and weight NA; mode free (default suggestions-first).
- **Label store (`R/label_store.R`):** one small parquet per label, `labels/<project>/labels/<batch>/<label_id>_<coder>.parquet`, tracked in git, read as one dataset. Append-only: a coder labels a unit once per batch (a correction is a new batch, part C adjudication); assignment, mode and status rules checked on write. Every field filled (`LABEL_FIELDS`; "n/a" where a field does not apply, never NA): label id, batch, purpose, mode, round, unit, coder, time, codebook version, status (coded / cannot_code / ambiguous / accepted / rejected / edited), label, target-level label, secondary label, comment, via (suggestion / search_lexical / search_semantic / reference / drilldown / given), the suggestions shown with rank and score, their source, chosen rank, first choice (decide-first), changed-after-suggestion, prior knowledge (suggestions-first), duration, overlap/gold flags, edited text. "Later" is an event in the batch's `events.jsonl`, the unit moves to the end of the queue. Coders see only their own labels.
- **Three modes:** blind (the suggestion block is absent from the HTML, not hidden — tested), decide-first (the own choice is saved as `first_choice` before the suggestions appear; the final label after), suggestions-first (the label is marked `prior_knowledge`). Blind is forced for audit, gold and synthetic-review.
- **Pools:** gold = audit + gold labels (measurement only); train = train + coding + accepted/edited synthetic texts. Reusing audit labels for training is an explicit option with a warning ("can no longer serve as a quality figure"), not the default.
- **Search without LLM calls:** lexical tf-idf over the project's stored, seen class layers (Norway: titles + notes includes + keywords, 623 codes, 0.7 s; ESCO: titles, 420 codes, 0.1 s); semantic = mean of cached word embeddings against the cached concept vectors (no call: words not in `cache/llm/embed` are reported, not embedded); reference set = labelled **train-split** units only (tested: a test-only text is never found). Norway reference index: 356,915 train units, 44 s to build (once per session in the card).
- **Login on the card:** a coder select (pseudonymous ids), defaulting to the id whose local display name equals the Settings user.

## Task 12 part C — quality of the labels (branch `task12-partC`)

- **Reviewer decisions on part B (2026-10-26):** (1) the reference index is a stored preprocessing artefact (declares, hash of the train units); the card reads it and never builds it. (2) Search: lexical on top, semantic below; a real sentence embedding per query is a later option under the production policy. (3) Find where the "00" concept vector comes from and exclude non-classes from concept vectors and suggestions. (4) No ". " when a text already ends in a full stop. (5) The LLM as an extra rater on the fixture, ≤ 50 calls with gpt-4.1-nano, permission after the token estimate; `classify_rag_v1.0` may name the class list and says so in the file.
- **Outcome compared:** target level; coded → its target code; ambiguous → the target code when the coder gave one, otherwise `<ambiguous>`; cannot code → `<cannot_code>`. (Part B wrote `n/a` as the target of an ambiguous label that carried a code; fixed in `label_write`.) Only human labels are coders; gold items mixed into a batch count for the gold-item score, never for the batch's agreement or final labels.
- **Coefficients (`R/agreement.R`):** Cohen's κ per coder pair on the units both coded; Krippendorff's α nominal for any number of coders with missing values (units with one value are not pairable). Tested against hand-computed values and Krippendorff's published nominal example (2011, four coders, twelve units): **α = 0.743** reproduced.
- **Adjudication:** a disagreement (two or more coders, different outcomes) is decided by a third coder (refused if they labelled the unit) or by a decision; every adjudication is a new file `labels/<project>/adjudications/<batch>/<unit>_v<k>.json` (tracked), the latest version is in force, earlier ones are kept. **Final labels:** adjudicated > agreed > single; otherwise "disputed" with no final label. The gold reference = final codes of audit and gold batches.
- **Coders over time:** per coder × batch (by creation time): labels, agreement with the other coder on overlap units, gold-item score, seconds per label, shares cannot code / ambiguous. **Ambiguity per class:** workbench labels by the unit's predicted class, and the register labels of the unit table (train): share of units whose records carry more than one target class and the record-weighted label entropy. Norway: 86 classes in 3.4 s; highest entropy 64 (9,226 units, 8.8 % mixed, 0.45 bits) after the 2-unit class 12. **Anchoring effect:** agreement with the gold reference of labels on gold units outside their own batch, blind versus suggestions visible; shown only when both exist.
- **"00" (decision 3):** the concept vectors come from `embed_concepts()`, which takes every target class of the titles layer, including "00" Uoppgitt (it is in the skeleton; `eval.exclude_divisions` was never applied there). Fixed **in the labelling consumers only**: class search (lexical index, semantic hits), suggestions (filtered before the top 5) and the rater's candidates drop the project's non-classes (`.non_class`, from `eval.exclude_divisions` / `labels.exclude_codes`). Norway semantic search for "utleie av anleggsmaskiner": 28, 00, 33 → 28, 33, **77**, 29, 27; lexical index 623 → 622 codes. **Not changed:** `embed_concepts()` itself — it also feeds `layers_embed_build()` (the "other" contrast) and `weighting.R`, i.e. the engine; changing it alters the embedding-layer builder and needs the full gate. Open point for the reviewer.
- **Text join (decision 4):** `.join_texts()`: empty and repeated role texts skipped; ". " only when the text before does not end in a sentence mark. Used by the card and the reference set.
- **Reference index (decision 1):** `reference_index_build()` writes `data/processed/<p>/prep/reference_index.rds` + `.json` (version, hash of `units_train` + `labels_train` + roles + stemmer + locale, sha256 of the rds, declares, size, seconds); `reference_index_load()` returns `ok` / `not_built` / `stale` / `changed` and never builds; the card shows the status, the Batches tab and `scripts/12b_reference_index.R` build it (as a job in the GUI). Norway: 356,915 train units, 44,826 terms, **67.7 s** to build, 91 MB, **5.9 s** to load; ESCO: 2,270 units, 1.0 s. `--sample` builds in memory only and never stores (Norway 10,000 units: 7.8 s).
- **The reference set grows with validated labels** (item 13): final codes (single / agreed / adjudicated) of human labels on real units join the search, marked with round and purpose — **never a label of a test-split unit, under either information policy** (evaluation leakage; tested for research and production). The same guard now applies to the **train pool**: labels of test-split units are left out with a warning and counted (`test_split_excluded`). Consequence: while the population is the test split (everything labelled, as on Norway), `coding` batches — drawn from the test split's routed units — cannot feed the train pool or the reference set. Open point for the reviewer.
- **The LLM as an extra rater (`R/llm_rater.R`, `prompts/classify_rag_v1.0.md`):** codes the overlap units of a batch (not gold items), blind; candidates = target classes of the lexical hits (up to 8) plus the classes of the 3 most similar train reference texts, the full list when fewer than 3; JSON schema with the candidates as an enum plus "none"; cache first (`cache/llm` in the code root); a hard call budget; invalid answers counted and listed, never written or filled. Its labels are rater `llm:<model>` (via `llm`, the reason in the comment) and never enter a pool, a queue, a final label or the reference set (tested). The report compares the LLM with **blind** human labels only (blind batches; a decide-first coder's first choice) and with agreed / adjudicated final labels; coder–coder κ/α next to it. The GUI estimates first (calls, cached, tokens, list price) and runs only on a second click, as a job.
- **LLM–coder disagreement as a train design:** component `llm_disagreement`: train units (out-of-fold frame) whose top-2 predicted classes form a class pair on which the LLM and a blind coder disagreed, smallest margin first.
- **Fixture estimate (0 calls made so far):** `scripts/12c_llm_rater_fixture.R`, simulated coders (coder_01 = register label, coder_02 = 20 % replaced, seed 12; declared in the script and the result), audit batch with 100 % overlap: the fixture's test split has **31** units → 31 fresh calls, ~10,947 input + 1,860 output tokens, gpt-4.1-nano at list price $0.10 / $0.40 per Mtok ≈ **$0.002**. Warning: **30 of 31** units find their own text among the retrieved train examples (the fixture repeats texts across splits), so on the fixture the rater largely performs a lookup.
- **Reviewer decisions on part C (2026-10-28):** (1) permission for 31 calls with gpt-4.1-nano on the fixture (≈ 12.8k tokens). (2) **RAG rule, general (CLAUDE.md):** a retrieved example is never identical to the text being coded — `rag_drop_identical()`, after the project's normalisation (`proj_normalise_text`: NFC, case, whitespace, trailing punctuation); for every RAG prompt, also in task 13. With the rule the fixture estimate is 31 calls, ~10,772 + 1,860 tokens, and **0 of 31** units see their own text (was 30 of 31). A first version of `rag_drop_identical` compared the column with itself inside `[ ]` and dropped every example; caught by the new test before any call. (3) Coding batches on a fully labelled population are accepted with the notice "no unlabelled population; coding labels are not added to pools" (`CODING_NO_POPULATION`, in the manifest as `source.pools = "none"`, on the form and on the card); an unlabelled fixture population follows in task 15. (4) Non-classes out of `embed_concepts()`: its own engine part with the full gate at the start of task 13.
- **The approved run failed (2026-10-28):** `scripts/12c_llm_rater_fixture.R --run --max-calls 31` sent 31 requests; every one returned **HTTP 404 "The model `gpt-4.1-nano` has been deprecated"**. 0 prompt and 0 completion tokens reported by the API, 0 labels written, nothing cached. The model still appears in `GET /v1/models` for this key (as does `gpt-4.1-nano-2025-04-14`); the chat endpoint refuses it. No other model was tried (the permission names the model). **Fix:** the rater now stops at the first HTTP or transport error (`aborted`, the remaining units `not_rated_aborted`; tested) instead of repeating a request that cannot succeed.
- **Reviewer decisions (2026-10-29):** (1) gpt-4o-mini for the 31 fixture calls. (2) Commit 45dc44f1 (author e-mail not the Claude identity) stays; no force-push, no rewritten history; new commits under the Claude identity. (3) **gpt-4.1-nano is deprecated at the chat endpoint while it is still in `GET /v1/models`** (HTTP 404 on every chat call, 2026-10-28). The cached synthetic examples of task 11 (made with it) stay valid: they are cached content with their provenance, a deprecation does not change them; a regeneration would be a new layer version with another model. Settings: "Test connection" **already** makes one minimal chat call with the chosen model (`llm_test_connection`: the model list, then a JSON-schema chat call; Settings shows "test failed" with the provider's message), so a deprecated model shows there and not first in a run; a mocked test now pins that case (listed model, chat 404 "deprecated" → failure with that message). Nothing else to build.
- **LLM rater on the fixture (gpt-4o-mini, 2026-10-29), `scripts/12c_llm_rater_fixture.R --run --max-calls 31`, record `runs/llm_rater/20261029_080109` (local, runs/ gitignored):**
  - Audit batch of the fixture's test split, 31 units, 100 % overlap; RAG rule active (0 of 31 units see their own text).
  - **API:** 31 calls, **10,109 prompt + 584 completion tokens** (estimate was ~10,772 + 1,860: the output rule of thumb of 60 tokens per answer is 3× too high for this schema), 32.3 s, model `gpt-4o-mini-2024-07-18`, two system fingerprints (`fp_fd3020c6f0`, `fp_b11ef98e16`) within one run; list price ≈ $0.0019. **0 invalid answers**, 0 "none". A rerun: 0 calls, 31 cache hits.
  - **Against the register labels:** LLM **31/31 (100 %)**; coder_01 31/31 (it IS the register label, by construction); coder_02 22/31 (71.0 %, by construction ~20 % replaced).
  - **LLM–coder next to coder–coder (blind labels):** LLM–coder_01 100 %, κ 1.000; LLM–coder_02 71.0 %, κ 0.667; coder_01–coder_02 71.0 %, κ 0.667, Krippendorff α 0.671.
  - **Read with care:** the fixture is easy (8 classes with distinct titles, short templated texts) and **15 of 31** units still get a retrieved example that *contains* their whole text plus a purpose clause (e.g. "Legetjenester." → example "Legetjenester. Formaal: Legetjenester."), which the identical-text rule does not catch. The 100 % says the pipeline works end to end, not how good the LLM is as a rater; the simulated coders make the coder figures constructions. No real data was sent.

## Task 12 part D — the iteration loop (branch `task12-partD`)

- **Reviewer decisions on part C (2026-11-02):** (1) the RAG rule is wider: a retrieved example is dropped when, after normalisation, one text contains the other, in either direction (identical included) — `rag_drop_identical()`, CLAUDE.md. On the fixture: 0 of 31 units keep a near-duplicate (was 15 under the identical-only rule). Consequence: all 31 fixture prompts change, so the gpt-4o-mini results of part C (31/31 against the register) belong to the narrower rule; a rerun would be 31 new calls (estimate ~10,561 + 1,860 tokens) and was **not** made (no permission). (2) Provider fingerprints are stored **per call** (the rater's cache record and the run's `per_call` table; synthetic generation counts them over its cached records) and every LLM-run report shows the number of distinct fingerprints: `fingerprint_summary()` (distinct, ids, answers, answers without one) in the rater's cost record and run list (Batches tab), the synthetic layer's cost record, the text-enrichment layers' cost record (from `model_digest`) and the class-layer table. The 31 part-C cache records predate the field: their run record lists two fingerprints, which call had which is not recoverable.
- **Estimator (`R/rounds.R`):** the unit is the sampling unit; weight = records / π; the point metrics are the harness's own `compute_metrics()` (weighted) on one row per unit (or per unit and truth when a unit's records carry different labels) — the Hájek ratio estimator of the record-level accuracy, metrics code shared. The 95 % interval comes from the linearised variance of the ratio under Poisson sampling, V = Σ(1−π)((y − R x)/π)² / (Σ x/π)², y = correct records, x = records with a valid class; a threshold inside the audit population is a domain (y = x = 0 outside). Units without a prediction (abstentions) are errors, as in the harness. Tested: equal to a hand computation and to the shared accuracy; on a synthetic population of 3,000 units, 150 stratified-PPS draws of 300: unbiased within MC error, coverage within (0.88, 0.995), mean SE / SD within (0.8, 1.25).
- **`evaluate_on_audit(cfg, root, run, audit)`:** audit batches only (a train, coding or hand-picked gold batch is refused: "its labels never enter a quality figure"); human final labels (agreed / adjudicated / single); disputed and unlabelled units are counted and left out; "cannot code" / "ambiguous" without a code are not a class and are reported as an estimated share; valid classes = the run's own (`eval_metrics.json`). Never reads the locked test labels (no lockbox line; tested). A run other than the audit's score source may be evaluated on the same audit (π is design-based); the domain stays the source run's auto-coded part.
- **Rounds (`labels/<project>/rounds.json`, tracked, append-only; `round_add`):** per round the run, the audit (units, labelled, disputed, population), the threshold used (from the audit's population, `score >= t`), the quality there with its interval, the coverage at that threshold (records of the run's test frame with score ≥ t), the threshold chosen on this audit (the smallest audit score whose estimate reaches `labels.rounds.target_accuracy`, default 0.95 — it can only lie at or above the audit's floor), the coverage there, and the check of the previous round's chosen threshold on this fresh audit: **confirmed** (CI above the target), **consistent** (CI contains it), **rejected** (CI below it), or *not measurable* (below this audit's population). Labels spent = human labels in the store at that moment. The audit is set to `locked`. **Rules (tested):** only an audit batch; complete (every non-gold assignment labelled); fresh (not used in an earlier round and no unit of an earlier round's audit); earlier rounds unchanged; the locked test set never read (`test_labels_read: false`).
- **Stop rule (`rounds_status`):** stop: budget (human labels ≥ `labels.rounds.budget`); stop: target (lower bound at the threshold used ≥ target and the previous threshold not rejected); stop: no gain (the last two estimates differ by less than the latest half-width and coverage did not grow); otherwise continue. The learning curve is the round table (quality against labels spent); the panel also shows the gain per 1,000 labels of the last round.
- **Iteration panel (Batches tab):** the latest round in the mockup's two lines (threshold, accuracy in the auto-coded part with interval, coverage, previous threshold check; labels spent of budget, gain per 1,000 labels, stop-rule state), the round table, and *Close a round* (a fresh audit not yet used, the run measured). i18n en/nl/de.
- **Acceptance test (`scripts/12d_audit_validation.R`, 2026-11-02, scope `audit-validation`, counted: one line in `runs/lockbox_access.jsonl` with the reason, logged before the test labels were read; nothing written to `labels/`):** Norway, M3 run `20261023_174449_a87597`, an audit of 1,200 units drawn from the test split (stratified by predicted class, minimum 5, PPS within strata, seed 1), "coded" with the register labels, the estimator above against the exact accuracy of the population (all 99,874 predicted test records, the run's 83 valid classes):
  - **whole test split:** exact **0.7280**; the seed-1 audit (1,189 units) **0.7561 [0.7307, 0.7815] — the interval MISSES the reference** by 0.27 pt. Over 200 further draws (seeds 2–201): **coverage 0.950**, bias +0.0020, mean SE / SD 1.04. The pre-specified single audit is one of the ~5 % that miss; it was not redrawn. The run's harness figure (eval subsample of 10,000) 0.7214 [0.7117, 0.7308] contains the exact 0.7280.
  - **auto-coded part, score ≥ 0.8** (47,551 units, 58,144 records): exact **0.9018**; the seed-1 audit (1,198 units) **0.9004 [0.8831, 0.9177], contains the reference**; 200 draws: coverage 0.925, bias +0.0007, mean SE / SD 0.93 — the interval is slightly too narrow here (MC standard error of a coverage of 0.95 over 200 draws ≈ 1.5 pt, so 0.925 is ~1.6 SE low).
  - Fixture dry run of the script first (20 units, 50 draws; its lockbox line went to the fixture's temporary root).
- **Gates part D = end of task 12 (branch `task12-partD`, 2026-11-02):** offline suite **3,481 expectations, 0 failed, 0 errors, 0 skipped**; `test-gui-parity.R` 28, 0 failed, none skipped; full gate **166 checks, 0 failed** (all methods and ladder rungs byte-identical / within D-C1); ESCO (`--full --regression`): M0a 0.0918, M1_stem_maxcode 0.3509, M0b 0.6100 = documented; M2a_full_maxcode refused with LAYER LOCK, as documented since task 11 (ESCO LLM layers discarded, regeneration pending). 0 LLM calls in part D.

## After task 12 — reviewer decisions (2026-11-03) and the fixture rater under the wider rule

- **Decisions:** (1) rerun of the fixture rater under the containment rule: permission for 31 calls gpt-4o-mini. (2) The coverage of 0.925 in the auto-coded part (SE/SD 0.93) is repeated in task 13 with 1,000 draws and compared with a bootstrap variant; if the underestimate persists, the more conservative interval becomes the default. (3) Start of task 13, before its plan, as its own engine part with the full gate: (a) non-classes out of `embed_concepts()`; (b) the ESCO LLM layers regenerated as v0.3 — permission for ≈ 420 calls gpt-4o-mini, token estimate first; the new layers go through the inspection (20 examples pasted) and become the test case for the relatedness weighting in a second language. (4) `bouwplan_v2.md` and `docs/design/vergelijking_openml_automl.md` belong to task 13 and are read before its plan. Remote URL updated to `JeldrikBakker/DaBling_Classification`.
- **Fixture rater, gpt-4o-mini, containment rule (2026-11-03), record `runs/llm_rater/20261103_215128`:** estimate 31 calls, ~10,561 + 1,860 tokens; **API: 31 calls, 9,817 prompt + 595 completion tokens**, 33.0 s, 0 cache hits, **0 invalid**, **1 distinct fingerprint** (`fp_d657ac4213`, 31 of 31 answers carry one); 0 of 31 units see their own text or a text containing it. **LLM vs register 20/31 (64.5 %), 9 "none"** (part C under the identical-only rule: 31/31). LLM–coder_01 64.5 % κ 0.610; LLM–coder_02 38.7 % κ 0.328; coder_01–coder_02 71.0 % κ 0.667 (simulated coders, as before).
- **Why (diagnosed with the rebuilt prompts, 0 calls):** the candidate list is the classes of the lexical hits plus those of the 3 most similar train examples (the full list only when fewer than 3 examples remain). On the fixture the train examples of a unit's own class are exactly its near-duplicates, which the rule now drops; the remaining 3 examples are unrelated, and the fixture titles share no words with the texts, so the correct class is not offered. Correct class among the candidates: 21 units → **20 agree**; not among them: 10 units → 0 agree (8 "none", 2 another class); the 4 units that got the full list all agree. The 31/31 of part C was therefore largely carried by the near-duplicate examples (a lookup), as suspected then. **Open for the reviewer:** the candidate set should not depend on examples alone — e.g. always add the source run's top-k classes, or the full list when the project has few classes. Not changed (engine, needs a decision).

## Task 13 part 0 — non-classes out of `embed_concepts()`; ESCO LLM layers v0.3 (branch `task13-part0`)

- **(a) Non-classes.** The rule "a code the project excludes (`proj_exclude`, Norway "00" Uoppgitt) is not a class" moved from `label_store.R` (`.non_class`) to `R/project.R` (`proj_non_class()`, in every declared set via `METHOD_BASE_FILES`); `embed_concepts()` applies it, so a non-class gets no concept vector: it is never the "other" class of the contrastive selection, never a relatedness target and never a semantic-search hit (the extra filter in `class_search_semantic` is now redundant and removed). Where "00" came from: Norway's code list (Klass titles) contains "00 Uoppgitt"; the stored Norwegian `embeddings` v1 has **87** concept vectors **including 00**; with the fix 86. Tested (`test-layers-b.R`: a "00" title added to the fixture's code list — the fixture's own list has none).
  - **Consequence for the stored Norway `embeddings` v1 (not rebuilt, 0 calls):** an in-memory rebuild from the cache only (2,802 of 2,802 inputs cached) changes 36 (class, term) pairs (776 → 801 selected; 765 in both): 26 classes get a different term set, class 07 gets terms for the first time; 344 of 623 code texts change (180 only in term order). No gated rung uses this layer (the embeddings and relatedness rungs are label-derived, not in the gates). A rebuild would be `embeddings` v2, unseen — **reviewer decision**; the relatedness weighting already filtered to valid classes and is unchanged.
- **(b) ESCO LLM layers v0.3 (permission: ≈ 420 calls gpt-4o-mini, estimate first).**
  - **Built:** a provider-generic path in `R/class_enrich.R` (`class_enrich_v3_inputs/_neighbours/_plan/_estimate/_run`) through `llm_chat` (the project's external policy enforced; refused before any request otherwise, tested), the provider-generic cache key, fail fast on HTTP errors, invalid answers counted and left empty (never filled, never cached), per-call fingerprints and tokens, a per-call log written at once (`calls.jsonl`, added after the first session was stopped without one), and a per-code language check (textcat, the health map). Prompt `prompts/class_enrich_v0.3.md`; script `scripts/13a_class_enrich_v03.R` (estimate / `--run --max-calls` / `--apply`). The Ollama v0.1/v0.2 path and its cache keys are unchanged. Layer source records the enrichment's own model and prompt (`classification.enrich_model`, `enrich_prompt`; Norway has neither, so its source is unchanged).
  - **v0.3 against the review of v0.2:** output language from the config in every field and checked afterwards; "typically 5 to 15 keywords", no upper bound as a target; the **neighbouring codes** shown (the other codes of the class; when the class has fewer than 3 others, the codes sharing the parent prefix — generic for prefix-coded hierarchies; at most 30; ESCO median 13); `excluded` mandatory (≥ 1), each entry `{text, code}` with the code restricted by the schema to the neighbour list.
  - **Estimate:** 420 calls, ~234,563 input + 105,000 output tokens, list price ≈ $0.098. **Actual (API):** 420 answers for 420 codes, **269,435 prompt + 66,140 completion = 335,575 tokens** (input 15 % above the 4-chars rule, output 37 % below the 250-token guess); **0 invalid** in the recorded session; **3 distinct fingerprints** (`fp_a61d6793b9`, `fp_d3b38c8dc1`, `fp_fbfbfe4157`). **Two sessions:** the first was stopped after 10 minutes by the background time limit I had set (not an error), after 286 answers had been cached; it left no record of its own (no cost file, no per-call log), so invalid answers in it — which are neither cached nor kept — are **not measurable**; the second session made the remaining 134 calls (256 s, 0 invalid, 2 fingerprints). Calls in total: 420 + the unknown number of invalid answers of session 1 (the cap of 420 fresh calls was per session; the second session's cap was 134). Record `runs/class_enrich_v03/esco_isco_20261103_222005/` (local). `config/esco_isco.yml` now points at `class_enrich_v0.3.parquet` with this cost record.
  - **Stored (Apply layers):** `llm_keywords` v2, `llm_typical` v2, `llm_excluded` v2 — **unseen**; examples: `docs/task13_part0_esco_isco_layer_examples.md` (20 per layer, `set.seed(1)` from the manifests). The ESCO M2a rungs stay refused with LAYER LOCK until a version is marked seen.
  - **Findings (for the review):**
    - Language: textcat on the typical descriptions 419 of 420 English; the one "romanian" (2212) is English on reading — a textcat error. Layer-level check: keywords 88 %, typical 100 %, excluded 76 % English (textcat on short title lists).
    - **Keywords cluster at the top of the range:** 197 of 420 codes have exactly 14, 27 have 15, the median is 14 (min 5); "typically 5 to 15" is read as a target. 45 codes start with their own title; 53 phrases occur in ≥ 5 codes ("customer service" 30, "quality control" 27, "data analysis" 16, "technical support" 14, "data entry" 14, …): generic job-ad vocabulary.
    - **`excluded` is degenerate:** **1,875 of 1,911 entries (98.1 %) are the verbatim title of the neighbour they name**, and in 396 of 416 comparable codes every entry is (4 codes skipped: an exclusion text contains "; "); 129 of 420 codes exclude every neighbour. As negative evidence this is the neighbours' title layer again, not "easily confused" wording. Cause: the prompt asks for "a short phrase naming occupations that … belong to a neighbouring code" — which the neighbour's title answers. Options: drop `text` (the exclusion is the code, and the negative evidence is the neighbour's own seen layers), or ask for the confusable wording as it would appear in a register text and reject a text equal to the neighbour's title (a v0.4 = 420 calls).
- **Gates part 0 (branch `task13-part0`, 2026-11-04):** full gate **166 checks, 0 failed** (all methods and ladder rungs byte-identical / within D-C1; the engine changes do not touch any gated rung); ESCO (`--full --regression`): M0a 0.0918, M1_stem_maxcode 0.3509, M0b 0.6100 = documented; M2a_full_maxcode refused with LAYER LOCK (`llm_keywords_v2` unseen — the new v0.3 layers await the reviewer's inspection); offline suite **3,587 expectations, 0 failed, 0 errors, 0 skipped** (rerun after a fix to `test-class-enrich-v3.R`, which did not source the engine in the first run: 5 errors there, all others green); `test-gui-parity.R` 28, 0 failed, none skipped. LLM calls in part 0: 31 (rater, approved) + 420 answers (ESCO v0.3, approved; plus the unmeasurable invalid answers of session 1).

## Task 13 part 0b — reviewer decisions on part 0 (2026-11-05) carried out (branch `task13-part0b`)

- **Decisions:** (1) exclusions: keep only the codes as a **neighbour map** (code → easily confused codes), the texts are dropped; the negative evidence comes from the neighbours' own seen layers; the map is the basis of the top-2 tie-breaker and of the relatedness pairs in task 13; no v0.4 run, 0 calls. (2) ESCO `llm_typical` v2 seen; `llm_keywords` v2 seen with recorded caveats (197 codes at exactly 14; generic phrases in 27–30 codes) — the relatedness weighting is the intended remedy, ESCO becomes the second-language test; keyword prompt v0.4 defined without any number, not run; ESCO M2a back in the ladder. (3) Rater candidates: the source run's top-k (k = 10) plus the classes of the retrieved examples, deduplicated; the full list for projects with ≤ 20 classes. (4) Norwegian embeddings rebuilt as v2 without "00" (0 calls), term differences shown, then seen; v1 stays stored. The two-session run of part 0 is accepted (`calls.jsonl` per call is the fix).
- **Design rule for task 13: candidate generation is recall first.** On the fixture the LLM rater agreed with the register in **20 of 21** units whose correct class was among the candidates and in **0 of 10** whose correct class was not (task 12 / part 0 diagnosis). A downstream step that chooses among candidates (the LLM rater, a re-ranker, a tie-breaker, the RAG pipelines of task 13) is bounded by the recall of its candidate set; candidate sets are therefore built for recall (the source run's top-k, the full list when it is short) and their recall is reported next to the step's accuracy.
- **(1) Neighbour map (`R/layers.R`):** new layer kind `neighbour_map` (`LAYER_STRUCTURAL`), id `llm_neighbours`, built by `layers_build()` when the enrichment table has `excluded_codes_text` (v0.3 and later); content text = the neighbour codes joined by "; ", one row per code. When the table has those codes, `llm_excluded` is **no longer built** (Norway's v0.1 table has no codes: its `llm_excluded` is unchanged). Never class text and never negative text: `layer_compose()` refuses it; it is read only through `layer_neighbour_map()` (pairs code, neighbour, class, neighbour_class; unknown codes and self-references dropped), which applies the seen lock. Inspection of its own kind: pairs, unknown codes, self-references, neighbours per code, symmetric share, same-class share, 20 examples with the neighbours' titles. i18n `kind_neighbour_map` (en/nl/de). **ESCO `llm_neighbours` v1 stored, unseen:** 420 codes, 0 empty, 1,942 pairs, 0 unknown codes, 0 self-references, neighbours per code 1/3/10/25 (min/median/p90/max), **symmetric share 0.592** (A names B and B names A), same-class share 0.985; examples `docs/task13_part0b_esco_isco_neighbour_map_examples.md`. Consequence: the ESCO rung `M2a_full_neg_maxcode` (not selectable, not gated) now finds no `llm_excluded` and uses `notes_excludes` only — ESCO has no notes, so it has no negative evidence; the stored `llm_excluded` v1/v2 stay on disk and are no longer built.
- **(2) ESCO layers:** `llm_typical` v2 and `llm_keywords` v2 marked seen by "reviewer (chat review 2026-11-05)", the caveats in `seen_basis`. **Prompt `class_enrich_v0.4` (defined, not run):** keywords "list them and stop when you run out", no number anywhere in the instruction (tested); `excluded` = neighbour codes only, zero or more (v0.3 required at least one, which made 129 of 420 codes exclude every neighbour); its own cache keys. `class_enrich_v3_plan(..., prompt = "class_enrich_v0.4")`, `scripts/13a_class_enrich_v03.R --prompt class_enrich_v0.4` (estimate mode only until a permission). Offline tests with a fake chat.
- **(3) Rater candidates (`R/llm_rater.R`):** `RATER_TOPK = 10`, `RATER_FULL_LIST_MAX = 20`. ≤ 20 classes: the full list. Otherwise: the source run's top-10 target classes of the unit (`rater_source_topk()`: the batch's score source, the unit's first document, non-classes and unscored documents dropped) plus the example classes, deduplicated; without a score source the lexical hits stand in (recorded per unit as `cand_source`); all classes when fewer than 3. The fixture (8 classes) now always gets the full list, so the correct class is a candidate in 31 of 31 units; the estimate (0 calls): **8 prompts unchanged (cached), 23 fresh calls**, ~8,576 + 1,380 tokens, ≈ $0.002 — a rerun needs permission. Norway (87 classes) and ESCO (43) use top-10 + examples.
- **(4) Norwegian `embeddings` v2:** rebuilt from the cache with `--max-calls 0 --go` and **no API key in the environment** (2,802 of 2,802 inputs cached, 0 calls); the numbers equal the in-memory rebuild of part 0: 87 → 86 concept vectors, 776 → 801 pairs (765 in both), 26 classes change, class 07 gets one term, 344 of 623 code texts change (180 only in term order). Table: `docs/task13_part0b_norway_embeddings_v2_diff.md`. Marked seen after showing (reviewer decision). Note: class 07's new term is "måtte" (a modal verb, "had to"), not a domain word — the contrastive selection has no stopword filter (known property of v1, D in task 11 part B).
- **Gates part 0b (on the branch):** offline suite **3,637** expectations, 0 failed, 0 errors; `test-gui-parity.R` 28, 0 failed; full gate **166 checks, 0 failed** (Norwegian runs byte-identical; the Norwegian `embeddings` v2 is not used by any gated method). ESCO ladder (`--regression`, 0 LLM calls, layers `titles.en` v1, `llm_keywords` v2 seen, `llm_typical` v2 seen, `llm_neighbours` v1 unseen and unused): M0a 0.0918, M1_stem_maxcode 0.3509, M0b 0.6100 (documented, unchanged); **M2a_kw_maxcode 0.3887** (v1 layers: 0.344), **M2a_full_maxcode 0.4224** (v1 layers: 0.3644) — M2a is back in the ESCO ladder. **Caveat:** these two new figures are readings of the ESCO locked test set under scope `regression` (the methods have a reference run, so `lockbox_check` allows it), but the layers differ from the reference, so they are not byte-identity checks; they are logged in `runs/lockbox_access.jsonl`. The ESCO reference for M2a should be re-referenced to the v2 layers only on the reviewer's decision (D-C1).

## Task 13 part 0c — reviewer decisions on part 0b (2026-11-05) carried out (branch `task13-part0c`)
- **(1) ESCO `llm_neighbours` v1 marked seen** by "reviewer (chat review 2026-11-05)", basis "broerlijst voor n.e.c.-codes" (for the n.e.c. codes such as 3259 and 5249 the map lists all siblings; the share of pairs within the same class is 0.985).
- **(2) ESCO M2a re-referenced on the v2 layers (D-C1).** Cause: the ESCO `llm_keywords` and `llm_typical` layers were replaced by v2 after the reviewer's inspection (part 0b). Diff of the documented ESCO ladder (`config/esco_isco.yml`, `--regression`, 741 records): **M2a_kw_maxcode 0.344 → 0.3887**, **M2a_full_maxcode 0.3644 → 0.4224**; M0a 0.0918, M1_stem_maxcode 0.3509 and M0b 0.6100 unchanged. The ESCO references are documented values (no ESCO run folder in `tests/reference`); from this part on their layer versions are fixed in the reference manifest (item 3), entry reference `documented:<run id>` = the runs of 2026-11-05 03:38–03:40.
- **(3) Lockbox closed for layer changes.** `--regression` now needs (a) an entry for the PROJECT and method in the reference manifest `tests/reference/layers_manifest.json` — before, the method name alone was enough, so the ESCO ladder passed on the Norwegian references — and (b) the layer versions and content hashes of the run's rung equal to those of that entry (`lockbox_check_layers()` in `R/run_benchmark.R`; the layers a rung uses, by id or base id, so `titles` covers `titles.nb` and `titles.en`; methods without a rung have an empty layer set and are unaffected by layer changes). Otherwise the run is refused with a pointer to `--promote` (or to re-referencing on the reviewer's decision). (a) is checked before anything is read; (b) can only be checked once the layers are attached: after the sealed split and the test texts are in memory, but **before the fit, before any metric and before the lockbox log** — the started run folder gets a `LOCKBOX_REFUSED` marker with the message and no results. The manifest is written only by `scripts/11c_reference_manifest.R --cause "<why>" --runs <full runs>` (prints the diff per layer); a project's own `tests/reference/layers_manifest.json` comes before the engine's (the test fixture writes its own). Initial content: the 11 Norwegian reference methods from the full gate of 2026-11-05 (166/0, byte-identical to `tests/reference`), the 5 ESCO methods from item 2. Tested in `test-lockbox.R` (project without entry, version mismatch, missing layer, marker, nothing logged, promotion still allowed).
- **(4) "måtte" in Norwegian class 07 (`embeddings` v2):** noted; a modal verb as a class term is a weakness of the term selection. Remedy: the relatedness weighting (task 13), not a stop-word list.
- **(5) `docs/design/bouwplan_v2.md` synced** with the root copy (§7 "Toevoegingen november" added; no other differences).
- **Gates part 0c (on the branch):** offline suite 3,658 expectations; the 1 failure + 1 error were `test-layers.R`'s full regression runs on a changed `titles.nb` (v2), now refused by item 3 as intended — the test runs them as promotions (55/0 after the change); `test-lockbox.R` 62/0; `test-gui-parity.R` 28/0. Quick gate **48 checks, 0 failed**. ESCO `--regression` through the new check: M0a 0.0918, M2a_kw_maxcode 0.3887, M2a_full_maxcode 0.4224 (= the re-referenced values); `M1_nb` on ESCO refused (no ESCO entry). 0 LLM calls.

## Task 13 part 0 — coverage check of the audit interval (branch `task13-part0-coverage`)
- **Built:** `audit_bootstrap_ci()` in `R/rounds.R` — the Rao–Wu rescaled bootstrap within the design strata (m_h = n_h − 1, B = 500, percentile interval; certainty units fixed; a stratum with one non-certainty unit merged with the adjacent stratum in the sorted order, repeated; NA when nothing can be resampled). `audit_estimate(..., interval = "analytic" | "bootstrap" | "both", B, boot_seed)`: the default stays `"analytic"` (lo/hi/se unchanged, tested); `"both"` returns `$analytic` and `$bootstrap`. Project setting `labels.rounds.interval` / `boot_B` (`ROUNDS_DEFAULTS`), used by `evaluate_on_audit()`, which now passes the design stratum. `scripts/12d_audit_validation.R` computes both intervals on the same draws (`--boot-B`), with MCSE, width, misses per side and the decision rule.
- **Measured** (one counted look, scope `audit-validation`, Norway M3 `20261023_174449_a87597`, 1,000 draws of 1,200 units, 454 s; `docs/task13_part0_coverage_check.md`): whole split — analytic coverage **0.946** (MCSE 0.007), bootstrap 0.937; score ≥ 0.8 — analytic **0.954**, bootstrap 0.953. SE/SD 1.01 / 1.04 (analytic).
- **Decision (reviewer's rule):** threshold 0.95 − 2 × MCSE = 0.936; the analytic interval does not under-cover on either population → **analytic stays the default**. The task-12 figure (0.925 on 200 draws) was within chance (≈ 1.7 MCSE). Noted: about twice as many misses above the reference as below (0.031 vs 0.015–0.028), for both intervals.
- **Gates part 0:** offline suite **3,685** expectations, 0 failed, 0 errors (`test-rounds.R` 84, two new tests: hand-enumerated replicates, certainty units, merging, reproducibility, unchanged default; bootstrap coverage over 100 synthetic draws); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. 0 LLM calls.
- **Known behaviour (reviewer 2026-11-05): the audit interval is slightly right-skewed.** In the 1,000-draw check about twice as many intervals lie wholly above the reference as below it (0.031 vs 0.015–0.028), for both intervals and both populations. Recorded as known behaviour, not corrected now. For accuracies close to 1 a logit transformation or a Wilson-type correction of the interval is to be considered — **instruction book, not now**.

## Task 13 part A — grammar, parser, declarations (branch `task13-partA`)
- **`R/design.R` (new; loaded after the method files):** the design grammar of screen 4. Five kinds of building block (`DESIGN_BLOCKS`: preprocessing, representation, layers, method, combiner), each with aliases, `learns` (no / train / dev / out-of-fold), the metric it tunes on dev, LLM calls per record, `declares` (files, packages; v2 rule 8; tested: every block declares both), availability and, for planned blocks, the part that builds them (register, BM25, kNN, vote, RRF, stack, ensemble_select, rerank: 13B; RAG: 13C; document embeddings: later, an external-call experiment with estimate and permission). Operators `->`, `+`, conditions `(< t)`, `(top k)`, `(not found)`, `layers[a+b]`.
- **Canonical row object** (the decision a reviewer may question): every spelling of a row parses to ONE object, and `design_row_text()` writes it back (round trip tested). (1) The scorer is explicit: `tf-idf(max over codes)` = `tf-idf -> cosine(max over codes)` = `cosine(max over codes)`; a representation not followed by a scorer that takes it (cosine, kNN) gets `cosine`, a lone cosine/kNN gets `tf-idf`. (2) A shortlist belongs to the edge and is stored on the receiving step: `cosine (top 10) -> RAG` = `cosine -> RAG (top 10)`. (3) `register -> B` is the cascade `register -> B (not found)` (marked implicit). (4) Case and spaces do not matter.
- **Rules, explained not refused:** `+` only between methods and always followed by a combiner; a combiner needs parallel inputs; a condition needs a score of a previous step and applies to a single step; `(< t)` with 0 < t < 1; `(not found)` only after register; method → method is a cascade and needs a condition; layers feed a class-text scorer that follows; preprocessing / representation / layers before methods; split compounds before stemming; `rerank` needs its reranker (`model` / `llm`); unknown blocks with suggestions; unbalanced brackets, empty steps; duplicate rows warned. **Information policy research:** the reference list (register) is a baseline only, not a step of a pipeline (spec 4B-bis).
- **Layer aliases:** `notes` = `notes_includes` (the includes part; the legacy full notes are `notes_full_legacy`), `llm` = `llm_keywords + llm_typical`, `titles.default` / `titles.second` = the configured title variants (project-agnostic; the Norwegian M1_en row is `layers[titles.second] -> tf-idf`). Every layer id is also accepted as such.
- **Resolution:** a row resolves to a registered method when it is a single baseline (`majority`, `logreg`, `fastText`) or a cosine rung whose tokenisation, representation, key and layers equal a registered rung without extra parameters (the task-05 ladder, `M1_stem_split_maxcode`). **Presets:** `ladder` (the 8 task-05 rungs), `deliverable` (= the rows of the full gate in its order: M0a, M0b, M3 + ladder; tested to resolve to exactly those 11 methods — the part-D acceptance runs them as design rows), `baselines` (majority, register, logreg). "Save as preset" writes `experiments/<project>/presets/<name>_v<n>.yml`.
- **Declarations per row (`design_declare`):** per step learns / fit split (train; combiners on dev cross-fitted in K folds, `ensemble_select` out-of-fold from the task-12 cross-fit; never test), the tuning metric, the condition, LLM calls per record (an upper bound under a condition: "only the records below t; share measured on dev"), availability, files, packages; per row the method it resolves to, runnable (all blocks built and resolved) or composed (built, no registered rung yet: runs from part B/D on), and the time of the last measured run of that method in the project (`summary.json$total_seconds`; NA = not measured, never guessed).
- **Objective metric (AMLB):** one per design (`top1`, `macro_f1`, `coverage95`); a block that tunes on another metric is an error (`logreg` and `fastText` tune on dev top-1, so a `macro_f1` design with them is refused with the reason); `stack` / `ensemble_select` tune on the design's objective.
- **Constraints (AMLB):** time budget, cores (default: the physical cores), memory, LLM calls, LLM tokens; recorded in the design; **the LLM budget defaults to 0**, so a row that uses the LLM makes the design invalid until a budget is set (token rule); `design_llm_guard()` stops a run when the next call would exceed the budget (used by the run in part D).
- **Ablation warning:** adjacent rows that share at least one block and differ in more than one (token-level edit distance; a parallel stage and a whole `layers[...]` list are one block each) get a warning with the intermediate rows (the changes applied one at a time, valid rows only). Adjacent only: the table is read as a ladder from top to bottom. The deliverable preset itself warns once (M1_en → M1_nb_maxcode differ in layers and representation) — true, and harmless for a regression preset.
- **Design file:** `experiments/<project>/<name>_v<n>.yml` with rows (text, canonical, resolution, declarations), project, objective, policy, constraints, splits version + manifest hash, the versions / seen state / hashes of the layers the rows use, seed, ablation warnings, git commit, content hash (over the YAML after one round trip). Written before the run; an invalid design is not saved; an unchanged design returns the existing version; a change is the next version; files are written read-only and never overwritten; `design_load()` refuses a file whose content no longer matches its hash. `experiments/` is tracked (preregistration).
- **Builder:** `design_builder_insert()` inserts a builder token at the cursor (with a space where needed); tested: builder clicks and the typed text give the identical row object. The GUI tab itself (live parse, chips, cost box) is part D (item 15).
- **Not in part A:** running designs (part D), the planned blocks (B, C), the time estimate for rows without a measured run (shown as "not measured").
- **Gates part A:** offline suite **3,877** expectations, 0 failed, 0 errors (`test-design.R` 192: spec/mockup rows, canonical equivalences and round trip, 20 explained invalid rows, policy, builder = text, presets → the 11 gate methods, declarations, objective rule, constraints and LLM guard, ablation, write-once design files with hash check, the same design on ESCO); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed** (the engine's computation is unchanged: `R/design.R` is additive). 0 LLM calls.

## Task 13 part B — new building blocks, fit routing, neighbour map, tie-breaker (branch `task13-partB`)
- **Reviewer decisions on part A (2026-11-05) carried out:** (1) every tuning step takes the design's objective by default; a block is refused only where it CANNOT tune on it, and its declaration says so (`DESIGN_BLOCKS$<id>$tunes` = the metrics it can tune on): logreg tunes its cost on `top1` or `macro_f1` (`cfg$.tune_metric`; the default `top1` is the historical dev accuracy, unchanged — the gate's M0b is untouched); fastText tunes on `top1` only (its dev grid records the accuracy only); ensemble_select on `top1` / `macro_f1`; stack has no tuning step (fixed cost); `coverage95` is not offered by any tuning block (it needs a calibration per grid point) and is refused with that reason. `block(tune = m)` that differs from the objective is an error. (2) `tf-idf -> logreg` is explained, not re-read: "logreg builds its own representation; write logreg" (also for fastText, register, BM25, majority); preprocessing / layers before only such methods: "acts on the class-text and tf-idf scorers". (3) `experiments/` is tracked.
- **New methods (`R/methods_b.R`, registered with `declares`):** `B_register` — exact lookup of the case/space-normalised text in the train reference set (`register(fuzzy)`: then the sorted token set), score = share of the most frequent label among the matching reference records, not found = NA (the cascade's `(not found)`); `B_bm25` — Okapi BM25 between the document (binary query terms) and one text per class (the row's layers, tokenisation from its preprocessing), IDF from the train documents, k1 = 1.2, b = 0.75 (arguments); `B_knn` — the k = 10 nearest unique train texts by tf-idf cosine (vocabulary/IDF from train; terms in more than 5 % of the train texts dropped on an index of ≥ 2,000 texts, so the chunked products stay sparse), class score = similarity-weighted label share; dev/test × train in chunks of 250, never document × document on full data; chunk size does not change the result (tested). Note: under the research policy register is a baseline only (part A rule); the dev comparisons with register run under `production` and are labelled so.
- **Executor (`R/design_exec.R`) and fit routing:** `design_exec_row(row, ctx)` runs a parsed row on the documents of the context; `design_ctx_dev()` builds the context on DEV (train core + dev, class texts and layers as the harness attaches them, strict; the test file is opened only by `splits_load()`'s sealed-hash check, as in `11b`). Learning methods are fitted on the train core; **stack** and **rerank(model)** (pointwise logistic model "is this candidate the true class" on the members' scores, reciprocal ranks and votes — rerank(model) also the class's train prior) are fitted on dev labels and evaluated by **5-fold cross-fitting within dev**, folds by normalised text (tested: permuting one fold's labels leaves that fold's scores unchanged); **ensemble_select** gets its weights from **out-of-fold** predictions on the train core (`crossfit_run()`, 2 folds by unit; Caruana forward selection with replacement, 20 rounds, members' scores as shares per document) and applies them to the members fitted on the full core; **vote** (top-1 votes, ties by RRF) and **RRF** (k = 60) learn nothing. Cascades: a step's prediction is computed for all documents (cached) and the routed ones (`score < t`, or not found) are taken; a shortlist `(top k)` restricts the next step to the previous step's k candidates. Per stage: share decided there and the accuracy there (`stages`). Member predictions are cached per scorer, arguments, tuning metric and documents, so a member is fitted once per context. `rerank(llm)` → part C.
- **Top-2 tie-breaker (`tiebreak(delta = 0.1)`, a post step `<scorer> -> tiebreak`):** when a document's top-2 classes are a cross-class pair of the project's SEEN neighbour map and their relative margin (s1 − s2)/s1 is below delta, the two are re-scored by tf-idf cosine against their tie-break texts — the neighbours' own seen positive layers: titles + notes includes (Norway), else titles + LLM typical + keywords (ESCO) — and the higher is put first (scores kept monotone in rank). The neighbour map: `notes_neighbours` when present, else `llm_neighbours`. On ESCO the map yields almost no cross-class pairs at the 2-character target (same-class share 0.985), so the tie-breaker finds **0 candidates** on ESCO dev — a property of the ESCO map, not a defect.
- **`notes_neighbours` (Norway, 0 calls; `notes_neighbour_content()` in `R/layers.R`, built by `layers_build()` whenever the excludes notes exist):** the code-like tokens of a code's excludes text that are codes of the classification; a reference to a higher level (group, division) = the codes under it; the code itself dropped; codes whose excludes name no code get their hierarchy siblings (same parent), basis `derived`. Neighbour-map layers keep a `basis` column (`.layer()`; other kinds unchanged, the ESCO `llm_neighbours` hash unchanged — checked). Stored as `notes_neighbours_v1` (written alone: `layers_write_project(..., only =)`, nothing else re-versioned), **unseen**: 623 codes (notes 548, derived 67, none 8), 3,458 pairs (notes 3,189, derived 269), 2,305 cross-class pairs — all from the notes — over 687 class pairs; neighbours per code 1/4/10/108; symmetric share 0.238; same-class share 0.333. Examples: `docs/task13_partB_norway_notes_neighbours_examples.md`. **The tie-breaker on Norway waits for the reviewer's seen decision** (the seen lock applies).
- **Not built in part B:** the negation probe (optional in the task; not needed for the acceptance criteria) — declared nowhere, so a design cannot use it.
- **Dev comparisons (Norway, dev sample 10,000, train core 359,559, production policy, objective top-1, paired bootstrap B = 1,000; `docs/results_task13.md`):** fastText 0.7287 top-1; ensemble_select (logreg + fastText + kNN) **+0.0099 [+0.0059, +0.0141]** top-1 and +0.0196 [+0.0042, +0.0324] macro-F1; stack +0.0061 [+0.0027, +0.0096]; rerank(model) +0.0065 [+0.0034, +0.0099]; vote +0.0032 [−0.0019, +0.0083]; RRF −0.0125; register(fuzzy) -> fastText −0.0009 [−0.0032, +0.0014]; kNN alone 0.6513; BM25 below the cosine on the same class texts (−0.0130 [−0.0210, −0.0038] with layers). fastText varies between runs (0.7287 vs 0.7302 on the same sample); differences of that size are not findings. Row 6 (BM25 with layers) failed in the first run — a one-vector composition refuses layers beyond titles — and was fixed (the codes' composed texts joined per class) and rerun against the same baselines; the failure is reported, not dropped. Coverage@95 of cascades with mixed score scales and of vote/RRF is not comparable (one calibration over two scales); per-stage calibration → part D.
- **Gates part B (on the branch):** offline suite **3,968** expectations, 0 failed, 0 errors (`test-design-exec.R` 73, `test-design.R` 198); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**; ESCO ladder through the lockbox manifest check M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, **M0b 0.6100** (logreg's tuning code changed; its default top-1 path is unchanged). 0 LLM calls.

## Task 13 part B2 — reviewer decisions on part B (2026-11-07) (branch `task13-partB2`)
- **(1) `notes_neighbours` v1 marked seen** by "reviewer (chat review 2026-11-07)". Caveat in `seen_basis`: references to a higher level are expanded to all codes under it — harmless at the 2-digit target (it is one division), **to be reconsidered at a 4-digit target**. The tie-breaker rows `fastText -> tiebreak` and `ensemble_select -> tiebreak` run on dev, paired, with the 68↔64 block (`scripts/13b_design_dev.R --watch 64,68`, new: true and predicted share, recall and the mutual confusions per row). The class pair 64–68 is in the map through one code reference (64.99 → 68.20); the tie-breaker uses a pair in both orders.
- **(2) Per-stage calibration for cascades → part D:** every stage of a cascade gets its own calibration on dev, coverage with stage-aware thresholds. The coverage@95 of 0.04 of `register(fuzzy) -> fastText` is an artefact of two score scales in one calibration and is named so in `docs/results_task13.md`.
- **(3) RAG (part C):** provider **OpenAI gpt-4o-mini** (external allowed for Norway, `llm.external_allowed: true`, reason in the config). Agreement in principle for the order of 1,500 calls / 1.2M tokens on a dev subsample of 1,000; the **final permission comes after the fixture estimate** in the plan of part C. Every RAG result carries the **contamination caveat** as a label (hosted model, public register: the model may have seen the register).
- **Instruction-book material (findings of part B):** (a) *A register lookup is memory, not a method.* On the Norwegian dev sample the exact lookup finds 19.9 % of the records (their text occurs in the train core) at accuracy 0.862 — and fastText reaches 0.861 on the same records; as a first step of a cascade before fastText it changes nothing (−0.0009 [−0.0032, +0.0014]). A lookup adds value only where the supervised model has not seen the texts (new registers, a model trained elsewhere), and its gain must be measured on the records it decides, not on the whole set. (b) *A stack follows its strongest member when the others carry no independent signal.* fastText + the label-free cosine (M2a_full) in a stack gives exactly fastText's top-1 on every dev record (paired difference 0): the cosine's information is contained in fastText; ensembles gain where members err differently (logreg, fastText and kNN: +0.6 to +1.0 points).
- **Tie-breaker results (Norway dev, 10,000, `runs/dev/20261107_160229_814ad4`; `docs/results_task13.md`):** `fastText -> tiebreak` +0.0004 [−0.0010, +0.0019] top-1, +0.0049 [+0.0006, +0.0104] macro-F1; `ensemble_select -> tiebreak` +0.0006 [−0.0009, +0.0021] / +0.0006 [−0.0022, +0.0032]. It acts on 2.1 % of dev and swaps 93 / 100 records for a net gain of 4 / 6: no top-1 effect. 68↔64: every row over-predicts 68 (0.256–0.270 vs 0.204); the ensemble raises 64 → 68 from 140 to 161; the tie-breaker does not change it (140 → 143, 161 → 159; the pair is in the map through one code only; the share of 64 → 68 errors within delta was not measured). The 68↔64 problem is class mass, not neighbouring texts → per-class threshold / prior correction in routing (part D). A first attempt failed (tie-break texts used a one-vector composition beyond titles; fixed with the shared `class_texts_joined()`, tested with a multi-layer set) and was rerun.
- **Gates part B2:** offline suite **3,972** expectations, 0 failed, 0 errors (`test-design-exec.R` 77: joined class texts from a multi-layer set); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. 0 LLM calls.
- **Reviewer decisions on part B2 (2026-11-08):** (1) the tie-breaker **stays registered, not in any preset** (`DESIGN_PRESETS` contains none). **Negative result, with its mechanism:** on Norway it acts on 2.1 % of dev and its swaps are about as often wrong as right (93 swaps, net +4 records; ensemble 100, net +6), because the neighbours' notes texts barely separate the pairs that are within delta; and the largest confusion it was meant for (64 → 68) is a matter of class mass — every row over-predicts 68 (0.256–0.270 vs a true 0.204) — not of neighbouring texts. (2) Consequences for **part D**: (a) **per-class thresholds** in the routing, tuned on dev on the design's objective; (b) a combiner **`prior_adjust`** that corrects scores towards the difference between the predicted and the true class share (shares from TRAIN, an exponent as parameter, `needs_labels`), tested paired on the 64↔68 block and on the predicted class shares — the bridge to the aggregate block of task 14.

## Task 13 part C1 — the RAG building block, offline (branch `task13-partC1`)
- **Reviewer decisions on the plan of part C (2026-11-08):** rendering B for `classify_rag_v1.1`; all three rows on 500 dev records with gpt-4o-mini (permission for ≈ 1,200 calls and ≈ 1.4–1.9M input tokens), R1's "cosine" = M2a_full (candidate recall 0.888), not the plain cosine (0.472); per row the candidate recall next to the accuracy, so the R1–R3 difference splits into shortlist and LLM; failures and "none" are errors in the headline, with a labelled figure "with fallback to the previous step" next to it; C2 = 42 fixture calls (≈ 18k tokens); order C1 (offline, quick gate) → stop → C2 → C3 → full gate, ESCO, parity; `rerank(llm)` stays out of part C.
- **Dev leak in the reference index (own rule, tested).** The LLM rater's reference index (`reference_index()`, task 12) is built from the whole TRAIN FILE — and the dev split is carved from that file. For the rater (which codes test-side audit units) that is no leak; for a design evaluated on **dev**, examples retrieved from it would put **dev records and their labels** into the prompt of a dev record. Rule: **a RAG step retrieves its examples from the train core of the design context only** (`rag_reference_index(ctx)`: one unit per normalised text of `ctx$core`, labels from the core's records). Test (`test-rag.R`): every reference record is a core record, none is a dev record, and a text that only occurs in dev is never in the index. The rater keeps its own index (unchanged; its use is test-side).
- **Built (`R/rag.R`, `R/design_exec.R::design_rag_step()`, `prompts/classify_rag_v1.1.md`):**
  - *Prompt v1.1:* the instructions are word for word v1.0 (tested); only the substitution differs — a candidate line is the class's own top-level title (the NACE division title for Norway; where the project has no top level, the class title cut at 240) plus the includes cut at 240 (v1.0 rendered the joined code titles, up to 2,488 characters per class). The rater keeps v1.0 (its cache stays valid).
  - *Candidates:* `.rater_candidates()` (shared with the rater): the previous step's top k (default 10; `(top k)` sets k) plus the classes of the ≤ 3 retrieved examples, deduplicated; the full list for ≤ 20 classes; the lexical class search when RAG is the first step. Containment rule applies (tested on every fixture prompt).
  - *Which documents:* all (shortlist edge or first step) or the routed ones of a cascade (`< t`, `not found`); a cascade's RAG step takes the previous step's top 10.
  - *Answer and score:* JSON schema with `code` ∈ candidates ∪ {"none"}; the confidence is the **token probability of the code value** (OpenAI `logprobs`, product over the tokens overlapping the code; `rag_logprob_conf()`); a coded answer without usable logprobs gets score 1 and is counted (`conf_missing`). Ranks 2..k: the remaining candidates in the previous step's order with vanishing scores (top-k of a RAG row is the shortlist's recall, not the LLM's).
  - *Failures:* outcomes `coded`, `none`, `invalid`, `http error`, `not called (budget)`, `not called (aborted)` — counted per row; every outcome other than `coded` is **no prediction** in the headline; `pred_fallback` keeps the previous step's prediction for those records (labelled "with fallback to the previous step"; only when RAG is the last step). An HTTP / transport error stops further calls (fail fast, as the rater).
  - *Cost and reproducibility:* the estimate (3 characters per token + 60 output tokens) is printed before the first call of every RAG step; the design's LLM budget (`design_llm_guard`, one budget for the whole run; `--llm-calls`, `--llm-tokens`, default 0 = estimate only) is checked before every call with the call's estimate; every answer with HTTP 200 (valid or not) is cached in `cache/llm` (a rerun makes 0 calls, tested); per call: model, fingerprint, tokens, seconds, from cache, status, outcome (`calls_<row>.parquet` in the run folder); distinct fingerprints per row.
  - *Provider:* `logprobs` is a provider option (`llm.logprobs`, set by `13b --provider`); the cache key of a logprob call includes it; **existing cache keys are unchanged** (tested against the historical formula).
  - *Labels on every RAG row:* provider and model, prompt version, policy, reference set ("train core of the design context") and the contamination caveat ("hosted model, public register: the model may have seen the register").
  - *Policy:* RAG is refused under `research` (its example pool is the labelled reference set, spec 4B-bis).
- **Executor fix (found while building C1): per-stage shares in multi-step cascades.** Part B rewrote the previous stage's "kept" share with "all documents not routed now", which is wrong when more than two stages decide (`register -> logreg -> X (< t)`: logreg was credited with register's documents). Now every document has an owner stage and each stage's `docs` / `share` / `accuracy` are those of the documents it finally decides (`reaches` = how many reached it); the part-B results tables report only two-stage cascades (`register(fuzzy) -> fastText`), whose figures are unchanged by the fix.
- **`scripts/13b_design_dev.R`:** `--provider/--model` (logprobs on, gpt-4o-mini list price $0.15 / $0.60 per million tokens as known when written), `--llm-calls/--llm-tokens`, `--fixture`; per RAG row the candidate recall, the outcomes, the fallback figure, calls / cache hits / tokens / $ / fingerprints, a RAG summary table with the labels. Estimate on the fixture through the script (0 calls): 42 prompts, 15,712 + 2,520 tokens, $0.0039 (R1-type row); the R3-type row has the same prompts on the fixture (≤ 20 classes: full list, same examples), so C2 makes ≤ 42 calls; the cascade row reaches 0 documents on the fixture (register finds every fixture text).
- **Gates part C1:** offline suite **4,069** expectations, 0 failed, 0 errors (`test-rag.R` 96 with a fake provider: logprob confidence, cache keys, rendering B, train-core reference set and containment, outcomes and fallback, fail fast, budget, free rerun, cascade ownership, policy, ESCO without a code change); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. **0 LLM calls.**

## Task 13 part C2 — RAG on the fixture with a real provider (2026-11-09)
- **Run** `runs/dev/20261109_073317_5a5e43` (`13b --fixture`, openai gpt-4o-mini, logprobs on, budget 42 calls / 20,000 tokens; reviewer permission 2026-11-08). Estimate before the first call: 42 prompts, 15,712 + 2,520 tokens, $0.0039. **According to the API: 24 calls, 8,613 prompt + 442 completion tokens** (298–379 / 14–24 per call; the estimate's 3-characters rule was 1.7× too high), list price $0.0016; the other 18 prompts of the row were identical to earlier ones in the same run (the fixture repeats texts) and came from the cache; the second RAG row (`fastText -> RAG (top 10)`, the same prompts on the fixture) made 0 calls. Model `gpt-4o-mini-2024-07-18`, **1 fingerprint** (`fp_69b8a3704b`), all 24 calls HTTP 200.
- **Outcomes (42 documents):** coded 39, none 3, invalid 0, http 0. All 39 coded answers were correct (top-1 0.9286 = 39/42; the 3 "none" are the errors of the headline; with fallback to the previous step 0.9286 for R1-type and 1.0000 for the fastText row).
- **Logprobs: present and parsed for 39 of 39 coded answers, but on the fixture effectively CONSTANT** — 38 answers have probability exactly 1.000000 (the API returns logprob 0 for the code tokens) and one 0.999706. The fixture cannot show whether the score is informative: there is no wrong coded answer for it to separate (coverage@95 0.143 is therefore meaningless here). **Stopped before C3** (reviewer instruction 2026-11-08: with unusable logprobs, decide first whether RAG runs without a confidence score).
- **Rerun:** `runs/dev/20261109_073522_b9f449` with the same budget: **0 calls**, 42 + 42 from the cache, the cache count unchanged (11,044 entries).

## Task 13 part C3a — three confidence scores and the pilot (branch `task13-partC3a`)
- **Reviewer decision (2026-11-09):** pilot first, with option 4 built in. **Built:** the provider requests `top_logprobs` (5) when `llm.top_logprobs` is set (the cache key carries it; keys without it unchanged); prompt **`classify_rag_v1.2`** = v1.1 + a third answer field `"confidence"` (integer 0–100, self-reported; the rater keeps v1.0); schema `rag_schema()` (code, confidence, reason; the 0–100 range is checked in R, an out-of-range value is NA without invalidating the code); three scores per answer — `prob` (token probability of the code, as in C1), `margin` (`rag_margin()`: at the first code token where an alternative among the top logprobs continues the code's prefix towards another candidate or "none", p(chosen token) − p(best such alternative); without any competing alternative p(first code token), labelled "no competitor among the top alternatives", an upper bound), `self` (confidence / 100); the raw logprobs are cached so every score can be recomputed without a call; `13b --rag-score prob|margin|self` sets the signal that becomes the contract score; `--first N` restricts a run to the first N records of the dev sample (so the pilot records are a subset of C3's). Tested in `test-rag.R` (233 expectations): margins by hand (one token, two tokens, a token carrying the quote, "none" as competitor, no competitor), self-reported range, schema, the signal switch.
- **Pilot** (`runs/dev/20261109_153359_b83d53`; Norway, the first 50 of the 500-record dev sample, seed 1; `fastText -> RAG (top 10)`; gpt-4o-mini, top_logprobs 5; production policy; contamination caveat): estimate 73,072 + 3,000 tokens, $0.0128; **API: 47 calls, 59,840 + 1,225 tokens, $0.0097** (3 prompts repeated within the run, from the cache); 1 fingerprint; outcomes coded 46, none 4, invalid 0, http 0; candidate recall 0.94; top-1 0.66 headline (fastText alone 0.70 on these 50), 0.74 with fallback to the previous step. Of 46 coded answers 33 correct, 13 wrong:

  | score | distinct values | quantiles (min / p10 / p25 / median / p75 / p90 / max) | mean correct / wrong | AUC (correct > wrong) |
  |---|---|---|---|---|
  | prob | 19 | 0.562 / 0.607 / 0.925 / 1 / 1 / 1 / 1 | 0.930 / 0.875 | 0.745 |
  | margin | 18 | 0.124 / 0.215 / 0.869 / 1 / 1 / 1 / 1 | 0.863 / 0.776 | 0.734 |
  | self | 5 (0.70–0.95) | 0.70 / 0.80 / 0.85 / 0.90 / 0.90 / 0.95 / 0.95 | 0.880 / 0.842 | 0.730 |

  All three rank wrong answers lower than right ones on average (n is small: 13 wrong; an AUC of about 0.74 on 46 answers has a standard error of roughly 0.08), but **prob and margin saturate**: 43 % of the answers have probability exactly 1, and 4 of the 13 wrong answers are among them — so no threshold reaches 95 % accuracy on the saturated top, and coverage@95 is expected near 0. The self-reported score is coarse (5 values) and its wrong answers sit at 0.85 like most right ones. Margins: a competing candidate was among the top 5 alternatives for all 46 coded answers.
- **Decision by the reviewer's rule** (at least one score informative → C3 in full with that score): C3 runs with **`prob`** as the confidence signal (the highest AUC in the pilot; chosen on dev), coverage@95 reported; margin and self are stored per call and reported next to it.
- **Gates part C3a:** offline suite **4,206** expectations, 0 failed, 0 errors; `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. LLM calls in C3a: the pilot's 47 (within the approved C3 budget).

## Task 13 part C3 — RAG on Norway dev (2026-11-09)
- **Run** `runs/dev/20261109_155626_7a6bb9` (500 dev records, seed 1; budget 1,150 calls / 1.85M tokens = the approved ≈ 1,200 minus the pilot's 47; signal `prob`). **API totals C3:** 1,125 calls, 1,550,641 prompt + 30,575 completion tokens, list price ≈ $0.25; with the pilot 1,172 calls. Results and labels in `docs/results_task13.md`.
- **R3 incomplete (budget):** R2 routed 314 records (planned ≈ 200), so after R1 (481) and R2 (313) only 356 calls were left on the call cap and fewer on the token cap (checked against the 3-characters estimate, which runs about 1.2–1.7× above the API count); 114 R3 records were "not called (budget)". The budget was not exceeded. R3's headline is not reported as a measurement. **Completing R3 needs 114 more calls** (≈ 146k tokens by the API rate of this run, ≈ $0.025) — a reviewer decision.
- **Findings:** (1) RAG does not beat fastText (R1 −0.068 [−0.100, −0.040]) or the ensemble; in the cascade (R2) it is level with logreg on logreg's uncertain records (173 vs ≈ 176 right of 314). (2) The three confidence scores rank (AUC 0.73–0.81; margin ≥ prob > self) but saturate — 31–47 % of the answers at probability 1, with 12–21 wrong ones among them — so **RAG gives no routable confidence at 95 %** (coverage@95 0.05 for R1). (3) Candidate recall of the shortlist: M2a_full 0.882, fastText 0.962, logreg (routed) 0.911. (4) 3–4 provider fingerprints within one run (backend changes of the hosted model).
- **Cache:** the 1,125 answers are committed in `cache/llm/` (a completion of R3 calls only the missing ones; a rerun of the rest is free).

## Task 13 part C3b — reviewer decisions on C3 (2026-11-10) (branch `task13-partC3b`)
- **(2) Confidence signal:** both reported; **the margin is the default for RAG rows** (`RAG_DEFAULT_SCORE = "margin"`; `13b --rag-score` overrides): it ranked best in every C3 row (AUC 0.795 / 0.739 / 0.805 against prob 0.780 / 0.730 / 0.795); the pilot (n = 50, prob slightly ahead) does not count against it. The **self-reported confidence is coarse (5–7 distinct values) and ranks lowest** in every row (AUC 0.751 / 0.671 / 0.771).
- **(3) Budget check:** the guard now counts the **tokens the API reported** for the calls made plus the estimate of the next call (`design_llm_guard()$settle()`: after each call the reserved estimate is replaced by the API's prompt + completion tokens; without an API count the estimate stays). Before, the 3-characters estimate (1.2–1.7× the API count) was charged for every call, which cut C3 off within the approved budget. Tested.
- **(4) Report findings:** (a) **RAG ranks but does not route at 95 %** — the scores separate right from wrong answers (AUC up to 0.81) but saturate (31–47 % of the answers at probability 1, 12–21 wrong among them), so no threshold reaches 95 % accuracy; (b) **on logreg's uncertain records (score < 0.8) the LLM does exactly as well as logreg itself** (173 vs ≈ 176 right of 314): routing the uncertain part to RAG buys nothing.
- **(1) Completing R3 — stopped before any call:** an estimate-only run (`--llm-calls 0`, 0 calls) with a refitted fastText found 274 of R3's 500 prompts in the cache and **226 not**: the multithreaded fastText fit (no seed option) changes the top-10 candidate set of 112 of the 386 records called in C3, and a different candidate set is a different prompt. A completion with one consistent fastText fit needs 226 calls, not the approved 114. **Reviewer decision needed.** For future completions every RAG call now records its candidate set (`candidates` in `calls_<row>.parquet`).
- **Gates part C3b:** offline suite **4,226** expectations, 0 failed, 0 errors (`test-rag.R` 253: the budget settlement, the margin default, the candidate set per call); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. 0 LLM calls.

## Task 13 part C3c — completing R3 (2026-11-11) (branch `task13-partC3c`)
- **Reviewer decision:** option A, permission for 226 calls (≈ 296k tokens) for a clean R3 on one fastText fit. **Rules for part D:** design runs fit fastText with `thread = 1`; every RAG row stores the previous step's predictions in its run folder.
- **All or nothing (new, tested):** with `13b --rag-all-or-nothing` a RAG step that needs more fresh calls than the budget leaves makes **no call at all** (the row is reported as failed). Used so that a fresh fastText fit cannot spend the budget and still leave R3 incomplete.
- **Three new multithreaded fits, 0 calls:** `runs/dev/20261111_094046_c965a3` (240 fresh calls needed), `…_094701_d06b73` (267), `…_095258_ad0e6a` (230) — each above 226, so no call was made. With the estimate run of C3b (226) the four fits needed 226–267 fresh calls of 500: the candidate sets of 230–270 records are stable across fits, the rest change.
- **`13b --m3-thread n`** sets `cfg$m3$thread` (thread = 1: a deterministic fastText fit, as in the gate); an estimate-only run with thread = 1 measures what a reproducible R3 costs.
- **thread = 1, estimate only (0 calls):** `runs/dev/20261111_095923_94eb89` — fastText single-threaded (599 s; top-1 0.700 on the 500, as the multithreaded fits 0.696–0.700) needs **364 fresh calls** (136 of its prompts are in the cache), ≈ 476k tokens at C3's API rate, ≈ $0.07. **Stopped: reviewer decision needed** (226 approved; every multithreaded fit needed 226–267, the deterministic one 364).
- **End-of-part-C gates (on `task13-partC3c`, the final code of part C; R3's completion changes no code):** full gate **166 checks, 0 failed** (Norwegian runs byte-identical to `tests/reference`; M3 with thread = 1 as always); ESCO ladder through the lockbox manifest M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100 (= the documented values); `test-gui-parity.R` 28/0; offline suite at C3b 4,226/0, `test-rag.R` now 255/0.

## Task 13 part C3d — R3 with a deterministic fastText fit (2026-11-11) (branch `task13-partC3d`)
- **Reviewer decision:** option A, permission for 364 calls (≈ 476k tokens), fastText with `thread = 1`.
- **Finding that grounds the part-D rule "design runs fit fastText with thread = 1" (reviewer, 2026-11-11):** four multithreaded fastText fits on the same train core gave **four different candidate lists for 230–270 of the same 500 dev records** (cache hits 274 / 260 / 233 / 270 against the C3 prompts) **while their accuracy stayed at 0.696–0.700**. A non-deterministic first step makes every step after it unrepeatable — the shortlist, the prompts, the LLM answers, the cache — even when its own figure barely moves. The deterministic fit costs a one-off price (136 cache hits instead of ≈ 270, ≈ 364 calls, ≈ $0.07); after that every repetition or completion is free and identical. Together with the second part-D rule (every RAG row stores the previous step's predictions in its run folder) a RAG row becomes reproducible from its run folder.
- **Run** `runs/dev/20261111_113102_ffcb2d` (500 dev records, seed 1; budget 364 calls / 600,000 API tokens, all or nothing; margin): **API 347 calls, 443,004 + 9,460 tokens, $0.072**; 153 from the cache; outcomes coded 480, none 20, invalid 0, http 0; 7 fingerprints. R3 top-1 0.646 (with fallback 0.682), candidate recall 0.964; vs fastText −0.054 [−0.092, −0.022].
- **R1–R3 split (shortlist vs LLM, `docs/results_task13.md`):** top-1 = candidate recall × pick rate; R1 0.882 × 0.717, R3 0.964 × 0.670; R3 − R1 = +0.014 = **shortlist +0.057, LLM −0.043**. Finding: with the stronger shortlist (fastText's candidates contain fastText's own confusions) the LLM's pick rate drops below fastText's own (0.670 vs ≈ 0.726 within the same candidates) — the better shortlist does not make RAG better than the model that produced it.
- **LLM totals of task 13 part C:** fixture 24, pilot 47, C3 1,125, C3d 347 = **1,543 calls** (all within the approvals of 2026-11-08 / -09 / -11); tokens by the API 8,613 + 442 (fixture), 59,840 + 1,225 (pilot), 1,550,641 + 30,575 (C3), 443,004 + 9,460 (C3d).

## Task 13 part C — closing finding for the report (reviewer, 2026-11-11)
- **On a register with a good supervised model an LLM as the chooser makes the shortlist worse; RAG has a role only as the label-free route.** The R1–R3 split: the better shortlist (fastText's candidates, recall 0.964 vs 0.882) adds +0.057, the LLM gives −0.043 of it back; within the same candidates fastText's own first choice is right more often (≈ 0.73) than the LLM's (0.67); and RAG does not route (no threshold reaches 95 % accuracy). What remains is the label-free route (R1: M2a_full -> RAG, 0.632 against the label-free cosine 0.356) for registers without training data. 1,543 calls, all within the approvals.

## Task 13 part D1 — running designs (branch `task13-partD1`)
- **Reviewer decisions on the plan of part D (2026-11-11):** order D1 → D2 → D3 → D4, each on its own branch with a stop; prior_adjust's exponent is a declared tuning parameter tuned on dev on the objective (start 0.5), sweep reported, predicted class shares before / after next to the accuracy; per-class thresholds fall back to the global one under 50 dev records, the applied threshold recorded per class, a shrinkage variant as an option (not the default).
- **Built:** `R/design_run.R` — `design_run()` (a SAVED design only; rows in order, run folder per row with predictions, owner per record, `result.json` with metrics, per-stage coverage, routing, stages, notes; `status.json` per row pending / running / done / failed; progress with elapsed and ETA through `job_progress`; failed rows get the majority row's figures in the table (`imputed`) and a failure table by type); `design_stage_coverage()` (per-stage calibration, 2-fold cross-fitted, then one coverage curve); `design_routing()` (per-class thresholds on the calibrated score, target 0.95 = `labels.rounds.target_accuracy`, < 50 records → global, `shrink = TRUE` option with weight n / (n + 50), cross-fitted evaluation, applied threshold and its source per class). Part-D rules: `design_run()` and `13b` fit fastText with thread = 1 (13b `--m3-thread` overrides); a RAG row stores the previous step's predictions in its row folder (`previous_step_sNN.parquet`) and a rerun of the folder reads them. `prior_adjust` (a post step, `R/design_exec.R::design_prior_adjust()`): p'(c) ∝ p(c) · (train share / predicted top-1 share)^alpha, renormalised per record; alpha declared (`DESIGN_BLOCKS$prior_adjust`, tunes top1 / macro_f1, not coverage95), grid 0, 0.25, 0.5, 0.75, 1, 1.5, 2, tuned on dev (2-fold cross-fitted figure; the all-dev alpha is the one a later run uses), sweep and shares before / after / true dev with their total-variation distance in the notes. `scripts/13c_design_run.R` (dev: a design file or a preset saved first; test: `--row "<row>" --full --regression | --promote` for a row that resolves to a registered method, through `run_benchmark()`); `11_regression_gate.R --runner design` (every gate method as the deliverable preset's design row through 13c). Tested: `test-design-run.R` 67/0.
- **A bug found and fixed in the run:** the first prior_adjust run multiplied scores without renormalising; with different alphas in the two cross-fitted dev halves the per-stage calibration of one half was applied to scores on another scale, and coverage@95 fell to 0.0001 (an artefact). Renormalised per record (the standard prior-shift correction), coverage@95 is 0.3427 (fastText: 0.3402). The first run was stopped and rerun; tested.
- **prior_adjust on Norway dev** (`runs/dev/20261111_121128_ae398e`; `docs/results_task13.md`): ensemble_select -> prior_adjust top-1 0.7407 (+0.0032 [−0.0004, +0.0069] vs the ensemble), macro-F1 +0.0223 [+0.0055, +0.0412], predicted share of 68 0.263 → 0.239 (true 0.204), 64 → 68 errors 146 → 123, TV distance of the shares 0.068 → 0.052; on fastText alone top-1 +0.0002, macro-F1 +0.0161 [+0.0025, +0.0264].
- **The full gate via the design path did NOT complete — the disk filled up.** `11_regression_gate.R --gate full --runner design`: 36 checks before the disk was full, of which M0a, M0b passed (M0b 96 of 10,000 top-1 codes differ, as in every gate on this machine); M3 failed in its prediction step with "No space left on device", every later run then failed to start ("Failed to parse 'renv.lock'" — the lock file itself is unchanged), the ESCO runs likewise. **Not a code failure; the gate has to be rerun.** Cause: every fastText run keeps its model in its run folder (`ft_model.bin` ≈ 0.9 GB + `ft_model.vec`): 22 runs = 21.7 GB of the 25 GB under `runs/`. Freed so far: 2.4 GB of temporary directories of R sessions that no longer exist (3.5 GB free). Deleting the fastText model files of old run folders was refused by the session's safety check (irreversible deletion) and needs the reviewer's decision.
- **Reviewer decisions on the disk (2026-11-11):** (1) all `ft_model.bin` and `.vec` under `runs/` deleted (44 files, ≈ 21.7 GB; the predictions are kept; no reference run contained them; 24 GB free afterwards). (2) **Rule (part D, CLAUDE.md v2 rule 9):** a run keeps its fastText model only with `--keep-model` or for a promotion; otherwise `ft_model_release()` (`R/method_fasttext.R`) deletes the `.bin`, `.vec` and training file after the last prediction and writes `ft_model_record.json` (sha256, size, settings, kept). Applied in `run_benchmark()` (after the dev predictions; a promotion keeps it), `design_exec` (after each scorer's predictions), `crossfit_run()` (after each fold); `02_harness.R` / `13c` take `--keep-model`. Tested (`test-design-run.R` 95/0): a regular design run leaves no `.bin` (row folder and session temp folder), the record is written (thread 1); a regular harness run deletes, `--keep-model` and a promotion keep.
- **Gates part D1 (on the branch):** offline suite **4,323** expectations, 0 failed, 0 errors; `test-gui-parity.R` 28/0; **full gate via the design path** (`11_regression_gate.R --gate full --runner design`: every gate method run as the deliverable preset's design row through `13c_design_run.R --row ... --full --regression`) **166 checks, 0 failed** — **the acceptance criterion "the Norwegian deliverable preset reproduces the committed figures as design rows" is met**; ESCO ladder M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100 (documented); no `.bin` left under `runs/` after the gate; disk unchanged (24 GB free). 0 LLM calls.

## Task 13 part D2 — automatic search on dev (branch `task13-partD2`)
- **Reviewer requirements (2026-11-11):** ASHA on dev with declared parameters (minimum rung, eta, budget), a log per candidate with fidelity, score and time, a convergence curve, the winner as a normal row, BBC-CV as an optional correction; ESCO only as a smoke test; **the search uses only building blocks and layers that are seen, and respects the design's LLM budget (default 0, so no RAG rows unless a budget is set).**
- **Built (`R/design_search.R`, `scripts/13d_design_search.R`):** successive halving, synchronous ("ASHA-style": a rung finishes before the next starts — declared and logged as such). **Fidelity** = the number of train-core records a candidate is fitted on: r_min, r_min · eta, … up to the whole core (`search_rungs()`); every rung is scored on the **same fixed dev sample** (eval_n), so scores compare across rungs; within a rung the members' fits are shared (a fresh cache per rung). The best ceil(n / eta) by the design's objective go on; a single survivor still climbs to the top rung (its full-fidelity figure); the **time budget** (`constraints$time_budget_min`) is checked before every evaluation (a spent budget stops the search; with no evaluation there is no winner, said so). **Log** (`log.parquet`): candidate, row, rung, fidelity, dev records, objective, top-1, macro-F1, seconds, promoted, error (a failing candidate is logged with its error, never dropped). **Convergence curve** (`curve.parquet`): evaluations, elapsed, rung, best at the rung, best at the highest rung reached. **Preregistration:** the search space is saved as a design (`<name>_search_v<n>.yml`) before anything runs; the **winner** becomes a normal row of a saved design (`<name>_winner_v<n>.yml`) with "chosen from N candidates on dev: expect the test figure to be lower"; ties at the top go to the lower candidate id (deterministic). **BBC-CV** (`bbc_estimate()`, Tsamardinos et al. 2018; `--bbc`): on the candidates of the last rung with at least two, B bootstraps of the dev records — best on in-bag, scored out-of-bag — mean and percentile interval next to the naive best.
- **The space (`design_search_space()`):** label-free cosine rungs (titles one vector and max over codes; stemming; stemming with each seen positive layer — notes includes, LLM keywords, LLM typical, data terms — and with notes + LLM; split compounds for Germanic languages), BM25 with a seen layer, logreg, fastText, kNN, logreg + fastText + kNN with vote / RRF / stack / rerank(model), fastText + kNN -> stack, fastText -> prior_adjust, the stack -> prior_adjust; `register -> fastText` only under production; `fastText -> RAG (top 10)` only with an LLM budget > 0 under production. Every row is checked: it parses, all its blocks are built, and every layer it uses (its `layers[...]` plus the titles of any class-text scorer) is **seen** in the context; unseen layers are never generated. **Not searched (declared in the summary):** ensemble_select (its out-of-fold cross-fit per candidate and rung is too costly for a search), the tie-breaker (negative result, registered, in no preset), rerank(llm). fastText with thread = 1 (part-D rule).
- **Tests** (`test-design-search.R` 54/0): the space (seen layers only — an unseen data_terms layer or unseen titles remove their rows; RAG only with a budget and production; register only under production; exclusions declared), the rung schedule, halving (6 candidates, ceil(6/3) = 2 promoted, rising fidelity, same dev records, curve, winner = best at the top rung, saved winner row, the space saved before), the time budget (budget 0: no evaluation, no winner, stopped; a tiny budget: at most one), a failing candidate logged with its error, BBC-CV (below the naive best among equal candidates; near the best one when one is clearly better; reproducible from its seed).
- **ESCO smoke** (`runs/search/esco_isco/esco_smoke/20261111_172550`, no method claims): 16 candidates, 24 evaluations in 39 s, rungs 300 / 900 / 2,043, winner `logreg + fastText + kNN -> stack` 0.6137 (tied with rerank(model)), BBC-CV 0.6070 [0.5263, 0.6938] on 2 candidates of the top rung.
- **The Norwegian search** (`runs/search/norway_nace/nor_search/20261111_172745`; objective top-1; research policy; r_min 5,000, eta 3, rungs 5,000 / 15,000 / 45,000 / 135,000 / 359,559; 5,000 dev records, seed 1; time budget 90 min; BBC-CV B = 1,000; 0 LLM calls): 20 candidates (all seen; no RAG — LLM budget 0; no register — research), 32 evaluations. Rung 1: best `stack -> prior_adjust` 0.6088, `rerank(model)` 0.6082; the label-free rows 0.27–0.41 except `layers[titles+data_terms]` 0.5630 (data terms are learned from train labels: not a label-free row); 7 promoted. Rung 2 (15,000): `rerank(model)` 0.6688, `stack -> prior_adjust` 0.6676, `stack` 0.6662 promoted. Rung 3 (45,000): 0.7058 / 0.7052 / 0.7046 — one promoted. **Winner `logreg + fastText + kNN -> rerank(model)`: 0.7204 at 135,000, 0.7358 on the whole core** (macro-F1 0.5002) → `experiments/norway_nace/nor_search_winner_v1.yml`, "chosen from 20 candidates on dev: expect the test figure to be lower". **BBC-CV** on rung 3 (3 candidates, 5,000 records): **0.7055 [0.6897, 0.7220]** against the naive best 0.7058 — almost no selection optimism among three near-identical candidates (their spread is 0.0012); the correction would matter for a wider field. Curve in `curve.parquet`.
- **The time budget was overrun:** the search took 6,682 s against a budget of 5,400 s. The budget is checked before every evaluation, and the last evaluation (the whole core, with logreg's 55-minute fit) started at 1,798 s and took 4,883 s. As built, the budget bounds the start of an evaluation, not its end. Proposal for the reviewer: skip an evaluation when its projected time (the candidate's previous rung × eta) would exceed the remaining budget.
- **Gates part D2:** offline suite **4,377** expectations, 0 failed, 0 errors (`test-design-search.R` 54); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed** (the engine's existing computation is unchanged: `R/design_search.R` is additive). 0 LLM calls.

## Task 13 part D2b — reviewer decisions on D2 (2026-11-11) (branch `task13-partD2b`)
- **(1) The time budget bounds the end:** a candidate is skipped when its projected time exceeds the remaining budget, logged as "skipped: projected over budget (… s projected, … s left)" (objective NA, never dropped). Projection = its previous rung's seconds × eta; because the members' fits are shared within a rung, the FIRST candidate of a rung (which pays all of them) is projected with eta × the previous rung's summed seconds. The winner comes from the highest rung that was actually evaluated. Tested (eta 1,000 on the fixture: every second-rung candidate skipped, the winner from rung 1).
- **(2) `min_candidates_top` (default 2):** at least that many candidates go on to every next rung, so the top rungs stay a comparison and BBC-CV has something to correct. Every log row carries `selection`: "selection among n", or "learning curve (1 candidate): no selection" for a rung with one candidate. Tested (2 at the top by default; 1 with `min_candidates_top = 1`, named a learning curve).
- **(3) Report rule:** the search finds the best **within its space**; on Norway dev `logreg + fastText + kNN -> ensemble_select` (outside the space: its out-of-fold cross-fit per candidate and rung is too costly) scored higher (0.7386 / 0.7375 on the 10,000-record dev sample, part B / D1) than the search winner `rerank(model)` (0.7352 on that sample, part B; 0.7358 in the search on 5,000). **Every search winner carries the excluded building blocks**: `summary$winner$excluded` and the note "the best within the search space; not searched: ensemble_select, tiebreak, rerank(llm)", printed by `13d` with the winner; the report of a search winner states them.
- **Gates part D2b:** offline suite **4,393** expectations, 0 failed, 0 errors (`test-design-search.R` 70); `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed**. 0 LLM calls.

## Task 13 part D3 — user-added methods (plugins) (branch `task13-partD3`)
- **Built (`R/plugins.R`, `methods/TEMPLATE_method.R`, `methods/TEMPLATE_method.py`):** a plugin is an R file defining `plugin <- list(id, label, needs_labels, declares, fit, predict)` or a Python module with `ID`, `LABEL`, `NEEDS_LABELS`, `DECLARES = {"packages": [...]}`, `fit(texts, labels, cfg)` and `predict(model, texts, top_k)` returning `{"doc", "code", "score", "rank"}` lists (0-based doc positions); a Python user writes two functions and no R. `plugins_load()` reads every file in `methods/`, checks the fields, the id, the declared packages (R installed / Python importable), then **fits on the synthetic fixture's train core and predicts its dev records**, checking the output with the shared `validate_contract()` (columns, contiguous ranks, non-increasing scores, codes in the class universe) and that every record is answered. Valid → registered as method `plugin_<id>` with its `declares` (so it is in `available_methods()`, the picker) **and** as a design building block `<id>` (usable in rows, combiners, the search space is unchanged); invalid → "invalid: <reason>", not registered; a Python plugin without reticulate or Python → "not available: <reason>", not an error. Validation cached by the file's sha256 (`methods/.validation.json`, gitignored): a changed file is validated again. `plugin_add(path)` = "Add method": copies into `methods/` (never over an existing file) and validates. `02_harness.R`, `13b`, `13c`, `13d` call `plugins_load()` at start.
- **Python through reticulate:** **reticulate 1.47.0 installed into renv** (reviewer approval, task 13 plan) with its new dependencies RcppTOML 0.2.3, here, png 0.1-9; `renv::record()` added exactly these four records — no existing version changed (checked record by record), it only rewrote the key order and formatting of `renv.lock` (the diff is large for that reason). The project's Python is `.venv` made with `uv venv` (Python 3.13; gitignored); without it `python3`. reticulate warns that its own optional requirement numpy is not installed in `.venv`; the templates need the standard library only.
- **The templates are working methods** (multinomial naive Bayes on words, Laplace smoothing), the same algorithm in R and Python: both valid on the fixture (top-1 1.0 there — the fixture is easy) and identical on ESCO dev (233 records, smoke: 0.5494 / 0.2345 macro-F1, logreg 0.6180).
- **A template bug the fixture could not show, found on ESCO and fixed:** two ESCO records of class 63 have no words; the R template then had no word count for 63, the class's likelihood term was an empty sum (0) and 63 won every record (top-1 0.000, top-5 0.75). Python counted the class with 0 words (correct). Fixed (a class without words has n = 0) and tested with an empty-text class. Lesson for plugin authors (in the template header? noted here): the fixture validates the contract, not the method's correctness on real data — a plugin's first dev run is the check.
- **Tests** (`test-plugins.R` 34/0): the R template (valid, registered, in the picker, a design block, in a combiner, through the harness as a promotion), the Python template (valid through reticulate, the same fixture answer as R; "not available" without Python), invalid plugins (missing field, contract violation, undeclared package, bad id, no `plugin` object — each with its reason, none registered), the hash cache (a changed file re-validated), `plugin_add` (valid; never overwrites; .R/.py only), the empty-text class.
- **Gates part D3:** offline suite **4,427** expectations, 0 failed, 0 errors; `test-gui-parity.R` 28/0; quick gate **48 checks, 0 failed** (with `plugins_load()` in the harness: the existing computation is unchanged). 0 LLM calls.

## Task 13 part D4 — the Design tab (branch `task13-partD4`)
- **Reviewer decision on D3 (2026-11-12): plugin validation edge cases.** The template headers state that the fixture validates the CONTRACT, not whether the method is right on real data; the first dev run (`scripts/13b_design_dev.R`) is the real check. `.plugin_validate()` adds two edge cases on the fixture: (a) a class whose training texts have no words (two records `""`/`"   "`, class `ZZ_EMPTY`): it may win at most 5 % of the fixture's dev records (the ESCO bug won all of them); (b) a text without words and a text without known words must both be answered within the contract. Both templates pass; the reintroduced ESCO bug and a template that skips word-less texts are rejected with their reason (tested). `PLUGIN_VALIDATION_VERSION = 2`: a cached validation from an older version of the checks is re-checked. The unseen test texts of the fixture remain for task 15.
- **Built (`R/mod_design.R`, `inst/www/design.js`, CSS from the mockup, i18n `design.*` in en/nl/de):** screen 4 as in the mockup — preset picker (built-in: standard ladder, deliverable, baselines; saved presets; "My design (unsaved)" as soon as the text leaves the preset's) with **Save as preset** (`design_save(preset = TRUE)`, a versioned read-only file under `experiments/<project>/presets/`); the **text field parsed live** (debounced 350 ms; `design_parse` with the project's information policy); the **builder** (the mockup's 16 buttons, then the grammar's other tokens, then the user-added plugin blocks) inserting at the cursor with the spacing rule of `design_builder_insert()`; **What will run**: per row the chips (orange edge = fitted on train, teal edge = uses the LLM, conditions, planned blocks greyed), its explained errors, warnings (duplicate rows), what it resolves to (a registered method or "composed pipeline"), its time; the ablation warnings with the rows in between; the legend and row count; the **cost box**; **Run design (dev)** (the design is saved first — `design_new` + `design_save`; an invalid design is neither saved nor run — then `design_run` on dev as the one background job, `design_run_job`); **Automatic search** (time budget 10–240 min -> `design_search` as the job, `design_search_job`); the **lockbox counter** ("Test set used: N×", `lockbox_uses()`); the **information policy** in the nav note; Next to Results. `app.R`: a static container `wb_design` (the field keeps its text across navigation), `plugins_load()` at start.
- **The cost box shows measured times only (CLAUDE.md honesty rule).** `design_time_index()` collects the stage timings of earlier dev runs of this project (`runs/dev/*/stages.json`, `runs/design/<project>/**/result.json`); `design_cost()` per row: the same canonical row measured -> its latest stages (fit time as measured — the fit is on the train core, independent of the dev sample — plus predict time scaled linearly to the chosen number of dev records); otherwise every scoring/combining step measured on its own (a member's measurement preferred for a member) -> their sum; otherwise **"not measured"**, left out of the total, and the box says for how many rows the time is measured. A cosine step inside a composed row is not looked up by the block alone (one rung among many). Rows resolving to a registered method also show their **last harness run** (`design_harness_times()`, labelled with its mode, never in the dev total). LLM calls: the same row measured -> the records that reached its LLM steps, scaled ("≈"); otherwise the declared upper bound ("≤").
- **During a run the box is the status box** (the job's elapsed time, the current row from `design_run`'s stage, %, ETA; the rows are marked from the run's `status.json`: done / running / failed); at the end "Done — N rows on dev · s · rows are in Results"; failed or cancelled show the last log line.
- **Deviations from the mockup:** (1) a row of fields under the cost box — name, objective, dev records, LLM budget (calls, tokens): a design is saved under a name with its objective and constraints (spec 4, D1), the mockup has no place for them; (2) preset "Norwegian deliverable" is labelled "Deliverable (the full gate's rows)" (v2 rule 1: nothing dataset-specific outside `config/`); (3) the chips show the canonical row (e.g. `tf-idf` -> `tf-idf → cosine`: the scorer is explicit, as it will run); (4) the per-row progress bar fills on a finished row only (the progress within a row is not measured; the running row is outlined); (5) the nav's Previous goes to the last sub-tab of Label (the shell's existing navigation); (6) the builder tokens are the design language and are not translated.
- **Tests** (`test-mod-design.R`, 157 expectations): the page's parts, builder tokens are grammar tokens and insert like `design_builder_insert()`, live parsing (chips, edges, resolved method, "not measured", explained errors, the research policy refusing RAG), measured-only cost (a measured row scaled; an unmeasured row and an unmeasured combiner stay NA), presets and Save as preset, **Run saves the design before the job and runs it on dev as a real background job on the fixture** (finished, `summary.json` with both rows, "Done" in the box; an invalid design is neither saved nor run), every `design.*` key in en/nl/de with the same placeholders. **Browser check** (Chromium on the Norwegian project): builder clicks at the cursor, live chips, preset -> "My design (unsaved)", policy note, a 2-row run on 500 dev records from the Run button to "Done" with the status box in between; no JavaScript errors.
- **A hard-coded UI string found by the suite and fixed:** the slider's unit `" min"` (`test-i18n.R` scanner); now `design.min_unit` in en/nl/de. A label only; no engine computation changed.
- **Gates part D4 (the last part of task 13):** **full gate via the design path** (`11_regression_gate.R --gate full --runner design`) **166 checks, 0 failed**; **ESCO** (`config/esco_isco.yml`, `--regression`) M0a 0.0918, M1_stem_maxcode 0.3509, M2a_kw_maxcode 0.3887, M2a_full_maxcode 0.4224, M0b 0.6100 — identical to the reference; offline suite **4,705** expectations, 0 failed, 0 errors (after the i18n fix; before it 4,700 with that 1 failure); `test-gui-parity.R` 28/0. 0 LLM calls in D4.

## Task 13 closed — reviewer decisions (2026-11-12)
- **Task 13 accepted.** Screen 5 (Results & report) is task 14; the task file follows.
- **Time estimates: strictly measured stays the rule.** A composed row whose steps ALL have a measurement may show a second line "≈ sum of step measurements", grey and labelled as such; if one step lacks a measurement: "not measured". Never an estimate without a label. (D4 currently shows such a row as "from its measured steps" and counts it in the total; this is to be changed at the start of task 14.)
- **For the start of task 14:** loading the dev context (≈ 70 s on Norway) gets its own phase in the status box ("loading dev context…"); the format warning of `cls_codes_under_one` (one argument too many) is fixed.

## Task 14 — plan approved (reviewer, 2026-11-12)
- **(1) Earlier promotions:** a row shows an earlier promotion of the same row (same resolved method or canonical text, same splits manifest hash) with its date and reason, not counted again; regression runs never.
- **(2) Composed rows** are promoted through `design_promote_row()` (learning steps on the full train core, stack / rerank(model) on the full dev set, ensemble_select with out-of-fold weights from train, thresholds from the row); RAG rows only when every call is already in the cache, otherwise refused with the reason.
- **(3) Aggregate correction:** the calibration estimator primary, matrix inversion secondary (negative shares reported, never clipped silently); the matrix estimated on dev (or an audit sample) and applied to test; halves of dev for dev rows. **The audit variant is the production version:** the matrix from a round's audit sample corrects the totals of the auto-coded part.
- **(4) Audit batch from the routing slider** only for promoted rows, frame = the test predictions >= t; not for dev rows.
- **(5) Quarto CLI and TinyTeX** are installed outside the repository.
- **(6) Gates:** part 0 quick gate + suite; part A quick gate, suite and the promotion acceptance test; the full gate (design path), ESCO and parity at the end of part C.

## Task 14 part 0 — carried-over items (branch `task14-part0`)
- **Loading phase:** `design_run()` and `design_search()` report `DESIGN_LOADING_STAGE` ("loading dev context…") through `progress` and `job_progress` before building the dev context (≈ 70 s on Norway); not when a context is passed in. A progress message only; nothing is computed differently (tested).
- **`cls_codes_under_one`:** the classes table passed the plural's argument to the singular key (no placeholder) -> "one argument not used by format". Fixed in `R/mod_data.R`. New static test `test-i18n-arity.R`: every `i18n()` call with a literal key (or keys chosen by `if`/`else`) passes as many arguments as the English string has placeholders (positional `%1$s` counted by their highest index); it fails on the old code and found nothing else.
- **Cost box (reviewer decision):** MEASURED = the same canonical row measured on dev (fit as measured; predict scaled to the chosen number of dev records, then labelled "(measured on N records; the predict time scaled)"). A composed row whose steps ALL have a measurement gets a grey line "≈ sum of step measurements: … (not a measurement of this row; not in the total)"; one step without a measurement -> "not measured". The total counts measured rows only. (D4 had shown the sum of steps as "from its measured steps" and counted it.)
- **Gates part 0:** quick gate **48 checks, 0 failed**; offline suite **4,726** expectations, 0 failed, 0 errors; `test-gui-parity.R` 28/0. 0 LLM calls.

## Task 14 part A — the table, promotion, drill-down (branch `task14-partA`)
- **Built:** `R/results.R` (the reader: the table, CIs, drill-down, paired comparison, experiment log; read-only, never the test set), `R/design_promote.R` (promotion), `R/mod_results.R` (screen 5 as in the mockup), `results_promote_job`, i18n `results.*` in en/nl/de, static container `wb_results` in `app.R`.
- **Promotion (reviewer decisions 1, 2):** a row that resolves to a registered method is promoted through `run_benchmark(..., promote = reason)`; a COMPOSED row is wrapped as a temporary registered method (`designrow_<hash>`) and goes through the SAME harness path (sealed splits, evaluation subsample and weights, bootstrap, calibration, lockbox log), so both kinds are measured alike. Wrapper fit routing: learning steps fitted once on the harness's train core and kept for the test documents; stack / rerank(model) fitted on all of dev, ensemble_select weights out-of-fold on the train core, prior_adjust's alpha and class weights frozen from all of dev; then applied unchanged (test: no combiner is fitted on the scored documents). The harness's dev predictions (its calibration step) are the row's dev-run predictions (stack/rerank cross-fitted within dev), never in-sample. `promotion.json` per run (design, version, row, canonical text, method, splits manifest sha256, policy, reason, date, fit routing); fastText models of a promoted row are kept with their `ft_model_record.json` (D1 rule). An earlier promotion of the same row (same canonical text or resolved method, same splits manifest hash, logged with scope "promotion") is returned with date and reason and not run or counted again. **RAG / rerank(llm) rows are refused before anything is read** (whether every call is cached can only be known from the test texts, and reading them is itself a test access); no reason -> refused before anything is read (tested: the lockbox log is unchanged).
- **Engine changes (new paths only; the dev path unchanged):** `design_exec_row(fitted = ...)` applies a row with the dev-fitted parts (and returns `$fitted` on dev); `ctx$models` keeps a scorer's model for other documents (only in the promotion wrapper); `design_prior_adjust(w = ...)` takes frozen class weights. `design_run()` now passes out-of-fold member predictions to **ensemble_select** rows (`design_row_oof`, 2 folds on 20,000 core records, as 13b): **before, such rows failed in every design run** (they were imputed with the majority row's figures; found while planning part A). `design_run()` writes per row `eval_docs.parquet` (the evaluation table with the cross-fitted calibrated score and the true class's rank) and `results_ci.json`, and `valid`, `n_dev`, `policy`, `objective` in `summary.json`. `run_benchmark()` writes one extra file, `eval_calibrated.parquet` (the per-record calibrated score it already computed; the regression gate compares named artefacts only) — for the test coverage CI and the routing slider. No metric changes.
- **CIs:** percentile bootstrap, B = 1,000, stratified by true class (the harness's scheme), vectorised (each resample = one weight vector of weight x draws; per-class sums with `rowsum`): 10 s per row at 44,000 records (the first, per-resample `data.table` version took 78 s for four rows of 2,000). Coverage@95 CIs hold the calibration fixed (the stored calibrated scores). Computed in the run jobs (`design_run`, `design_promote_row`) and cached; **the screen only reads caches** (no bootstrap in the GUI process). Test top-1 / top-10 / macro-F1 CIs are the harness's own (`eval_bootstrap.json`). Note: a stratified bootstrap fixes the class composition, so a one-class predictor (majority) has a zero-width interval — the harness's property, reused unchanged.
- **The table:** rows in design order; top-1, top-10, coverage@95 with CIs, macro-F1, seconds per 1,000 records, LLM answers and tokens per record (from `calls.parquet`), split (dev / dev → test), policy label; ids on request; failed rows "failed (TYPE): shown with the majority row's figures (imputed)"; promoted rows show dev → test and the note that the gap is the optimism of exploring; the "Promote n rows" button counts the ticked rows; the confirmation states the counter (used so far N×, afterwards up to N+n×), needs a reason, and runs the promotions as the one background job. LLM rows have no checkbox (refused, with the reason on hover).
- **Drill-down per row** (dev, and test for promoted rows): seen/unseen, per class (30 largest on screen, all in the report), confusions top 20, reliability (ECE, Brier, 10 bins on the calibrated score), coverage curve, per-stage figures, RAG outcomes with the number of distinct provider fingerprints, the not-a-class block (promoted rows: what the excluded classes were coded as; dev runs leave the excluded classes out), the search log and convergence curve for search winners. **Paired difference** of two rows on the same records (refused with the reason on different records), computed on request ("Compare"): vectorised like the CIs, the harness's metric definitions and point estimate (tested against `paired_bootstrap`). **Experiment log:** designs saved, design runs, searches, promotions, with split, date and policy.
- **Two GUI faults found in the browser and fixed:** (1) the paired comparison ran while the screen rendered with the harness's per-resample `paired_bootstrap` and kept the session busy for minutes (outputs froze); now on request and vectorised; (2) selects re-rendered on their own value change and snapped back (`isolate`).
- **Tests** (`test-results.R`, 119): the evaluation tables; the table reproduces each row's `result.json` figures and the CIs bracket them; no test figure without a promotion; promotion of a registered and a composed row (scope "promotion" with the reason, counted, `promotion.json` with the splits hash, `eval_calibrated.parquet`); an earlier promotion reused (also from another design with the same canonical row) and not counted; the composed row's dev predictions are the cross-fitted ones and test is scored without any combiner fit; LLM rows and missing reasons refused before anything is read; paired comparison; drill-down; the screen (CIs, Promote 2 rows, no reason -> nothing runs, the job promotes, dev → test, drill-down on test, paired). **Browser check** on Norway (`screen5_check_v1`: 4 cheap rows on 2,000 dev records; nothing promoted): table with CIs, promote button and confirmation, drill-down, paired +0.076 [+0.059, +0.092], experiment log; no JavaScript errors.
- **Found, not mine:** the harness on the 42-record fixture warns "argument is not numeric or logical" (`mean(per$f1)` in `R/metrics.R`, an empty stratum) — also for the plain majority row; unchanged.
- **Gates part A:** quick gate **48 checks, 0 failed** (with the harness writing `eval_calibrated.parquet` and the executor's new apply path: the existing computations are unchanged); offline suite **5,026** expectations, 0 failed, 0 errors (incl. the promotion acceptance test, `test-results.R` 119); `test-gui-parity.R` 28/0. 0 LLM calls; no promotion on Norway (lockbox counter unchanged at 1).

## Task 14 part B — routing, aggregate block, curves (branch `task14-partB`)
- **Reviewer decisions on part A (2026-11-12):** (1) harness runs without `eval_calibrated.parquet` (before part A) keep a point estimate of test coverage@95 without a CI, with a footnote. (2) **The audit frame from the routing slider is the evaluation subsample** (records with calibrated score >= t): a probability sample from the test population with known weights, so the audit is a **second-phase sample**; the weights go along: the inclusion probability is pi_audit x pi_subsample (the analysis weight 1 / (pi_audit x pi_subsample)). In production the frame is the unlabelled population. (3) The `mean(per$f1)` warning in `R/metrics.R` is fixed; a CI of zero width gets a short explanation ("stratified bootstrap: a one-class predictor has no spread").
- **`R/metrics.R`:** a stratum without valid classes gave `mean(NULL)` (NA with a warning); now NA without the warning — the same values (quick gate). **Zero-width CI:** the table explains it ("stratified bootstrap — a one-class predictor has no spread"); a test coverage@95 without an interval has the footnote of decision 1.
- **Routing as one slider** (`results_routing()`, the screen's Routing panel): threshold 0.50–0.99 on the calibrated score of a chosen row: share coded automatically (weighted), the EXPECTED error in the auto part (1 − mean calibrated score there) and the MEASURED error on the evaluation records, records to manual coding in the population the evaluation set represents (dev: its records; a promoted row: the test subsample weighted to the test population). Per-class thresholds (a dev row's `routing$thresholds`, fitted on all of dev) on request. **"Create audit batch for this threshold"** only for promoted rows (decision 2): `batch_from_spec(frame = "subsample")` -> `audit_second_phase()`: frame = the promoted run's evaluation subsample with calibrated score >= t, per text unit; a unit's n = the sum of the subsample weights of its frame records (1 / pi_subsample), stratified by predicted class, PPS on n (Poisson); `batch_create`'s weight n / pi_audit = sum(1 / pi_subsample) / pi_audit, i.e. inclusion pi_audit x pi_subsample per record; the manifest records the second phase (first phase, frame, weight formula, "in production the frame is the unlabelled population"). The existing audit path is unchanged.
- **The aggregate block (`R/aggregate.R`; decision 3):** per class the true share, the naive (predicted) share and the misclassification bias; corrected shares by the **calibration estimator** p_hat_i = sum_j P(true = i | pred = j) q_j (primary: always a distribution) and **matrix inversion** p_hat = solve(M', q) with M_ij = P(pred = j | true = i) (secondary: negative shares reported, never clipped; "not computable" with the reason when M is singular); records without a prediction form a column "(none)" in the calibration estimator; a predicted class that never occurs in the calibration sample keeps its mass (counted). Percentile bootstrap (B = 1,000) resampling the calibration sample (the matrix) and the target (the predicted shares), both stratified by true class — so in validation the CI is about the error relative to the target sample's own composition; in production (truth unknown) the target is resampled simply. Settings: **dev rows** — dev halves by text unit; **promoted rows** — the matrix from the row's dev evaluation applied to its test subsample (weighted); **production** — `aggregate_from_audit()`: the matrix from a round's blind audit sample (its analysis weights) corrects the predicted totals of the auto-coded part. The screen computes it on request ("Compute") and caches it in the row folder.
- **Something that looked too good, and its cause:** the first version of the dev-halves setting AVERAGED the two directions (half 1 corrected with half 2's matrix and vice versa). On Norway (fastText, full dev) that gave a total variation of 0.0011 from the true shares against 0.017 for each half on its own: together the two half-matrices rebuild the matrix of all of dev, and the average nearly reproduces dev's own shares (the in-sample identity the reviewer warned about). **Now one direction is reported** (half 1 corrected with the matrix of half 2, against half 1's own truth) and the other is shown as a check; never averaged (tested).
- **Norway, the 68/64 case (dev, `runs/design/norway_nace/aggregate_check_v1/20261112_200649`, all 39,957 dev records of the valid classes (of 44,080 dev records; excluded classes left out), fastText thread = 1; half 1 = 20,320 records by text unit, matrix from half 2 = 19,637):** fastText **68: true 19.87 %, predicted 24.32 % (+4.45 pt), corrected 20.20 % [19.83, 20.57]; 64: true 3.14 %, predicted 4.55 % (+1.41 pt), corrected 3.13 % [3.01, 3.26]**; total variation from the true shares 0.062 naive -> 0.017 corrected (check direction 0.060 -> 0.018). kNN: 68 predicted 27.42 % (+7.55 pt) -> 20.30 % [19.91, 20.65]; TV 0.101 -> 0.023 (check 0.096 -> 0.022). The 68 over-prediction of task 13 is visible, and the corrected share lies within about 0.3 pt of the truth with the truth inside the CI for both classes. Matrix inversion was **not computable** on Norway (2–3 classes without records in a half: M singular) — reported, not patched; on the fixture and the synthetic tests it is computed. Dev figures only: no promotion was made.
- **The two curves** (`results_plot_topk`, `results_plot_coverage`): top-k accuracy k = 1…10 and coverage–accuracy (95 % dashed, 90 % dotted), one line per selected row, rows on / off with checkboxes; the routing threshold as a marker on the coverage–accuracy curve (dev rows); the same functions draw the report's static versions (part C). Fixed plot size (a width that follows the page can loop).
- **Fixed during the browser check:** `t[!failed]` is a data.table not-join on a variable `failed` (it worked in the tests only by accident of scope) -> `failed == FALSE`; the routing figures had no large-number style on this screen.
- **Tests:** `test-aggregate.R` 32 (the hand-computed 3-class example for both estimators, weights, the in-sample identity, bias and CIs, negative inversion shares reported, singular M reported, the "(none)" column, the three settings, one direction not an average); `test-results.R` 135 (+ routing figures, the second-phase audit batch: frame >= t, n = the sum of the subsample weights, weight = n / pi; the screen's routing panel, the aggregate block on request, the curves). **Browser check** on Norway (`screen5_check_v1`): routing panel, aggregate block (dev halves), curves; no JavaScript errors.
- **Gates part B:** quick gate **48 checks, 0 failed**; offline suite **4,907** "expectations", 0 failed, 0 errors; `test-gui-parity.R` **12/0**. **The totals fell (5,026 -> 4,907; parity 28 -> 12) and that was checked before calling it green:** testthat's `nb` counts captured WARNINGS as expectations, and the `mean(per$f1)` warning fired in every harness run on small samples. Verified on the parity file alone: old `R/metrics.R` nb = 28 with 20 warnings, fixed nb = 12 with 4 warnings — nb fell by 16, exactly as many as the warnings; the file's `expect_*` calls are 12 (6 + 3 + 3). **The suite totals reported in earlier parts include captured warnings**; no test was lost. 0 LLM calls; no promotion on Norway.

## Task 14 part C — report, OpenML-style export, research bundle, multi-project block (branch `task14-partC`)
- **Reviewer decisions on part B (2026-11-12):** (1) matrix inversion with classes without calibration records stays "not computable" with the reason (secondary, unstable with 83 classes anyway); no sub-matrix. (2) Quarto CLI and TinyTeX are installed at the start of part C, outside the repository. (3) Two notes for the record:
  - **The 0.0011 case — an example of the in-sample identity.** A confusion-matrix correction validated on the sample its matrix came from reproduces that sample's true shares (exactly, for the calibration estimator). The first dev-halves version of the aggregate block averaged the two directions (half 1 corrected with half 2's matrix and vice versa); together the two half-matrices rebuild the matrix of all of dev, and the average gave a total variation of **0.0011** from dev's true shares on Norway (fastText), against **0.017** for each half on its own. The 0.0011 is the identity, not a quality figure. Rule: the matrix comes from another sample than the one corrected, and two cross-applied directions are reported separately, never averaged.
  - **The corrected test-suite count.** testthat's `nb` (summed as "expectations" in the gate scripts) counts captured WARNINGS as well as `expect_*` results. The `mean(per$f1)` warning, fixed in part B, fired in every harness run on small samples, so **every suite total reported before task 14 part B includes those warnings**. The drop at part B (5,026 -> 4,907; parity 28 -> 12) is that warning disappearing (verified: parity nb −16 = warnings −16), **not a loss of tests**. From part B on the totals contain far fewer warnings; the number of failed tests and errors (0) is the figure that matters.
- **Quarto and PDF:** Quarto CLI 1.5.57 installed under `/opt/quarto` (outside the repository). TinyTeX was installed and **removed again**: its package manager cannot reach CTAN from this container (403 on every mirror) and the TinyTeX-1 bundle lacks the packages Quarto's PDF template needs (`scrartcl.cls`, `caption.sty`). **PDF is made through Typst**, bundled with Quarto (no LaTeX, no download); the report avoids callouts, whose Typst rendering downloads a font package (also blocked). On the reference machine LaTeX may be available; the Typst route works everywhere.
- **The report (`reports/design_report.qmd`, `scripts/14c_report.R`, `render_design_report()`, `R/report_design.R`):** parameterised by project config, design run and rows; HTML, PDF (Typst) and Word; the Quarto R session gets this session's library paths (renv) and reads the code from the engine root and the run data by explicit paths. Contents: a banner (project, design and version, run, date, engine commit, design sha256, LLM models, number of distinct provider fingerprints, "validated: n promoted row(s)" or "not validated"); the design verbatim (rows, objective, policy, splits version and manifest hash, seed, constraints, layer versions with the seen flag); the table (dev; promoted rows dev → test with the status "validated (promoted DATE)", others "exploratory (dev)"; the zero-width and no-test-CI notes); the top-k and coverage–accuracy curves; paired differences of every row against the best dev row; per row seen/unseen, calibration, confusions, per class, per stage, RAG outcomes and fingerprints, and for promoted rows the test per-class table and the not-a-class block; the aggregate level for the best row and every promoted row; the search log for search winners; the prompts verbatim (from the layers' manifests and RAG rows); the error framework (seven lines filled from the run: representation, measurement, processing, model, contamination, output, time); hardware (recorded by `design_run` from part C on: CPU, cores, RAM, GPU, OS, R; older runs: the rendering machine, said so); a sign-off block (analyst, methodologist). The report writes the figures of its table to a file; **the parity test compares them with the screen's `results_table()`: equal to 1e-12**. Norway (`aggregate_check_v1`): HTML, PDF (9 pages), Word in 40 s.
- **The OpenML-style export (`openml_export_row()`, `docs/openml_export_schema.json`, `docs/openml_export.md`):** one JSON per row and split (dev; test only for a promoted row): task (project, evidence, target, classes, splits version and manifest sha256, evaluation split / procedure / weighting / excluded classes / measures), flow (canonical row, the row as written, the method it resolves to or null, design name / version / sha256, every block with its declared files and packages with installed versions, layer versions, engine commit, policy, objective), run (id, time, split, the predictions file in the contract with sha256 and record count, evaluations with intervals and how they were computed, setup, versions, hardware, the lockbox record for test). **Every export is validated against the schema** by `json_schema_check()` (the subset the schema uses: type, required, properties, items, enum, pattern, minimum, `$ref`; no new package); an export that does not validate is not written. The mapping to an OpenML upload is documented (one step later; not done now, bouwplan §7).
- **The research bundle (`research_bundle()`):** the design, per row `result.json`, `eval_docs.csv` (readable without the workbench), predictions, CIs, the OpenML-style exports, per promoted row the harness's files of its one test measurement, the prompts, the rendered report, `README.md`, `reproduce_metrics.R` (base R only) and `MANIFEST.json` (sha256 per file); never overwritten. **In a clean session (`Rscript --vanilla`) the bundle reproduces a row's top-1, top-10 and macro-F1 from its `eval_docs.csv`**: Norway fastText max abs diff 2.2e-16, kNN 4.4e-16 (tested on the fixture < 1e-12). Texts are not in the bundle.
- **The multi-project block (`results_multiproject()`, `results_plot_cd()`):** for a design NAME, the latest run of that name in every project config; rows matched by canonical text (only rows in all projects); scaled performance per project (the majority row = 0, the best = 1); ranks (1 = best); Friedman test; Nemenyi CD = q_0.05(k) sqrt(k (k + 1) / (6 N)) (Demšar 2006; q for k = 2..10); a CD diagram; with fewer than 5 projects a warning that the ranks describe and do not test. The weight of a project's evidence comes from its config (`project.evidence`, documented in `config/schema.yml`; `esco_isco.yml`: "smoke test"), never from its name in the code (v2 rule 1). Shown on screen 5 only when the design ran on more than one project. **ESCO + Norway (`multi_check`, 6 rows, dev):** mean ranks kNN 1.50, fastText 2.00, stemming -> tf-idf(max over codes) 2.50, tf-idf 4.25, BM25 4.75, majority 6.00; Friedman χ² = 9.06, p = 0.11; CD = 5.33 ranks — with 2 projects nothing is distinguishable; ESCO labelled a smoke test.
- **Screen 5:** "Make report" (formats HTML / PDF / Word), "Export runs (OpenML-style JSON)" and "Research bundle", each as the one background job, the produced files listed; "What the report contains" next to the button (mockup); the multi-project block.
- **Corrected in part B's record:** the Norwegian aggregate case ran on the 39,957 dev records of the valid classes (of 44,080 dev records), not "44,080" as written in part B's entry and status report; the halves (20,320 + 19,637) add up to 39,957.
- **Tests:** `test-export.R` 60 counted by testthat, of which 11 captured warnings (the export validates; the check finds a bad pattern, enum and a missing field; no test export without a promotion; a promoted row's test export with its lockbox record; the bundle: files, manifest hashes, the clean-session reproduction, never overwritten; the multi-project block on two fixture projects: N, k, the CD formula, the warning, scaled 0 / 1, ranks, one project -> no block; the report renders, its figures equal the screen's, "validated" for the promoted row, error framework and sign-off present; the screen's report and export jobs).
- **Gates part C (the last part of task 14), run after a container restart killed the first attempt:** offline suite **5,006** (testthat's count, warnings included; 248 warnings), 0 failed, 0 errors; `test-gui-parity.R` 12/0; **full gate via the design path** (`11_regression_gate.R --gate full --runner design`) **166 checks, 0 failed**; **ESCO** (`--regression`) M0a 0.0918, M1_stem_maxcode 0.3509, M2a_kw_maxcode 0.3887, M2a_full_maxcode 0.4224, M0b 0.6100 — identical to the reference. 0 LLM calls in task 14; lockbox counter on Norway unchanged at 1×.

## Task 14 closed — reviewer decisions (2026-11-13)
- **Task 14 accepted.** Next: **task 14b (production export) before task 15** — one promoted pipeline as a minimal artefact with `predict_new(texts, covariates)` -> codes, calibrated scores, routing decision; task 15 then closes with parity, validation and handover.
- **PDF through Typst on both machines;** LaTeX is dropped.
- **The 39,957 / 44,080 correction is an example in the instruction book:** "dev records" and "dev records of valid classes" are two numbers, and a report always says which (`docs/instruction_book_notes.md`, collected for task 15, with the 0.0011 case and the warning count).

## Task 14b — production export: plan approved (reviewer, 2026-11-13)
- **(1) Form:** a folder with a fixed `source()` order (`export.R` -> `predict.R`); no R package.
- **(2) Artefacts are saved at promotion time, never refitted at export.** Promotions made before task 14b (none on Norway; fixture tests only) carry no saved artefacts and **are not exportable**; the export says so.
- **(3) Export validation** (predicting the evaluation subsample's texts with the export and comparing with the promotion's stored predictions) is logged in the lockbox log with scope **"export-validation"**, visible, **not counted**: no metric is computed, only predictions compared. As soon as a metric would be computed it is a promotion.
- **(4) Training-derived data** go into the export when the row needs them (a kNN index, a register table), their size is reported and the README names them explicitly; raw training texts only for `register` rows (which under the research policy are no pipeline step anyway).
- **(5) The clean session** uses a temporary library with only the export's packages, linked from the project library; the real `renv::restore()` from the export's lockfile is on the validation list of task 15 (reference machine).

## Task 14b part A — the production export (branch `task14b-partA`)
- **Artefacts saved at promotion (decision 2):** `run_benchmark(..., promote = reason)` now writes `artefacts.rds` (the fitted model, the calibrator, the text variant, the valid classes) and `dev_routing.parquet` (the promoted model's dev predictions: predicted class, score, calibrated score, hit) — only for promotions; regression and sample runs write nothing new (quick gate). For a composed row the model is the `designrow_` wrapper's: its members' fitted models, the stack / rerank fit, ensemble weights, prior-adjust alpha and class weights.
- **`export_production(cfg, root, promotion_run)` (`R/export_production.R`)** builds a folder with a fixed source order (decision 1): `export.R` (sources `R/` in the workbench's load order, then `predict.R`), `R/` = the shared base (`text_locale.R`, `config.R`, `project.R`, `units.R`, `contract.R`, `registry.R`, `calibrate.R`; packages `data.table`, `jsonlite`, `stringi`) + the files named by the **declarations** of the method and of every block of the row (+ the executor's declaration for composed rows, + the plugin loader's for plugin rows), copied verbatim; `artefacts/` = the slim model (`model.rds`; for composed rows without dev texts, without the training core — only its label shares, which prior_adjust reads —, without `.tuning`, file paths or caches), the fastText binaries (paths rewritten relative to the export), the calibrator, `thresholds.json` (global threshold for the project's target accuracy and per-class thresholds for classes with >= 50 dev records, else global, fitted on the promotion's dev predictions — the task-13 D rule) and `settings.rds` (text roles and variants, locale, classes); `predict_new(texts, covariates = NULL, top_k = 10, ids = NULL)` -> the contract (doc_id, code, score, rank) + `score_calibrated` (rank 1), `route` (auto / manual) and `threshold_used`; `covariates` = the project's other text roles, the document text built by `proj_doc_text()` exactly as in the workbench; `predict_cli.R` (CSV in, CSV out); `renv.lock` = the declared packages and their recursive hard dependencies, filtered from the project lockfile (offline); `README.md` with provenance and model card generated from the run artefacts (design row verbatim, design / splits / layer provenance, promotion id / date / reason, report hash when a report was rendered, policy, contamination caveat; test figures with CIs, routing figures at the thresholds, seen / unseen gap, weakest classes, training-derived data named, model size; how to run; how to re-audit); `MANIFEST.json` (sha256 per file). Never overwritten.
- **Refused, with the reason:** promotions without saved artefacts (made before task 14b: not exportable); rows with an LLM step (RAG, rerank(llm); token budget 0); the top-2 tie-breaker (it refits a cosine model on the raw training texts at prediction time — exporting it would carry those texts, decision 4); register rows whose table exceeds 50 MB.
- **The clean session (decision 5):** `export_run_clean()` — a temporary library with only the packages of the export's `renv.lock` (linked from the project library), `Rscript --vanilla`, `R_LIBS_USER` / `R_LIBS_SITE` empty; nothing but the export is sourced.
- **The declaration check found real gaps, completed in the declarations (v2 rule 8), not patched in the export:** (1) the `logreg` building block declared text2vec, Matrix, LiblineaR but its file also loads **SparseM** (the registered method's own declaration had it, so only composed rows failed); (2) the shared base needs **stringi** (`text_locale.R`); (3) the design executor uses **digest** — it now has its own declaration `DESIGN_EXEC_DECLARES` (files `design.R`, `design_exec.R`; packages data.table, digest); (4) the plugin loader needs **digest** and **`design.R`** (`.blk()`, `DESIGN_BLOCKS`) — `PLUGIN_LOADER_DECLARES`; (5) a registered plugin kept only its file's base name — it now also records its path (`plugins.R`), so the export can copy it.
- **findGlobals:** a walk from `predict_new()`, `predict_units()`, `apply_calibration()`, `proj_doc_text()` and the method's predict over every function they call (`codetools::findGlobals`, called functions; data.table's NSE helpers known). For a registered row (logreg) and the plugin row the report is **empty**. For composed rows it lists functions of **other** blocks' branches of the executor (`design_exec_row` contains every block's branch: RAG, tie-breaker, cosine scorer, and `.macro_f1_vec`, which only alpha TUNING reaches — the export applies a fixed alpha); `export_classify_missing()` maps each to its defining file: a function from a file the export carries or that is defined nowhere **fails** the check; one defined only in a file of a block the row does not use is reported as "not reachable for this row" (tested: never a file the row's blocks declare). The prediction of every test record ran without error, i.e. every path that executed resolved. **Deviation from the acceptance criterion "findGlobals is empty":** it is empty for single-method rows; for composed rows the remaining entries are the executor's branches of unused blocks, listed and classified, not hidden.
- **Fixture results (tests):** a registered row (logreg), two composed rows (`logreg + fastText -> stack`, `fastText -> prior_adjust`) and the R plugin template are each promoted, exported and run in the clean session on the promotion's test records: **codes and ranks identical, scores within 1e-8 (max difference 0), calibrated scores within 1e-8 and routes identical** to the workbench (the promotion's calibrator and the export's thresholds applied in the workbench session); the exclusion list holds (no test file, lockbox log, GUI module, LLM cache, data/processed, other run folders); the lockfile has no shiny; the manifest hashes match.
- **Tests:** `test-export-production.R` 143 (testthat's count).
- **Gates part A:** quick gate **48 checks, 0 failed** (the promotion-only artefacts and the declaration additions leave the gates' computations unchanged); offline suite **5,148** (testthat's count, warnings included), 0 failed, 0 errors; `test-gui-parity.R` 12/0. 0 LLM calls; no promotion on Norway or ESCO yet (part B).

## Task 14b part B — Norway, ESCO, Dockerfile, the button (branch `task14b-partB`)
- **Reviewer decisions on part A (2026-11-13):** (1) the classification of the findGlobals report is accepted, provided the test stays that the "not reachable for this row" group never contains a file the row itself declares; **splitting the executor per block is a possible clean-up for task 15**, not now (no touching of gated paths for a cosmetically stricter check). (2) Norway: promote fastText (thread = 1) with reason "export validation", counted (1 -> 2).
- **Export validation (decision 3 of the plan):** `export_validate()` predicts the promotion's evaluation-subsample texts with the export in the clean session and compares codes, ranks, scores, calibrated scores (against `eval_calibrated.parquet`) and routes (the promotion's calibrated score against the export's thresholds) with what the promotion stored. Reading those texts is logged in the lockbox log with scope **"export-validation"** and a reason saying no metric is computed; `lockbox_uses()` and `rv_lockbox()` do not count it (`LOCKBOX_NOT_COUNTED = c("regression", "export-validation")`; tested).
- **Norway** (design `export_validation_v1`, row `fastText`, promoted with thread = 1, reason "export validation", run `20261113_133120_75f23a`, 13.6 min; test, weighted: top-1 0.7214, macro-F1 0.5446, coverage@95 0.373): export built in 7 s; in the clean session the **10,000 evaluation-subsample records** give **identical codes and ranks, max score difference 0, max calibrated-score difference 0, identical routes** (30.9 % auto at the exported thresholds); **1,491–1,975 texts per second** (two runs); **size 892 MB**, almost all the fastText binary (the R model object is 0.4 kB: paths only); the declaration check found no gap and nothing unreachable.
- **ESCO** (M0b, row `logreg`, reason "export validation", run `20261113_134435_c82ae5`), no code change: 741 evaluation-subsample records, identical codes, ranks, scores, calibrated scores and routes (24.0 % auto); 1,124–1,126 texts per second; 1.6 MB.
- **The lockbox counter is project-wide:** it went 1 -> 3 (the Norwegian and the ESCO promotion, both counted); the export validations (four: two exports per project, see below) are logged and not counted.
- **The Dockerfile** (in every export; vergelijking §3k): `rocker/r-ver:<the R version of renv.lock>`, system libraries, `renv::restore()` from the export's lockfile, `ENTRYPOINT ["Rscript", "predict_cli.R"]` (CSV in, CSV out); `export_dockerfile_check()` checks its structure (FROM first, known instructions, exec-form entry point, the restore) — tested, a broken file fails. **A build was tried:** the Docker daemon starts in this sandbox and Docker Hub is reachable (the base image was pulled and the apt step ran), but **the build container has no route to CRAN** (the sandbox's proxy is not available inside it), so `renv::restore()` fails and **no image was built here**; the build belongs on the reference machine (task 15 validation list). The build revealed that the first Dockerfile took the R version of the running session (4.6.1) instead of the lockfile's (4.5.3; the environment moved to R 4.6.1 on 2026-10-15, accepted then): fixed, tested; the two validated exports were rebuilt with the fixed Dockerfile and validated again (same results).
- **Screen 5:** "Export for production" for promoted rows (choose the row) as the one background job: the folder and its zip; the export appears in the experiment log (kind "production export"); i18n en/nl/de.
- **Tests:** `test-export-production.R` 168 (+ export validation equal and not counted, the Dockerfile check and the lockfile's R version, the button's job and zip, the experiment-log line).
- **Gates part B (closing gates of task 14b):** offline suite **5,184** (testthat's count, warnings included), 0 failed, 0 errors; `test-gui-parity.R` 12/0; full gate (`--gate full --runner design`) **166 checks, 0 failed**; ESCO parity (`--regression`) M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100, identical to the reference values. 0 LLM calls.

## Task 14b closed (reviewer, 2026-11-13)
- Task 14b approved; next: task 15 (`docs/tasks/task_15_handover.md`).

## Task 15 — parity, validation, clean-up, handover: plan approved (reviewer, 2026-11-13)
- **(1) Legacy is removed completely** in part B: the Legacy button, the four modules behind it (`mod_project`, `mod_enrichment`, `mod_labelling`, `mod_benchmark`) and `R/legacy/`; git history is the archive. The parity umbrella of part A replaces the old benchmark parity test before the removal.
- **(2) Parity = byte-identical after stripping ONE explicit, documented list of volatile fields** (time stamps, run ids, durations, pids); the list is here and in the test itself (`tests/testthat/helper-parity.R`, `PARITY_VOLATILE`).
- **(3) ESCO end to end runs in a temporary copy**, with the script coder marked as a pipeline test (never a quality figure) and the production export in that copy (lockbox scope in the copy, not counted in the real lockbox: task 14b validated the real ESCO export); the copy is deleted afterwards.
- **(4) Superseded scripts:** archived (`scripts/archive/`, with a line why) when they still run, deleted when they no longer run; both listed here (part B).
- **Part A2 (reviewer, 2026-11-13; option 3):** the unlabelled population path does not exist in the engine (no run scores a population file; `audit_frame()` knows train / test only; a coding batch on a labelled project gives only the `CODING_NO_POPULATION` notice). Part A ends with the fixture's population file and its intake test (quick gate); **part A2**, on its own branch with the full gate, ESCO and parity, builds: (1) a promoted row (or, under the research policy, a dev row, labelled so) scores the project's population file: contract + calibrated score + route, its own run artefact (no test set, no lockbox); (2) `audit_frame()` role "unlabelled": frame = the auto-coded part (score >= t), PPS with raised probability just above t, inclusion probabilities stored -- the real first-phase audit; (3) coding batches from the routed records (score < t); coding labels go to the reference set and the train pool; the round bookkeeping of task 12 records run, audit, threshold and confirmation; (4) the export of 14b and this path use the same predict function (scores identical on the population, tested); (5) acceptance on the fixture (score the population -> audit batch -> coding batch -> labels in pools -> a second round with a fresh audit) and on ESCO in the temporary copy with the script coder; real projects without a population file do not change (gate). Then part B.

## Task 15 part A — screen parity, fixture v2, ESCO end to end (branch `task15-partA`)
- **The parity umbrella** (`tests/testthat/test-gui-parity.R`, part 2; helper `helper-parity.R`): two identical copies of a fixture project (config on disk, no splits yet); for each screen the GUI path (the module in `testServer`, its buttons, the **one background job through `job_run`** as in the app) runs on copy A and the script path (`R/screens_cli.R`, `screen1_script()` ... `screen5_script()`: the same engine entry points with the same arguments as the buttons' jobs) on copy B; after each screen the **whole project tree** of A is compared with B's. Screen 1: health check, setup fixes (inconsistent + eval_sample, min 15 / target 60), Next = lock. Screen 2: Apply layers, Mark as seen on every positive layer. Screen 3: a score source (the same M0b regression run in both copies), New batch -> audit / stratified / 40 / two coders / overlap 0.2 -> Create, one label on the first card. Screen 4: Run `majority / logreg` on dev. Screen 5: report (html), research bundle, promotion of row 2, Export for production. **All five screens identical** (the files compared per screen grow from screen 1 to 5; screen 5 covers the report figures, the bundle and the production export). Two checks that the comparison is not vacuous: a changed result value in a design run's `summary.json` is a difference; a changed layer content hash is a difference (the derived-hash map does not hide it).
- **The volatile list** (`PARITY_VOLATILE`; everything else byte-identical):
  - *JSON / YAML keys at any depth* (clock times, durations, process ids, machine state): time, timestamp, created, created_at, started, finished, ended, saved, saved_at, locked_at, at, when, date, elapsed, elapsed_s, seconds, wall_s, cpu_s, user_s, system_s, duration, duration_s, stage_times, timings, pid, job_dir, hardware, session, texts_per_second, sha256_zip, sealed, seen_at, fit_s, predict_s, last_seconds, total_seconds, wall_seconds, wall_by_stage, fit_seconds, predict_seconds, seconds_per_1000_docs, method_timings.
  - *Parquet columns* (same meaning): time, timestamp, created, at, duration_s, seconds, elapsed; a parquet file without such a column is compared as raw bytes.
  - *In strings and relative paths:* a clock time `YYYY-MM-DD HH:MM[:SS[.fff]]` -> `<TIME>`; a time-stamped id (run / job / batch / promotion id `YYYYMMDD_HHMMSS[_xxxxxx]`, label file name `YYYYMMDDHHMMSS.mmm_xxxxxxxx`) -> `<ID>`; the copy's own root -> `<ROOT>`.
  - *Derived hashes* -- hashes OF files that contain a volatile field: a splits manifest holds its seal time, a design file holds that manifest's hash, a report holds its render time. The values under `manifest_sha256`, `splits_sha256`, `design_sha256`, a design file's own `content_sha256` (`experiments/`) and the sha256 of a splits manifest / a report file are **mapped A <-> B from the two copies' own aligned files to one placeholder** (also their 12-character prefixes, as the README quotes them) -- not stripped; the files themselves are compared.
  - *The per-file `sha256` / `bytes` lists in an export's `MANIFEST.json`:* each listed file is compared itself.
  - *Whole files that are machine or clock state:* `session_info.txt`, `hardware.json`, zips (entries carry file times; the zipped folder is compared), `runs/jobs/` (job status folders, GUI path only), pid files, `timings.json`.
  - *Rendered HTML reports* (`reports/out/**.html`): only the embedded figures (the base64 PNGs) are compared -- the HTML carries the render time and paths.
  - *`.rds` files* are compared as read objects (closures and formulas as their text: their environment is the session's), not as bytes.
- **What the parity test found (fixed, each covered by the umbrella):** (1) **"Apply selected fixes" failed on a new project** -- `setup_apply()` read version 1 of the splits, which only Next (`setup_lock`) created; it now creates version 1 by the same default path (`make_project_splits`) when it is missing (`R/setup.R`; a project with splits is unchanged). (2) **The older background jobs loaded the engine from the PROJECT folder** (`setwd(root); source(file.path(root, "R", ...))`): health, setup, layers, batches, reference index, LLM rater, text cleaning, text layers. On a project root that is not the code root they could not run. They now take `engine_root` (default `root`, so the app is unchanged) and the screens pass `.engine_root(root)`, as the jobs of screens 4-5 already did (wiring only; no computation changed). The LLM-settings workers (`mod_settings.R`) are app-level and stay as they are.
- **Fixture v2** (`tests/fixtures/make_mini_nace.R`, regenerated; the gates on real data are untouched): per division a pool of 20 phrases from division words and words shared across divisions ("salg", "drift", "tjenester", ...); train draws from phrases 1-14, test from 13-20 -> **56 of 183 test records share a text with train** (v1: all); the 8 deliberate verbatim cross-split duplicates are kept; a division-01 phrase is also carried by 5 train records of division 68 and 3 test records (a label distribution; the health check's "inconsistent" case); division 99 has no title words ("-" in nb, NA in en); one test text has no known words ("Zyxqv blorftande kvempel."); **an unlabelled population** `mini_nace_population.parquet` (150 records, 93 distinct texts, no label columns). 601 labelled records, 418 train / 183 test, 8 divisions.
- **Test expectations changed by the fixture (old -> new, why):** `test-export.R` multi-project block: `sort(rank) == c(1, 2, 3)` -> average ranks summing to 6 within [1, 3] (two rows tie on one fixture project; average ranks are the method). `test-health-setup.R` group-wise re-split: the refusal "too few distinct texts" was provoked by v1's few texts -> now by a copy whose texts are collapsed to the division; base test count `189` -> the test file's row count (183). Inconsistent texts: `189 - nrow(te)` -> the test file's row count minus nrow(te), plus a check that at least one record was excluded (v2 has the case on purpose). `test-texts.R` synthetic leakage: "every fixture train text also occurs in test" (`2 x classes`) -> `(1 + [the train text occurs in test]) x classes`. No other test changed; the full offline suite ran on v2 before the changes with exactly these 6 failures.
- **Intake of the population (`test-fixture-v2.R`):** role "unlabelled" is accepted; `paths.train/test` unchanged; `validate_project` passes; 0 labelled; version 1 of the splits identical with and without the file. **Found and fixed:** `intake_check_columns()` reported the label column as missing for an unlabelled file -- an unlabelled file now needs no label column (other roles unchanged; tested). The path that uses the population is part A2.
- **ESCO end to end** (`scripts/15_screens.R`, `screens_e2e()`; `test-screens-e2e.R`): a temporary copy with the project's input files only (the two intake files and the class-enrichment input) and a coder list with `script_e2e`; **esco_isco runs screens 1-5 with no code change:** screen 1's sealed splits have the **same content hashes as the real project's sealed splits**; screen 2 builds titles.en, llm_keywords, llm_typical, llm_neighbours, data_terms; screen 3: an M0b `--regression` run in the copy (top-1 0.6100, the reference value) as score source, an audit batch (requested 40; 23 units drawn -- PPS with Poisson sampling draws a random size) coded by the script coder with the truth, comment "pipeline test: ... never a quality figure"; screen 4: `majority / logreg` on dev; screen 5: report, bundle, promotion of row 2 and the production export, all in the copy; the copy is deleted; the **real lockbox counter stays 3** and the real labels and designs are unchanged (tested). **esco_none stops at screen 2** with the reason -- it first failed inside `proj_target()` ("attempt to select less than one element"); `build_class_text()` now refuses a project with `classification.source: none` with "this project has no classification ... define the classification on screen 1" (`R/class_text.R`; projects with a classification unchanged).
- **New files:** `R/screens_cli.R` (loaded after `plugins` in `load_engine()`), `scripts/15_screens.R`, `tests/testthat/helper-parity.R`, `tests/testthat/test-fixture-v2.R`, `tests/testthat/test-screens-e2e.R`, `tests/fixtures/mini_nace_population.parquet`; `fixture_cfg()` split out of `fixture_project()` (helper-fixture.R).
- **Gates part A:** quick gate **48 checks, 0 failed** (the gated computations unchanged: the fixes touch a new project's first setup, job wiring, intake's column check and a project without a classification); offline suite **5,207** (testthat's count, warnings included), 0 failed, 0 errors, 0 skipped; `test-gui-parity.R` **71**, 0 failed (benchmark parity + the five screens). 0 LLM calls; lockbox counter unchanged (3).

## Task 15 part A2 — the unlabelled population path (branch `task15-partA2`)
- **Reviewer decisions on part A (2026-11-13):** part A approved and merged; the four test changes and the hash mapping accepted as described above; the HTML report's "Other formats" PDF link goes to part B.
- **(4) One predict function** (`R/production.R`): `production_predict()` (contract + calibrated rank-1 score + route + threshold used), `production_method()` (a registered method, or a composed row applied with its fitted steps) and `production_thresholds()` (the routing thresholds fitted on the source's dev predictions; the code that was inline in `export_production()`). The export's `predict.R` now calls `production_predict()` and `production.R` is in `EXPORT_BASE_FILES`; the workbench's population scoring calls the same function on the same artefacts. **Tested: the workbench's and the export's scores on the fixture population are identical** (codes, ranks, routes; max score and calibrated-score difference 0) for a registered row (logreg) and a composed row (logreg + fastText -> stack). Exports made before this part (the two 14b validation exports) keep their own `predict.R` (the same body, inline); they are not rebuilt.
- **(1) Scoring** (`R/population.R`, `population_score()`): the population is the project's intake file with role "unlabelled". The source is a **promotion** (its saved artefacts) or, **under the research policy only**, a **dev fit** (`population_fit_dev()`: the row fitted on the train core through the same composed-row wrapper as a promotion, its dev predictions as a dev run makes them, the calibrator and dev routing table fitted on dev; `design_ctx_dev()` reads no test data; written to `runs/population_fit/<project>/<id>/` with `fit.json`, kind "dev fit", label "dev row (research policy): fitted on the train core, calibrated and thresholded on dev; not measured on the locked test set"). Under the production policy a dev fit is refused (promote first). Rows with an LLM step or the tie-breaker are refused (token budget 0; the tie-breaker refits on training texts). Output: `runs/population/<project>/<id>/` with `population_predictions.parquet` (contract + `score_calibrated`, `route`, `threshold_used`), `members.parquet`, `units.parquet`, `population.json` (source kind and label, policy, file sha256, records, units, thresholds, auto share, `test_read: false`, scope "population: no test set read, no lockbox entry"), `summary.json`. **No lockbox line is written** (tested: the log's line count is unchanged by scoring, by a dev fit and by a round). **Rule 9:** a dev fit keeps its fastText model (it is needed to score the population), like a promotion; its record is in the fit folder.
- **(2) First-phase audit** (`audit_frame(role = "unlabelled")` -> `population_frame()`; `batch_from_spec()` with a population run as source): frame = the **auto-coded part** (route "auto": calibrated score >= the class threshold), every audit fresh; default design **threshold-weighted** (`design_audit_threshold`, unchanged): pi proportional to records x g, g highest just above t, falling to g_min, Poisson, pi exact and stored -- on the **normalised margin (p - t) / (1 - t)** so that per-class thresholds work; **with one global threshold this is exactly the existing design on the calibrated score** (tested: identical pi). The stratified design is also accepted. The manifest records the source role "unlabelled", the population run and "first phase".
- **(3) Coding** from the **routed part** (route "manual") with `design_coding` (largest units first); `source.pools = "reference set and train pool"`; the labels carry set "unlabelled", so `train_pool()` and `reference_validated()` keep them (they exclude test-split units only) -- tested; audit labels of the population stay out of the train pool (unchanged rule). The coding card reads the population run's units and predictions (`unit_texts`, `unit_suggestions`). **Rounds** (`round_add`): a population run is accepted as the round's run; its audit must be drawn from that run (else refused); the round records `threshold_used = NA` (the domain is the auto-coded part), `thresholds` (target, global, number of per-class thresholds, source kind and run), the quality (Hajek ratio, linearised variance -- unchanged), coverage = the population's auto share, the threshold chosen on this audit (on the calibrated score) and the **check of the previous round's threshold** on the fresh audit; `test_labels_read: false`.
- **GUI:** screen 5 "Score the population" (promoted rows; under the research policy also dev rows, marked "[dev row: research policy, not measured on the locked test set]") as the one background job (`population_job`); the experiment log shows "population scoring"; screen 3 lists population runs as score sources for audit and coding batches and for closing a round; the "no unlabelled population" notice is shown only when the project has no population file; i18n en/nl/de.
- **(5) Acceptance on the fixture** (`test-population.R`, 7 tests): score (promotion and dev fit) -> first-phase audit -> coding batch -> labels in the reference set and the train pool -> round 1 -> a fresh audit -> round 2 with the previous check; refusals (production policy, no population file, an audit of another population run, a non-fresh audit). **A fixture finding:** the promoted logreg row routes the whole fixture population to "auto" (dev is carved from train and shares its phrases, so dev accuracy is about 1 and the class thresholds fall to about 0); the coding path is tested on the composed dev-fit row, which routes 4.7 % to "manual".
- **Acceptance on ESCO in the temporary copy** (`scripts/15_screens.R --population`, `screens_population_e2e()`; `test-screens-e2e.R`): ESCO has no population file and all ESCO records are in train or test, so **the copy's population is the test file with the label and title columns removed** (ids prefixed "pop_") -- a pipeline test in the copy only (the promotion in the copy already read those texts; the script coder copies the truth; nothing is a quality figure). Result: 741 records scored by the promoted logreg row, **24.0 % auto** (= the 14b export validation's 24.0 %); a first-phase audit of 24 units, a coding batch of 30 units, both coded by the script coder; the coding labels are in the train pool and the reference set, the audit labels not in the train pool; round 1, a fresh audit, round 2 (previous check: "consistent"); the copy is deleted; the real project untouched (lockbox counter, labels, designs).
- **Real projects without a population file do not change:** `proj_population_path()` is NULL for norway_nace, esco_isco, esco_none (tested); the harness is not touched; the full gate decides.
- **Decided (reviewer, 2026-11-13):** audit labels of the population go to the **reference set** (existing rule of `reference_validated()`: every validated label, never a test-split unit) and **not to the train pool**, except through the explicit option `train_pool(reuse_audit = TRUE)`, which warns that those labels can then no longer give an unbiased quality figure for that model. No code change: this is the behaviour as built and tested. The ESCO population (the test file without labels, in the temporary copy) is accepted as a **pipeline test, labelled as such** (`screens_population_e2e()`, `test-screens-e2e.R`); nothing from it is a quality figure.
- **Gates (branch `task15-partA2`, 2026-11-13):** offline suite 5316 expectations, 0 failed, 0 errors, 0 skipped (221 warnings, as before); `test-gui-parity.R` 71 / 0 failed; full gate (`--gate full --runner design`) PASSED, 166 checks, 0 failed; ESCO parity run (`--regression`) M0a 0.0918 (hard check OK), M1_stem_maxcode, M2a_kw_maxcode, M2a_full_maxcode, M0b_tfidf_logreg all exit 0, values equal to the reference. Merged fast-forward into `main`.

## Task 15 part B — clean-up (branch `task15-partB`)
- **Removed (item 4; rule: only what no test, script, screen or export declaration reaches; git history is the archive):**
  - `R/legacy/` (`modules-data.R`, `modules-enrichment.R`, `modules-scoring.R`, `modules-settings.R`): the base prototype's modules, sourced by nothing since task 04.
  - The Legacy tab (reviewer decision 1): `R/mod_project.R`, `R/mod_enrichment.R`, `R/mod_labelling.R`, `R/mod_benchmark.R`; the Legacy button (`R/shell.R`), the `wb_legacy` container, its toggle and the four servers (`app.R`).
  - `R/gui_actions.R` (`gui_load_project`, `gui_new_project`, `gui_profile_project`, `gui_project_splits`, `gui_make_splits`, `gui_run_benchmark`, `gui_render_report`, `.gui_enrich_run`, `gui_enrich_classes`, `gui_enrich_texts`): reached only by the four Legacy modules and by tests of them.
  - `R/utils_hierarchy.R`, `R/utils_metrics.R`, `R/utils_models.R`, `R/utils_openai.R`, `R/utils_seeding.R`, `R/utils_storage.R`, `R/utils_text.R`, `R/utils_vectorize.R`, `R/packages.R`: the base prototype's files, never in `load_engine()`'s order and sourced by nothing (their reused parts were ported in tasks 02–05). `utils_vectorize.R` was still named in the `tf-idf` block's declaration, so an export of a composed tf-idf row would have carried (and sourced last) an unused file; the declaration now names `method_tfidf_cosine.R` only.
  - Functions without any caller: `build_doc_text_variant()` (`R/doc_text.R`; the Norway-specific task-03 ablation helper, superseded by the config's text variants), `intake_columns()` (`R/intake.R`), `plugins_status()` (`R/plugins.R`), `log_llm()` (`R/runs.R`), `metrics_max_diff()` (`R/units.R`).
  - i18n: the group `legacy`, `title.legacy`, and the 125 `ui.*` keys (the strings of the Legacy modules only); `legacy.reload_hint` became `header.reload_hint` (the language-change notice).
  - **Kept although nothing calls them:** `run_incomplete()` / `abort_incomplete_runs()` (`R/proc_guard.R`), the operator's clean-up tool of F1 (run by hand).
  - **No longer rendered from the GUI:** `reports/benchmark_report.qmd` (its button was on the Legacy Benchmark tab); `quarto render reports/benchmark_report.qmd` still renders it. The design report (screen 5) is the workbench's report.
- **Tests changed with the removal:** `test-gui-build.R` rewritten (every screen module has a UI and a server; the Legacy files are gone and nothing refers to them); `test-shell-build.R` (no `wb_legacy`); `test-lockbox.R` (the refused unlogged full run is called through `run_benchmark()`, the function `gui_run_benchmark()` wrapped: same refusal); `test-gui-parity.R`: the three task-04/08 benchmark-wiring tests are removed — they compared `run_benchmark()` with `gui_run_benchmark()`, a wrapper of it whose only caller was the Legacy Benchmark tab; the screen-4 block covers the Design screen's run.
- **Scripts (reviewer decision 4):** archived in `scripts/archive/` (still run; `scripts/archive/README.md` gives the reason per script; usage lines updated; `12d_audit_validation.R` finds the code root two levels up): `00_llm_throughput.R`, `00c_concurrency.R`, `00d_enrich_v02.R`, `04_text_enrich_validate.R`, `05_text_enrich_subsample.R`, `10_report_repro_check.R`, `12_tie_report.R`, `11g_synthetic_fixture.R`, `12c_llm_rater_fixture.R`, `12d_audit_validation.R`, `gen_class_enrich_examples.R`, `gen_learning_curve_fig.R`, `gen_results_task05.R`, `gen_results_task07.R`. "Still runs" = every function they call resolves (a static check over each script and the files it sources, transitively), and the four that run without writing a project file or making a call were run: `10_report_repro_check.R` (usage message), `12_tie_report.R`, `12c_llm_rater_fixture.R` (estimate, 0 calls), `11g_synthetic_fixture.R` (dry run, 0 calls; it reports 1 of 8 fixture classes not cached). **Deleted:** `gen_results_task06.R` — it sources `R/bootstrap.R` alone, whose `paired_bootstrap()` needs `txt_sort()` / `txt_split()` from `R/text_locale.R` since task 08b: it no longer runs. **Kept in `scripts/`:** the entry points that a gate, a screen, a report, a test or the documentation names (`00_fetch_data`, `01_profile` (the profile report sources it), `01b_units`, `01c_health_setup`, `02_harness`, `03_class_enrich`, `07_fasttext_tune`, `08_learning_curve`, `09_perf_precompute`, `11_regression_gate`, `11b`–`11f`, `12a_crossfit`, `12b_reference_index`, `13a`–`13d`, `14c_report`, `15_screens`, `prepare_esco`).
- **Screen opening times on Norway (item 6).** Measured with Playwright (Chromium) against the running app on the Norwegian project: from the navigation event until the screen's container is visible, Shiny is idle and no output in it is recalculating (stable for 75 ms); the first opening in a fresh session, then two re-openings. Before = `main` at `dadc6bce`; after = this branch, two app starts.

  | screen | before | after (start 1 / start 2) | re-open after |
  |---|---|---|---|
  | Data | 8.88 s | 2.39 / 2.37 s | ≤ 0.15 s |
  | Setup | 0.59 | 0.50 / 0.51 | ≤ 0.31 |
  | Classes | 6.75 | 0.39 / 0.36 | ≤ 0.06 |
  | Texts | 1.78 | 0.80 / 0.72 | ≤ 0.29 |
  | Batches | 8.27 | 2.26 / 2.36 | ≤ 0.17 |
  | Coding | 0.29 | 0.16 / 0.13 | ≤ 0.06 |
  | Design | 2.25 | 0.65 / 0.57 | ≤ 0.16 |
  | Results | 5.58 | 2.27 / 2.11 | ≤ 0.09 |
  | Settings | 0.42 | 0.27 / 0.28 | ≤ 0.16 |

  The Data figure includes the session start (status card, project scan). With only the Legacy removal the first openings were Data 6.0, Classes 5.1, Batches 5.6, Results 5.7 s. A profile of the app (Rprof) gave the causes, fixed without changing a result: (1) **byte-code JIT** compiled the sourced engine and module functions on their first call — about 7 s spread over the first openings; `app.R` turns the JIT off in the app process (speed only; background jobs, scripts and gates keep the default); (2) **Classes**: the per-class record and unique-text counts joined 700k rows read through Arrow on every first opening; they are now **precomputed** with the unit tables (`units_class_counts_write()`, `class_counts_train.json` in the units folder, keyed by the units' content hashes, the target rule and a map file's hash; written by `units_write_project()` — the data step, not the harness, D-C5 unchanged — and backfilled by `scripts/09_perf_precompute.R --class-counts`); a missing or stale file means the same table computed live (a match instead of a merge, eager Arrow reads); tested equal to a hand computation and to the old function on Norway, ESCO and the fixture; (3) **Batches**: the quality panel loaded the whole reference index to show its state and unit count; `reference_index_status()` does the same checks without reading it; (4) **Results**: `design_promotions()` parsed all 2,669 lines of the lockbox log once per table row; it now parses only the promotion lines (a regex on `"scope":"promotion"`; equal to the full parse on the real log, 4 = 4).
- **i18n (item 7):** en, nl and de have the same 900 keys; `test-i18n.R` fails on any key missing in, or extra to, a language (and keeps the placeholder, arity and hard-coded-string tests); the fallback test now uses a temporary table set (the real tables have no gap to test with). `de.json`'s `_meta.status` reads "to be checked by a native speaker (te controleren door moedertaalspreker)".
- **The HTML report's "Other formats" links (reviewer, part A):** Quarto names those links after the source file, and the Typst link was resolved against the R working directory (`../../../home/.../design_report.pdf`); `render_design_report()` now renders a copy named after the output (`<project>_<design>_<run>.qmd`) from inside its temporary folder, and lists only the formats rendered in that call (none for HTML alone). Tested: the links point at the PDF and Word files next to the HTML; an HTML-only report has no such link.
- **Executor split (item 5; the reviewer's condition: only if the full gate stays 166/0).** `design_exec_row()` keeps the scorers and the routing (conditions, shortlists, cascades); every other block family registers a step function with `design_step_register()` when its file is sourced: the combiners (`R/design_exec_comb.R`: vote, rrf, stack, rerank(model), ensemble_select), the tie-breaker (`R/design_exec_tiebreak.R`), prior_adjust (`R/design_exec_prior.R`) and the RAG step (`R/rag.R`). The family functions moved unchanged; each step function is the former branch of `design_exec_row()`, reading and updating the row's state `E` (the executor's environment). The blocks' declarations name their family file; the clean-session check of the export also walks the registered steps (only the families an export carries are registered there). **findGlobals on composed rows** (the fixture's `logreg + fastText -> stack` and `fastText -> prior_adjust`): before the split 14 and 16 entries "not reachable for this row" (RAG, tie-breaker, ensemble, layer functions); after: `register_layer_method` (the scorer's layer branch; neither row has layers) and, for the prior_adjust row, `.macro_f1_vec` (alpha tuning on macro-F1; the export applies a fixed alpha) — asserted in `test-export-production.R`. Not empty, so the acceptance wording "empty" is met for the families, not for the scorer's own layer branch; splitting `.design_scorer()` would touch the gated scorer path and is left.
- **Found by the suite:** `test-settings-module.R` still had a test of the removed Legacy Project module ("loading a project in the Legacy Project module updates the app-wide active config"; `project_server` not found — 1 error). Removed: the Data screen setting the app-wide active config is tested in `test-intake-sources.R` and `test-classification.R`. The file then passes (12 expectations, 0 failed).
- **Gates (branch `task15-partB`, 2026-11-13):** quick gate **48 checks, 0 failed**; offline suite **5,262** expectations, 0 failed, **1 error** (the Legacy test above, removed after the run; its file re-run alone: 12 / 0 / 0), 0 skipped, 218 warnings; `test-gui-parity.R` **59 / 0** (71 before: the three removed benchmark-wiring tests); full gate (`--gate full --runner design`) **PASSED, 166 checks, 0 failed** — with the executor split, which therefore stays; ESCO parity (`--regression`) M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100, equal to the reference. 0 LLM calls; lockbox counter unchanged (3).

## Task 15 part C — validation list and documentation (branch `task15-partC`)
- **Reviewer requirement (2026-11-14):** the full offline suite runs again on the final state — the merged commit of part B (`ccda7921`, after the last Legacy test was removed) — so the closing report has a suite count without errors on that commit. Run first in part C, on `ccda7921` (part C changes documentation only).
- **`docs/validation_reference_machine.md`** (item 9): ten items for Windows / R 4.5.3, each with the expected result and what to do when it differs: clone and `renv::restore()`; the offline suite; the quick and full gate (with where to look first: the references were made on two platforms — M0a / ladder / M0b on Windows, M3 at `thread = 1` on Linux; **Windows against Linux at `thread = 1` was never tested**); ESCO parity; R 4.5.3 against 4.6.1 (`--reproduce` of the sealed splits, a dev design run); the Norwegian deliverable through the GUI from screen 1 to the report, opening times included; `renv::restore()` from an export's lockfile and `predict_new()` / `predict_cli.R`; the first Docker build of the ESCO export; PDF via Typst on Windows; Ollama with the class-enrichment cache (**0 calls**, run in a copy of the project because `03_class_enrich.R` rewrites its output and a cached rerun changes the `from_cache` column of the reference artefact) and **one** real call ("Test connection", ~60 tokens, needs permission). A results table to fill in.
- **`docs/trunk_test.md`** (item 10): the trunk test on screens 1–2 (cold, 5 seconds, the four questions per screen from the specifications, scored 0–2, acceptance ≥ 6 of 8 for two of three participants); the coder test (a real Norwegian audit batch of 50 from the auto-coded part of the fastText promotion, two coders, overlap 100 %, blind; agreement, α, κ, time per unit from the workbench; **the reviewer decides beforehand whether an audit estimate on these test-split units is computed**); the design test (six tasks from reading the table to saving and running a design; scored 0–2, acceptance ≥ 8 of 12; no promotion). Scoring sheets for each; the example design rows of the sheet were checked with the parser (`logreg + fastText -> stack`, `fastText -> logreg (< 0.5)`). 0 LLM calls in all three tests (blind mode).
- **`README.md`** (item 11) rewritten: what the workbench is, the five screens in one paragraph each, how to start, the two example projects, the gates, where results and decisions live. Every figure names its split (fastText ≈ 0.72 on test; the label-free route 0.37 on test, 0.63 on dev with RAG).
- **`docs/instruction_book/`** (item 12): `README.md` (twelve chapters, one paragraph each, with the DECISIONS entries by D-code and task section, the results notes and the findings under each), `vocabulary.md` (the map OpenML dataset / task / flow / run → project / sealed split version / design row / run folder, and 40 terms with their source), `findings.md` (F1–F12: the findings marked for the instruction book in the reviews and notes, the four OpenML-comparison items; **F1 (negative evidence) and F12 (non-deterministic first step) were not marked in a review and are labelled "added"**). `docs/instruction_book_notes.md` stays as the source of F2, F10, F11.
- **`docs/rebuild_report.md`** (item 13): what was built per task (08b–15); the gate history from DECISIONS (70 → 128 → 166 checks; the full gate through the design path from task 13 D1; the failed / incomplete runs and why: task 13 part 0c's intended refusal, the D1 disk-full attempt, part B's leftover Legacy test) and from the lockbox log (**374 regression runs on 19 days**, 2026-10-16 to 2026-11-13); the LLM totals **from the cache**: 12,562 chat-call records (9,389 + 97 + 1,043 Ollama `qwen3:14b` from tasks 01–08; 8 gpt-4.1-nano, 482 + 1,543 gpt-4o-mini in the rebuild), 7,459,029 prompt and 1,748,848 completion tokens, 17,157 cached embedding texts; cross-checked against DECISIONS (exact for the 451 records of 2026-11-04 and the 8 synthetic calls; 1,543 RAG calls; the 31 records of the rater's first run carry no tokens in the cache and are shown as missing, not zero; the source of 3 of the 1,043 class-enrichment records is not recorded); the results that moved (compound splitting, relatedness weights, prior_adjust, RAG, combiners, the test figures of the promotions); open items. The cache counts distinct stored answers, not attempts — said in the report.
- **Found while writing (not changed):** the open item "`scripts/02_harness.R` defaults to a Norwegian text variant" of task 11 part D is already resolved in the code (`--text-variant` NULL = the project's `text.default_variant`); not listed as open.
- **Gates of part C (2026-11-14):** offline suite on the merged commit `ccda7921` **5,261 expectations, 0 failed, 0 errors, 0 skipped** (217 warnings; 55 files, 379 tests; parity 59 / 0); on the part-C head `25920f54`: `test-gui-parity.R` **59 / 0**, full gate (`--gate full --runner design`) **PASSED, 166 checks, 0 failed**, ESCO parity (`--regression`) M0a 0.0918, M1_stem 0.3509, M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100, equal to the reference; `splits/` and `data/processed/` unchanged. 0 LLM calls; lockbox counter unchanged (3).

## Task 15 closed — reviewer decisions (2026-11-24)
- **Part C and task 15 accepted; the rebuild is closed.** No next task; the open items are in `docs/rebuild_report.md` §5.
- **(1) Validation on the reference machine:** the reviewer runs `docs/validation_reference_machine.md` on the reference machine; the one real call of item 10 ("Test connection", 1 call, ~60 tokens) is permitted.
- **(2) Coder test (`docs/trunk_test.md` §2):** only the agreement between the coders is reported (α, κ, time per unit). **No audit estimate on the test-split units** — it would be a counted look at the test set for a test about the screen, not about the quality of a model. The protocol and the result sheet are updated accordingly.

## Task 16 — detached jobs, resuming, queue: plan approved (reviewer, 2026-11-24)
- Parts: A (detached supervisor, re-attach, queue on disk), B (resume per job type), C (two real-app tests, validation item, docs); own branch per part; full gate at the end.
- **Decisions:** (1) resuming is manual (Resume), never automatic at start; the app shows at once what was interrupted and how much was done; (2) "byte-identical" = after the parity test's volatile list (timings excluded by definition); (3) an interrupted promotion resumes under the SAME run id, the lockbox counts it once (tested: exactly one lockbox line); (4) a search with a time budget: identity guaranteed while the budget does not bind, named so in the test and here; when it binds, the resumed search logs that it was resumed; (5) a queue found at app start waits for Start ("queue paused").

## Environment rebuilt (2026-11-24, before task 16 part A could be tested)
- **The session runs in a fresh container.** Gone with the old one: R, the renv library, Quarto, the raw Norwegian parquet files, and everything untracked under `runs/` (design runs, promotion run folders, production exports, `reports/out/`), **`runs/lockbox_access.jsonl`**, the local `config/config.yml`, the unit tables, the reference index and the label store under `data/processed/<project>/`. Tracked and therefore present: code, configs, `splits/`, `tests/reference/`, `experiments/`, the layers, `cache/llm/`.
- **Rebuilt:** R **4.6.1** (CRAN apt, `4.6.1-9.2404.0`, held; 4.6.2 was offered — not taken, the gates of tasks 08b–15 ran on 4.6.1); **reference BLAS / LAPACK** pinned with `update-alternatives` (OpenBLAS had to be installed because the PPM binary of `float` links it, and its installation switches R's BLAS; R reports `blas/libblas.so.3.12.0` and `lapack/liblapack.so.3.12.0`); `renv::restore()` from Posit Package Manager binaries for Ubuntu 24.04 (system libraries added as the load tests asked: libopenblas0-pthread, libsecret-1-0 and others); `png` installed separately because the lockfile spells its version `0.1.9` and the repository `0.1-9` (the same version; `renv::status()` reports only that); Quarto **1.5.57**; the raw data fetched with `scripts/00_fetch_data.R` — **all three files match the recorded SHA-256**; the unit tables rebuilt with `scripts/01b_units.R` — **content hashes identical** to the old container's (units `150bf7e7…`, members `dd898505…`, labels `792944ce…`); the per-class counts with `09_perf_precompute.R --class-counts`.
- **Quick gate on the rebuilt environment: 48 checks, 0 failed.**
- **Found: the quick gate depended on the untracked `config/config.yml`.** Without `--config` it ran the harness on the default config, which in the old container was a local copy of the Norwegian project and here falls back to `config/example.yml` (no text variants: 3 checks failed before any computation). `scripts/11_regression_gate.R` now defaults to `config/norway_nace.yml`, as the design path (`13c_design_run.R`) already did.
- **The lockbox log is lost — reviewer decision needed.** In this container `lockbox_uses()` reads 0 ("Test set used: 0×"). The three counted uses of the old log are documented: the audit validation of task 12 part D (run `20261023_174449_a87597`) and the two "export validation" promotions of task 14b (`20261113_133120_75f23a`, `20261113_134435_c82ae5`); DECISIONS and `docs/rebuild_report.md`. The log is **not reconstructed** (lines written now would be a log of events this container did not see). The promotion run folders and the exports are gone too; the trunk-test protocol names the fastText promotion as the audit frame.

## Task 16 part A — detached supervisor, re-attach, queue on disk (branch `task16-partA`)
- **Before:** a job ran in `callr::r_bg(supervise = TRUE)` with its output through a pipe: when the app process ended the job ended; a restarted app could only offer "wait / terminate" for a job it could no longer read.
- **Built (`R/jobs.R`, rewritten behind the same functions — `job_run`, `job_poll`, `job_busy`, `job_status`, `job_cancel`, `job_result`, `job$result` — so the 16 callers in the modules did not change):**
  - a **supervisor**: an R process of its own (`processx`, `cleanup = FALSE`, no supervision; on Linux / macOS under `setsid`, a session of its own, so a closed terminal or a Ctrl-C in the app's terminal does not reach it); one at a time (a lock directory with pid and process create time); it takes the queue in order and runs each job in a child R process, as before;
  - the job lives in files: `spec.rds` (function, arguments, action, owner — never an environment variable), `status.json` (as before), `log.txt` (instead of the pipe), `pid`, `result.rds` and `done.json` (finished / failed with the message / cancelled / removed / discarded / resumed);
  - the **queue** (`runs/jobs/queue/`, one file per waiting job, sorted by the time it was queued): a start while the session's own job runs is queued (condition `wb_job_queued`, a subclass of `wb_job_busy`, so every module's existing handler shows "Queued as number n"); a free job object follows its job also while it waits; "Remove" per waiting job; the buttons that were disabled while a job ran (Classes, Texts, Batches, Data health check, Setup) now queue;
  - **re-attach at app start**: a running job is attached at once (status bar "Running: … since …", stage, progress, log, Cancel) — the "wait / terminate" dialog is gone; a queue found without a supervisor is **paused until Start** (reviewer decision 5); **interrupted jobs** (a pid, no `done.json`, the process gone) are shown at once with their stage and share done, with **Resume** (re-queues the same job; a job function that takes `resume` gets `resume = TRUE` — part B) and **Discard**; never resumed by themselves (decision 1);
  - a job with environment variables (Settings' test connection and throughput with a session key) is never written to disk and never queued: it runs only when nothing runs or waits, in a supervisor of its own that takes no other job (tested: the key is in no file under `runs/`).
- **A race found by the parity test and fixed:** a job started the moment the previous one ended could be reported as queued while the supervisor was still clearing the previous job (the export of screen 5 then never ran in the GUI copy: 2 failures in one of three parity runs). The current job now counts as running only while its process lives and it has no `done.json`; a regression test starts six jobs back to back.
- **Tests (`test-jobs.R`, 119):** the task-09 tests (one at a time is now "queued and run in order"), plus: detached (a separate R process starts a job and exits; the job finishes; a new job object re-attaches and gets result and log), the paused queue at start and Start, interrupted / Resume / Discard, the key never on disk, remove and cancel before start, back-to-back jobs. `test-shell-build.R`: the status bar with queue, paused queue, interrupted jobs and "since". i18n en / nl / de (`job.*`; the `orphan.*` keys removed).
- **Gates part A (branch `task16-partA`, 2026-11-24, on the rebuilt environment):** quick gate **48 checks, 0 failed**; offline suite **5,361 expectations, 0 failed, 0 errors, 0 skipped** (214 warnings; 55 files, 384 tests); `test-gui-parity.R` **57 / 0** (59 before: 2 fewer captured warnings in the screen-1 block, the same checks — compared test by test with `main`); no supervisor left running after the suite. 0 LLM calls.

## Task 16 — reviewer decisions on the container loss (2026-11-24) (branch `task16-loss`)
- **(1) The lockbox log is reconstructed from DECISIONS.** `runs/lockbox_access.jsonl` begins with four lines for the counted uses as recorded here, each with `"reconstructed": "reconstructed 2026-11-24 from DECISIONS; original lost with container"` and its source entry: the audit validation of task 12 part D (run `20261023_174449_a87597`, M3, scope `audit-validation`, 2026-11-02) and its reuse for the coverage check of task 13 part 0 (same run, 2026-11-05 — the same counted look, as recorded), and the two "export validation" promotions of 2026-11-13 (Norway M3 `20261113_133120_75f23a`, design `export_validation_v1`, row fastText; ESCO M0b `20261113_134435_c82ae5`, row logreg). Dates have the precision DECISIONS gives (the day). `lockbox_uses()` reads **3** — the test set was looked at three times; that the container did not see it changes nothing. Not reconstructed: the old log's other lines — regression, sample-mode and export-validation reads (none counted) and the second line of each promotion (the evaluation subsample and the full valid test set were logged as two lines of the same run) — which DECISIONS records only as counts or not at all; the counter counts runs, so one line per counted run gives the same count.
- **(2) The lockbox log is tracked in git** from now on (`.gitignore`: `runs/*` with `!runs/lockbox_access.jsonl`; a rule in CLAUDE.md); regression lines stay in it and are not counted.
- **(3) Lost artefacts, not re-run:** the promotion run folders `20261113_133120_75f23a` and `20261113_134435_c82ae5`, their production exports (`reports/out/production/…`), the research bundles, the OpenML-style exports and rendered design reports of tasks 14 and 14b, every design / search / dev run folder under `runs/`, the label store and reference index under `data/processed/<project>/`, and the local `config/config.yml`. Their results stay recorded in DECISIONS and the results notes. A production export needs a new promotion with a reason, counted. `docs/validation_reference_machine.md` item 7 now says so.
- **(4) Coder test frame:** a dev design row (fastText on dev), not a promotion — written into `docs/trunk_test.md` §2. **Not buildable as written yet:** audit and gold batches draw only from a full test-set run or a population run, and the only train-side source is a cross-fitted run for `train` batches; a dev design run is not a batch source. Put to the reviewer (part B status report) before part B touches the batch sources.
- **(5) The setup script is in the repository** (`scripts/setup_container.sh`: idempotent; R 4.6.1 held, reference BLAS / LAPACK, Quarto 1.5.57, renv from PPM binaries with the `png` spelling fix, the data with checksums, the unit tables, the class counts; run from another folder: exit 0). The cloud environment "DaBling_Classification" (personal, created 2026-11-24 with the same script inline) is to call this file at start; its setup script can only be changed from a session running on it or in Settings — the reviewer adds `OPENAI_API_KEY` there too. Validation item **0**: fresh container → setup script → quick gate 48 / 0.
- **Gates (branch `task16-loss`, 2026-11-24):** quick gate **48 checks, 0 failed**; offline suite **5,362 expectations, 0 failed, 0 errors, 0 skipped** (215 warnings); `test-gui-parity.R` 57 / 0; the gate's regression lines committed with the log (not counted); `lockbox_uses()` = 3.

## Task 16 part B — resuming per job type (branch `task16-partB`)
- **The rule:** a resumed job gives the same artefacts as an uninterrupted one — byte-identical after the parity test's volatile list (decision 2). Resume (part A) passes the interrupted job's noted run folders (`resume_dirs`) to a job function that takes them.
- **Design run** (`design_run(resume_dir =)`, `design_run_job`): a row's checkpoint is `rowNN/row_result.rds` (written when the row is done; all removed when the run finishes); a resumed run continues in the same folder — rows done or failed in the interrupted run are taken over, the interrupted row is cleared (except a RAG row's stored previous step) and run again, the rest runs as usual. Refused when the folder is a run of another saved design or already finished.
- **Harness / promotion** (`start_run(run_id =)`, `run_benchmark(run_id =)`, `design_promote_row(resume_run =)`, `results_promote_job(resume_dirs =)`): rows promoted before are found again as before (shown, not counted again); the interrupted row's unfinished run folder is run again **under its own run id** (decision 3; refused when the folder is finished or was a run of another method). `log_test_access()` never writes the same (run, scope, part) line twice, so the resumed promotion's lockbox lines are those of an uninterrupted one — two lines (the evaluation subsample and the full valid test set, as every promotion writes) — and `lockbox_uses()` counts the run once. Tested: killed right after its first lockbox line, resumed: the run finishes under the killed run's id, no duplicate line, counter +1 per promoted row, the same lines as an uninterrupted promotion.
- **Search** (`design_search(resume_dir =)`, `design_search_job`): a checkpoint after every finished rung (`checkpoint.rds`: log, curve, predictions, survivors, evaluations, the elapsed time; removed at the end); a resumed search starts at the next rung and counts the recorded elapsed time against the budget. **Identity is guaranteed while the time budget does not bind** (decision 4; named in the test). When it binds, `summary.json` carries `resumed` (after which rung, the elapsed time at the checkpoint, "its end point may differ") — tested with a budget that binds after the resume. A search killed during its first rung restarts from scratch in its own folder.
- **Population scoring** (`population_score(chunk =, resume_dir =)`, `POPULATION_CHUNK = 5000`): scored in chunks written as checkpoints (`chunks/chunk_NNNN.parquet`, with a `checkpoint.json` of source, file hash, records and chunk size; removed when joined); a resumed scoring keeps the finished chunks; a finished dev fit of the interrupted job is used again. Tested: chunked (7 or 40 records) equals unchunked, for a registered and a composed (stack) row.
- **Enrichment / embeddings** (the cache) and **batches / labels** (append-only): unchanged, as planned.
- **Test hook:** `job_test_kill_point(label)` kills the job's own process at a named place when `WB_TEST_KILL_AT` names it (no-op otherwise; never set by the app): after row 3's predictions (design run), after the first lockbox line (promotion), after the first candidate of rung 2 (search), after chunk 2 (population).
- **Found by the identity tests, changed:** (1) fastText's prediction scratch files `ft_test.txt` / `ft_pred.txt` stayed in a kept model's folder holding the last batch predicted — not a result, different after a resume; they are now temporary per call and deleted (the predictions are unchanged). (2) **The volatile list gets one entry** (`tests/testthat/helper-parity.R`, `PARITY_VOLATILE$files`): `ft_train_log.txt`, fastText's training progress log, whose lines carry words/sec/thread — machine speed, not a result (it differs between any two fits on a loaded machine).
- **Tests:** `test-resume.R` (6 tests: design run, promotion, search, search with a binding budget, population, chunked = unchunked), each with real detached jobs and the whole project tree compared with an uninterrupted copy.
- **Gates part B (on the branch, commit `35004480`) — NOT green, branch not merged:** offline suite **5,422** expectations, 0 failed, 0 errors, 0 skipped; `test-gui-parity.R` 57/0; ESCO ladder (`--regression`) M0a 0.0918, M1_stem_maxcode 0.3509, M2a_kw_maxcode 0.3887, M2a_full_maxcode 0.4224, M0b 0.6100 = documented; 0 supervisors left; **full gate (`--runner design`) 166 checks, 4 failed, all M0b_tfidf_logreg**: 122 of 10,000 eval top-1 codes differ from the reference (allowed 100), aggregate metrics max |diff| 0.0016, bootstrap 0.001, strata 0.0016 (tol 1e-3). Every other method within D-C1 (M3 and the eight ladder rungs included). **Diagnosis: the rebuilt container, not part B.** M0b alone on `main` (`ed7339f5`, no part-B code) in this container gives exactly the same figures (122 of 10,000, 0.0016; run `20261124_173248_14ea5d`, scope regression). Every full gate in the lost container gave 96 of 10,000 and 8e-4 (task 09 onward). Package versions equal `renv.lock` (png spelled 0.1-9); reference BLAS/LAPACK 3.12.0 in use. Untested hypothesis: the lost container compiled packages (LiblineaR among them) from source, this one installs Posit Package Manager binaries — different compiler flags, different floating-point paths in the logreg fit. **Not re-referenced, tolerance not changed** (D-C1); put to the reviewer. 0 LLM calls.
- **Reviewer decision 1 on the part-B gate (M0b), carried out — the source build does NOT restore 96:** the 13 compiled packages on the M0b path (LiblineaR, SparseM, text2vec, stringi, SnowballC, data.table, digest, Rcpp, rsparse, MatrixExtra, float, RhpcBLASctl, RcppArmadillo; lockfile versions) rebuilt from CRAN source under R 4.6.1 (PPM off), reference BLAS / LAPACK 3.12.0 still in use. M0b again (`--regression`, run `20261124_192237_1f5cc5`): **identical to before the rebuild** — 122 of 10,000 eval top-1 codes differ, aggregate 0.0016, bootstrap 0.001, strata 0.0016. **The chosen cost does not differ:** C = 30 in this container (before and after the rebuild) and in the reference (`tests/reference/20260904_171252_930039`); dev accuracies over the grid 1/3/10/30/100: here 0.6405 / 0.6662 / 0.6809 / 0.684 / 0.6831, reference 0.6405 / 0.6661 / 0.6811 / 0.684 / 0.6832 — no tie in the grid. Vocabulary 108,258 terms and 359,557 training records in both. So the difference sits in the floating-point path of the logreg fit itself, and it is not the binary/source distinction (three runs here, all 122: deterministic on this platform). What differs from the lost container cannot be established (its system details were lost with it; the references were made on Windows, and the lost container was 96 from them). The reviewer's fallback (re-reference on a tie-break) does not apply as stated, since C is unchanged; put back to the reviewer. The source build is kept (same versions; not yet in `setup_container.sh`). Not re-referenced, tolerance unchanged.
