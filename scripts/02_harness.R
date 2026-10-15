# scripts/02_harness.R -- CLI wrapper over the shared benchmark core (R/run_benchmark.R). The GUI
# (gui_run_benchmark) calls the SAME run_benchmark(), so CLI and GUI cannot drift apart (guarded by
# tests/testthat/test-gui-parity.R). Division "00" is excluded from truth and training labels (D-B7).
# Usage: Rscript scripts/02_harness.R --method M0b_tfidf_logreg --full
#        Rscript scripts/02_harness.R --method M1_stem_maxcode --text-variant activity --sample 8000
#        Rscript scripts/02_harness.R --method M2a_full_maxcode --predict-text enriched_kw --full

suppressMessages({library(arrow); library(data.table)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/load_engine.R"); load_engine(root)   # one explicit load order (shared with the GUI)
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- args ----
args <- commandArgs(trailingOnly = TRUE)
getflag <- function(name, default = NULL) {
  i <- which(args == paste0("--", name)); if (length(i)) return(args[i + 1])
  kv <- grep(paste0("^--", name, "="), args, value = TRUE)
  if (length(kv)) sub(paste0("^--", name, "="), "", kv[1]) else default
}
method_id <- getflag("method", "M0a_majority")
text_variant <- getflag("text-variant", "activity_purpose")
predict_text <- getflag("predict-text", NA_character_)
mode <- if ("--full" %in% args) "full" else "sample"
sn <- getflag("sample"); sample_n <- if (!is.null(sn)) as.integer(sn) else NA_integer_
if ("--sample" %in% args || !is.na(sample_n)) mode <- "sample"
if (mode == "sample" && is.na(sample_n)) sample_n <- 10000L

cfg <- load_config()
run_benchmark(cfg, method_id = method_id, text_variant = text_variant, mode = mode,
              sample_n = sample_n, predict_text = predict_text, root = root)
