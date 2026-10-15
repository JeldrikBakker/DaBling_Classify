# Task 03 — Division 00, the logistic-regression baseline and plain TF‑IDF cosine

Read `CLAUDE.md` and `docs/DECISIONS.md`. This task produces the first real numbers. Work in two parts; **report after each numbered point in one line; stop after each part.**

## Part A — Division 00 and the supervised baseline

1. **Decision D-B7 (record in DECISIONS.md).** Division `00` ("Uoppgitt", not stated) is not an economic activity but an absence of a label. It is **excluded from the truth** in evaluation and **excluded from the training labels** of supervised methods. Implement via `eval.valid_divisions` (now 86 in train, 83 in test). Records with `00` are *kept in the data*: they stay in the test files and they get predictions like any other record, but they are reported in a separate descriptive block ("what do methods predict for unclassified companies?") and never enter accuracy, F1, calibration or coverage.
2. **Re-derive the evaluation subsample** on the valid population (110 182 − 10 308 = 99 874 test records) with the same rule (D-B5) and the same seed. Report n, sum of weights (must be 99 874), and the new weighted majority-class share. Re-run M0a and confirm the hard check (weighted accuracy = share of the largest valid division) still holds. Keep the old subsample file under a versioned name; do not delete it.
3. **M0b — logistic regression on word TF‑IDF.** Fit on the `train` split (excluding `00`), vocabulary and IDF fitted on train only, sparse throughout. Choose the solver on speed and sparsity (`LiblineaR` one‑vs‑rest L2 is the obvious candidate; `glmnet` multinomial is acceptable if it runs in reasonable time) and record the choice and its fit time. Tune the regularisation strength on `dev` over a small grid (report the grid and the chosen value). Vocabulary: word unigrams + bigrams, `min_df` ≥ 5, cap 200 000 terms; record the values. Predict on the evaluation subsample (top‑10 ranked scores through the contract) and on the full valid test set.
4. Run M0b through the full harness and render the report for {M0a, M0b}. Report the weighted headline metrics with CIs, the seen/unseen split, the paired difference M0b − M0a, calibration (ECE, Brier before/after), coverage at ≥95% and ≥90%, and predict seconds per 1 000 documents.

Stop and report.

## Part B — M1, plain TF‑IDF cosine to the class descriptions

5. **Port `tfidf_similarity()`** from the base into `R/method_tfidf_cosine.R` with the two fixes from `CLAUDE.md`: vocabulary and IDF fitted on **train documents + class texts only** (then applied to any documents scored), and `scores_long_dt()` vectorised (top‑k via sparse row‑wise ordering or a dense 110k × 86 score matrix; never densify the DTM). Add a unit test proving that scoring the same documents twice gives identical scores and that scoring dev documents does not change the vocabulary.
6. **Register M1** (`needs_labels = FALSE`, `needs_llm = FALSE`): class text = `text_nb` from `class_text.parquet`, document text per D‑B6. Score = cosine; rank = descending; top‑10 in the contract.
7. **Variants, each as its own registered method id, all through the same harness:**
   - `M1_nb` — Norwegian class titles (main variant);
   - `M1_en` — English class titles (language‑mismatch comparison; expected to be much worse — that is the point);
   - text‑field ablation on `M1_nb` and on `M0b`: `activity`, `activity+purpose` (= D‑B6, main), `activity+purpose+name`. Six runs in total (three per method).
8. **Report** for all runs so far: comparison table (weighted headline metrics with CIs, cost columns), seen/unseen table, paired differences (M1_nb − M0b; M1_nb − M1_en; each text‑field step within a method), reliability plots, coverage curves, per‑division table for M1_nb and M0b, confusion matrix for the 20 largest divisions, and the descriptive block for `00` records (distribution of predicted divisions per method). Since M1 has no labels, note in the report that its "seen/unseen" split is informative in a different way: any seen/unseen gap for M1 reflects text properties, not memorisation.
9. **Error analysis, descriptive only:** for M1_nb and M0b, the ten most frequent confused pairs of divisions (true → predicted, weighted), and the accuracy by document length quartile.

Stop and report with the status‑report structure. Include the rendered report.

## Acceptance criteria

- `00` appears in no metric denominator; the report states "83 divisions" for macro‑F1 and shows the `00` block separately.
- Weighted majority accuracy on the new subsample equals the population share of the largest valid division (hard check).
- Vocabulary/IDF for M1 is proven (test) to be fitted without any evaluation documents.
- M0b tuning happened on dev only; the grid and choice are in the run config.
- Every run has cost columns filled (fit time, predict s/1 000 docs).
- Paired differences are reported with CI and sign‑agreement, not just point differences.
