# Task 17 part F — choosing a project: report (25 December 2026)

Branch `task17-partF`, merged to `main`. Item 18 of `task_17_windows_fixes.md`. 0 real LLM calls, no promotions, no
re-referencing. Part D is not started.

## What was built / measured

**A project list on the Data screen.** It shows the projects in `config/`, with the file, whether the setup is locked,
and an **Open** button. The choice is remembered per project folder, in the user settings (not in the repository). At
start the app opens the remembered project, else `config/config.yml`, else it shows the list with no project open.

| Condition | What happens now | Checked by |
|---|---|---|
| 1. Tracked files never written | Opening `config/norway_nace.yml` makes a working copy, `config/norway_nace.local.yml` (ignored by git). All screens save there, Setup and Settings included. | Unit tests. In the real app the read-only files are byte-identical after opening, locking and switching. |
| 2. The existing `config/config.yml` | Open at first start, saved in place, never replaced or deleted. If it has the same project name as a tracked file, it counts as that project's working copy, so the project appears once. | Unit tests and the real app |
| 3. Switching and coming back | Each project keeps its own lock, runs, labels, provider and model. | Real app (lock, results, batches); unit tests (provider and model) |
| 4. Jobs stay with their project | A job notes its project when it is queued. Switching is allowed while a job runs or waits; the Data screen says what happens, and the job bar shows "(project X)" for a job of another project. | Real app, with one running and one queued job |
| 5. Missing data | The Data screen names each missing file and its folder, and reads the files once they are there. No screen crashes. | Real app; also by hand with the Norwegian project in a fresh clone, all screens |
| 6. Scripts with `--config` | Unchanged: scripts do not read the choice. `load_config()` was not changed. | Unit test, quick gate |
| 7. Gates and documents | See the key numbers. README, validation list, HANDOVER and DECISIONS are updated. | |

If a tracked file changes after the copy was made, the list says so and offers a fresh copy. The old copy stays under a
backup name. This is refused while a job of that project runs or waits.

**Three faults found and fixed on the way:**

- **A setup job could write into the wrong project.** The screen wrote the new split version into whichever project was
  open when the job ended. The job now writes it into its own project's file.
- **Settings could lose the stored model.** When no model list could be fetched (server off, no key), opening Settings
  wiped the stored model. It now stays.
- **My own first version was too strict.** It also treated project files *outside* `config/` as read-only, so an
  existing test left a stray `norway_nace.local.yml` in the real `config/`. Fixed, with a test. The stray file held no
  user data and was removed.

## Key numbers (sample size and split)

No quality figure was measured, so there is no sample or split to report. The gate reproduced the stored references.

| Check | Result |
|---|---|
| Quick gate, final code | 51 checks, 0 failed |
| Linux suite with the browser tests, final code | 63 files, 5,867 expectations, 0 failed, 0 errors, 0 skipped (11.9 min) |
| Windows suite, final code (run `51838338400`) | 63 files, 5,814 expectations, 26 failed, 5 errors, 5 skipped (19.8 min) |
| New tests on Windows | `test-projects.R` 98 expectations and `test-app-projects.R` 38, 0 failed, not skipped |
| Fixes undone on purpose | 6 of 6 make a test fail |
| LLM calls / promotions / lockbox counter | 0 / 0 / 3 |

The Windows failures are in the four files known from part C, which wait for part E+G: `test-jobs` 12, `test-resume` 10
and 5 errors, `test-reference-env` 2, `test-screens-e2e` 2. Part C had 27 failures and 5 errors there.

**Windows minutes:** 59.0 (`51828031775`, hung), 23.9 (`51835333157`), 24.3 (`51838338400`). A fourth run
(`51835343432`) was cancelled shortly after it started, because the code had changed.

`runs/lockbox_access.jsonl` has new lines from the quick gate only (scope `regression`). They do not raise the counter.

## Deviations and why

1. **Switching while a job runs is allowed.** The approved plan refused it. Condition 4 describes a job that stays with
   its project while the user switches, so I followed the condition.
2. **Switching reloads the page**, so that no screen keeps anything of the other project. Text not yet saved is lost;
   the help text says so.
3. **The app no longer opens `config/example.yml`** when there is no `config.yml`. It shows the list. Scripts still fall
   back to it.
4. **`scripts/17_suite.R` was changed**, outside item 18: it prints the end of the log of a test file that hangs, and
   keeps its summary after every file. The hung Windows run left no trace of where it stopped.
5. **One line for tests in `setup_apply_job()`** holds the job so that the test can switch during it. It does nothing
   outside the tests.
6. **The new tests cannot run on the old code**, which had no project list. Instead, single fixes were undone in a copy
   to show that a test fails.

## Open questions / decisions needed

1. **Start part D?** Not started, as instructed.
2. **Starting a new project from the screen does not work, and did not before.** The Data screen said "add a file to
   start one", but the validation refuses a project that has only a file. The text now points to the list; a new project
   is a file placed in `config/`. Should a "new project" button become a task of its own?
3. **For the user, on their own Windows machine:** open the app with the existing `config/config.yml` and check that it
   is shown as the current project with its lock. This was tested with a config of the same kind, not with that file.
   The checks of part B (report) and part C (still screens) on that machine are also still open.

## Anything that looked suspicious

- **The first Windows run hung.** Six test files that part F hardly touches each ran into the 15-minute limit, and the
  step was stopped after 45 minutes. The next two full runs did not hang. It was the only one of these runs that
  installed all packages in the same run instead of taking them from the cache; whether that is the cause is **not
  known**. If it returns, the suite now prints where each file stopped. To take along in part E+G.
- **The number of failures in `test-jobs` still varies** on Windows: 13 in part C, then 10 and 12 here, on different
  lines. This is the known question for part E+G.
- **The stray file was only noticed because `test-configs.R` counted more expectations than before.** The suite had
  passed. `git status` does not show it either, because `*.local.yml` is ignored.
