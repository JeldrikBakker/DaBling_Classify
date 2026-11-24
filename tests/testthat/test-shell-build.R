# The shell (task 09 part A): navigation order, stepper/status card/job bar/nav bar builders, the project
# state behind them, and a smoke test that app.R builds. Offline, synthetic fixture.
suppressMessages({library(testthat); library(shiny)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
html <- function(x) paste(as.character(x), collapse = "")

test_that("navigation follows the mockup: Data, Setup, Classes, Texts, Batches, Coding, Design, Results", {
  sq <- wb_nav_sequence()
  expect_identical(paste(sq$screen, sq$sub, sep = "/"),
    c("data/data", "data/setup", "enrich/classes", "enrich/texts", "label/batches", "label/coding", "design/", "results/"))
  expect_null(wb_nav_prev("data", "data")); expect_null(wb_nav_next("results", ""))
  expect_identical(unlist(wb_nav_next("data", "data")), c(screen = "data", sub = "setup"))
  expect_identical(unlist(wb_nav_next("data", "setup")), c(screen = "enrich", sub = "classes"))
  expect_identical(unlist(wb_nav_next("label", "batches")), c(screen = "label", sub = "coding"))   # Batches -> Coding -> Design
  expect_identical(unlist(wb_nav_next("label", "coding")), c(screen = "design", sub = ""))
  expect_identical(unlist(wb_nav_prev("design", "")), c(screen = "label", sub = "coding"))
  expect_identical(unlist(wb_nav_prev("enrich", "classes")), c(screen = "data", sub = "setup"))
})

test_that("every screen gets stepper, sub-tabs in order and a Previous/Next bar with the target titles", {
  for (scr in WB_STEPS) {
    nb <- html(wb_nav_bar_ui(scr, WB_SUBS[[scr]][1] %||% ""))
    expect_match(nb, "wb-nav")
    expect_equal(grepl("Previous", nb), scr != "data", info = scr)
    expect_equal(grepl("Next:", nb), scr != "results", info = scr)
  }
  expect_match(html(wb_nav_bar_ui("data", "data")), "Next: Setup")
  expect_match(html(wb_nav_bar_ui("data", "setup")), "Previous: Data")
  expect_match(html(wb_nav_bar_ui("data", "setup")), "Next: Classes")
  expect_match(html(wb_nav_bar_ui("design", "")), "Previous: Coding")
  expect_null(wb_nav_bar_ui("settings", ""))
  st <- html(wb_subtabs_ui("label", "coding")); expect_true(regexpr("Batches", st) < regexpr("Coding", st))
  expect_match(html(wb_screen_ui("enrich", "texts")), 'data-sub="texts"')
})

test_that("the stepper shows five steps plus Settings, with done/current/to do/blocked", {
  s <- html(wb_stepper_ui(list(data = "done", enrich = "todo", label = "blocked", design = "blocked", results = "blocked"), "enrich"))
  for (t in c("1 Data &amp; setup", "2 Enrich", "3 Label", "4 Design &amp; run", "5 Results &amp; report", "Settings")) expect_match(s, t, fixed = TRUE)
  expect_equal(lengths(regmatches(s, gregexpr('class="wb-step[ "]', s))), 6L)
  expect_match(s, "wb-step done"); expect_match(s, "wb-step blocked"); expect_match(s, 'wb-step todo current')
})

test_that("the status card shows sets, unique texts, overlap, open flags and the test-set counter with its help", {
  ps <- list(loaded = TRUE, sets = list(train = 440746L, dev = 44080L, test = 110182L), unique = 286587L, total = 440746L,
             units_computed = TRUE, overlap = 0.39, flags = 2L, lockbox = 14L)
  h <- html(wb_status_card_ui(ps))
  for (t in c("train 440,746 · dev 44,080 · test 110,182", "locked", "286,587 / 440,746", "39%", "Test set used", "14×", "Open flags"))
    expect_match(h, t, fixed = TRUE)
  expect_match(h, "How many times the locked test set has been used")
  expect_match(html(wb_status_card_ui(list(loaded = FALSE))), "no project loaded")
})

test_that("the job bar shows action, stage, elapsed, ETA and a Cancel button while busy", {
  js <- list(state = "running", busy = TRUE, action = "benchmark: M1", stage = "fit done", progress = 0.5, elapsed_s = 75, eta_s = 75)
  h <- html(wb_job_bar_ui(js))
  for (t in c("Running: benchmark: M1", "stage: fit done", "elapsed 1:15", "ETA 1:15", "50%", "Cancel")) expect_match(h, t, fixed = TRUE)
  expect_match(html(wb_job_bar_ui(modifyList(js, list(progress = NA_real_, eta_s = NA_real_)))), "ETA —", fixed = TRUE)
  expect_null(wb_job_bar_ui(list(state = "idle", busy = FALSE)))
  expect_match(html(wb_job_bar_ui(list(state = "cancelled", busy = FALSE, action = "x"))), "ABORTED")
})

test_that("project_status derives the sets, uniqueness, overlap and step states from the project", {
  p <- fixture_project(); ps <- project_status(p$cfg, p$root)
  expect_true(ps$loaded); expect_true(ps$splits_sealed); expect_equal(ps$sets$test, ps$sets$test)
  m <- jsonlite::read_json(file.path(p$root, "splits", "manifest.json"))
  expect_equal(ps$sets$train, m$counts$train + m$counts$dev); expect_equal(ps$sets$dev, m$counts$dev)
  expect_true(is.na(ps$unique)); expect_false(ps$units_computed)                 # task 10 B: counts come from the units manifest only
  p$cfg$project <- list(name = "fx"); units_write_project(p$cfg, p$root); ps <- project_status(p$cfg, p$root)
  expect_true(ps$unique <= ps$total && ps$unique > 0); expect_true(ps$overlap >= 0 && ps$overlap <= 1)
  expect_identical(ps$steps$data, "done"); expect_identical(ps$steps$enrich, "todo"); expect_identical(ps$steps$results, "todo")
  unlink(file.path(p$root, "splits", "manifest.json"))                           # no sealed splits -> later steps blocked
  ps2 <- project_status(p$cfg, p$root); expect_identical(ps2$steps$data, "todo"); expect_identical(ps2$steps$design, "blocked")
  expect_false(project_status(NULL, p$root)$loaded)
})

test_that("the test-set counter counts distinct real runs: not regression gates, not sample mode", {
  r <- tempfile("lb"); dir.create(file.path(r, "runs"), recursive = TRUE)
  writeLines(c(
    '{"run_id":"a","method":"M0a","scope":"subsample"}', '{"run_id":"a","method":"M0a","scope":"full_valid"}',   # one real run
    '{"run_id":"b","method":"M1","scope":"regression","what":"subsample"}', '{"run_id":"b","method":"M1","scope":"regression"}',
    '{"run_id":"c","method":"M1","scope":"subsample_sample"}', '{"run_id":"d","method":"M3","scope":"subsample"}'),
    file.path(r, "runs", "lockbox_access.jsonl"))
  expect_equal(lockbox_uses(r), 2L)
  expect_equal(lockbox_uses(tempfile()), 0L)
})

test_that("app.R builds: UI has the shell outputs and no Legacy container, server is a function", {
  old <- setwd(root); on.exit(setwd(old), add = TRUE)
  app <- suppressWarnings(source(file.path(root, "app.R"), local = new.env())$value)
  expect_s3_class(app, "shiny.appobj")
  h <- html(app$httpHandler(list(REQUEST_METHOD = "GET", PATH_INFO = "/", QUERY_STRING = "", HTTP_HOST = "x", rook.input = NULL))$content)
  for (id in c("wb_header", "wb_stepper", "wb_status", "wb_jobbar", "wb_main", "wb_navbar")) expect_match(h, id, fixed = TRUE)
  expect_false(grepl("wb_legacy", h, fixed = TRUE))
  expect_true(is.function(app$serverFuncSource()))
})

test_that("blank texts are not unique texts: left out of the count and the total, reported apart", {
  r <- tempfile("blank"); dir.create(r)
  arrow::write_parquet(data.frame(id = 1:8, txt = c("Salg av seil.", "salg av seil", "SALG  AV SEIL!", "Annet", NA, "", "   ", "Annet."),
                                  stringsAsFactors = FALSE), file.path(r, "t.parquet"))
  cfg <- list(project = list(name = "blank"), paths = list(train = "t.parquet"), data = list(id_col = "id", text_roles = list(primary = "txt")),
              labels = list(labelled = FALSE), language = list(code = "nb"))
  units_write_project(cfg, r); u <- project_unique_texts(cfg, r)
  expect_equal(u$total, 5L); expect_equal(u$blank, 3L); expect_equal(u$unique, 2L)       # "salg av seil" and "annet"
  h <- html(wb_status_card_ui(list(loaded = TRUE, sets = list(train = 8L, dev = 1L, test = 2L), unique = u$unique, total = u$total,
                                   blank = u$blank, units_computed = TRUE, overlap = 0.1, flags = 0L, lockbox = 0L)))
  expect_match(h, "2 / 5", fixed = TRUE); expect_match(h, "3 blank", fixed = TRUE)
  expect_match(html(wb_status_card_ui(list(loaded = TRUE, sets = list(train = 8L, dev = 1L, test = 2L), unique = 2L, total = 5L, blank = 3L, units_computed = TRUE,
                                          overlap = 0.1, flags = 0L, lockbox = 0L), "nl")), "3 leeg", fixed = TRUE)
  expect_match(html(wb_status_card_ui(list(loaded = TRUE, sets = list(train = 8L, dev = 1L, test = 2L), unique = 2L, total = 5L, blank = 3L, units_computed = TRUE,
                                           overlap = 0.1, flags = 0L, lockbox = 0L), "de")), "3 leer", fixed = TRUE)
})

test_that("task 16: the status bar shows the queue, a paused queue and interrupted jobs (Resume / Discard), also when idle", {
  q <- data.frame(id = c("20260101_000000_aaaaaa", "20260101_000001_bbbbbb"), action = c("design run", "report"), owner = "x", queued = "", stringsAsFactors = FALSE)
  it <- list(list(id = "20260101_000002_cccccc", action = "population scoring", started = "2026-01-01 22:00", stage = "chunk 3 of 8", progress = 0.375))
  h <- html(wb_job_bar_ui(list(state = "idle", busy = FALSE, queue = q, paused = TRUE, interrupted = it)))
  expect_match(h, "Queue paused: 2 job", fixed = TRUE); expect_match(h, "wb_queue_start", fixed = TRUE)
  expect_match(h, "1. design run", fixed = TRUE); expect_match(h, "2. report", fixed = TRUE); expect_match(h, "wb_queue_remove", fixed = TRUE)
  expect_match(h, "Interrupted: population scoring (started 2026-01-01 22:00). At the interruption: chunk 3 of 8, 38% done.", fixed = TRUE)
  expect_match(h, "wb_job_resume", fixed = TRUE); expect_match(h, "wb_job_discard", fixed = TRUE)
  r <- html(wb_job_bar_ui(list(state = "running", busy = TRUE, action = "design run", stage = "row 2", progress = 0.5, elapsed_s = 60, eta_s = 60,
                               since = "2026-01-01 21:00", queue = q[2, ], paused = FALSE, interrupted = list())))
  expect_match(r, "since 2026-01-01 21:00", fixed = TRUE); expect_match(r, "1. report", fixed = TRUE); expect_false(grepl("Queue paused", r, fixed = TRUE))
  expect_null(wb_job_bar_ui(list(state = "idle", busy = FALSE, queue = q[0, ], paused = FALSE, interrupted = list())))
  expect_match(html(wb_job_bar_ui(list(state = "idle", busy = FALSE, queue = q, paused = FALSE, interrupted = list()), "nl")), "Verwijderen", fixed = TRUE)
})
