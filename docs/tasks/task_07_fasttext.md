# Task 07 — fastText (M3) and the learning curve

Read `CLAUDE.md` and `docs/DECISIONS.md`. This is the third method of deliverable 1 and the last missing row of the main table. fastText with character n‑grams is the standard light supervised model for short, noisy text; it is also the model Statistics Norway used, so the report can relate the two. Two parts; **report after each numbered point in one line; stop after each part.**

## Part A — Route, fit, evaluate

1. **Route.** Check, in this order, and pick the first that works on this Windows machine: (a) the `fastText` CRAN package (facebook's library wrapped for R); (b) the `fastrtext` package; (c) the official `fasttext` command‑line binary called from R. Record the choice, version and how it was installed in DECISIONS.md. The method must stay callable from the registry like any other (`fit`/`predict`, contract output).
2. **Input.** Text per D‑B6 (activity + purpose), lower‑cased; labels = division (00 excluded, D‑B7). Train on the `train` split (396,666 records), tune on `dev`, never on test.
3. **Tuning.** Use fastText's autotune on `dev` with a fixed time budget (report it, e.g. 20 minutes), optimising accuracy; report the chosen `dim`, `epoch`, `lr`, `wordNgrams`, `minn/maxn`, `bucket`, `loss`. If autotune is unavailable in the chosen route, a small manual grid over `epoch ∈ {5, 15, 25}`, `wordNgrams ∈ {1, 2}`, `minn/maxn ∈ {(0,0), (3,6)}`, `dim = 100` is acceptable; report the dev accuracy per grid point.
4. **Fit and predict.** Final fit on `train` with the chosen settings; predict top‑10 on the full valid test set and on the subsample; through the contract and the harness. Register as `M3_fasttext`. Report fit time, model size on disk, predict seconds per 1,000 records.
5. **Text‑field ablation** as for M0b: `activity`, `activity+purpose`, `activity+purpose+name`. Same settings, no re‑tuning. Paired differences per step.
6. **Comparisons.** Paired bootstrap `M3 − M0b` (both activity+purpose), on the full test and on the subsample; seen/unseen split; calibration (ECE before/after, Brier); coverage at ≥ 95 % and ≥ 90 %.

Stop and report.

## Part B — Learning curve and report

7. **Learning curve.** Stratified random subsets of `train` of 10,000, 50,000, 100,000 and all records (nested: each subset contains the smaller ones; fixed seed). Fit `M3` and `M0b` on each with the settings chosen at full size (no re‑tuning; record this as a known simplification). Evaluate on the full valid test set: weighted top‑1, top‑10, macro‑F1, with bootstrap CIs. Also the seen/unseen split per subset size: the seen share of the test set *changes* with the training subset (fewer training texts → fewer test texts seen), so report the seen share alongside.
8. **Figure.** `reports/figures/learning_curve.png` and the same as a ggplot object in the report: x = training records (log scale), y = top‑1 and top‑10, one line per method, with `M2a_full_maxcode` (label‑free) as a horizontal reference line. Caption states weights, 83 divisions and CI.
9. **Where does the label‑free method break even?** Read off (interpolate) the number of labelled training records at which `M3` and `M0b` reach the top‑1 and the top‑10 of `M2a_full_maxcode`. Report both numbers with the caveat that the curve has four points.
10. Re‑render the report with the complete main table (M0a, M0b, M1 variants, M2a, M2c best, M3), the ablation table with the fastText columns, the learning curve, and the per‑division table for `M3`. Write `docs/results_task07.md` in the same layout as the earlier results docs, including the numbers needed for the Intermediate Report's tables NL‑1 and NL‑2 in one block.

Stop and report with the status‑report structure.

## Acceptance criteria

- Tuning on dev only; the chosen settings and the tuning log are in the run folder.
- fastText predictions pass the contract; all metrics come from the shared harness.
- The learning‑curve subsets are nested and stratified, and the seen share per subset is reported.
- Cost columns filled (fit time, model size, predict s/1,000).
- The report's main table has no empty cells except the figures still to be produced by hand.
