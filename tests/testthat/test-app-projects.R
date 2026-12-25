# Task 17 part F -- choosing a project in the REAL app and a real browser (tests/browser/app_projects.js): the user's own
# config.yml is open first; another project is opened while a job runs and one waits; each keeps its own setup, runs, labels
# and model choice; the read-only files stay byte-identical; a project without its data files is explained on every screen.
# Offline; needs node + playwright. The setup job is held with the hook job_test_hold_point.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("REAL APP: open, lock and switch projects while jobs run; every project keeps its own; nothing read-only is written", {
  skip_if_not(.node_ok(), "node with playwright is not available")
  p <- fixture_project(); r <- p$root; cfg <- p$cfg; cfg$.root <- NULL; cfg$policy <- list(information = "research"); cfg$labels$coders <- list("coder_01", "coder_02")
  own <- load_config(path = intake_save_config(cfg, "config", root = r), root = r)
  suppressWarnings(suppressMessages({ health_run(own, r); x <- run_benchmark(own, method_id = "M1_stem_maxcode", mode = "full", root = r, regression = TRUE)
    batch_from_spec(own, r, list(purpose = "audit", source = x$run_dir, size = 12L, min_per_class = 1L, coders = c("coder_01", "coder_02"), overlap = 0, by = "coder_01", seed = 3L, design = "stratified"))
    screen4_script(own, r, "own", "majority\nlogreg", sample_n = 10000L) }))
  put <- function(name, f = identity) { c <- cfg; c$project$name <- name; c$paths$splits <- file.path("splits", name)
    writeLines(c("# written by hand", yaml::as.yaml(f(c))), file.path(r, "config", paste0(name, ".yml")), useBytes = TRUE) }
  put("ship"); put("gone", function(c) { c$paths$train <- "elsewhere/train_x.parquet"; c$paths$test <- "test_x.parquet"; c }); add_code(r)
  sha <- function() vapply(file.path(r, "config", c("ship.yml", "gone.yml", "schema.yml")), function(f) digest::digest(file = f, algo = "sha256"), ""); h <- sha()
  us <- file.path(r, "user_settings.json"); choice <- list(fx = list(provider = "ollama", model = "m1", embedding_model = "e1"), ship = list(provider = "openai_compat", model = "m2"))
  withr::with_envvar(c(WB_USER_SETTINGS = us), user_setting_set("llm_choice", choice))
  hold <- file.path(r, "HOLD"); port <- app_port()
  app <- app_start(r, port, c(WB_TEST_HOLD_AT = "setup_job", WB_TEST_HOLD_FILE = hold, WB_USER_SETTINGS = us, OPENAI_API_KEY = ""))
  withr::defer({ if (app$is_alive()) app$kill(); f <- file.path(r, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1])) })
  lf <- file.path(r, "projects.log")
  suppressWarnings(system2("node", c(file.path(root, "tests", "browser", "app_projects.js"), sprintf("http://127.0.0.1:%d/", port), shQuote(r), shQuote(hold)), stdout = lf, stderr = lf))
  out <- readLines(lf, warn = FALSE, encoding = "UTF-8"); ln <- grep("^(OK|FAIL) ", out, value = TRUE); if (nzchar(Sys.getenv("WB_SHOW"))) cat(ln, sep = "\n")
  log <- readLines(file.path(r, "app_test.log"), warn = FALSE)
  expect_match(utils::tail(out, 1L), "^DONE ", info = paste(utils::tail(c(out, log), 20), collapse = "\n")); expect_identical(length(ln), 32L)
  for (l in ln) expect_match(l, "^OK ", info = l)
  expect_length(grep("Warning: Error in", log, value = TRUE), 0L); expect_identical(sha(), h)
  expect_identical(jsonlite::fromJSON(paste(readLines(us), collapse = "\n"), simplifyVector = FALSE)$llm_choice[names(choice)], choice)
})
