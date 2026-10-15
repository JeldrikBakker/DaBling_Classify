# HANDOVER — Classification Workbench (AIML4OS WP10, Cluster 2)

_Written 2026-10-14 to move the project to another machine and resume it with Claude Code.
Everything below was verified against the working tree, the git log and the documents in `docs/`.
Newest state: commit `f241c5d` (2026-09-06, "Task 08 Part C")._

---

## 1. What this project is (one paragraph)

An R / Shiny **classification workbench**: a reproducible environment that standardises the
*process* of text-to-code classification for official statistics (same splits, metrics, reporting
and quality gates for every method). It grew out of a planning session (see
`_session_context/classificatie_tool_sessie.md`: literature review, WP10 repo scan, plan of
approach, pre-flight decision list) and was then built task by task under a methodological
reviewer. First deliverable: a controlled benchmark of several methods on the Norwegian business
register (NACE rev 2.1, 2-digit level), feeding the Cluster 2 Intermediate Report. Since task 08 the
engine is **generic** (a project = one YAML config) and a second dataset (ESCO occupations → ISCO-08)
runs end to end.

Read in this order when resuming: `CLAUDE.md` (hard rules), `README.md` (layout, how to run),
`docs/DECISIONS.md` (every decision D-B1…D-B28, newest first), then this file.

---

## 2. What is in the transport archives

Two zip files, built 2026-10-14:

| Archive | Contains | Size |
|---|---|---|
| `AIML4OS_workbench_core.zip` | the project folder: code (`R/`, `app.R`, `scripts/`, `tests/`), `.git` history, `config/`, `prompts/`, `docs/`, `reports/` (qmd + rendered html), `splits/`, `data/processed/`, `data/raw/` (Klass SN2025 json, ESCO jsonl), `cache/llm/` (10 529 cached Ollama calls), `renv.lock`, the task briefs `task_01…08.md`, the pristine base prototype `10867983/` (without its secret config), the two Intermediate-Report docx drafts, the raw Norwegian parquet files (68 MB), and `_session_context/` (planning-session notes + the two literature-review zips) | 100 MB (10 853 files) |
| `AIML4OS_workbench_runs.zip` | `runs/` — all 232 run folders (predictions, metrics, calibration, bootstrap, session info) **minus** the fastText binaries (`*.bin`, `*.vec`, `ft_*.txt`, ~4.5 GB, regenerable) | 456 MB (6 000 files) |

**Deliberately excluded**

- `renv/library/` — restore with `renv::restore()` (see §3). `renv.lock` pins 173 packages for R 4.5.3.
- fastText model files — regenerate with `scripts/07_fasttext_tune.R` (~20 min autotune) and a
  `M3_fasttext` full run (fit ~60 s). The committed metrics do not depend on them.
- `10867983/10867983/config/config.yml` and `10867983.zip` — they contain a **real OpenAI key**
  (CLAUDE.md problem 7). The base's `.Rproj.user/` (contains editor copies of that file) is excluded too.
- `.Rproj.user/`, `desktop.ini`, `renv/staging/`.

**Restore**: unzip core to e.g. `C:\<somewhere>\AIML4OS\`, then unzip runs into the same folder
(it creates `runs/`). Paths inside the project are relative; `CLAUDE.md` names the old absolute
root (`C:\Users\Gebruiker\Documents\AIML4OS\`) and the Ollama reference project
(`C:\Users\Gebruiker\Documents\dabling\`) — update those two lines.

---

## 3. Resuming with Claude Code

1. Open a Claude Code session **in the project folder** (not in DaBling). If you also want the
   DaBling project as Ollama reference code, add it with `--add-dir`.
2. Environment the code assumes (from `runs/hardware.json`): Windows, R 4.5.3, Quarto CLI,
   **Ollama at `http://localhost:11434` with `qwen3:14b`** (GPU). Nothing calls OpenAI any more;
   `OPENAI_API_KEY` is only an optional provider slot (`llm.api_key_env`).
3. `Rscript -e "renv::restore()"` (see README "Adding a package" for the `renv::snapshot(packages=)`
   trap that once gutted the lockfile).
4. Offline smoke test (no Ollama, no real data needed — uses the synthetic fixture and the ESCO
   sample):

   ```bash
   Rscript -e "library(testthat); library(arrow); testthat::test_dir('tests/testthat')"
   ```

   Note: the parity tests (`test-gui-parity.R`) create **real run folders** under `runs/<today>_*`
   and append to `runs/lockbox_access.jsonl`. That is by design (GUI = CLI proof) but it pollutes
   the run browser; see §6, item 3.
5. Full-size reproduction gate (needs the parquet files + Ollama cache, ~hours for M0b):
   the four Norwegian regression methods must reproduce `eval_metrics.json` **byte-identically**
   from `config/norway_nace.yml` (D-B26, point 3). `scripts/02_harness.R --full` per method.
6. GUI: `shiny::runApp()`; Benchmark tab lists the registered methods; results panels read run
   folders (fast since P1/P2 precompute, see `docs/perf_dashboard.md`).

---

## 4. What has been done (chronological, with the key numbers)

All Norwegian numbers: full official test split, division **00 excluded**, 83 valid divisions,
**weighted** to the natural population (subsample weights sum 99 874), bootstrap B = 1000.

| Task | Result | Where |
|---|---|---|
| **01 Reconnaissance** | Env verified (64 GB, 16 cores, GPU, Ollama qwen3:14b); data profile (train 440 746 / test 110 182, 623 four-digit codes, 87 divisions, 35 % duplicate activity texts, 39 % of test texts also in train); LLM throughput + concurrency measured; prompt `doc_enrich` v0.1→v0.3; renv initialised; base prototype ported | `docs/01_data_profile_summary.md`, `reports/01_data_profile.html`, `runs/task01_throughput/` |
| **02 Harness** | Splits (dev 10 % of train, stratified, seed), seen/unseen flag, 10k weighted evaluation subsample, class texts, document-text rule (D-B6), output contract `(doc_id, code, score, rank)`, method registry, run registry with hardware/session/timings, **lockbox counter**, metrics (acc, top-5/10, macro-F1, weighted), bootstrap CIs, isotonic calibration, coverage curves, Quarto report, synthetic offline fixture | `R/splits.R`, `R/contract.R`, `R/registry.R`, `R/runs.R`, `R/metrics.R`, `R/calibrate.R`, `R/coverage.R`, `reports/benchmark_report.qmd` |
| **03 Baselines** | D-B7 (00 excluded); **M0b** TF-IDF + LiblineaR logreg (cost tuned on dev): **0.704** top-1 / 0.938 top-10; **M1** TF-IDF cosine to class titles: 0.271 (nb), 0.021 (en, language mismatch); text-field ablation; the base's leakage bugs fixed (vocab/IDF on train + class texts only, vectorised scoring) | `docs/results_task03.md`, `R/method_tfidf_logreg.R`, `R/method_tfidf_cosine.R` |
| **05 Division-side ladder** | D-B9 max-over-codes (0.284) → Snowball stemming (**0.333**) → SN2025 official notes from Klass API (one permitted download, `data/raw/klass/`) → includes-only notes (0.321 top-1, 0.667 top-10) → **M2a LLM class enrichment** (`class_enrich_v0.1`, 623 calls, 648k tokens, 56 min): **0.371** top-1 / 0.728 top-10 | `docs/results_task05.md`, `R/klass_notes.R`, `R/class_enrich.R`, `prompts/class_enrich_v0.1.md` |
| **06 Text-side enrichment** | `doc_enrich_v0.3` validated on 500, then on the 10k subsample (one call per record); 2×2 design {raw, enriched text} × {raw, enriched division}: best cell **M2c_kw = 0.380** top-1; text-side gain is small and costs one LLM call per record (projected cost tables in report) | `docs/results_task06.md`, `R/text_enrich.R`, `data/processed/doc_enrich_v0.3_subsample.parquet` |
| **07 fastText + learning curve** | **M3 fastText 0.723** top-1 / 0.959 top-10 / macro-F1 0.539 (best overall; fit 59 s, 891 MB model); learning curve (10k/50k/100k/all) for M0b and M3: both beat the best label-free method **already at 10 000 labels** | `docs/results_task07.md`, `R/method_fasttext.R`, `reports/figures/learning_curve.png` |
| **04 Dashboard** (done after 07) | Shiny app as thin shell over the engine: Project & data, Enrichment, Labelling (placeholder), Benchmark tabs; every button calls `R/gui_actions.R`; background jobs via `callr` with cancel; **GUI/CLI parity test**; lockbox counter in the UI; old prototype modules moved to `R/legacy/` (sourced nowhere) | `app.R`, `R/mod_*.R`, `R/gui_actions.R`, `tests/testthat/test-gui-parity.R` |
| **Hardening + perf** (B1–B3, F1–F6, P1–P4) | One background job app-wide, orphan-run cleanup, robust results panels, human-readable method labels, report link over http; **report render 1045 s → 13 s** via precomputed per-run views + paired-bootstrap cache; table-identity check proves no number changed | `docs/perf_dashboard.md`, `scripts/09_perf_precompute.R`, `scripts/10_report_repro_check.R` |
| **08 Genericity** | Project schema (`config/schema.yml`, `R/project.R::validate_project()`), engine reads all columns/rules from config; Norway = `config/norway_nace.yml` (**4/4 regression methods byte-identical**); data-intake flow in the GUI (`R/intake.R`); second dataset **ESCO → ISCO-08** (public, English, different columns) runs file → report **without code changes**; `classification.source = none` supported; generic class prompt `class_enrich_v0.2` run on ESCO (417 calls, 0 invalid JSON); ESCO ladder M0a 0.092 → M1_stem 0.351 → M2a_full 0.364, supervised M0b 0.610 | `docs/DECISIONS.md` D-B26…D-B28, `config/esco_isco.yml`, `reports/esco_benchmark_report.html` |

**Headline conclusion so far (Norway, 2-digit):** supervised light models (fastText 0.72, logreg
0.70) dominate; the label-free ladder tops out at 0.37–0.38 even with LLM enrichment; the
label-free route is overtaken with fewer than 10 000 labelled records. Seen/unseen gap is large for
supervised models (0.84 vs 0.63–0.66).

---

## 5. State of the working tree at handover (uncommitted)

`git status` on `f241c5d`:

| Path | What it is | Advice |
|---|---|---|
| `M data/processed/class_enrich_v0.1.parquet` | The **reference** Norwegian M2a artefact was re-written by a cached re-run (GUI Enrichment tab). Verified: all 623 rows and 12 content columns identical to HEAD; only `from_cache` differs in **1 row** (FALSE → TRUE). | `git checkout -- data/processed/class_enrich_v0.1.parquet` to keep the committed reference byte-identical (D-B28 says it stays untouched). Harmless either way. |
| `M runs/lockbox_access.jsonl` | +228 lines appended by GUI runs and the parity tests (plus more from the 2026-10-14 test run). | Commit, it is the audit log. |
| `?? reports/esco_benchmark_report.html` | Rendered ESCO report (task 08 point 6). | Commit or add to `.gitignore` like the other rendered html. |
| `?? task_08_generic.md` | The task-08 brief; tasks 01–07 are committed, this one not. | Commit. |
| `runs/20261014_*` (9+ folders) | Created by the test suite on 2026-10-14 (parity tests). Removed again before the runs archive was built; the lockbox lines stay. | — |

---

## 6. What needs to be fixed or is still open

### Bugs / debts found in the code and process

1. **Test-suite result 2026-10-14**: see the block at the end of this file (filled in after the run).
2. **Parity tests pollute the project**: `test-gui-parity.R` and `test-harness.R` write run folders
   into the real `runs/` and append to the lockbox. Give the tests a temporary runs root
   (`withr::local_tempdir()` + a `runs_root` option) so `runs/` only holds real experiments.
3. **Reference artefact rewritten by the GUI** (§5): the Enrichment tab's "enrich divisions" with a
   fully cached prompt re-writes `data/processed/class_enrich_v0.1.parquet`. Committed reference
   artefacts should be written once and otherwise refused (or written under a versioned name).
4. **One-off scripts are still Norway-specific** (`scripts/00*`, `01_profile.R`, `04_*`, `05_*`,
   `07_*`, `08_*`, `gen_results_*`): accepted in D-B26 as reproducibility scripts, but they will not
   run for another project. The generic path is `02_harness.R`, `03_class_enrich.R` and the GUI.
5. **Report is two-tier**: the Norway-only chunks of `reports/benchmark_report.qmd` are gated
   behind `norway_report`; the ESCO report shows only the generic panels. A generic enrichment-ladder /
   ablation section would make reports comparable across projects.
6. **`R/_disable_autoload.R`** is the Shiny autoload sentinel; `R/load_engine.R` defines the single
   explicit load order. Keep both; if the project ever becomes an R package this file name breaks
   `R CMD build` (lesson from DaBling).
7. **`.gitignore` ignores `*.zip` and `*.docx`** — the Intermediate Report drafts in the root are not
   versioned. Decide where report drafts live.
8. **Hardware coupling**: everything LLM-related assumes local Ollama + `qwen3:14b` on a GPU; the
   cache makes reruns free only on a machine with the same model digest (`llm.model` fingerprint is
   stored per run). On a CPU-only machine the enrichment steps are hours, not minutes.

### Methodological items explicitly deferred in DECISIONS.md

- **D-B12(2) two-stage design** (recall shortlist from the notes rung → top-1 re-ranker) — "phase 1b, deferred".
- **Learning curve without re-tuning** per subset size — recorded simplification (task 07, point 7).
- **Morphology** of plain cosine (short texts abstain; stemming is the only fix so far).
- **Text-side enrichment (M2b/M2c) not run on ESCO**; only the division side.
- **Labelling tab** is a phase-2 placeholder.

### Items from the planning session (`_session_context/classificatie_tool_sessie.md`) not yet built

The session planned five phases; tasks 01–08 cover phase 0, phase 1 (harness) and the first
method plugins. Still open, roughly in the session's priority order:

- **Hierarchical metrics** (hF1 / LCA, Cluster 3's `hier_accuracy`) — the harness evaluates one
  level (2-digit) only; `labels.hierarchy` exists in the schema but no hierarchy-aware metric.
- **Embedding representation layer** (DaBling's `embed-provider.R` pattern: Ollama / llama-server,
  Qwen3-Embedding) and embedding-centroid / kNN / RAG-shortlist-then-LLM-pick methods (Cluster 5
  "ClassifAI" blueprint).
- **Cluster 3 hierarchical models** (flat / stacked / multi-output / hierarchical-loss, keras3 via
  reticulate — allowed in this project, unlike DaBling) as registry plugins.
- **Confidence & routing** beyond isotonic calibration + coverage: conformal prediction or
  ensemble agreement for the auto-vs-manual decision.
- **Synthetic data / label-noise handling** (Cluster 1 CodAuto, Van Delden agreement filtering).
- **Eurostat classification loader** (EU Vocabularies / RAMON / SDMX) — today class texts come from
  the data, a file, or the Norwegian Klass API only.
- **Pre-flight decisions D1–D23** in the session notes: D1 (workbench, not production coder), D7
  (data contract), D9 (registry as plugin contract), D14/D15 (metrics, fixed split + dev), D20/D21
  (renv, cache, env-var secrets) are now de facto decided by the build; D2 (relation to DaBling),
  D3 (hand back to WP10 in Quarto/renv/SSPCloud form), D5 (Eurostat route), D8 (reticulate boundary),
  D12 (embedding provider), D16–D18 are still open.

### The Intermediate Report

The reviewer's e-mail on the first draft said it was too short, lacked methodological detail and
quantitative results, and above all did not yet test the tool on a statistical-classification
dataset (he named the Norwegian data). Tasks 01–08 were the answer to that: `docs/results_task0{3,5,6,7}.md`
hold the NL-1 / NL-2 tables for the report. The two docx files in the project root are the
template and the NL draft; the draft predates most results and **has to be rewritten** from the
results docs and `reports/benchmark_report.html`.

---

## 7. Suggested next steps (in order)

1. Restore, run the offline tests, run one `--sample` benchmark through CLI and GUI.
2. Commit the §5 leftovers; fix §6 items 2 and 3 (small, hygiene).
3. Rewrite the Intermediate Report from the results docs (the reviewer's main ask).
4. Then pick the next method family (embedding-based or Cluster 3 hierarchical) and the
   hierarchical metrics — both were the session's phase 2/3 and are the natural task 09/10.

---

## 8. Test-suite run on 2026-10-14 (before packing)

_Command: `testthat::test_dir("tests/testthat")` with renv active, R 4.5.3, no Ollama needed._

**Result: 15 files, 69 tests, 0 failed, 0 errors, 0 skipped** (≈3 min, including the fastText
fit and the ESCO sample-mode parity runs).

Noise to clean up (not failures):

- `test-gui-parity.R` emits 16 warnings on the synthetic fixture: `ollama show none` (status 1,
  the fixture config has no model), `git rev-parse HEAD` in a temp dir (status 128, no repo), and
  `argument is not numeric or logical: returning NA` (a `mean()` over an empty/character column in
  the run summary). All three come from `start_run()` fingerprinting; guard them when the run is a
  test run.
- The harness prints `HARD CHECK weighted-acc == pop share largest valid div … -> FAIL` for the
  fixture's **full-mode** M0a run (0.164 vs 0.206): the fixture's train majority class is not the
  test majority class, so the check's premise does not hold there. On the real data it passes.
  Either make the fixture consistent or scope the check to real projects.
- The run folders the tests created (`runs/20261014_*`) were deleted before packing; the lines
  they appended to `runs/lockbox_access.jsonl` remain.
