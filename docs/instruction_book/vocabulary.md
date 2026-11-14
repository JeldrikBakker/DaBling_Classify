# Vocabulary (instruction book, appendix A)

_The terms the instruction book uses, with the place in the workbench where each one lives. Definitions follow
`docs/DECISIONS.md`; where a term has a decision, its code or task section is given._

## The map to OpenML: dataset, task, flow, run

OpenML describes an experiment in four objects; the workbench has a counterpart for each under its own name
(`docs/design/vergelijking_openml_automl.md` §1). The OpenML terms are used as a second name in the documentation ("a
design row is what OpenML calls a *flow*"); the OpenML-style export (`docs/openml_export.md`) writes them out.

| OpenML | Meaning in OpenML | Workbench | Where |
|---|---|---|---|
| dataset | the data with metadata | a **project** and its data files; in addition the unit table (unique texts with weights) | screen 1; `config/<project>.yml`; `data/processed/<project>/units/` |
| task | dataset + target + evaluation procedure (splits) + measure | the project + its **sealed split version** + the evaluation rules (target level, excluded classes, weighting, measures) | screen 1 (Setup); `splits/<project>/v<n>/manifest.json` (its content hash *is* the task definition) |
| flow | the pipeline definition (algorithm + hyperparameters), machine-readable | a **design row** (the grammar is the flow language) + the versions of the layers and blocks it uses | screen 4; `experiments/<project>/<design>_v<n>.yml` |
| run | a flow applied to a task, with stored predictions and evaluations | a **run folder**: config, seed, versions, predictions in the output contract, metrics, hardware, timings, cost | `runs/<id>/`, `runs/design/<project>/<design>/<id>/rowNN/` |
| study / benchmarking suite | a fixed, shared set of tasks with results | a **preset** or a saved design over one or more projects | screen 4 presets; `experiments/*.yml`; the multi-project block of screen 5 |

## Terms

| Term | Meaning | Where / decision |
|---|---|---|
| **project** | one register with its configuration: files, column roles, text variants, classification, labels, policies | `config/<name>.yml`; D-B26 |
| **document text** | the text a method reads, built from the text roles by the project's rule | D-B6; `proj_doc_text()` |
| **unit** | a unique text (raw text-role tuple) with its weight (number of records) and label distribution; the unit of work | v2 rule 2; D-D1–D-D6 |
| **text key** | the normalised primary text; equal keys = the "same text" for seen/unseen and duplicates | D-C3 |
| **seen / unseen** | whether a test (or dev) text occurs in train; every result is reported for both | D-B1 (Task 02) |
| **split version** | a sealed set of train / dev / test / evaluation-subsample ids with content hashes; a Setup fix makes a new version | Task 10 part D; D-C5 |
| **train core** | the train split without dev: what learning steps are fitted on | Task 13 part A |
| **dev** | the part of train for tuning, thresholds, calibration, combiners and exploration | CLAUDE.md "No leakage" |
| **locked test set** | the official test split; read only for promoted rows (and gates); each use counted | v2 rule 5 |
| **evaluation subsample** | a weighted subsample of the valid test classes used for headline figures | D-B5 |
| **valid classes** | the classes that are evaluated (e.g. Norway without `00`); "dev records" and "dev records of valid classes" are two numbers | D-B7; instruction_book_notes |
| **lockbox** | the log of every read of a test set (`runs/lockbox_access.jsonl`) and the counter "Test set used: n×" | Lockbox rule; Task 14b part B |
| **promotion** | measuring a row on the locked test set, with a reason; counted | Task 14 part A |
| **regression run** | a gate run of a method with a reference in `tests/reference`; logged, not counted | D-C1; Lockbox rule |
| **layer** | one kind of class description (titles, notes, LLM keywords, …) with source, version, cost record, inspection and seen flag | v2 rule 4; Task 11 part A |
| **seen flag / seen lock** | a layer version must be inspected and marked seen before any run may use it | Task 11 part A |
| **negative evidence** | text that says what a class is *not* (excludes); never used as positive text | v2 rule 4 |
| **neighbour map** | per class the classes it is easily confused with (codes only); used by the tie-breaker | Task 13 part 0b |
| **batch purpose** | audit, train, coding, gold, synthetic-review: fixes how a batch is drawn and what its labels may be used for | v2 rule 3; Task 12 part A |
| **inclusion probability** | the chance a unit had to enter a probability-sampled batch; stored, used as a weight | Task 12 part A |
| **audit estimate** | the quality of the auto-coded part, estimated from a blind audit batch (Hájek ratio with its interval) | Task 12 part D |
| **round** | one iteration: the run, its audit, the threshold chosen, the check of the previous threshold | Task 12 part D |
| **reference set** | validated labels of non-test units, used for lookup and RAG examples | Task 12 part C |
| **train pool** | the labels a model may be trained on (never audit labels, unless explicitly re-used with a warning) | Task 12 part B; Task 15 part A2 |
| **population (unlabelled)** | a file of records to code without labels; scored by a promoted row; audit from its auto part, coding from its routed part | Task 15 part A2 |
| **design** | a saved, versioned set of rows with objective, policy and constraints | Task 13 part D1 |
| **row** | one pipeline in the grammar, e.g. `logreg + fastText -> stack` | Task 13 part A |
| **block** | a building block of the grammar (a method, a representation, a combiner, a post step) with its declarations | Task 13 part A; v2 rule 8 |
| **cascade** | a row step that takes only the records the previous step is unsure about (`(< t)`, `(not found)`) | Task 13 part B |
| **shortlist** | a step that re-ranks only the previous step's top k (`(top k)`) | Task 13 part B |
| **combiner** | a step that combines parallel members (vote, rrf, stack, rerank, ensemble_select) | Task 13 part B; Task 15 part B |
| **information policy** | research (no identifying fields; results are method claims) or production (everything available at coding time) | v2 rule 6 |
| **coverage@95** | the share of records that can be auto-coded at ≥ 95 % accuracy with a calibration fitted on other records | Task 13 part B; Task 14 part B |
| **routing** | the split into auto-coded and manual records at a threshold on the calibrated score | Task 14 part B |
| **output contract** | `(doc_id, code, score, rank)` — what every method returns | CLAUDE.md "Uniform output contract" |
| **declaration** | the engine files and packages a block needs; the production export is built from them | v2 rule 8; Task 14b part A |
| **production export** | one promoted pipeline as a package: `predict_new()`, artefacts, thresholds, lockfile, Dockerfile | Task 14b |
| **quick gate / full gate** | the regression checks of the Norwegian methods against `tests/reference` (48 / 166 checks) | D-C1; CLAUDE.md |
| **parity (GUI = script)** | the same action through the GUI and the script gives byte-identical artefacts after the documented volatile fields | Task 15 part A |
| **fingerprint** | the provider's identity of the model that answered a call, stored per call | CLAUDE.md "LLM discipline" |
