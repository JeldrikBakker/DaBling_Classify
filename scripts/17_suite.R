# scripts/17_suite.R -- the offline test suite, one R process per test file, several at a time (task 17 part A).
#   Rscript scripts/17_suite.R [--jobs 3] [--timeout 45] [--only jobs,plugins] [--out runs/suite]
# The same files and expectations as testthat::test_dir("tests/testthat"); a file that crashes or hangs (--timeout,
# minutes) is reported and does not stop the others. One log per file and summary.csv in --out. Exit status 1 when a
# test failed, a file crashed or ran out of time. No network, no LLM call: OPENAI_API_KEY is emptied for the tests.
# The tests read and write non-ASCII text: outside UTF-8 a few of them fail for that reason only. A session that is not in
# UTF-8 is therefore switched to it here, for this process and for the test processes; when that is impossible: stop.
if (!isTRUE(l10n_info()$`UTF-8`)) { was <- Sys.getlocale("LC_CTYPE")
  for (l in c("C.UTF-8", "C.utf8", "en_US.UTF-8", "UTF-8")) if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", l))) && isTRUE(l10n_info()$`UTF-8`)) { Sys.setenv(LC_ALL = l); break }
  if (!isTRUE(l10n_info()$`UTF-8`)) stop("SUITE: the locale '", was, "' is not UTF-8 and no UTF-8 locale was found; start again with a UTF-8 locale, for example LC_ALL=C.UTF-8 Rscript scripts/17_suite.R", call. = FALSE)
  cat(sprintf("SUITE: the locale '%s' is not UTF-8; the tests run in %s\n", was, Sys.getenv("LC_ALL"))) }
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
jobs <- as.integer(flag("jobs", "3")); limit <- 60 * as.numeric(flag("timeout", "45")); out <- flag("out", file.path("runs", "suite"))
f <- list.files(file.path("tests", "testthat"), pattern = "^test-.*\\.R$"); only <- flag("only", "")
if (nzchar(only)) f <- f[sub("^test-(.*)\\.R$", "\\1", f) %in% strsplit(only, ",")[[1]]]
if (!length(f)) stop("no test files (start in the project folder)", call. = FALSE)
dir.create(out, recursive = TRUE, showWarnings = FALSE); f <- f[order(-file.size(file.path("tests", "testthat", f)))]
# the engine is loaded first: a few older files count on an earlier file of test_dir() having loaded it
one <- function(file) { source(file.path("R", "load_engine.R")); suppressWarnings(load_engine(getwd()))
  r <- as.data.frame(testthat::test_file(file.path("tests", "testthat", file), reporter = "summary", stop_on_failure = FALSE))
  c(expectations = sum(r$nb), failed = sum(r$failed), errors = sum(r$error), skipped = sum(r$skipped), warnings = sum(r$warning)) }
run <- list(); res <- list(); t0 <- Sys.time(); el <- function(t) as.numeric(difftime(Sys.time(), t, units = "secs"))
while (length(f) || length(run)) {
  while (length(f) && length(run) < jobs) { n <- f[1]; f <- f[-1]
    run[[n]] <- list(t = Sys.time(), p = callr::r_bg(one, list(n), stdout = file.path(out, paste0(n, ".log")), stderr = "2>&1", env = c(callr::rcmd_safe_env(), OPENAI_API_KEY = ""))) }
  Sys.sleep(0.5)
  for (n in names(run)) { x <- run[[n]]; late <- el(x$t) > limit; if (x$p$is_alive() && !late) next
    state <- "done"; if (x$p$is_alive()) { x$p$kill_tree(); state <- "timeout" }
    v <- if (state == "done") tryCatch(x$p$get_result(), error = function(e) NULL); if (is.null(v)) { if (state == "done") state <- "crashed"; v <- c(expectations = NA, failed = NA, errors = NA, skipped = NA, warnings = NA) }
    res[[n]] <- data.frame(file = n, state = state, as.list(v), seconds = round(el(x$t))); run[[n]] <- NULL
    cat(sprintf("%-32s %-8s %5s expectations, %s failed, %s errors, %s skipped, %ds\n", n, state, v[["expectations"]], v[["failed"]], v[["errors"]], v[["skipped"]], res[[n]]$seconds))
    if (state != "done") cat(paste0("  ", n, " (", state, "), end of its log: ", c("", utils::tail(readLines(file.path(out, paste0(n, ".log")), warn = FALSE), 6L))[-1]), sep = "\n")
    utils::write.csv(do.call(rbind, res), file.path(out, "summary.csv"), row.names = FALSE) }      # after every file: also there when the step is stopped
}
d <- do.call(rbind, res); utils::write.csv(d, file.path(out, "summary.csv"), row.names = FALSE); s <- function(k) sum(d[[k]], na.rm = TRUE); broken <- d$file[d$state != "done"]
cat(sprintf("SUITE: %d files, %d expectations, %d failed, %d errors, %d skipped, %.1f min%s\n", nrow(d), s("expectations"), s("failed"), s("errors"), s("skipped"), el(t0) / 60,
            if (length(broken)) paste("; not finished:", paste(broken, collapse = ", ")) else ""))
quit(save = "no", status = if (s("failed") + s("errors") > 0 || length(broken)) 1L else 0L)
