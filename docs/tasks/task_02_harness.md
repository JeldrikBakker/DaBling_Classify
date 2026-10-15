# Task 02 — Evaluation harness

Read `CLAUDE.md` and `docs/DECISIONS.md` (D-B1 … D-B6 apply throughout). This task builds the measurement apparatus. No real methods yet — only the majority-class baseline, so the whole chain can be run end to end. Everything that later distinguishes a fair comparison from an unfair one lives here, so precision matters more than speed.

Work in two parts. **Report after each numbered point in one line; stop after each part.**

## Part A — Splits, class texts, contract, registry, first end-to-end run

1. **Splits** (`R/splits.R`, artefacts in `splits/`). Respect the official train/test files. Carve `dev` = 10% of train, stratified on the 2-digit division, fixed seed from config. Write id lists as parquet with a manifest (`splits/manifest.json`: counts per split, per division, seed, SHA-256 of each id list, date). Test ids are written once and marked read-only in the manifest.
2. **Seen/unseen flag** (D-B1). For every test record, `seen_in_train = TRUE` if its normalised activity text (lower-cased, whitespace-collapsed, trailing punctuation stripped) occurs in train. Store with the test ids. Report the share.
3. **Evaluation subsample** (D-B5). From test: all records of divisions with fewer than 200 test records; for the others, a proportional cap so that the subsample totals about 10 000. Compute a weight per record = (population count in its division) / (sampled count in its division). Write ids + weights + `seen_in_train` to `splits/eval_subsample.parquet`. Report: n, sum of weights (must equal 110 182), smallest and largest division in the subsample.
4. **Class texts** (D-B2, `R/class_text.R`, artefact `data/processed/class_text.parquet`). For each 2-digit division: `code`, `n_codes` (number of 5-digit codes under it), `text_nb` (concatenated Norwegian titles), `text_en` (English titles). One row per division, 87 rows. Report three examples. Note the code without an English title.
5. **Document text** (D-B6, `R/doc_text.R`): `company_activity`, then `company_purpose` when non-empty and not identical. Same function for every method; unit-tested.
6. **Output contract** (`R/contract.R`). Every method's predict returns a `data.table` with columns `doc_id, code, score, rank` — `rank` 1..k per document, `score` non-increasing within a document, `code` a valid division or `NA` for "no prediction". Write `validate_contract()` that stops with a clear message on violation. Every predict is passed through it.
7. **Method registry.** Extend the base's `register_model()` to `register_method(id, label, fit, predict, needs_labels, needs_llm)`, where `fit(train_docs, train_labels, class_text, cfg)` returns a model object and `predict(model, docs, top_k)` returns the contract. Implement `M0a_majority` and run it through the chain.
8. **Run registry** (`R/runs.R`). `start_run(config)` creates `runs/<date>_<id>/` and writes config, seed, git commit, `sessionInfo()`, a copy of `runs/hardware.json`; `log_stage(run, name, seconds)`; `log_llm(run, stats)`; `finish_run(run)` writes `summary.json`. Also a **test-set access counter**: every time predictions or metrics are computed on test (subsample or full), append a line to `runs/lockbox_access.jsonl` (run id, method, date). This is the evaluation counter from the plan.
9. **Script `scripts/02_harness.R`** with `--sample N` and `--full`, running: load → splits → class texts → M0a fit/predict → contract check → write predictions to the run folder. Run it in sample mode and in full mode; report wall-clock for both.
10. **Tests** (`tests/testthat/`): create a synthetic fixture `tests/fixtures/mini_nace.parquet` (about 600 documents, 8 divisions, deliberately including duplicates across train/test and one rare division). Test: stratification of dev, seen/unseen flag, subsample weights sum to population, class text has one row per division, contract validation rejects bad input, majority baseline returns rank 1 only. All tests must run without network and without the real data.

Stop and report.

## Part B — Metrics, uncertainty, calibration, routing, report

11. **Point metrics** (`R/metrics.R`), all computed from the contract table plus truth: accuracy, top-5, top-10, macro-F1 over the 84 divisions present in the test truth (D-B4), weighted-F1, per-division precision/recall/F1 with support. Every metric exists in an unweighted form and a **weighted** form (using the subsample weights). Report both; the weighted form is the headline.
12. **Strata** (D-B1). Every metric is also computed for `seen_in_train` = TRUE and FALSE separately.
13. **Uncertainty.** Percentile bootstrap (B = 1000, seed from config) over documents, stratified by division, for every headline metric. **Paired bootstrap** for the difference between two methods on the same documents (resample document ids once, evaluate both). Return estimate, 95% CI, and for paired differences the share of resamples with the same sign.
14. **Calibration** (`R/calibrate.R`). Fit on **dev only**: isotonic regression of "top-1 correct" on the top-1 score (Platt as fallback for tiny dev sets). Apply to test scores. Report reliability table (10 bins), expected calibration error and Brier score, before and after calibration. Never fit on test; add a test that asserts this.
15. **Routing / coverage.** Sort documents by calibrated top-1 score, descending; compute cumulative accuracy against coverage; report **coverage at ≥ 95% accuracy** and at ≥ 90%, weighted. Store the full curve for plotting.
16. **Cost.** Aggregate per run: wall-clock per stage, seconds per 1 000 documents at predict time, LLM calls, prompt and completion tokens, calls per document, hardware fingerprint. These are columns in the comparison table, not footnotes.
17. **Report** (`reports/benchmark_report.qmd`, parameterised by a list of run ids). Sections: setup (splits, subsample, hardware), comparison table (weighted headline metrics with CIs, cost columns), seen/unseen table, paired differences, reliability plots, coverage curves, per-division table for the best method, confusion matrix top-20 divisions, and — verbatim — the prompt templates used by any LLM method. Render it for the M0a run.
18. **Tests** for every metric against hand-computed values on a tiny table (10 documents, 3 classes), for the bootstrap shape, for the weighted/unweighted distinction, for calibration refusing test data, and for the coverage curve on a known ordering.

Stop and report. The report must render from the numbered script without manual steps.

## Acceptance criteria (what the reviewer will check)

- No function fits anything on test or on the evaluation subsample; the only test-set reads are in predict/metrics and each is logged in `lockbox_access.jsonl`.
- Weights: sum equals population; weighted majority-class accuracy equals the population share of the largest division (this is a hard check).
- Macro-F1 denominator is 84, not 87, and this is stated in the report.
- Seen/unseen shares match the profile from task 01.
- The synthetic fixture exercises duplicates across splits and a rare division; tests pass offline.
- `docs/DECISIONS.md` records: subsample rule and resulting n, bootstrap settings, calibration method, the exact normalisation used for the seen/unseen flag.
