# Task 17 part C -- screens that hold still, in the REAL app and a real browser (tests/browser/app_still.js): without a job
# nothing is drawn again in 15 s, an open select stays open and selected text stays selected on all nine screens; unsaved
# input and the page itself survive a report job that runs, fails and succeeds, and the error message stays readable.
# Offline; needs node + playwright (and Quarto for the report). The report job is held with the hook job_test_hold_point.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("REAL APP: no job -> no screen is drawn again; unsaved input survives a job that runs, fails and succeeds", {
  skip_if_not(.node_ok(), "node with playwright is not available"); skip_if(!nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  code <- Sys.getenv("WB_STILL_CODE", root)                        # another code tree (to show that the test fails on older code)
  # the fixture project with something to see on every screen: a health result, coders, an audit batch and a design run
  p <- fixture_project(); cfg <- p$cfg; cfg$.root <- NULL; cfg$policy <- list(information = "research"); cfg$labels$coders <- list("coder_01", "coder_02")
  f <- intake_save_config(cfg, "config", root = p$root); cfg <- load_config(path = f, root = p$root)
  suppressWarnings(suppressMessages({ health_run(cfg, p$root)
    r <- run_benchmark(cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
    batch_from_spec(cfg, p$root, list(purpose = "audit", source = r$run_dir, size = 12L, min_per_class = 1L, coders = c("coder_01", "coder_02"), overlap = 0, by = "coder_01", seed = 3L, design = "stratified"))
    screen4_script(cfg, p$root, "still", "majority\nlogreg", sample_n = 10000L) }))
  add_code(p$root, code); dir.create(file.path(p$root, "reports"), showWarnings = FALSE); file.copy(file.path(code, "reports", "design_report.qmd"), file.path(p$root, "reports"))
  hold <- file.path(p$root, "HOLD"); port <- app_port()
  app <- app_start(p$root, port, c(WB_TEST_HOLD_AT = "report_job", WB_TEST_HOLD_FILE = hold, WB_USER_SETTINGS = file.path(p$root, "user_settings.json"), OPENAI_API_KEY = ""))
  withr::defer({ if (app$is_alive()) app$kill(); f <- file.path(p$root, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1])) })
  lf <- file.path(p$root, "still.log")
  suppressWarnings(system2("node", c(file.path(root, "tests", "browser", "app_still.js"), sprintf("http://127.0.0.1:%d/", port), shQuote(p$root), shQuote(hold)), stdout = lf, stderr = lf))
  out <- readLines(lf, warn = FALSE, encoding = "UTF-8")
  ln <- grep("^(OK|FAIL) ", out, value = TRUE); if (nzchar(Sys.getenv("WB_STILL_CODE"))) cat(ln, sep = "\n")
  expect_match(utils::tail(out, 1L), "^DONE ", info = paste(utils::tail(c(out, readLines(file.path(p$root, "app_test.log"), warn = FALSE)), 20), collapse = "\n"))
  expect_gt(length(ln), 80L)                                       # every check was made
  for (l in ln) expect_match(l, "^OK ", info = l)
})
