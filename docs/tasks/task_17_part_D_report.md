# Task 17 part D — layers, class enrichment from the app, the LLM rater: report (25 December 2026)

Branch `task17-partD`, merged to `main`. Items 8, 9 and 10 of `task_17_windows_fixes.md` and the LLM rater fix. 0 real
LLM calls, no promotions, no re-referencing. Part E+G is not started.

## What was built / measured

**Item 8: layers without content.** The contents of the layers are not in git, only their records. Apply layers now writes
missing content back under the same version, and the "seen" mark stays. The Enrich screen names the layers without
content. Code that needs such a layer stops with its name instead of silently going on without it. Tried on copies of the
real projects: Norway 11 layers back (64 s), ESCO 5 (3 s), no tracked file changed.

**Item 9: Norway's `prep/manifest.json`** is no longer tracked. A fresh clone without it passes the quick gate. The
commands for a safe pull are below.

**Item 10: enriching the classes with an LLM, on the Enrich screen.**

| Step | What happens |
|---|---|
| Choice | Provider and model start from Settings; prompt v0.3 or v0.4. |
| Estimate | Codes, answers already stored, new calls, tokens and cost. No calls. No known price: "cost unknown". |
| Trial | 10 codes spread over the classes, always the same ones. The texts are shown next to the titles. Never makes a layer. |
| Full run | Asks for confirmation and a maximum number of new calls. It does not start when the estimate is higher, and stops at the maximum. |
| Result | A new file and new layer versions, not yet seen. Nothing existing is overwritten. File path, prompt, model and cost change together, only in the project's working copy. |
| Stopped or failed | No layer. Resume, or start again: stored answers are used again. Invalid answers are counted and listed. |

- **Switching project during a job:** the result goes to the project it was started for. Tested in the real app: while
  the job of project A ran, project B was open, and B kept its config and got no run and no layer.
- **Scripts 03 and 13a** refuse to replace an existing file without `--overwrite`, before any call.

**The LLM rater** now gets exactly the provider, model, address and number of new calls of the estimate the user
confirmed. The external-provider check applies to that choice. Tested in both directions: Settings local and project
external, and the other way round.

**Two older faults, found by the new browser test and fixed:**

- **Every dialog in the app was broken.** Dialogs stood at the bottom of the page, partly behind the navigation bar, and
  Cancel did nothing. They now open on top of the page; Cancel, Escape and the start button work.
- **The table of layers failed** when a cost record holds the number of provider fingerprints as a plain number, as
  ESCO's config does.

### Other places that make LLM calls (list and proposal; not built)

| Place | Reachable in the app | Uses the choice in Settings? | Calls limited? |
|---|---|---|---|
| RAG rows in design runs and the design search (`R/rag.R`) | yes, Design | **no**, project config | by the budget in the design; provider and model are not shown |
| The same rows run again for results, a population or a promotion | yes, Results | **no**, project config | as above |
| Text layers (`R/text_layers.R`) | yes, Texts | **no**, but it makes 0 calls: it only counts stored answers | not needed |
| Making enriched texts (`scripts/archive/05`) | no, script only | no | sample size in the script |
| Synthetic texts (`R/synthetic.R`) | no, script only | **no**, project config | number of texts |
| Embeddings (`scripts/11c`, `11e`) | no, script only | no, project config | number of texts |
| Class enrichment by script (`03`, `13a`) and the design scripts (`13b`–`13d`) | no | no, on purpose: a script follows its config and flags | by flag or design |
| Connection test, speed test, LLM rater, class enrichment | yes | yes, the choice shown | yes |

_Correction (part E+G): a promotion and a population refuse rows with an LLM step. "Run again" is only the same design again on
dev, or Resume. The plan is in `docs/tasks/task_17_part_H_llm_places_plan.md`._

**Proposal:**

1. **RAG rows:** show provider, model and the number of new calls on the Design screen before a run, pass exactly that
   choice and maximum to the job, as the rater does now, and record it in the run.
2. **Running a row again:** use the provider and model recorded in that run, not Settings, because another model gives
   another result. For a promotion this is essential.
3. **Text layers:** count with the choice in Settings, so that the projection is about the right model.
4. **Synthetic texts and embeddings:** leave the scripts as they are. If they get a button, use the same pattern.

### A safe pull on Windows

The pull removes `data/processed/norway_nace/prep/manifest.json` from the working folder when it is unchanged. That is
harmless: the next Apply cleaning writes it again. When the file has changed, a plain `git pull` refuses and changes
nothing. These commands work in both cases, and keep a changed file. Run them in **cmd**, in the project folder, with
the app closed (PowerShell: see the note at the end of this section).

See which files have changed:

```bat
git status --short
```

Keep a copy, outside the project folder:

```bat
copy /y data\processed\norway_nace\prep\manifest.json "%USERPROFILE%\norway_prep_manifest.json"
```

Put the tracked version back (this changes only this one file):

```bat
git restore --staged --worktree -- data/processed/norway_nace/prep/manifest.json
```

Pull:

```bat
git pull --ff-only origin main
```

Put your own copy back, only if `git status` listed the file:

```bat
copy /y "%USERPROFILE%\norway_prep_manifest.json" data\processed\norway_nace\prep\manifest.json
```

After that `git status` no longer lists the file. If the pull still refuses, it names another changed file: stop there and
do not use `--force` or `git reset --hard`. The git steps were tested on Linux with the file unchanged, changed and staged.

_Changed in part E+G: these were PowerShell commands. The cmd commands ran on GitHub's Windows runner with a changed file: the
plain pull refused, the copy, the restore, the pull and putting the copy back worked. In PowerShell only the two `copy` lines
differ: use `Copy-Item`, and `$HOME` instead of `%USERPROFILE%`._

"The system cannot find the file specified" at the first `copy` means that there is no such file: nothing to keep.

### Test on your own machine: a trial of 10 Norwegian codes

This makes 10 real calls to the local model. Nothing leaves the machine, and no layer is made.

Before: pull, start Ollama, and check that `ollama list` shows `qwen3:14b`.

1. Start the app. On **1 Data & setup**, press **Open** at the Norwegian project. (If your `config/config.yml` is the
   Norwegian project, that one is listed; use it.)
2. Go to **2 Enrich**, tab **Classes**. If it says that layers have no content on this machine, press **Apply layers** and
   wait (about a minute, no LLM calls). The trial also works without this step.
3. Under **Enrich the classes with an LLM**: provider **Ollama (local)**, model `qwen3:14b`, prompt `class_enrich_v0.3`.
4. Press **Estimate**. *Expected:* "Trial: 10 codes, 0 answers in the cache, 10 new calls, about 13,712 tokens; no cost
   (this machine)" and "Full run: 622 codes, … 622 new calls". The estimate takes a few seconds.
5. Press **Trial on 10 codes**. *Expected:* the bar at the top counts the calls. When it is done: "Last trial (…): 10
   codes, 10 calls, 0 from the cache, … valid, … invalid. No layer was made", and a table with ten codes from *Dyrking av
   korn …* (growing of cereals) to *Rekruttering og formidling av arbeidskraft* (recruitment). Check that the keywords and
   descriptions are Norwegian and fit the title. A few invalid answers are possible; note how many.
6. Press **Estimate** again. *Expected:* the valid answers now count as "in the cache" and the trial needs fewer new
   calls, 0 if all were valid.
7. Do **not** press **Full run…**, or press it only to look at the dialog, and then **Cancel**.

If it stops with a time-out, the first call probably had to load the model: press the trial again; stored answers are not
asked again. Please send the "Last trial" line, how long it took, and the table.

**Undo.** The trial changes no config, layer or result. It leaves a run folder and at most 10 stored answers. First look
at what is there:

```bat
dir /b runs\class_enrich
```

Then delete the folder of the trial. Replace `FOLDER_OF_THE_TRIAL` by its name, which ends in `_trial`; there is no
recycle bin (PowerShell: `Remove-Item -Recurse` instead of `rmdir /s /q`):

```bat
rmdir /s /q runs\class_enrich\FOLDER_OF_THE_TRIAL
```

The stored answers are new files in `cache/llm`. They do no harm and save 10 calls in a later full run, so leaving them is
simplest. This lists them, without deleting anything:

```bat
git status --short --untracked-files=all cache/llm
```

`config/norway_nace.local.yml` was made by opening the project, not by the trial. Leave it.

## Key numbers (sample size and split)

No quality figure was measured, so there is no sample or split to report. The gates reproduced the stored references.

| Check | Result |
|---|---|
| Full gate, Norway | 177 checks, 0 failed; 10 comparisons with a reference from another platform are reported, not judged, as before |
| Quick gate, final code, fresh clone without `manifest.json` | 51 checks, 0 failed |
| ESCO parity, 5 methods, accuracy on the full test set | 0.0918 / 0.3509 / 0.3887 / 0.4224 / 0.6100, as stored |
| GUI parity | 53 expectations, 0 failed |
| Linux suite with the browser tests | 66 files, 6,138 expectations, 0 failed, 0 errors, 0 skipped (19.3 min, next to the full gate) |
| Windows suite, final code (run `51859605802`) | 66 files, 6,085 expectations, 28 failed, 5 errors, 5 skipped |
| New tests on Windows | enrichment 123, LLM rater 28, real app in the browser 22, layers 67: 0 failed, none skipped |
| Fixes undone on purpose | 14 of 14 make a test fail |
| Real LLM calls / promotions / lockbox counter | 0 / 0 / 3 |

The Windows failures are in the four files known from parts C and F, which wait for part E+G: `test-jobs` 14, `test-resume`
10 and 5 errors, `test-reference-env` 2, `test-screens-e2e` 2. In the run before, `test-jobs` had 10; the number varies.

After the Linux suite and the start of the full gate only a test, a test hook and a comment changed. The three test files
concerned and the quick gate were run again on the final code.

**Windows minutes:** 30.6 (`51855094661`) and 23.5 (`51859605802`), billed 0.

`runs/lockbox_access.jsonl` has new lines from the full gate only (scope `regression`). They do not raise the counter.

## Deviations and why

1. **A larger context window for Ollama.** The project's 2,048 tokens are too few for the longest Norwegian prompts, so
   the enrichment uses 4,096 there; ESCO stays at 2,048. This is not a setting the user sees. The project's own setting is
   not changed.
2. **"Cost unknown" more often.** The price in a project's config belongs to that project's model. With another model the
   estimate no longer uses it.
3. **The rater's maximum is the number of new calls shown**, not a separate setting. If answers disappear from the store
   after the estimate, the job stops and does not make extra calls.
4. **The rater stores its answers in the project's folder.** That is the same folder as before unless the app runs with a
   separate project folder.
5. **A key typed in Settings now reaches the rater's job**, in its environment, never in a file.
6. **The dialogs were repaired**, outside the four items, because the confirmation of the full run could not be pressed.

## Open questions / decisions needed

1. **Start part E+G?** Not started, as instructed.
2. **The other LLM places:** may the proposal above be built, and when?
3. **Two layers cannot be written back by Apply layers:** Norway's `embeddings` v2 and ESCO's `llm_excluded` v2. The
   screen names them. The embeddings need script `11c`; without its stored answers that costs calls. Nothing was done.
4. **For the user, on their own Windows machine:** the trial above. The checks of parts B (report), C (still screens) and F
   (existing `config/config.yml`) are also still open.

The "New project" button is on the backlog (`HANDOVER.md`, section 6).

## Anything that looked suspicious

- **The broken dialogs were in the app before this part**, for removing a file, Settings and promotion too. The earlier
  tests did not look at where a dialog stands.
- **The same small window applies to the LLM rater and RAG rows with Ollama.** A prompt that is too long stops the job
  with a message; it is not cut off silently. Not changed.
- **The first Windows run failed in one new test**, the one that stops an enrichment halfway. The tests' own kill switch does
  nothing on Windows, as already known from `test-resume`. My test now stops the job from outside, and resuming works on
  Windows. The switch itself is left for part E+G.
