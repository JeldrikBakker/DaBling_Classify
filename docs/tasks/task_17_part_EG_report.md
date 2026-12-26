# Task 17 part E+G — background jobs on Windows, readability, tf-idf and BM25: report (26 December 2026)

Branch `task17-partEG`, merged to `main`. The last part of task 17. 0 real LLM calls, no promotions, no re-referencing. Part H is
a plan only and nothing else was started.

## What was built / measured

### Background jobs on Windows (condition 4 and 5)

**Closing the app does not stop or lose a job.** Tried on GitHub's Windows runner with a real cmd window: the app ends by itself, Ctrl+C,
and the window is closed. In all three cases the job ran all its steps and was recorded as finished.

**But a job could hang for ever, for another reason.** At the start of every R process, `renv` makes a lock and removes it again.
On Windows removing it can fail when several R processes start together. Every later start then waits without end. The app would
show such a job as running while nothing happens. On the runner this happened in 11 of 37 rounds of three simultaneous starts, and
never in 40 starts one at a time. Fixed: on Windows this part of `renv` (the "sandbox") is switched off in `.Rprofile`. After
the fix: 0 of 495 rounds. This also explains the suite that hung during part F.

**The varying test failures had these causes:**

| Cause | Fix |
|---|---|
| The test's kill switch used a signal that does not exist on Windows, so nothing was killed. All failures of `test-resume` came from this. | It uses a signal that works there. |
| Very short jobs were done before the app had noted that they were running. | The note is written before the job starts; a job that ends between two looks is still picked up. |
| One test checked its condition twice, the second time after the job had ended. | Test corrected. |
| One test waited for output that the job's supervisor still held open. The job itself went on. | The test reads from a file. |
| R names no BLAS and LAPACK on Windows (`test-reference-env`). | The files of the R installation are recorded. |
| A read-only file stayed behind in the copied project (`test-screens-e2e`). | It is removed too. |

No time limit was raised and none of these tests is skipped: all of them work on Windows now. The five skips on the runner are elsewhere: four need the
Norwegian data, which is not in git, and one is about switching to UTF-8, which R on Windows does not need.

### Readability (items 11 to 17)

| Item | Now |
|---|---|
| 11 Failed and finished jobs | A message under the button that started the job: time, reason and place of the log, or a link to the file made. It stays when another job runs and after a restart, until that button is used again. |
| 12 Primary buttons | Same padding and corners as in the navigation bar. |
| 13 Classes without a title | Titles of the three largest codes in the class, and the number of codes. |
| 14 Setup | One field per line, aligned. "locked" stands on the Setup tab itself. |
| 15 Legends | Below the plot, on the screen and in the report. |
| 16 Design | The running row has a border. It fills only when the same row was timed before, at that pace. No time left is shown when a row to come was never timed. The estimate uses the records the project has (233, not 10,000). The name field stands in a frame right above Run. |
| 17 Texts | Without duplicates no example is named. The routing error names its number of records. A sentence says how to read a paired difference. |

All new texts are in English, Dutch and German. **Also found and fixed:** a computed paired difference disappeared when any job ended.

### Item 19: tf-idf equals BM25 on ESCO

**This is correct, not a bug. Nothing was changed.** Both methods look for words of the text in the titles of the 43 classes.

- 111 of the 233 dev records share no word with any class title. Neither method gives an answer, and both count as wrong.
- For the other 122 both find exactly the same classes, never more than 5. Only the order can differ, so top-5 (51 hits) and top-10
  (65 hits) have to be equal.
- Top-1 differs in 6 records. Only two of these are a hit: "air traffic controller" is right in BM25 only, "building exterior cleaner"
  in tf-idf only. Both end at 35 hits, by coincidence.
- Those two hits are in different classes, so macro-F1 does differ (0.175 and 0.171).

`stemming -> tf-idf(max over codes)` uses the titles of the codes below each class and reaches 0.433.

### Commands and part H

- The commands in the README and the part D report now work in cmd. The safe pull and the removal of a trial folder were run in cmd on the Windows
  runner, with a changed file: the plain pull refused, the described steps worked.
- `docs/tasks/task_17_part_H_llm_places_plan.md` is the plan for the other LLM places. **It corrects the part D report:** a promotion and a
  population refuse rows with an LLM step, so those are not places where such a row runs again.

## Key numbers (sample size and split)

Item 19: ESCO dev, 233 records. The other rows are checks, not quality figures.

| Check | Result |
|---|---|
| Full gate, Norway | 177 checks, 0 failed; 10 comparisons with a reference from another platform are reported, not judged, as before |
| Quick gate, fresh clone | 51 checks, 0 failed |
| ESCO parity, 5 methods, accuracy on the full test set | 0.0918 / 0.3509 / 0.3887 / 0.4224 / 0.6100, as stored |
| Linux suite with browser tests and GUI parity, fresh clone | 67 files, 6,360 expectations, 0 failed, 0 errors, 0 skipped |
| Windows suite (run `51909986343`) | **67 files, 6,349 expectations, 0 failed, 0 errors**, 5 skipped |
| Windows suite of part D, for comparison | 66 files, 6,085 expectations, 28 failed, 5 errors, 5 skipped |
| Fixes undone on purpose | 11 of 11 make a test fail |
| Real LLM calls / promotions / lockbox counter | 0 / 0 / 3 |

The full gate, the Linux suite and ESCO parity ran before the `.Rprofile` fix, which does nothing on Linux. The quick gate, GUI parity and the tests of
jobs and platform ran again on the final code: 0 failed. After the Windows run only a comment in `.Rprofile` and the temporary
measuring step changed.

`runs/lockbox_access.jsonl` has new lines from the full gate only (scope `regression`). They do not raise the counter.

**Windows minutes:** 160 in ten runs, most of them short experiments; the full closing run took 39.5, of which 9.5 for an empty library. Billed 0.

## Deviations and why

1. **`.Rprofile` changed.** Not in the list of items, but condition 4 asks to fix a job that can stop. Side effect: on Windows, packages
   that someone installed in R's own library are visible to the project too. The project's own library still comes first.
2. **The time left disappears more often** than before. The old figure was an average over unlike steps.
3. **A failure in the bar at the top** shows the first line of the reason. The full text stands under the button.
4. **The exact time left inside a row** is not shown: only an earlier run of the same row is known, not the progress inside it.

## Open questions / decisions needed

1. **Part H:** may it be built? The plan ends with three questions.
2. **Everything on the user's own machine** in the list below.

## Anything that looked suspicious

- **A small defect in `R/rag.R`, line 141, not repaired.** The answer as text and the error message stand behind a comment sign, so they have not
  been stored for RAG calls since task 13. No result uses them. Proposed for part H.
- **Two whole Windows suites hung before the cause was known** (parts F and E+G). In part F this was reported as unexplained; it was the lock above.

## Still open for task 17

**Never checked on the user's own machine**

- `renv::restore()` on a fresh clone, without the workarounds of 24 December (part A).
- The report in HTML, PDF and Word, with the short folder name `GEBRUI~1` (part B).
- Screens that hold still: text selection and open lists (part C).
- The project list with the existing `config/config.yml` (part F).
- Apply layers in a fresh clone, and the trial of 10 Norwegian codes with `qwen3:14b` (part D).
- All of part E+G: a job that goes on after the cmd window closes, Resume, the messages under the buttons, the legends.

**Never tested on Windows with real use** (the tests on the runner use small examples)

- Making a batch and coding, the automatic search, a promotion, the Norwegian project from start to report.
- Anything with a real model through Ollama.

**The validation list** (`docs/validation_reference_machine.md`), no result yet

- The offline suite, the quick and full gate, ESCO parity, and R 4.5.3 against 4.6.1.
- Restoring from an export, the Docker build, Ollama with the stored answers.
- Background jobs during sleep, and the app as a Windows service.

**Not built**

- Part H, and the "New project" button (backlog).
- Norway's `embeddings` v2 and ESCO's `llm_excluded` v2 stay without content, as decided.

**Housekeeping:** the branches `task17-partA`, `B`, `C`, `D`, `F` and `EG` are still on GitHub; this session may not delete them.
