# Task 15 part A, item 2: the fixture v2 (tests/fixtures/make_mini_nace.R) is no longer trivially separable and carries the
# cases recorded as open since tasks 12-13; the unlabelled population file goes through intake (role "unlabelled": no label
# column required, 0 labelled, the splits unchanged). The coding / audit-from-population path is task 15 part A2.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
fx <- as.data.table(arrow::read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
pop <- as.data.table(arrow::read_parquet(file.path(root, "tests", "fixtures", "mini_nace_population.parquet")))

test_that("v2 properties: unseen test texts, a label distribution, a class with no words, a text with no known words", {
  tr <- fx[split == "train"]; te <- fx[split == "test"]
  expect_lt(mean(te$company_activity %in% tr$company_activity), 0.5)                    # most test texts do not occur in train
  expect_gte(sum(te$company_activity %in% tr$company_activity), 8L)                     # the deliberate cross-split duplicates are kept
  expect_true(any(tr[, uniqueN(div2), by = company_activity]$V1 > 1L))                  # a text carried by two divisions in train
  P <- fixture_project(); ct <- build_class_text(P$cfg, train_path = file.path(P$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  tok <- txt_tokenizer(); ttl <- unique(fx[div2 == "99", c(nace_21_name_nb, nace_21_name_en)])
  expect_equal(sum(lengths(regmatches(ttl[!is.na(ttl)], gregexpr("[[:alpha:]]+", ttl[!is.na(ttl)])))), 0L)      # division 99: no title words
  nk <- te[grepl("^Zyxqv", company_activity)]; expect_equal(nrow(nk), 1L)
  words_train <- unique(unlist(strsplit(txt_lower(c(tr$company_activity, tr$company_purpose)), "[^[:alpha:]]+")))
  expect_false(any(strsplit(txt_lower(nk$company_activity), "[^[:alpha:]]+")[[1]] %in% words_train))         # no known word
  # the methods still run on it (a document with no known word gets a ranking, not an error)
  r <- run_benchmark(P$cfg, method_id = "M1_stem_maxcode", mode = "full", root = P$root, regression = TRUE)
  pr <- as.data.table(arrow::read_parquet(file.path(r$run_dir, "predictions_full.parquet"))); expect_true(nk$orgnr %in% pr$doc_id)
})

test_that("the unlabelled population goes through intake: role unlabelled, no label column required, 0 labelled, splits unchanged", {
  expect_false(any(c("nace_21_code", "div2", "split") %in% names(pop))); expect_equal(nrow(pop), 150L)
  P <- parity_project(); po <- copy(pop)[, company_name := ""]; arrow::write_parquet(po, file.path(P$root, "population.parquet"))
  c2 <- intake_add_file(P$cfg, list(path = "population.parquet", role = "unlabelled"), root = P$root)
  expect_identical(vapply(c2$files, `[[`, "", "role"), c("train", "test", "unlabelled")); expect_identical(c2$paths[c("train", "test")], P$cfg$paths[c("train", "test")])
  expect_silent(validate_project(c2))
  ck <- intake_check_columns(c2, P$root); expect_true(all(ck$ok), info = paste(ck$missing, collapse = "; "))
  lb <- intake_labelled(c2, P$root); expect_equal(lb[role == "unlabelled"]$labelled, 0); expect_equal(lb[role == "unlabelled"]$records, 150)
  # the population changes nothing that is sealed: version 1 of the splits is the same with and without it
  a <- tempfile(); b <- tempfile(); make_project_splits(P$cfg, P$root, out_dir = a); make_project_splits(c2, P$root, out_dir = b)
  expect_identical(jsonlite::read_json(file.path(a, "manifest.json"))$content_sha256, jsonlite::read_json(file.path(b, "manifest.json"))$content_sha256)
  # a file without a label column in the TEST role is still an error (the rule is per role)
  c3 <- intake_set_role(c2, 3, "reference"); c3$files[[3]]$period <- "2026"; c3$files[[3]]$code_version <- "x"
  expect_false(all(intake_check_columns(c3, P$root)$ok))
})
