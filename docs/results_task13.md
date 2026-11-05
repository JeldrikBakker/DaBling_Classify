# Task 13 — results on DEV (part B: the new building blocks)

All figures in this file are **dev** figures (v2 rule 5: explore on dev). The locked test set was not read (no lockbox
use); none of these rows is promoted. 0 LLM calls.

## Set-up

- Project `config/norway_nace.yml`, sealed splits v1. Fitted on the **train core** (359,559 records, `split == "train"`,
  valid classes); evaluated on a **dev sample of 10,000 records** (seed 1, natural class distribution, valid classes).
- Script: `scripts/13b_design_dev.R` (`design_exec_row()`, `R/design_exec.R`). Paired, class-stratified bootstrap
  (B = 1,000) of every row against the baselines on the same records.
- Information policy **production** for this comparison (the register rows use the reference set as a step, which the
  research policy does not allow); the other rows do not depend on the policy.
- Objective metric **top-1** (logreg tunes its cost on dev top-1, as in the harness; fastText uses its dev grid).
- Coverage@95: the share of records that can be auto-coded at ≥ 95 % accuracy, with an isotonic calibration
  **cross-fitted within dev** (2 folds by text): no figure uses a calibration fitted on the same records.
- Runs: `runs/dev/20261105_205535_86ec85` (rows 1–15), `runs/dev/20261105_224122_19e82c` (BM25 with layers, after
  the fix of row 6; same dev sample, its own fastText fit).

## Rows

| row | design row | top-1 | macro-F1 | top-5 | coverage@95 | seconds |
|---|---|---|---|---|---|---|
| 1 | `logreg` | 0.7119 | 0.4734 | 0.8964 | 0.3302 | 3218 |
| 2 | `fastText` | 0.7287 | 0.4859 | 0.9258 | 0.3675 | 274 |
| 3 | `stemming -> layers[titles+notes+llm] -> tf-idf(max over codes)` (= M2a_full, best label-free) | 0.3734 | 0.2280 | 0.6477 | 0.0000 | 25 |
| 4 | `tf-idf` (= M1_nb) | 0.2759 | 0.1564 | 0.4187 | 0.0004 | 19 |
| 5 | `BM25` (titles) | 0.2611 | 0.1623 | 0.4068 | 0.0000 | 19 |
| 6 | `stemming -> layers[titles+notes+llm] -> BM25` | failed in run 1 (see below); 0.3604 / 0.2232 / 0.6168 / 0.0000 in run 2 | | | | 21 |
| 6b | `stemming -> BM25` (run 2) | 0.3331 | 0.2078 | 0.4892 | 0.0000 | 23 |
| 7 | `kNN` (k = 10, tf-idf, train index) | 0.6513 | 0.4581 | 0.8319 | 0.3001 | 58 |
| 8 | `register` (exact) | 0.1712 | 0.1239 | 0.1790 | 0.0023 | 6 |
| 9 | `register(fuzzy) -> fastText` | 0.7278 | 0.4881 | 0.9139 | 0.0424 | 37 |
| 10 | `logreg + fastText + kNN -> vote` | 0.7319 | 0.4842 | 0.9214 | 0.0005 | 1 |
| 11 | `logreg + fastText + kNN -> RRF` | 0.7162 | 0.4931 | 0.9195 | 0.0005 | 0 |
| 12 | `logreg + fastText + kNN -> stack` | 0.7348 | 0.5029 | 0.9243 | 0.4409 | 2 |
| 13 | `logreg + fastText + kNN -> rerank(model)` | 0.7352 | 0.4954 | 0.9250 | 0.4435 | 2 |
| 14 | `logreg + fastText + kNN -> ensemble_select` | **0.7386** | **0.5055** | **0.9266** | **0.4540** | 209 |
| 15 | `stemming -> layers[titles+notes+llm] -> fastText + cosine(max over codes) -> stack` | 0.7287 | 0.4859 | 0.9210 | 0.2675 | 1 |

Seconds = wall clock of the row in that run; members are fitted once and cached, so the combiner rows show only the
combiner's own time (the members' fits are in rows 1, 2, 7; ensemble_select includes its out-of-fold cross-fits).

## Paired differences against fastText (row 2)

| row | top-1 difference [95 % CI] | macro-F1 difference [95 % CI] |
|---|---|---|
| 1 logreg | −0.0168 [−0.0235, −0.0102] | −0.0124 [−0.0347, +0.0072] |
| 7 kNN | −0.0774 [−0.0860, −0.0690] | −0.0278 [−0.0500, −0.0094] |
| 9 register(fuzzy) -> fastText | −0.0009 [−0.0032, +0.0014] | +0.0022 [−0.0051, +0.0084] |
| 10 vote | +0.0032 [−0.0019, +0.0083] | −0.0017 [−0.0172, +0.0130] |
| 11 RRF | −0.0125 [−0.0186, −0.0062] | +0.0072 [−0.0152, +0.0245] |
| 12 stack | **+0.0061 [+0.0027, +0.0096]** | **+0.0170 [+0.0019, +0.0282]** |
| 13 rerank(model) | **+0.0065 [+0.0034, +0.0099]** | +0.0095 [−0.0009, +0.0189] |
| 14 ensemble_select | **+0.0099 [+0.0059, +0.0141]** | **+0.0196 [+0.0042, +0.0324]** |
| 15 fastText + cosine -> stack | +0.0000 [+0.0000, +0.0000] | +0.0000 [+0.0000, +0.0000] |

Against the best label-free row (row 3): BM25 with the same layers −0.0130 [−0.0210, −0.0038] top-1 (run 2); BM25 on
titles vs tf-idf one vector on titles: −0.0148 top-1 (rows 5 vs 4, not paired in the table; both against row 3: −0.1123
and −0.0975). kNN +0.2779 [+0.2670, +0.2900] (it uses the train labels; it is not a label-free method).

## Cascades and combiners per stage

| row | stages |
|---|---|
| 9 | register (fuzzy) decides 22.9 % of the records at accuracy 0.850; fastText the other 77.1 % at 0.691 |
| 10–14 | members logreg 0.712, fastText 0.729, kNN 0.651 on all records; combiner 0.732 / 0.716 / 0.735 / 0.735 / 0.739 |
| 15 | fastText 0.729, cosine 0.373; the stack keeps fastText's top-1 on every record (identical accuracy and macro-F1) |

ensemble_select weights (Caruana, 20 rounds with replacement, out-of-fold on a 20,000-record sample of the train core,
2 folds by unit): logreg 0.2, fastText 0.5, kNN 0.3. The out-of-fold top-1 of the selection climbed from 0.601 (first
member) to 0.623 (members fitted on 10,000 records each, hence lower than on dev); `runs/dev/20261105_205535_86ec85/notes.json`.

## Reading

- **Combining helps a little, and only the learned combiners do it reliably.** ensemble_select (+1.0 point top-1,
  +2.0 macro-F1), stack (+0.6 / +1.7) and rerank(model) (+0.7 / +1.0) beat fastText with intervals above 0 for top-1;
  their coverage@95 rises from 0.37 to 0.44–0.45. Unweighted vote is level with fastText; RRF loses top-1 (−1.3) because
  it gives kNN and logreg the same say as fastText.
- **The register lookup is a memory of the train core, not a method.** Exact: found for 19.9 % of dev (abstains on
  80.1 %), accuracy 0.862 on the records whose text occurs in the train core — fastText reaches 0.861 on the same
  stratum. Fuzzy: found for 22.9 % at 0.850 (row 9). As a first step before fastText it changes nothing (−0.0009, CI
  around 0): fastText has learned those texts too.
- **BM25 does not beat the tf-idf cosine** on the same class texts (−1.3 points with layers, −1.5 on titles).
- **kNN on tf-idf** (0.651) is below logreg and fastText alone but adds to them in the combiners.
- **The label-free cosine adds nothing to fastText in a stack** (row 15): the learned combiner follows fastText.

## Caveats (read before using any figure)

- **Dev is not test.** Members' settings were tuned on dev (logreg's cost, fastText's grid), so every row's dev figure is
  slightly optimistic, the baselines' included; the paired differences are less affected than the levels. A row reaches
  a test figure only by promotion.
- **fastText varies between runs** (multithreaded fit; no seed option): 0.7287 in run 1, 0.7302 in run 2 on the same dev
  sample (+0.15 points). The paired differences above are within one run (one fastText fit); a difference of the size
  of this variation is not a finding. The largest gain (ensemble_select, +0.99 points, CI +0.59 to +1.41) is larger than
  this variation, but its size depends on the fit.
- **Coverage@95 of cascades and voting combiners is not comparable:** in row 9 one calibration is fitted over two score
  scales (register shares and fastText probabilities), which collapses the coverage to 0.04; vote and RRF scores are
  coarse ranks (0.0005). A per-stage calibration of cascades belongs to part D (run design) and is not built here.
- **Dev sample of 10,000** of 44,080 dev records; the intervals are for this sample.
- **Not run on Norway:** the top-2 tie-breaker (it needs `notes_neighbours` seen; stored unseen, examples in
  `docs/task13_partB_norway_notes_neighbours_examples.md`), logreg tuned on macro-F1 (the code path is tested on the
  fixture; a Norwegian run is one 55-minute logreg fit), rerank(llm) and RAG (part C).

## ESCO (`config/esco_isco.yml`) — parity and smoke test only, no method claims

Reviewer decision: ESCO dev (233 records) is too small for method claims; it shows that the same rows run without a
code change. `runs/dev/20261105_205319_bbc802`: all 11 rows ran (logreg, M2a-style cosine, register(fuzzy) -> logreg,
BM25, kNN, vote, RRF, stack, rerank(model), ensemble_select, logreg -> tiebreak). The tie-breaker found **0 candidates**:
the ESCO neighbour map has almost no cross-class pairs at the 2-character target (same-class share 0.985).
