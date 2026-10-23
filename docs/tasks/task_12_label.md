# Task 12 — Screen 3: Label

Read `CLAUDE.md` (v2 rule 3 above all), `docs/design/spec_scherm3_labelen.md` including its trunk-test changes and the pools/LLM-rater additions, and the Batches and Coding tabs in `docs/design/workbench_mockup.html`. This screen is new: nothing in the engine does labelling yet. The rule that orders everything: **every batch has a purpose, and the purpose fixes how it is drawn and what its labels may be used for.** Labels from targeted selection never enter a quality figure; audit, eval and gold batches are coded blind; inclusion probabilities are stored and used as weights.

Branch per part; quick gate after parts that touch the engine (B and D); full gate, ESCO and parity at the end. **Token budget:** 0 chat calls on real data. The "LLM as extra rater" on the fixture only, ≤ 50 calls, with approval. Start with a plan; wait for approval.

## Part A — Batches and sampling designs (manager side)

1. **Batch object** (`R/labelling.R`): id, project, purpose (`audit` / `train` / `gold` / `synthetic-review`), design, size, records (unit ids), per-record **inclusion probability**, coders, overlap fraction, gold items mixed in, mode (blind / decide-first / suggestions-first; blind forced for audit, gold, synthetic-review), created by/at, codebook version, status. Stored under `labels/batches/<id>/` with a manifest; never overwritten.
2. **Sampling designs**, all on the **unit-text table** (one label covers all records of a unit; the weight is shown):
   - `audit`: probability sample from the population the model is applied to — the unlabelled set, or the test split when everything is labelled; stratified by predicted class with a minimum per class; **threshold-weighted** option: inclusion probability 1 below the routing threshold, rising towards it, low far above; the probabilities are stored and the weights are their inverse;
   - `train`: targeted — uncertainty (calibrated score near the threshold), disagreement between two runs, rare classes, random; combinable; no weights needed (never evaluated);
   - `gold`: hand-picked or from a finished audit batch;
   - `synthetic-review`: all texts of a synthetic layer (task 11), one batch per layer version.
3. **Sample-size advice**: for audit/gold, the expected CI width on accuracy and per class for a given size; shown in the New-batch form.
4. **Assignment**: coders (names from a project setting), overlap fraction (records coded by two coders), gold items mixed in (a share, drawn from the gold pool), queue per coder; coders never see each other's labels.
5. **Batches tab** (`R/mod_batches.R`): the batch table (purpose, design, size, coders·overlap, agreement, progress), New batch with the four purpose cards in plain language, the iteration panel (placeholder until Part D).

Stop and report.

## Part B — Coding card (coder side) and provenance

6. **Coding card** (`R/mod_coding.R`): the text with its weight ("covers n records"), covariates available at coding time, the set it comes from; **search** in class descriptions and in the **reference set** ("how was this coded before"), lexical and semantic (embedding layer if present); hierarchical drill-down; multi-label with primary/secondary; "cannot code", "ambiguous", comment; "later" returns the record to the queue; keyboard shortcuts.
7. **Three modes**, per batch: blind (no suggestions); decide-first (choice recorded, then suggestions shown, confirm or change — both recorded); suggestions-first (label recorded as "with prior knowledge"). Suggestions = top-5 of a chosen run with score and, when the run has it, the LLM reasoning; **in blind mode the suggestion block is absent, not hidden** (test: the HTML contains no suggestion).
8. **Provenance per label** (`labels/labels.parquet`, append-only): coder, time, batch, purpose, mode, suggestions shown and their rank, chosen vs typed vs searched, duration, codebook version, comment, label(s). A test asserts every field is filled for every label written.
9. **Pools**: `gold` pool = all audit/eval/gold labels (never training); `train` pool = train labels (never counted in a figure). Reuse of audit labels for training is an explicit option with a warning, off by default.

Stop and report. Quick gate.

## Part C — Quality

10. **Agreement**: Cohen's κ (two coders) and Krippendorff's α (any number, nominal) per batch and per coder over time; gold-item score per coder; **adjudication** of disagreements (third coder or decision, versioned); ambiguity per class (share "ambiguous" / "cannot code", label-distribution entropy from the unit table).
11. **Anchoring effect**: agreement with gold in blind vs non-blind modes, reported when both exist.
12. **LLM as extra rater**: on the overlap records of a batch, the LLM codes blind with the current best pipeline's prompt (the RAG-style classification prompt from `prompts/`), results stored as a rater named `llm:<model>`; reported next to coder–coder agreement and against gold. Disagreements LLM–coder become a selectable design for the next train batch. **Fixture only in this task (≤ 50 calls, approval).**
13. **Reference set** grows with every validated label, each with round and purpose, so leakage into test stays checkable (a test: a label on a test-split unit never enters the reference set used as a feature under the research policy).

Stop and report.

## Part D — The iteration loop (with the harness)

14. **Round bookkeeping** (`labels/rounds.json`): per round the run used, the audit batch, the measured quality in the auto-coded part (weighted by inclusion probabilities), coverage at the threshold, the threshold chosen on this audit, and whether the previous round's threshold was confirmed on this fresh audit.
15. **Rules enforced by the engine** (each with a test): the locked holdout is never used for selection, training or threshold choice; every round draws a fresh audit; train labels never enter a quality figure; a label budget with a learning curve (quality per round vs labels spent) and a stop rule with CI.
16. **Harness hooks**: a run can be evaluated on an audit batch (weighted by inclusion probabilities) in addition to the test split; metrics code shared; the lockbox untouched.
17. **Iteration panel** on the Batches tab: the round table, labels spent vs budget, the learning curve, the stop-rule status.

Stop and report with the status-report structure. Full gate, ESCO, parity.

## Acceptance criteria

- Purpose fixes design, mode and allowed use; blind is forced for audit/gold/synthetic-review; a targeted batch can never produce a quality figure (test).
- Inclusion probabilities stored for every audit/gold record; weighted audit accuracy reproduces the full-test figure within the CI when the audit is drawn from the test split (test on Norway: an audit of 1,200 from the test split for M3 gives an accuracy whose CI contains the reference).
- Every label has complete provenance; blind mode contains no suggestion in the HTML.
- κ/α computed and tested against hand-computed values; adjudication versioned.
- The Norwegian figures and ESCO unchanged (full gate); parity passes; `norway_nace.yml` and `esco_isco.yml` run the Batches and Coding tabs without a code change.
- The screen is ready for the coder test with two colleagues (the bouwplan checkpoint before task 13).
