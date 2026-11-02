# R/runs.R -- run registry + reproducibility record + test-set access counter.
# Every run folder captures config, seed, git commit, sessionInfo, hardware fingerprint,
# per-stage timings and LLM stats. Every read of the test set (subsample or full) is
# appended to runs/lockbox_access.jsonl -- the evaluation counter from the plan.

suppressMessages({library(jsonlite); library(data.table)})

.git_commit <- function(root) {
  out <- tryCatch(system2("git", c("-C", root, "rev-parse", "HEAD"),
                          stdout = TRUE, stderr = TRUE), error = function(e) NA_character_)
  if (length(out) >= 1 && grepl("^[0-9a-f]{7,}", out[1])) out[1] else NA_character_
}

start_run <- function(cfg, method = NA_character_, mode = "full", label = NULL) {
  root <- cfg$.root
  id <- paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_",
               substr(digest::digest(list(Sys.time(), runif(1))), 1, 6))
  dir <- file.path(root, "runs", id)
  dir.create(dir, showWarnings = FALSE, recursive = TRUE)

  # write the config, dropping transient dot-prefixed fields (.root, .path, .tuning, ...)
  yaml::write_yaml(cfg[!grepl("^\\.", names(cfg))], file.path(dir, "config.yml"))
  writeLines(jsonlite::toJSON(list(method = method, mode = mode, label = label,
                                   seed = cfg$run$seed, config_path = cfg$.path,
                                   git_commit = .git_commit(root),
                                   started = as.character(Sys.time())),
                              auto_unbox = TRUE, pretty = TRUE),
             file.path(dir, "run_meta.json"))
  writeLines(utils::capture.output(utils::sessionInfo()), file.path(dir, "session_info.txt"))
  hw <- file.path(root, "runs", "hardware.json")
  if (file.exists(hw)) file.copy(hw, file.path(dir, "hardware.json"), overwrite = TRUE)

  env <- new.env(parent = emptyenv())
  env$id <- id; env$dir <- dir; env$root <- root; env$method <- method; env$mode <- mode
  env$stages <- list(); env$llm <- NULL
  if (exists("job_note_run", mode = "function")) job_note_run(dir)   # GUI job: tell the job manager which run folder this is (no-op elsewhere)
  env
}

log_stage <- function(run, name, seconds) {
  run$stages[[length(run$stages) + 1L]] <- list(stage = name, seconds = as.numeric(seconds))
  if (exists("job_progress", mode = "function")) job_progress(stage = paste0(run$method, ": ", name, " done"))   # no-op outside a GUI job
  invisible(run)
}

log_llm <- function(run, stats) { run$llm <- stats; invisible(run) }

# Test-set access counter (the "lockbox"): call on every predict/metrics read of test.
# Regression-gate runs (scope "regression", `what` keeps the original scope) are logged but do not count
# towards the evaluation counter (rv_lockbox ignores them): reproducing a known result is not a new look at test.
log_test_access <- function(run, method, scope, regression = FALSE, promote = NULL, reason = NULL) {
  rec <- list(run_id = run$id, method = method, scope = if (isTRUE(regression)) "regression" else if (!is.null(promote)) "promotion" else scope,
              date = as.character(Sys.time()))
  if (isTRUE(regression) || !is.null(promote)) rec$what <- scope
  if (!is.null(promote)) rec$reason <- promote
  if (is.null(promote) && !is.null(reason)) rec$reason <- reason              # e.g. scope "audit-validation" (task 12 part D), counted
  line <- jsonlite::toJSON(rec, auto_unbox = TRUE)
  p <- file.path(run$root, "runs", "lockbox_access.jsonl")
  con <- file(p, open = "a", encoding = "UTF-8"); on.exit(close(con))
  writeLines(line, con)
  invisible(p)
}

finish_run <- function(run, extra = list()) {
  summary <- c(list(
    id = run$id, method = run$method, mode = run$mode,
    finished = as.character(Sys.time()),
    stages = run$stages,
    total_seconds = sum(vapply(run$stages, function(s) s$seconds, numeric(1))),
    llm = run$llm
  ), extra)
  writeLines(jsonlite::toJSON(summary, auto_unbox = TRUE, pretty = TRUE, null = "null"),
             file.path(run$dir, "summary.json"))
  # P1: precompute the small per-view artefacts (per_division/confusion_top20/strata/coverage/
  # reliability/block00.json) so the GUI panels and report read files instead of re-deriving views.
  # Guarded: report_views is loaded by load_engine (GUI, CLI, report); a no-op on non-benchmark runs.
  if (exists("build_run_views")) try(build_run_views(run$dir), silent = TRUE)
  invisible(file.path(run$dir, "summary.json"))
}
