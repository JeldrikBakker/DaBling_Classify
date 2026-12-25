# Task 17: Fix what the first Windows test found

Read `CLAUDE.md`, `HANDOVER.md`, `docs/DECISIONS.md` (task 16) and `bevindingen_windows_24dec.md` (the findings list, in Dutch; numbers F1–F27 below refer to it).

On 24 December 2026 the app ran on Windows for the first time (commit `5c0cc33c`, R 4.5.3, project `esco_isco`). The engine works: a seven-row design ran in 12 s with 0 failed rows, and the export and research bundle were written. Installation, the report and several screens did not work properly. This task repairs those. It adds no methods and changes no results.

**Start with a plan** (files, order, risks to the gates, answers to the questions at the end) and wait for approval. One part per message; stop after each part.

## Boundaries

- **0 LLM calls. No promotions.** The lockbox counter stays at 3.
- **No result may change.** No re-referencing. If a gate check fails, stop and report.
- Each cause below is marked **confirmed** (read in the code or in a job log) or **hypothesis**. Verify a hypothesis before fixing it; if it is wrong, say so and report what you found.
- You work on Linux and cannot see Windows directly. Never report something as working on Windows unless it ran on Windows. "Fixed, not verified on Windows" is a valid status.
- Every fix gets a test that fails on `5c0cc33c` and passes afterwards, unless you explain why that is impossible.

## Part A: a fresh clone installs, and Windows gets tested

1. **`renv::restore()` fails and leaves an empty library (F2, blocking).** Confirmed: the lockfile spells `png` as `0.1.9`, the repository as `0.1-9`. `png` fails, `reticulate` fails with it, and renv then installs nothing. `scripts/setup_container.sh` line 40 already works around this on Linux. Fix the lockfile entry itself, check that a plain `renv::restore(prompt = FALSE)` works in an empty library, and then remove the workaround. Change no other package version and do not run `renv::snapshot()`.
2. **Windows in CI (proposal, needs approval).** Propose a GitHub Actions workflow on `windows-latest`, started by hand (`workflow_dispatch`), with R 4.5.3 and Quarto: restore, the offline suite, a design run on ESCO (its data is in git), and the report in all three formats. Upload the logs as artefacts. State the expected minutes per run and what that means for the plan's allowance on a private repository. No secrets in the workflow. If this is not approved, write `scripts/windows_check.ps1` with the same steps, for the user to run.
3. **Linux-only paths.** Confirmed:
   - `R/plugins.R` line 29 looks for `.venv/bin/python`; on Windows it is `.venv/Scripts/python.exe`. It then falls back to `Sys.which("python3")`, which finds the Microsoft Store alias in `WindowsApps`. That is a stub and causes the start-up warnings (F4). Recognise the stub and treat it as "no Python".
   - `R/report_design.R` lines 11 and 13 read `/proc/cpuinfo` and `/proc/meminfo`, so a Windows run warns and may lack its CPU and RAM (F24). `R/runs.R` already has a Windows branch for the CPU, but sets RAM to `NA`. Use one shared function that works on both.
   - Search `R/`, `scripts/` and `reports/` for further cases and list them. Include regular expressions built from a file path, such as `sub(paste0("^", root, "/"), ...)`: a Windows path contains backslashes.
4. **Windows start instructions (F1, F3).** README: clone, Rtools, restore, start, in PowerShell. Say that R must start in the project folder (`setwd()` does not activate renv) and that `duckdb` may build from source (23 minutes on the test machine). Check whether a Windows binary can be used instead.

## Part B: the report

5. **"Make report" never produces a report on Windows (F21).** Confirmed: all report jobs of that evening failed with `System command 'quarto.exe' failed`. Quarto is found, but its own message is lost because `render_design_report()` calls `quarto_render(quiet = TRUE)`.
   - First make the real error visible: write Quarto's full output to the job's log on failure, on every platform.
   - Then find the cause. Hypotheses, unordered: backslash paths in `execute_params`; the 8.3 temp path (`C:\Users\GEBRUI~1\...`); Quarto using another R or library than the app; a difference between Quarto 1.8 on Windows and 1.5.57 in the container.
   - One failing format must not discard the others: deliver what succeeded and name what failed.
6. **The format checkboxes jump back (F22).** Confirmed: `output$page` in `R/mod_results.R` depends on `designs()` and `lockbox()`, which depend on `job$state`. Starting a job rebuilds the page, and the checkboxes return to `selected = c("html","pdf","docx")`. Solve this through item 7, not with a separate patch.

## Part C: screens that hold still

7. **Selections and open dropdowns disappear (F5).** Confirmed: `job_poll()` runs every 700 ms and always raises `job$tick`, also when no job runs. `output$page` on Data and Setup reads `job$tick`, and so do the `built` (Classes) and `stored` (Texts) reactives, so whole screens are rebuilt more than once per second. Classes also re-reads its layers from disk each time. The header, stepper and status card are redrawn every 10 s, the job bar every second.
   - Rule: a page is built once per project, language or real change of its data. Whatever follows a job sits in small outputs of its own.
   - Raise a signal only when something changed (state, stage, new log lines). When idle, nothing is redrawn.
   - Unsaved input survives a job start, a job end and a refresh.
   - Do not break re-attach, queue, Resume or cancel (task 16).
   - Browser test: with no job running, the page node of every screen is the same DOM node after 15 s; an open select stays open; selected text stays selected; changed checkboxes keep their value after a job starts and ends.

## Part D: Enrich in a fresh clone

8. **"Apply layers" finishes but the screen stays empty (F12).** Confirmed: the layer manifests are in git, `content.parquet` is not. `layers_write_project()` (`R/layers.R` line 345) skips a layer when the hash equals the latest manifest, without checking that the content exists. `layer_load_stored()` then returns `NULL`, so the screen says "No stored layers yet".
   - Fix: if the hash matches and content files are missing, write them into the existing version folder. No new version; the manifest and the seen flag stay unchanged. If the hash differs, keep today's behaviour.
   - Before any content exists, the screen must say that layers are registered but their content has not been built here, and name the button.
   - **Scope.** Design rows are not affected: `design_ctx_dev()` builds the layers itself. Functions that do read stored content are: list the callers of `layers_load_project()` and `layer_load_stored()` (among them `label_store.R`, `llm_rater.R`, `preprocess.R`, `rounds.R`) and check that none silently continues with missing content.
   - Test: the fixture with manifests but without content files; after Apply layers the content is back, the hashes and seen flags are identical, and `git status` is clean.
9. **`prep/manifest.json` shows up as untracked after a run (F23).** Decide whether it is tracked or ignored, and say why.

10. **Class enrichment with an LLM cannot be started from the app (F27).** Confirmed: `R/mod_classes.R` contains no LLM call, and Apply layers only stores texts that already exist. New texts come from `scripts/13a_class_enrich_v03.R` or `scripts/03_class_enrich.R`. The mockup says under Apply layers that LLM layers run in the background with progress.
    - Build it on the Enrich screen with the existing functions `class_enrich_v3_plan()`, `_estimate()` and `_run()`: choose provider and prompt, show codes, cached answers, fresh calls, tokens and cost, then ask for confirmation with a hard maximum number of calls.
    - Add what the script lacks: a trial on a few codes (10 by default) before the full run. The script refuses to start when the estimate exceeds `--max-calls`, so today only a full run is possible.
    - One background job, resumable from the cache. The external-provider policy stays as it is. The result is a new, unseen layer version; nothing existing is overwritten.
    - `scripts/03_class_enrich.R` writes to `paths.class_enrich`, also with `--limit`. On Norway, `--limit 10` would replace the committed 623-code file with 10 rows. Make it refuse to overwrite an existing file without an explicit flag.
    - Build and test with a mock transport: 0 real calls.

## Part E: readability

11. **Failed jobs are easy to miss (F13, F25).** Several report jobs failed and the user concluded that nothing had happened. A failed job needs a clear, lasting message with the reason and the place of the log; a finished job needs a visible confirmation near the button, with a link to the output where there is one.
12. **Primary buttons do not look like buttons (F8).** Confirmed: `.wb-screen .primary.action-button` in `workbench.css` sets a colour but no padding or radius; `.wb-nav .primary` does. Make them match.
13. **Class table without titles (F6).** For ESCO the 2-digit classes have no title in the source, and "— (24 codes)" is the built-in fallback. Show a few titles of the underlying codes as well. Nothing ISCO-specific in the code.
14. **Setup (F10, F11).** Put "min. per class" and "sample size" on one line each, fields aligned. Show the locked state on the Setup tab itself.
15. **Chart legends cover the lines (F16).** Confirmed: `legend()` inside the plot in `R/results.R` lines 275 and 285. Place the legend outside the plot area, also in the report.
16. **Design screen.**
    - Progress (F14): a row jumps from empty to full. The mockup fills it gradually. Show the running row clearly and, only where a real or measured estimate exists, a gradual fill. Do not invent progress.
    - ETA (added by the reviewer, 25 December): it assumes that every row takes equally long. On the Norwegian run it showed 14 s for `logreg`, which took 1,853 s. Show no ETA when there is no basis for one. It is computed in two places: `design_run()` (`R/design_run.R`) and `job_status()` (`R/jobs.R`).
    - Time estimate (F15): it says "10,000 dev records" while the project has 233. Use the smaller of the requested and the available number.
    - Name (F20): the user ran under the default `my_design` without noticing. Make the name field stand out before Run.
17. **Texts (F9, F18).** With 0% duplicates, do not name an example that "occurs 1 times". Next to the routing error, show how many records it is based on. Next to the paired difference, one sentence on how to read it (A minus B; positive means A is better; the interval matters).

All new or changed strings in en, nl and de.

## Part F: choosing a project

18. **There is no way to choose a project (F1).** The app reads `config/config.yml`, which is not in git, and otherwise `config/example.yml`. The validation list says "load `config/norway_nace.yml`", which no screen offers. Propose the smallest solution in your plan. Suggested: a list on the Data screen of the project files in `config/`, with the choice remembered locally. The app writes to the active config (Setup locks it, for example), so say how the tracked project files stay unchanged. Correct the validation list.

## Part E+G: the rest of the Windows test suite (added by the reviewer, 25 December)

- `test-jobs` and `test-resume`: find the **cause** of the varying number of failures. Do not just raise timeouts or skip tests.
- `test-reference-env` (R reports no BLAS / LAPACK path on Windows) and `test-screens-e2e` (the temporary project copy is not deleted).

## Part G: one result to explain

19. **`tf-idf` and `BM25` give identical top-1 (0.150), top-10 (0.279) and intervals on ESCO (F17)**, while macro-F1 differs (0.175 and 0.171). Compare the two rows record by record on dev and explain it. Change nothing; if it is a bug, report it and stop.

## Gates

- Parts A, B, C, E, F: quick gate + offline suite + browser test.
- Part D touches the layer code: its own branch, with the full gate, ESCO parity and `test-gui-parity.R`.
- Last part: full gate + ESCO parity + `test-gui-parity.R` + browser test, and the Windows run if approved.

Update `docs/DECISIONS.md`, `docs/validation_reference_machine.md` (with the Windows results of 24 December) and `HANDOVER.md`.

## Done when

- A fresh clone on Windows installs with one `renv::restore()` and starts by following the README.
- "Make report" gives HTML, PDF and Word on Windows, or states exactly which format failed and why.
- No screen is redrawn while nothing happens, and no input is lost when a job starts or ends.
- Class enrichment can be tried on a few codes and then run in full from the Enrich screen, with an estimate, a confirmation and a maximum (tested with a mock transport).
- "Apply layers" fills the Classes screen in a fresh clone, with unchanged hashes and seen flags.
- All gates are green without re-referencing, with 0 LLM calls and the lockbox counter at 3.

## Questions to answer in the plan

1. Is the Windows workflow acceptable in minutes, or should it be the PowerShell script?
2. How should the project choice work, and where is the choice stored?
3. In which order do you build? My preference: A, B, C, D, then the rest.
4. Which items do you expect to be unable to verify without Windows?
