# Task 13 — Screen 4: Design and run (the composer)

Read `CLAUDE.md`, `docs/design/spec_scherm4_5_ontwerpen_resultaten.md` (screen 4 part, incl. 4B‑bis and the trunk‑test changes), `docs/design/bouwplan_v2.md` §6–7 (plugins, Python, constraints), `docs/design/vergelijking_openml_automl.md` §3 and §5, and the Design tab in the mockup. The composer turns the rungs we built by hand into **designs**: rows of a results table written before anything runs, saved as versioned files, run on dev, promoted to the test set only by choice.

Branch per part; quick gate after engine parts; full gate, ESCO and parity at the end. **Token budget:** 0 chat calls on real data except the RAG dev runs in Part C, which need explicit approval with an estimate. Start with a plan; wait for approval.

## Part 0 — Before the plan: the coverage check from task 12

Repeat the audit‑validation on Norway with 1,000 draws (scope `audit-validation`, one logged look) and compare the analytic interval with a bootstrap interval within strata; report coverage for both on the whole split and on the auto‑coded part; the more conservative one becomes the default if the analytic interval under‑covers. No engine change beyond the estimator choice.

## Part A — Grammar, parser, declarations

1. **Grammar** (`R/design.R`): building blocks of five kinds — preprocessing, representation, layers (`layers[a+b]`), methods (incl. `register`, `BM25`, `kNN`, `RAG`), combinators (`vote`, `RRF`, `stack`, `rerank(...)`, `ensemble_select`) — and three operators: `->` sequence (or cascade when the next step takes only what the previous left), `+` parallel (must be followed by a combinator), `(cond)` conditions (`< t`, `top k`, `not found`). Presets: standard ladder, Norwegian deliverable, baselines only. A design file (`experiments/<name>_v<n>.yml`) stores rows, splits version, layer versions, constraints, objective metric and policy; it is written **before** the run and never overwritten.
2. **Declarations per row** (from `declares` of its blocks): learns yes/no per step and on which split it is fitted (train / dev / out‑of‑fold); LLM calls per record; estimated time from the throughput record; packages. The parsed diagram shows all of this (the mockup chips).
3. **Objective metric per design** (AMLB rule): one declared metric (top‑1, macro‑F1 or coverage@95) used for every tuning step and as the headline; mismatch is an error.
4. **Constraints block per design** (AMLB): time budget, cores, memory, LLM budget (calls, tokens); recorded in every run; a run that exceeds its LLM budget stops.
5. **Ablation warning**: when two rows differ in more than one block, the composer says so and offers the intermediate rows.
6. **Builder** (click‑to‑insert) and the text field produce the same object (test).

Stop and report. Quick gate.

## Part B — New building blocks

7. `register` lookup (exact / fuzzy over the reference set, with `not found` as a condition), `BM25`, `kNN` on the embeddings layer, `ensemble_select` (Caruana hill‑climbing on out‑of‑fold predictions from the task‑12 cross‑fit), `stack`, `vote`, `RRF`, `rerank(model)`; the **top‑2 tiebreaker** using the neighbour map (task 13 part 0) and the neighbours' includes; the **negation probe** (optional).
8. Fitting routing: every learning step is fitted on the split its declaration says; combinators on dev or out‑of‑fold; **never on test** (test per block).
9. Cascades report coverage and quality per stage.

Stop and report. Quick gate; dev comparisons of the new blocks on Norway in `docs/results_task13.md` (paired, CIs).

## Part C — RAG

10. `RAG(top k)`: candidates from the previous step (recall‑first — the task‑12 finding: 20/21 when the class is offered, 0/10 when not), the retrieved examples from the reference set under the containment rule, the classification prompt (`classify_rag_v1.0`, names candidates and examples), structured output, `none` allowed, confidence from self‑consistency or logprobs where available, **calibrated on dev** like any score. Cost columns filled.
11. Dev runs on Norway with approval: `cosine -> RAG(top 10)` and `register -> logreg -> RAG(< 0.8)` on a dev subsample sized to the budget; report accuracy, top‑k, coverage@95 and cost against the best label‑free and the supervised rows.

Stop and report.

## Part D — Run, progress, automatic search

12. **Run design (dev)**: one job, rows in order, each row a run folder; progress per row and stage with timer and ETA; cancel leaves finished rows; failed rows get the majority score in comparisons and a failure table by type (AMLB rule), never silently dropped.
13. **Automatic search**: successive halving with subsampling (ASHA‑style), parameters (minimum rung, η, budget) declared; every candidate logged with fidelity, score and time; convergence curve; the winner becomes a normal row; **BBC‑CV** optional correction on the winner's dev estimate before promotion, reported next to the test figure after promotion.
14. **Plugins**: `methods/` folder, R template, Python template via reticulate (`fit`, `predict` → contract dataframe; `declares` with requirements), validation on load on the fixture, "Add method" on the tab; an invalid method shows as "invalid: reason".
15. Design tab per the mockup; information policy visible; lockbox counter; Next to Results.

Stop and report with the status‑report structure. Full gate, ESCO, parity.

## Acceptance criteria

- The Norwegian deliverable preset reproduces the committed figures (full gate) as design rows.
- No test figure without promotion; the objective metric is the tuning metric; constraints recorded; failed rows imputed and listed.
- Every new block has `declares`, fits on its declared split, passes the contract, runs on ESCO without code change.
- The plugin path: a template R method and a template Python method both validate on the fixture and appear in the picker.
- Search log and convergence curve exist for one automatic search on dev (sample mode allowed).
