# The job manager (R/jobs.R), headless: one background job app-wide, status (stage/progress/ETA), cancel with a
# clean ABORTED marker, failure handling, restart detection (orphan) and stale pid files. Real callr processes.
suppressMessages(library(testthat))
root0 <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root0, "renv.lock"))) root0 <- getwd()
source(file.path(root0, "R", "proc_guard.R")); source(file.path(root0, "R", "jobs.R"))

new_root <- function() { r <- tempfile("jobroot"); dir.create(file.path(r, "runs"), recursive = TRUE); r }
wait_done <- function(job, root, secs = 40) { t0 <- Sys.time()
  while (job_busy(job) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < secs) Sys.sleep(0.2)
  job_poll(job, root); invisible(job$state) }
# evaluated until it holds, and not once more afterwards: a second look at a short job finds it already ended
wait_for <- function(cond, secs = 20) { t0 <- Sys.time(); repeat { if (isTRUE(cond())) return(TRUE); if (as.numeric(difftime(Sys.time(), t0, units = "secs")) >= secs) return(FALSE); Sys.sleep(0.2) } }
code_root <- root0     # the child sources the job code from the real project

test_that("a job runs in the background, logs output, returns its result and clears the pid file", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "demo", function(code_root, x) { source(file.path(code_root, "R", "jobs.R")); cat("hello\n"); Sys.sleep(2); x * 2 },
          args = list(code_root = code_root, x = 21))
  expect_true(job_busy(job)); expect_true(file.exists(file.path(root, "runs", "gui_job.pid")))
  expect_identical(wait_done(job, root), "finished")
  expect_identical(job_result(job), 42); expect_true(any(grepl("hello", job$logs[["demo"]])))
  expect_false(file.exists(file.path(root, "runs", "gui_job.pid"))); expect_false(job_busy(job))
})

test_that("only ONE job at a time: a second start waits in the queue (wb_job_queued, a wb_job_busy) and runs after the first", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "first", function() { Sys.sleep(3); "one" })
  expect_error(job_run(job, root, "second", function() "two"), class = "wb_job_queued")
  expect_error(job_run(job, root, "third", function() "three"), class = "wb_job_busy")          # modules catch wb_job_busy
  msg <- tryCatch(job_run(job, root, "fourth", function() 4), error = conditionMessage)     # evaluated once: it queues
  expect_match(msg, "Queued as number 3: fourth")
  expect_identical(job_queue(root)$action, c("second", "third", "fourth"))
  expect_identical(job_status(job, root)$queue$action, c("second", "third", "fourth"))
  expect_identical(wait_done(job, root), "finished"); expect_identical(job_result(job), "one")
  got <- character()
  for (k in 1:3) { expect_true(wait_for(function() { job_poll(job, root); identical(job$state, "running") && !job$action %in% got }, 30))
                   got <- c(got, job$action); wait_done(job, root); expect_identical(job$state, "finished") }
  expect_identical(got, c("second", "third", "fourth")); expect_identical(job_result(job), 4)   # in the order queued
  expect_true(wait_for(function() !job_supervisor_alive(root), 15)); expect_identical(nrow(job_queue(root)), 0L)
})

test_that("stage, progress, elapsed and ETA are reported by the child through the status file", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "progress demo", function(code_root) { source(file.path(code_root, "R", "jobs.R"))
            job_progress(stage = "fitting", progress = 0.5); Sys.sleep(120) }, args = list(code_root = code_root))
  expect_true(wait_for(function() identical(job_status(job)$stage, "fitting")))
  s <- job_status(job)
  expect_true(s$busy); expect_equal(s$progress, 0.5); expect_true(s$elapsed_s > 0)
  expect_true(is.na(s$eta_s))                                    # a share done says nothing about the time of the rest: no estimate
  job_cancel(job, root)
})

test_that("the remaining time is shown only where it has a basis: alike units measured so far, or measured seconds given by the job", {
  expect_true(is.na(.job_eta(list(progress = 0.5), 100)))
  expect_true(is.na(.job_eta(list(progress = 0.1, even = list(p0 = 0.1, t0 = 0, p = 0.1, t = 0)), 5)))            # one unit seen: no speed yet
  expect_equal(.job_eta(list(even = list(p0 = 0.1, t0 = 0, p = 0.5, t = 40)), 45), 45)                           # 0.4 in 40 s, 0.5 to go, 5 s passed since
  expect_equal(.job_eta(list(eta = list(s = 60, t = 100)), 110), 50); expect_true(is.na(.job_eta(list(eta = list(s = 60, t = 100)), 200)))   # used up
  f <- tempfile(); .status_write(f, list(action = "x"))
  withr::with_envvar(c(WB_JOB_STATUS = f), { job_progress("a", 0.2, even = TRUE); Sys.sleep(0.3); job_progress("b", 0.6, even = TRUE); job_progress(eta_s = NA, item = list(n = 3L, estimate_s = NA)) })
  s <- .status_read(f); expect_equal(s$even$p0, 0.2); expect_equal(s$even$p, 0.6); expect_null(s$eta); expect_identical(s$item$n, 3L); expect_null(s$item$estimate_s)
  expect_true(.job_eta(s) < 5)
})

test_that("cancel kills the process and leaves a clean ABORTED marker in the run folder", {
  root <- new_root(); job <- job_new(); rd <- file.path(root, "runs", "20260101_000000_abcdef"); dir.create(rd)
  job_run(job, root, "cancel demo", function(code_root, rd) { source(file.path(code_root, "R", "jobs.R"))
            job_note_run(rd); Sys.sleep(60) }, args = list(code_root = code_root, rd = rd))
  expect_true(wait_for(function() file.exists(file.path(rd, "job.pid"))))        # the pid file inside the run folder
  expect_true(job_cancel(job, root))
  expect_false(job_busy(job)); expect_identical(job$state, "cancelled")
  expect_true(file.exists(file.path(rd, "ABORTED"))); expect_false(file.exists(file.path(rd, "summary.json")))
  expect_false(file.exists(file.path(rd, "job.pid"))); expect_false(file.exists(file.path(root, "runs", "gui_job.pid")))
  expect_true(any(grepl("cancelled", job$logs[["cancel demo"]])))
  job_run(job, root, "after cancel", function() "ok"); expect_identical(wait_done(job, root), "finished")   # not wedged
})

test_that("a failing job is reported as failed and its run folder is marked ABORTED", {
  root <- new_root(); job <- job_new(); rd <- file.path(root, "runs", "20260101_000001_abcdef"); dir.create(rd)
  job_run(job, root, "boom", function(code_root, rd) { source(file.path(code_root, "R", "jobs.R")); job_note_run(rd); stop("boom") },
          args = list(code_root = code_root, rd = rd))
  expect_identical(wait_done(job, root), "failed")
  expect_true(file.exists(file.path(rd, "ABORTED"))); expect_true(any(grepl("boom", job$logs[["boom"]])))
})

test_that("restart detection: a live job of an earlier session is found and can be terminated", {
  root <- new_root(); rd <- file.path(root, "runs", "20260101_000002_abcdef"); dir.create(rd)
  a <- job_new()
  job_run(a, root, "survivor", function(code_root, rd) { source(file.path(code_root, "R", "jobs.R")); job_note_run(rd); Sys.sleep(120) },
          args = list(code_root = code_root, rd = rd))
  expect_true(wait_for(function() file.exists(file.path(rd, "job.pid"))))
  o <- job_find_orphan(root)                       # a "new session": no job object, only the pid file
  expect_false(is.null(o)); expect_true(o$alive); expect_identical(o$action, "survivor")
  job_resolve_orphan(root, o, terminate = TRUE)
  expect_true(wait_for(function() !.proc_alive(o$pid)))
  expect_true(file.exists(file.path(rd, "ABORTED"))); expect_null(job_find_orphan(root))
  expect_false(file.exists(file.path(root, "runs", "gui_job.pid")))
})

test_that("a stale pid file (process gone) is removed and its run is marked ABORTED", {
  root <- new_root(); jd <- file.path(root, "runs", "jobs", "x"); dir.create(jd, recursive = TRUE)
  rd <- file.path(root, "runs", "20260101_000003_abcdef"); dir.create(rd)
  jsonlite::write_json(list(action = "ghost", run_dir = rd), file.path(jd, "status.json"), auto_unbox = TRUE)
  writeLines(c("999999", "ghost", "2026-01-01 00:00:00", "1.000", jd), file.path(root, "runs", "gui_job.pid"))
  expect_null(job_find_orphan(root))
  expect_false(file.exists(file.path(root, "runs", "gui_job.pid"))); expect_true(file.exists(file.path(rd, "ABORTED")))
})

test_that("a recycled pid (same pid, different process start time) is not mistaken for the job", {
  root <- new_root()
  writeLines(c(as.character(Sys.getpid()), "old", "2026-01-01", "1.000", ""), file.path(root, "runs", "gui_job.pid"))
  expect_false(find_live_job(root)$alive)
})

test_that("job_progress / job_note_run are no-ops outside a job (scripts and the CLI are unaffected)", {
  expect_false(job_progress(stage = "x")); expect_false(job_note_run(tempdir()))
})

# ==== task 16 part A: detached jobs, re-attach, queue on disk, interrupted jobs ===============================================
cleanup_root <- function(root) withr::defer({
  for (d in list.dirs(file.path(root, "runs", "jobs"), recursive = FALSE)) { pp <- .job_pid_read(d); if (!is.na(pp$pid)) .job_kill_tree(pp$pid) }
  f <- file.path(root, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1]))
}, envir = parent.frame())

test_that("DETACHED: a job keeps running when the process that started it ends; a new session re-attaches to it", {
  root <- new_root(); cleanup_root(root)
  # the "app": a separate R process that starts the job and exits at once
  # its output goes to a file: on Windows the supervisor inherits the handles of the process that starts it, and callr::r()
  # reads the output pipe until every holder has closed it -- it then returned only when the JOB was done
  starter <- callr::r_bg(function(code_root, root) { source(file.path(code_root, "R", "proc_guard.R")); source(file.path(code_root, "R", "jobs.R"))
    j <- job_new(); job_run(j, root, "survives the app", function(code_root) { source(file.path(code_root, "R", "jobs.R"))
      for (i in 1:6) { job_progress(stage = sprintf("step %d", i), progress = i / 6); cat("step", i, "\n"); Sys.sleep(1.5) }; "done after the app" },
      args = list(code_root = code_root)); invisible(TRUE) }, args = list(code_root = code_root, root = root), stdout = tempfile(), stderr = "2>&1")
  starter$wait(60000); expect_false(starter$is_alive()); expect_identical(starter$get_exit_status(), 0L)
  expect_true(job_supervisor_alive(root))                                         # the starter is gone, the supervisor is not
  job <- job_new(); expect_true(wait_for(function() { job_poll(job, root); identical(job$action, "survives the app") }, 20))   # re-attached
  expect_true(job_busy(job)); s <- job_status(job, root); expect_true(nzchar(s$since))
  expect_identical(wait_done(job, root, 60), "finished"); expect_identical(job_result(job), "done after the app")
  expect_true(any(grepl("step 6", job$logs[["survives the app"]])))
})

test_that("QUEUE: jobs wait on disk; at app start without a supervisor the queue is paused until Start", {
  root <- new_root(); cleanup_root(root)
  for (k in 1:3) job_enqueue(root, sprintf("queued %d", k), function(k) k * 10, args = list(k = k))
  expect_identical(nrow(job_queue(root)), 3L); expect_false(job_supervisor_alive(root))
  expect_true(job_queue_init(root)); expect_true(job_queue_paused(root))        # what the app does at start
  job <- job_new(); job_poll(job, root); Sys.sleep(1); expect_false(job_supervisor_alive(root))   # paused: nothing starts by itself
  expect_true(job_status(job, root)$paused)
  job_queue_start(root); expect_false(job_queue_paused(root))
  expect_true(wait_for(function() nrow(job_queue(root)) == 0L && !job_supervisor_alive(root), 60))
  dirs <- list.dirs(file.path(root, "runs", "jobs"), recursive = FALSE); dirs <- dirs[grepl("_[0-9a-f]{6}$", dirs)]
  res <- vapply(dirs, function(d) readRDS(file.path(d, "result.rds")), 0); st <- vapply(dirs, function(d) .job_done_read(d)$state, "")
  expect_setequal(unname(res), c(10, 20, 30)); expect_true(all(st == "finished"))
})

test_that("INTERRUPTED: a killed job is listed with what was done, never resumed by itself; Resume runs it again, Discard closes it", {
  root <- new_root(); cleanup_root(root); rd <- file.path(root, "runs", "20260101_000009_abcdef"); dir.create(rd)
  job <- job_new()
  job_run(job, root, "to be killed", function(code_root, rd, resume = FALSE) { source(file.path(code_root, "R", "jobs.R")); job_note_run(rd)
    if (resume) return("resumed and finished"); job_progress(stage = "row 2 of 5", progress = 0.4); Sys.sleep(120) },
    args = list(code_root = code_root, rd = rd))
  expect_true(wait_for(function() identical(job_status(job, root)$stage, "row 2 of 5")))
  .job_kill_tree(.job_pid_read(job$job_dir)$pid)                                # the machine went to sleep / the process was killed
  expect_identical(wait_done(job, root), "interrupted"); expect_true(file.exists(file.path(rd, "ABORTED")))
  it <- job_interrupted(root); expect_length(it, 1L)
  expect_identical(it[[1]]$action, "to be killed"); expect_identical(it[[1]]$stage, "row 2 of 5"); expect_equal(it[[1]]$progress, 0.4)
  Sys.sleep(1); expect_false(job_supervisor_alive(root)); expect_length(job_interrupted(root), 1L)   # nothing restarts it
  job_resume(job, root, it[[1]]$id); expect_false(file.exists(file.path(rd, "ABORTED")))           # the run continues in its folder
  expect_identical(wait_done(job, root), "finished"); expect_identical(job_result(job), "resumed and finished")
  expect_length(job_interrupted(root), 0L); expect_identical(.job_done_read(file.path(root, "runs", "jobs", it[[1]]$id))$state, "resumed")
  # discard
  job_run(job, root, "to be discarded", function() Sys.sleep(120)); expect_true(wait_for(function() !is.na(.job_pid_read(job$job_dir)$pid)))
  .job_kill_tree(.job_pid_read(job$job_dir)$pid); wait_done(job, root)
  it <- job_interrupted(root); expect_length(it, 1L); job_discard(root, it[[1]]$id); expect_length(job_interrupted(root), 0L)
})

test_that("a job with environment variables (a session key) is never written to disk and never waits in the queue", {
  root <- new_root(); cleanup_root(root); job <- job_new()
  job_run(job, root, "with key", function() Sys.getenv("WB_TEST_SECRET"), env = c(WB_TEST_SECRET = "s3cr3t-value"))
  expect_identical(wait_done(job, root), "finished"); expect_identical(job_result(job), "s3cr3t-value")
  fs <- list.files(file.path(root, "runs"), recursive = TRUE, full.names = TRUE, all.files = TRUE)
  hits <- vapply(fs, function(f) length(grepRaw("s3cr3t-value", readBin(f, "raw", file.size(f)), fixed = TRUE)) > 0L, logical(1))
  expect_false(any(hits))                                                        # spec, status, log, pid files: no key
  job_run(job, root, "long", function() Sys.sleep(5))
  expect_error(job_run(job, root, "with key 2", function() 1, env = c(WB_TEST_SECRET = "x")), class = "wb_job_busy")
  expect_false("with key 2" %in% job_queue(root)$action)
  job_cancel(job, root)
})

test_that("a waiting job can be removed from the queue or cancelled before it starts", {
  root <- new_root(); cleanup_root(root); job <- job_new()
  job_run(job, root, "running", function() { Sys.sleep(4); 1 })
  expect_error(job_run(job, root, "remove me", function() 2), class = "wb_job_queued")
  expect_error(job_run(job, root, "keep me", function() 3), class = "wb_job_queued")
  q <- job_queue(root); job_queue_remove(root, q$id[q$action == "remove me"])
  expect_identical(job_queue(root)$action, "keep me")
  wait_done(job, root); expect_true(wait_for(function() { job_poll(job, root); identical(job$action, "keep me") }, 30))
  wait_done(job, root); expect_identical(job_result(job), 3)
  expect_identical(.job_done_read(file.path(root, "runs", "jobs", q$id[q$action == "remove me"]))$state, "removed")
})

test_that("back-to-back jobs (the next started the moment the last ends) start at once, never reported as queued (race found in part A)", {
  root <- new_root(); cleanup_root(root); job <- job_new()
  for (k in 1:6) {
    expect_no_error(job_run(job, root, sprintf("quick %d", k), function(k) k, args = list(k = k)))
    expect_identical(wait_done(job, root), "finished"); expect_identical(job_result(job), k)
  }
})

# ==== task 17 part E+G: the causes of the varying failures on Windows ==========================================================
test_that("the kill switch of the tests really ends the process (on Windows SIGKILL is NA and does nothing)", {
  p <- callr::r_bg(function(code_root) { source(file.path(code_root, "R", "jobs.R")); Sys.setenv(WB_TEST_KILL_AT = "here"); job_test_kill_point("here"); "still alive" },
                   args = list(code_root = code_root), stdout = tempfile(), stderr = "2>&1")
  t0 <- Sys.time(); p$wait(30000); expect_false(p$is_alive()); expect_lt(as.numeric(difftime(Sys.time(), t0, units = "secs")), 15)
  expect_error(p$get_result())                                                   # killed: it never got past the kill point
})

test_that("a queued job that ends between two polls is still shown with its end and its result", {
  root <- new_root(); cleanup_root(root); job <- job_new()
  job_run(job, root, "long", function() { Sys.sleep(2); 1 })
  for (k in 1:2) expect_error(job_run(job, root, paste("short", k), function(k) k * 10, args = list(k = k)), class = "wb_job_queued")
  expect_true(wait_for(function() nrow(job_queue(root)) == 0L && !job_supervisor_alive(root), 40))   # everything is over before the app looks again
  seen <- list(); for (i in 1:12) { job_poll(job, root); if (identical(job$state, "finished")) seen[[job$action]] <- job_result(job) }
  expect_identical(seen, list(long = 1, `short 1` = 10, `short 2` = 20)); expect_length(job$waiting, 0L)
})

test_that("a job whose supervisor is gone before it noted the pid is shown as interrupted, not lost", {
  root <- new_root(); cleanup_root(root)
  id <- job_enqueue(root, "lost", function() 1, queue = FALSE); jd <- file.path(root, "runs", "jobs", id)
  expect_length(job_interrupted(root), 0L)                                        # not started yet: nothing to show
  s <- .status_read(file.path(jd, "status.json")); s$started <- .job_now(); .status_write(file.path(jd, "status.json"), s)
  it <- job_interrupted(root); expect_length(it, 1L); expect_identical(it[[1]]$action, "lost")
  job <- job_new(); job_resume(job, root, id); expect_identical(wait_done(job, root), "finished"); expect_length(job_interrupted(root), 0L)
})

test_that("the lock names the job before it starts; a job that cannot start is reported as failed and the queue goes on", {
  root <- new_root(); cur <- file.path(.sup_lock(root), "current"); seen <- character()
  a <- job_enqueue(root, "broken", function() 1); Sys.sleep(1.1); b <- job_enqueue(root, "next", function() 2)
  testthat::local_mocked_bindings(r_bg = function(...) { seen <<- c(seen, readLines(cur)); stop("supervisor did not start") }, .package = "callr")
  capture.output(job_supervisor_main(root)); expect_identical(seen, c(a, b))
  d <- .job_done_read(file.path(root, "runs", "jobs", a)); expect_identical(d$state, "failed"); expect_match(d$message, "could not start: supervisor did not start")
  expect_identical(.job_done_read(file.path(root, "runs", "jobs", b))$state, "failed"); expect_false(job_supervisor_alive(root))
})

test_that("when the supervisor is killed its job ends with it and is shown as interrupted", {
  root <- new_root(); cleanup_root(root); job <- job_new(); job_run(job, root, "orphan", function() Sys.sleep(120))
  expect_true(wait_for(function() !is.na(.job_pid_read(job$job_dir)$pid))); pp <- .job_pid_read(job$job_dir)
  ps::ps_kill(ps::ps_handle(as.integer(readLines(file.path(root, "runs", "jobs", "supervisor.lock", "pid"))[1])))
  expect_true(wait_for(function() !.proc_alive(pp$pid, pp$ctime), 30)); expect_identical(wait_done(job, root), "interrupted")
  expect_length(job_interrupted(root), 1L)
})
