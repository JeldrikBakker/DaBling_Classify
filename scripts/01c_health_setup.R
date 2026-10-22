# scripts/01c_health_setup.R -- screen 1 headless (task 10 part D): the data health check, optional Setup fixes (a new
# split version), and the reproduction check of the canonical sealed splits (task item 18).
#
# Usage:
#   Rscript scripts/01c_health_setup.R --config config/norway_nace.yml                     # health check -> data/processed/<project>/health/
#   Rscript scripts/01c_health_setup.R --config ... --reproduce                            # item 18: default path vs sealed splits (exit 1 on any difference)
#   Rscript scripts/01c_health_setup.R --config ... --fixes groupwise,eval_sample --min-per-class 200 --eval-target 10000
#   --sample N  runs the health check on N random records per file in a scratch copy (development; nothing stored)
root <- getwd(); while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root); source("R/load_engine.R"); suppressWarnings(load_engine(root))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- which(args == paste0("--", n)); if (length(i)) args[i + 1] else d }
cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
if ("--reproduce" %in% args) {
  r <- setup_reproduce_canonical(cfg, root); print(r)
  cat(if (all(r$identical)) "REPRODUCED: the default path of screen 1 gives the sealed splits byte-identically\n" else "DIFFERENT\n")
  quit(status = if (all(r$identical)) 0L else 1L)
}
if (!is.null(flag("fixes"))) {
  r <- setup_apply(cfg, root, strsplit(flag("fixes"), ",")[[1]],
                   Filter(Negate(is.null), list(min_per_class = flag("min-per-class"), eval_target = flag("eval-target"), cutoff = flag("cutoff"))),
                   progress = function(m) cat(m, "\n"))
  cat(sprintf("version %s written: %s\n", r$name, r$dir)); str(r$diff$sets); quit(status = 0L)
}
n <- flag("sample")
if (!is.null(n)) {
  tmp <- tempfile("health_sample"); dir.create(tmp); set.seed(cfg$run$seed)
  for (r in c("train", "test")) { d <- arrow::read_parquet(proj_path(root, cfg$paths[[r]])); d <- d[sample(nrow(d), min(nrow(d), as.integer(n))), ]
    f <- file.path(tmp, paste0(r, ".parquet")); arrow::write_parquet(d, f); cfg$paths[[r]] <- f }
  cfg$files <- NULL; cfg$paths$processed <- file.path(tmp, "processed")
}
t0 <- proc.time()[["elapsed"]]
h <- health_run(cfg, root, progress = function(m, f = NULL) cat(m, "\n"))
for (f in h$flags) cat(sprintf("[%-5s] %s  %s\n", f$level, f$id, paste(unlist(f$params), collapse = " | ")))
cat(sprintf("health check: %.1f s -> %s\n", proc.time()[["elapsed"]] - t0, health_dir(cfg, root)))
