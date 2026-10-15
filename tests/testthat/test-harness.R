# Offline tests for the task-02 harness (splits, seen/unseen, subsample, class text,
# contract, majority baseline). Uses the synthetic fixture; no network, no real data.
suppressMessages({library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
for (f in c("project", "doc_text", "splits", "class_text", "contract", "registry"))
  source(file.path(root, "R", paste0(f, ".R")))

fixture <- file.path(root, "tests", "fixtures", "mini_nace.parquet")

# the fixture as a PROJECT config (task 08): the mini-NACE columns mapped through the schema.
setup_env <- function(target = 300L) {
  d <- file.path(tempdir(), paste0("mini_", as.integer(runif(1, 1, 1e7))))
  dir.create(d, showWarnings = FALSE, recursive = TRUE)
  all <- as.data.table(read_parquet(fixture))
  write_parquet(all[split == "train"], file.path(d, "train.parquet"))
  write_parquet(all[split == "test"],  file.path(d, "test.parquet"))
  cfg <- list(.root = d, paths = list(train = "train.parquet", test = "test.parquet"),
              run = list(seed = 1, dev_fraction = 0.10, subsample_target = target),
              eval = list(exclude_divisions = list("00"), topk = list(1, 5, 10)),
              data = list(id_col = "orgnr", label_col = "nace_21_code",
                          text_roles = list(primary = "company_activity", secondary = "company_purpose")),
              labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2),
                            exclude_codes = list("00")),
              classification = list(source = "from_data",
                from_data = list(code_col = "nace_21_code",
                  title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"),
                                        list(key = "en", title_col = "nace_21_name_en")))),
              language = list(code = "nb", stemmer = list(snowball = "norwegian"), stopwords = "no",
                              stopwords_by_variant = list(nb = "no", en = "en")),
              text = list(variants = list(activity = list("primary"),
                                          activity_purpose = list("primary", "secondary")),
                          default_variant = "activity_purpose"))
  list(cfg = cfg, all = all)
}

test_that("dev is ~10% of train and stratified (every train division present in dev)", {
  e <- setup_env(); sp <- make_splits(e$cfg)
  tr <- sp$train
  frac <- tr[split == "dev", .N] / tr[, .N]
  expect_gt(frac, 0.06); expect_lt(frac, 0.16)
  train_divs <- unique(tr[split == "train", div2])
  dev_divs   <- unique(tr[split == "dev", div2])
  expect_true(all(train_divs %in% dev_divs))          # stratified: each division sampled
  expect_length(intersect(sp$train$orgnr, sp$test$orgnr), 0)  # disjoint ids
})

test_that("seen/unseen flag membership logic is correct", {
  # direct logic (deterministic)
  train_norm <- "handel med blomster"
  seen <- normalise_activity(c("Handel med blomster.", "Noe helt unikt 999")) %in% train_norm
  expect_equal(seen, c(TRUE, FALSE))
  # end-to-end: fixture has injected cross-split duplicates -> some TRUE
  e <- setup_env(); sp <- make_splits(e$cfg)
  expect_true("seen_in_train" %in% names(sp$test))
  expect_true(any(sp$test$seen_in_train))
})

test_that("eval subsample weights sum to population and cap applies (D-B5)", {
  test_dt <- rbind(
    data.table(orgnr = sprintf("A%04d", 1:500), div2 = "10", seen_in_train = FALSE),
    data.table(orgnr = sprintf("B%04d", 1:50),  div2 = "11", seen_in_train = FALSE))
  cfg <- list(.root = tempdir(), run = list(seed = 1, subsample_target = 200))
  sub <- make_eval_subsample(cfg, test_dt, out_dir = tempdir())
  expect_equal(sub$sum_weights, 550)   # == population
  expect_equal(sub$n, 200L)            # capped to target
  expect_lt(sub$n, 550)
})

test_that("class text has one row per division and flags missing EN title", {
  e <- setup_env(); ct <- build_class_text(e$cfg)
  ndiv <- length(unique(e$all[split == "train", div2]))
  expect_equal(ct$n_divisions, ndiv)
  expect_equal(nrow(ct$class_text), ndiv)
  expect_true(any(grepl("^99", ct$codes_missing_alt)))  # 99 titles set to NA in fixture (last variant)
})

test_that("validate_contract accepts valid tables and rejects violations", {
  good <- data.table(doc_id = c(1,1,2), code = c("10","47","10"),
                     score = c(0.9,0.1,0.5), rank = c(1L,2L,1L))
  expect_true(validate_contract(good, valid_codes = c("10","47")))
  expect_error(validate_contract(data.table(doc_id=1, code="10", score=1)), "missing")
  expect_error(validate_contract(
    data.table(doc_id=c(1,1), code=c("10","47"), score=c(0.1,0.9), rank=c(1L,2L))),
    "violation")                                        # score increasing
  expect_error(validate_contract(
    data.table(doc_id=1, code="10", score=1, rank=2L)), "violation")   # rank !=1..k
  expect_error(validate_contract(good, valid_codes = c("10")), "class universe")
})

test_that("majority baseline returns rank 1 only, one class", {
  e <- setup_env()
  m <- get_method("M0a_majority")
  labels <- e$all[split == "train", div2]
  model <- m$fit(NULL, labels, NULL, e$cfg)
  pred <- m$predict(model, data.table(doc_id = c("x","y","z")))
  expect_true(all(pred$rank == 1L))
  expect_equal(nrow(pred), 3L)
  expect_equal(uniqueN(pred$code), 1L)
  expect_equal(model$majority, names(sort(table(labels), decreasing = TRUE))[1])
  expect_true(validate_contract(pred, valid_codes = unique(labels)))
})
