# scripts/02_harness.R -- CLI wrapper over the shared benchmark core (R/run_benchmark.R). The GUI
# (gui_run_benchmark) calls the SAME run_benchmark(), so CLI and GUI cannot drift apart (guarded by
# tests/testthat/test-gui-parity.R). Division "00" is excluded from truth and training labels (D-B7).
# Usage: Rscript scripts/02_harness.R --method M0b_tfidf_logreg --full
#        Rscript scripts/02_harness.R --method M1_stem_maxcode --text-variant activity --sample 8000
#        Rscript scripts/02_harness.R --method M2a_full_maxcode --predict-text enriched_kw --full
#        Rscript scripts/02_harness.R --config config/esco_isco.yml --method M0b_tfidf_logreg --full --regression
# Lockbox: --full needs either --regression (only for methods in tests/reference) or --promote "<reason>" (counted, logged).
# Flags: --m3-thread N (fastText threads), --regression (gate run, not counted in the lockbox), --promote "<reason>", --splits-version <v>, --regenerate-splits <v>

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
promote <- getflag("promote", NULL)      # a full run that is not a gate regression is a promotion: the reason is logged
text_variant <- getflag("text-variant", NULL)      # NULL: the project's text.default_variant (run_benchmark), never a dataset literal
predict_text <- getflag("predict-text", NA_character_)
mode <- if ("--full" %in% args) "full" else "sample"
regression <- "--regression" %in% args            # gate run: logged as scope "regression", not counted in the lockbox
m3_thread <- getflag("m3-thread")                # fastText threads (the regression gate uses 1: deterministic)
splits_version <- getflag("splits-version")      # read a versioned split set instead of the canonical one
sn <- getflag("sample"); sample_n <- if (!is.null(sn)) as.integer(sn) else NA_integer_
if ("--sample" %in% args || !is.na(sample_n)) mode <- "sample"
if (mode == "sample" && is.na(sample_n)) sample_n <- 10000L

cfg <- if (!is.null(getflag("config"))) load_config(path = file.path(root, getflag("config")), root = root) else load_config()
invisible(plugins_load(getwd()))      # part D3: user-added methods in methods/ (validated on the fixture, cached by file hash)
if (!is.null(m3_thread)) { cfg$m3 <- cfg$m3 %||% list(); cfg$m3$thread <- as.integer(m3_thread) }
if ("--keep-model" %in% args) cfg$.keep_model <- TRUE      # part D1 rule: the fastText model is kept only on request or for a promotion
rv <- getflag("regenerate-splits")
if (!is.null(rv)) {                              # explicit, creates a NEW version, never touches the canonical splits
  r <- regenerate_splits(cfg, rv); cat(sprintf("new splits version %s: train=%d dev=%d test=%d subsample n=%d\n  -> %s\n  run with --splits-version %s\n",
      rv, r$counts$train, r$counts$dev, r$counts$test, r$subsample_n, r$dir, rv)); quit(status = 0)
}
run_benchmark(cfg, method_id = method_id, text_variant = text_variant, mode = mode,
              sample_n = sample_n, predict_text = predict_text, root = root,
              regression = regression, splits_version = splits_version, promote = promote)
