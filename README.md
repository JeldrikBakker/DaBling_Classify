# Classification Workbench (AIML4OS WP10, Cluster 2)

An R-based, reproducible environment that standardises the *process* of text-to-code
classification for official statistics — same splits, same metrics, same reporting, same
quality gates for every method. First deliverable: a controlled benchmark of several methods
on the Norwegian business register (NACE rev 2.1, **2-digit divisions only**).

See [CLAUDE.md](CLAUDE.md) for the methodological rules and [docs/DECISIONS.md](docs/DECISIONS.md)
for the decision log.

## Projects — one workbench for any text-to-code dataset

The engine is **generic**: nothing dataset-specific is hard-wired. A *project* is one
text-to-code problem expressed entirely as a config in `config/<name>.yml`, conforming to the
documented schema `config/schema.yml` (`R/project.R::validate_project()` enforces it). The Norwegian
NACE case is just one project (`config/norway_nace.yml`, which reproduces every committed result
byte-for-byte); a second, non-NACE project (`config/esco_isco.yml`, ESCO occupations → ISCO-08) runs
from intake to report through the same GUI without a code change.

**What a config declares** (see `config/schema.yml` for every field): the data files and which
columns are the id / text roles (`primary`, `secondary`, `name`) / label / split / language; whether
the data is labelled and how the evaluation label is derived (`as_is` / `truncate` / `map`); where the
class texts come from (`from_data` / `file` / Klass `api` / `none`); the language, stemmer, stopwords
and prompt language; the document-text rule (which roles concatenate); the evaluation settings; and the
LLM. The engine's internal canonical columns are `orgnr` (id) and `div2` (derived label); a project
maps its own columns onto them.

**Create a project** in the GUI's *Project & data* tab (intake flow): choose file(s) → preview 10 rows
→ map columns → labelled? + target rule → classification source → language + stemmer → **save as
`config/<name>.yml`**, then *profile* and *make splits*. The same is scriptable without the GUI:
`R/intake.R::intake_build_config()` → `intake_save_config()`; the written config is one a plain script
can run. `classification.source = none` is supported (supervised methods run; the label-free methods
that need class texts are greyed out with the reason shown).

## Layout

```
config/     YAML configs (no secrets); every run = config + seed
R/          functions (no side effects at source time)
scripts/    numbered entry points: 01_profile.R, 02_harness.R, ...
prompts/    versioned prompt templates
runs/       one folder per run (gitignored bar the lockbox audit log)
reports/    Quarto sources + rendered output
tests/testthat/   unit tests + a synthetic mini-NACE fixture (offline)
docs/       methodological notes, DECISIONS.md, results_task*.md
```

## Running

```sh
# a method on a small sample (seconds); --full for the real run
Rscript scripts/02_harness.R --method M1_stem_maxcode --text-variant activity_purpose --sample 8000
Rscript scripts/02_harness.R --method M1_stem_maxcode --text-variant activity_purpose --full

# offline tests (no network)
Rscript -e "library(testthat); library(arrow); testthat::test_dir('tests/testthat')"

# render the benchmark report
quarto render reports/benchmark_report.qmd --to html
```

`--sample N` is mandatory-capable on every script (default 10 000) so the whole pipeline runs
end-to-end in seconds during development. Secrets come from environment variables only.

## Dashboard (Shiny)

Start the GUI with `shiny::runApp()`.

**The rule:** the app never computes anything the scripts cannot. Every action calls a function in
`R/gui_actions.R`; the benchmark runs go through the *same* `run_benchmark()` core as
`scripts/02_harness.R` (guarded by `tests/testthat/test-gui-parity.R`), and the results panels read
run folders with the *same* functions the Quarto report uses (`R/report_views.R`). Long actions run
in `callr` background processes (the UI never freezes) and can be cancelled.

Tabs:
- **Project & data** — a **data-intake flow** (task 08): open an existing project from the selector,
  or create a new one — choose file(s), preview ten rows, map the columns (id / text roles / label /
  split / language), set labelled?/target rule/classification source/language+stemmer, save as
  `config/<name>.yml`, then *profile* (the generic profiler) and *make splits* (respecting a split
  column, else the configured rule).
- **Enrichment** — division descriptions (nb/en + `n_codes`); *enrich divisions* (class-side prompt,
  cached LLM, before/after); *enrich text data* (`doc_enrich_v0.3`, subsample by default, full behind
  an explicit cost confirmation), with cache-hit rate, tokens, seconds/record, failures and examples.
  Each enrichment is a run folder with the prompt, model digest and LLM stats.
- **Labelling** — phase-2 placeholder (not part of deliverable 1).
- **Benchmark** — pick registered methods (with `needs_labels` / `needs_llm` flags) and variants, run
  them (each is its own run folder), read the comparison / seen-unseen / paired / coverage /
  reliability / per-division / confusion / 00 panels from the run folders, browse earlier runs,
  render the report, and see the **lockbox counter** (test-set evaluations per method).

On startup `app.R` sources the method files (LiblineaR / text2vec / fastText) so the Benchmark tab
can list registered methods immediately — a few seconds at launch. The old prototype modules live in
`R/legacy/` and are sourced nowhere.

## Development

### Adding a package

Dependencies are pinned with `renv`. To add one:

```r
renv::install("<pkg>")     # install into the project library
# ... reference the package in R/ code (namespaced, e.g. pkg::fun) ...
renv::snapshot()           # record it in renv.lock (run from a clean R session)
```

**Pitfall — do not pass `packages=` to `renv::snapshot()`.** `renv::snapshot(packages = "X")`
*restricts the whole lockfile to X and its recursive dependencies*, silently dropping every
other package from `renv.lock` (observed: 119 → 3 packages). If you only want to add or update
a single record without touching the rest, use:

```r
renv::record("<pkg>@<version>")   # add/update exactly one lockfile entry
```

or run a plain `renv::snapshot()` (implicit type) after the package is actually referenced in
the code, so renv detects it as a dependency. If the lockfile is ever gutted, restore it with
`git checkout renv.lock` and re-add the intended package with `renv::record()`.
