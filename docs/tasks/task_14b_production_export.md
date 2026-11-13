# Task 14b — Production export

Read `CLAUDE.md` (v2 rules 8 and 9), `docs/design/bouwplan_v2.md` §6 ("Productie-export — export by construction") and §7, and `docs/design/vergelijking_openml_automl.md` §3k. The research bundle of task 14 serves the paper; this task serves the statistical process: **one promoted pipeline as a minimal, self-contained artefact** that predicts new texts without the workbench installed.

Principle: **export by construction, not by stripping.** Every building block declares its files and packages (`declares`); the export is the union of the declarations of the blocks in the promoted row, plus the fitted artefacts. `codetools::findGlobals` is a check that nothing was forgotten, not the source of truth. Branch per part; quick gate after A; full gate (design path), ESCO and parity at the end. Token budget: 0 (RAG rows are not exportable in this task; refused with the reason). Start with a plan; wait for approval.

## Part A — The export (engine)

1. **`export_production(cfg, promotion, out_dir)`** builds a folder (or an R package `dabling.<project>`; choose in the plan) containing:
   - the engine files named by the declarations of the row's blocks, copied verbatim, plus the small shared base (`project.R`, text locale, contract, calibration, routing) — and nothing else;
   - the fitted artefacts: model(s) (fastText kept for promotions, rule 9), vocabulary/IDF, class layers used (composed class texts, relatedness weights), calibration, thresholds (global and per class), prior-adjust weights, combiner weights;
   - `predict_new(texts, covariates = NULL, top_k = 10)` returning a data frame in the output contract plus `score_calibrated`, `route` (`auto` / `manual`) and `threshold_used`;
   - `renv.lock` with only the declared packages (and their recursive dependencies as installed);
   - `README.md`: provenance (project, design row verbatim, splits version and hash, layer versions, promotion id and date, report hash, information policy, contamination caveat where applicable), the model card (what it is for, evaluation figures with CIs, known weaknesses from the drill-down: weak classes, seen/unseen gap, routing figures), how to run, how to re-audit;
   - `MANIFEST.json` with sha256 per file.
2. **Never included** (test): test-set files, lockbox log, GUI modules, LLM cache of evaluation data, `data/processed`, run folders other than the promotion's artefacts.
3. **Declaration check**: a clean R session (`--vanilla`, library path = the export's own renv) sources only the export and calls `predict_new()` on the fixture dev texts; the result must equal the workbench's promotion predictions for those texts (contract-equal). `findGlobals` over the exported functions reports any symbol not defined in the export; a non-empty report fails the test.
4. **Exportable rows**: any promoted row without an LLM step and without `register` over a reference set larger than what fits in the export (option: include the reference lookup table, with its size reported). Plugins (R or Python) are exportable when their declared files and packages are present; Python exports include `requirements.txt`.

Stop and report. Quick gate.

## Part B — Validation on Norway and ESCO, and the GUI button

5. Norway: promote one deliverable row (fastText, scope promotion with reason "export validation", counted) if none is promoted yet; export it; in a clean session predict the **evaluation subsample texts** and compare with the promotion's predictions: identical codes, ranks, calibrated scores within 1e-8, routing identical. Report size of the export (MB) and prediction speed (texts per second) in the clean session.
6. ESCO: the same for M0b; no code change.
7. **Dockerfile** (vergelijking §3k) for the export: an image that installs the export's `renv.lock` and runs `predict_new()` on a CSV in → CSV out; build is optional here (the sandbox may not run docker) but the file is tested for syntax and documented.
8. "Export for production" button on screen 5 for promoted rows: a background job, result = a zip with the folder and a line in the experiment log.

Stop and report with the status-report structure. Full gate (design path), ESCO, parity.

## Acceptance criteria

- The export predicts in a clean session, without the workbench, exactly what the workbench predicted (contract-equal; scores within 1e-8) on Norway and ESCO.
- The export contains nothing from the exclusion list; the declaration check passes; `findGlobals` is empty.
- README and model card are generated from the run artefacts, not written by hand; the report hash links the export to its validation.
- A promoted plugin row (fixture) exports and runs.
