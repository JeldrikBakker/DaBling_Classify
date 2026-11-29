# Task 16 part C -- the detached job in the REAL app: shiny::runApp in a temporary copy of the workbench (code + the
# fixture project), driven by Playwright / Chromium (tests/browser/app_job.js). Two scenarios on the design run:
#   (a) the APP is killed while a design run is held at row 3; the job keeps running; the app is started again, shows the
#       job as running "since ..."; the job finishes and its result is identical to an uninterrupted run;
#   (b) the JOB TREE (supervisor + child) is killed while held at row 3 (machine asleep / switched off); the app shows it as
#       interrupted; Resume; the result is identical to an uninterrupted run.
# "Identical" = the parity comparison of task 15 (helper-parity.R, its volatile list) of the design's run folder and design
# file against a copy (B) where the same designs ran uninterrupted through the script function. The job is held with the
# test hook job_test_hold_point (WB_TEST_HOLD_AT / WB_TEST_HOLD_FILE; no-op otherwise). Offline; needs node + playwright.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.node_ok <- function() nzchar(Sys.which("node")) && identical(suppressWarnings(system2("node", c("-e", shQuote("require('playwright')")), stdout = FALSE, stderr = FALSE)), 0L)

# a project copy for the app: the fixture project with the workbench code next to it (the app's root is the code root)
app_tree <- function() {
  P <- fixture_project(); cfg <- P$cfg; cfg$.root <- NULL; cfg$policy <- list(information = "research")
  p <- intake_save_config(cfg, "config", root = P$root)
  list(root = P$root, cfg = load_config(path = p, root = P$root), cfg_path = p)
}
add_code <- function(r) {
  for (d in c("R", "inst", "prompts")) file.copy(file.path(root, d), r, recursive = TRUE)
  for (f in c("app.R", "renv.lock")) file.copy(file.path(root, f), r)
  file.copy(file.path(root, "config", "schema.yml"), file.path(r, "config"))
}
app_start <- function(r, port, env) {
  p <- processx::process$new(file.path(R.home("bin"), "Rscript"), c("-e", sprintf("shiny::runApp('.', port = %d, launch.browser = FALSE)", port)),
         wd = r, stdout = file.path(r, "app_test.log"), stderr = "2>&1", cleanup = TRUE,
         env = c("current", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep), env))
  t0 <- Sys.time(); u <- sprintf("http://127.0.0.1:%d/", port)
  repeat { ok <- suppressWarnings(tryCatch({ con <- url(u); on.exit(close(con)); length(readLines(con, n = 1L, warn = FALSE)) > 0 }, error = function(e) FALSE))
    if (ok || !p$is_alive() || difftime(Sys.time(), t0, units = "secs") > 120) break; Sys.sleep(0.5) }
  testthat::expect_true(ok, info = paste(utils::tail(readLines(file.path(r, "app_test.log"), warn = FALSE), 20), collapse = "\n"))
  p
}
browser <- function(u, ...) {
  out <- suppressWarnings(system2("node", c(file.path(root, "tests", "browser", "app_job.js"), u, ...), stdout = TRUE, stderr = TRUE))
  ln <- utils::tail(grep("^(OK|FAIL) ", out, value = TRUE), 1L); if (!length(ln)) ln <- paste("FAIL (no answer):", paste(utils::tail(out, 5), collapse = " | "))
  ln
}
wait_for <- function(cond, secs = 120) { t0 <- Sys.time(); while (!isTRUE(cond()) && difftime(Sys.time(), t0, units = "secs") < secs) Sys.sleep(0.3); isTRUE(cond()) }
job_dirs <- function(r) { d <- list.dirs(file.path(r, "runs", "jobs"), recursive = FALSE); d[file.exists(file.path(d, "spec.rds"))] }
done_state <- function(d) { f <- file.path(d, "done.json"); if (file.exists(f)) jsonlite::read_json(f)$state else NA_character_ }
held <- function(d) any(grepl("test hold point: design_row_mid:3", readLines(file.path(d, "log.txt"), warn = FALSE), fixed = TRUE))

ROWS <- "majority\nlogreg\nlogreg + fastText -> stack\nfastText"

test_that("REAL APP: (a) app killed during a design run -> the job continues, the restarted app shows it running, the result arrives; (b) job tree killed -> interrupted, Resume, the same result", {
  skip_if_not(.node_ok(), "node with playwright is not available")
  A <- app_tree(); add_code(A$root); B <- app_tree()
  hold <- file.path(A$root, "HOLD"); env <- c(WB_TEST_HOLD_AT = "design_row_mid:3", WB_TEST_HOLD_FILE = hold, WB_USER_SETTINGS = file.path(A$root, "user_settings.json"))
  dsl <- file.path(A$root, "rows.txt"); writeLines(ROWS, dsl)
  port <- httpuv::randomPort(); u <- sprintf("http://127.0.0.1:%d/", port)
  app <- NULL
  withr::defer({ if (!is.null(app) && app$is_alive()) app$kill()
    for (d in job_dirs(A$root)) { pp <- .job_pid_read(d); if (!is.na(pp$pid)) .job_kill_tree(pp$pid) }
    f <- file.path(A$root, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1])) })

  # ---- (a) the app is killed; the detached job is not ----
  writeLines("hold", hold); app <- app_start(A$root, port, env)
  r1 <- browser(u, "run_design", "app_a", dsl); expect_match(r1, "^OK run_design", info = r1)
  ja <- NULL; expect_true(wait_for(function() { d <- job_dirs(A$root); length(d) == 1L && file.exists(file.path(d, "log.txt")) && held(d) }), info = "job A reaches the hold point")
  ja <- job_dirs(A$root)[1]; child <- .job_pid_read(ja)$pid
  app$kill(); expect_true(wait_for(function() !app$is_alive(), 20))
  Sys.sleep(2); expect_true(.proc_alive(child), info = "the job's process survives the app")
  app <- app_start(A$root, port, env)
  r2 <- browser(u, "expect_running"); expect_match(r2, "^OK expect_running: .*since", info = r2)
  unlink(hold)
  r3 <- browser(u, "wait_done", "300"); expect_match(r3, "^OK wait_done", info = r3)
  expect_true(wait_for(function() identical(done_state(ja), "finished"), 60), info = paste(utils::tail(readLines(file.path(ja, "log.txt"), warn = FALSE), 20), collapse = "\n"))

  # ---- (b) the job tree is killed (asleep / switched off); Resume ----
  writeLines("hold", hold)
  r4 <- browser(u, "run_design", "app_b", dsl); expect_match(r4, "^OK run_design", info = r4)
  expect_true(wait_for(function() { d <- setdiff(job_dirs(A$root), ja); length(d) == 1L && file.exists(file.path(d, "log.txt")) && held(d) }), info = "job B reaches the hold point")
  jb <- setdiff(job_dirs(A$root), ja)
  sup <- as.integer(readLines(file.path(A$root, "runs", "jobs", "supervisor.lock", "pid"))[1]); child <- .job_pid_read(jb)$pid
  .job_kill_tree(sup); .job_kill_tree(child)
  expect_true(wait_for(function() !.proc_alive(child) && !.proc_alive(sup), 20))
  unlink(hold)
  r5 <- browser(u, "resume"); expect_match(r5, "^OK resume: Interrupted: ", info = r5)
  r6 <- browser(u, "wait_done", "300"); expect_match(r6, "^OK wait_done", info = r6)
  jr <- setdiff(job_dirs(A$root), c(ja, jb)); expect_length(jr, 1L)                      # the resumed job: a job of its own ...
  expect_true(wait_for(function() identical(done_state(jr), "finished"), 60), info = paste(utils::tail(readLines(file.path(jr, "log.txt"), warn = FALSE), 20), collapse = "\n"))
  expect_identical(done_state(jb), "resumed")                                             # ... and the interrupted one marked resumed
  expect_true(any(grepl("resuming the interrupted run", readLines(file.path(jr, "log.txt"), warn = FALSE), fixed = TRUE)))
  app$kill()

  # ---- the same designs uninterrupted through the script function, in copy B; compare run folders and design files ----
  for (nm in c("app_a", "app_b")) suppressWarnings(suppressMessages(screen4_script(B$cfg, B$root, nm, ROWS, sample_n = 10000L)))   # the GUI = script function
  # the whole project tree; on A's side only the app's own files are extra (the code copy, the rows file, the app log, the
  # user settings); the job folders are volatile (helper-parity.R)
  m <- parity_compare(A$root, B$root)
  app_only <- is.na(m$rel_b) & grepl("^(R|inst|prompts)/|^(app\\.R|renv\\.lock|rows\\.txt|app_test\\.log|user_settings\\.json|config/schema\\.yml)$", m$rel_a %||% "")
  bad <- m[same == FALSE & !app_only]
  expect_true(any(grepl("^runs/design/.*/app_b_v1/.*/result\\.json$", m$pkey)))
  expect_equal(nrow(bad), 0L, info = paste0("real app vs uninterrupted:\n", paste(parity_detail(A$root, B$root, bad), collapse = "\n")))
  expect_length(Sys.glob(file.path(A$root, "runs", "design", "*", "app_b_v1", "*")), 1L)  # resumed in place: one run folder
})

test_that("the hold test hook is a no-op unless both WB_TEST_HOLD_AT and WB_TEST_HOLD_FILE are set (and the file exists)", {
  f <- tempfile(); writeLines("hold", f); withr::defer(unlink(f))
  t0 <- Sys.time()
  withr::with_envvar(c(WB_TEST_HOLD_AT = "", WB_TEST_HOLD_FILE = f), job_test_hold_point("design_row_mid:3"))
  withr::with_envvar(c(WB_TEST_HOLD_AT = "design_row_mid:3", WB_TEST_HOLD_FILE = ""), job_test_hold_point("design_row_mid:3"))
  withr::with_envvar(c(WB_TEST_HOLD_AT = "design_row_mid:2", WB_TEST_HOLD_FILE = f), job_test_hold_point("design_row_mid:3"))
  withr::with_envvar(c(WB_TEST_HOLD_AT = "design_row_mid:3", WB_TEST_HOLD_FILE = paste0(f, "_gone")), job_test_hold_point("design_row_mid:3"))
  expect_lt(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1)
})
