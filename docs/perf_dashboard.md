# Dashboard & report performance (tasks P1–P4)

The Benchmark **Results** panels and the Quarto benchmark report re-derived every view from the raw
per-doc predictions on each read, and the paired bootstraps (`B = 1000`, ~hundreds of divisions) were
re-run on every report render and on every GUI interaction. One live paired bootstrap took ~35 s, and
the report ran 32 of them; in the GUI that same call ran **synchronously on the single Shiny thread**,
which is why opening the Results tab appeared to "hang" the confusion panel — it was waiting behind
the paired bootstrap.

**Fix.** P1 precomputes the six per-run view artefacts once (in `finish_run()`), so the panels read a
small JSON instead of re-deriving the view. P2 caches each paired bootstrap under
`runs/paired_cache/<hash>.json`, keyed on `(run A, run B, metric, B, seed, valid divisions)`; the GUI
and the report read the cache and compute only on a miss.

## Measurements (this machine, 28 full runs)

| What | Before | After | How measured |
|------|--------|-------|--------------|
| Benchmark report render (all full runs) | **1045.3 s** (~17.4 min) | **13.4 s** | `system.time` around `gui_render_report(NULL)` |
| Confusion view for one run (`rv_confusion`) | ~12.0 ms | ~4.0 ms | mean of 5 calls |
| Paired panel for one pair (`rv_paired`) | ~34 530 ms (live bootstrap) | ~10 ms (cache hit) | `system.time`, cached report pair |

Targets met: report **under a minute** (13.4 s), Results panels **effectively instant** — the paired
panel, which was the actual cause of the freeze, drops from ~35 s to ~10 ms on a cache hit.

The 13.4 s render is now dominated by Quarto/knitr start-up and plotting, not by any recomputation.
A cache **miss** (a pair not yet primed, or new runs) still pays the ~30 s once and then caches it;
`scripts/09_perf_precompute.R` primes the view artefacts for every run and the cache for every pair
the report tabulates (`report_pairs()`), so a fresh checkout renders fast after one backfill.

## Reproducibility (P4)

The performance work must not change a single number — it only moves computation into precomputed
files and a cache. `scripts/10_report_repro_check.R` compares every table cell of the report rendered
**before** (committed baseline) and **after** the change:

```
tables: before=11 after=11
REPRO_RESULT IDENTICAL  (0 differences across 11 compared tables)
```

The paired cache is written at `digits = 10` (faithful to the raw double), and the report's
per-division/confusion tables are still computed inline from the parquet, so the report is byte-for-byte
identical in its numbers. Plots (base64 images) are not compared; only table content.

## Reproducing the measurements

```sh
Rscript scripts/09_perf_precompute.R          # backfill view artefacts + prime the paired cache
Rscript scripts/10_report_repro_check.R before.html after.html   # P4 table-identity check
```
Run folders and the `runs/paired_cache/` directory are gitignored (regenerable); the report reads them
at render time.
