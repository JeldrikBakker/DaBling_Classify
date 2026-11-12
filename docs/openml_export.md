# OpenML-style run export (task 14 part C)

One JSON file per design row and measurement: dev, or — only for a promoted row — the locked test set. Schema:
`docs/openml_export_schema.json` (JSON Schema draft-07; validated on every export by `json_schema_check()`, which covers
the subset the schema uses). Made by `openml_export_row()` (`R/export.R`); from screen 5 with **Export runs**; inside the
research bundle under `openml/`.

OpenML terms are second names only (bouwplan §7): the interface says project, design row and run.

| OpenML | Workbench | In the file |
|---|---|---|
| task | project + sealed splits + evaluation rules | `task`: task type, project, evidence weight, target column, classes, splits version and manifest sha256, evaluation split, procedure, weighting, excluded classes, measures |
| flow | the design row + the versions of its building blocks | `flow`: canonical row text, the row as written, the registered method it resolves to (or null for a composed row), the saved design (name, version, sha256), every building block with its declared files and packages (with installed versions), layer versions, engine commit, information policy, objective |
| run | the predictions in the output contract + evaluations + versions | `run`: run id, time, split, the predictions file (contract `doc_id, code, score, rank`, sha256, records), evaluations (top-1, top-10, macro-F1, coverage@95 with their intervals and how they were computed), setup (seed, fastText threads), versions (R, packages), hardware, and for test the lockbox record (scope `promotion`, reason, date) |

**Uploading later is one step:** create the OpenML task from `task` (a holdout task on a dataset built from the project's
records; the evaluation procedure is fixed by the sealed splits), register the flow from `flow` (its name is the canonical row
text; the components are `flow.blocks` with their package versions), and upload the run with the predictions file as the
run's prediction file and `run.evaluations` as the measured evaluations. Not done now (bouwplan §7: publishing on OpenML is
not a goal); nothing in the export depends on OpenML.

What the export never contains: texts, the test set itself (test predictions are on the evaluation subsample's record ids
only), secrets, LLM caches.
