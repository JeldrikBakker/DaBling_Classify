# Task 04 — Wire the dashboard to the engine

Read `CLAUDE.md` and `docs/DECISIONS.md`. The Shiny app copied in task 01 still calls the old prototype modules, which contain the problems listed in `CLAUDE.md` (threshold tuning on evaluation labels, seeds from all labels, OpenAI transport). This task replaces those modules with a thin GUI over the engine built in tasks 02–03. Nothing is computed in the GUI itself: every button calls an engine function, goes through the run registry, and produces exactly the artefacts a script run would produce.

Work in three parts; **report after each numbered point in one line; stop after each part.**

## Part A — Structure and the data tab

1. Move the old modules (`modules-data.R`, `modules-enrichment.R`, `modules-scoring.R`, `modules-settings.R`) to `R/legacy/` and stop sourcing them. Nothing in `R/legacy/` is loaded by the app or the scripts. Record this in `DECISIONS.md`.
2. Create `R/gui_actions.R`: one function per GUI action (`gui_load_project()`, `gui_make_splits()`, `gui_enrich_classes()`, `gui_enrich_texts()`, `gui_run_benchmark()`, `gui_render_report()`, …). Each wraps existing engine functions, takes a config and a seed, starts a run through `start_run()`, and returns the run id. The scripts in `scripts/` call these same functions from now on, so GUI and CLI cannot drift apart.
3. New `app.R` with four tabs in the layout of the architecture plan: **Project & data**, **Enrichment**, **Labelling** (placeholder only, "phase 2"), **Benchmark**. Use `navbarPage`; keep the module structure (`R/mod_*.R`).
4. **Project & data tab.** Select a project config from `config/`. Show: data paths and row counts, the profile summary from `docs/01_data_profile_summary.md`, the splits manifest (counts per split, seed, hashes, `test_readonly`), the evaluation subsample summary (n, sum of weights, smallest and largest division), the valid-division setting (`eval.valid_divisions`, showing that 00 is excluded). One action: *regenerate splits with a new seed*, which writes a **new versioned** split set and never overwrites an existing one. The test ids can be viewed but not edited.
5. Long-running actions must not freeze the UI: run them via `ExtendedTask` (or `callr`/`mirai`) with a progress indicator and a log panel that streams the engine's messages. Cancelling must leave the run folder in a clearly marked "aborted" state.

Stop and report.

## Part B — Enrichment tab

6. Show the division descriptions from `class_text.parquet` (Norwegian and English side by side), with `n_codes` per division.
7. *Enrich divisions*: choose a prompt version from `prompts/` (class‑side prompt, to be written in task 05 — for now the tab must handle "no class prompt available yet" gracefully), run through the LLM provider with cache, store the artefact, and show before/after text per division.
8. *Enrich text data*: choose a prompt version (`doc_enrich_v0.3` is current), choose the target set (evaluation subsample by default; full test only behind an explicit confirmation with the projected time from the throughput measurement), run resumably with progress, and show: cache hit rate, calls made, tokens, seconds per record, failure count, and twenty random input → output examples.
9. Every enrichment run is a run folder with the prompt text, model digest and LLM statistics, exactly as from the script.

Stop and report.

## Part C — Benchmark tab and reproducibility proof

10. List registered methods from the registry with their flags (`needs_labels`, `needs_llm`) and variants (text-field variant, class-text language, enrichment artefacts if present). Select any subset; choose `sample N` or `full`; run. Each selected method becomes its own run folder through `gui_run_benchmark()`.
11. Results panel, read from run folders: comparison table (weighted headline metrics with CIs, cost columns), seen/unseen table, paired-difference table (choose two runs), coverage curve, reliability plot, per-division table, confusion matrix (top 20 divisions), and the `00` block. All plots are the same functions the Quarto report uses.
12. *Open earlier runs*: browse `runs/`, select runs, show them in the same panels. *Render report*: calls `gui_render_report()` for the selected runs and shows a link to the HTML.
13. Show the lockbox counter (`runs/lockbox_access.jsonl`) on the Benchmark tab: number of test-set evaluations so far, per method. This is deliberate: the user should see how often the test set has been touched.
14. **Reproducibility proof.** Add `tests/testthat/test-gui-parity.R` on the synthetic fixture: run M0a and M1_nb once via `scripts/02_harness.R`‑style CLI calls and once via `gui_run_benchmark()`; assert that the `metrics.json` of both runs are identical (same seed, same config). Then do the same on the real data for M0a, M0b and M1_nb (sample mode is enough) and report the comparison in the status report.
15. `README.md`: how to start the app (`shiny::runApp()`), what each tab does, and the rule that the app never computes anything the scripts cannot.

Stop and report with the status-report structure.

## Acceptance criteria

- No file under `R/legacy/` is sourced anywhere; `grep` proves it.
- Every GUI action produces a run folder indistinguishable from a script run (config, seed, git commit, hardware, timings, LLM stats).
- Parity test passes on the fixture and on the real data (sample mode) for M0a, M0b and M1_nb.
- The GUI cannot overwrite splits, cannot fit anything on test, and shows the lockbox counter.
- Long-running actions run without freezing the UI and can be cancelled cleanly.
