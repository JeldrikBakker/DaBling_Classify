# CLAUDE.md — Classification Workbench (AIML4OS WP10, Cluster 2)

## What this project is

A **classification workbench**: an R-based, reproducible environment that standardises the *process* of text-to-code classification for official statistics — same splits, same metrics, same reporting, same quality gates for every method. It is not a "generic classifier that solves everything". First deliverable: a controlled benchmark of several methods on the Norwegian business register (NACE rev 2.1, **2-digit level only**), feeding the Cluster 2 Intermediate Report.

The work is reviewed step by step by a methodological reviewer (via chat). You build one task at a time and stop for review. Do not run ahead.

## Paths and environment

- Project root (this folder): the repository root; all paths below are relative to it.
- Raw data (already here, **read-only, never move/modify/delete**):
  - `train_norwaydata_2026-01-13.parquet`
  - `test_norwaydata_2026-01-13.parquet`
- **Base prototype to extend** — the unpacked zip inside this folder (expected name `10867983`, an R/Shiny app: `app.R`, `R/`, `config/`). This is the starting point. Its `R/` files are ported into the new structure and extended; the original folder is kept untouched as a pristine reference and is gitignored.
- **Ollama reference code** (read-only, on the reference machine only, not in this repository): `C:\Users\Gebruiker\Documents\dabling\` — a related project that already talks to Ollama/`qwen3:14b` and has a small local embedding model under `models/`. Look here for how Ollama is called before writing your own client.
- Reference machine for the committed runs: Windows, 64 GB RAM, 16 cores, GPU available. Ollama runs locally at `http://localhost:11434` with `qwen3:14b`.
- Stack: **R**. The base uses `shiny`, `shinyWidgets`, `DT`, `data.table`, `arrow`, `text2vec`, `Matrix`, `jsonlite`, `httr2`, `digest`, `stopwords` (optional `textcat`). Keep `text2vec` for tf-idf (it is proven in the base and sparse). Add: `quarto`, `testthat`, `renv`, `yaml`, `cli`. Use `renv` from the start and pin versions.

## What in the base is proven and should be reused

- `R/utils_vectorize.R::tfidf_similarity()` — sparse tf-idf cosine between documents and class texts (text2vec + Matrix). Keep the approach.
- `R/utils_models.R` — the `register_model()` / `get_model()` registry. Extend it; every method becomes a registered model.
- `R/utils_openai.R` — the enrichment functions (`enrich_categories_llm`, `enrich_texts_llm`) and especially their **digest-keyed cache pattern** and JSON-schema output. Port the pattern, replace the transport (see below).
- `R/utils_hierarchy.R`, `R/utils_storage.R` (parquet checkpoints), `R/utils_seeding.R` (seed terms).
- The Shiny module structure (`modules-*.R`) stays as the GUI layer; the benchmark runs headless via scripts and the GUI calls the same functions.

## Known problems in the base — fix, do not inherit

1. `tfidf_similarity()` fits the vocabulary and IDF on documents **and** class texts together, including whatever is being evaluated. In the harness: fit vocabulary/IDF on **train + class texts only**, then transform dev/test.
2. `scores_long_dt()` loops row-by-row over the similarity matrix in R. At 110k rows this is needlessly slow. Vectorise it. (The doc × class score matrix at 2-digit is 110k × ~88 and *may* be dense — that is fine. The document-term matrix may not.)
3. The scoring module tunes the threshold on the same labels it reports metrics on. Thresholds are tuned on **dev** only.
4. `derive_seed_terms()` uses all labelled documents. Seeds come from **train** only.
5. Enrichment functions default to `temperature = 0.2` while config says `0.0`. Everything runs at 0, explicitly.
6. The LLM transport is hard-wired to `https://api.openai.com/...`. Replace with a provider layer that targets Ollama's native `/api/chat` (needed to disable thinking and to pass a JSON schema via `format`). Keep the OpenAI-compatible path only as an optional provider, and only for projects with `llm.external_allowed: true` (with a mandatory `llm.external_reason`); the provider layer enforces it.
7. `config/config.yml` in the base contains a real API key. **Never copy it, never commit it, never print it.** Secrets come from environment variables only. `.gitignore` must cover `config/*.yml` except a committed `config/example.yml`.
8. `compute_metrics()` has no top-k accuracy, no confidence intervals, and averages only over classes that occur in predictions ∪ truth. The harness replaces it.

## Repository layout (create in task 01)

```
config/            YAML configs (no secrets); every run = config + seed
R/                 functions, ported from the base and extended (no side effects at source time)
app.R              Shiny GUI (from the base), calls the same R/ functions
scripts/           numbered entry points: 01_profile.R, 02_harness.R, ...
prompts/           versioned prompt templates: <name>_v<major>.<minor>.md
data/processed/    parquet checkpoints (gitignored)
cache/llm/         content-addressed LLM cache (gitignored)
runs/              one folder per run: config, seed, hardware, timings, metrics, predictions
reports/           Quarto sources + rendered output
tests/testthat/    unit tests + a synthetic mini-NACE fixture so tests run offline
docs/              methodological notes, DECISIONS.md
10867983/          pristine base prototype (gitignored, read-only)
```

`git init` fresh at project root. `.gitignore`: `*.parquet` at root, `data/processed/`, `cache/`, `runs/*/predictions*`, `renv/library/`, `config/*.yml`, `!config/example.yml`, the base folder, `.Rproj.user/`, `.Rhistory`.

## Hard rules — these are methodological, not stylistic

**Sparse or nothing (for text matrices).** Never densify a document-term matrix. Text math stays in `Matrix`/`text2vec` sparse objects. Never compute document-against-document similarity on full data (440k × 440k does not exist); only document-against-class, or chunked. Add a test that fails if a DTM is densified.

**No leakage.**
- The official train/test split is sacred. Test is used only for final measurement.
- A `dev` split is carved from train (stratified on 2-digit class, fixed seed). Tuning, thresholds, calibration, prompt selection and hyper-parameter search happen on **dev only**.
- Anything derived from data (vocabulary, IDF, seed terms, class centroids) is derived from **train only** (plus class texts, which contain no labels of documents).
- **Scores on training data are out-of-fold.** A model that scores its own training data gives no honest uncertainty. Wherever scores on training units drive a choice (targeted train batches: uncertainty, disagreement), they come from a cross-fitted run (`scripts/12a_crossfit.R`: folds by unit, so identical texts never straddle folds).
- Evaluation always uses the natural (imbalanced) class distribution. Per-class balanced sampling is allowed for training only, never for evaluation.
- Duplicates across splits are detected and reported, never silently ignored.

**Uniform output contract.** Every method returns, per document, a ranked table `(doc_id, code, score, rank)` — the base's `scores_long_dt` shape. Metrics, calibration and routing are computed by the shared harness, never inside a method.

**LLM discipline (Ollama, qwen3:14b).**
- **External-LLM policy (per project):** texts may be sent to an external provider (anything but the local Ollama) **only for projects with `llm.external_allowed: true`**; the default is `false`, and `true` requires `llm.external_reason` (validated by `validate_project()`). Currently true: `norway_nace.yml` ("public open data, published by SSB on MinIO for WP10"), `esco_isco.yml` and `esco_none.yml` ("public ESCO data"). Any external call is still an LLM call: it needs the explicit per-task permission below.
- **Token rule: no LLM call without explicit permission per task.** Always check `cache/llm/` first; before any call, state a token estimate (calls × prompt + output tokens); every task has a stated token budget and stops when it is reached. Offline tests and cached reruns make 0 fresh calls.
- Temperature 0, fixed seed, thinking/reasoning **disabled** (Qwen3 is a hybrid reasoning model; thinking tokens are wasted here). Set `num_ctx` explicitly.
- Structured JSON output against a fixed schema; invalid/failed responses are counted and reported, never silently dropped or filled.
- Every call is cached in `cache/llm/` keyed by hash(prompt template version + model + parameters + input) — reuse the base's digest pattern. Reruns must be free.
- Prompt templates live in `prompts/`, are versioned, and the exact text is included in reports.
- **Enrichment prompts are classification-agnostic**: they never mention NACE, codes, categories, or any classification system, and never include the class list. Enrichment normalises/expands text; it does not classify. Output language = language of the input (configurable target language for an explicit translation variant).
- **RAG prompts never show the text itself as an example**: a retrieved example (reference set, earlier labels) is dropped when, after the project's text normalisation, one text contains the other — in either direction, identical texts included (`rag_drop_identical()`). Applies to every RAG-style prompt (the LLM rater, task 13 pipelines).
- **Provider fingerprints are stored per call** (cache record and the run's per-call table); every report of an LLM run shows how many distinct fingerprints its answers carry.
- Log per call: model name + digest, `prompt_eval_count`, `eval_count`, `total_duration`, `eval_duration`, success/failure.

**Every run is reproducible and costed.** A run folder contains: the config, seed, git commit, R session info, a hardware fingerprint (CPU, RAM, GPU model/VRAM, OS, Ollama version), wall-clock and CPU time per stage, and for LLM stages the token and call counts. Compute time, token counts and hardware are first-class results — they go in the comparison tables next to accuracy.

**`--sample` mode is mandatory.** Every script accepts a sample size (default e.g. 10 000) so the whole pipeline runs end-to-end in seconds during development. Full-size runs are explicit.

**Honesty.** Never fabricate, estimate, or "fill in" numbers. If something cannot be measured, say so. If a result looks too good, suspect leakage first and say so. If instructions are ambiguous or conflict with these rules, stop and ask.

## Definition of done (every task)

1. Code runs from a clean session via the numbered script with the documented config.
2. `testthat` passes, including on the synthetic fixture (no network needed).
3. `docs/DECISIONS.md` updated with any choice that a reviewer might question.
4. A short **status report** in this exact structure, pasted as your final message:
   - What was built / measured
   - Key numbers (with sample size and split used)
   - Deviations from the task or from this file, and why
   - Open questions / decisions needed before the next task
   - Anything that looked suspicious

Then stop. The next task comes after review.


## v2 rules (rebuild of the dashboard — read with the design documents)

The design documents live in `docs/design/`: five screen specifications, `spec_instellingen_llm.md`, `bouwplan_v2.md`, and `workbench_mockup.html`. **The mockup is the visual contract** (layout, wording, button order, navigation); the specifications are the functional contract (what happens under each button). Build what is there; report every deviation.

1. **Nothing dataset-specific outside `config/`**, the Klass provider and the test fixture. A second project (ESCO → ISCO, `config/esco_isco.yml`) must keep running from file to report without a code change; it is a regression gate together with the Norwegian runs.
2. **The unit of work is the unique text with a weight** (and a label distribution where labels disagree). Methods, metrics, enrichment and labelling operate on that table; models that cannot take weights expand or sample. Weighted metrics must equal metrics on the full data — this is tested.
3. **Labels have a purpose** (`audit`, `train`, `coding`, `gold`, `synthetic-review`) that fixes how they are drawn and what they may be used for. Labels drawn by targeted selection never enter a quality figure. Audit batches (which cover eval) are coded blind and are drawn from the auto-coded part (score ≥ t) when the project routes; routed units (score < t) are coded in `coding` batches — no probability sample, never a quality figure, labels go to the reference set and the train pool. Inclusion probabilities are stored and used as weights.
4. **Layers have provenance**: source, version, cost record, inspection, and a "seen" flag before use. Negative evidence is never positive text. Everything derived from data comes from train.
5. **Explore on dev; the locked test set is used only for promoted rows**, each use counted and visible. Designs are saved before they run. Steps that learn are fitted on train; thresholds and combiners on dev; the code routes this, not the user.
6. **Information policy per design**: `research` (no identifying fields, results are method claims) or `production` (everything available at coding time). Evaluation leakage is never allowed in either; the policy is a label on every row and report.
7. **One background job at a time, app-wide**, with a visible status (action, stage, elapsed, ETA), cancel that leaves a clean `ABORTED` marker, and a pid file so a restart can detect a running job. UI strings go through i18n keys; the data language is a project setting, the interface language a user setting.

8. **Every building block declares its dependencies.** A method, preprocessing step, layer builder or combiner registers `declares = list(files = c(...), packages = c(...))` naming the engine files and packages it needs. The production export (task 14b) is built from these declarations, not by static stripping; a test fits and predicts each declared set on the fixture in a clean session. User-added methods in `methods/` follow the same template and are validated on load.

9. **Model files are not kept by default** (reviewer, task 13 part D1). A run keeps its fastText model only with `--keep-model` or for a promotion; otherwise the model (`.bin`, `.vec`) and its training file are deleted after the last prediction, and the run records the model's sha256, size and settings in `ft_model_record.json`. (22 kept models had filled 21.7 GB and stopped a gate.) Design runs fit fastText with `thread = 1`: a non-deterministic first step makes every step after it unrepeatable. A RAG row stores the previous step's predictions in its run folder.

Every task starts with a plan (files, order, risks to the regression gates) and waits for approval. One part per message. **Two regression gates** (`scripts/11_regression_gate.R`, tolerances D-C1/D-C2 in `docs/DECISIONS.md`; the harness reads sealed splits and never writes `splits/` or `data/processed/`, D-C5):

- **Quick gate** (`--gate quick`: M0a, M1_stem_maxcode, M2a_full_maxcode, ~6 min). Strict: metrics 1e-8; codes, rank orderings, split ids and hashes identical; calibration/coverage curves 1e-3. Run the offline test suite with it.
- **Full gate** (`--gate full`: M0a, M0b_tfidf_logreg, M3_fasttext and the whole label-free ladder of task 05 — M1_nb, M1_en, M1_nb_maxcode, M1_stem_maxcode, M1_notes_maxcode, M1_notes_incl_maxcode, M2a_kw_maxcode, M2a_full_maxcode; ~2 h; `--gate ladder` runs the ladder alone) = the Norwegian byte-identity check on all five methods, always together with the ESCO parity run (`config/esco_isco.yml`, `--regression`) and `test-gui-parity.R`. M0b and M3 are platform-sensitive: aggregate metrics within 1e-3 and at most 1 % differing top-1 codes; the gate trains M3 with `thread = 1` (deterministic; the fastText binary has no seed option, its seed is constant), benchmarks may stay multithreaded and report their run-to-run variation.
- **Standard schedule per part:** a part that does not change how the engine computes results (intake, GUI, configuration, sources) -> quick gate + offline suite; a part that changes the engine's computation (unit of work, methods, metrics, splits) -> full gate + ESCO + parity; **the last part of every task and anything before promotion or delivery** -> full gate + ESCO + parity. The plan of each task states the gate per part.
- **Branch rule for engine parts:** every part that touches the engine is built on its own branch (`task<NN>-part<X>`), its gates run on that branch, and it is merged into `main` only when all its gates are green (fast-forward); the merge commit and `docs/DECISIONS.md` are the trace, the branch is deleted afterwards. A part that stops for a reviewer decision stays on its branch until the decision is made.
- **Re-referencing** (`tests/reference`) only with a documented cause and the diff shown in `docs/DECISIONS.md` (D-C1), on the reviewer's decision - never to make a failing gate pass.
- Gate runs use `--regression` (logged as scope "regression", not counted in the lockbox). Never edit `scripts/02_harness.R` while a run executes.
- **Lockbox rule (enforced by the harness, `lockbox_check`):** a full run reads the locked test set. `--regression` is allowed **only for methods with a reference run in `tests/reference`**; every other full run is a **promotion** and needs `--promote "<reason>"` (GUI: the reason field on the Benchmark tab), logged in `runs/lockbox_access.jsonl` with scope `"promotion"` and the reason, and counted. Without it the harness refuses before reading anything. Exploration and speed checks run in sample mode (`--sample`) or on dev (`scripts/11b_layer_rungs_dev.R`).
