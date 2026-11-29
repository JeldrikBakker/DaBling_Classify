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

# ---- the environment record (reviewer, task 16 part B, decision 4) -------------------------------------------------------
# What a floating-point shift between platforms is traced back to: CPU model, OS, R, the compiler R builds packages with
# (and its flags), the C library, the BLAS / LAPACK in use. Written into every run folder as environment.json and kept
# with every regression reference; computed once per R session (it shells out). Fields that a platform cannot give are NA.
.env_cache <- new.env()
.sys1 <- function(cmd, args = character()) { o <- tryCatch(suppressWarnings(system2(cmd, args, stdout = TRUE, stderr = TRUE)), error = function(e) character())
  o <- trimws(o[nzchar(trimws(o))]); if (length(o)) o[1] else NA_character_ }
environment_fingerprint <- function() {
  if (!is.null(.env_cache$fp)) return(.env_cache$fp)
  si <- utils::sessionInfo(); win <- identical(.Platform$OS.type, "windows")
  rcmd <- file.path(R.home("bin"), if (win) "R.exe" else "R")
  cc <- .sys1(rcmd, c("CMD", "config", "CC")); cxx <- .sys1(rcmd, c("CMD", "config", "CXX"))
  cpu <- if (win) .sys1("powershell", c("-NoProfile", "-Command", "(Get-CimInstance Win32_Processor).Name")) else {
    l <- tryCatch(readLines("/proc/cpuinfo", warn = FALSE), error = function(e) character())
    m <- grep("^model name", l, value = TRUE); if (length(m)) trimws(sub("^[^:]*:", "", m[1])) else .sys1("sysctl", c("-n", "machdep.cpu.brand_string")) }
  ram <- if (win) NA_real_ else { l <- tryCatch(readLines("/proc/meminfo", n = 1L, warn = FALSE), error = function(e) "")
    v <- suppressWarnings(as.numeric(gsub("[^0-9]", "", l))); if (is.na(v)) NA_real_ else round(v / 1024^2, 1) }
  fp <- list(cpu_model = cpu, logical_processors = parallel::detectCores(logical = TRUE), ram_gb = ram,
             os = si$running %||% NA_character_, platform = R.version$platform, r_version = as.character(getRversion()),
             compiler = list(cc = cc, cc_version = if (is.na(cc)) NA_character_ else .sys1(strsplit(cc, " ")[[1]][1], "--version"),
                             cxx = cxx, cflags = .sys1(rcmd, c("CMD", "config", "CFLAGS")), cxxflags = .sys1(rcmd, c("CMD", "config", "CXXFLAGS"))),
             libc = if (win) NA_character_ else .sys1("getconf", "GNU_LIBC_VERSION"),
             blas = si$BLAS %||% NA_character_, lapack = si$LAPACK %||% NA_character_,
             lapack_version = tryCatch(La_version(), error = function(e) NA_character_),
             locale = Sys.getlocale("LC_COLLATE"))
  .env_cache$fp <- fp; fp
}

# run_id (task 16 part B): resume an interrupted run under its own id -- the folder exists and has no summary.json; it
# is written again from the start (its ABORTED marker removed), so a resumed promotion stays ONE run, counted once.
start_run <- function(cfg, method = NA_character_, mode = "full", label = NULL, run_id = NULL) {
  root <- cfg$.root
  if (!is.null(run_id)) {
    dir <- file.path(root, "runs", run_id)
    if (!dir.exists(dir) || file.exists(file.path(dir, "summary.json"))) stop("RUN: ", run_id, " is not an interrupted run folder (missing, or finished)", call. = FALSE)
    m <- tryCatch(jsonlite::read_json(file.path(dir, "run_meta.json")), error = function(e) list())
    if (!identical(m$method %||% NA_character_, method %||% NA_character_)) stop("RUN: ", run_id, " was a run of ", m$method %||% "?", ", not of ", method, call. = FALSE)
    unlink(file.path(dir, "ABORTED")); id <- run_id
  } else {
    id <- paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_",
                 substr(digest::digest(list(Sys.time(), runif(1))), 1, 6))
    dir <- file.path(root, "runs", id)
  }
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
  jsonlite::write_json(environment_fingerprint(), file.path(dir, "environment.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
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
  # a resumed run (task 16 part B) reads the test set again under the SAME run id: that read is already in the log -> once
  if (file.exists(p) && any(vapply(grep(rec$run_id, readLines(p, warn = FALSE), fixed = TRUE, value = TRUE), function(x) { j <- tryCatch(jsonlite::fromJSON(x), error = function(e) NULL)
        !is.null(j) && identical(j$run_id, rec$run_id) && identical(j$scope, rec$scope) && identical(j$what %||% NA, rec$what %||% NA) }, TRUE)))
    { if (exists("job_test_kill_point", mode = "function")) job_test_kill_point("lockbox_logged"); return(invisible(p)) }
  con <- file(p, open = "a", encoding = "UTF-8"); on.exit(close(con))
  writeLines(line, con); close(con); on.exit()
  if (exists("job_test_kill_point", mode = "function")) job_test_kill_point("lockbox_logged")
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
