# Instruction book — outline

_Task 15 part C, item 12. The skeleton of the instruction book: the chapters, one paragraph per chapter on what it is for,
and under each chapter the sources it is written from — DECISIONS entries by D-code and by task section, results notes,
and the findings marked "instruction-book material" since task 11. The prose is a separate deliverable. References are to
`docs/DECISIONS.md` (by D-code, or by the heading "Task NN part X"), `docs/results_task*.md`, `docs/design/` and
`docs/instruction_book_notes.md`. The vocabulary map is in [vocabulary.md](vocabulary.md); the findings are collected
in [findings.md](findings.md)._

---

## 1. What the workbench is, and what it is not

For the reader who has to decide whether to use it. The workbench standardises the process of text-to-code
classification (the same splits, unit of work, metrics, calibration, routing, reports and gates for every method); it
is not a classifier that solves every classification, and not a production coder (the production export hands one
measured pipeline over). The chapter introduces the five screens, the two example projects, the roles (analyst,
coder, methodologist, reviewer) and the rule that every GUI action has a script.

- Sources: `README.md`; `docs/design/bouwplan_v2.md` §1–3; DECISIONS D-B19 (thin shell over the engine), D-B21 (one
  benchmark core), D-B26 (a project is a config); Task 09 part A (shell, job manager); Task 15 part A (GUI = script
  parity).

## 2. Concepts and vocabulary

The words the rest of the book uses, each with its definition and the screen where it appears: project, unit (the
unique text with a weight and a label distribution), split versions (sealed), train core / dev / test, evaluation
subsample, layer, seen flag, batch purpose, inclusion probability, design, row, step, block, promotion, lockbox,
information policy, round. The map to OpenML's dataset / task / flow / run makes results readable outside the tool.

- Sources: [vocabulary.md](vocabulary.md); `docs/design/vergelijking_openml_automl.md` §1 (concept map) and §5
  (instruction-book items); CLAUDE.md v2 rules 2–6; DECISIONS D-D1–D-D6 (task 10 part B: the unit of work); the
  lockbox entries ("Lockbox rule — the regression loophole closed"; Task 14b part B: what is counted).

## 3. A project: data, columns and classification (screen 1)

How to bring a register in: the file formats and out-of-core intake, column roles, the document text, the
classification source (data, file, API, none), the health check and what each flag means, the Setup fixes and why
they create a new sealed split version, and why Next locks. Includes what must stay out of the project (identifying
fields under the research policy, secrets).

- Sources: DECISIONS D-B26, D-B27, D-B6 (document text), D-B1 (no deduplication), D-B7 (the "unknown" class `00`
  excluded), D-B10 (Klass, versioned), D-D1 (blank texts), D-C3 (Unicode-safe text key), D-C4 (locale independence),
  D-C5 (the harness reads, never writes, canonical data); Task 10 parts A–D (intake, unit table, classification block,
  health check and Setup); Task 15 part A (fixture v2), part A2 (the unlabelled population file);
  `docs/01_data_profile_summary.md`; `docs/design/spec_scherm1_data.md`.

## 4. Measuring honestly: splits, dev, weights and metrics

The evaluation design as a user must understand it: the official test split is sacred, dev is carved from train,
everything learned comes from train, tuning happens on dev, the evaluation uses the natural class distribution and
the weights of the unit table, and every figure has an interval and a named population. The chapter explains top-1,
top-k, macro-F1, coverage at a target accuracy, calibration, and the paired bootstrap.

- Sources: DECISIONS Task 02 parts A–B ("Evaluation harness"), D-B4 (macro-F1), D-B5 (evaluation subsample), D-B8
  (tuning on dev), D-A1 (seconds per 1,000 documents), D-D2 (two levels: units and records), D-D4 (uncertainty), D-C2
  (rounded scores, the tie-break), D-C6 (the majority HARD CHECK); `docs/instruction_book_notes.md` (name the
  denominator: 39,957 vs 44,080; test-suite totals count warnings); CLAUDE.md "No leakage".

## 5. Describing the classes: layers (screen 2, Classes)

What a class description is made of and how each layer earns its place: titles, official notes (includes as positive
text, excludes only as negative evidence), LLM keywords and typical descriptions (class-agnostic prompts), data terms
and embeddings (derived from train labels, so supervised), human additions, synthetic examples, the neighbour map.
Provenance, version, cost record, inspection and the seen lock; overlap control and graded weights; why max over codes.

- Sources: DECISIONS D-B2, D-B9 (max over codes), D-B12 (granularity, includes/excludes split), D-B13 (M2a: the class
  side enriched, no LLM per record), D-B28 (the generic class prompt); Task 11 parts A–D (layer framework, new
  layers, overlap control, graded weights); Task 13 part 0 / 0b / 0c (non-classes, ESCO layers v0.3, the neighbour
  map); `docs/results_task05.md`, `docs/results_task11.md`; findings F1 (negative evidence hurts), F9 (the ladder is an
  ablation).

## 6. Preparing the texts (screen 2, Texts)

Cleaning and enriching the record texts: lower-casing, stemming, compound splitting, text enrichment by an LLM, and the
cost-benefit question — what a per-record LLM call costs against what it adds at a given text length.

- Sources: DECISIONS D-B3 (prompt language), D-B14 / D-B14b (enrichment on the subsample; representativeness),
  D-B15 / D-B15b / D-B15c (text representations; supervised models on raw text; text-side enrichment does not earn its
  cost at this text length); Task 11 part D (Texts tab, compounds, text layers); `docs/results_task06.md`.

## 7. Labels (screen 3)

Why a label has a purpose and what each purpose allows: audit (blind probability sample of the auto-coded part, the
only source of a quality figure), train, coding (the routed records; reference set and train pool), gold,
synthetic-review. Sampling designs and inclusion probabilities; the coding card and label provenance; agreement
between coders and the LLM as extra rater; rounds, the audit estimate and its interval, the check of the previous
round's threshold; out-of-fold scores for targeted train batches; the unlabelled population path.

- Sources: CLAUDE.md v2 rule 3; DECISIONS Task 12 parts A–D, "After task 12 — reviewer decisions"; Task 13 part 0
  (coverage check of the audit interval); Task 15 part A2 (population: first-phase audit, coding batches, audit labels
  to the reference set only); `scripts/12a_crossfit.R`; finding F3 (the audit interval is slightly right-skewed);
  `docs/design/spec_scherm3_labelen.md`; `docs/trunk_test.md` §2 (the coder test).

## 8. Methods and designs (screen 4)

The output contract and the method registry; the baselines and what each family is good for (majority, tf-idf
logistic regression, fastText, kNN, BM25, register lookup, the label-free cosine ladder); the design grammar
(parallel members, combiners, cascades with thresholds, shortlists, post steps); fit routing (train core / dev /
out-of-fold, decided by the code); automatic search on dev; user-added methods and their declarations; deterministic
fits (fastText with one thread in design runs) and model files not kept by default.

- Sources: DECISIONS D-B16 (fastText), D-B17 (learning curve), D-B12(2) (two-stage design, later built as shortlists);
  Task 13 parts A, B, B2, D1–D4 (grammar, blocks, fit routing, running designs, search, plugins, the Design tab); Task 14b
  part A (declarations, v2 rule 8); Task 15 part B (the executor split per block family); CLAUDE.md v2 rule 9;
  `docs/results_task03.md`, `docs/results_task07.md`, `docs/results_task13.md`; findings F4 (a register lookup is memory,
  not a method), F5 (a stack follows its strongest member), F6 (an LLM as chooser on a good shortlist).

## 9. LLMs in the workbench

When an LLM step is worth its cost and how the workbench keeps it honest: the provider layer (local Ollama, an
OpenAI-compatible provider only where the project allows external calls, with a reason), temperature 0, thinking off,
JSON schemas, the cache and free reruns, the token rule (permission and an estimate before any call), fingerprints per
call, RAG and the rule that a text is never its own example, contamination (a model may have seen public data).

- Sources: DECISIONS "LLM provider and cache" (task 01), "Concurrency and num_ctx", D-B18 (model identity per run),
  "External-LLM policy per project", "OpenAI connectivity test", Task 09 part C (provider layer, Settings), Task 13
  parts C1–C3d and "Task 13 part C — closing finding for the report"; `prompts/`; finding F6 (RAG's role is the
  label-free route), F8 (the contamination parallel); `docs/rebuild_report.md` (LLM totals).

## 10. Results, promotion and reports (screen 5)

Reading the table (dev figures with intervals, cost per record, the information policy on every row); promoting rows
to the locked test set and what each use costs (the counter, why every measurement on test makes the final figure a
little optimistic); routing and the share that goes to a person; aggregate shares and why a correction must not be
validated on its own sample; the design report; the research bundle; the OpenML-style export; the production export
and its validation in a clean session.

- Sources: DECISIONS Task 14 parts 0, A, B, C, "Task 14 closed"; Task 14b parts A–B; D-B24 (precomputed views);
  `docs/openml_export.md`; findings F2 (the 0.0011 case), F7 (benchmark overfitting vs the lockbox);
  `docs/design/spec_scherm4_5_ontwerpen_resultaten.md`.

## 11. Reproducibility, gates and handing over

What makes a result reproducible and how the workbench checks it: run folders (config, seed, commit, session, hardware,
timings, tokens), sealed splits, the quick and full regression gates with their tolerances, re-referencing only with a
documented cause, the GUI = script parity test, locale and platform independence, renv, the production export's
lockfile and Dockerfile, and the validation on the reference machine.

- Sources: DECISIONS D-C1–D-C6 (task 08b and the environment move), D-B21–D-B23 (shared core, one load order, one
  background job), "Task 08b closing" (M3 reference with one thread; run-to-run variation of multithreaded fastText),
  Task 15 parts A and B; `docs/validation_reference_machine.md`; `docs/rebuild_report.md` (gate history).

## 12. Working with the workbench day to day

The practical chapter: one background job at a time and how to cancel it, the interface language, Settings, adding a
method, a layer or a screen (the CLAUDE.md how-to), what to do when a gate fails, where to find a decision, and the
colleague tests as a way to check a changed screen.

- Sources: CLAUDE.md "How to add a method, a layer or a screen"; DECISIONS D-B23, Task 09 parts A–B (jobs, i18n),
  Task 15 part B (i18n complete, opening times); `docs/trunk_test.md`; `HANDOVER.md`.

---

## Appendices

- A. [Vocabulary](vocabulary.md): the terms of chapter 2 and the map task / flow / run.
- B. [Findings](findings.md): the findings marked for the instruction book, with their source.
- C. The results of the two example projects (Norway, ESCO): from `docs/results_task*.md` and the design reports.
- D. The validation list and the colleague-test protocol: `docs/validation_reference_machine.md`, `docs/trunk_test.md`.
