<p align="center"><img src="inst/www/dabling_classification.png" alt="Classification Workbench" width="320"></p>

# Classification Workbench (AIML4OS WP10, Cluster 2)

An R-based, reproducible environment that standardises the *process* of text-to-code
classification for official statistics: same splits, same metrics, same reporting and same
quality gates for every method. It is not a generic classifier; it is a controlled benchmark
bench. The first deliverable compares methods (majority baseline, tf-idf, stemmed matching,
LLM enrichment, fastText, ...) on the Norwegian business register (NACE rev 2.1, 2-digit
level) for the Cluster 2 Intermediate Report. A second, non-NACE project (ESCO occupations to
ISCO-08) runs through the same engine without code changes.

Every run is config + seed, with hardware, timings, token counts and metrics stored in its run
folder. LLM calls (Ollama, `qwen3:14b`) are cached content-addressed in `cache/llm/`; reruns are free.

## Where to read

- [CLAUDE.md](CLAUDE.md): methodological rules, layout, definition of done
- [docs/design/](docs/design/): screen specifications, build plan v2 and the visual mockup (`workbench_mockup.html`)
- [docs/DECISIONS.md](docs/DECISIONS.md): decision log
- [HANDOVER.md](HANDOVER.md): handover notes

## Getting started

```sh
Rscript scripts/00_fetch_data.R        # raw data (read-only) + ESCO set
Rscript -e 'renv::restore()'
Rscript -e "library(testthat); library(arrow); testthat::test_dir('tests/testthat')"
Rscript scripts/02_harness.R --method M1_stem_maxcode --text-variant activity_purpose --sample 8000
```

## Regression gates (standard)

`scripts/11_regression_gate.R` re-runs the Norwegian regression methods in full mode (`02_harness.R --full
--regression`: no LLM calls, not counted in the lockbox) and compares them with the committed run folders in
`tests/reference/`. Exit status 1 on any failure.

```sh
LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R               # quick gate: M0a, M1, M2a (~6 min) - after every engine part
LC_ALL=C.UTF-8 Rscript scripts/11_regression_gate.R --gate full   # full gate: plus M0b, M3 (~1-2 h) - end of a task, before promotion/delivery
Rscript scripts/11_regression_gate.R --runs M3_fasttext=runs/<id> # compare an existing run
```

Tolerances (D-C1/D-C2 in `docs/DECISIONS.md`): metrics 1e-8; predicted codes, rank orderings, split ids and
hashes identical; calibration/coverage curves 1e-3. M0b (solver, platform) and M3 (fastText, trained with
`thread = 1` and a fixed seed in the gate) need aggregate metrics within 1e-3 and at most 1 % differing top-1
codes. The harness reads the sealed canonical splits and never writes `splits/` or `data/processed/` (D-C5).

Reference runs for the regression gate are in `tests/reference/`. Secrets come from
environment variables only; `config/*.yml` (except the committed project configs and
`example.yml`) is gitignored.
