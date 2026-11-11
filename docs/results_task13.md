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
- **Coverage@95 of cascades and voting combiners is not comparable.** The **0.04 of row 9 is an artefact**: one
  calibration is fitted over two score scales (register label shares and fastText probabilities) in one isotonic curve,
  which collapses the coverage; it says nothing about the cascade's routing quality. Vote and RRF scores are coarse ranks
  (0.0005). Reviewer decision 2026-11-07: in part D every stage of a cascade gets its own calibration on dev, and the
  coverage uses stage-aware thresholds; until then these coverage figures are not used.
- **Dev sample of 10,000** of 44,080 dev records; the intervals are for this sample.
- **Not run on Norway in the first runs:** the top-2 tie-breaker (it needed `notes_neighbours` seen; marked seen
  2026-11-07, results in the section below), logreg tuned on macro-F1 (the code path is tested on the
  fixture; a Norwegian run is one 55-minute logreg fit), rerank(llm) and RAG (part C).

## ESCO (`config/esco_isco.yml`) — parity and smoke test only, no method claims

Reviewer decision: ESCO dev (233 records) is too small for method claims; it shows that the same rows run without a
code change. `runs/dev/20261105_205319_bbc802`: all 11 rows ran (logreg, M2a-style cosine, register(fuzzy) -> logreg,
BM25, kNN, vote, RRF, stack, rerank(model), ensemble_select, logreg -> tiebreak). The tie-breaker found **0 candidates**:
the ESCO neighbour map has almost no cross-class pairs at the 2-character target (same-class share 0.985).

## The top-2 tie-breaker on Norway (part B2, 2026-11-07)

`notes_neighbours` v1 marked seen by the reviewer (caveat: references to a higher level expanded to all codes under it —
harmless at the 2-digit target). Run `runs/dev/20261107_160229_814ad4`: the same dev sample (10,000, seed 1), train core
359,559, research policy, objective top-1, paired bootstrap B = 1,000; `tiebreak(delta = 0.1)` on the cross-class pairs
of `notes_neighbours` (687 class pairs), tie-break texts titles + notes includes. A first attempt failed on row 2 (the
tie-break texts used a one-vector composition, refused beyond titles; fixed with the same per-code composition as
BM25) and was stopped and rerun; that failure is recorded here, not dropped.

| row | design row | top-1 | macro-F1 | coverage@95 |
|---|---|---|---|---|
| 1 | `fastText` | 0.7292 | 0.4864 | 0.3545 |
| 2 | `fastText -> tiebreak` | 0.7296 | 0.4913 | 0.3545 |
| 3 | `logreg + fastText + kNN -> ensemble_select` | 0.7379 | 0.5070 | 0.4521 |
| 4 | `logreg + fastText + kNN -> ensemble_select -> tiebreak` | 0.7385 | 0.5075 | 0.4521 |

| comparison | top-1 [95 % CI] | macro-F1 [95 % CI] |
|---|---|---|
| fastText -> tiebreak vs fastText | +0.0004 [−0.0010, +0.0019] | **+0.0049 [+0.0006, +0.0104]** |
| ensemble_select -> tiebreak vs ensemble_select | +0.0006 [−0.0009, +0.0021] | +0.0006 [−0.0022, +0.0032] |
| ensemble_select vs fastText (this run) | **+0.0087 [+0.0043, +0.0134]** | **+0.0206 [+0.0050, +0.0327]** |

The tie-breaker acted on 214 (fastText) and 212 (ensemble) records — 2.1 % of dev, the records whose top-2 are a
neighbouring pair within delta — and swapped 93 and 100 of them. The net gain is 4 and 6 records: as many swaps go
wrong as right, so the neighbours' notes texts separate the pairs barely better than chance on this subset. The small
macro-F1 gain on fastText says the swaps that go right fall in smaller classes.

**The 68↔64 block** (68 real estate, true share 0.204; 64 financial services, 0.032):

| row | 64 recall | 64 predicted share | 68 recall | 68 predicted share | 64 → 68 | 68 → 64 |
|---|---|---|---|---|---|---|
| fastText | 0.4335 | 0.0353 | 0.9093 | 0.2557 | 140 | 47 |
| fastText -> tiebreak | 0.4241 | 0.0346 | 0.9103 | 0.2570 | 143 | 46 |
| ensemble_select | 0.3924 | 0.0306 | 0.9250 | 0.2687 | 161 | 37 |
| ensemble_select -> tiebreak | 0.3956 | 0.0304 | 0.9279 | 0.2702 | 159 | 37 |

Class 68 is over-predicted by every row (0.256–0.270 against a true 0.204), and the ensemble makes that worse: it gains
overall by taking more records into the large class 68, at the cost of 64 (recall 0.43 → 0.39). The tie-breaker does
not repair the 64 → 68 confusion (140 → 143 on fastText, 161 → 159 on the ensemble): the pair is in the map only through
one code reference (64.99 → 68.20). How many of the 64 → 68 errors fall within the margin was not measured (the run
stores counts per row, not per pair). Reading: the 68↔64 problem is one of class mass (prior), not of
neighbouring texts; it is a case for the per-class threshold / prior correction in routing (part D), not for the
tie-breaker.

fastText varies between runs (0.7287, 0.7302, 0.7292 on this sample in three runs); the paired differences are within one
run.

## RAG on the synthetic fixture (part C2, 2026-11-09) — provider check, no method claim

gpt-4o-mini, `classify_rag_v1.1`, 42 fixture dev records, full list of 8 classes: 24 calls according to the API (8,613 +
442 tokens, $0.0016), the rest from the cache; outcomes coded 39 (all correct), none 3, invalid 0, http 0; 1 fingerprint.
Token probabilities of the code: 38 × 1.000000, 1 × 0.999706 — constant on this fixture, so its coverage@95 means
nothing. A rerun made 0 calls. The fixture is synthetic and easy; nothing here is a statement about RAG on real data.

## RAG on Norway dev (part C3, 2026-11-09)

**Labels:** openai gpt-4o-mini, prompt `classify_rag_v1.2` (rendering B), production policy, examples from the train
core only, **contamination caveat: hosted model, public register — the model may have seen the register.** Dev sample
of 500 records (seed 1), train core 359,559; paired, class-stratified bootstrap B = 1,000. Run
`runs/dev/20261109_155626_7a6bb9`. Confidence signal: the token probability of the code (`prob`, chosen in the pilot);
margin and self-reported score stored per call. Headline: "none" and every failure = error; next to it the labelled
figure "with fallback to the previous step".

| row | design row | candidate recall | top-1 | with fallback | macro-F1 | coverage@95 | calls (API) | tokens in + out (API) | $ |
|---|---|---|---|---|---|---|---|---|---|
| 1 | M2a_full cosine | — | 0.3560 | | 0.1696 | 0.0020 | | | |
| 2 | fastText | — | 0.7000 | | 0.3395 | 0.1460 | | | |
| 3 | logreg + fastText + kNN -> ensemble_select | — | 0.7100 | | 0.3384 | 0.4060 | | | |
| 4 | register -> logreg | — | 0.6940 | | 0.3169 | 0.0800 | | | |
| 5 | **R1** M2a_full cosine -> RAG (top 10) | 0.882 | 0.6320 | 0.6580 | 0.3357 | 0.0520 | 481 (+19 cached) | 728,024 + 12,972 | 0.117 |
| 6 | **R2** register -> logreg -> RAG (< 0.8) | 0.911 (of the 314 routed) | 0.6880 | 0.6920 | 0.3572 | (cascade: not comparable) | 313 (+1) | 398,194 + 8,637 | 0.065 |
| 7 | **R3** fastText -> RAG (top 10) — **incomplete** | 0.962 | (0.4900) | (0.6780) | (0.3016) | — | 331 (+55) | 424,423 + 8,966 | 0.069 |

**R3 is incomplete:** the run's LLM budget (1,150 calls / 1.85M tokens on the 3-characters estimate, = the approved
≈ 1,200 minus the pilot's 47) was used up after R1 and R2, which routed more records than expected (314 instead of
≈ 200); 114 of R3's 500 records were **not called (budget)** and count as errors in its headline, so R3's headline and
its paired differences are **not a measurement of R3**. On the 386 records it did call, R3's top-1 is 0.6347.

Paired differences (top-1, 95 % CI): R1 vs fastText **−0.0680 [−0.1000, −0.0400]**; R1 vs M2a_full cosine +0.2760
[+0.2260, +0.3220]; R2 vs fastText −0.0120 [−0.0420, +0.0160]; R2 vs ensemble_select −0.0220 [−0.0540, +0.0060], macro-F1
+0.0188 [+0.0003, +0.0411]. R2 against its own previous steps (row 4): on the 314 routed records (logreg score < 0.8) RAG
is right on 173, logreg on about 176 (derived from rows 4 and 6, whose other stages are identical) — RAG does not beat the
model whose uncertain records it receives.

**Shortlist vs LLM (R1):** the M2a_full cosine has the correct class among its top 10 + example classes in 88.2 % of the
records; RAG picks it in 63.2 / 88.2 = 72 % of those. fastText alone reaches 70.0 % without an LLM. With R3 incomplete,
the split of the R1–R3 difference into shortlist and LLM is not yet measurable (R3's candidate recall is 0.962).

**Confidence (coded answers):**

| row | coded | correct | share prob = 1 | wrong at prob = 1 | AUC prob | AUC margin | AUC self | accuracy of the top 10 % / 25 % / 50 % by prob |
|---|---|---|---|---|---|---|---|---|
| R1 | 477 | 316 | 0.461 | 21 | 0.780 | 0.795 | 0.751 | 0.917 / 0.917 / 0.879 |
| R2 | 310 | 173 | 0.310 | 12 | 0.730 | 0.739 | 0.671 | 0.935 / 0.910 / 0.729 |
| R3 (386 called) | 365 | 245 | 0.474 | 14 | 0.795 | 0.805 | 0.771 | 0.892 / 0.891 / 0.907 |

The scores rank right above wrong (AUC 0.73–0.81; margin slightly above prob in every row, self-reported lowest and
coarse, 5–7 values), but **they saturate**: 31–47 % of the coded answers have probability exactly 1, and 12–21 wrong
answers are among them, so the top of the ranking never reaches 95 % accuracy — coverage@95 is 0.05 for R1 (and not
comparable for the cascade R2, per the reviewer's decision on cascades). **Finding: RAG with gpt-4o-mini gives a ranking
but no routable confidence at 95 %**; the saturated top (≈ 90 % accuracy) is the limit.

**64↔68** (10 true 64, 108 true 68 in the sample — small): RAG (R1, R2) lowers the over-prediction of 68 (predicted
share 0.228 / 0.230 against fastText 0.242 and ensemble 0.254; true 0.216) and raises 64 recall in R2 (0.70 vs 0.60), with
more 68 → 64 errors (6–7 vs 5).

**Fingerprints:** 3 (R1), 4 (R2), 3 (R3) distinct `system_fingerprint`s over the run — the hosted model changed backend
during the run; per call in `calls_row0*.parquet`.

**Reviewer decisions after C3 (2026-11-10):** the **margin** is the default confidence signal of RAG rows (best in every
C3 row; prob and self reported next to it; the self-reported score is coarse, 5–7 values, and ranks lowest). Report
findings: **RAG ranks but does not route at 95 %**; **on logreg's uncertain records the LLM does exactly as well as
logreg itself** (173 vs ≈ 176 right of 314). The R1–R3 split (shortlist vs LLM) waits for the completion of R3.

## R3 completed with a deterministic fastText fit (part C3d, 2026-11-11)

`runs/dev/20261111_113102_ffcb2d`: the same 500 dev records (seed 1), fastText with **thread = 1** (top-1 0.700, as the
multithreaded fits 0.696–0.700), `fastText -> RAG (top 10)`, margin as the signal; labels as above (gpt-4o-mini,
production policy, contamination caveat). **API: 347 calls, 443,004 + 9,460 tokens, list price $0.072**; 153 answers
from the cache (136 from earlier runs, 17 prompts repeated within the run); outcomes **coded 480, none 20**, invalid 0,
HTTP errors 0; 7 distinct fingerprints over the 500 answers (441 under one).

| row | candidate recall | top-1 | with fallback | macro-F1 | vs fastText top-1 [95 % CI] | vs fastText macro-F1 [95 % CI] |
|---|---|---|---|---|---|---|
| fastText (thread = 1) | — | 0.7000 | | 0.3406 | | |
| **R3** fastText -> RAG (top 10) | 0.964 | 0.6460 | 0.6820 | 0.3527 | **−0.0540 [−0.0920, −0.0220]** | +0.0121 [−0.0159, +0.0394] |
| R1 (C3) M2a_full -> RAG (top 10) | 0.882 | 0.6320 | 0.6580 | 0.3357 | −0.0680 [−0.1000, −0.0400] (C3 run) | |

**Shortlist vs LLM (R1 → R3).** Every correct RAG answer is a candidate, so top-1 = candidate recall × the share of the
records with the true class among the candidates on which the LLM picks it ("pick rate"):

| row | candidate recall | pick rate | top-1 |
|---|---|---|---|
| R1 | 0.882 | 316 / 441 = 0.717 | 0.632 |
| R3 | 0.964 | 323 / 482 = 0.670 | 0.646 |

The difference R3 − R1 = +0.014 splits into **shortlist +0.057** (the better candidates: 0.082 more recall at R1's pick
rate 0.717 = +0.059, or at R3's 0.670 = +0.055) and **LLM −0.043** (a lower pick rate on R3's candidates: −0.047 × 0.882
= −0.041, or × 0.964 = −0.045); midpoints of the two orders. The shortlist gains what the LLM gives back: with fastText's
candidates — which contain the classes fastText itself confuses — the LLM picks the right one less often (0.670) than
fastText's own rank 1 does within the same candidates (0.700 / 0.964 ≈ 0.726). Paired R3 − R1 is not available (two
runs; same records, different first steps).

**Confidence (R3, 480 coded, 323 correct):** AUC margin 0.766, prob 0.746, self-reported 0.753 (6 distinct values); 46 %
of the answers at probability 1 with 25 wrong among them; coverage@95 (margin) 0.000. The C3 finding holds: RAG ranks but
does not route at 95 %.

**64↔68** (10 true 64, 108 true 68): R3 predicted share of 68 0.244 (fastText 0.250, true 0.216), 64 recall 0.60 (as
fastText), 64 → 68 2 and 68 → 64 4 (fastText 2 and 5) — no change worth a claim at this n.

## prior_adjust on Norway dev (part D1, 2026-11-11)

`runs/dev/20261111_121128_ae398e`: dev sample 10,000 (seed 1), train core 359,559, fastText **thread = 1** (part-D rule),
objective top-1, paired bootstrap B = 1,000; `prior_adjust` = p'(c) ∝ p(c) · (train share / predicted share)^alpha,
renormalised per record, alpha tuned on dev on top-1 (grid 0–2, start 0.5; the figure is 2-fold cross-fitted).
Coverage@95 now per stage (here: one stage per row); routing with per-class thresholds (target 0.95; classes under 50
dev records on the global threshold; cross-fitted).

| row | top-1 | macro-F1 | coverage@95 | auto share (per-class thresholds) | alpha | TV(predicted, true shares) before → after |
|---|---|---|---|---|---|---|
| fastText | 0.7276 | 0.4906 | 0.3402 | 0.3808 | | |
| fastText -> prior_adjust | 0.7278 | 0.5067 | 0.3427 | 0.3746 | 0.5 (folds 0.5 / 1.5) | 0.0644 → 0.0527 |
| ensemble_select | 0.7375 | 0.5086 | 0.4504 | 0.4590 | | |
| ensemble_select -> prior_adjust | **0.7407** | **0.5309** | 0.4484 | **0.4648** | 1.5 (folds 1.5 / 1.5) | 0.0684 → 0.0525 |

Paired: `fastText -> prior_adjust` vs fastText top-1 +0.0002 [−0.0023, +0.0029], **macro-F1 +0.0161 [+0.0025,
+0.0264]**; `ensemble -> prior_adjust` vs ensemble top-1 +0.0032 [−0.0004, +0.0069], **macro-F1 +0.0223 [+0.0055,
+0.0412]**; vs fastText +0.0131 [+0.0091, +0.0176] top-1, +0.0403 [+0.0229, +0.0560] macro-F1. Sweep (all dev, top-1):
fastText flat (0.7269–0.7292, best 0.5); ensemble rising to alpha 1.5 (0.7375 → 0.7407), down at 2 (0.7356).

**64↔68 and the class shares** (316 true 64, 2,040 true 68): predicted share of 68 — fastText 0.250, + prior_adjust 0.248;
ensemble 0.263, **+ prior_adjust 0.239** (true 0.204); 64 recall ensemble 0.427 → 0.478; 64 → 68 errors ensemble 146 →
**123**, 68 → 64 46 → 56. The correction moves the ensemble back from its pull into the large class (its 64 → 68 count
returns to fastText's 124) and brings the predicted shares closer to the true ones (total-variation distance 0.068 →
0.052): the aggregate block in the making. On fastText alone the top-1 gain is nil; the gain is in the smaller classes
(macro-F1).

## Automatic search on Norway dev (part D2, 2026-11-11)

`runs/search/norway_nace/nor_search/20261111_172745`: successive halving (ASHA-style), objective top-1, research policy,
20 candidates (built blocks, seen layers; no RAG: LLM budget 0), fidelity = train records 5,000 → 15,000 → 45,000 →
135,000 → 359,559 (eta 3), every rung on the same 5,000 dev records, fastText thread = 1. 32 evaluations, 6,682 s.

| rung | train records | candidates | best | top-1 |
|---|---|---|---|---|
| 1 | 5,000 | 20 | stack -> prior_adjust | 0.6088 |
| 2 | 15,000 | 7 | rerank(model) | 0.6688 |
| 3 | 45,000 | 3 | rerank(model) | 0.7058 |
| 4 | 135,000 | 1 | rerank(model) | 0.7204 |
| 5 | 359,559 | 1 | **logreg + fastText + kNN -> rerank(model)** | **0.7358** |

BBC-CV on rung 3: 0.7055 [0.6897, 0.7220] against the naive 0.7058. The winner is a saved design row; it reaches a
test figure only by promotion. Note: the label-free row with data terms (0.563 at rung 1) uses train labels.
