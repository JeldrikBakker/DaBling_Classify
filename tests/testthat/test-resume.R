# Task 16 part B -- resuming per job type. Each job is killed at an exact place (job_test_kill_point: the child process
# kills itself when WB_TEST_KILL_AT names the place), resumed with Resume (job_resume), and its artefacts are compared with
# an UNINTERRUPTED run of the same job in a second copy of the project: byte-identical after the parity test's volatile
# list (reviewer, task 16 decision 2; helper-parity.R). Real detached jobs (the supervisor of part A), offline, the fixture.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

res_project <- function(population = FALSE) {
  P <- fixture_project(); cfg <- P$cfg; cfg$policy <- list(information = "research")
  if (population) { po <- as.data.table(arrow::read_parquet(file.path(root, "tests", "fixtures", "mini_nace_population.parquet")))[, company_name := ""]
    arrow::write_parquet(po, file.path(P$root, "population.parquet")); cfg <- intake_add_file(cfg, list(path = "population.parquet", role = "unlabelled"), root = P$root) }
  p <- intake_save_config(cfg, "fx", root = P$root); list(root = P$root, cfg = load_config(path = p, root = P$root), cfg_path = p)
}
res_wait <- function(job, r, secs = 900) { t0 <- Sys.time()
  while (job_busy(job) && as.numeric(difftime(Sys.time(), t0, units = "secs")) < secs) { job_poll(job, r); Sys.sleep(0.3) }
  job_poll(job, r); job$state }
res_cleanup <- function(r) withr::defer({
  for (d in list.dirs(file.path(r, "runs", "jobs"), recursive = FALSE)) { pp <- .job_pid_read(d); if (!is.na(pp$pid)) .job_kill_tree(pp$pid) }
  f <- file.path(r, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1]))
}, envir = parent.frame())
# run `fn(args)` as a job killed at `kill`, check it is shown as interrupted, Resume it, and wait for the end
kill_and_resume <- function(r, action, fn, args, kill) {
  job <- job_new()
  job_run(job, r, action, fn, args = args, env = c(WB_TEST_KILL_AT = kill))
  st <- res_wait(job, r)
  testthat::expect_identical(st, "interrupted", info = paste(utils::tail(job$logs[[action]], 20), collapse = "\n"))
  testthat::expect_true(any(grepl(paste("test kill point:", kill), job$logs[[action]], fixed = TRUE)))
  it <- job_interrupted(r); testthat::expect_length(it, 1L)
  job_resume(job, r, it[[1]]$id)
  testthat::expect_identical(res_wait(job, r), "finished", info = paste(utils::tail(job$logs[[action]], 25), collapse = "\n"))
  testthat::expect_length(job_interrupted(r), 0L)
  invisible(list(job = job, interrupted = it[[1]]))
}

test_that("DESIGN RUN: killed halfway through row 3, resumed: rows 1-2 are taken over, the rest runs again; = an uninterrupted run", {
  A <- res_project(); B <- res_project(); res_cleanup(A$root)
  rows <- "majority\nlogreg\nlogreg + fastText -> stack\nfastText"
  fA <- design_save(design_new(A$cfg, A$root, "res", rows), A$cfg, A$root); fB <- design_save(design_new(B$cfg, B$root, "res", rows), B$cfg, B$root)
  x <- kill_and_resume(A$root, "design run", design_run_job, list(root = A$root, design_path = fA, sample_n = NA, cfg_path = A$cfg_path, engine_root = root),
                       "design_row_mid:3")
  expect_true(any(grepl("resuming the interrupted run", x$job$logs[["design run"]], fixed = TRUE)))
  suppressWarnings(suppressMessages(design_run(B$cfg, B$root, fB, sample_n = NULL)))
  m <- parity_expect(A$root, B$root, "design run resumed")                                        # the whole project tree
  expect_true(any(grepl("row03/result.json$", m$pkey))); expect_false(any(grepl("row_result\\.rds$", m$pkey)))   # the checkpoints are gone
  expect_length(Sys.glob(file.path(A$root, "runs", "design", "*", "res_v1", "*")), 1L)                         # one run folder: resumed in place
})

test_that("PROMOTION: killed right after its first lockbox line, resumed under the SAME run id: counted once, no line twice; = uninterrupted", {
  A <- res_project(); B <- res_project(); res_cleanup(A$root)
  rows <- "majority\nlogreg\nfastText"
  fA <- design_save(design_new(A$cfg, A$root, "pr", rows), A$cfg, A$root); fB <- design_save(design_new(B$cfg, B$root, "pr", rows), B$cfg, B$root)
  lb <- function(r) { f <- file.path(r, "runs", "lockbox_access.jsonl"); if (!file.exists(f)) return(data.table())
    rbindlist(lapply(readLines(f), function(x) as.data.table(jsonlite::fromJSON(x)[c("run_id", "method", "scope", "what")])), fill = TRUE) }
  x <- kill_and_resume(A$root, "promotion", results_promote_job, list(root = A$root, design_path = fA, rows = c(2L, 3L), reason = "resume test",
                                                                     cfg_path = A$cfg_path, engine_root = root), "lockbox_logged")
  killed_run <- basename(x$interrupted$run_dir[1])
  la <- lb(A$root); expect_true(killed_run %in% la$run_id)                                                      # the interrupted run ...
  expect_identical(nrow(la[run_id == killed_run]), 2L)                                                          # ... finished under its id: its two reads, once each
  expect_false(any(duplicated(la[, .(run_id, scope, what)])))
  expect_true(file.exists(file.path(A$root, "runs", killed_run, "promotion.json")))
  for (rw in c(2L, 3L)) suppressWarnings(suppressMessages(design_promote_row(B$cfg, B$root, fB, rw, "resume test")))
  lbB <- lb(B$root)
  expect_identical(lockbox_uses(A$root), lockbox_uses(B$root)); expect_identical(lockbox_uses(A$root), 2L)        # one counted use per promoted row
  expect_identical(sort(paste(la$method, la$scope, la$what)), sort(paste(lbB$method, lbB$scope, lbB$what)))       # the same lines as uninterrupted
  m <- parity_expect(A$root, B$root, "promotions, one of them resumed")                           # the whole tree, both run folders
  expect_identical(sum(grepl("^runs/<ID>/promotion\\.json$", m$pkey)), 2L)
})

test_that("SEARCH: killed halfway through rung 2, resumed from the rung-1 checkpoint; = an uninterrupted search (the budget does not bind here)", {
  # identity is guaranteed while the time budget does not bind (reviewer, task 16 decision 4): budget 60 min, the search takes seconds
  A <- res_project(); B <- res_project(); res_cleanup(A$root)
  sp <- c("logreg", "tf-idf", "fastText", "logreg + fastText -> vote")
  x <- kill_and_resume(A$root, "search", design_search_job, list(root = A$root, name = "rs", objective = "top1", policy = "research", time_budget_min = 60,
                                                                cfg_path = A$cfg_path, engine_root = root, r_min = 60L, eta = 2, rows = sp), "search_rung_mid:2")
  expect_true(any(grepl("search resumed after rung 1", x$job$logs[["search"]], fixed = TRUE)))
  suppressWarnings(suppressMessages(design_search(B$cfg, B$root, "rs", objective = "top1", policy = "research",
                                                  constraints = list(time_budget_min = 60, llm_calls = 0, llm_tokens = 0), r_min = 60L, eta = 2, rows = sp)))
  m <- parity_expect(A$root, B$root, "search resumed")
  expect_false(any(grepl("checkpoint\\.rds$", m$pkey)))
  sm <- jsonlite::read_json(Sys.glob(file.path(A$root, "runs", "search", "*", "rs", "*", "summary.json")))
  expect_true(is.null(sm$resumed)); expect_true(sm$highest_rung >= 2L)                                         # not bound: no resume note
})

test_that("SEARCH with a binding budget after a resume: the summary says it was resumed (decision 4)", {
  A <- res_project(); res_cleanup(A$root)
  sp <- c("logreg", "tf-idf", "fastText", "logreg + fastText -> vote")
  job <- job_new()
  job_run(job, A$root, "search", design_search_job, args = list(root = A$root, name = "rb", objective = "top1", policy = "research", time_budget_min = 60,
                                                               cfg_path = A$cfg_path, engine_root = root, r_min = 60L, eta = 2, rows = sp), env = c(WB_TEST_KILL_AT = "search_rung_mid:2"))
  expect_identical(res_wait(job, A$root), "interrupted")
  d <- dirname(Sys.glob(file.path(A$root, "runs", "search", "*", "rb", "*", "checkpoint.rds")))
  s <- suppressWarnings(suppressMessages(design_search(A$cfg, A$root, "rb", objective = "top1", policy = "research", resume_dir = d,
                                                       constraints = list(time_budget_min = 1e-4, llm_calls = 0, llm_tokens = 0), r_min = 60L, eta = 2, rows = sp)))
  expect_false(is.na(s$summary$stopped)); expect_identical(s$summary$resumed$after_rung, 1L); expect_match(s$summary$resumed$note, "end point may differ")
})

test_that("POPULATION: scored in chunks, killed after chunk 2, resumed (the dev fit is used again); = one uninterrupted, unchunked scoring", {
  A <- res_project(TRUE); B <- res_project(TRUE); res_cleanup(A$root)
  fA <- design_save(design_new(A$cfg, A$root, "po", "logreg\nlogreg + fastText -> stack"), A$cfg, A$root)
  fB <- design_save(design_new(B$cfg, B$root, "po", "logreg\nlogreg + fastText -> stack"), B$cfg, B$root)
  x <- kill_and_resume(A$root, "population", population_job, list(root = A$root, design_path = fA, row = 2L, cfg_path = A$cfg_path, engine_root = root, chunk = 40L),
                       "population_chunk:2")
  expect_true(any(grepl("the dev fit .* is used again", x$job$logs[["population"]])))
  expect_length(Sys.glob(file.path(A$root, "runs", "population_fit", "*", "*")), 1L)                           # fitted once
  fd <- suppressWarnings(suppressMessages(population_fit_dev(B$cfg, B$root, fB, 2L)))
  suppressMessages(population_score(B$cfg, B$root, fd$dir))                                                    # one chunk (the default 5,000 > 150 records)
  m <- parity_expect(A$root, B$root, "population resumed (with its dev fit)")
  expect_true(any(grepl("population_predictions\\.parquet$", m$pkey))); expect_false(any(grepl("/chunks/", m$pkey)))
})

test_that("chunked population scoring equals unchunked scoring (every text predicted on its own)", {
  A <- res_project(TRUE)
  f <- design_save(design_new(A$cfg, A$root, "pc", "logreg\nlogreg + fastText -> stack"), A$cfg, A$root)
  for (rw in 1:2) { fd <- suppressWarnings(suppressMessages(population_fit_dev(A$cfg, A$root, f, rw)))
    a <- suppressMessages(population_score(A$cfg, A$root, fd$dir, chunk = 7L)); b <- suppressMessages(population_score(A$cfg, A$root, fd$dir))
    pa <- arrow::read_parquet(file.path(a$dir, "population_predictions.parquet")); pb <- arrow::read_parquet(file.path(b$dir, "population_predictions.parquet"))
    expect_identical(pa, pb, info = paste("row", rw)) }
})
