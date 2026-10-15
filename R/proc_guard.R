# R/proc_guard.R -- background-job hygiene for the GUI. A GUI benchmark/enrichment run happens in a
# callr background process; if the app crashes or is restarted while one is running, that process is
# orphaned and its run folder is left half-written. These helpers (1) mark half-written run folders
# ABORTED, and (2) track the live job with a pid file so the app can, at start, detect a job still
# running from a previous session. No side effects at source time.

# A run folder is "incomplete" when finish_run() never wrote its summary.json.
run_incomplete <- function(dir) {
  file.exists(file.path(dir, "eval_docs.parquet")) == FALSE &&  # started but no metrics either
    !file.exists(file.path(dir, "summary.json"))
}

# Mark every run folder that has neither summary.json nor an ABORTED marker as ABORTED. Returns the
# ids marked. Use after killing orphaned jobs, and at app start.
abort_incomplete_runs <- function(root = ".", reason = "incomplete (no summary.json)") {
  dirs <- list.dirs(file.path(root, "runs"), recursive = FALSE)
  dirs <- dirs[grepl("/[0-9]{8}_[0-9]{6}_", dirs)]              # timestamped run folders only
  marked <- character()
  for (d in dirs) {
    if (!file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED"))) {
      writeLines(paste0("aborted: ", reason, " at ", format(Sys.time())), file.path(d, "ABORTED"))
      marked <- c(marked, basename(d))
    }
  }
  marked
}

# ---- pid file: one per active GUI job, written into the run folder it is producing ----
.pidfile <- function(root) file.path(root, "runs", "gui_job.pid")

# Record the current live job (a callr process pid + action + start time) app-wide.
write_job_pid <- function(root, pid, action = "job") {
  writeLines(c(as.character(pid), action, format(Sys.time())), .pidfile(root))
}

# Shared app-wide single-job helpers used by the GUI modules. `job` is a reactiveValues with
# fields proc/action/since. job_busy() is TRUE while the one job runs; job_start() records it.
job_busy <- function(job) {
  p <- job$proc; !is.null(p) && isTRUE(tryCatch(p$is_alive(), error = function(e) FALSE))
}
job_start <- function(job, root, proc, action) {
  job$proc <- proc; job$action <- action; job$since <- Sys.time()
  tryCatch(write_job_pid(root, proc$get_pid(), action), error = function(e) NULL)
  invisible(proc)
}
clear_job_pid <- function(root) { f <- .pidfile(root); if (file.exists(f)) unlink(f) }

# Is a job from a previous session still alive? Returns NULL, or a list(pid, action, since, alive).
find_live_job <- function(root) {
  f <- .pidfile(root); if (!file.exists(f)) return(NULL)
  ln <- readLines(f, warn = FALSE); pid <- suppressWarnings(as.integer(ln[1]))
  if (is.na(pid)) return(NULL)
  alive <- tryCatch(pid %in% as.integer(system2("tasklist", c("/FI", paste0("PID eq ", pid), "/NH", "/FO", "CSV"),
             stdout = TRUE, stderr = FALSE) |> (\(x) regmatches(x, regexpr("\"[0-9]+\"", x)))() |>
             gsub(pattern = "\"", replacement = "")), error = function(e) FALSE)
  list(pid = pid, action = ln[2] %||% "job", since = ln[3] %||% "", alive = isTRUE(alive))
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
