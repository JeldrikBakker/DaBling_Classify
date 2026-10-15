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

Reference runs for the regression gate are in `tests/reference/`. Secrets come from
environment variables only; `config/*.yml` (except the committed project configs and
`example.yml`) is gitignored.
