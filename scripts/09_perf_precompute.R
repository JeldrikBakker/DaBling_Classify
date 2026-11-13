# scripts/09_perf_precompute.R -- dashboard/report performance backfill (tasks P1 + P2).
#   P1: write the small precomputed per-view artefacts (per_division/confusion_top20/strata/
#       coverage_curve/reliability/block00.json) into every run folder, so the GUI panels and the
#       report read files instead of re-deriving views from the raw predictions.
#   P2: prime the paired-bootstrap cache (runs/paired_cache/<hash>.json) for exactly the pairs the
#       benchmark report tabulates (report_pairs()), so a render reads the cache instead of running
#       32 bootstraps (~30 s each) live.
#   P3 (task 15 part B): the per-class record / unique-text counts of every project's stored train units
#       (units_class_counts_write; the Classes screen reads them instead of joining the unit tables). The units step
#       writes them itself from now on; P3 backfills unit tables built before.
# Idempotent: safe to re-run. Usage:  Rscript scripts/09_perf_precompute.R [--class-counts]   (--class-counts: P3 only)
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
source("R/load_engine.R"); root <- load_engine()
only_p3 <- "--class-counts" %in% commandArgs(TRUE)

cat("== P3: per-class counts of the stored train units ==\n")
for (f in list.files(file.path(root, "config"), pattern = "\\.yml$", full.names = TRUE)) {
  if (basename(f) %in% c("schema.yml", "example.yml")) next
  cfg <- tryCatch(load_config(path = f, root = root), error = function(e) NULL); if (is.null(cfg) || is.null(cfg$paths$train)) next
  x <- tryCatch(units_class_counts_write(cfg, root), error = function(e) { message("  ! ", basename(f), ": ", conditionMessage(e)); NULL })
  cat(sprintf("  %s: %s\n", basename(f), if (is.null(x)) "no stored units with labels" else sprintf("%d classes", nrow(x))))
}
if (only_p3) quit(save = "no")

cat("== P1: per-run view artefacts ==\n")
all_runs <- list.dirs(file.path(root, "runs"), recursive = FALSE)
all_runs <- all_runs[file.exists(file.path(all_runs, "eval_metrics.json"))]
n_view <- 0L
for (d in all_runs) {
  w <- build_run_views(d, overwrite = TRUE)   # rebuild so old partial artefacts are refreshed
  if (length(w)) n_view <- n_view + 1L
  cat(sprintf("  %s -> %s\n", basename(d), paste(w, collapse = ", ")))
}
cat(sprintf("P1: wrote view artefacts for %d/%d runs.\n\n", n_view, length(all_runs)))

cat("== P2: paired-bootstrap cache (report pairs) ==\n")
run_dirs <- resolve_report_runs(root)
idx <- report_run_index(run_dirs); info <- idx$info; find <- idx$find
valid <- tryCatch(fromJSON(file.path(run_dirs[1], "eval_metrics.json"))$overall$valid_divisions,
                  error = function(e) NULL)
n_ok <- 0L; n_skip <- 0L
for (spec in report_pairs()) {
  ia <- find(spec[1], spec[2]); ib <- find(spec[3], spec[4]); metric <- spec[5]
  if (is.na(ia) || is.na(ib)) { n_skip <- n_skip + 1L; next }
  r <- tryCatch(cached_paired_bootstrap(info[[ia]]$dir, info[[ib]]$dir, metric = metric,
                                        valid_divisions = valid, B = 1000L, seed = 1L, root = root),
                error = function(e) { message("  ! ", conditionMessage(e)); NULL })
  if (!is.null(r)) { n_ok <- n_ok + 1L
    cat(sprintf("  %s/%s vs %s/%s [%s]: diff=%.4f\n", spec[1], spec[2], spec[3], spec[4], metric, r$estimate)) }
}
cat(sprintf("P2: %d pairs cached, %d skipped (run absent). Cache dir: %s\n",
            n_ok, n_skip, file.path(root, "runs", "paired_cache")))
