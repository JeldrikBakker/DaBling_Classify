# scripts/01b_units.R -- the data step of task 10 part B: build and store the unique-text tables (units) of a
# project's train and test file, with a manifest (counts, content hashes, file sha256, mapping hash, overlap).
# Writes data/processed/<project>/units/ only. The harness builds the same tables in memory and refuses to run
# when a stored table for the same file content differs from its own build (D-D5).
#
# Usage: Rscript scripts/01b_units.R [--config config/norway_nace.yml] [--sample N]
#   --sample N  builds from N random records of each file into a throw-away folder (development; nothing stored
#               under data/processed/), so the step runs in seconds.
root <- getwd(); while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root); source("R/load_engine.R"); suppressWarnings(load_engine(root))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- which(args == paste0("--", n)); if (length(i)) args[i + 1] else d }
cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
n <- flag("sample")
if (!is.null(n)) {
  tmp <- tempfile("units_sample"); dir.create(tmp); set.seed(cfg$run$seed)
  for (r in c("train", "test")) { d <- arrow::read_parquet(proj_path(root, cfg$paths[[r]])); d <- d[sample(nrow(d), min(nrow(d), as.integer(n))), ]
    f <- file.path(tmp, paste0(r, ".parquet")); arrow::write_parquet(d, f); cfg$paths[[r]] <- f }
  cfg$paths$processed <- file.path(tmp, "processed")
}
t0 <- proc.time()[["elapsed"]]
man <- units_write_project(cfg, root, progress = function(m) cat(m, "\n"))
for (r in names(man$sets)) { s <- man$sets[[r]]
  cat(sprintf("%-5s %s records -> %s units; %s unique texts (non-blank records %s, blank %s)\n", r,
              format(s$records, big.mark = ","), format(s$units, big.mark = ","), format(s$unique_texts, big.mark = ","),
              format(s$nonblank_records, big.mark = ","), format(s$blank_records, big.mark = ","))) }
if (!is.null(man$overlap_test_in_train)) cat(sprintf("test records whose text occurs in train: %s of %s (%.1f%%)\n",
  format(man$overlap_test_in_train$test_records_seen, big.mark = ","), format(man$overlap_test_in_train$test_records, big.mark = ","),
  100 * man$overlap_test_in_train$share))
cat(sprintf("written to %s in %.1f s\n", units_project_dir(cfg, root), proc.time()[["elapsed"]] - t0))
