# Offline test that the GUI shell builds and the action layer is present (task 04 Part A).
# The reactive servers need real data and are exercised interactively / by the parity test
# (Part C); here we only assert the UI constructs and the gui_actions functions exist.
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)   # one explicit load order

test_that("the four-tab UI builds and all module servers exist", {
  skip_if_not_installed("shiny"); skip_if_not_installed("DT")
  suppressPackageStartupMessages({library(shiny); library(DT)})
  ui <- navbarPage("Classification Workbench", id = "nav",
    tabPanel("Project & data", project_ui("project")),
    tabPanel("Enrichment", enrichment_ui("enrich")),
    tabPanel("Labelling", labelling_ui("label")),
    tabPanel("Benchmark", benchmark_ui("bench")))
  html <- as.character(ui)
  expect_true(all(vapply(c("Project &amp; data", "Enrichment", "Labelling", "Benchmark"),
                         function(t) grepl(t, html, fixed = TRUE), logical(1))))
  expect_true(all(vapply(c("project_server", "enrichment_server", "labelling_server", "benchmark_server"),
                         exists, logical(1))))
})

test_that("gui_actions defines one function per GUI action", {
  expect_true(all(vapply(c("gui_load_project", "gui_make_splits", "gui_run_benchmark",
                           "gui_render_report", "gui_enrich_classes", "gui_enrich_texts"),
                         exists, logical(1))))
})

test_that("gui_load_project fails cleanly on a bad path and loads with NULL (startup order)", {
  # the startup bug: an empty/dir-like config name must give a readable error, not yaml's
  # "Permission denied" on the config/ directory.
  expect_error(gui_load_project("config", root = root), "config file not found")
  expect_error(load_config(path = file.path(root, "config")), "directory, not a file")
  skip_if_not(file.exists(file.path(root, "train_norwaydata_2026-01-13.parquet")),
              "real data absent (CI)")
  pj <- gui_load_project(NULL, root = root)          # NULL -> default config, no crash
  expect_true(is.list(pj) && !is.null(pj$cfg))
})

test_that("gui_enrich_texts honours the full-test confirmation gate (B1)", {
  cfg <- load_config(root = root)
  ok  <- gui_enrich_texts(cfg, target = "full", confirmed = TRUE, plan_only = TRUE,
                          root = root, progress = function(m) invisible())
  expect_true(ok$ok && identical(ok$target, "full") && identical(ok$script_args, "--target=full"))
  no  <- gui_enrich_texts(cfg, target = "full", confirmed = FALSE, plan_only = TRUE,
                          root = root, progress = function(m) invisible())
  expect_false(no$ok)
  expect_match(no$message, "confirmation")
})

test_that("no legacy module is sourced by the app or scripts", {
  # only the project's own code (not the gitignored pristine base 10867983/ or renv/)
  files <- c(file.path(root, "app.R"),
             list.files(file.path(root, "R"), pattern = "\\.R$", full.names = TRUE),
             list.files(file.path(root, "scripts"), pattern = "\\.R$", full.names = TRUE))
  files <- files[file.exists(files) & !grepl("/R/legacy/", files)]
  hits <- unlist(lapply(files, function(f) {
    ls <- readLines(f, warn = FALSE)
    grep("source\\(.*(modules-data|modules-enrichment|modules-scoring|modules-settings|legacy/)", ls, value = TRUE)
  }))
  expect_length(hits, 0L)
})
