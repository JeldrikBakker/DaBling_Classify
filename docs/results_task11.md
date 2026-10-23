# Results task 11 — layers (part B)

All comparisons on **dev** (v2 rule 5: explore on dev; the test set is not read, no lockbox use), with the natural class
distribution over the valid divisions, `activity_purpose` text; fit on the train core of the locked splits (split =
train, n = 359,559 records); paired, class-stratified bootstrap, B = 1000. Script: `scripts/11b_layer_rungs_dev.R`.

## Status of the part-B rungs on Norway

The new layers went through Apply layers and are stored with their inspection (examples:
`docs/task11_partB_layer_examples.md`), but **none is seen yet**; the seen lock refuses every rung that uses them:

| rung | uses | state |
|---|---|---|
| M1_dt_maxcode, M1_notes_incl_dt_maxcode | `data_terms` v1 | blocked: unseen |
| M1_notes_incl_neg_maxcode | `notes_excludes` v1 (negative, w = 0.5) | blocked: unseen |
| M2a_full_neg_maxcode | `notes_excludes` + `llm_excluded` v1 (negative, w = 0.5) | blocked: unseen |
| M1_nb_hier_equal / _123 / _248 | `titles_top.nb` v1 (Klass snapshot division titles) | blocked: unseen |
| M1_emb_maxcode | `embeddings` | not built: needs approval of the embedding calls and a reachable provider |

No paired number for these rungs exists yet. Planned run once seen (one command, sample 10,000 dev then full dev):
baseline `M1_notes_incl_maxcode` against the negative-evidence rungs with a dev-only weight sweep (0.25, 0.5, 1) and the
data-terms rungs; baseline `M1_nb` against the three hierarchy rungs.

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
