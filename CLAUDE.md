# CLAUDE.md — Classification Workbench (AIML4OS WP10, Cluster 2)

## What this project is

A **classification workbench**: an R-based, reproducible environment that standardises the *process* of text-to-code classification for official statistics — same splits, same metrics, same reporting, same quality gates for every method. It is not a "generic classifier that solves everything". The first deliverable was a controlled benchmark of several methods on the Norwegian business register (NACE rev 2.1, **2-digit level only**) for the Cluster 2 Intermediate Report; tasks 09–15 rebuilt it as a five-screen workbench (Data & setup → Enrich → Label → Design & run → Results & report) over one engine, with a second project (ESCO → ISCO-08) as the genericity gate. The current state is in `HANDOVER.md`; every decision is in `docs/DECISIONS.md`.

The work is reviewed step by step by a methodological reviewer (via chat). You build one task at a time and stop for review. Do not run ahead.

## Paths and environment

- Project root (this folder): the repository root; all paths below are relative to it.
- Raw data (already here, **read-only, never move/modify/delete**):
  - `train_norwaydata_2026-01-13.parquet`
  - `test_norwaydata_2026-01-13.parquet`
- **Base prototype** (`10867983/`, an R/Shiny app): the starting point of task 01. Everything that was reused is ported into `R/`; the base itself is not part of the repository (gitignored, read-only where it still exists). Its unloaded copies (`R/utils_*.R`, `R/packages.R`, `R/legacy/`) were removed in task 15 part B; git history is their archive.
- **Ollama reference code** (read-only, on the reference machine only, not in this repository): `C:\Users\Gebruiker\Documents\dabling\` — a related project that talks to Ollama/`qwen3:14b`. The provider layer (`R/llm_provider.R`, `R/llm_ollama.R`) is the workbench's own client.
- Reference machine for the committed runs: Windows, 64 GB RAM, 16 cores, GPU available. Ollama runs locally at `http://localhost:11434` with `qwen3:14b`. Development containers: Linux, R 4.6.1 (renv.lock pins R 4.5.3; D-C4/D-C5 make results locale- and platform-independent within the gate tolerances).
- Stack: **R**, `renv` (pinned). Engine: `data.table`, `arrow`, `text2vec`, `Matrix`, `LiblineaR`, `fastText`, `jsonlite`, `httr2`, `digest`, `stringi`, `yaml`; GUI: `shiny`, `shinyjs`, `DT`, `callr`; reports: `quarto` (Quarto CLI, PDF through Typst); tests: `testthat`. Sparse text math stays in `text2vec`/`Matrix`.

## Lessons from the base — kept as rules

The base prototype had these problems; the harness fixed them and they must not come back:

1. Vocabulary and IDF are fitted on **train + class texts only**, then dev/test are transformed (never on what is evaluated).
2. Scoring is vectorised (doc × class score matrices may be dense at 2-digit; document-term matrices never are).
3. Thresholds are tuned on **dev** only.
4. Seed terms and everything derived from data come from **train** only.
5. Every LLM call runs at temperature 0, explicitly.
6. The LLM transport is the provider layer (Ollama native `/api/chat` with thinking off and a JSON schema via `format`); the OpenAI-compatible path is an optional provider, only for projects with `llm.external_allowed: true` and a mandatory `llm.external_reason` — the provider layer enforces it.
7. **Secrets come from environment variables only.** The base's `config/config.yml` contained a real API key: never copy it, never commit it, never print it. `.gitignore` covers `config/*.yml` except the committed project configs and `config/example.yml`.
8. Metrics come from the shared harness (top-k, confidence intervals, macro averages over the valid classes), never from a method.

## Repository layout

```
config/            project configs (YAML, no secrets): norway_nace.yml, esco_isco.yml, esco_none.yml, schema.yml, example.yml
R/                 the engine and the GUI modules (no side effects at source time); R/load_engine.R is the ONE load order
app.R              Shiny GUI: shell + the five screens + Settings; calls the same R/ functions as the scripts
scripts/           numbered entry points (02_harness.R, 11_regression_gate.R, 13c_design_run.R, 14c_report.R, 15_screens.R, ...)
scripts/archive/   one-off scripts of earlier tasks that still run (README.md says why each is archived)
methods/           user-added methods (plugins; TEMPLATE_method.R / .py)
prompts/           versioned prompt templates: <name>_v<major>.<minor>.md
inst/i18n/         interface strings en / nl / de (complete; tested)
splits/            sealed split versions (read-only for the harness, D-C5)
data/processed/    unit tables, layers, labels (gitignored)
cache/llm/         content-addressed LLM cache (gitignored)
runs/              one folder per run (config, seed, hardware, timings, metrics, predictions); runs/design/ for design runs
experiments/       saved designs per project
reports/           Quarto sources (design_report.qmd, benchmark_report.qmd) + rendered output (reports/out/)
tests/testthat/    unit tests, the GUI = script parity umbrella, the synthetic mini-NACE fixture (offline)
tests/reference/   the regression reference runs (D-C1)
docs/              DECISIONS.md, design documents (docs/design/), task briefs (docs/tasks/), results notes
```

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

## v2 rules (rebuild of the dashboard — read with the design documents)

The design documents live in `docs/design/`: five screen specifications, `spec_instellingen_llm.md`, `bouwplan_v2.md`, and `workbench_mockup.html`. **The mockup is the visual contract** (layout, wording, button order, navigation); the specifications are the functional contract (what happens under each button). Build what is there; report every deviation.

1. **Nothing dataset-specific outside `config/`**, the Klass provider and the test fixture. A second project (ESCO → ISCO, `config/esco_isco.yml`) must keep running from file to report without a code change; it is a regression gate together with the Norwegian runs.
2. **The unit of work is the unique text with a weight** (and a label distribution where labels disagree). Methods, metrics, enrichment and labelling operate on that table; models that cannot take weights expand or sample. Weighted metrics must equal metrics on the full data — this is tested.
3. **Labels have a purpose** (`audit`, `train`, `coding`, `gold`, `synthetic-review`) that fixes how they are drawn and what they may be used for. Labels drawn by targeted selection never enter a quality figure. Audit batches (which cover eval) are coded blind and are drawn from the auto-coded part (score ≥ t) when the project routes; routed units (score < t) are coded in `coding` batches — no probability sample, never a quality figure, labels go to the reference set and the train pool. Inclusion probabilities are stored and used as weights.
4. **Layers have provenance**: source, version, cost record, inspection, and a "seen" flag before use. Negative evidence is never positive text. Everything derived from data comes from train.
5. **Explore on dev; the locked test set is used only for promoted rows**, each use counted and visible. Designs are saved before they run. Steps that learn are fitted on train; thresholds and combiners on dev; the code routes this, not the user.
6. **Information policy per design**: `research` (no identifying fields, results are method claims) or `production` (everything available at coding time). Evaluation leakage is never allowed in either; the policy is a label on every row and report.
7. **One background job at a time, app-wide**, with a visible status (action, stage, elapsed, ETA), cancel that leaves a clean `ABORTED` marker, and a pid file so a restart can detect a running job. Jobs run in a **detached supervisor** (`R/jobs.R`, task 16) and wait in a **queue on disk**, run in order: closing or restarting the app does not stop a job, and a restarted app re-attaches to it ("running since"). A job whose process is gone (killed, machine off) is shown as **interrupted** and is never resumed by itself: Resume continues from its checkpoint (design run, promotion, search, population scoring) with a result identical to an uninterrupted run (`test-resume.R`, the real app in `test-app-browser.R`), or Discard. A job that carries a session key never waits in the queue. UI strings go through i18n keys; the data language is a project setting, the interface language a user setting.

8. **Every building block declares its dependencies.** A method, preprocessing step, layer builder or combiner registers `declares = list(files = c(...), packages = c(...))` naming the engine files and packages it needs. The production export (task 14b) is built from these declarations, not by static stripping; a test fits and predicts each declared set on the fixture in a clean session. User-added methods in `methods/` follow the same template and are validated on load.

9. **Model files are not kept by default** (reviewer, task 13 part D1). A run keeps its fastText model only with `--keep-model` or for a promotion; otherwise the model (`.bin`, `.vec`) and its training file are deleted after the last prediction, and the run records the model's sha256, size and settings in `ft_model_record.json`. (22 kept models had filled 21.7 GB and stopped a gate.) Design runs fit fastText with `thread = 1`: a non-deterministic first step makes every step after it unrepeatable. A RAG row stores the previous step's predictions in its run folder.

Every task starts with a plan (files, order, risks to the regression gates) and waits for approval. One part per message. **Two regression gates** (`scripts/11_regression_gate.R`, tolerances D-C1/D-C2 in `docs/DECISIONS.md`; the harness reads sealed splits and never writes `splits/` or `data/processed/`, D-C5):

- **Quick gate** (`--gate quick`: M0a, M1_stem_maxcode, M2a_full_maxcode, ~6 min). Strict: metrics 1e-8; codes, rank orderings, split ids and hashes identical; calibration/coverage curves 1e-3. Run the offline test suite with it.
- **Full gate** (`--gate full`: M0a, M0b_tfidf_logreg, M3_fasttext and the whole label-free ladder of task 05 — M1_nb, M1_en, M1_nb_maxcode, M1_stem_maxcode, M1_notes_maxcode, M1_notes_incl_maxcode, M2a_kw_maxcode, M2a_full_maxcode; ~2 h; `--gate ladder` runs the ladder alone) = the Norwegian byte-identity check on all five methods, always together with the ESCO parity run (`config/esco_isco.yml`, `--regression`) and `test-gui-parity.R`. M0b and M3 are platform-sensitive: aggregate metrics within 1e-3 and at most 1 % differing top-1 codes; the gate trains M3 with `thread = 1` (deterministic; the fastText binary has no seed option, its seed is constant), benchmarks may stay multithreaded and report their run-to-run variation. **M0b is gated within one platform** (D-C1, task 16): against a reference from another software platform (its `environment.json`) its checks are reported, not gated, and the gate's summary line counts them; the former Windows reference is kept in `tests/reference_windows/M0b` for comparison only. The CPU model is recorded and shown but is not part of the platform; a failing check while the CPU differs from the reference's makes the gate print "CPU differs from the reference: check this first".
- **Standard schedule per part:** a part that does not change how the engine computes results (intake, GUI, configuration, sources) -> quick gate + offline suite; a part that changes the engine's computation (unit of work, methods, metrics, splits) -> full gate + ESCO + parity; **the last part of every task and anything before promotion or delivery** -> full gate + ESCO + parity. The plan of each task states the gate per part.
- **Branch rule for engine parts:** every part that touches the engine is built on its own branch (`task<NN>-part<X>`), its gates run on that branch, and it is merged into `main` only when all its gates are green (fast-forward); the merge commit and `docs/DECISIONS.md` are the trace, the branch is deleted afterwards. A part that stops for a reviewer decision stays on its branch until the decision is made.
- **Re-referencing** (`tests/reference`) only with a documented cause and the diff shown in `docs/DECISIONS.md` (D-C1), on the reviewer's decision - never to make a failing gate pass; done with `scripts/11d_make_reference.R` (copies the run with its `environment.json` — every reference keeps its platform: CPU, OS, R, compiler, libc, BLAS) and `scripts/11c_reference_manifest.R`.
- Gate runs use `--regression` (logged as scope "regression", not counted in the lockbox). Never edit `scripts/02_harness.R` while a run executes.
- **Lockbox rule (enforced by the harness, `lockbox_check`):** a full run reads the locked test set. `--regression` is allowed **only for methods with a reference run in `tests/reference`**; every other full run is a **promotion** and needs `--promote "<reason>"` (GUI: the reason field on the Benchmark tab), logged in `runs/lockbox_access.jsonl` with scope `"promotion"` and the reason, and counted. Without it the harness refuses before reading anything. Exploration and speed checks run in sample mode (`--sample`) or on dev (`scripts/11b_layer_rungs_dev.R`).
- **The lockbox log is tracked in git** (`runs/lockbox_access.jsonl`; reviewer, task 16): every read of a test set stays in the history — commit the log with the work that wrote to it. Regression and export-validation lines stay in it and are not counted. Four lines are reconstructed from DECISIONS (marked `"reconstructed"`) after the log was lost with a container on 2026-11-24; the test set was looked at three times before that, and the counter says so.
- **A fresh container:** `bash scripts/setup_container.sh` (R 4.6.1 with the reference BLAS, Quarto 1.5.57, the renv library, the raw data with its checksums, the unit tables), then the quick gate (48 / 0). Nothing outside git survives a container: run folders, exports and rendered reports are local output; a lost promotion is not re-run to replace its artefacts.

## How to add a method, a layer or a screen

Every addition goes through a plan, its own branch, the gates of the standard schedule and a line in `docs/DECISIONS.md`.

- **A user method (no engine change):** copy `methods/TEMPLATE_method.R` (or `.py`) to `methods/<id>.R`, set `id`, `label`, `needs_labels`, `declares = list(files, packages)` and the two functions `fit(train_docs, train_labels, class_text, cfg)` and `predict(model, docs, top_k)` returning the output contract `(doc_id, code, score, rank)`. `plugins_load()` validates it on the fixture (contract, packages, the two edge cases) when the app starts; the Design screen then accepts its id in a row. A first dev run (`scripts/13b_design_dev.R`) is the real check.
- **An engine method:** a file `R/method_<name>.R` that calls `register_method(id, label, fit, predict, needs_labels, needs_llm, fit_weights, declares)` at source time; add the file to the method group in `R/load_engine.R`; for use in designs add a building block to `DESIGN_BLOCKS` (`R/design.R`, `.blk(kind, aliases, learns, declares, ...)`) and map it in `.design_scorer()` (`R/design_exec.R`). `learns` decides where the code fits it (train core / dev / out-of-fold). Fixture tests for the contract; a full run is a promotion (`--promote`).
- **A post step or combiner (design grammar):** a block in `DESIGN_BLOCKS` and a step function registered with `design_step_register(ids, fn)` in its own file (as `R/design_exec_comb.R`, `R/design_exec_tiebreak.R`, `R/design_exec_prior.R`, the RAG step in `R/rag.R`); the step reads and updates the row's state `E`. The block's `declares$files` must name that file (the production export is built from the declarations; `test-export-production.R` checks it in a clean session).
- **A layer:** a kind in `LAYER_KINDS` (`R/layers.R`; negative evidence in `LAYER_NEGATIVE`, label-derived in `LAYER_LABEL_DERIVED`), a builder that returns `.layer(id, kind, key, content, source, cost, declares)` with its provenance and cost record, and a place in `LAYER_ORDER`. Layers are stored with a content hash, inspected and marked seen before any run may use them (the seen lock); a layer derived from data is built from train only. The Classes tab lists it once it is built and stored.
- **A screen or sub-tab:** a module `R/mod_<name>.R` with `<name>_ui(id)` and `<name>_server(id, root, job, active_cfg, lang)`, added to the GUI group in `R/load_engine.R`; a container plus its toggle in `app.R`; the step or sub-tab in `WB_STEPS` / `WB_SUBS` (`R/shell.R`); every string as an i18n key in `inst/i18n/en.json`, `nl.json` and `de.json` (`test-i18n.R` fails on a missing key or a hard-coded string); long actions through the one job manager (`job_run`); the same action as a script function in `R/screens_cli.R` and a GUI = script block in `tests/testthat/test-gui-parity.R`.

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
