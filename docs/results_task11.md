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
differs **per class** — the relatedness weight (a) — can keep "eiendom" strong in 68 while weakening it elsewhere; that
is the measurement still open.
