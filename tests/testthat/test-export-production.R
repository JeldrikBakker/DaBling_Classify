# Task 14b part A: the production export of one promoted pipeline. In a clean session (--vanilla, a library with only the
# export's packages) the export predicts exactly what the promotion predicted (contract-equal); the declaration check
# (findGlobals over the functions reachable from predict_new) finds no gap; nothing from the exclusion list is exported;
# LLM rows, the tie-breaker and promotions without saved artefacts are refused; a promoted plugin row exports and runs.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project()
DF <- design_save(design_new(P$cfg, P$root, "prod", "logreg\nlogreg + fastText -> stack\nfastText -> prior_adjust"), P$cfg, P$root)
RUN <- suppressWarnings(suppressMessages(design_run(P$cfg, P$root, DF, sample_n = NULL)))
test_texts <- function(run_dir) {
  ref <- as.data.table(arrow::read_parquet(file.path(run_dir, "predictions_full.parquet"))); rc <- units_role_cols(P$cfg)
  rec <- proj_read_records(P$cfg, proj_path(P$root, P$cfg$paths$test)); rr <- rec[match(unique(ref$doc_id), as.character(rec$orgnr))]
  cov <- as.data.frame(setNames(lapply(setdiff(names(rc), "primary"), function(k) rr[[rc[[k]]]]), setdiff(names(rc), "primary")))
  list(ref = ref, texts = rr[[rc$primary]], cov = if (ncol(cov)) cov else NULL, ids = as.character(rr$orgnr))
}
check_export <- function(run_dir) {
  out <- export_production(P$cfg, P$root, run_dir, out_dir = file.path(tempfile("ex"), "e")); tt <- test_texts(run_dir)
  x <- export_run_clean(out, tt$texts, tt$cov, ids = tt$ids); e <- as.data.table(x$pred); setkey(e, doc_id, rank); r <- copy(tt$ref); setkey(r, doc_id, rank)
  expect_identical(e$doc_id, r$doc_id); expect_identical(e$code, r$code); expect_identical(e$rank, r$rank); expect_true(max(abs(e$score - r$score)) <= 1e-8)
  cl <- export_classify_missing(x$missing, out); expect_length(cl$fail, 0L)
  expect_true(all(c("score_calibrated", "route", "threshold_used") %in% names(e))); expect_true(all(e[rank == 1L]$route %in% c("auto", "manual"))); expect_true(all(is.na(e[rank > 1L]$score_calibrated)))
  # the routing equals the workbench's: the promotion's calibrator and the export's thresholds applied in this session
  a <- readRDS(file.path(run_dir, "artefacts.rds")); th <- jsonlite::read_json(file.path(out, "artefacts", "thresholds.json"), simplifyVector = TRUE)
  t1 <- r[rank == 1L]; pc <- apply_calibration(a$calibrator, t1$score); tc <- th$per_class$threshold[match(t1$code, th$per_class$class)]; tc[is.na(tc)] <- th$global
  expect_equal(e[rank == 1L]$score_calibrated, pc, tolerance = 1e-8); expect_identical(e[rank == 1L]$route, ifelse(pc >= tc, "auto", "manual"))
  # exclusions: no test-set file, lockbox log, GUI module, LLM cache, data/processed, other run folders
  fs <- list.files(out, recursive = TRUE); for (bad in EXPORT_FORBIDDEN) expect_false(any(grepl(bad, fs, fixed = TRUE)), info = bad)
  expect_false(any(grepl("^mod_|gui_actions|jobs\\.R|i18n\\.R", basename(fs))))
  m <- jsonlite::read_json(file.path(out, "MANIFEST.json")); f1 <- m$files[[1]]; expect_identical(digest::digest(file = file.path(out, f1$file), algo = "sha256"), f1$sha256)
  lk <- names(jsonlite::read_json(file.path(out, "renv.lock"))$Packages); expect_true("data.table" %in% lk); expect_false("shiny" %in% lk)
  rd <- paste(readLines(file.path(out, "README.md")), collapse = "\n"); expect_match(rd, "Provenance"); expect_match(rd, "Model card"); expect_match(rd, "locked test set")
  invisible(list(out = out, x = x, cl = cl))
}

test_that("a registered row (logreg) exports and predicts in a clean session exactly what its promotion predicted", {
  pr <- design_promote_row(P$cfg, P$root, DF, 1L, "export test: registered row"); r <- check_export(pr$run_dir)
  expect_length(r$cl$unreachable, 0L); expect_true("method_tfidf_logreg.R" %in% list.files(file.path(r$out, "R")))
  expect_false(any(c("design_exec.R", "rag.R", "layers.R") %in% list.files(file.path(r$out, "R"))))     # only what the declarations name
})

test_that("composed rows (stack; prior_adjust) export: the dev-fitted parts applied, no dev texts or training core in the export", {
  for (i in 2:3) { pr <- design_promote_row(P$cfg, P$root, DF, i, sprintf("export test: composed row %d", i)); r <- check_export(pr$run_dir)
    m <- readRDS(file.path(r$out, "artefacts", "model.rds")); expect_null(m$ctx$docs); expect_null(m$ctx$cfg$.tuning); expect_equal(sum(nzchar(m$ctx$core$text)), 0L)
    rb <- design_parse_row(jsonlite::read_json(file.path(pr$run_dir, "promotion.json"))$text); ids <- unique(unlist(lapply(rb$stages, function(s) vapply(s$branches, `[[`, "", "id"))))
    expect_false(any(names(r$cl$unreachable) %in% unlist(lapply(ids, function(b) DESIGN_BLOCKS[[b]]$declares$files))))   # only other blocks' branches
    # after the executor split (task 15 part B) only two entries remain, both outside these rows' paths: the scorer's layer
    # branch (cosine over layers; the row has none) and prior_adjust's macro-F1 tuning (the export applies a fixed alpha)
    expect_true(all(sub(" \\(called by.*$", "", r$cl$unreachable) %in% c("register_layer_method", ".macro_f1_vec")), info = paste(r$cl$unreachable, collapse = "; "))
    expect_true(file.exists(file.path(r$out, "artefacts", "ft_model.bin"))) }
})

test_that("refused: LLM rows, the tie-breaker, promotions without saved artefacts; an export is never overwritten", {
  pr <- design_promote_row(P$cfg, P$root, DF, 1L, "x"); a <- file.path(pr$run_dir, "artefacts.rds"); b <- tempfile(); file.copy(a, b); unlink(a)
  expect_error(export_production(P$cfg, P$root, pr$run_dir, out_dir = tempfile()), "not exportable"); file.copy(b, a)
  out <- export_production(P$cfg, P$root, pr$run_dir, out_dir = file.path(tempfile("ex"), "e")); expect_error(export_production(P$cfg, P$root, pr$run_dir, out_dir = out), "never overwritten")
  # a promotion record of a tie-breaker / RAG row (constructed: such rows cannot be promoted without an LLM budget / neighbour map on the fixture)
  pj <- jsonlite::read_json(file.path(pr$run_dir, "promotion.json"))
  for (txt in c("logreg -> tiebreak", "logreg -> RAG (top 10)")) { d <- tempfile("pr"); dir.create(d); file.copy(list.files(pr$run_dir, full.names = TRUE), d)
    pj$text <- txt; pj$policy <- "production"; jsonlite::write_json(pj, file.path(d, "promotion.json"), auto_unbox = TRUE)
    expect_error(export_production(P$cfg, P$root, d, out_dir = tempfile()), if (grepl("RAG", txt)) "LLM step" else "tie-breaker") }
})

test_that("a promoted plugin row (the R template) exports and runs in the clean session", {
  d <- tempfile("methods"); dir.create(d); file.copy(file.path(root, "methods", "TEMPLATE_method.R"), d); st <- plugins_load(root, d); expect_identical(st$state, "valid")
  f <- design_save(design_new(P$cfg, P$root, "plug", "template_nb_r"), P$cfg, P$root)
  pr <- design_promote_row(P$cfg, P$root, f, 1L, "export test: plugin row"); r <- check_export(pr$run_dir)
  expect_true(file.exists(file.path(r$out, "methods", "TEMPLATE_method.R"))); expect_true("plugins.R" %in% list.files(file.path(r$out, "R")))
})

test_that("part B -- export validation: the evaluation subsample predicted by the export equals the promotion; logged as export-validation, not counted", {
  pr <- design_promote_row(P$cfg, P$root, DF, 2L, "export test: validation"); out <- export_production(P$cfg, P$root, pr$run_dir, out_dir = file.path(tempfile("ex"), "e"))
  n0 <- lockbox_uses(P$root); v <- export_validate(P$cfg, P$root, pr$run_dir, out)
  expect_true(v$same_ids && v$same_codes && v$same_ranks && v$same_routes); expect_true(v$max_score_diff <= 1e-8); expect_true(v$max_calibrated_diff <= 1e-8)
  expect_length(v$declaration_fail, 0L); expect_true(v$size_mb > 0); expect_true(v$texts_per_second > 0)
  expect_equal(lockbox_uses(P$root), n0)                                                      # not counted
  lg <- lapply(readLines(file.path(P$root, "runs", "lockbox_access.jsonl")), jsonlite::fromJSON); last <- lg[[length(lg)]]
  expect_identical(last$scope, "export-validation"); expect_match(last$reason, "no metric")
  expect_false("export-validation" %in% names(rv_lockbox(P$root)$method))                     # not in the counted view either
})

test_that("part B -- the Dockerfile is structurally valid (a broken one is not); the button exports a zip and logs it", {
  pr <- design_promote_row(P$cfg, P$root, DF, 1L, "x"); out <- export_production(P$cfg, P$root, pr$run_dir, out_dir = file.path(tempfile("ex"), "e"))
  expect_length(export_dockerfile_check(file.path(out, "Dockerfile")), 0L)
  expect_true(any(grepl(sprintf("^FROM rocker/r-ver:%s$", jsonlite::read_json(file.path(root, "renv.lock"))$R$Version), readLines(file.path(out, "Dockerfile")))))   # the lockfile's R, not the session's
  expect_match(paste(readLines(file.path(out, "README.md")), collapse = " "), "docker build")
  bad <- tempfile(); writeLines(c("RUN echo x", "ENTRYPOINT Rscript predict_cli.R", "FOO bar"), bad); e <- export_dockerfile_check(bad)
  expect_true(any(grepl("first instruction", e))); expect_true(any(grepl("unknown instruction", e))); expect_true(any(grepl("exec", e)))
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "prod_v1"); expect_match(paste(as.character(output$prod_export$html), collapse = ""), "Export for production")
    unlink(file.path(P$root, "reports", "out", "production"), recursive = TRUE)
    session$setInputs(prod_row = 1L, prod_go = 1); t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 300) { job_poll(job, P$root); Sys.sleep(0.5) }; job_poll(job, P$root)
    expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$results, 10), collapse = "\n"))
  })
  z <- Sys.glob(file.path(P$root, "reports", "out", "production", "*.zip")); expect_length(z, 1L); expect_true(any(grepl("export.R", utils::unzip(z, list = TRUE)$Name)))
  expect_true("production export" %in% results_log(P$cfg, P$root)$kind)
})
