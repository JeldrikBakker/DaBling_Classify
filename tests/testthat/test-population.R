# Task 15 part A2 -- the unlabelled population path (reviewer, 2026-11-13). Acceptance on the fixture: score the population
# (a promoted row; under the research policy a dev row, labelled so) -> a first-phase audit of the auto-coded part (PPS,
# raised probability just above t, pi stored) -> a coding batch from the routed part -> coding labels in the reference set
# and the train pool -> a round, and a second round on a fresh audit with the check of the previous threshold. No test set
# is read and nothing is logged in the lockbox; the workbench and the production export score the population identically.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

lbn <- function(r) { f <- file.path(r, "runs", "lockbox_access.jsonl"); if (file.exists(f)) length(readLines(f, warn = FALSE)) else 0L }
pop_project <- function(policy = "research") {
  P <- fixture_project(); po <- as.data.table(arrow::read_parquet(file.path(root, "tests", "fixtures", "mini_nace_population.parquet")))[, company_name := ""]
  arrow::write_parquet(po, file.path(P$root, "population.parquet")); cfg <- P$cfg; cfg$labels$coders <- list("coder_01", "coder_02"); cfg$policy <- list(information = policy)
  cfg <- intake_add_file(cfg, list(path = "population.parquet", role = "unlabelled"), root = P$root)
  p <- intake_save_config(cfg, "fx", root = P$root); list(root = P$root, cfg = load_config(path = p, root = P$root), pop = po)
}
P <- pop_project()
D <- design_save(design_new(P$cfg, P$root, "pop", "logreg\nlogreg + fastText -> stack"), P$cfg, P$root)
invisible(suppressWarnings(suppressMessages(design_run(P$cfg, P$root, D, sample_n = NULL))))                                        # screen 5 shows a design with a run
PR <- suppressWarnings(suppressMessages(design_promote_row(P$cfg, P$root, D, 1L, "population test: promoted row")))

test_that("a promoted row scores the population: contract + calibrated score + route; its own artefact; no test set, no lockbox line", {
  n0 <- lbn(P$root); s <- suppressMessages(population_score(P$cfg, P$root, PR$run_dir)); expect_equal(lbn(P$root), n0)
  for (f in c("population_predictions.parquet", "members.parquet", "units.parquet", "population.json", "summary.json")) expect_true(file.exists(file.path(s$dir, f)), info = f)
  pr <- as.data.table(arrow::read_parquet(file.path(s$dir, "population_predictions.parquet")))
  expect_silent(validate_contract(pr[, .(doc_id, code, score, rank)])); expect_setequal(unique(pr$doc_id), P$pop$orgnr)
  expect_true(all(pr[rank == 1L]$route %in% c("auto", "manual"))); expect_true(all(is.na(pr[rank > 1L]$score_calibrated)))
  j <- jsonlite::read_json(file.path(s$dir, "population.json")); expect_identical(j$source$kind, "promotion"); expect_false(j$test_read)
  expect_match(j$scope, "no test set read, no lockbox entry"); expect_equal(j$file$records, nrow(P$pop))
  expect_identical(s$dir, population_runs(P$cfg, P$root)$dir[1]); expect_true("population" %in% label_score_sources(P$cfg, P$root)$kind)
  expect_true("population scoring" %in% results_log(P$cfg, P$root)$kind)
})

test_that("a dev row scores the population under the research policy only, labelled as a dev fit; refused under production", {
  n0 <- lbn(P$root); fd <- suppressWarnings(suppressMessages(population_fit_dev(P$cfg, P$root, D, 2L))); expect_equal(lbn(P$root), n0)
  expect_identical(fd$fit$kind, "dev fit"); expect_match(fd$fit$label, "not measured on the locked test set"); expect_false(fd$fit$test_read)
  s <- suppressMessages(population_score(P$cfg, P$root, fd$dir)); j <- jsonlite::read_json(file.path(s$dir, "population.json"))
  expect_identical(j$source$kind, "dev fit"); expect_match(j$source$label, "research policy"); expect_equal(lbn(P$root), n0)
  Q <- pop_project("production"); Dq <- design_save(design_new(Q$cfg, Q$root, "pq", "logreg", policy = "production"), Q$cfg, Q$root)
  expect_error(population_fit_dev(Q$cfg, Q$root, Dq, 1L), "only under the research policy")
  R0 <- fixture_project(); expect_error(population_score(R0$cfg, R0$root, PR$run_dir), "no file with role 'unlabelled'")     # a project without a population file
})

test_that("the workbench and the production export score the population identically (one predict function)", {
  PR2 <- suppressWarnings(suppressMessages(design_promote_row(P$cfg, P$root, D, 2L, "population test: composed row")))
  for (run in list(PR$run_dir, PR2$run_dir)) {
    s <- suppressMessages(population_score(P$cfg, P$root, run)); w <- as.data.table(arrow::read_parquet(file.path(s$dir, "population_predictions.parquet")))
    out <- export_production(P$cfg, P$root, run, out_dir = file.path(tempfile("ex"), "e"))
    x <- export_run_clean(out, P$pop$company_activity, data.frame(secondary = P$pop$company_purpose, name = P$pop$company_name), ids = P$pop$orgnr)
    e <- as.data.table(x$pred); setkey(e, doc_id, rank); setkey(w, doc_id, rank)
    expect_identical(e$code, w$code); expect_identical(e$rank, w$rank); expect_identical(e$route, w$route)
    expect_equal(max(abs(e$score - w$score)), 0); expect_equal(max(abs(e$score_calibrated - w$score_calibrated), na.rm = TRUE), 0)
    expect_true(any(grepl("production_predict", readLines(file.path(out, "predict.R"))))); expect_true("production.R" %in% list.files(file.path(out, "R"))) }
})

test_that("first-phase audit: frame = the auto-coded part, PPS with g highest just above t, pi stored; with one global threshold = the existing design", {
  fd <- suppressWarnings(suppressMessages(population_fit_dev(P$cfg, P$root, D, 2L))); s <- suppressMessages(population_score(P$cfg, P$root, fd$dir))
  fr <- population_frame(P$cfg, P$root, s$dir); expect_true(all(c("p", "t", "route", "margin") %in% names(fr))); expect_identical(fr$route == "auto", fr$p >= fr$t)
  b <- batch_read(P$cfg, P$root, batch_from_spec(P$cfg, P$root, list(purpose = "audit", source = s$dir, size = 20, coders = "coder_01", by = "t"))$manifest$id)
  m <- b$manifest; expect_identical(m$source$role, "unlabelled"); expect_identical(m$design$kind, "threshold"); expect_match(m$design$frame, "first phase")
  expect_true(all(b$units$unit_id %in% fr[route == "auto"]$unit_id)); expect_true(all(b$units$pi > 0 & b$units$pi <= 1)); expect_equal(b$units$weight, b$units$n / b$units$pi)
  # with a single global threshold the margin design is the existing threshold design on the calibrated score
  g <- copy(fr[route == "auto"]); g[, t := 0.3][, margin := (p - t) / (1 - t)]; g <- g[p >= 0.3]
  if (nrow(g) > 3L) expect_equal(.threshold_pi(g$margin, 3, 0, 0.05, g$n)$pi, .threshold_pi(g$p, 3, 0.3, 0.05, g$n)$pi, tolerance = 1e-12)
  expect_gt(nrow(unit_texts(P$cfg, P$root, b)), 0L)
})

test_that("coding from the routed part; coding labels enter the reference set and the train pool; rounds with a fresh audit and the previous check", {
  Pc <- pop_project(); Dc <- design_save(design_new(Pc$cfg, Pc$root, "pc", "logreg + fastText -> stack"), Pc$cfg, Pc$root)
  fd <- suppressWarnings(suppressMessages(population_fit_dev(Pc$cfg, Pc$root, Dc, 1L))); s <- suppressMessages(population_score(Pc$cfg, Pc$root, fd$dir)); cfg <- Pc$cfg; r <- Pc$root
  fr <- population_frame(cfg, r, s$dir); skip_if(!any(fr$route == "manual"), "no routed unit in this fixture run")
  a <- batch_read(cfg, r, batch_from_spec(cfg, r, list(purpose = "audit", source = s$dir, size = 20, coders = "coder_01", by = "t"))$manifest$id)
  for (u in coder_queue(cfg, r, a, "coder_01")$todo$unit_id) label_write(cfg, r, a, u, "coder_01", "coded", label = a$units$pred1[a$units$unit_id == u], via = "drilldown")
  cb <- batch_read(cfg, r, batch_from_spec(cfg, r, list(purpose = "coding", source = s$dir, coders = "coder_02", mode = "blind", by = "t"))$manifest$id)
  expect_true(all(cb$units$unit_id %in% fr[route == "manual"]$unit_id)); expect_identical(cb$manifest$source$pools, "reference set and train pool")
  for (u in coder_queue(cfg, r, cb, "coder_02")$todo$unit_id) label_write(cfg, r, cb, u, "coder_02", "coded", label = "62.01", via = "drilldown")
  tp <- suppressWarnings(train_pool(cfg, r)); expect_true(all(cb$units$unit_id %in% tp$unit_id)); expect_false(any(a$units$unit_id %in% tp$unit_id))   # audit labels never train
  expect_true(all(tp[unit_id %in% cb$units$unit_id]$set == "unlabelled"))
  rv <- reference_validated(cfg, r); expect_true(all(cb$units$unit_id %in% rv$unit_id))
  n0 <- lbn(r); r1 <- round_add(cfg, r, s$dir, a$manifest$id); expect_equal(lbn(r), n0)                                      # a round never reads the test labels
  expect_true(is.na(r1$threshold_used)); expect_identical(r1$thresholds$source_kind, "dev fit"); expect_equal(r1$coverage, mean(fr[, rep(route == "auto", n)]))
  expect_false(r1$test_labels_read)
  expect_error(round_add(cfg, r, s$dir, a$manifest$id), "FRESH")
  a2 <- batch_read(cfg, r, batch_from_spec(cfg, r, list(purpose = "audit", source = s$dir, size = 20, coders = "coder_01", by = "t", seed = 2))$manifest$id)
  expect_length(intersect(a2$units$unit_id, a$units$unit_id), 0L)                                                          # every audit is fresh
  for (u in coder_queue(cfg, r, a2, "coder_01")$todo$unit_id) label_write(cfg, r, a2, u, "coder_01", "coded", label = a2$units$pred1[a2$units$unit_id == u], via = "drilldown")
  r2 <- round_add(cfg, r, s$dir, a2$manifest$id); expect_equal(r2$round, 2L); expect_false(is.null(r2$previous_check$state))
  s2 <- suppressMessages(population_score(cfg, r, fd$dir))                                                                   # an audit of run 1 does not close a round of run 2
  a3 <- batch_read(cfg, r, batch_from_spec(cfg, r, list(purpose = "audit", source = s2$dir, size = 5, coders = "coder_01", by = "t", seed = 3))$manifest$id)
  expect_error(round_add(cfg, r, s$dir, a3$manifest$id), "drawn from population run")
})

test_that("screen 5 offers Score the population; the job writes a population run; screen 3 lists it as a score source", {
  D2 <- design_save(design_new(P$cfg, P$root, "pd", "majority"), P$cfg, P$root); invisible(suppressWarnings(suppressMessages(design_run(P$cfg, P$root, D2, sample_n = NULL))))
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new())); before <- nrow(population_runs(P$cfg, P$root))
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "pd_v1"); expect_match(paste(as.character(output$pop_score$html), collapse = ""), "dev row")      # an unpromoted row: a dev row, marked so
    session$setInputs(design = "pop_v1"); h <- paste(as.character(output$pop_score$html), collapse = ""); expect_match(h, "Score the population")
    session$setInputs(pop_row = 2L, pop_go = 1); t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 300) { job_poll(job, P$root); Sys.sleep(0.3) }; job_poll(job, P$root)
    expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$results, 10), collapse = "\n")) })
  expect_equal(nrow(population_runs(P$cfg, P$root)), before + 1L)
  shiny::testServer(batches_server, args = list(root = P$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "coder_01"), {
    session$setInputs(new = 1); session$setInputs(purpose = list(p = "audit", n = 1)); expect_match(paste(output$form$html, collapse = ""), "population") })
})

test_that("projects without a population file: no population path, nothing changes", {
  for (f in c("norway_nace.yml", "esco_isco.yml", "esco_none.yml")) { p <- file.path(root, "config", f); if (!file.exists(p)) next
    expect_null(proj_population_path(load_config(path = p, root = root)), info = f) }
})
