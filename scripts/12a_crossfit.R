# scripts/12a_crossfit.R -- out-of-fold scores on the train split (task 12 part A): the score source for targeted train
# batches (uncertainty, disagreement). Folds by unit, stratified by label; the test split is never read (no lockbox use).
#
#   Rscript scripts/12a_crossfit.R --config config/norway_nace.yml --method M0b_tfidf_logreg [--folds 2] [--seed 1] [--sample 10000 | --full]
#
# Output: runs/crossfit/<id>/ (scores.parquet, manifest.json with timings).

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
sample_n <- if ("--full" %in% args) NULL else as.integer(flag("sample", "10000"))
r <- crossfit_run(cfg, root, flag("method", "M0b_tfidf_logreg"), folds = as.integer(flag("folds", "2")), seed = as.integer(flag("seed", "1")), sample_n = sample_n)
m <- r$manifest
cat(sprintf("crossfit %s: method %s, %d folds by unit, %d records / %d units%s, %.0f s (per fold: %s) -> %s\n", m$id, m$method, m$folds, m$records, m$units,
            if (is.null(sample_n)) "" else sprintf(" [sample %d]", sample_n), m$total_seconds, paste(round(unlist(m$seconds_per_fold)), collapse = ", "), r$dir))
