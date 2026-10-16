# R/jobs.R -- the job manager: ONE background job at a time, app-wide (v2 rule 7).
#
# A job runs in a callr background process. The parent (the app, or a test) holds a `job` object (a
# shiny reactiveValues or a plain environment from job_new()); the child reports through files, so
# nothing here needs shiny:
#   runs/jobs/<id>/status.json   stage / progress / run folder noted by the child (job_progress, job_note_run)
#   runs/gui_job.pid             the live job app-wide (pid, action, start, process create time, job dir)
#   <run folder>/job.pid         dropped by the child into the run folder it produces
# Cancel kills the process tree and writes an `ABORTED` marker into the run folder; on the next start
# job_find_orphan() detects a job that outlived its session (offer: wait / terminate).
# Child-side helpers (job_progress, job_note_run) are no-ops outside a job, so scripts are unaffected.
# No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- the job object --------------------------------------------------------------------------
job_new <- function() {
  e <- new.env(parent = emptyenv())
  e$proc <- NULL; e$action <- ""; e$owner <- ""; e$since <- NULL; e$job_dir <- NULL; e$status_file <- NULL
  e$state <- "idle"            # idle | running | finished | failed | cancelled
  e$logs <- list()             # output lines per owner (a module shows its own log)
  e$result <- NULL; e$exit_status <- NA_integer_; e$tick <- 0L
  e
}

.job_busy_condition <- function(action) structure(class = c("wb_job_busy", "error", "condition"),
  list(message = paste("A job is already running:", action), call = NULL))

# ---- status file (child writes, parent reads) ------------------------------------------------
.status_read <- function(f) {
  if (is.null(f) || !file.exists(f)) return(list())
  tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) list())
}
.status_write <- function(f, x) {
  tmp <- paste0(f, ".tmp")
  jsonlite::write_json(x, tmp, auto_unbox = TRUE, null = "null", na = "null")
  file.rename(tmp, f)                                   # atomic enough: the reader never sees half a file
  invisible(f)
}

# CHILD side: report stage and/or progress (0..1, NA = unknown). No-op when not running inside a job.
job_progress <- function(stage = NULL, progress = NULL, note = NULL) {
  f <- Sys.getenv("WB_JOB_STATUS", "")
  if (!nzchar(f)) return(invisible(FALSE))
  s <- .status_read(f)
  if (!is.null(stage)) s$stage <- stage
  if (!is.null(progress)) s$progress <- progress
  if (!is.null(note)) s$note <- note
  s$updated <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")
  .status_write(f, s); invisible(TRUE)
}

# CHILD side: the job is producing this run folder -> note it and drop a job.pid inside it.
job_note_run <- function(run_dir) {
  f <- Sys.getenv("WB_JOB_STATUS", "")
  if (!nzchar(f)) return(invisible(FALSE))
  s <- .status_read(f); s$run_dir <- c(s$run_dir[!is.na(s$run_dir)], run_dir); .status_write(f, s)
  tryCatch(writeLines(c(as.character(Sys.getpid()), s$action %||% "job"), file.path(run_dir, "job.pid")), error = function(e) NULL)
  invisible(TRUE)
}

.job_child <- function(fn, args, status, root) {
  Sys.setenv(WB_JOB_STATUS = status, WB_JOB_ROOT = root)
  do.call(fn, args)
}

# ---- start ----------------------------------------------------------------------------------
# Run `fn(args)` in a background process. Refuses (error class wb_job_busy) while another job runs.
job_run <- function(job, root, action, fn, args = list(), owner = action, env = character()) {
  if (job_busy(job)) stop(.job_busy_condition(job$action))
  id <- paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_", substr(digest::digest(runif(1)), 1, 6))
  jd <- file.path(root, "runs", "jobs", id); dir.create(jd, recursive = TRUE, showWarnings = FALSE)
  sf <- file.path(jd, "status.json")
  .status_write(sf, list(action = action, owner = owner, stage = "starting", progress = NA,
                         started = format(Sys.time(), "%Y-%m-%d %H:%M:%S")))
  # `env`: extra environment variables for the child ONLY (e.g. a dashboard API key); never written to a file or the status
  p <- callr::r_bg(.job_child, args = list(fn = fn, args = args, status = sf, root = root),
                   supervise = TRUE, package = FALSE, stdout = "|", stderr = "2>&1", env = c(callr::rcmd_safe_env(), env))
  job$proc <- p; job$action <- action; job$owner <- owner; job$since <- Sys.time()
  job$job_dir <- jd; job$status_file <- sf; job$state <- "running"; job$result <- NULL
  job$exit_status <- NA_integer_; job$logs[[owner]] <- character()
  tryCatch(write_job_pid(root, p$get_pid(), action, jd), error = function(e) NULL)
  invisible(p)
}

# ---- poll (call from a timer): collect output, detect the end ---------------------------------
job_poll <- function(job, root = NULL) {
  p <- job$proc
  if (is.null(p)) return(invisible(job$state))
  new <- tryCatch(p$read_output_lines(), error = function(e) character())
  if (length(new)) job$logs[[job$owner]] <- c(job$logs[[job$owner]] %||% character(), new)
  if (!p$is_alive() && identical(job$state, "running")) {
    code <- tryCatch(p$get_exit_status(), error = function(e) NA_integer_)
    rest <- tryCatch(p$read_output_lines(), error = function(e) character())
    if (length(rest)) job$logs[[job$owner]] <- c(job$logs[[job$owner]], rest)
    res <- tryCatch(p$get_result(), error = function(e) e)
    failed <- inherits(res, "error") || !identical(code, 0L)
    if (inherits(res, "error")) job$logs[[job$owner]] <- c(job$logs[[job$owner]], paste("*** job failed:", conditionMessage(res)))
    job$result <- if (inherits(res, "error")) NULL else res
    job$exit_status <- code; job$state <- if (failed) "failed" else "finished"
    if (failed) .job_mark_aborted(job, "job failed")
    .job_cleanup(job, root)
  }
  job$tick <- (job$tick %||% 0L) + 1L
  invisible(job$state)
}

# Everything the UI shows in the status bar.
job_status <- function(job) {
  s <- .status_read(job$status_file)
  busy <- job_busy(job)
  elapsed <- if (!is.null(job$since)) as.numeric(difftime(Sys.time(), job$since, units = "secs")) else NA_real_
  prog <- suppressWarnings(as.numeric(s$progress %||% NA)); if (length(prog) != 1L) prog <- NA_real_
  eta <- if (busy && !is.na(prog) && prog > 0.02 && prog < 1) elapsed * (1 - prog) / prog else NA_real_
  list(state = job$state, busy = busy, action = job$action, owner = job$owner, stage = s$stage %||% "",
       progress = prog, elapsed_s = elapsed, eta_s = eta, note = s$note %||% "",
       run_dir = s$run_dir %||% character(), log = job$logs[[job$owner %||% ""]] %||% character())
}

job_result <- function(job) job$result

# ---- cancel ---------------------------------------------------------------------------------
# Kill the whole process tree, write ABORTED into the run folder(s), clear the pid files.
job_cancel <- function(job, root = NULL) {
  p <- job$proc
  if (is.null(p) || !isTRUE(tryCatch(p$is_alive(), error = function(e) FALSE))) return(invisible(FALSE))
  tryCatch(p$kill_tree(), error = function(e) tryCatch(p$kill(), error = function(e) NULL))
  tryCatch(p$wait(5000), error = function(e) NULL)
  tryCatch({ new <- p$read_output_lines(); if (length(new)) job$logs[[job$owner]] <- c(job$logs[[job$owner]], new) },
           error = function(e) NULL)
  job$logs[[job$owner]] <- c(job$logs[[job$owner]] %||% character(), "*** cancelled ***")
  .job_mark_aborted(job, "cancelled by user")
  job$state <- "cancelled"; job$exit_status <- NA_integer_
  .job_cleanup(job, root); job$tick <- (job$tick %||% 0L) + 1L
  invisible(TRUE)
}

.job_run_dirs <- function(job) {
  s <- .status_read(job$status_file); d <- as.character(s$run_dir %||% character()); d[!is.na(d) & dir.exists(d)]
}
.job_mark_aborted <- function(job, reason) {
  for (d in .job_run_dirs(job))
    if (!file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED")))
      writeLines(paste0("aborted: ", reason, " at ", format(Sys.time())), file.path(d, "ABORTED"))
}
.job_cleanup <- function(job, root = NULL) {
  for (d in .job_run_dirs(job)) { f <- file.path(d, "job.pid"); if (file.exists(f)) unlink(f) }
  if (is.null(root) && !is.null(job$job_dir)) root <- dirname(dirname(dirname(job$job_dir)))
  if (!is.null(root)) clear_job_pid(root)
}

# ---- restart detection ------------------------------------------------------------------------
# A job left over from a previous session: NULL, or list(pid, action, since, alive, job_dir).
# A pid file whose process is gone is stale and is removed (the run it was producing is marked ABORTED).
job_find_orphan <- function(root) {
  lj <- find_live_job(root)
  if (is.null(lj)) return(NULL)
  if (!isTRUE(lj$alive)) {
    s <- .status_read(file.path(lj$job_dir, "status.json"))
    for (d in as.character(s$run_dir %||% character()))
      if (dir.exists(d) && !file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED")))
        writeLines(paste0("aborted: process ", lj$pid, " ended without finishing, found at app start ", format(Sys.time())),
                   file.path(d, "ABORTED"))
    clear_job_pid(root); return(NULL)
  }
  lj
}

# terminate = TRUE: kill it (tree) and mark its run ABORTED; FALSE: leave it (the caller waits).
job_resolve_orphan <- function(root, orphan, terminate = TRUE) {
  if (is.null(orphan) || !isTRUE(terminate)) return(invisible(FALSE))
  h <- tryCatch(ps::ps_handle(orphan$pid), error = function(e) NULL)
  if (!is.null(h)) tryCatch({ kids <- ps::ps_children(h, recursive = TRUE); for (k in kids) try(ps::ps_kill(k), silent = TRUE)
                              ps::ps_kill(h) }, error = function(e) NULL)
  Sys.sleep(0.3)
  s <- .status_read(file.path(orphan$job_dir, "status.json"))
  for (d in as.character(s$run_dir %||% character()))
    if (dir.exists(d) && !file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED")))
      writeLines(paste0("aborted: terminated at app start ", format(Sys.time())), file.path(d, "ABORTED"))
  clear_job_pid(root); invisible(TRUE)
}
