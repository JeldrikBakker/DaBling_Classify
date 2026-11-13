# Task 15 — Parity, validation, clean-up, handover

Read `CLAUDE.md`, `docs/design/bouwplan_v2.md` (§3 task 15, §6–7), and `docs/DECISIONS.md` in full — it is the source for the instruction book. This task has no new features. It makes the workbench ready for someone who was not in the building: tested end to end, cleaned of what the rebuild left behind, documented, and with a validation list for the reference machine and the colleague tests.

Branch per part; quick gate after anything that touches the engine; full gate (design path), ESCO and parity at the end. Token budget: 0. Start with a plan; wait for approval.

## Part A — End-to-end parity and the fixture

1. **Screen parity tests**: for each screen, the GUI path and the script path produce byte-identical artefacts (screen 1 intake + setup → sealed splits; screen 2 layers; screen 3 a batch and a label; screen 4 a design run; screen 5 report figures and exports). The existing `test-gui-parity.R` becomes the umbrella.
2. **Fixture improvements** (recorded as open since tasks 12–13): test texts that do not occur in train (so the fixture is no longer trivially separable), an unlabelled population (so `coding` and audit-from-population paths run), a class with no words, a text with no known words. Regenerate the fixture reference artefacts; the gates on real data are untouched.
3. **ESCO end to end**: from `esco_isco.yml` through all five screens by script, no code change; the same for `esco_none.yml` up to where it must stop, with the reason shown.

Stop and report. Quick gate.

## Part B — Clean-up

4. **Dead code**: `R/legacy/`, the legacy Benchmark/Enrichment modules behind the Legacy button, scripts superseded by the design path, unused helpers. Rule: remove only what no test, script, screen or export declaration reaches; list every removal with the reason; the gates decide.
5. **Executor split** (optional, from task 14b): one file per block family so `findGlobals` on composed rows is empty — only if it can be done without changing any gated computation (full gate decides); otherwise leave and record.
6. **Precompute**: any screen that takes more than 3 s to open on Norway reads stored views instead (the task-11 Classes-tab pattern); measure and list the opening times of all screens before and after.
7. **i18n**: NL and DE complete for every screen; mark DE "to be checked by a native speaker" in the file; a test that no key is missing in any language.
8. `CLAUDE.md` final: rules 1–9, gates, lockbox, branch rule, token rule, plus a short "how to add a method / a layer / a screen" section. `HANDOVER.md` rewritten for the current state.

Stop and report. Quick gate; full gate if anything in `R/` moved.

## Part C — Validation list and documentation

9. **`docs/validation_reference_machine.md`**: a checklist for the reference machine (Windows, R 4.5.3): clone, `renv::restore()`, the full gate within D-C1 tolerances, the Norwegian deliverable through the GUI from screen 1 to the report, `renv::restore()` from an export's lockfile, a Docker build of the ESCO export, PDF via Typst, Ollama as provider with the class-enrichment cache (0 calls) and one real call. Each item with the expected result and what to do if it differs.
10. **`docs/trunk_test.md`**: the protocol for the colleague tests: trunk test on screens 1–2 (cold, 5 seconds, four questions), the coder test on screen 3 with two coders (a real audit batch of 50 on Norway, blind, IAA reported), and the "write a design from the table" test on screen 4. With scoring sheets.
11. **README.md**: what the workbench is, the five screens in one paragraph each, how to start, the two example projects, the gates, where results and decisions live.
12. **Instruction book skeleton** (`docs/instruction_book/`): chapter outline with, under each chapter, the DECISIONS entries and results that belong there (by D-code and task), the findings marked "instruction-book material" since task 11, and the vocabulary map task/flow/run. No prose yet beyond one paragraph per chapter; the writing is a separate deliverable.
13. **Final report of the rebuild** (`docs/rebuild_report.md`): what was built per task, the gate history, the LLM totals, the results that moved during the rebuild (relatedness weights, compound splitting, prior adjustment, RAG), and the open items.

Stop and report with the status-report structure. Full gate (design path), ESCO, parity.

## Acceptance criteria

- Every screen has a GUI = script parity test; the fixture is no longer trivially separable and the tests still pass.
- Nothing dead remains that the gates do not reach; every removal listed.
- No screen takes more than 3 s to open on Norway.
- NL and DE complete; CLAUDE.md and HANDOVER.md describe the current state.
- The validation list, the trunk-test protocol, the README and the instruction-book skeleton exist and are linked from the README.
- Full gate, ESCO and parity green on the final commit.
