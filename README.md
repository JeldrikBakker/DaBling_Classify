<p align="center"><img src="inst/www/dabling_classify.png" alt="Classification Workbench" width="320"></p>

# Classification Workbench (AIML4OS WP10, Cluster 2)

An R / Shiny workbench that standardises the **process** of text-to-code classification for official statistics: the
same sealed splits, the same unit of work, the same metrics, calibration, routing and reports, and the same quality
gates for every method. It is not a generic classifier. It lets a statistician build a classification design for a
register, measure it honestly on dev, measure the chosen rows once on a locked test set, and hand over a report and a
production package. A project is one YAML file; nothing dataset-specific lives in the code.

Every run is config + seed, with the hardware, timings, token counts and metrics stored in its run folder. LLM calls
(local Ollama with `qwen3:14b`, or an OpenAI-compatible provider where the project allows external calls) are cached
content-addressed in `cache/llm/`, so reruns are free.

## The five screens

**1 Data & setup.** Load the train and test files (csv, txt, xlsx, parquet, rds, RData, SQL; read out of core), map
the columns to roles (id, label, text roles, language, time), and choose the classification (from the data, a file, an
API such as Klass, or none). The engine builds the unit table: every unique text with its weight and, where labels
disagree, its label distribution. The health check flags duplicates across splits, test texts seen in train, small
classes and label conflicts; the selected fixes create a new, sealed split version, and **Next** locks the setup.

**2 Enrich.** *Classes*: description layers per class — titles, official notes (includes; excludes only as negative
evidence), LLM keywords and typical descriptions, data terms, embeddings, human additions, synthetic examples, a
neighbour map — each with its source, version, cost record and inspection, and a *seen* flag that must be set before a
run may use it. The LLM layers can be made from the screen: an estimate without calls, a trial on 10 codes, then a full
run with a confirmed maximum number of calls. *Texts*: lower-casing, stemming, compound splitting and text-enrichment layers, each with its own Apply.

**3 Label.** Batches with a purpose — *audit* (measure quality; blind, a probability sample of the auto-coded part),
*train*, *coding* (the routed records), *gold*, *synthetic-review* — and stored inclusion probabilities. The coding card
records each label's provenance (what the coder saw); agreement between coders and an LLM as extra rater are reported;
rounds record the audit estimate, the threshold and the check of the previous round's threshold. Labels drawn by
targeted selection never enter a quality figure.

**4 Design & run.** Write designs in a small grammar (`logreg + fastText -> stack`, `register(fuzzy) -> fastText`,
`fastText -> RAG (top 10)`, cascades with thresholds, prior_adjust, a tie-breaker) or with the builder buttons; a
design is saved before it runs. The code fits learning steps on the train core, tunes thresholds and combiners on dev
and never shows the test set to a design run. Automatic search on dev and user-added methods (`methods/`) fit in the
same table.

**5 Results & report.** The table of every row on dev (top-1 with CI, top-10, coverage at 95 % accuracy, macro-F1,
seconds and LLM cost per record); promotion of chosen rows to the locked test set (each use counted and visible:
"Test set used: n×"); drill-down per row; routing (how many records go to a person at the chosen threshold);
aggregate shares; the design report (HTML, PDF via Typst, Word); a research bundle; an OpenML-style export; and a
production export with `predict_new()`, its own `renv.lock` and a Dockerfile.

Settings (top right) hold the LLM provider, the models, the per-project external-data policy and the interface
language (English, Nederlands, Deutsch).

## Getting started

```sh
Rscript -e "renv::restore()"                     # R 4.5.3, packages pinned in renv.lock
Rscript scripts/00_fetch_data.R                  # the Norwegian register (read-only, SHA-256 checked)
Rscript scripts/prepare_esco.R                   # the ESCO -> ISCO-08 project data
Rscript -e "shiny::runApp()"                     # the workbench
```

### Choosing a project

The **Data** screen lists the projects: the files in `config/` (not `schema.yml` and `example.yml`). **Open** one to work
on it; the choice is remembered per project folder (in the user settings, not in the repository).

- **Files that come with the repository are never written.** Opening `config/norway_nace.yml` makes a working copy,
  `config/norway_nace.local.yml` (not in git), and the workbench saves there. If the original changes later, the list says
  so and offers a fresh copy; the old copy stays under a backup name.
- **An existing `config/config.yml` is yours:** it is open first and is saved in place. If it is the same project as a
  file of the repository (the same `project: name:`), it counts as that project's working copy.
- **Every project keeps its own** setup (with its lock), runs, labels and choice of provider and model.
- **Jobs belong to the project they were started for.** You may open another project while a job runs or waits; it goes on,
  and its results appear in its own project. A job started in the other project waits its turn.
- **Missing data files** are named on the Data screen with the folder they belong in (the Norwegian files are not in git).
- **Scripts do not follow this choice:** they use `--config`, as before.
- **A project of your own:** put its file in `config/` (field meanings: `config/schema.yml`); it then appears in the list.

### On Windows (cmd or PowerShell)

The commands below are the same in cmd and in PowerShell.

Needed: R 4.5.3, [Rtools45](https://cran.r-project.org/bin/windows/Rtools/), Git and, for the reports, the
[Quarto CLI](https://quarto.org/docs/download/). `Rscript` must be on the PATH (`C:\Program Files\R\R-4.5.3\bin`).

```bat
git clone https://github.com/JeldrikBakker/DaBling_Classify.git
```

```bat
cd DaBling_Classify
```

```bat
Rscript -e "renv::restore(prompt = FALSE)"
```

```bat
Rscript -e "shiny::runApp(launch.browser = TRUE)"
```

- **R must start in the project folder.** `.Rprofile` activates renv when R starts; `setwd()` in a running session does
  not. In RStudio or Positron: open the folder as a project, or restart R there.
- **Where the packages come from.** On Windows `.Rprofile` points renv to a dated snapshot (Posit Package Manager,
  2026-10-01) that has a ready-made `duckdb` 1.5.6. From CRAN itself `duckdb` builds from source: 23 minutes on the
  test machine, and it failed on GitHub's Windows runner. Some packages still build from source, which is
  why Rtools is needed; the restore took about 10 minutes on that runner. The versions are those of `renv.lock` either way.

### The scripts

Every GUI action has a script. A project through all five screens without the GUI:

```sh
Rscript scripts/15_screens.R --config config/esco_isco.yml --through 5 --sample 10000
```

Further entry points: `02_harness.R` (one registered method on the sealed splits), `13c_design_run.R` (a saved
design), `14c_report.R` (the design report), `01c_health_setup.R` (screen 1 headless). Every script accepts a sample
size so a whole pipeline runs in seconds during development.

## The two example projects

- **`config/norway_nace.yml`** — the Norwegian business register (SSB, public open data for WP10): 440,746 train and
  110,182 test records, NACE rev 2.1 at the 2-digit level (division `00` excluded from evaluation), Norwegian texts,
  class texts and notes from Klass (SN 2025). Supervised models reach about 0.72 top-1 on test (fastText); the
  label-free route reaches 0.37 on test with LLM-enriched class texts, and 0.63 on dev with RAG on top of it.
- **`config/esco_isco.yml`** — ESCO occupations → ISCO-08 (public, English, different columns): the genericity gate;
  it runs from file to report without a code change. `config/esco_none.yml` is the same data without a classification
  and shows where such a project must stop.

## Quality gates

`scripts/11_regression_gate.R` re-runs the Norwegian regression methods in full mode (`--regression`: no LLM calls,
not counted in the lockbox) and compares them with `tests/reference/`:

```sh
LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R                               # quick gate (~6 min)
LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R --gate full --runner design   # full gate, 166 checks (~2 h)
Rscript -e "testthat::test_dir('tests/testthat')"                                 # offline suite (fixture, no network)
```

On Windows, in cmd or PowerShell (no `LC_ALL`, and double quotes: with single quotes cmd passes the text on and R does nothing with it):

```bat
Rscript scripts/11_regression_gate.R
```

```bat
Rscript scripts/11_regression_gate.R --gate full --runner design
```

```bat
Rscript scripts/17_suite.R --jobs 3
```

Tolerances (D-C1 / D-C2): metrics 1e-8; codes, rank orderings, split ids and hashes identical; curves 1e-3; M0b and
M3 (platform-sensitive) aggregate metrics within 1e-3 and at most 1 % differing top-1 codes. The full gate always goes
with the ESCO parity run (`scripts/02_harness.R --config config/esco_isco.yml --method <m> --full --regression`) and the
GUI = script parity test (`tests/testthat/test-gui-parity.R`). A full run of any other method is a **promotion** and
needs `--promote "<reason>"`.

## Where things live

- [CLAUDE.md](CLAUDE.md) — the methodological rules, the gates, the lockbox and branch rules, how to add a method, a
  layer or a screen.
- [HANDOVER.md](HANDOVER.md) — the current state, how to resume, open items.
- [docs/DECISIONS.md](docs/DECISIONS.md) — every decision and every gate result, per task.
- [docs/rebuild_report.md](docs/rebuild_report.md) — the rebuild (tasks 09–15): what was built, gate history, LLM totals.
- [docs/validation_reference_machine.md](docs/validation_reference_machine.md) and
  [docs/trunk_test.md](docs/trunk_test.md) — what still has to be checked on the reference machine and with colleagues.
- [docs/instruction_book/](docs/instruction_book/) — the outline of the instruction book.
- [docs/design/](docs/design/) — the screen specifications and the visual contract (`workbench_mockup.html`).
- `runs/` — one folder per run; `runs/design/` design runs; `runs/lockbox_access.jsonl` every read of a test set.
- `reports/out/` — rendered reports, bundles and exports.

User-added methods (`methods/`) are R or Python code that runs inside the workbench process: acceptable for internal
use; review a method file before you add it. Secrets come from environment variables only; `config/*.yml` (except the
committed project configs and `example.yml`) is gitignored.
