# Task 10 part A: the out-of-core source layer (every format + SQL), file roles with Replace/Remove, the one column
# mapping, the composed-text preview, the labelled share, the new config fields and their validation. Offline.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

recs <- data.frame(id = c("001", "002", "003", "004"), tekst = c("Bakeri og konditori", "Rørleggerarbeid", "Ærlig regnskap; revisjon", "Fiske"),
                   formaal = c("", "Rør", "Regnskap", "Fiske"), code = c("10.71", "43.22", NA, "03.11"), stringsAsFactors = FALSE)
mk_dir <- function() { d <- tempfile("intake"); dir.create(d); d }

test_that("csv (latin-1, ;) and txt (tab) are detected and read through DuckDB; NA and empty are missing", {
  d <- mk_dir()
  f1 <- file.path(d, "a.csv"); utils::write.csv2(recs, f1, row.names = FALSE, fileEncoding = "latin1")
  det <- src_detect_text(f1); expect_identical(det$delim, ";"); expect_identical(det$encoding, "latin-1"); expect_true(det$header)
  src_with(list(path = f1), function(h) {
    expect_identical(src_columns(h), c("id", "tekst", "formaal", "code"))
    p <- src_preview(h, 2L); expect_equal(nrow(p), 2L); expect_identical(p$id, c("001", "002"))      # ids stay text
    expect_equal(src_count(h), 4); expect_equal(src_labelled_count(h, "code"), 3)
    expect_identical(src_read_cols(h, "tekst")$tekst[3], "Ærlig regnskap; revisjon")
  }, root = d)
  f2 <- file.path(d, "b.txt"); utils::write.table(recs, f2, sep = "\t", row.names = FALSE, quote = FALSE, na = "")
  expect_identical(src_detect_text(f2)$delim, "\t")
  src_with(list(path = f2), function(h) { expect_equal(src_count(h), 4); expect_equal(src_labelled_count(h, "code"), 3) }, root = d)
})

test_that("parquet, xlsx (sheet), rds and RData (object) are readable; R files are converted in a child process", {
  d <- mk_dir()
  arrow::write_parquet(recs, file.path(d, "a.parquet"))
  src_with(list(path = "a.parquet"), function(h) { expect_equal(src_count(h), 4); expect_false(h$in_memory) }, root = d)
  file.copy(file.path(root, "tests", "fixtures", "intake_small.xlsx"), file.path(d, "a.xlsx"))
  src_with(list(path = "a.xlsx", options = list(sheet = "records")), function(h) {
    expect_true(h$in_memory); expect_equal(src_count(h), 3); expect_equal(src_labelled_count(h, "code"), 2) }, root = d)
  saveRDS(recs, file.path(d, "a.rds"))
  src_with(list(path = "a.rds"), function(h) { expect_equal(src_count(h), 4); expect_true(file.exists(h$converted)) }, root = d)
  other <- data.frame(x = 1:2); recs2 <- recs; save(recs2, other, file = file.path(d, "a.RData"))
  expect_setequal(src_rdata_objects(file.path(d, "a.RData")), c("other", "recs2"))
  expect_error(src_open(list(path = "a.RData"), root = d), "choose one")
  src_with(list(path = "a.RData", options = list(object = "recs2")), function(h) expect_equal(src_count(h), 4), root = d)
  expect_error(src_kind_from_path("x.doc"), "unsupported")
})

test_that("a SQL source (DuckDB table or query) runs the same intake operations inside the database", {
  d <- mk_dir(); db <- file.path(d, "reg.duckdb")
  con <- DBI::dbConnect(duckdb::duckdb(dbdir = db, shared_home = FALSE)); DBI::dbWriteTable(con, "register", recs); DBI::dbDisconnect(con, shutdown = TRUE)
  spec_t <- list(kind = "sql", sql = list(driver = "duckdb", dbdir = "reg.duckdb", table = "register"))
  src_with(spec_t, function(h) { expect_equal(src_count(h), 4); expect_equal(src_labelled_count(h, "code"), 3)
    expect_identical(names(src_preview(h, 1L)), names(recs)) }, root = d)
  spec_q <- list(kind = "sql", sql = list(driver = "duckdb", dbdir = "reg.duckdb", query = "SELECT * FROM register WHERE code IS NOT NULL"))
  src_with(spec_q, function(h) expect_equal(src_count(h), 3), root = d)
  info <- src_file_info(spec_t, d); expect_match(info$hash_of, "definition"); expect_equal(info$rows, 4)
  # an existing connection (e.g. in-memory) is used as-is and not closed by the layer
  mem <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE)); DBI::dbWriteTable(mem, "t", recs)
  src_with(list(kind = "sql", sql = list(table = "t")), function(h) expect_equal(src_count(h), 4), root = d, con = mem)
  expect_true(DBI::dbIsValid(mem)); DBI::dbDisconnect(mem, shutdown = TRUE)
})

test_that("intake never materialises the full table: preview is bounded, counts are aggregates, peak memory stays bounded", {
  d <- mk_dir(); big <- data.table(id = sprintf("%06d", 1:20000), tekst = paste("tekst", 1:20000), code = "01")
  arrow::write_parquet(big, file.path(d, "big.parquet"))
  src_with(list(path = "big.parquet"), function(h) {
    expect_equal(nrow(src_preview(h, 10L)), 10L); expect_equal(nrow(src_group_count(h, "code")), 1L); expect_equal(src_count(h), 20000) }, root = d)
  tr <- file.path(root, "train_norwaydata_2026-01-13.parquet")
  skip_if_not(file.exists(tr), "Norwegian train file not present")
  skip_if(is.na(src_peak_rss_mb()), "this platform reports no peak memory")
  peak <- function(fn) callr::r(function(fn, root) { setwd(root); suppressWarnings({ source("R/load_engine.R"); load_engine(root) })
    base <- src_peak_rss_mb(); fn(); c(base = base, peak = src_peak_rss_mb()) }, args = list(fn = fn, root = root))
  intake <- peak(function() { h <- src_open(list(path = "train_norwaydata_2026-01-13.parquet")); on.exit(src_close(h))
    src_columns(h); src_preview(h, 10L); src_count(h); src_labelled_count(h, "nace_21_code"); src_group_count(h, "language")
    src_distinct_count(h, "company_activity"); invisible(src_group_count(h, "company_activity", limit = 50L)) })
  full <- peak(function() invisible(nrow(arrow::read_parquet("train_norwaydata_2026-01-13.parquet"))))
  inc_i <- intake[["peak"]] - intake[["base"]]; inc_f <- full[["peak"]] - full[["base"]]
  message(sprintf("peak memory increase: intake %.0f MB, full load %.0f MB", inc_i, inc_f))
  expect_lt(inc_i, 250)              # the stated bound (DECISIONS, task 10 part A)
  expect_lt(inc_i, 0.5 * inc_f)      # and well under what loading the table would take
})

# a two-file project on disk (fixture-like) for the role / mapping functions
mk_project <- function() {
  d <- mk_dir(); dir.create(file.path(d, "config"))
  arrow::write_parquet(recs[1:3, ], file.path(d, "train.parquet")); arrow::write_parquet(recs[c(2, 4), ], file.path(d, "test.parquet"))
  cfg <- list(.root = d, project = list(name = "mini"), paths = list(train = "train.parquet", test = "test.parquet"),
    data = list(id_col = "id", label_col = "code", text_roles = list(primary = "tekst", secondary = "formaal")),
    labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2)), classification = list(source = "none"),
    language = list(code = "nb", stemmer = list(none = TRUE), stopwords = "no"),
    text = list(variants = list(t = list("primary", "secondary")), default_variant = "t", join = "\n", skip_if_identical = TRUE),
    run = list(seed = 1L, dev_fraction = 0.1, subsample_target = 100L), eval = list(topk = list(1L)))
  cfg
}

test_that("files: add / set role / replace / remove keep paths.train/test in step; provenance is recorded", {
  cfg <- mk_project(); d <- cfg$.root
  expect_identical(vapply(intake_files(cfg), function(f) f$role, ""), c("train", "test"))
  utils::write.csv(recs, file.path(d, "ref.csv"), row.names = FALSE)
  c2 <- intake_add_file(cfg, list(path = "ref.csv", role = "reference", period = "2019-2024", code_version = "NACE Rev. 2"))
  f <- c2$files[[3]]; expect_identical(f$kind, "csv"); expect_equal(f$rows, 4); expect_equal(nchar(f$sha256), 64L)
  expect_identical(f$options$delim, ","); expect_silent(validate_project(c2))
  c3 <- intake_set_role(c2, 3, "reference"); c3$files[[3]]$period <- NULL
  expect_error(validate_project(c3), "period: required")
  arrow::write_parquet(recs, file.path(d, "train2.parquet"))
  c4 <- intake_replace_file(c2, 1, list(path = "train2.parquet")); expect_identical(c4$paths$train, "train2.parquet")
  expect_identical(c4$files[[1]]$role, "train"); expect_equal(c4$files[[1]]$rows, 4); expect_silent(validate_project(c4))
  c5 <- intake_remove_file(c4, 2); expect_null(c5$paths$test)
  c6 <- intake_set_role(c2, 2, "train"); expect_error(validate_project(c6), "at most one 'train'")
  c7 <- c2; c7$paths$train <- "other.parquet"; expect_error(validate_project(c7), "must equal paths.train")
})

test_that("one column mapping: roles table round-trips the config; covariates, id generation and multi labels validate", {
  cfg <- mk_project(); r <- intake_column_roles(cfg)
  expect_identical(r$role, c("id", "text_primary", "text_secondary", "label"))
  back <- intake_apply_roles(cfg, r)
  for (k in c("id_col", "label_col", "text_roles")) expect_identical(back$data[[k]], cfg$data[[k]])
  r2 <- data.table::copy(r); r2$role[1] <- "ignore"
  c2 <- intake_apply_roles(cfg, r2); expect_true(c2$data$id_generated); expect_null(c2$data$id_col); expect_silent(validate_project(c2))
  r3 <- data.table::copy(r); r3$role[3] <- "covariate"; r3$cov_type[3] <- "categorical"; r3$cov_available[3] <- FALSE
  c3 <- intake_apply_roles(cfg, r3); expect_false(c3$data$covariates[[1]]$available_at_coding); expect_silent(validate_project(c3))
  c3$data$covariates[[1]]$type <- "text"; expect_error(validate_project(c3), "numeric \\| categorical \\| date")
  r4 <- data.table::copy(r); r4$role[3] <- "label"; c4 <- intake_apply_roles(cfg, r4)
  expect_identical(c4$labels$kind, "multi"); expect_silent(validate_project(c4))
  r5 <- data.table::copy(r); r5$role[2] <- "ignore"; expect_error(intake_apply_roles(cfg, r5), "text \\(primary\\)")
  r6 <- data.table::copy(r); r6$role[c(2, 3)] <- "text_primary"; expect_error(intake_apply_roles(cfg, r6), "only one column")
})

test_that("composed-text preview follows the document-text rule; labelled share per file; missing columns reported", {
  cfg <- mk_project()
  pv <- intake_doc_preview(cfg); expect_identical(pv$text[1], "Bakeri og konditori")        # empty secondary skipped
  expect_identical(pv$text[2], "Rørleggerarbeid\nRør")
  lab <- intake_labelled(cfg); expect_equal(lab$labelled, c(2, 2)); expect_equal(lab$records, c(3, 2))
  arrow::write_parquet(recs[, c("id", "tekst", "code")], file.path(cfg$.root, "test.parquet"))
  chk <- intake_check_columns(cfg); expect_identical(chk$ok, c(TRUE, FALSE)); expect_identical(chk$missing[2], "formaal")
})

test_that("the committed project configs validate, round-trip through the dashboard writer, and map their columns back", {
  for (f in c("norway_nace", "esco_isco", "esco_none")) {
    p <- file.path(root, "config", paste0(f, ".yml")); a <- load_config(path = p, root = root); expect_silent(validate_project(a))
    d <- mk_dir(); dir.create(file.path(d, "config")); b <- load_config(path = intake_save_config(a, f, root = d), root = d)
    strip <- function(x) x[!grepl("^\\.", names(x))]
    expect_identical(strip(b), strip(a), info = f)
    expect_match(readLines(file.path(d, "config", paste0(f, ".yml")), n = 1L), "written by the Classification Workbench")
  }
  a <- load_config(path = file.path(root, "config", "norway_nace.yml"), root = root)
  skip_if_not(file.exists(proj_path(root, a$paths$train)), "Norwegian data not present")
  r <- intake_column_roles(a, root); back <- intake_apply_roles(a, r)
  for (k in c("id_col", "label_col", "text_roles", "covariates", "time_col", "language_col", "split_col")) expect_identical(back$data[[k]], a$data[[k]], info = k)
})

test_that("the Data screen renders the files and the mapping and saves a role change into the project config", {
  cfg <- mk_project(); d <- cfg$.root; p <- intake_save_config(cfg, "mini", root = d); ac <- shiny::reactiveVal(load_config(path = p, root = d))
  shiny::testServer(data_server, args = list(root = d, job = NULL, active_cfg = ac, lang = function() "en"), {
    session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "train.parquet"); expect_match(h, "Document text as the models will see it"); expect_match(h, "Records with a label")
    session$setInputs(col_role = list(i = "formaal", v = "covariate_yes", n = 1)); session$flushReact()
    saved <- load_config(path = p, root = d)
    expect_identical(saved$data$covariates[[1]]$col, "formaal"); expect_true(saved$data$covariates[[1]]$available_at_coding)
    expect_null(saved$data$text_roles$secondary)
    # without a test file the project does not validate: the change is refused and nothing is saved
    session$setInputs(file_role = list(i = 2, v = "dev", n = 2)); session$flushReact()
    expect_identical(intake_files(load_config(path = p, root = d))[[2]]$role, "test")
  })
})
