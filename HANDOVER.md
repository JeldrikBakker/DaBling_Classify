# HANDOVER — Classification Workbench (AIML4OS WP10, Cluster 2)

_Rewritten in task 15 part B (2026-11-13) for the state after the rebuild (tasks 09–15). The previous handover
(2026-10-14, after task 08) is in git history. Read in this order: `CLAUDE.md` (the rules), `README.md` (how to start),
this file (where things stand), `docs/DECISIONS.md` (every decision, newest last per task)._

---

## 1. What this is

An R / Shiny **classification workbench** for official statistics: one engine that standardises the *process* of
text-to-code classification — the same sealed splits, unit of work, metrics, calibration, routing, reports and quality
gates for every method — with a five-screen GUI over it and a script for every GUI action. It started as a benchmark on
the Norwegian business register (NACE rev 2.1, 2-digit) for the Cluster 2 Intermediate Report (tasks 01–08) and was
rebuilt as a workbench (tasks 09–15). A project is one YAML file; the second project (ESCO occupations → ISCO-08,
public data) runs from file to report without a code change and is a regression gate.

## 2. State at handover

- Branch `main` on GitHub (`JeldrikBakker/DaBling_Classify`); every task part was built on its own branch and
  fast-forwarded into `main` after green gates (the merge commits and `docs/DECISIONS.md` are the trace).
- **Gates:** quick gate (M0a, M1_stem_maxcode, M2a_full_maxcode; strict) and full gate (`--gate full --runner design`:
  M0a, M0b, M3 and the label-free ladder, **177 checks** = 166 + 11 environment lines; M0b gated within one platform,
  D-C1, task 16), ESCO parity run (`--regression`; M0a 0.0918, M1_stem 0.3509,
  M2a_kw 0.3887, M2a_full 0.4224, M0b 0.6100) and the GUI = script parity umbrella (`test-gui-parity.R`). The offline
  suite runs without network on the synthetic fixture. The latest gate results are the last entries of `docs/DECISIONS.md`.
- **Lockbox:** 3 counted uses of the locked test sets (project-wide counter, one per run: the audit validation of task 12
  part D on a Norwegian M3 run — reused for the coverage check of task 13 part 0 — and the task-14b promotions "export
  validation", Norwegian fastText and ESCO logreg); regression, sample and export-validation reads are logged, not counted
  (`runs/lockbox_access.jsonl`, `lockbox_uses()`).
- **LLM:** every call is cached in `cache/llm/` (content-addressed); reruns are free. Task 15 made 0 calls.
- **Environment of the last tasks:** a Linux container, R 4.6.1 against a renv.lock for R 4.5.3 (accepted, D-C4/D-C5);
  Quarto 1.5 with Typst for PDF; no Ollama in the container (the provider layer's offline tests use a fake transport).

- **Container loss of 2026-11-24 (task 16):** a fresh container lost every untracked file — run folders, the two
  promotion run folders and their production exports, rendered reports, the unit tables, the lockbox log. The
  environment is rebuilt by `scripts/setup_container.sh` (quick gate 48 / 0 afterwards); the lockbox log is
  reconstructed from DECISIONS (3 counted uses, marked "reconstructed") and is **tracked in git** from now on; the lost
  promotions and exports are recorded as lost and not re-run — a new production export needs a new, counted promotion.

## 3. Resuming

1. Clone; `Rscript -e "renv::restore(prompt = FALSE)"` in the project folder (Windows: README, "On Windows"); put the two Norwegian parquet files in the root (`scripts/00_fetch_data.R`
   checks the SHA-256 in `config/data_checksums.tsv`); ESCO data: `scripts/prepare_esco.R`.
2. Offline suite: `Rscript -e "testthat::test_dir('tests/testthat')"` (about 25 minutes), or `Rscript scripts/17_suite.R
   --jobs 3` (one process per file; about 11 minutes in the container; the parity umbrella, the
   resume tests and the ESCO end-to-end test run in temporary copies; `test-app-browser.R` drives the real app in
   Chromium and is skipped without Node.js + Playwright).
3. Gates: `Rscript scripts/11_regression_gate.R --gate quick` (about 6 min) and `--gate full --runner design` (about 2 h),
   plus the ESCO runs `Rscript scripts/02_harness.R --config config/esco_isco.yml --method <m> --full --regression`.
4. GUI: `Rscript -e "shiny::runApp()"`. The project is chosen on the Data screen; the interface language (en / nl / de)
   is a user setting in the header.
5. A project through all screens by script: `Rscript scripts/15_screens.R --config <cfg> [--through 5] [--sample n]`
   (stops with "STOPPED at screen n: reason" where a project cannot go on, e.g. `esco_none.yml` without classification).

The reference machine (Windows, R 4.5.3, Ollama + `qwen3:14b` on a GPU) has not yet re-run the full gate after the
container work; the checklist is part C of task 15 (`docs/validation_reference_machine.md`).

## 4. The workbench in one page

| Screen | What it does | Engine | Script |
|---|---|---|---|
| 1 Data & setup | intake (out of core), column roles, the unit table (unique texts with weights), health check, Setup fixes as a new sealed split version, lock | `R/intake.R`, `R/units.R`, `R/health.R`, `R/setup.R`, `R/splits.R` | `01b_units.R`, `01c_health_setup.R` |
| 2 Enrich | class layers (titles, official notes, LLM keywords / typical / excluded, data terms, embeddings, human, synthetic, neighbour map) with provenance, cost, inspection and the seen lock; text layers (stemming, compounds, enrichment) | `R/layers*.R`, `R/class_enrich.R`, `R/text_layers.R`, `R/overlap.R` | `03_class_enrich.R`, `13a_class_enrich_v03.R`, `11c`–`11f` |
| 3 Label | batches with a purpose (audit, train, coding, gold, synthetic-review) and inclusion probabilities, the coding card, agreement, the LLM as extra rater, rounds (audit estimate, threshold, check of the previous round); the unlabelled population path (task 15 A2) | `R/labelling.R`, `R/label_store.R`, `R/agreement.R`, `R/rounds.R`, `R/population.R` | `12a_crossfit.R`, `12b_reference_index.R` |
| 4 Design & run | the design grammar (`logreg + fastText -> stack`, cascades, shortlists, RAG, prior_adjust, tie-breaker), saved before it runs, fitted on train, tuned on dev, automatic search on dev, user methods | `R/design*.R`, `R/rag.R`, `R/plugins.R` | `13b`, `13c_design_run.R`, `13d_design_search.R` |
| 5 Results & report | the table (dev; promoted rows dev → test), promotion (the lockbox), drill-down, routing, aggregate block, curves, the design report (HTML / PDF / Word), research bundle, OpenML-style export, production export (`predict_new()`, Dockerfile) | `R/results.R`, `R/design_promote.R`, `R/report_design.R`, `R/export*.R`, `R/production.R` | `14c_report.R` |

The harness (`R/run_benchmark.R`, `scripts/02_harness.R`) runs registered methods on the sealed splits and is what the
gates call. Every long GUI action is the one background job (`R/jobs.R`; status, cancel, `ABORTED` marker, pid file),
run by a detached supervisor from a queue on disk (task 16): the app can be closed or restarted while a job runs (it
re-attaches, "running since"); a killed job is shown as interrupted and resumed from its checkpoint only on Resume.

## 5. What was built, per task (details and numbers: `docs/DECISIONS.md`)

| Task | Built |
|---|---|
| 01–03 | reconnaissance, data profile, harness (splits, dev, seen/unseen, weighted subsample, contract, registry, run folders, lockbox, metrics with CIs, calibration, coverage), baselines (M0b logreg 0.704 top-1 on Norway test) |
| 04–07 | first dashboard; label-free ladder (titles 0.271 → stemming 0.333 → notes → LLM class enrichment 0.371); text-side enrichment (small gain, one call per record); fastText 0.723 top-1; learning curve (supervised beats label-free at 10k labels) |
| 08 / 08b | genericity (project schema; ESCO runs without code change); locale independence, Unicode text key, noise-robust scores, harness hygiene, the regression gates (D-C1–D-C5) |
| 09 | shell, stepper, status card, one job manager, i18n, provider layer (Ollama native / OpenAI-compatible under the per-project external policy), Settings |
| 10 | screen 1: out-of-core intake, unit of work = unique text with weight (weighted metrics = full metrics, tested), classification block, health check, Setup with sealed split versions |
| 11 | screen 2: layer framework with provenance and the seen lock; new layers; overlap control; graded weights; Texts tab (stemming, compounds, text layers, synthetic examples). Finding: negative evidence as subtracted cosine hurts at every weight |
| 12 | screen 3: batches and sampling designs, coding card with label provenance and pools, label quality (agreement, LLM rater), the iteration loop with audit estimates and rounds |
| 13 | screen 4: the design grammar and declarations, new blocks (BM25, kNN, register, combiners, tie-breaker, prior_adjust), RAG (finding: with a good supervised model the LLM as chooser makes the shortlist worse; RAG's role is the label-free route, 0.632 vs 0.356), running designs, automatic search, user methods (plugins), the Design tab |
| 14 / 14b | screen 5: table, promotion, drill-down, routing, aggregate block, curves, the report, research bundle, OpenML-style export, multi-project block; production export with clean-session validation (Norway fastText: identical codes / ranks / scores / routes on 10,000 records; ESCO logreg likewise) |
| 15 | GUI = script parity per screen (byte-identical after one documented volatile list); fixture v2 (unseen test texts, a label distribution, a class without words, a text without known words, an unlabelled population); ESCO through all screens by script; the unlabelled population path; clean-up (Legacy removed, scripts archived, screens under 3 s, NL/DE complete, executor split per block family); the validation list and documentation (part C) |
| 16 | detached jobs: a supervisor outside the app, a queue on disk, re-attach after an app restart, interrupted jobs with Resume / Discard (part A); resume from checkpoints per job type — design run, promotion (one counted use, no duplicate lockbox lines), search, chunked population scoring — identical to an uninterrupted run (part B); the real app in Chromium: app killed / job tree killed, then the same result (part C); `environment.json` per run and per reference, M0b re-referenced on Linux and gated within one platform (D-C1); the lockbox log tracked in git after the container loss |
| 17 | Windows fixes after the first test on Windows (24 December). Part A: a plain `renv::restore()` works on Linux and Windows, one hardware function, plug-in Python and paths on Windows, the manual Windows workflow, `scripts/17_suite.R`. Part B: the report on Windows (long temp path, per format, Quarto's message on the screen), `pq_read()` (no memory mapping), the lockbox CLI test on Windows. Part C: screens hold still (`R/live.R`; signals only on a change, pages are frames, unsaved input survives a job; `test-app-still.R`). Part F: a project list on the Data screen (`R/projects.R`; working copies `config/<name>.local.yml`, files in git are never written; jobs know their project; missing input files are named; `test-projects.R`, `test-app-projects.R`; report `docs/tasks/task_17_part_F_report.md`). Part D: missing layer content is written back or named, class enrichment from the Enrich screen (estimate, trial, full run with a maximum), the LLM rater uses the confirmed choice, dialogs work (`test-class-enrich-app.R`, `test-llm-rater-job.R`, `test-app-enrich.R`; report `docs/tasks/task_17_part_D_report.md`). Part E+G: background jobs on Windows (causes found, tests green there), the outcome of a job stays under its button, class titles, Setup fields, legends below the plot, remaining time only with a basis (`test-readability.R`; report `docs/tasks/task_17_part_EG_report.md`, with the list of what is still open) |

## 6. Open items and known limits

- **Reference machine (task 15 part C list):** the full gate on Windows / R 4.5.3, a real `renv::restore()` from an
  export's lockfile, a Docker build of an export (the container could pull the base image but had no route to CRAN), PDF
  via Typst on Windows, Ollama as provider with the class-enrichment cache (0 calls) and one real call.
- **Background jobs on Windows (validation item 11):** on GitHub's Windows runner a job survives the end of the app, Ctrl+C
  and a closed cmd window, and the resume tests pass (task 17 part E+G). Not checked: the user's own machine, sleep, and an app
  served as a service.
- **Task 17, still open:** the list at the end of `docs/tasks/task_17_part_EG_report.md`.
- **Backlog, not built: a "New project" button** on the Data screen. Today a new project is a config file placed in
  `config/`; `validate_project()` refuses a config that has only a file (task 17 part F).
- **LLM places that ignore the choice in Settings:** RAG rows, running them again, the projection on the Texts tab. Planned as
  part H, not built: `docs/tasks/task_17_part_H_llm_places_plan.md`. Synthetic texts and embeddings stay scripts.
- **LiblineaR convergence tolerance (not blocking):** a dev experiment with a stricter `epsilon` for M0b, to see whether
  it becomes more platform-stable (`docs/rebuild_report.md` §5).
- **German interface table:** complete, machine-assisted, marked "to be checked by a native speaker" in
  `inst/i18n/de.json`.
- **Colleague tests** (trunk test, coder test with two coders on a real Norwegian audit batch, design test): protocol in
  part C (`docs/trunk_test.md`), not yet held.
- **Population path:** built and tested on the fixture and on ESCO (the test file without labels, a pipeline test); no
  project has a real unlabelled population file yet.
- **findGlobals on composed rows:** after the executor split two entries remain, both outside the exported rows' paths
  (the scorer's layer branch; prior_adjust's macro-F1 tuning) — listed, not hidden (DECISIONS, task 15 part B).
- **`reports/benchmark_report.qmd`** (the task 02–08 benchmark report) is no longer rendered from the GUI (its button was
  on the removed Legacy tab); render it with `quarto render reports/benchmark_report.qmd` when needed. The design report
  (screen 5) is the workbench's report.
- **Secrets:** the base prototype's `config/config.yml` had a real API key; it is not in the repository. Keys come from
  environment variables only (`llm.api_key_env`).
