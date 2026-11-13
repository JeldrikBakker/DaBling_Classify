# Offline test that the GUI screen modules exist and that the removed Legacy layer stays removed (task 15 part B).
# The Legacy modules (mod_project, mod_enrichment, mod_labelling, mod_benchmark), R/gui_actions.R, R/legacy/ and the
# unloaded base ports (R/utils_*.R, R/packages.R) were removed; git history is their archive (docs/DECISIONS.md).
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)   # one explicit load order

test_that("every screen module has a UI and a server", {
  mods <- c("data", "setup", "classes", "texts", "batches", "coding", "design", "results", "settings")
  expect_true(all(vapply(paste0(mods, "_ui"), exists, logical(1))))
  expect_true(all(vapply(paste0(mods, "_server"), exists, logical(1))))
})

test_that("the Legacy layer is gone and nothing refers to it", {
  gone <- c("R/legacy", "R/gui_actions.R", "R/mod_project.R", "R/mod_enrichment.R", "R/mod_labelling.R", "R/mod_benchmark.R", "R/packages.R")
  expect_false(any(file.exists(file.path(root, gone))))
  expect_length(list.files(file.path(root, "R"), pattern = "^utils_.*\\.R$"), 0L)
  for (f in c("project_ui", "enrichment_ui", "labelling_ui", "benchmark_ui", "gui_run_benchmark", "gui_load_project")) expect_false(exists(f), info = f)
  files <- c(file.path(root, "app.R"), list.files(file.path(root, c("R", "scripts")), pattern = "\\.R$", full.names = TRUE))
  hits <- unlist(lapply(files, function(f) grep("wb_legacy|source\\(.*(modules-|legacy/|utils_)", readLines(f, warn = FALSE), value = TRUE)))
  expect_length(hits, 0L)
})
