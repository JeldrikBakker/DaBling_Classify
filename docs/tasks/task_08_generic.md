# Task 08 — Make the workbench generic again: project abstraction and data intake

Read `CLAUDE.md` and `docs/DECISIONS.md`. During tasks 02–07 the engine became specific to the Norwegian NACE case: column names, the two‑digit truncation rule, the Norwegian stemmer, the Klass fetch, the "Bokmål" in the prompts and the division text built from `nace_21_name_nb` are all hard‑wired, and the data‑intake functions of the prototype were moved to `R/legacy/` without replacement. The first design principle of the architecture plan — one workbench for any text‑to‑code project — has been lost along the way. This task restores it. The Norwegian case becomes **one project configuration** that reproduces every committed result exactly; a second, non‑NACE dataset must run from intake to report through the GUI.

Three parts; **report after each numbered point in one line; stop after each part.** All existing runs must remain reproducible: the parity test and the committed `eval_metrics.json` of the Norwegian runs are the regression test for everything below.

## Part A — Project configuration schema

1. Define a **project schema** (`config/schema.yml` documenting every field, and `R/project.R` with `validate_project()`), covering at least:
   - `data`: train path, test path (optional: a single file with a `split` column, or a single file and a split rule), id column, text columns with roles (`primary`, `secondary`, `name`, `aux`), label column, optional `split` column, optional `language` column;
   - `labels`: `labelled: true/false`; `target_rule` — how the evaluation label is derived from the label column (`as_is`, `truncate: n_chars`, `map: file`), `exclude_codes` (the 00 rule), `hierarchy` (optional parent map file);
   - `classification`: source of class texts — `from_data: {code_col, title_cols}`, `file: path` (code, title, notes_incl, notes_excl), or `api: klass {id, version, language}`; the class‑text builder must accept any of these;
   - `language`: ISO code; stemmer (`snowball: <name>` or `none`); stopword list; prompt language name;
   - `text`: the document‑text rule (which roles are concatenated, in which order, with the "skip if identical" rule) — the current D‑B6 becomes one instance of this;
   - `evaluation`: dev fraction, subsample rule and size, valid‑division rule, seen/unseen normalisation, bootstrap settings;
   - `llm`: provider, model, options, prompt versions.
2. Refactor every hard‑wired place to read from the project config: `doc_text.R`, `class_text.R`, `splits.R` (target rule, exclude codes), the stemmer and stopwords in the cosine methods, `klass_notes.R` (only when `classification.source = api`), the `{language}` placeholder in both prompts, and the seen/unseen flag. Grep the engine for `nace`, `_nb`, `_en`, `Bokmål`, `norwegian`, `company_activity`, `company_purpose`, `company_name` and list every remaining occurrence with a justification (allowed only inside `config/norway_nace.yml`, the Klass provider, and the tests' fixture).
3. `config/norway_nace.yml` — the full Norwegian project as a config. Run `M0a`, `M1_nb_maxcode`, `M1_stem_maxcode` and `M2a_full_maxcode` in full mode from this config and assert byte‑identical `eval_metrics.json` against the committed runs. This is the regression gate for the refactor.

Stop and report.

## Part B — Data‑intake tab and a second dataset

4. Rebuild the **Project & data** tab as an intake flow, on the engine: *new project* → choose file(s) (path or upload; CSV or parquet) → column mapping (id, text roles, label, split, language) with a live preview of ten rows → labelled yes/no → target rule → classification source (from data / file / Klass API / none) → language and stemmer → save as `config/<name>.yml`. Then *profile* (the task‑01 profiler, made generic: it must run on any mapped dataset) and *make splits* (respecting a provided split column, else the configured rule). Existing projects open from the selector as before.
5. **Second dataset.** Choose one that is public, non‑NACE, and shared in WP10 if possible (candidates, in order: an ISCO or COICOP survey‑answer set with labels; otherwise the synthetic BOTU set as a smoke test only). Record the choice and its provenance (URL, date, hash) in DECISIONS. Create its project config through the intake tab, not by hand.
6. Run the label‑free ladder (`M1` → stem → class‑text enrichment with the class prompt) and `M0b` on it through the GUI, in full mode, and render the report. The numbers are not the point; the point is that nothing in the flow assumes NACE, Norwegian, or the register's column names. List every place where you had to touch code to make it work — each is a genericity bug that was missed in Part A.
7. `classification.source = none` must also work: a project with texts and no schema loads, profiles, splits and runs the supervised methods, and the label‑free methods are greyed out with the reason shown.

Stop and report.

## Part C — Prompts, docs, parity

8. Both prompts take language from the project config; the class prompt gets a `v0.2` with the keyword floor removed ("as many as the code's title and notes support, at most 25; never repeat a term or pad to a number"). Do not re‑run the Norwegian enrichment (the committed v0.1 artefact stays the reference); run v0.2 on the second dataset only.
9. Update `README.md` (project concept, how to create a project, what is configurable), `CLAUDE.md` (the genericity rule: nothing dataset‑specific outside `config/`), and `docs/DECISIONS.md`.
10. Extend `test-gui-parity.R` with the second dataset (sample mode) and add a test that loads every `config/*.yml`, validates it against the schema, and builds document text and class text without error.

Stop and report with the status‑report structure.

## Acceptance criteria

- The grep in point 2 returns nothing dataset‑specific outside `config/`, the Klass provider and the fixture.
- All Norwegian runs reproduce byte‑identically from `config/norway_nace.yml`.
- A second dataset goes from file to report through the GUI without a code change (point 6's list is empty on the final commit).
- `classification.source = none` works.
- The intake tab writes a config that `validate_project()` accepts and that a script can run without the GUI.
