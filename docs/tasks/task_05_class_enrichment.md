# Task 05 — Division-side enrichment ladder: stemming, official notes, LLM

Read `CLAUDE.md` and `docs/DECISIONS.md` (D-B9: max-over-codes is the standard cosine representation). Task 03 showed that the lexical method fails mainly on vocabulary: "Holdingselskap." matches nothing because division 64's title is plural, and compounds like "byggevirksomhet" share no token with "Oppføring av bygninger". This task closes that gap in steps, so that the report can say what each step contributes and what it costs. Nothing here touches the text data side; that is task 06.

Three parts; **report after each numbered point in one line; stop after each part.** Every new variant is a registered method id, runs on the full valid test set (no LLM calls per record), and is compared with paired bootstrap against `M1_nb_maxcode`.

## Part A — Housekeeping and the free step

1. Fix `R/cost.R`: `seconds_per_1000_docs` divides by unique documents, not by prediction rows. Re-derive the value for all existing runs from their stored stage timings; do not re-run them. Record in DECISIONS.md.
2. Add `M1_nb_maxcode` to `reports/benchmark_report.qmd` and re-render.
3. **Stemming variant.** Apply the Norwegian Snowball stemmer (`SnowballC`, "norwegian") to both the text data and the code titles, everything else identical to `M1_nb_maxcode`. Register as `M1_stem_maxcode`. Run full. Report accuracy, macro-F1, top-10, the paired difference against `M1_nb_maxcode`, and repeat the five spot checks from the task-03 follow-up ("Holdingselskap." must now find division 64). This is the free step: no LLM, no download, and it tells us how much of any later LLM gain is just morphology.

Stop and report.

## Part B — Official explanatory notes (no LLM)

4. Fetch the Norwegian standard SN 2025 (the national NACE Rev. 2.1) from Statistics Norway's Klass API, including the notes ("includes / excludes" texts) at all levels, in Bokmål. Store the raw JSON under `data/raw/klass/` with the URL, fetch date, classification id/version and SHA-256 in `docs/DECISIONS.md`. This is the one permitted download; it is versioned and never re-fetched silently.
5. Report coverage: for how many of the 623 five-digit codes and 86 divisions do notes exist, median note length in tokens, and three examples. Check that the SN 2025 codes match the codes in the parquet (report mismatches).
6. **Notes variant.** Class text per five-digit code = title + its notes (and the notes of its parents up to the division, if the code itself has none). Stemmed, max over codes. Register as `M1_notes_maxcode`. Run full, paired against `M1_stem_maxcode`.

Stop and report.

## Part C — LLM enrichment of the division side (M2a)

7. Save the prompt below as `prompts/class_enrich_v0.1.md`. Do not "improve" it. The class side may know it is a classification: that is its job. What it may not do is widen a code beyond its title and notes.
8. Enrich **per five-digit code** (623 calls; sequential, cached, `qwen3:14b`, think off, temperature 0, seed, `num_ctx` 2048 with the guard). Input per call: division title, code title, and the code's notes if present. Store the artefact as `data/processed/class_enrich_v0.1.parquet` with a column per output field. Report: calls, tokens, wall-clock, invalid-JSON count, and twenty random code → output examples in `docs/task05_class_enrichment_examples.md` (flag only breakage: empty fields, wrong language, terms clearly outside the code's scope).
9. Two representations, both stemmed, max over codes:
   - `M2a_kw_maxcode` — code title + keywords;
   - `M2a_full_maxcode` — code title + notes + keywords + typical descriptions.
   Run both full. Paired differences: `M2a_kw` − `M1_stem`, `M2a_full` − `M1_notes`, `M2a_full` − `M2a_kw`.
10. Re-render the report with the full division-side ladder in one table: `M1_nb` → `M1_nb_maxcode` → `M1_stem_maxcode` → `M1_notes_maxcode` → `M2a_kw_maxcode` → `M2a_full_maxcode`, with `M0b` as the supervised reference line, plus the LLM cost column (calls, tokens, minutes) so the reader sees that the whole division side costs 623 calls once. Update `docs/results_task05.md` with all numbers in the same layout as `results_task03.md`.

Stop and report with the status-report structure.

### Prompt `class_enrich_v0.1` — system

```
You help build a search vocabulary for an official classification of economic activities (Norwegian NACE, SN 2025).
You receive one code: its division title, its own title, and where available its explanatory notes.
Your task is to list the words and phrases that a business would actually use, in a business register, to describe an activity that falls under THIS code.
Rules:
- Stay strictly within the scope of the code as defined by its title and notes. Do not add neighbouring activities, and do not add activities that the notes say are excluded.
- Write everything in Norwegian Bokmål.
- Include singular and plural forms, common compound words, formal and colloquial variants, and the products and services typically involved.
Return only a JSON object with exactly these fields:
- "keywords": 10 to 25 words or short phrases, in Bokmål, as described above.
- "typical_descriptions": 3 short self-descriptions (one sentence each) as a company in this code might write them in a business register.
- "excluded": 0 to 5 short phrases naming activities that are commonly confused with this code but do not belong to it (only if the notes or the title make this clear; otherwise an empty list).
```

### Prompt `class_enrich_v0.1` — user

```
Division: {division_code} {division_title}
Code: {code} {code_title}
Notes: {notes_or_none}
```

## Acceptance criteria

- Every variant is one registered method id, one run folder, full valid test set, cost columns filled; no variant fits anything on test.
- The ladder table shows monotone bookkeeping: each row states exactly what changed relative to the previous row.
- Klass fetch is versioned (URL, date, hash) and the code set matches the parquet, or mismatches are listed.
- The class-enrichment artefact is inspectable per code, and the twenty examples are in the docs.
- `seconds_per_1000_docs` is correct in all runs and in the report.
