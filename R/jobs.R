# R/jobs.R -- the job manager: ONE background job at a time, app-wide (v2 rule 7), detached from the app (task 16).
#
# A job is queued on disk and run by a SUPERVISOR: an R process of its own (started without supervision and, on
# Linux / macOS, in a session of its own through `setsid`), so closing the browser, stopping the app or a Ctrl-C in
# the app's terminal does not stop it. The supervisor takes the jobs of the queue one at a time, in order, and runs each
# in a child R process (callr). Everything goes through files, so a restarted app can re-attach:
#   runs/jobs/queue/<seq>_<id>       the queue (one file per waiting job, sorted by name = by the time it was queued)
#   runs/jobs/queue/PAUSED           a paused queue (set at app start when jobs wait and no supervisor runs; Start clears it)
#   runs/jobs/supervisor.lock/       the supervisor's lock (one supervisor at a time) with its pid
#   runs/jobs/<id>/spec.rds          the job: function, arguments, action, owner (never an environment variable / key)
#   runs/jobs/<id>/status.json       stage / progress / run folders noted by the child (job_progress, job_note_run)
#   runs/jobs/<id>/log.txt           the child's output
#   runs/jobs/<id>/pid               the child's pid and process create time
#   runs/jobs/<id>/result.rds        the child's return value
#   runs/jobs/<id>/done.json         how it ended: finished / failed (with the message) / cancelled / discarded / resumed
#   runs/gui_job.pid                 the live job app-wide (pid, action, start, process create time, job dir)
#   <run folder>/job.pid             dropped by the child into the run folder it produces
# A job whose process is gone without a done.json was INTERRUPTED (killed, machine asleep or switched off): the app
# shows it with what was done, and offers Resume (re-queues the same job; the job types of task 16 part B continue
# from their checkpoint) or Discard. Never resumed automatically. Cancel kills the process tree and writes `ABORTED`
# into the run folder. A job that carries environment variables (a session API key) is never written to the queue: it
# runs only when nothing runs or waits, in a supervisor of its own that takes no other job.
# Child-side helpers (job_progress, job_note_run) are no-ops outside a job, so scripts are unaffected.
# No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- paths ----------------------------------------------------------------------------------------------------------
.jobs_dir   <- function(root) file.path(root, "runs", "jobs")
.queue_dir  <- function(root) file.path(.jobs_dir(root), "queue")
.paused_file <- function(root) file.path(.queue_dir(root), "PAUSED")
.sup_lock   <- function(root) file.path(.jobs_dir(root), "supervisor.lock")
.job_code_root <- function() {
  er <- get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = NULL); if (!is.null(er)) return(er)
  e <- Sys.getenv("WB_CODE_ROOT", ""); if (nzchar(e)) return(e)
  r <- getwd(); while (!file.exists(file.path(r, "R", "jobs.R")) && dirname(r) != r) r <- dirname(r)
  r
}
.job_now <- function() format(Sys.time(), "%Y-%m-%d %H:%M:%S")

# ---- the job object ---------------------------------------------------------------------------------------------------
job_new <- function() {
  e <- new.env(parent = emptyenv())
  e$id <- NULL; e$pid <- NA_integer_; e$ctime <- NA_character_; e$action <- ""; e$owner <- ""; e$since <- NULL
  e$job_dir <- NULL; e$status_file <- NULL; e$root <- NULL; e$log_n <- 0L
  e$state <- "idle"            # idle | running | finished | failed | cancelled | interrupted
  e$logs <- list()             # output lines per owner (a module shows its own log)
  e$waiting <- character()     # the ids this session queued behind its own job
  e$ended <- list()            # how the last job of every owner ended, per project (task 17 part E): see .job_note_end
  e$message <- NULL            # why the job failed (done.json), for the screen that started it
  e$result <- NULL; e$exit_status <- NA_integer_; e$tick <- 0L; e$project <- NULL; e$config <- NULL   # the project it was started for
  e$polls <- 0L; e$ended_poll <- NA_integer_; e$signal <- NULL      # polls counted; tick is raised only when something changed
  e
}

.job_busy_condition <- function(action) structure(class = c("wb_job_busy", "error", "condition"),
  list(message = paste("A job is already running:", action), call = NULL))
.job_queued_condition <- function(action, pos, paused) {
  msg <- if (exists("i18n", mode = "function")) i18n(if (paused) "job.queued_paused" else "job.queued", pos, action)
         else sprintf("Queued as number %d: %s%s", pos, action, if (paused) " (the queue is paused: press Start)" else "")
  structure(class = c("wb_job_queued", "wb_job_busy", "error", "condition"), list(message = msg, call = NULL))
}

# ---- small file helpers -----------------------------------------------------------------------------------------------
.status_read <- function(f) {
  if (is.null(f) || !file.exists(f)) return(list())
  tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) list())
}
.status_write <- function(f, x) {
  tmp <- paste0(f, ".", Sys.getpid(), ".tmp")
  jsonlite::write_json(x, tmp, auto_unbox = TRUE, null = "null", na = "null")
  file.rename(tmp, f)                                   # atomic enough: the reader never sees half a file
  invisible(f)
}
# a small state file read once (task 16 part C): another process may remove it between file.exists() and the read
.read_lines <- function(f) tryCatch(readLines(f, warn = FALSE), error = function(e) character(), warning = function(w) character())
.job_pid_read <- function(jd) {
  f <- file.path(jd, "pid"); if (!file.exists(f)) return(list(pid = NA_integer_, ctime = NA_character_))
  ln <- .read_lines(f); list(pid = suppressWarnings(as.integer(ln[1])), ctime = ln[2] %||% NA_character_)
}
.job_done_read <- function(jd) .status_read(file.path(jd, "done.json"))
.job_done_write <- function(jd, state, message = NULL) {
  if (file.exists(file.path(jd, "done.json"))) return(invisible(FALSE))
  .status_write(file.path(jd, "done.json"), list(state = state, message = message, ended = .job_now())); invisible(TRUE)
}

# CHILD side: report stage and/or progress (0..1, NA = unknown). No-op when not running inside a job.
# The remaining time is shown only where it has a basis (task 17 part E): `even = TRUE` says that the units counted by
# `progress` are alike (calls, chunks), so their measured speed since the first one holds for the rest; `eta_s` is a number of
# seconds the job got from measured times (NA: none). A job that says neither shows its progress and no remaining time.
# `item`: what runs now, list(n, estimate_s) with the measured seconds of an earlier run or NA (the design rows).
job_progress <- function(stage = NULL, progress = NULL, note = NULL, even = FALSE, eta_s = NULL, item = NULL) {
  f <- Sys.getenv("WB_JOB_STATUS", "")
  if (!nzchar(f)) return(invisible(FALSE))
  s <- .status_read(f)
  if (!is.null(stage)) s$stage <- stage
  if (!is.null(progress)) s$progress <- progress
  if (!is.null(note)) s$note <- note
  now <- as.numeric(Sys.time())
  if (isTRUE(even) && !is.null(progress)) { if (is.null(s$even)) s$even <- list(p0 = progress, t0 = now); s$even$p <- progress; s$even$t <- now }
  if (!is.null(eta_s)) s$eta <- if (is.finite(eta_s)) list(s = eta_s, t = now)
  if (!is.null(item)) s$item <- c(item, list(t0 = now))
  s$updated <- .job_now()
  .status_write(f, s); invisible(TRUE)
}

# on Windows tools::SIGKILL is NA and pskill() then does nothing; any other signal ends the process at once there (TerminateProcess)
.job_kill_self <- function() tools::pskill(Sys.getpid(), if (is.na(tools::SIGKILL)) tools::SIGTERM else tools::SIGKILL)
# TEST HOOK (task 16 part B): the process kills itself at a named checkpoint when WB_TEST_KILL_AT names it -- how the
# resume tests interrupt a job at an exact place ("killed halfway"). A no-op unless that variable is set; never set by the app.
job_test_kill_point <- function(label) {
  k <- Sys.getenv("WB_TEST_KILL_AT", "")
  if (nzchar(k) && identical(k, label)) { cat("*** test kill point:", label, "\n"); flush(stdout()); .job_kill_self(); Sys.sleep(5) }
  invisible(FALSE)
}

# TEST HOOK (task 16 part C): the process WAITS at a named checkpoint while the file WB_TEST_HOLD_FILE exists, when
# WB_TEST_HOLD_AT names the place (at most 15 min) -- how the browser tests keep a job running while they kill the app or
# the job tree. A no-op unless both variables are set; never set by the app.
job_test_hold_point <- function(label) {
  k <- Sys.getenv("WB_TEST_HOLD_AT", ""); f <- Sys.getenv("WB_TEST_HOLD_FILE", "")
  if (nzchar(k) && nzchar(f) && identical(k, label) && file.exists(f)) {
    cat("*** test hold point:", label, "\n"); flush(stdout()); t0 <- Sys.time()
    while (file.exists(f) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < 900) Sys.sleep(0.2) }
  invisible(FALSE)
}

# CHILD side: the job is producing this run folder -> note it and drop a job.pid inside it.
job_note_run <- function(run_dir) {
  f <- Sys.getenv("WB_JOB_STATUS", "")
  if (!nzchar(f)) return(invisible(FALSE))
  s <- .status_read(f); s$run_dir <- unique(c(s$run_dir[!is.na(s$run_dir)], run_dir)); .status_write(f, s)
  tryCatch(writeLines(c(as.character(Sys.getpid()), s$action %||% "job"), file.path(run_dir, "job.pid")), error = function(e) NULL)
  invisible(TRUE)
}

# ---- queue ------------------------------------------------------------------------------------------------------------
# the project a job was started for (task 17 part F): noted in its status, so that every screen can tell whose job it is
.job_project <- function(args, root) tryCatch({ c <- if (is.null(args$cfg_path)) args$cfg else load_config(path = args$cfg_path, root = root)
  if (is.null(c)) NULL else Filter(Negate(is.null), list(project = project_name(c), config = if (!is.null(args$cfg_path)) basename(args$cfg_path))) }, error = function(e) NULL)
# is the job object's job one of this project? (a job without a project, or from before part F: yes)
job_is_for <- function(job, cfg) is.null(job$config) || is.null(cfg$.path) || identical(job$config, basename(cfg$.path))
# Write the job folder (spec + status "queued") and, unless `queue = FALSE`, its queue entry. Returns the id.
job_enqueue <- function(root, action, fn, args = list(), owner = action, resume_of = NULL, queue = TRUE) {
  id <- paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_", substr(digest::digest(list(stats::runif(1), Sys.getpid(), Sys.time())), 1, 6))
  jd <- file.path(.jobs_dir(root), id); dir.create(jd, recursive = TRUE, showWarnings = FALSE)
  saveRDS(list(id = id, action = action, owner = owner, fn = fn, args = args, resume_of = resume_of, queued = .job_now()), file.path(jd, "spec.rds"))
  .status_write(file.path(jd, "status.json"), c(list(action = action, owner = owner, stage = "queued", progress = NA, queued = .job_now(),
                                                     resume_of = resume_of), .job_project(args, root)))
  if (isTRUE(queue)) { dir.create(.queue_dir(root), recursive = TRUE, showWarnings = FALSE)
    seq <- sprintf("%s_%09d", format(Sys.time(), "%Y%m%d%H%M%OS3"), sample.int(1e9 - 1, 1))
    tmp <- file.path(.queue_dir(root), paste0(".", id)); writeLines(id, tmp); file.rename(tmp, file.path(.queue_dir(root), paste0(gsub("[^0-9_]", "", seq), "_", id))) }
  id
}
# the waiting jobs, in order: data.frame(id, action, owner, queued)
job_queue <- function(root) {
  f <- sort(list.files(.queue_dir(root), pattern = "^[0-9]"))
  if (!length(f)) return(data.frame(id = character(), action = character(), owner = character(), queued = character(), project = character(), config = character(), stringsAsFactors = FALSE))
  id <- sub("^.*_([0-9]{8}_[0-9]{6}_[0-9a-f]{6})$", "\\1", f)
  st <- lapply(id, function(i) .status_read(file.path(.jobs_dir(root), i, "status.json")))
  data.frame(id = id, action = vapply(st, function(s) s$action %||% "?", ""), owner = vapply(st, function(s) s$owner %||% "", ""),
             queued = vapply(st, function(s) s$queued %||% "", ""), project = vapply(st, function(s) s$project %||% "", ""),
             config = vapply(st, function(s) s$config %||% "", ""), file = f, stringsAsFactors = FALSE)
}
job_queue_remove <- function(root, id) {
  q <- job_queue(root); f <- q$file[q$id == id]; if (!length(f)) return(invisible(FALSE))
  ok <- file.remove(file.path(.queue_dir(root), f))
  if (ok) .job_done_write(file.path(.jobs_dir(root), id), "removed", "removed from the queue")
  invisible(ok)
}
job_queue_paused <- function(root) file.exists(.paused_file(root))
job_queue_pause  <- function(root) { dir.create(.queue_dir(root), recursive = TRUE, showWarnings = FALSE); writeLines(.job_now(), .paused_file(root)); invisible(TRUE) }
# Start: clear the pause and start a supervisor if none runs
job_queue_start <- function(root) { if (file.exists(.paused_file(root))) unlink(.paused_file(root)); .job_ensure_supervisor(root); invisible(TRUE) }
# At app start: jobs wait and no supervisor runs (a restart, the machine was off) -> paused until Start (reviewer, task 16)
job_queue_init <- function(root) {
  if (nrow(job_queue(root)) && !job_supervisor_alive(root) && !job_queue_paused(root)) job_queue_pause(root)
  invisible(job_queue_paused(root))
}

# ---- the supervisor ---------------------------------------------------------------------------------------------------
job_supervisor_alive <- function(root) {
  f <- file.path(.sup_lock(root), "pid"); if (!file.exists(f)) return(FALSE)
  ln <- .read_lines(f); if (!length(ln)) return(FALSE); .proc_alive(suppressWarnings(as.integer(ln[1])), ln[2] %||% NA_character_)
}
.job_supervisor_claim <- function(root) {
  dir.create(.jobs_dir(root), recursive = TRUE, showWarnings = FALSE)
  for (k in 1:2) {
    if (dir.create(.sup_lock(root), showWarnings = FALSE)) {
      writeLines(c(as.character(Sys.getpid()), .proc_create_time(Sys.getpid()) %||% "", .job_now()), file.path(.sup_lock(root), "pid")); return(TRUE) }
    if (job_supervisor_alive(root)) return(FALSE)
    Sys.sleep(0.5); if (job_supervisor_alive(root)) return(FALSE)        # a supervisor that is still writing its pid
    unlink(.sup_lock(root), recursive = TRUE)                           # a stale lock: its process is gone
  }
  FALSE
}
# Start a detached supervisor (no-op if one runs). single: the id of one job folder to run alone (a job with env).
.job_start_supervisor <- function(root, single = NULL, env = character()) {
  root <- normalizePath(root, mustWork = FALSE); cr <- normalizePath(.job_code_root(), mustWork = FALSE)
  dir.create(.jobs_dir(root), recursive = TRUE, showWarnings = FALSE)
  code <- sprintf("source(%s); source(%s); job_supervisor_main(%s, %s)", deparse(file.path(cr, "R", "proc_guard.R")), deparse(file.path(cr, "R", "jobs.R")),
                  deparse(root), if (is.null(single)) "NULL" else deparse(single))
  rs <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript")
  cmd <- rs; args <- c("--vanilla", "-e", code)
  if (.Platform$OS.type != "windows" && nzchar(Sys.which("setsid"))) { cmd <- Sys.which("setsid"); args <- c(rs, args) }   # a session of its own
  ev <- c("current", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep), WB_CODE_ROOT = cr, env)
  processx::process$new(cmd, args, stdout = file.path(.jobs_dir(root), "supervisor.log"), stderr = "2>&1", cleanup = FALSE,
                        cleanup_tree = FALSE, supervise = FALSE, env = ev, wd = root)
  t0 <- Sys.time(); while (!job_supervisor_alive(root) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < 20) Sys.sleep(0.1)
  invisible(job_supervisor_alive(root))
}
.job_ensure_supervisor <- function(root) {
  if (job_supervisor_alive(root) || job_queue_paused(root) || !nrow(job_queue(root))) return(invisible(FALSE))
  .job_start_supervisor(root)
}

# The supervisor's loop (runs in its own process): take the next job, run it in a child, wait, repeat; exit when the
# queue is empty or paused. A child that dies without done.json leaves its job INTERRUPTED (the app offers Resume).
job_supervisor_main <- function(root, single = NULL) {
  if (!.job_supervisor_claim(root)) return(invisible(FALSE))
  on.exit(unlink(.sup_lock(root), recursive = TRUE), add = TRUE)
  one <- !is.null(single); first <- TRUE
  repeat {
    if (one) { if (!first) break; id <- single; first <- FALSE }
    else {
      if (job_queue_paused(root)) break
      q <- job_queue(root)
      if (!nrow(q)) { Sys.sleep(1); q <- job_queue(root); if (!nrow(q) || job_queue_paused(root)) break }   # a grace second for a job being queued
      id <- q$id[1]; if (!file.remove(file.path(.queue_dir(root), q$file[1]))) { Sys.sleep(0.2); next } }   # claimed
    jd <- file.path(.jobs_dir(root), id)
    if (!file.exists(file.path(jd, "spec.rds")) || file.exists(file.path(jd, "done.json"))) next          # cancelled or removed before it started
    s <- .status_read(file.path(jd, "status.json")); s$stage <- "starting"; s$started <- .job_now(); .status_write(file.path(jd, "status.json"), s)
    # which job this is, noted BEFORE it starts (task 17 part E): a short job is over before the lines below have run
    writeLines(id, file.path(.sup_lock(root), "current"))
    # supervise (the child ends with its supervisor): on Windows processx's job object does that already, and its extra helper
    # process only delays the return of r_bg() there, by up to seconds under load (and it fails after 5)
    p <- tryCatch(callr::r_bg(.job_child, args = list(jd = jd, root = root), supervise = .Platform$OS.type != "windows", package = FALSE,
                              stdout = file.path(jd, "log.txt"), stderr = "2>&1", env = c(callr::rcmd_safe_env())), error = function(e) e)
    if (inherits(p, "error")) { cat("job", id, "could not start:", conditionMessage(p), "\n")
      .job_done_write(jd, "failed", paste("the job could not start:", conditionMessage(p))); unlink(file.path(.sup_lock(root), "current")); next }
    pid <- p$get_pid(); ct <- .proc_create_time(pid) %||% ""
    tmp <- file.path(jd, paste0("pid.", Sys.getpid(), ".tmp")); writeLines(c(as.character(pid), ct), tmp); file.rename(tmp, file.path(jd, "pid"))   # atomic
    tryCatch(write_job_pid(root, pid, s$action %||% "job", jd), error = function(e) NULL)
    p$wait()
    if (!file.exists(file.path(jd, "done.json"))) {                   # killed or crashed: interrupted
      st <- .status_read(file.path(jd, "status.json"))
      for (d in as.character(st$run_dir %||% character())) if (dir.exists(d)) { f <- file.path(d, "job.pid"); if (file.exists(f)) unlink(f) } }
    f <- .pidfile(root); if (file.exists(f) && identical(.read_lines(f)[5], jd)) unlink(f)
    unlink(file.path(.sup_lock(root), "current"))
  }
  invisible(TRUE)
}
# the child: run the spec, keep the result, write done.json (a crash or a kill leaves no done.json)
.job_child <- function(jd, root) {
  # done.json is written atomically (task 16 part C): a reader that met a half-written one read no state and took a
  # finished job for an interrupted one (the back-to-back test under load). Self-contained: this function runs in the
  # callr child, where the engine's helpers are not defined.
  done <- function(x) { tmp <- file.path(jd, paste0("done.json.", Sys.getpid(), ".tmp"))
    jsonlite::write_json(x, tmp, auto_unbox = TRUE); file.rename(tmp, file.path(jd, "done.json")) }
  Sys.setenv(WB_JOB_STATUS = file.path(jd, "status.json"), WB_JOB_ROOT = root)
  spec <- readRDS(file.path(jd, "spec.rds"))
  res <- tryCatch(do.call(spec$fn, spec$args), error = function(e) e)
  if (inherits(res, "error")) { msg <- conditionMessage(res); cat("*** job failed:", msg, "\n")
    done(list(state = "failed", message = msg, ended = format(Sys.time(), "%Y-%m-%d %H:%M:%S")))
    return(invisible(NULL)) }
  tryCatch(saveRDS(res, file.path(jd, "result.rds")), error = function(e) cat("note: the result could not be stored:", conditionMessage(e), "\n"))
  done(list(state = "finished", ended = format(Sys.time(), "%Y-%m-%d %H:%M:%S")))
  invisible(NULL)
}

# ---- start ------------------------------------------------------------------------------------------------------------
# Queue `fn(args)` and run it as soon as it is its turn. When nothing runs, the job object follows it at once; when a
# job runs, the new one waits (condition wb_job_queued, a subclass of wb_job_busy, with its place in the queue).
# `env`: extra environment variables for the child ONLY (e.g. a session API key); never written to a file -- such a job
# cannot wait in the queue and is refused (wb_job_busy) while anything runs or waits.
job_run <- function(job, root, action, fn, args = list(), owner = action, env = character()) {
  root <- normalizePath(root, mustWork = FALSE)
  if (length(env)) {
    if (job_busy(job) || job_supervisor_alive(root) || nrow(job_queue(root))) stop(.job_busy_condition(job$action %||% "a queued job"))
    id <- job_enqueue(root, action, fn, args, owner, queue = FALSE)
    .job_bind(job, root, id); .job_start_supervisor(root, single = id, env = env); .job_wait_started(job)
    return(invisible(id))
  }
  mine_busy <- job_busy(job); busy <- mine_busy || .job_any_running(root)
  id <- job_enqueue(root, action, fn, args, owner)
  if (mine_busy) job$waiting <- c(job$waiting, id)                             # followed when its turn comes, however short it is
  if (!busy && !job_queue_paused(root)) { .job_bind(job, root, id); .job_ensure_supervisor(root); .job_wait_started(job); return(invisible(id)) }
  # this session's job object is free: it follows the new job while it waits (another session's job or a paused queue);
  # only when the session's own job runs is the new one reported as queued
  if (!mine_busy) { .job_bind(job, root, id); .job_ensure_supervisor(root); return(invisible(id)) }
  q <- job_queue(root); stop(.job_queued_condition(action, match(id, q$id), job_queue_paused(root)))
}
# a job that starts at once: return when its process runs (the status bar shows it, the pid file exists), at most 20 s
.job_wait_started <- function(job, secs = 20) {
  t0 <- Sys.time()
  while (is.na(.job_pid_read(job$job_dir)$pid) && !file.exists(file.path(job$job_dir, "done.json")) &&
         as.numeric(difftime(Sys.time(), t0, units = "secs")) < secs) Sys.sleep(0.05)
  pp <- .job_pid_read(job$job_dir); job$pid <- pp$pid; job$ctime <- pp$ctime
  if (!is.na(pp$pid)) { s <- .status_read(job$status_file); job$since <- tryCatch(as.POSIXct(s$started), error = function(e) job$since) }
  invisible(job)
}

# something runs or waits app-wide (the job object may be another session's)
.job_any_running <- function(root) {
  if (!job_supervisor_alive(root)) return(FALSE)
  if (nrow(job_queue(root)) > 0L) return(TRUE)
  f <- file.path(.sup_lock(root), "current"); if (!file.exists(f)) return(FALSE)
  cur <- .read_lines(f)[1]; if (is.na(cur)) return(FALSE)                     # removed meanwhile: that job has ended
  jd <- file.path(.jobs_dir(root), cur)                                        # the current job counts while its process runs
  if (file.exists(file.path(jd, "done.json"))) return(FALSE)
  pp <- .job_pid_read(jd); is.na(pp$pid) || .proc_alive(pp$pid, pp$ctime)
}

# point the job object at a job folder (a new job, or a running one found after a restart)
.job_bind <- function(job, root, id) {
  jd <- file.path(.jobs_dir(root), id); s <- .status_read(file.path(jd, "status.json"))
  job$id <- id; job$root <- root; job$job_dir <- jd; job$status_file <- file.path(jd, "status.json")
  job$action <- s$action %||% "job"; job$owner <- s$owner %||% job$action; job$project <- s$project; job$config <- s$config
  job$since <- tryCatch(as.POSIXct(s$started %||% s$queued %||% .job_now()), error = function(e) Sys.time())
  pp <- .job_pid_read(jd); job$pid <- pp$pid; job$ctime <- pp$ctime
  job$state <- "running"; job$result <- NULL; job$message <- NULL; job$exit_status <- NA_integer_; job$log_n <- 0L; job$ended_poll <- NA_integer_
  job$logs[[job$owner]] <- character()
  invisible(job)
}

# is the job object's job still running (or about to start)? Read from the files, so a loop without job_poll() ends.
job_busy <- function(job) {
  if (is.null(job$id) || !identical(job$state, "running")) return(FALSE)
  if (file.exists(file.path(job$job_dir, "done.json"))) return(FALSE)
  pp <- .job_pid_read(job$job_dir)
  if (!is.na(pp$pid)) {
    if (.proc_alive(pp$pid, pp$ctime)) return(TRUE)
    # the process is gone (task 16 part C): it may have written done.json between the check above and now; and while the
    # supervisor still holds this job as its current one it has not yet seen the end -- not interrupted until it has
    if (file.exists(file.path(job$job_dir, "done.json"))) return(FALSE)
    f <- file.path(.sup_lock(job$root), "current")
    cur <- .read_lines(f)[1]
    return(identical(cur, job$id) && job_supervisor_alive(job$root)) }
  job$id %in% job_queue(job$root)$id || job_supervisor_alive(job$root)  # not started yet: waiting in the queue, or being started
}

# ---- poll (call from a timer): collect output, detect the end, follow the queue -------------------------------------
job_poll <- function(job, root = NULL) {
  root <- root %||% job$root
  if (!is.null(job$id)) {
    lf <- file.path(job$job_dir, "log.txt")
    if (file.exists(lf)) { ln <- tryCatch(readLines(lf, warn = FALSE), error = function(e) character())
      if (length(ln) > job$log_n) { job$logs[[job$owner]] <- c(job$logs[[job$owner]] %||% character(), ln[(job$log_n + 1L):length(ln)]); job$log_n <- length(ln) } }
    if (is.na(job$pid)) { pp <- .job_pid_read(job$job_dir); job$pid <- pp$pid; job$ctime <- pp$ctime
      if (!is.na(job$pid)) { s <- .status_read(job$status_file); job$since <- tryCatch(as.POSIXct(s$started), error = function(e) job$since) } }
    if (identical(job$state, "running") && !job_busy(job)) .job_finalise(job, root)
  }
  if (!is.null(root)) {
    # follow the queue: the next job (the supervisor took it) once the end of the last one has been shown for one poll
    if (!identical(job$state, "running") && (is.na(job$ended_poll) || job$polls > job$ended_poll)) job_attach(job, root)
    .job_ensure_supervisor(root)
  }
  job$polls <- (job$polls %||% 0L) + 1L
  # the signal for the screens (task 17 part C): only when the job, its state, its stage / progress or its log changed
  now <- list(id = job$id, state = job$state, log_n = job$log_n, status = .status_read(job$status_file))
  if (!identical(now, job$signal)) { job$signal <- now; job$tick <- (job$tick %||% 0L) + 1L }
  invisible(job$state)
}
.job_finalise <- function(job, root) {
  d <- .job_done_read(job$job_dir)
  lf <- file.path(job$job_dir, "log.txt")
  if (file.exists(lf)) { ln <- tryCatch(readLines(lf, warn = FALSE), error = function(e) character())
    if (length(ln) > job$log_n) { job$logs[[job$owner]] <- c(job$logs[[job$owner]], ln[(job$log_n + 1L):length(ln)]); job$log_n <- length(ln) } }
  st <- d$state %||% "interrupted"
  job$state <- switch(st, finished = "finished", failed = "failed", cancelled = , removed = , discarded = "cancelled", "interrupted")
  job$message <- if (identical(st, "failed")) d$message
  if (identical(st, "failed") && !any(grepl("job failed", job$logs[[job$owner]] %||% character())))
    job$logs[[job$owner]] <- c(job$logs[[job$owner]], paste("*** job failed:", d$message %||% ""))
  if (identical(job$state, "finished")) { rf <- file.path(job$job_dir, "result.rds"); job$result <- if (file.exists(rf)) readRDS(rf) else NULL; job$exit_status <- 0L }
  if (job$state %in% c("failed", "interrupted")) .job_mark_aborted(job, if (identical(job$state, "failed")) "job failed" else "job interrupted")
  .job_cleanup(job, root); job$ended_poll <- job$polls %||% 0L; .job_note_end(job)
  invisible(job)
}
# how a job ended, kept per owner (the screen's button) and project until that button is used again: it outlives the job bar,
# which shows the last job only, and a restart of the app (job_ended_init reads it back from the job folders)
.job_end_key <- function(owner, config) paste0(owner, "|", config %||% "")
.job_note_end <- function(job) { k <- .job_end_key(job$owner, job$config); e <- job$ended %||% list()
  e[[k]] <- if (job$state %in% c("finished", "failed", "cancelled")) list(state = job$state, action = job$action, owner = job$owner, config = job$config, job_dir = job$job_dir,
    message = job$message, at = .job_done_read(job$job_dir)$ended %||% .job_now())
  job$ended <- e; invisible(job) }
job_ended_init <- function(job, root, n = 60L) {
  jd <- list.dirs(.jobs_dir(root), recursive = FALSE); jd <- utils::head(sort(jd[grepl("/[0-9]{8}_[0-9]{6}_[0-9a-f]{6}$", jd)], decreasing = TRUE), n); e <- job$ended %||% list()
  for (d in jd) { x <- .job_done_read(d); s <- .status_read(file.path(d, "status.json")); k <- .job_end_key(s$owner %||% "", s$config)
    if (is.null(e[[k]]) && isTRUE(x$state %in% c("finished", "failed", "cancelled")))
      e[[k]] <- list(state = x$state, action = s$action %||% "job", owner = s$owner, config = s$config, job_dir = d, message = if (identical(x$state, "failed")) x$message, at = x$ended) }
  job$ended <- e; invisible(job)
}
# the last end among these owners for the open project; NULL while one of their jobs runs or waits
job_outcome <- function(job, owners, cfg) {
  if (isTRUE(job$owner %in% owners) && job_is_for(job, cfg)) {
    if (identical(job$state, "running")) return(NULL)
    if (job$state %in% c("finished", "failed", "cancelled")) return(list(state = job$state, action = job$action, owner = job$owner, job_dir = job$job_dir, message = job$message,
                                                                         at = job$ended[[.job_end_key(job$owner, job$config)]]$at)) }
  x <- Filter(function(z) isTRUE(z$owner %in% owners) && job_is_for(z, cfg), job$ended %||% list()); if (!length(x)) return(NULL)
  x <- unname(x); x[[order(vapply(x, function(z) z$at %||% "", ""), decreasing = TRUE)[1]]]
}
# attach the job object to the job the supervisor runs now (after a restart, or the next job of the queue). A job that this
# session queued and that ended between two polls is attached too, so that its end is shown and its result reaches the screen
# that asked for it (task 17 part E)
job_attach <- function(job, root) {
  while (length(job$waiting)) { w <- job$waiting[1]; d <- .job_done_read(file.path(.jobs_dir(root), w))$state
    if (is.null(d)) break
    job$waiting <- job$waiting[-1]
    if (!identical(w, job$id) && d %in% c("finished", "failed")) { .job_bind(job, root, w); job$tick <- (job$tick %||% 0L) + 1L; return(invisible(TRUE)) } }
  f <- file.path(.sup_lock(root), "current"); if (!file.exists(f) || !job_supervisor_alive(root)) return(invisible(FALSE))
  id <- .read_lines(f)[1]; if (is.na(id) || identical(id, job$id)) return(invisible(FALSE))
  jd <- file.path(.jobs_dir(root), id); if (file.exists(file.path(jd, "done.json"))) return(invisible(FALSE))
  .job_bind(job, root, id); job$tick <- (job$tick %||% 0L) + 1L; invisible(TRUE)
}

# seconds left, only where the job gave a basis (see job_progress); NA otherwise
.job_eta <- function(s, now = as.numeric(Sys.time())) {
  if (is.list(s$eta) && is.numeric(s$eta$s)) { left <- s$eta$s - (now - s$eta$t); return(if (left > 0) left else NA_real_) }   # used up: no basis any more
  e <- s$even; if (!is.list(e) || !is.numeric(e$p) || e$p <= e$p0 || e$p >= 1) return(NA_real_)
  max(0, (e$t - e$t0) / (e$p - e$p0) * (1 - e$p) - (now - e$t))
}
# Everything the UI shows in the status bar.
job_status <- function(job, root = NULL) {
  root <- root %||% job$root
  s <- .status_read(job$status_file)
  busy <- job_busy(job)
  elapsed <- if (!is.null(job$since)) as.numeric(difftime(Sys.time(), job$since, units = "secs")) else NA_real_
  prog <- suppressWarnings(as.numeric(s$progress %||% NA)); if (length(prog) != 1L) prog <- NA_real_
  eta <- if (busy) .job_eta(s) else NA_real_
  q <- if (!is.null(root)) job_queue(root) else data.frame(id = character(), action = character(), owner = character(), queued = character(), project = character(), config = character())
  list(state = job$state, busy = busy, action = job$action, owner = job$owner, project = job$project, config = job$config, stage = s$stage %||% "",
       progress = prog, elapsed_s = elapsed, eta_s = eta, message = job$message, job_dir = job$job_dir, item = if (busy) s$item, note = s$note %||% "", since = if (!is.null(job$since)) format(job$since, "%Y-%m-%d %H:%M") else "",
       run_dir = s$run_dir %||% character(), log = job$logs[[job$owner %||% ""]] %||% character(),
       queue = q[, c("id", "action", "owner", "queued", "project", "config")], paused = !is.null(root) && job_queue_paused(root),
       interrupted = if (!is.null(root)) job_interrupted(root) else list())
}

job_result <- function(job) job$result

# ---- cancel -----------------------------------------------------------------------------------------------------------
# Kill the job's process tree, write ABORTED into the run folder(s), clear the pid files. Waiting jobs stay queued.
job_cancel <- function(job, root = NULL) {
  root <- root %||% job$root
  if (!job_busy(job)) return(invisible(FALSE))
  pp <- .job_pid_read(job$job_dir)
  .job_done_write(job$job_dir, "cancelled", "cancelled by user")
  q <- job_queue(root); if (job$id %in% q$id) file.remove(file.path(.queue_dir(root), q$file[q$id == job$id]))   # not started yet
  if (!is.na(pp$pid)) .job_kill_tree(pp$pid)
  lf <- file.path(job$job_dir, "log.txt")
  if (file.exists(lf)) { ln <- tryCatch(readLines(lf, warn = FALSE), error = function(e) character())
    if (length(ln) > job$log_n) { job$logs[[job$owner]] <- c(job$logs[[job$owner]], ln[(job$log_n + 1L):length(ln)]); job$log_n <- length(ln) } }
  job$logs[[job$owner]] <- c(job$logs[[job$owner]] %||% character(), "*** cancelled ***")
  .job_mark_aborted(job, "cancelled by user")
  job$state <- "cancelled"; job$exit_status <- NA_integer_
  .job_note_end(job)
  .job_cleanup(job, root); job$ended_poll <- job$polls %||% 0L; job$polls <- (job$polls %||% 0L) + 1L; job$tick <- (job$tick %||% 0L) + 1L
  invisible(TRUE)
}
.job_kill_tree <- function(pid) {
  h <- tryCatch(ps::ps_handle(as.integer(pid)), error = function(e) NULL); if (is.null(h)) return(invisible(FALSE))
  kids <- tryCatch(ps::ps_children(h, recursive = TRUE), error = function(e) list())
  for (k in kids) try(ps::ps_kill(k), silent = TRUE)
  try(ps::ps_kill(h), silent = TRUE)
  t0 <- Sys.time(); while (isTRUE(tryCatch(ps::ps_is_running(h), error = function(e) FALSE)) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < 5) Sys.sleep(0.1)
  invisible(TRUE)
}

.job_run_dirs_of <- function(jd) { s <- .status_read(file.path(jd, "status.json")); d <- as.character(s$run_dir %||% character()); d[!is.na(d) & dir.exists(d)] }
.job_run_dirs <- function(job) .job_run_dirs_of(job$job_dir)
.job_mark_aborted_dir <- function(jd, reason) {
  for (d in .job_run_dirs_of(jd))
    if (!file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED")))
      writeLines(paste0("aborted: ", reason, " at ", format(Sys.time())), file.path(d, "ABORTED"))
}
.job_mark_aborted <- function(job, reason) .job_mark_aborted_dir(job$job_dir, reason)
.job_cleanup <- function(job, root = NULL) {
  for (d in .job_run_dirs(job)) { f <- file.path(d, "job.pid"); if (file.exists(f)) unlink(f) }
  if (is.null(root) && !is.null(job$job_dir)) root <- dirname(dirname(dirname(job$job_dir)))
  f <- if (!is.null(root)) .pidfile(root) else NULL
  if (!is.null(f) && file.exists(f) && identical(.read_lines(f)[5], job$job_dir)) unlink(f)
}

# ---- interrupted jobs: shown at once, resumed only on request (reviewer, task 16) ------------------------------------
# A job that started and has no done.json, and whose process is gone; also a job whose supervisor was gone before it had
# noted the pid (task 17 part E: such a job was in no list). list of list(id, action, owner,
# started, stage, progress, note, run_dir).
job_interrupted <- function(root) {
  jd <- list.dirs(.jobs_dir(root), recursive = FALSE); jd <- jd[grepl("/[0-9]{8}_[0-9]{6}_[0-9a-f]{6}$", jd)]
  out <- list()
  for (d in jd) {
    if (file.exists(file.path(d, "done.json")) || !file.exists(file.path(d, "spec.rds"))) next
    pp <- .job_pid_read(d); if (!is.na(pp$pid) && .proc_alive(pp$pid, pp$ctime)) next
    s <- .status_read(file.path(d, "status.json"))
    if (is.na(pp$pid) && (is.null(s$started) || job_supervisor_alive(root))) next                # waiting, or being started
    if (file.exists(file.path(d, "done.json"))) next                                             # it ended meanwhile
    out[[length(out) + 1L]] <- list(id = basename(d), action = s$action %||% "job", owner = s$owner %||% "", project = s$project %||% "", config = s$config %||% "", started = s$started %||% "",
                                    stage = s$stage %||% "", progress = suppressWarnings(as.numeric(s$progress %||% NA)), note = s$note %||% "",
                                    run_dir = as.character(s$run_dir %||% character()))
  }
  out
}
# Resume: the same job queued again (resume = TRUE is passed when its function takes it: task 16 part B); the old folder
# is closed as "resumed". Returns the new id, or signals wb_job_queued when it has to wait.
job_resume <- function(job, root, id) {
  jd <- file.path(.jobs_dir(root), id); spec <- readRDS(file.path(jd, "spec.rds"))
  args <- spec$args; fa <- names(formals(spec$fn))
  if ("resume" %in% fa) args$resume <- TRUE
  if ("resume_dirs" %in% fa) args$resume_dirs <- .job_run_dirs_of(jd)              # the run folders the interrupted job noted (task 16 part B)
  .job_done_write(jd, "resumed", "queued again by Resume")
  for (d in .job_run_dirs_of(jd)) { f <- file.path(d, "ABORTED"); if (file.exists(f)) unlink(f) }   # the run continues there
  busy <- job_busy(job) || .job_any_running(root)
  nid <- job_enqueue(root, spec$action, spec$fn, args, spec$owner, resume_of = id)
  if (job_queue_paused(root)) unlink(.paused_file(root))
  if (!busy) { .job_bind(job, root, nid); .job_ensure_supervisor(root); .job_wait_started(job); return(invisible(nid)) }
  q <- job_queue(root); stop(.job_queued_condition(spec$action, match(nid, q$id), FALSE))
}
job_discard <- function(root, id) {
  jd <- file.path(.jobs_dir(root), id); .job_mark_aborted_dir(jd, "interrupted and discarded")
  for (d in .job_run_dirs_of(jd)) { f <- file.path(d, "job.pid"); if (file.exists(f)) unlink(f) }
  .job_done_write(jd, "discarded", "interrupted, discarded by the user"); invisible(TRUE)
}

# ---- restart detection (kept for scripts and the tests of task 09; the app re-attaches with job_attach) ----------------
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
  if (nzchar(orphan$job_dir %||% "") && dir.exists(orphan$job_dir)) .job_done_write(orphan$job_dir, "cancelled", "terminated at app start")
  .job_kill_tree(orphan$pid)
  s <- .status_read(file.path(orphan$job_dir, "status.json"))
  for (d in as.character(s$run_dir %||% character()))
    if (dir.exists(d) && !file.exists(file.path(d, "summary.json")) && !file.exists(file.path(d, "ABORTED")))
      writeLines(paste0("aborted: terminated at app start ", format(Sys.time())), file.path(d, "ABORTED"))
  clear_job_pid(root); invisible(TRUE)
}
