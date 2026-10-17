# Task 10 — Screen 1: Data and Setup, and the unique-text table

Read `CLAUDE.md` (v2 rules 1 and 2), `docs/design/spec_scherm1_data.md` including its "Wijzigingen na trunk-test ronde 1", and the Data and Setup screens in `docs/design/workbench_mockup.html`. This task does two things that must be kept apart in the plan: it rebuilds screen 1 on the engine, and it changes the engine's unit of work from "record" to "unique text with a weight". The second change touches every method and every metric, so the regression gates are the backbone of this task: after each part that touches the engine, the quick gate; at the end, the full gate, ESCO and parity.

Start with a plan: files, order, and — in detail — how the unique-text table flows through splits, methods, metrics and bootstrap while leaving the Norwegian figures identical. Wait for approval. One part per message; status report; stop.

## Part A — Out-of-core intake and column roles

1. **Sources** (`R/intake.R`, extend): csv/txt (delimiter, encoding, header detected and adjustable), xlsx (sheet), parquet, rds, RData (object), and a **SQL connection** (DBI; table or query). Reading is lazy (Arrow/DuckDB): a ten-row preview, counts and groupings run out of core. A test asserts that intake never materialises the full table in R memory (peak memory on the Norwegian train file stays below a stated bound).
2. **File roles**: `train`, `dev`, `test`, `reference`, `unlabelled`, `to split`; per file: path, hash, date, rows, and for `reference` the period and the classification version. One column mapping applied to all files of a project. **Replace** and **Remove** per file.
3. **Column roles** exactly as the spec table: `id` (generated if absent, reported), `text` (one or more; order; "skip if identical"), `name / identifier` (allowed only under the production policy), `label` (single / multi with separator or columns / hierarchical with level columns or a derivation rule; not-a-class codes), `covariate` (type; **available at coding time yes/no**; "no" is never a feature), `time`, `language`, `split`. Live preview of the composed document text for ten records.
4. **Partially labelled**: which records carry a label is derived and shown (count, share).
5. The project yaml (`config/schema.yml`) gains whatever fields these roles need; `validate_project()` enforces them; `norway_nace.yml` and the ESCO configs are migrated and still validate.

Stop and report. Quick gate.

## Part B — The unique-text table (engine change)

6. **Definition.** From each set, build the table of **unique normalised texts**: `text_key` (normalised, D-C3), one representative raw text, `weight` = number of records, the list of record ids, and the **label distribution** (code → count) where labels disagree. Blank texts are excluded from the unique count and reported as a flag (D-D1). Store as a versioned artefact per set under `data/processed/<project>/unique_<set>.parquet`.
7. **Flow.** Splits, document-text building, vectorisation, prediction and metrics operate on the unique-text table. Weighted metrics use `weight` (times the evaluation-sample weight where applicable). The `seen_in_train` flag becomes the count of the test text in train (keep the boolean as `count > 0`).
8. **Models without weights.** fastText and any method that cannot take instance weights: expand the unique table back to records at fit time (or sample with weight); document which per method.
9. **Regression gate — the whole point of this part:** every Norwegian reference figure must come out identical (D-C1) when computed on the unique-text table. Weighted accuracy on unique texts equals accuracy on records; this is tested on the fixture and on the real data. If any figure moves, stop and report before touching the reference.
10. **Frequency view.** A function returning the unique texts sorted by weight (the boilerplate at the top, the rare texts at the bottom) and the label-distribution entropy per text (the ambiguity measure), for screen 1's health panel and screen 2's class table.

Stop and report. Quick gate; also M0b and M3 (the models that expand) against the reference.

## Part C — Classification block and extra descriptions

11. **Classification skeleton**: source `from data` (title columns per code), `file` (code, title, parent), `api` (Klass; RAMON as a stub), or `none`. Levels detected and listed; label validation against the skeleton (unknown codes, codes without titles, level mismatches) shown immediately.
12. **Extra description sources**, uploaded on screen 1 and stored as **sources** for screen 2 (not used yet): official notes (includes/excludes split, D-B12), keyword lists, documents (a PDF or text file split per code on upload — a splitter that assigns passages to codes by code mention, with coverage reported). Each source: file, kind, coverage (codes covered / total), hash.
13. A table of sample classes (code, title, record count) with "show all".

Stop and report.

## Part D — Health check and Setup

14. **Health check as a job** (`R/health.R`): counts; empty/short texts; length distribution; duplicates per set and the frequency view; **overlap between sets** (train↔test, reference↔test) as counts and shares, plus the per-test-text count in train; **inconsistent labels** (same text, different codes: count, examples, entropy); label distribution and rare classes; codes outside the skeleton; language detection vs setting; covariate missingness and the coding-time answer. Output: a flag list (green/amber/red) with the consequence text from the spec, as i18n keys. The status card's "open flags" reads from this.
15. **Setup — fixes** with `Apply selected fixes`: group-wise re-split (identical texts stay in one set), temporal split when a time column exists, stratified evaluation sample with a configurable size and minimum per class (weights back to the population), reference↔test overlap exclusion, inconsistent-label handling (mark; option to exclude from test). Every fix writes a **new split version**; nothing is overwritten; the original stays as version 1; a diff (counts per set, per class) is shown.
16. **Setup — evaluation rules**: target level and "levels used by the methods" (target only / target and below / all), exclude codes, evaluation-sample size with advice, bootstrap B, calibration method, reference-set use (lookup baseline / example pool / extra train, each on/off), information policy (research / production) with the name/identifier rule tied to it.
17. **Navigation**: Data → Setup → Enrich with Previous/Next; Next saves (config + splits version) and locks the setup; the lockbox counter and hash are shown.
18. Norwegian project: `norway_nace.yml` reproduces the sealed splits of task 08b from the intake + setup path (same ids, same hashes) — this is the proof that the new screen 1 produces what the engine expects.

Stop and report with the status-report structure.

## Acceptance criteria

- Intake works for every listed format and the SQL path (tested with an in-memory SQLite/DuckDB table), out of core, with Replace/Remove.
- The unique-text table is the engine's unit of work; all Norwegian reference figures identical (full gate), ESCO ladder unchanged, parity passes.
- The health check runs as a job and produces the flag list from the spec; the status card shows the flag count.
- Fixes never overwrite; each produces a versioned split set with a shown diff.
- `norway_nace.yml` through intake + setup reproduces the sealed splits byte-identically.
- Nothing dataset-specific outside `config/`; ESCO runs from file to report without a code change.
