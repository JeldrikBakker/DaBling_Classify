# Results task 11 — layers (part B)

All comparisons on **dev** (v2 rule 5: explore on dev; the test set is not read, no lockbox use), with the natural class
distribution over the valid divisions, `activity_purpose` text; fit on the train core of the locked splits (split =
train, n = 359,559 records); paired, class-stratified bootstrap, B = 1000. Script: `scripts/11b_layer_rungs_dev.R`.

## Part-B rungs on Norway — full dev (n = 39,957; train core n = 359,559)

Layers used (all seen after the chat review of 2026-10-24): `data_terms` v1, `titles_top.nb` v2 (full Klass names),
`notes_excludes` v2 (one row per code), `llm_excluded` v1, `embeddings` v1. Every row is a paired difference against the
rung named as baseline, class-stratified bootstrap B = 1000, 95 % percentile CI. "seen" = the dev text occurs in the
train core (19.7 % of dev).

### Negative evidence (weight sweep on dev)

| rung | w | accuracy | top-5 | macro-F1 | abstain | Δ accuracy [CI] | Δ macro-F1 [CI] |
|---|---|---|---|---|---|---|---|
| M1_notes_incl_maxcode (baseline) | — | 0.3215 | 0.5687 | 0.1968 | 0.0481 | — | — |
| M1_notes_incl_neg_maxcode (notes excludes) | 0.25 | 0.3158 | 0.5624 | 0.1919 | 0.0481 | −0.0058 [−0.0073, −0.0042] | −0.0049 [−0.0071, −0.0025] |
| | 0.5 | 0.3107 | 0.5532 | 0.1892 | 0.0482 | −0.0108 [−0.0129, −0.0085] | −0.0076 [−0.0105, −0.0040] |
| | 1 | 0.2959 | 0.5331 | 0.1784 | 0.0484 | −0.0257 [−0.0285, −0.0227] | −0.0184 [−0.0224, −0.0138] |
| M2a_full_maxcode (baseline) | — | 0.3657 | 0.6435 | 0.2237 | 0.0419 | — | — |
| M2a_full_neg_maxcode (notes + LLM excluded) | 0.25 | 0.3585 | 0.6376 | 0.2158 | 0.0420 | −0.0072 [−0.0089, −0.0056] | −0.0079 [−0.0102, −0.0054] |
| | 0.5 | 0.3506 | 0.6307 | 0.2074 | 0.0421 | −0.0151 [−0.0173, −0.0127] | −0.0163 [−0.0196, −0.0130] |
| | 1 | 0.3360 | 0.6075 | 0.1961 | 0.0423 | −0.0296 [−0.0327, −0.0268] | −0.0276 [−0.0321, −0.0235] |

**Negative evidence as subtracted cosine hurts, monotonically in w, at every weight tried** (all CIs below 0). The
abstention rate barely moves. A plausible reason: the excludes name *where else* an activity belongs, in the same
words as the documents of the class itself (an exclusion "X is classified under 85" shares its words with genuine
documents of this class that mention X), so subtracting it removes true signal. Not used further; the rungs stay
registered as a measured negative result.

### Data terms and embeddings (supervised: learned from train labels)

| rung | accuracy | top-5 | macro-F1 | abstain | acc seen | acc unseen | Δ accuracy vs M1_stem [CI] | Δ macro-F1 [CI] |
|---|---|---|---|---|---|---|---|---|
| M1_stem_maxcode (baseline) | 0.3338 | 0.5106 | 0.2065 | 0.0774 | 0.4456 | 0.3063 | — | — |
| M1_dt_maxcode (titles + data terms) | **0.5474** | 0.7828 | 0.3621 | 0.0150 | 0.7509 | 0.4974 | +0.2137 [+0.2094, +0.2185] | +0.1557 [+0.1480, +0.1643] |
| M1_emb_maxcode (titles + embedding-selected terms) | 0.4524 | 0.6775 | 0.2913 | 0.0257 | 0.6657 | 0.4000 | +0.1187 [+0.1143, +0.1231] | +0.0848 [+0.0775, +0.0932] |
| M2a_full_maxcode (label-free, for reference) | 0.3657 | 0.6435 | 0.2237 | 0.0419 | 0.4671 | 0.3408 | +0.0319 [+0.0271, +0.0366] | +0.0173 [+0.0109, +0.0239] |
| M1_notes_incl_dt_maxcode vs M1_notes_incl_maxcode | 0.5056 | 0.7611 | 0.3273 | 0.0105 | | | +0.1840 [+0.1800, +0.1881] | +0.1305 [+0.1236, +0.1377] |

**Checked as leakage first.** The train core holds no dev record (tested); the gain is not memorisation of identical
texts: on dev texts that do **not** occur in the train core the data-terms rung still gains +19.1 pp (0.497 vs 0.306).
The layer is 25 discriminative words per class learned from 360k **labelled** records — a supervised signal, so these
rungs are now registered `needs_labels = TRUE` and belong next to M0b (0.6028 weighted on test) and M3, not in the
label-free ladder. Compressed to 25 words per class, the labelled data take a cosine rung from 0.33 to 0.55.
The embedding selection (≈ 15 of the 50 candidates, contrastive) keeps less of that signal (0.45), although it removes
the statute wording (see the layer examples).

### Hierarchy weights (one vector per class; levels: division title, code titles)

| rung | accuracy | top-5 | macro-F1 | abstain | Δ accuracy vs M1_nb [CI] | Δ macro-F1 [CI] |
|---|---|---|---|---|---|---|
| M1_nb (baseline: code titles only) | 0.2702 | 0.4172 | 0.1501 | 0.1249 | — | — |
| M1_nb_hier_equal (1, 1) | 0.2453 | 0.4007 | 0.1445 | 0.1232 | −0.0249 [−0.0271, −0.0225] | −0.0056 [−0.0099, −0.0015] |
| M1_nb_hier_123 (1, 2) | 0.2626 | 0.4158 | 0.1522 | 0.1232 | −0.0076 [−0.0094, −0.0057] | +0.0021 [−0.0014, +0.0061] |
| M1_nb_hier_248 (2, 4) | 0.2626 | 0.4158 | 0.1522 | 0.1232 | identical to 1-2-3 (two levels: same direction) | |

Adding the division title as a weighted top level does not help accuracy; the more weight it gets, the worse.
Macro-F1 is flat at 1-2-3. Runs: `runs/dev/20261023_032224_b8c020` (notes, negative), `…033735_1df606` (M2a, negative),
`…035332_0a7354` (data terms, embeddings, with seen/unseen), `…033055_ee97ba` (hierarchy).

## Validation of the dev script on rungs that are seen (sample: 10,000 dev records)

Run `runs/dev/20261022_220228_7eee83`, baseline `M1_stem_maxcode`:

| rung | accuracy | top-5 | macro-F1 | abstain | Δ accuracy vs M1_stem [95% CI] | Δ macro-F1 [95% CI] |
|---|---|---|---|---|---|---|
| M1_stem_maxcode | 0.3416 | 0.5128 | 0.2099 | 0.0780 | — | — |
| M1_notes_incl_maxcode | 0.3222 | 0.5684 | 0.1942 | 0.0500 | −0.0194 [−0.0281, −0.0112] | −0.0157 [−0.0262, −0.0013] |
| M2a_full_maxcode | 0.3734 | 0.6477 | 0.2280 | 0.0431 | +0.0318 [+0.0215, +0.0412] | +0.0181 [+0.0065, +0.0341] |

For comparison, the weighted test figures of task 05 (`docs/results_task05.md`): M1_stem 0.3327, M1_notes_incl 0.3205
(incl − stem = −0.0122), M2a_full above both. **Dev and test agree in sign**: the includes notes cost accuracy (−1.9 pp on
dev, −1.2 pp on test) while top-5 rises (+5.6 pp on dev). *Correction (reviewer, 2026-10-23):* the part-B report first
quoted 0.3087 vs 0.3064 (+0.2 pp) — the **unweighted** accuracy of the evaluation subsample (`overall/unweighted`)
instead of the reported, inclusion-weighted figure (`overall/weighted`); the claimed sign difference does not exist.

## Part C — overlap resolutions on the Norwegian `llm_keywords` layer (full dev, n = 39,957)

Overlap matrix of `llm_keywords` v1 (words × classes, `scripts/11d_overlap.R`): 1,506 words in two or more classes. Two
**pre-declared** resolutions, no LLM calls, stored with the layer version (`llm_keywords_v1/resolutions/`):
`drop_shared` (every shared word removed from the keyword layer, in every class) and `downweight_shared` (each shared
word's column × 1/n_classes). Baseline `M2a_kw_maxcode` (titles + keywords, stemmed, max over codes); paired bootstrap,
B = 1000. Run `runs/dev/20261023_041707_427e4e`.

| rung | accuracy | top-5 | macro-F1 | abstain | Δ accuracy [CI] | Δ macro-F1 [CI] |
|---|---|---|---|---|---|---|
| M2a_kw_maxcode (unresolved) | 0.3398 | 0.6296 | 0.2038 | 0.0464 | — | — |
| M2a_kw_drop_maxcode | 0.2896 | 0.5589 | 0.2011 | 0.0529 | −0.0502 [−0.0543, −0.0461] | −0.0027 [−0.0083, +0.0028] |
| M2a_kw_down_maxcode | 0.3395 | 0.6320 | 0.2163 | 0.0464 | −0.0003 [−0.0035, +0.0030] | +0.0125 [+0.0078, +0.0172] |
| M2a_full_maxcode (reference) | 0.3657 | 0.6435 | 0.2237 | 0.0419 | +0.0259 [+0.0229, +0.0287] | +0.0199 [+0.0154, +0.0247] |

### The 68/64 attractor (dev, records)

| rung | 64: true / predicted share | 64 recall | 68: true / predicted share | 68 recall | 68→64 | 64→68 | top confusion pairs |
|---|---|---|---|---|---|---|---|
| unresolved | 0.0313 / 0.0687 | 0.428 | 0.2031 / 0.1389 | 0.487 | 902 | 169 | 68>64 902, 47>46 516, 68>77 488, 68>66 480, 68>46 436 |
| drop | 0.0313 / 0.1422 | 0.670 | 0.2031 / 0.0572 | 0.248 | **2,376** | 20 | 68>64 2376, 68>77 646, 47>46 377, 70>64 322, 68>47 314 |
| down-weight | 0.0313 / 0.1183 | 0.631 | 0.2031 / 0.0938 | 0.382 | **1,770** | 46 | 68>64 1770, 68>77 766, 68>66 522, 47>46 447, 68>46 260 |
| M2a_full | 0.0313 / 0.0691 | 0.452 | 0.2031 / 0.1497 | 0.536 | 821 | 203 | 68>64 821, 47>46 526, 68>77 483, 68>46 376, 68>66 346 |

**Answer to the keyword-overlap principle (first measurement): resolving overlap by dropping or down-weighting shared
words does not weaken the 68/64 attractor — it strengthens it** (68→64 from 902 to 2,376 / 1,770; 64 is predicted for
14 % / 12 % of dev against a true 3 %). Dropping costs 5.0 pp accuracy; down-weighting is neutral in accuracy and gains
+1.25 pp macro-F1 (smaller classes profit, 68 loses). Mechanism (from the matrix): the words that identify real
estate ("eiendom", "utleie", "fast") are themselves shared words, so a class-blind rule removes or weakens them in 68
too, while 64's distinctive words (holding, investering, aksjer) are unique and keep their weight. "Shared" is not
"uninformative for the class that owns the word". The principled resolution is assignment — keep the word in its best
class and drop it elsewhere — which is the LLM option of the spec (one call per word: 1,506 calls here) or a label-free
rule (e.g. keep a word in the classes whose title contains it); neither is run in this task.

## Part C2 — graded weights in the composition (full dev, n = 39,957)

Paired, class-stratified bootstrap B = 1000; Δ = rung − baseline [95 % CI]. Runs `runs/dev/20261023_114927_2f180b` (notes)
and `…_b565ce` (keywords). The relatedness weights (a) are built and tested offline but **not run on Norway**: they need
the word embeddings (permission pending, see the status report).

### (d) The excludes as a low-weight positive layer

| rung | λ | accuracy | top-5 | macro-F1 | Δ acc vs includes-only | Δ macro-F1 vs includes-only | Δ acc vs full notes | Δ macro-F1 vs full notes |
|---|---|---|---|---|---|---|---|---|
| M1_notes_incl_maxcode (includes only) | 0 | 0.3215 | 0.5687 | 0.1968 | — | — | +0.0218 [+0.0184, +0.0250] | +0.0192 [+0.0138, +0.0240] |
| M1_notes_incl_excl10_maxcode | 0.10 | 0.3245 | 0.5730 | 0.1996 | +0.0030 [+0.0016, +0.0045] | +0.0028 [+0.0013, +0.0045] | +0.0248 [+0.0214, +0.0277] | +0.0220 [+0.0168, +0.0267] |
| M1_notes_incl_excl25_maxcode | 0.25 | 0.3242 | 0.5764 | 0.2010 | +0.0026 [+0.0007, +0.0045] | +0.0042 [+0.0014, +0.0074] | +0.0244 [+0.0214, +0.0273] | +0.0235 [+0.0193, +0.0275] |
| M1_notes_incl_excl50_maxcode | 0.50 | 0.3133 | 0.5772 | 0.1890 | −0.0082 [−0.0108, −0.0057] | −0.0077 [−0.0115, −0.0035] | +0.0136 [+0.0111, +0.0158] | +0.0115 [+0.0083, +0.0150] |
| M1_notes_maxcode (full notes = excludes at weight 1, legacy text) | ≈1 | 0.2997 | 0.5677 | 0.1775 | −0.0218 [−0.0250, −0.0184] | −0.0192 [−0.0240, −0.0138] | — | — |

A small positive weight (0.10–0.25) on the excludes adds +0.3 pp accuracy and +0.3–0.4 pp macro-F1 over includes-only
(CIs above 0, small); from 0.5 upwards they cost, up to −2.2 pp at full weight. The excludes carry some positive
vocabulary of the class (what it is *near*), but at full weight their words pull documents to the wrong class.

### (b) Class-level IDF (a word in k class descriptions counts with 1/f(k))

| rung | accuracy | top-5 | macro-F1 | Δ accuracy [CI] | Δ macro-F1 [CI] | baseline |
|---|---|---|---|---|---|---|
| M1_notes_incl_cidf_maxcode (1/√k) | 0.3453 | 0.5991 | 0.1990 | +0.0237 [+0.0207, +0.0270] | +0.0022 [−0.0024, +0.0076] | M1_notes_incl_maxcode |
| M2a_kw_cidf_sqrt_maxcode (1/√k) | 0.3554 | 0.6440 | 0.2127 | +0.0156 [+0.0129, +0.0182] | +0.0089 [+0.0052, +0.0129] | M2a_kw_maxcode (0.3398) |
| M2a_kw_cidf_k_maxcode (1/k) | 0.3383 | 0.6411 | 0.2136 | −0.0015 [−0.0049, +0.0020] | +0.0098 [+0.0047, +0.0148] | M2a_kw_maxcode |
| M2a_full_cidf_sqrt_maxcode (1/√k) | 0.3691 | 0.6611 | 0.2287 | +0.0035 [+0.0002, +0.0066] | +0.0050 [−0.0009, +0.0110] | M2a_full_maxcode (0.3657) |

### The 68↔64 block (dev records)

| rung | 64 predicted (true 0.0313) | 64 recall | 68 predicted (true 0.2031) | 68 recall | 68→64 | 64→68 |
|---|---|---|---|---|---|---|
| M1_notes_incl_maxcode | 0.0433 | 0.264 | 0.1361 | 0.496 | 379 | 233 |
| M1_notes_maxcode | 0.0432 | 0.267 | 0.1388 | 0.481 | 363 | 272 |
| excludes λ 0.10 / 0.25 / 0.50 | 0.0444 / 0.0437 / 0.0432 | 0.279 / 0.273 / 0.263 | 0.1383 / 0.1385 / 0.1407 | 0.493 / 0.494 / 0.499 | 387 / 375 / 370 | 253 / 254 / 269 |
| M1_notes_incl_cidf_maxcode | 0.0748 | 0.431 | 0.1410 | 0.523 | **839** | 176 |
| M2a_kw_maxcode | 0.0687 | 0.428 | 0.1389 | 0.487 | 902 | 169 |
| M2a_kw_cidf_sqrt / _k | 0.0981 / 0.1259 | 0.580 / 0.675 | 0.1363 / 0.0952 | 0.509 / 0.390 | **1,321 / 1,868** | 102 / 44 |
| M2a_full_maxcode | 0.0691 | 0.452 | 0.1497 | 0.536 | 821 | 203 |
| M2a_full_cidf_sqrt | 0.1157 | 0.642 | 0.1141 | 0.452 | **1,646** | 61 |

Class-level IDF gains accuracy overall but, like the hard resolutions of part C, **strengthens 68→64**: a weight that is
the same for a word in every class also weakens the words that identify 68 (they are shared). Only a weight that
differs **per class** — the relatedness weight (a) — can keep "eiendom" strong in 68 while weakening it elsewhere:

### (a) Relatedness weights — temperature sweep (full dev; embeddings `text-embedding-3-small`, cache only)

W[c, w] = softmax over classes of cos(word, class concept) / T, applied to every layer of the rung. Runs
`runs/dev/20261023_145936_417137` (includes), `…145935_15d42d` (keywords), `…145937_610418` (full).

| rung | T | accuracy | top-5 | macro-F1 | Δ accuracy [CI] | Δ macro-F1 [CI] | 64 pred (true 0.0313) | 68 pred (true 0.2031) | 68 recall | 68→64 | 64→68 |
|---|---|---|---|---|---|---|---|---|---|---|---|
| M1_notes_incl_maxcode | — | 0.3215 | 0.5687 | 0.1968 | — | — | 0.0433 | 0.1361 | 0.496 | 379 | 233 |
| + relatedness | 0.02 | 0.3483 | 0.5837 | 0.2184 | +0.0268 [+0.0227, +0.0310] | +0.0217 [+0.0155, +0.0282] | 0.0515 | 0.2078 | 0.651 | 421 | 430 |
| | **0.05** | **0.3646** | 0.5799 | 0.2282 | **+0.0430 [+0.0394, +0.0469]** | +0.0314 [+0.0257, +0.0365] | 0.0474 | 0.2116 | 0.691 | 392 | 415 |
| | 0.1 | 0.3506 | 0.5918 | 0.2258 | +0.0291 [+0.0255, +0.0327] | +0.0291 [+0.0243, +0.0338] | 0.0454 | 0.1875 | 0.617 | 381 | 387 |
| | 0.2 | 0.3341 | 0.5940 | 0.2150 | +0.0126 [+0.0096, +0.0155] | +0.0182 [+0.0143, +0.0220] | 0.0443 | 0.1597 | 0.542 | 381 | 317 |
| M2a_kw_maxcode | — | 0.3398 | 0.6296 | 0.2038 | — | — | 0.0687 | 0.1389 | 0.487 | 902 | 169 |
| + relatedness | 0.02 | 0.3360 | 0.6509 | 0.2172 | −0.0038 [−0.0083, +0.0005] | +0.0134 [+0.0079, +0.0188] | 0.0706 | 0.1244 | 0.440 | 662 | 254 |
| | **0.05** | **0.3870** | 0.6559 | 0.2315 | **+0.0472 [+0.0434, +0.0510]** | +0.0277 [+0.0221, +0.0333] | 0.0647 | 0.1790 | 0.648 | **518** | 289 |
| | 0.1 | 0.3827 | 0.6568 | 0.2242 | +0.0429 [+0.0396, +0.0463] | +0.0204 [+0.0155, +0.0251] | 0.0628 | 0.1642 | 0.614 | 589 | 236 |
| | 0.2 | 0.3762 | 0.6513 | 0.2198 | +0.0364 [+0.0339, +0.0393] | +0.0160 [+0.0116, +0.0199] | 0.0628 | 0.1632 | 0.599 | 615 | 204 |
| M2a_full_maxcode | — | 0.3657 | 0.6435 | 0.2237 | — | — | 0.0691 | 0.1497 | 0.536 | 821 | 203 |
| + relatedness | 0.02 | 0.3367 | 0.6523 | 0.2221 | −0.0289 [−0.0334, −0.0247] | −0.0016 [−0.0078, +0.0040] | 0.0674 | 0.1226 | 0.435 | 619 | 253 |
| | 0.05 | 0.3933 | 0.6595 | 0.2418 | +0.0277 [+0.0236, +0.0316] | +0.0181 [+0.0120, +0.0236] | 0.0614 | 0.1685 | 0.627 | 528 | 283 |
| | **0.1** | **0.3987** | 0.6655 | 0.2466 | **+0.0330 [+0.0294, +0.0363]** | +0.0229 [+0.0176, +0.0277] | 0.0648 | 0.1590 | 0.607 | 603 | 227 |
| | 0.2 | 0.3927 | 0.6634 | 0.2431 | +0.0270 [+0.0242, +0.0298] | +0.0194 [+0.0151, +0.0236] | 0.0658 | 0.1521 | 0.575 | 630 | 196 |

**Pattern:** a graded, class-specific weight gains on all three rungs (+2.8 to +4.7 pp accuracy, +1.8 to +3.1 pp macro-F1,
CIs well above 0) with an optimum at T = 0.05–0.1; T = 0.02 is too sharp (only the single nearest class keeps a word).
Unlike every class-blind treatment (drop, down-weight, class-level IDF), it **weakens the 68→64 attractor** (keywords
902 → 518; full 821 → 528–603) and raises 68 recall (0.49 → 0.65). The gain holds on dev texts that do not occur in train
(keywords: unseen 0.317 → 0.358; full 0.341 → 0.363; includes 0.295 → 0.336). M2a_full with relatedness at T = 0.1
(0.3987) is the best label-free rung on dev. Leakage check: the weights use the class descriptions and word embeddings
only — no label, no dev or test text. The temperature was chosen on dev; the test figure will be read once, in task 13.

**Where the weights move (keywords layer, T = 0.05; `scripts/11f_relatedness_shift.R`).** 64's keyword list contains
"bolig" and "boliglån": their relatedness is 0.02 / 0.15 to 64 but 0.17 / 0.16 to 68 — "bolig" nearly vanishes from 64's
description, which is exactly the vocabulary that pulled real-estate documents into 64. 64 keeps its core
("kredittforetak" 0.67, "låneinstitusjoner" 0.51, "finansieringsforetak" 0.49); 68 keeps its "eiendom-" compounds
("boligforhandlende" 0.47, "eiendomssalgsagent" 0.46, "eiendomsmegler" 0.32; their relatedness to 64 ≤ 0.02). The 68 and
64 descriptions share only four non-stopwords ("egen", "fast", "drift", "andre"): the attraction never came from shared
description words but from words of one class that belong to another. Classes whose descriptions shift most (lowest mean
W of their own words): 74 (other professional activities), 46 (wholesale), 95, 47 (retail), 81, 77 — broad classes whose
keywords mostly belong elsewhere; the least: 12 (tobacco), 07, 05, 36, 39 — narrow classes with their own vocabulary.

**Embedding cache and reproducibility (35 calls, 188,305 tokens by the API).** Words: 14,354 new, 29 calls, 67,533 tokens
(estimate 61k at 3 characters per token). Re-fetch of the 2,803 rounded entries at full precision: 6 calls, 120,772 tokens;
only 594 of 2,803 lie within 1e-4 of the rounded vectors (median max |diff| 1.4e-4, p99 4.1e-3, max 0.030). Measured
cleanly on the 87 class-concept vectors stored unrounded in `embeddings` v1: 24 of 87 identical within 1e-4, median max
|diff| 1.3e-4, max 5.7e-3; cosine(original, re-fetch) min 0.99816, median 0.999999. **OpenAI's embeddings are not
bit-reproducible** (differences up to 3 % of a component on short texts); stored versions, not rebuilds, are the anchor.

## Part D — compound splitting (full dev, n = 39,957)

`M1_stem_maxcode` (lower-case + Snowball stemming) against `M1_stem_split_maxcode` (lower-case + compound splitting +
stemming; the splitter is learned from the train core inside the rung's fit). Paired bootstrap B = 1000. Run
`runs/dev/20261023_155400_5d01a7`.

| rung | accuracy | top-5 | macro-F1 | abstain | acc seen | acc unseen | Δ accuracy [CI] | Δ macro-F1 [CI] | fit + predict time |
|---|---|---|---|---|---|---|---|---|---|
| M1_stem_maxcode | 0.3338 | 0.5106 | 0.2065 | 0.0774 | 0.4456 | 0.3063 | — | — | 31 s |
| M1_stem_split_maxcode | 0.3632 | 0.6011 | 0.2281 | 0.0372 | 0.4643 | 0.3383 | **+0.0294 [+0.0258, +0.0332]** | **+0.0216 [+0.0136, +0.0302]** | 2,873 s |

**Measured: compound splitting is a real, free (no labels, no LLM) gain after stemming** — +2.9 pp accuracy, +9.1 pp top-5,
the abstention rate halved (texts whose words matched no class word now match through their parts), and +3.2 pp on
dev texts that do not occur in train. Coverage of the splitter (learned from 25,678 train words with frequency ≥ 5):
8.8 % of the dev word tokens and 54 % of the dev word types are split; 58 % of the 15,979 dev word types unknown to
train split into known parts. Cost: the split rung takes ≈ 90× the time of the plain stem rung (the full train core is
split twice, for the vocabulary and the matrix); storing the split vocabulary once is an obvious optimisation.

## Part D — text layers and synthetic examples (no evaluation in this task)

Text layers from the stored enrichment (0 calls): T_kw / T_norm / T_all, 10,000 documents each, 1 fallback to the raw
text; ancillary field never in a text; ancillary **content** restated in 1,816 T_norm and 42 T_kw texts (see DECISIONS).
Synthetic examples on the fixture (8 calls, 2,624 tokens, gpt-4.1-nano): 80 generated, 0 leakage, 80 kept; unusable
until coder review (task 12).
