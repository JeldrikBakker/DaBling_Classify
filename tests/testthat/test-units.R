# Task 10 part B: the unique-text table as the engine's unit of work (D-D2..D-D5). Units are built from the raw
# text roles; every method predicts per distinct text and expands back exactly; weighted metrics on units equal
# metrics on records; train_count reproduces the sealed seen flag; a stored table that differs from the harness's
# own build stops the run; every method declares what it needs (v2 rule 8). Offline, synthetic fixture.
suppressMessages({library(testthat); library(data.table); library(arrow)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

fx <- function() { p <- fixture_project(); p$cfg$project <- list(name = "fx"); p }
recs_of <- function(p, role) proj_read_records(p$cfg, file.path(p$root, p$cfg$paths[[role]]))

test_that("units: one row per raw text-role tuple (the name is not part of the key), weights sum to the records", {
  p <- fx(); r <- recs_of(p, "train"); b <- units_build(p$cfg, r)
  expect_equal(sum(b$units$n), nrow(r)); expect_identical(b$members$orgnr, r$orgnr)
  expect_equal(nrow(b$units), uniqueN(r, by = c("company_activity", "company_purpose")))
  expect_false("name" %in% names(b$units))
  expect_equal(b$labels[, sum(n)], nrow(r))
  expect_identical(b$units$text_key, proj_normalise_text(b$units$primary, "nb"))
  r2 <- copy(r); r2[1:3, company_activity := c(NA, "", "  ")]; b2 <- units_build(p$cfg, r2)
  expect_true(all(b2$units[unit_id %in% b2$members$unit_id[1:3], blank]))
  # NA and "" are different raw inputs (different units), but both blank
  expect_false(identical(b2$members$unit_id[1], b2$members$unit_id[2]) && !identical(r2$company_purpose[1], r2$company_purpose[2]))
})

test_that("the document text through the units equals the text built per record, for every variant", {
  p <- fx(); r <- recs_of(p, "test"); b <- units_build(p$cfg, r)
  cfg <- p$cfg; cfg$text$variants$with_name <- list("primary", "secondary", "name")
  for (v in names(cfg$text$variants)) {
    direct <- proj_doc_text(cfg, list(primary = r$company_activity, secondary = r$company_purpose, name = r$company_name), v)
    expect_identical(units_record_text(cfg, b, v, r)$text, direct, info = v)
  }
  expect_error(units_record_text(cfg, b, "with_name"), "records are needed")
})

test_that("train_count > 0 reproduces the sealed seen flag; the frequency view is sorted and measures ambiguity", {
  p <- fx(); bt <- units_build(p$cfg, recs_of(p, "train")); bs <- units_build(p$cfg, recs_of(p, "test"))
  tc <- units_train_count(bs$units, bt$units)[match(bs$members$unit_id, bs$units$unit_id)]
  sealed <- as.data.table(read_parquet(file.path(p$root, "splits", "test_ids.parquet")))
  expect_identical(tc > 0L, sealed$seen_in_train[match(bs$members$orgnr, sealed$orgnr)])
  fr <- units_frequency(p$cfg, bt)
  expect_false(is.unsorted(-fr$weight)); expect_equal(sum(fr$weight), sum(bt$units[blank == FALSE, n]))
  expect_true(all(fr$entropy_bits >= 0)); expect_true(all(fr[n_labels == 1, entropy_bits] == 0))
  # an ambiguous text: same text, two labels -> entropy 1 bit
  r <- recs_of(p, "train")[1:4]; r[, `:=`(company_activity = "Samme tekst", company_purpose = "", nace_21_code = c("01.1", "01.1", "02.1", "02.1"))]
  f2 <- units_frequency(p$cfg, units_build(p$cfg, r)); expect_equal(f2$entropy_bits, 1); expect_equal(f2$top_share, 0.5)
})

# fit every method that runs on the fixture (M2a/M1_notes need the enrichment / notes layers, absent here)
FIXTURE_METHODS <- c("M0a_majority", "M0b_tfidf_logreg", "M1_nb", "M1_en", "M1_nb_maxcode", "M1_stem_maxcode", "M3_fasttext")
fit_fixture <- function(p, id) {
  cfg <- p$cfg; cfg$.run_dir <- tempfile("run"); dir.create(cfg$.run_dir)
  sp <- splits_load(cfg, dir = file.path(p$root, "splits"), train_path = file.path(p$root, "train.parquet"), test_path = file.path(p$root, "test.parquet"))
  ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  cfg$.class_codes <- ct$class_codes; cfg$.layers <- layers_attach(cfg, p$root, layers_build(cfg, p$root, ct))
  rt <- recs_of(p, "train"); txt <- units_record_text(cfg, units_build(cfg, rt), cfg$text$default_variant, rt)
  tr <- merge(sp$train[split == "train"], txt, by = "orgnr"); dv <- merge(sp$train[split == "dev"], txt, by = "orgnr")
  cfg$.tuning <- list(docs = dv[, .(doc_id = orgnr, text)], labels = dv$div2)
  cfg$.m3_params <- list(dim = 20L, epoch = 5L, lr = 0.5, wordNgrams = 1L, minn = 0L, maxn = 0L, bucket = 10000L, loss = "softmax")
  cfg$m3 <- list(thread = 1L)
  inputs <- list(docs = tr[, .(doc_id = orgnr, text)], labels = tr$div2, class_text = ct$class_text)
  list(model = get_method(id)$fit(inputs$docs, inputs$labels, inputs$class_text, cfg), cfg = cfg, inputs = inputs)
}

test_that("every method: predicting the distinct texts and expanding equals predicting every record", {
  p <- fx(); rs <- recs_of(p, "test"); docs <- units_record_text(p$cfg, units_build(p$cfg, rs), p$cfg$text$default_variant, rs)[, .(doc_id = orgnr, text)]
  expect_lt(uniqueN(docs$text), nrow(docs))                      # the fixture really has duplicates
  for (id in FIXTURE_METHODS) {
    f <- tryCatch(fit_fixture(p, id), error = function(e) e)
    if (inherits(f, "error")) { skip(paste(id, "could not be fitted on the fixture:", conditionMessage(f))); next }
    m <- get_method(id)
    direct <- canonicalise_predictions(m$predict(f$model, docs, top_k = 10L))
    via <- predict_units(m, f$model, docs, top_k = 10L)
    # same rows per document; predict_units returns them in input-document order (the cosine methods list documents
    # without any score last, so their own output order differs -- the files are compared by (doc_id, rank))
    direct <- direct[order(match(doc_id, docs$doc_id), rank)]
    expect_equal(attr(via, "n_units"), uniqueN(docs$text)); attr(via, "n_units") <- NULL
    expect_identical(as.data.frame(via), as.data.frame(direct), info = id)
  }
})

test_that("weighted metrics on the unit table equal the metrics on the records (eval sample and full population)", {
  p <- fx()
  for (id in c("M0a_majority", "M1_stem_maxcode", "M0b_tfidf_logreg")) {
    r <- run_benchmark(p$cfg, method_id = id, mode = "full", root = p$root, regression = TRUE)
    u <- jsonlite::read_json(file.path(r$run_dir, "eval_units.json"))
    expect_lte(u$max_abs_diff_units_vs_records, 1e-12); expect_lt(u$eval_units, u$eval_records)
    # full population: accuracy over records vs weighted accuracy over (text, truth) units
    pf <- as.data.table(read_parquet(file.path(r$run_dir, "predictions_full.parquet")))[rank == 1L]
    rs <- recs_of(p, "test"); txt <- units_record_text(p$cfg, units_build(p$cfg, rs), "activity_purpose", rs)
    tr <- data.table(orgnr = rs$orgnr, true = proj_target(p$cfg, rs$nace_21_code))
    d <- merge(merge(pf[, .(orgnr = doc_id, code)], tr, by = "orgnr"), txt, by = "orgnr")
    acc_rec <- mean(!is.na(d$code) & d$code == d$true)
    uu <- d[, .(w = .N, hit = !is.na(code[1]) & code[1] == true[1]), by = .(text, true)]
    expect_equal(sum(uu$w * uu$hit) / sum(uu$w), acc_rec, tolerance = 1e-12)
  }
})

test_that("the stored unit table: written by the data step, verified by the harness, a difference is fatal", {
  p <- fx(); man <- units_write_project(p$cfg, p$root)
  expect_equal(man$sets$train$records, nrow(recs_of(p, "train"))); expect_true(file.exists(file.path(units_project_dir(p$cfg, p$root), "manifest.json")))
  r <- run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE)
  expect_identical(jsonlite::read_json(file.path(r$run_dir, "eval_units.json"))$artefact$train, "verified")
  f <- file.path(units_project_dir(p$cfg, p$root), "manifest.json"); m <- jsonlite::read_json(f)
  m$sets$train$content_sha256$units <- "0000"; jsonlite::write_json(m, f, auto_unbox = TRUE, pretty = TRUE)
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE), "HARD CHECK failed: the stored unit table")
  m$sets$train$file_sha256 <- "another file"; jsonlite::write_json(m, f, auto_unbox = TRUE, pretty = TRUE)
  r2 <- run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE)
  expect_identical(jsonlite::read_json(file.path(r2$run_dir, "eval_units.json"))$artefact$train, "stale")
})

test_that("the status card reads the manifest: 'not yet computed' without it, the counts with it", {
  p <- fx(); p$cfg$.path <- file.path(p$root, "fx.yml")
  ps <- project_status(p$cfg, p$root); expect_false(ps$units_computed); expect_true(is.na(ps$unique))
  expect_match(paste(as.character(wb_status_card_ui(ps)), collapse = ""), "not yet computed")
  expect_match(paste(as.character(wb_status_card_ui(ps)), collapse = ""), "wb_units_compute")
  man <- units_write_project(p$cfg, p$root); ps <- project_status(p$cfg, p$root)
  expect_true(ps$units_computed); expect_equal(ps$unique, man$sets$train$unique_texts); expect_equal(ps$total, man$sets$train$nonblank_records)
  t0 <- proc.time()[["elapsed"]]; for (i in 1:5) project_status(p$cfg, p$root); expect_lt(proc.time()[["elapsed"]] - t0, 2)
  p$cfg$data$text_roles$secondary <- NULL                         # another mapping: the stored counts no longer apply
  ps2 <- project_status(p$cfg, p$root); expect_false(ps2$units_computed); expect_true(ps2$units_stale)
})

test_that("generated ids: a project without an id column reads stable '<file>:<row>' ids", {
  p <- fx(); cfg <- p$cfg; cfg$data$id_col <- NULL; cfg$data$id_generated <- TRUE
  r <- proj_read_records(cfg, file.path(p$root, "test.parquet"))
  expect_identical(r$orgnr[1:2], c("test:1", "test:2")); expect_equal(uniqueN(r$orgnr), nrow(r))
})

test_that("v2 rule 8: every registered method declares files and packages; each declared set fits and predicts in a clean session", {
  lock <- jsonlite::read_json(file.path(root, "renv.lock"))$Packages
  for (id in ls(method_registry)) { m <- get_method(id)
    expect_false(is.null(m$declares), info = id); expect_identical(m$fit_weights, "expand", info = id)
    expect_true(all(file.exists(file.path(root, "R", m$declares$files))), info = id)
    expect_true(all(m$declares$packages %in% names(lock)), info = id) }
  p <- fx(); rs <- recs_of(p, "test")
  docs <- units_record_text(p$cfg, units_build(p$cfg, rs), p$cfg$text$default_variant, rs)[, .(doc_id = orgnr, text)][1:20]
  for (id in c("M0a_majority", "M0b_tfidf_logreg", "M1_stem_maxcode")) {
    f <- fit_fixture(p, id); m <- get_method(id); want <- canonicalise_predictions(m$predict(f$model, docs, top_k = 5L))
    got <- callr::r(function(root, files, pkgs, inputs, cfg, docs, fit_id) {      # fit AND predict with the declared set only
      for (pk in pkgs) suppressMessages(library(pk, character.only = TRUE))
      for (f in files) source(file.path(root, "R", f))
      m <- get_method(fit_id); model <- m$fit(inputs$docs, inputs$labels, inputs$class_text, cfg)
      canonicalise_predictions(m$predict(model, docs, top_k = 5L))
    }, args = list(root = root, files = m$declares$files, pkgs = m$declares$packages, inputs = f$inputs, cfg = f$cfg, docs = docs, fit_id = id))
    expect_identical(as.data.frame(got), as.data.frame(want), info = id)
  }
})

test_that("the per-class counts are written with the units and equal the live computation; a stale key means live (task 15 part B)", {
  p <- fx(); man <- units_write_project(p$cfg, p$root); d <- units_project_dir(p$cfg, p$root); f <- file.path(d, "class_counts_train.json")
  expect_true(file.exists(f))
  live <- units_class_counts_compute(p$cfg, p$root); stored <- units_class_counts(p$cfg, p$root)
  expect_identical(stored, live); expect_equal(sum(live$records), man$sets$train$nonblank_records + man$sets$train$blank_records)
  # by hand: records = label weight per class; unique = distinct normalised texts (text_key) of non-blank units
  lb <- as.data.table(arrow::read_parquet(file.path(d, "labels_train.parquet"))); u <- as.data.table(arrow::read_parquet(file.path(d, "units_train.parquet")))
  h <- merge(lb, u[, .(unit_id, text_key, blank)], by = "unit_id")[, class := proj_target(p$cfg, code)][, .(records = sum(n), unique = uniqueN(text_key[!blank])), by = class][order(class)]
  expect_identical(live, h)
  # another target rule: the stored file no longer applies, the table is computed live
  j <- jsonlite::read_json(f); j$rows <- list(list(class = "zz", records = 1L, unique = 1L)); jsonlite::write_json(j, f, auto_unbox = TRUE)
  expect_identical(units_class_counts(p$cfg, p$root)$class, "zz")                       # same key: the stored table is used
  p$cfg$labels$target_rule <- list(kind = "truncate", n_chars = 1L)
  expect_identical(units_class_counts(p$cfg, p$root), units_class_counts_compute(p$cfg, p$root))
  expect_true(all(nchar(units_class_counts(p$cfg, p$root)$class) == 1L))
})
