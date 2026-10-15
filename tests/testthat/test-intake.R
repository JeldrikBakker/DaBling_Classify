# Tests for the data-intake core (task 08 part B): building a project config from an intake mapping,
# saving/reloading it, the generic profiler, project-scoped paths, and the classification=none flags.
# Uses the synthetic fixture as a generic (non-Norway-assuming) dataset.
suppressMessages({library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)

# the fixture written out as a standalone dataset with generic column names
setup_fix <- function() {
  d <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  d <- d[, .(rec_id = orgnr, text_a = company_activity, text_b = company_purpose,
             the_code = nace_21_code, lng = "nb")]
  dir <- file.path(tempfile("intake_")); dir.create(dir)
  write_parquet(d, file.path(dir, "train.parquet")); write_parquet(d, file.path(dir, "test.parquet"))
  dir
}
mk_map <- function(dir, source = "from_data") list(
  id_col = "rec_id", primary = "text_a", secondary = "text_b", label_col = "the_code",
  language_col = "lng", labelled = TRUE, target_kind = "truncate", target_n = 2L,
  classification_source = source, code_col = "the_code",
  title_variants = if (source == "from_data") list(list(key = "x", title_col = "the_code")) else NULL,
  language_code = "nb", stemmer = "norwegian", stopwords = "no", prompt_language = "Norwegian",
  train_path = file.path(dir, "train.parquet"), test_path = file.path(dir, "test.parquet"),
  project_key = "unittest", subsample_target = 200L)

test_that("intake builds a schema-valid config that round-trips through YAML", {
  dir <- setup_fix()
  cfg <- intake_build_config(mk_map(dir), root = root)
  expect_silent(validate_project(cfg))
  expect_equal(proj_id_col(cfg), "rec_id")
  expect_equal(proj_target(cfg, "64.190"), "64")           # truncate to 2
  expect_equal(cfg$paths$splits, file.path("splits", "unittest"))   # project-scoped
  p <- intake_save_config(cfg, "unittest_tmp", root = tempdir())
  on.exit(unlink(p), add = TRUE)
  cfg2 <- yaml::read_yaml(p); cfg2$.root <- root
  expect_silent(validate_project(cfg2))
  expect_equal(cfg2$data$id_col, "rec_id")
})

test_that("intake_infer_mapping picks sensible defaults from column names", {
  m <- intake_infer_mapping(c("id", "text", "label", "language", "split"))
  expect_equal(m$id_col, "id"); expect_equal(m$primary, "text")
  expect_equal(m$label_col, "label"); expect_equal(m$split_col, "split")
})

test_that("the generic profiler runs on a mapped dataset and reports labels/text/leakage", {
  dir <- setup_fix()
  cfg <- intake_build_config(mk_map(dir), root = root); cfg$.root <- root
  P <- profile_project(cfg, root = root)
  expect_true(P$rows$train > 0 && P$rows$test > 0)
  expect_true(!is.null(P$labels) && P$labels$n_target_train >= 1)
  expect_true("primary" %in% names(P$text))
  expect_true(!is.null(P$dup))                              # train==test here -> leakage detected
  md <- tempfile(fileext = ".md"); write_project_profile_md(P, md)
  expect_true(file.exists(md) && length(readLines(md)) > 3)
})

test_that("classification=none: config validates and label-free methods are flagged needs_class_text", {
  dir <- setup_fix()
  cfg <- intake_build_config(mk_map(dir, source = "none"), root = root)
  expect_silent(validate_project(cfg))
  expect_equal(proj_classification_source(cfg), "none")
  am <- available_methods()
  expect_true("needs_class_text" %in% names(am))
  expect_true(all(am[id %in% c("M1_nb","M1_stem_maxcode","M2a_full_maxcode")]$needs_class_text))
  expect_false(any(am[id %in% c("M0a_majority","M0b_tfidf_logreg")]$needs_class_text))
})

test_that("make_project_splits respects a split column", {
  d <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  d <- d[, .(rec_id = orgnr, text_a = company_activity, the_code = nace_21_code,
             part = ifelse(seq_len(.N) %% 4 == 0, "test", "train"))]
  dir <- file.path(tempfile("intake_sc_")); dir.create(dir)
  write_parquet(d, file.path(dir, "all.parquet"))
  m <- list(id_col = "rec_id", primary = "text_a", label_col = "the_code", split_col = "part",
            labelled = TRUE, target_kind = "truncate", target_n = 2L, classification_source = "none",
            language_code = "nb", stemmer = "norwegian", stopwords = "no",
            data_path = file.path(dir, "all.parquet"), train_path = file.path(dir, "all.parquet"),
            test_path = file.path(dir, "all.parquet"), subsample_target = 100L)
  cfg <- intake_build_config(m, root = root); cfg$.root <- root
  out <- file.path(dir, "splits")
  res <- make_project_splits(cfg, root = root, out_dir = out)
  expect_true(res$splits$manifest$counts$test > 0)         # the 'test' partition became the test set
  expect_true(res$splits$manifest$counts$train > res$splits$manifest$counts$test)
})
