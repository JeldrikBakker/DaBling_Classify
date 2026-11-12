# Task 14 — Screen 5: Results and report

Read `CLAUDE.md`, `docs/design/spec_scherm4_5_ontwerpen_resultaten.md` (screen 5 part), `docs/design/bouwplan_v2.md` §6–7 (visualisations, OpenML-style export, research bundle), `docs/design/vergelijking_openml_automl.md` §3d, §3m and §5, and the Results screen in the mockup. Almost everything this screen shows already exists as an artefact in run folders; the composer has no reader yet. The one engine-level novelty is the **aggregate block**: misclassification bias on class shares and corrected totals — the statistical-office level of quality.

Branch per part; quick gate after engine parts; full gate (design path), ESCO and parity at the end. **Token budget: 0.** Start with a plan; wait for approval.

## Part 0 — Small items carried over

Context-loading stage in the status box; the `cls_codes_under_one` format warning; the labelled "≈ sum of step measurements" line in the Design cost box.

## Part A — The table as designed, promotion, drill-down

1. **The table as designed** (`R/mod_results.R`): rows in design order; columns top-1, top-10, coverage@95 (weighted, with CI), then macro-F1, cost (seconds per 1,000 records, LLM calls per record, tokens), split (dev / dev → test), policy label; human names, ids on request; failed rows shown as imputed with the failure type.
2. **Promotion** to the locked test set: tick rows → "Promote n rows to the test set" → one measurement per row through the existing promote path (`--promote` with reason, lockbox scope `promotion`), after a confirmation that states the counter; promoted rows show dev → test side by side with the gap labelled "optimism of exploring". Without promotion no test figure exists (test).
3. **Drill-down per row**: seen/unseen, per-class table, confusion matrix (top 20), calibration (reliability, ECE, Brier), coverage curve, the `00`/not-a-class block, per-stage figures for cascades, the search log and convergence curve for search winners, RAG outcome table and fingerprint count for RAG rows.
4. **Paired comparison** between any two rows on the same records (existing paired bootstrap), with CI and sign agreement.
5. **Experiment log**: everything tried on this project (designs, searches, promotions) with split, date and policy.

Stop and report.

## Part B — Routing and the aggregate block (engine)

6. **Routing as one slider** on the calibrated score of a chosen row: coverage, expected error in the auto-coded part, records to manual coding; per-class thresholds when the row has them; "create audit batch for this threshold" → a `labels` batch with purpose audit, frame = the auto-coded part, PPS (task 12).
7. **Aggregate block** (`R/aggregate.R`): for a row, predicted vs true class shares on the evaluation set (weighted); **misclassification bias** per class; **corrected totals** using the confusion matrix estimated on the evaluation (or audit) sample — the classical calibration/confusion-matrix correction, with a bootstrap CI; report both naive and corrected shares. Tested against hand-computed values on a 3-class example; on Norway report the 68/64 case (the task-13 finding) before and after correction.
8. **Visualisations** (rule: every headline figure that summarises a curve is also shown as a curve): the **top-k curve** (k = 1…10, one line per selected row) and the **coverage–accuracy curve** (x = share auto-coded, y = accuracy in that part, 95 % and 90 % lines, the chosen threshold as a marker) — in the GUI interactive, in the report static.

Stop and report. Quick gate.

## Part C — Report and export

9. **Report** (Quarto, parameterised by project + design + selected rows): date/version banner (engine commit, model versions and fingerprint counts); the design verbatim with layer and split versions, constraints, objective and policy; the table (promoted rows dev → test); strata, per-class, confusion, calibration, coverage curves, top-k curves, paired differences, aggregate block, the search log for winners, prompts verbatim; the error framework filled in (one line per source: representation, measurement, processing, model, contamination, output, time); hardware; sign-off block (analyst, methodologist). Export HTML, PDF, Word. The report carries the "validated" stamp only for promoted rows.
10. **OpenML-style run export** (JSON per run: task = project + splits hash + evaluation rules; flow = design row + versions; run = predictions in the contract + evaluations + versions); documented, so uploading later is one step.
11. **Research bundle** (first version of task 14b's second export form): a folder with the selected design rows, their run folders (metrics, predictions, configs), prompts, the report and a README — reproducible as a paper supplement. The production export (single pipeline, `predict_new()`) stays for task 14b.
12. **Multi-project block** (shown only when the design has run on more than one project): scaled performance (baseline = 0, best = 1), rank table with Friedman/Nemenyi (critical-difference diagram) — ESCO + Norway as the first instance, labelled as a smoke test for ESCO.

Stop and report with the status-report structure. Full gate (design path), ESCO, parity.

## Acceptance criteria

- No test figure without promotion; promoted rows show dev → test and the counter.
- The aggregate block reproduces hand-computed values; on Norway the 68 over-prediction is visible and the corrected share is closer to the truth with a CI.
- Both curves exist for every row, GUI and report.
- The report renders from the numbered script without manual steps; its figures equal the GUI's (parity test on one design).
- The OpenML-style export validates against its documented schema; the research bundle reproduces one row's metrics in a clean session.
- Nothing dataset-specific outside `config/`; ESCO runs the whole screen without code change.
