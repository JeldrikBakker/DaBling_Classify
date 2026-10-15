# Task 06 — Text-data enrichment (M2b / M2c) and the 2 × 2 design

Read `CLAUDE.md` and `docs/DECISIONS.md`. Division-side enrichment is done (task 05). This task enriches the **text data** with `doc_enrich_v0.3` and completes the 2 × 2 design: {text raw, text enriched} × {division raw, division enriched}. Text enrichment costs one LLM call per record, so everything runs on the **evaluation subsample** (10,000 records, weighted). The subsample is the only place where all four cells can be compared on the same records.

Three parts; **report after each numbered point in one line; stop after each part.**

## Part A — Validate the prompt before spending the budget

1. Run `doc_enrich_v0.3` on 500 random subsample records (fixed seed; the D‑B6 text). Sequential, cached. Report seconds per record, tokens, invalid‑JSON count.
2. Automated checks, as pre‑registered in DECISIONS: share of records with empty `keywords`, empty `main_activity`, and `ancillary` non‑empty while `keywords` empty; share whose `normalised_text` contains a two‑digit NACE code pattern or the word "NACE"; share whose output language is not Bokmål; distribution of the number of keywords. Report all.
3. Twenty random input → output examples to `docs/task06_enrichment_examples.md`, plus the six task‑01 probes if they occur in the subsample (else take "Holdingselskap.", "Borettslag." and "Investering i aksjer" from it). Do not judge; flag breakage only.

Stop and report. **Do not start Part B before review.** If the checks show a systematic problem, the prompt goes to v0.4 first.

## Part B — Enrich the subsample and re-evaluate the existing rungs on it

4. Enrich all 10,000 subsample records (unique texts only; report how many calls the cache saved). Sequential (`num_parallel = 1`, D‑A concurrency decision), resumable, progress log. Store `data/processed/doc_enrich_v0.3_subsample.parquet` with one column per output field, the record id, prompt version and model digest.
5. Cost record: calls, tokens, wall‑clock, seconds per record, and the projected cost for the full valid test set (99,874 records, unique texts) and for the whole register (train + test). These go in the report as the price of text‑side enrichment.
6. **Subsample evaluation of the existing rungs.** For `M0b` (activity+purpose), `M1_stem_maxcode` and `M2a_full_maxcode`, evaluate the *stored* full‑test predictions restricted to the subsample records, with weights. No new fits. Report weighted top‑1 / top‑10 / macro‑F1 and confirm that they agree with the full‑test figures within the bootstrap CI (they should; this is the check that the subsample is representative).

Stop and report.

## Part C — The enriched‑text methods and the 2 × 2 table

7. **Text representations.** From the enrichment artefact, three text variants: `T_kw` = `main_activity` + `keywords`; `T_norm` = `normalised_text`; `T_all` = `main_activity` + `keywords` + `normalised_text` (never `ancillary`). Each is a registered document‑text builder, applied identically to any method.
8. **Methods.** Stemmed, max over codes throughout:
   - `M2b_kw`, `M2b_norm`, `M2b_all`: enriched text × raw division representation (the `M1_stem_maxcode` division side);
   - `M2c_kw`, `M2c_norm`, `M2c_all`: enriched text × `M2a_full` division representation.
   Fit nothing new: vocabulary/IDF stay those of the corresponding division‑side rung (fitted on train + division texts). Predict on the subsample only.
9. **2 × 2 table** (weighted, subsample): rows text {raw, enriched‑best}, columns division {raw stemmed, M2a_full}, cells top‑1 / top‑10 / macro‑F1. "Enriched‑best" is the text variant with the highest top‑1 in the `M2c` column; state which one and show all three variants in a second table. Paired bootstrap for the four edges of the square and for the diagonal (`M2c_best` − `M1_stem`). Report whether the two effects add up (interaction).
10. **Supervised comparison on enriched text.** Fit `M0b` on `T_all`? — **No.** Training‑side enrichment would need 396,666 LLM calls; record in DECISIONS that the supervised model is compared on raw text only, and state the resulting asymmetry in the report.
11. **Cost–benefit line.** For the best enriched‑text cell: gain in top‑1 and top‑10 over `M2a_full` per 1,000 LLM calls, and the projected wall‑clock for the full test set and for the whole register. One sentence in the report says whether text‑side enrichment earns its cost at this text length.
12. Re‑render the report with the 2 × 2 table, the variant table, the cost line, and the prompt verbatim. Write `docs/results_task06.md`. Include the seen/unseen split for the `M2b/M2c` runs: enrichment may help unseen records more than seen ones, which would be a useful finding.

Stop and report with the status‑report structure.

## Acceptance criteria

- No new fit on any evaluation data; vocabularies come from the task‑05 rungs.
- All four cells of the 2 × 2 are measured on exactly the same 10,000 records, and the raw‑text cells agree with the full‑test figures within CI.
- `ancillary` never enters any document text; a test proves it.
- The enrichment artefact records prompt version, model digest and per‑record success.
- The cost of text enrichment is stated for subsample, full test and whole register, in calls, tokens and hours.
