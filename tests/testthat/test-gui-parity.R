# test-gui-parity.R -- the GUI = engine parity umbrella (task 15 part A): the five screens, GUI path vs script path.
# (The three task-04/08 benchmark-wiring tests compared run_benchmark() with gui_run_benchmark(), the Legacy Benchmark
# tab's wrapper; both were removed in task 15 part B. The Design screen's run is covered by the screen-4 block below.)
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)   # one explicit load order

# ==== task 15 part A, item 1: the parity umbrella -- one block per screen ===================================================
# For each of the five screens, the GUI path (the module in testServer, its buttons, the ONE background job through job_run
# as in the app) on copy A and the script path (R/screens_cli.R, what scripts/15_screens.R runs) on copy B produce
# byte-identical project trees, after stripping the documented volatile fields (helper-parity.R, PARITY_VOLATILE; the same
# list in docs/DECISIONS.md). The screens run in order on the same two copies, so each comparison also covers everything
# the earlier screens wrote.

A <- parity_project(); B <- parity_project()
job <- do.call(shiny::reactiveValues, as.list(job_new()))
cfgA <- function() load_config(path = A$cfg_path, root = A$root)
cfgB <- function() load_config(path = B$cfg_path, root = B$root)
USER <- "coder_01"; FIXES <- c("inconsistent", "eval_sample"); ES <- list(min = 15L, target = 60L)

test_that("screen 1 (health check, setup fixes, Next = lock): GUI = script", {
  ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(data_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$flushReact(); session$setInputs(health_run = 1); parity_wait(job, A$root, "health") })
  nx <- shiny::reactiveVal(NULL); ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(setup_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en", next_trigger = nx, goto = function(s) invisible()), {
    session$flushReact(); session$setInputs(es_min = ES$min, es_target = ES$target, cutoff = "")
    for (f in FIXES) session$setInputs(fix = list(i = f, v = TRUE))
    session$setInputs(apply = 1); parity_wait(job, A$root, "setup"); session$flushReact()
    nx(1); session$flushReact() })
  expect_true(isTRUE(cfgA()$setup$locked))
  x <- screen1_script(cfgB(), B$root, fixes = FIXES, params = list(min_per_class = ES$min, eval_target = ES$target, cutoff = NULL))
  expect_true(isTRUE(x$cfg$setup$locked)); expect_identical(cfgA()$setup$splits_version, x$cfg$setup$splits_version)
  m <- parity_expect(A$root, B$root, "screen 1"); expect_true(any(grepl("^splits/", m$pkey)))
})

test_that("screen 2 (Apply layers, Mark as seen): GUI = script", {
  ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(classes_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en", user = function() USER), {
    session$flushReact(); session$setInputs(apply = 1); parity_wait(job, A$root, "layers"); session$flushReact()
    for (id in names(built())) if (!isTRUE(built()[[id]]$negative)) { session$setInputs(open = list(i = id)); session$setInputs(mark_seen = id); session$flushReact() } })
  x <- screen2_script(cfgB(), B$root, by = USER); expect_true(length(x$layers) > 0L)
  m <- parity_expect(A$root, B$root, "screen 2"); expect_true(any(grepl("layers", m$pkey)))
})

test_that("screen 3 (New batch -> Create; a label on the first card): GUI = script", {
  # the score source: the same regression run in both copies (M0b: no class layers, so the copy's own reference manifest needs none)
  src <- lapply(list(A, B), function(P) { cfg <- if (identical(P, A)) cfgA() else cfgB(); fixture_reference_manifest(cfg, P$root, list(), methods = "M0b_tfidf_logreg")
    suppressMessages(run_benchmark(cfg, method_id = "M0b_tfidf_logreg", mode = "full", root = P$root, regression = TRUE))$run_dir })
  code <- txt_sort(unique(arrow::read_parquet(file.path(A$root, "train.parquet"))$nace_21_code))[1]
  ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(batches_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en", user = function() USER), {
    session$flushReact(); session$setInputs(new = 1); session$setInputs(purpose = list(p = "audit", n = 1))
    session$setInputs(design = "stratified", source = src[[1]], size = 40, min_per_class = 2, threshold = NA, pps = TRUE, coders = c("coder_01", "coder_02"), overlap = "0.2", gold_share = "0")
    session$setInputs(create = 1); parity_wait(job, A$root, "batches") })
  bid <- batches_list(cfgA(), A$root)$id; expect_length(bid, 1L)
  shiny::testServer(coding_server, args = list(root = A$root, active_cfg = shiny::reactiveVal(cfgA()), lang = function() "en", user = function() USER), {
    session$setInputs(coder = USER); session$setInputs(batch = bid); session$flushReact()
    session$setInputs(choose = list(c = code, v = "drilldown", r = -1, n = 1)); session$setInputs(save = 1) })
  spec <- list(purpose = "audit", coders = c("coder_01", "coder_02"), overlap = 0.2, gold_share = 0, by = USER,
               design = "stratified", source = src[[2]], size = 40, min_per_class = 2, pps = TRUE, threshold = NULL)
  x <- screen3_script(cfgB(), B$root, spec, USER, code)
  expect_equal(nrow(labels_read(cfgA(), A$root)), 1L); expect_equal(nrow(labels_read(cfgB(), B$root)), 1L)
  m <- parity_expect(A$root, B$root, "screen 3"); expect_true(any(grepl("^labels/", m$pkey)))
})

test_that("screen 4 (Run a design on dev: saved first, then the one job): GUI = script", {
  ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(design_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(dsl = "majority\nlogreg", name = "par", objective = "top1", sample = 10000, llm_calls = 0, llm_tokens = 0)
    session$elapse(500); session$setInputs(run = 1); parity_wait(job, A$root, "design") })
  x <- screen4_script(cfgB(), B$root, "par", "majority\nlogreg", sample_n = 10000L)
  m <- parity_expect(A$root, B$root, "screen 4"); expect_true(any(grepl("^runs/design/", m$pkey)))
})

test_that("screen 5 (report figures, research bundle, promotion, Export for production): GUI = script", {
  skip_if_not(nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  ac <- shiny::reactiveVal(cfgA())
  shiny::testServer(results_server, args = list(root = A$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "par_v1"); session$flushReact()
    session$setInputs(rep_formats = "html", rep_go = 1); parity_wait(job, A$root, "results")
    session$setInputs(exp_bundle = 1); parity_wait(job, A$root, "results")
    session$setInputs(promote_rows = 2L, reason = "parity test", promote_go = 1); parity_wait(job, A$root, "results"); session$flushReact()
    session$setInputs(prod_row = 2L, prod_go = 1); parity_wait(job, A$root, "results") })
  d <- Sys.glob(file.path(B$root, "experiments", "*", "par_v1.yml")); run <- dirname(Sys.glob(file.path(B$root, "runs", "design", "*", "par_v1", "*", "summary.json"))[1])
  x <- screen5_script(cfgB(), B$root, d, run, promote = list(row = 2L, reason = "parity test"))
  expect_true(dir.exists(x$production)); expect_true(file.exists(x$report))
  m <- parity_expect(A$root, B$root, "screen 5")
  expect_true(any(m$kind == "report figures")); expect_true(any(grepl("^reports/out/bundles/", m$pkey))); expect_true(any(grepl("^reports/out/production/", m$pkey)))
})

test_that("the volatile list is not vacuous: a changed result value IS a difference", {
  f <- Sys.glob(file.path(B$root, "runs", "design", "*", "par_v1", "*", "summary.json"))[1]; skip_if(is.na(f))
  s <- jsonlite::read_json(f); s$table[[1]]$top1 <- -1; jsonlite::write_json(s, f, auto_unbox = TRUE, digits = NA)
  m <- parity_compare(A$root, B$root); expect_true(any(!m$same & grepl("summary\\.json$", m$pkey)))
})

test_that("the derived-hash map only pairs hashes of aligned files: a changed layer content hash IS a difference", {
  f <- Sys.glob(file.path(B$root, "data", "processed", "*", "layers", "titles.nb_v1", "manifest.json"))[1]; skip_if(is.na(f))
  s <- jsonlite::read_json(f); s$content_sha256 <- paste(rev(strsplit(s$content_sha256, "")[[1]]), collapse = ""); jsonlite::write_json(s, f, auto_unbox = TRUE, digits = NA)
  m <- parity_compare(A$root, B$root); expect_true(any(!m$same & grepl("titles\\.nb_v1/manifest\\.json$", m$pkey)))
})
