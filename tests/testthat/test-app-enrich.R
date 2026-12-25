# Task 17 part D -- class enrichment in the REAL app and a real browser (tests/browser/app_enrich.js), with a fake LLM server
# on this machine (helper-llm.R): estimate, trial, full run with its maximum; another project is opened while the job runs;
# registered layers without content are named and built again by Apply layers. Offline; needs node + playwright.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("REAL APP: enrich the classes of one project while another is opened; the result, and nothing else, is in the first", {
  skip_if_not(.node_ok(), "node with playwright is not available")
  s <- fake_llm(); p <- fixture_project(); r <- p$root; cfg <- p$cfg; cfg$.root <- NULL; cfg$policy <- list(information = "research"); cfg$classification$name <- "TESTCLASS"
  cfg$llm <- list(provider = "ollama", model = "cfg-model", base_url = s$url, num_ctx = 2048L, external_allowed = FALSE, external_reason = "")
  put <- function(file, name) { c <- cfg; c$project$name <- name; f <- file.path(r, "config", file); dir.create(dirname(f), showWarnings = FALSE); writeLines(c("# written by hand", yaml::as.yaml(c)), f, useBytes = TRUE); f }
  put("config.yml", "fx"); ship <- put("ship.yml", "ship"); add_code(r); n <- nrow(class_enrich_v3_inputs(p$cfg, r))
  us <- file.path(r, "user_settings.json"); withr::with_envvar(c(WB_USER_SETTINGS = us), user_setting_set("llm_choice", list(fx = list(provider = "ollama", model = "test:1b"))))
  hold <- file.path(r, "HOLD"); port <- app_port(); h <- digest::digest(file = ship)
  app <- app_start(r, port, c(WB_TEST_HOLD_AT = "enrich_job", WB_TEST_HOLD_FILE = hold, WB_USER_SETTINGS = us, OPENAI_API_KEY = ""))
  withr::defer({ if (app$is_alive()) app$kill(); f <- file.path(r, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1])) })
  lf <- file.path(r, "enrich.log")
  suppressWarnings(system2("node", c(file.path(root, "tests", "browser", "app_enrich.js"), sprintf("http://127.0.0.1:%d/", port), shQuote(r), shQuote(hold), n), stdout = lf, stderr = lf))
  out <- readLines(lf, warn = FALSE, encoding = "UTF-8"); ln <- grep("^(OK|FAIL) ", out, value = TRUE); if (nzchar(Sys.getenv("WB_SHOW"))) cat(ln, sep = "\n")
  log <- readLines(file.path(r, "app_test.log"), warn = FALSE)
  expect_match(utils::tail(out, 1L), "^DONE ", info = paste(utils::tail(c(out, log), 20), collapse = "\n")); expect_identical(length(ln), 14L)
  for (l in ln) expect_match(l, "^OK ", info = l)
  expect_length(grep("Warning: Error in", log, value = TRUE), 0L); expect_identical(digest::digest(file = ship), h)
  q <- s$requests(); expect_identical(nrow(q), n); expect_identical(unique(q$model), "test:1b"); expect_false(anyDuplicated(q$code) > 0L)      # the model of Settings, one call per code over trial and full run
})
