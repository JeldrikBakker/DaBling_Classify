# Task 01 — Reconnaissance: environment, data profile, LLM throughput

Read `CLAUDE.md` first. This task builds nothing method-related yet. It answers three questions we need before planning: *can you reach everything*, *what does the data look like*, and *how fast is the local LLM*. Work through parts A → B → C in order. **If part A finds a blocker, stop after A and report** — do not work around access problems.

## Part A — Environment, access and project setup

1. Report OS, shell you are running in, and your current working directory.
2. Confirm you can list and read both parquet files in the project root (name, size in MB, and read only the schema — not the full data yet).
3. Locate the **base prototype** inside the project root (expected folder `10867983`, containing `app.R`, `R/`, `config/`). List its `R/` files. If you find a nested folder or a different name, report it and use what is there.
4. Confirm you can read `C:\Users\Gebruiker\Documents\dabling\`. List its top-level structure and any files that talk to Ollama (search for `11434`, `ollama`, `api/chat`, `api/generate`, `api/embed`), and what is under `models/`. If you cannot access it, stop and tell the user to restart you with `--add-dir C:\Users\Gebruiker\Documents\dabling` (or `/add-dir` in-session).
5. R: is `Rscript` on PATH? Report R version. Check availability of the base's packages (shiny, shinyWidgets, DT, data.table, arrow, text2vec, Matrix, jsonlite, httr2, digest, stopwords, textcat) plus quarto, testthat, renv, yaml, cli. Report which are missing. Initialise `renv` and install the missing CRAN packages.
6. Quarto: is the `quarto` CLI available? Report version.
7. Ollama: is it reachable at `http://localhost:11434`? List available models. Confirm `qwen3:14b` is present (report exact tag and digest). Run one trivial generation and report whether it ran on GPU (check `ollama ps` output and, if available, `nvidia-smi`). Report GPU model and VRAM.
8. Write the hardware fingerprint to `runs/hardware.json` (CPU model, cores, RAM, GPU + VRAM, OS, R version, Ollama version, date).
9. Set up the project: create the layout from `CLAUDE.md`; **copy** (do not move) the base's `app.R` and `R/*.R` into the project root and `R/`; do **not** copy `config/config.yml` (it contains a secret) — create `config/example.yml` with Ollama settings (`base_url`, `model`, `temperature: 0`, `seed`, `num_ctx`) and no keys. Write `.gitignore` as specified, `git init`, verify with `git status` that no parquet, no base folder and no `config/*.yml` other than `example.yml` is staged, then commit.

Deliver a short table: item → OK / missing / blocked, with the fix needed for anything not OK. **Stop here if anything is blocked.**

## Part B — Data profile (S1)

Read both parquet files with `arrow` (lazy; only materialise what you need). Produce `reports/01_data_profile.qmd` rendered to HTML, plus `docs/01_data_profile_summary.md` with the key facts in plain text. Cover:

1. Schema: all columns with type, and a one-line interpretation of each.
2. Row counts train / test.
3. The NACE target: column name, code format, number of distinct codes at full depth; derive the **2-digit division** and report the number of distinct 2-digit classes in train and in test, and any codes that fail to parse.
4. Class distribution at 2-digit (train and test): table sorted by frequency, plus a bar chart. Report the share of the 10 largest classes, the number of classes with fewer than 50 / 100 / 500 training records, and whether train and test have the same class set.
5. Text fields (at least company name, activity description, company purpose): share empty or under 3 tokens, length distribution in tokens (quantiles), and a language check on a random sample of ~2 000 records (which languages appear and in what proportion — use a simple detector; report its name).
6. Duplicates: exact duplicates of the activity text within train, within test, and **across train and test** (count and share). Also near-duplicates after lowercasing/whitespace-stripping.
7. Any other oddities: placeholder texts, test-looking records, extreme outliers.
8. Class descriptions: search the base prototype folder **and** the `dabling` folder for any NACE description source (xlsx/csv/parquet with titles and/or explanatory notes). Report what exists, for which NACE revision, and **in which language(s)**. Do not download anything new.

Do not draw conclusions about methods; just describe. Flag anything that would affect evaluation (e.g. cross-split duplicates).

## Part C — LLM throughput measurement (S0)

1. Implement `R/llm_ollama.R`: a provider that targets Ollama's **native** `/api/chat` endpoint (not the OpenAI-compatible one) so you can set `think: false`, pass the JSON schema via `format`, and set `options` (`temperature = 0`, `seed`, `num_ctx`). Retry once on malformed JSON. Reuse the **digest-keyed cache pattern** from the base's `R/utils_openai.R` (`enrich_texts_llm`) but write the cache to `cache/llm/`. Log per call: model digest, `prompt_eval_count`, `eval_count`, `total_duration`, `eval_duration`, success/failure. First read how `dabling` calls Ollama and reuse whatever is sound there; note in `DECISIONS.md` what you took from where.
2. Save the prompt below as `prompts/doc_enrich_v0.1.md`. Do not "improve" it; it will be reviewed.
3. Draw 100 random **test** records (fixed seed) with non-empty activity text. Run the enrichment on each. Store raw responses, parsed output, and per-call timings in `runs/task01_throughput/`.
4. Report: seconds per document (mean, median, p90), prompt and completion tokens per document (mean), failure/invalid-JSON rate, whether the GPU was used, and a linear extrapolation to 10 000 and 110 000 documents. Then rerun the same 100 documents once more and confirm the second run costs zero LLM calls (cache works).
5. Save 20 input → output examples to `docs/task01_enrichment_examples.md` for human inspection. Do not judge quality yourself beyond obvious breakage (empty fields, wrong language, refusal, added classification codes).

### Prompt `doc_enrich_v0.1` (system + user template)

System:
```
You are a text normalisation assistant for business descriptions.
You rewrite and enrich the text you receive. You never classify it, never assign codes or categories, and never mention any classification system.
Always write in the same language as the input text ({language}).
Return only a JSON object with exactly these fields:
- "normalised_text": the description rewritten as one or two clear, complete sentences in standard {language}. Correct spelling, expand abbreviations, remove contact details and marketing filler. Keep every factual statement about what the business does. Add nothing that is not stated or clearly implied.
- "keywords": 5 to 10 keywords or short phrases in {language} naming the economic activities, products and services that are stated or clearly implied.
- "input_language": the language you detected, as an ISO 639-1 code.
```

User:
```
Business description:
{text}
```

`{language}` is set from the language detected in Part B for the majority of records (expected: Norwegian). Use a single value for this measurement; per-record detection is a later refinement.

## Final report

Use the status-report structure from `CLAUDE.md`. Include the Part A table, the headline numbers from B, the throughput numbers from C, and an explicit list of decisions you need from us before task 02 (the evaluation harness).
