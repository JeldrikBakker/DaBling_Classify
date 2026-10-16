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

# ---- pid file: the one live GUI job app-wide (runs/gui_job.pid) ----
# Lines: pid, action, since, process create time (to tell a recycled pid from the real job), job dir.
# The job manager (R/jobs.R) writes it; the same job also drops a job.pid into the run folder it produces.
.pidfile <- function(root) file.path(root, "runs", "gui_job.pid")

.proc_create_time <- function(pid) tryCatch(format(as.numeric(ps::ps_create_time(ps::ps_handle(pid))), nsmall = 3),
                                            error = function(e) NA_character_)
.proc_alive <- function(pid, create_time = NA_character_) {
  h <- tryCatch(ps::ps_handle(as.integer(pid)), error = function(e) NULL)
  if (is.null(h) || !isTRUE(tryCatch(ps::ps_is_running(h), error = function(e) FALSE))) return(FALSE)
  if (is.na(create_time) || !nzchar(create_time)) return(TRUE)
  ct <- tryCatch(format(as.numeric(ps::ps_create_time(h)), nsmall = 3), error = function(e) NA_character_)
  is.na(ct) || identical(ct, create_time)
}

# Record the current live job (a callr process pid + action + start time) app-wide.
write_job_pid <- function(root, pid, action = "job", job_dir = "") {
  dir.create(dirname(.pidfile(root)), showWarnings = FALSE, recursive = TRUE)
  writeLines(c(as.character(pid), action, format(Sys.time()), .proc_create_time(pid) %||% "", job_dir), .pidfile(root))
}

# Shared app-wide single-job helper used by the GUI modules and the job manager. `job` is a
# reactiveValues (app) or an environment (tests) with a `proc` field.
job_busy <- function(job) {
  p <- job$proc; !is.null(p) && isTRUE(tryCatch(p$is_alive(), error = function(e) FALSE))
}
clear_job_pid <- function(root) { f <- .pidfile(root); if (file.exists(f)) unlink(f) }

# Is a job from a previous session still alive? Returns NULL, or a list(pid, action, since, alive, job_dir).
# Works on every platform (ps), and compares the process create time so a recycled pid is not mistaken for the job.
find_live_job <- function(root) {
  f <- .pidfile(root); if (!file.exists(f)) return(NULL)
  ln <- readLines(f, warn = FALSE); pid <- suppressWarnings(as.integer(ln[1]))
  if (is.na(pid)) return(NULL)
  list(pid = pid, action = ln[2] %||% "job", since = ln[3] %||% "", job_dir = ln[5] %||% "",
       alive = .proc_alive(pid, ln[4] %||% NA_character_))
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
