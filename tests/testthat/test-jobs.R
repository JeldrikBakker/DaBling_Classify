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
wait_for <- function(cond, secs = 20) { t0 <- Sys.time(); while (!isTRUE(cond()) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < secs) Sys.sleep(0.2); isTRUE(cond()) }
code_root <- root0     # the child sources the job code from the real project

test_that("a job runs in the background, logs output, returns its result and clears the pid file", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "demo", function(code_root, x) { source(file.path(code_root, "R", "jobs.R")); cat("hello\n"); x * 2 },
          args = list(code_root = code_root, x = 21))
  expect_true(job_busy(job)); expect_true(file.exists(file.path(root, "runs", "gui_job.pid")))
  expect_identical(wait_done(job, root), "finished")
  expect_identical(job_result(job), 42); expect_true(any(grepl("hello", job$logs[["demo"]])))
  expect_false(file.exists(file.path(root, "runs", "gui_job.pid"))); expect_false(job_busy(job))
})

test_that("only ONE job at a time: a second start is refused with class wb_job_busy", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "first", function() Sys.sleep(30), args = list())
  expect_error(job_run(job, root, "second", function() 1), class = "wb_job_busy")
  expect_match(tryCatch(job_run(job, root, "second", function() 1), error = conditionMessage), "first")
  job_cancel(job, root)
})

test_that("stage, progress, elapsed and ETA are reported by the child through the status file", {
  root <- new_root(); job <- job_new()
  job_run(job, root, "progress demo", function(code_root) { source(file.path(code_root, "R", "jobs.R"))
            job_progress(stage = "fitting", progress = 0.5); Sys.sleep(30) }, args = list(code_root = code_root))
  expect_true(wait_for(function() identical(job_status(job)$stage, "fitting")))
  s <- job_status(job)
  expect_true(s$busy); expect_equal(s$progress, 0.5); expect_true(s$elapsed_s > 0)
  expect_equal(s$eta_s, s$elapsed_s, tolerance = 1e-6)          # at 50 % the remaining time equals the elapsed time
  job_cancel(job, root)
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
