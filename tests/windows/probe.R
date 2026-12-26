# Probe (task 17 part E+G): what happens to a job on Windows. Not a test; removed again when the causes are known.
suppressMessages({library(callr); library(processx)}); code <- normalizePath(getwd(), winslash = "/"); what <- commandArgs(TRUE)[1]
source("R/proc_guard.R"); source("R/jobs.R"); Sys.setenv(WB_CODE_ROOT = code)
say <- function(...) cat(format(Sys.time(), "%H:%M:%OS2"), sprintf(...), "\n")
nr <- function() { r <- normalizePath(tempfile("pr"), mustWork = FALSE); dir.create(file.path(r, "runs"), recursive = TRUE); r }
look <- function(root, secs) { d <- list.dirs(file.path(root, "runs", "jobs"), recursive = FALSE); d <- d[file.exists(file.path(d, "spec.rds"))][1]
  t0 <- Sys.time(); last <- ""; repeat { pp <- .job_pid_read(d); now <- sprintf("supervisor %s child %s done %s", job_supervisor_alive(root), .proc_alive(pp$pid, pp$ctime), file.exists(file.path(d, "done.json")))
    if (now != last) say("   %4.1fs %s", as.numeric(difftime(Sys.time(), t0, units = "secs")), now); last <- now; if (difftime(Sys.time(), t0, units = "secs") > secs) break; Sys.sleep(0.05) }
  say("   log: %s | supervisor.log: %s", paste(tail(readLines(file.path(d, "log.txt"), warn = FALSE), 2), collapse = " / "), paste(readLines(file.path(root, "runs", "jobs", "supervisor.log"), warn = FALSE), collapse = " / ")) }
rs <- file.path(R.home("bin"), "Rscript"); rt <- file.path(R.home("bin"), "Rterm"); st <- file.path(code, "tests", "windows", "starter.R")
starts <- list(
  "callr::r (as in the test)" = function(r) callr::r(function(st, code, r) { commandArgs <- function(...) c(code, r); assign("commandArgs", commandArgs, globalenv()); source(st, local = globalenv()) }, list(st, code, r), show = TRUE),
  "Rscript, cleanup = TRUE, ends normally" = function(r) cat(processx::run(rs, c(st, code, r), error_on_status = FALSE, stderr_to_stdout = TRUE)$stdout),
  "Rscript, cleanup = FALSE, ends normally" = function(r) { p <- process$new(rs, c(st, code, r), stdout = "|", stderr = "2>&1", cleanup = FALSE); p$wait(); cat(p$read_all_output()) },
  "Rterm without Rscript, ends normally" = function(r) cat(processx::run(rt, c("--no-save", "--no-restore", "--no-echo", paste0("--file=", st), "--args", code, r), error_on_status = FALSE, stderr_to_stdout = TRUE)$stdout),
  "system2 Rscript, ends normally" = function(r) cat(system2(rs, shQuote(c(st, code, r)), stdout = TRUE, stderr = TRUE), sep = "\n"),
  "Rscript, killed by its own pid" = function(r) { p <- process$new(rs, c(st, code, r, "wait"), stdout = "|", stderr = "2>&1", cleanup = TRUE); x <- ""; while (!grepl("waiting", x)) { x <- paste0(x, p$read_output()); Sys.sleep(0.1) }; cat(x); p$kill() })
if (what == "detach") for (n in names(starts)) { say("== %s", n); r <- nr(); tryCatch(starts[[n]](r), error = function(e) say("ERROR %s", conditionMessage(e))); look(r, 20) }
if (what == "look") look(commandArgs(TRUE)[2], 20)
if (what == "queue") { say("SIGKILL = %s, SIGTERM = %s", tools::SIGKILL, tools::SIGTERM); print(utils::sessionInfo()$BLAS); print(extSoftVersion()[["BLAS"]]); print(La_library()); print(list.files(R.home("bin"), "blas|lapack", ignore.case = TRUE, full.names = TRUE))
  for (load in c(0, 4)) { b <- lapply(seq_len(load), function(i) callr::r_bg(function() repeat sqrt(runif(1e6)))); say("== load %d", load)
    for (k in 1:6) { r <- nr(); j <- job_new(); t0 <- Sys.time(); job_run(j, r, "tiny", function() 1); el <- as.numeric(difftime(Sys.time(), t0, units = "secs")); al <- job_busy(j); js <- j$job_dir
      say("tiny %d: job_run took %.1fs, busy %s, pid %s, done %s", k, el, al, j$pid, file.exists(file.path(js, "done.json"))); Sys.sleep(1); f <- list.files(js, full.names = TRUE); say("   %s", paste(basename(f), format(file.mtime(f), "%H:%M:%OS2"), collapse = " | ")); say("   %s", paste(readLines(file.path(r, "runs/jobs/supervisor.log"), warn = FALSE), collapse = " / ")) }
    for (k in 1:3) { r <- nr(); j <- job_new(); say("queue %d", k); job_run(j, r, "first", function() { Sys.sleep(3); 1 }); for (a in c("second", "third", "fourth")) try(job_run(j, r, a, function() 2), silent = TRUE)
      t0 <- Sys.time(); last <- ""; while (difftime(Sys.time(), t0, units = "secs") < 60) { job_poll(j, r); now <- sprintf("%s/%s busy %s supervisor %s current '%s' waiting %s", j$action, j$state, job_busy(j), job_supervisor_alive(r), paste(.read_lines(file.path(.sup_lock(r), "current")), collapse = ""), nrow(job_queue(r)))
        if (now != last) { say("   %4.1fs %s | %s", as.numeric(difftime(Sys.time(), t0, units = "secs")), now, paste(readLines(file.path(r, "runs/jobs/supervisor.log"), warn = FALSE), collapse = " / ")); last <- now }
        if (!nrow(job_queue(r)) && !job_supervisor_alive(r)) break; Sys.sleep(0.2) } }
    for (x in b) x$kill() } }
if (what == "copy") { source("R/load_engine.R"); suppressMessages(load_engine(code)); 
  for (th in 2:5) { x <- suppressWarnings(suppressMessages(screens_e2e("config/esco_isco.yml", code, through = th))); ex <- dir.exists(x$root); f <- if (ex) list.files(x$root, recursive = TRUE, all.files = TRUE, include.dirs = TRUE)
    say("through screen %d: stopped %s, copy left %s, %d entries: %s", th, x$stopped$reason %||% "no", ex, length(f), paste(head(f, 12), collapse = " | "))
    if (ex) { u <- unlink(x$root, recursive = TRUE); say("   again unlink: %s", dir.exists(x$root)); u <- unlink(x$root, recursive = TRUE, force = TRUE); say("   with force: %s", dir.exists(x$root)); gc(); unlink(x$root, recursive = TRUE, force = TRUE); say("   after gc: %s", dir.exists(x$root)); f <- list.files(x$root, recursive = TRUE, all.files = TRUE, full.names = TRUE); for (g in head(f, 5)) say("   %s mode %s remove: %s", basename(g), format(file.info(g)$mode), tryCatch(file.remove(g), warning = function(w) conditionMessage(w))) } } }
