# Offline test for R/method_fasttext.R (M3). Uses tiny fastText settings so it is fast and the
# model stays small. fastText training is not bit-deterministic, so we assert the CONTRACT and
# the label space, not exact scores.
suppressMessages({library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
for (f in c("registry", "contract", "method_fasttext")) source(file.path(root, "R", paste0(f, ".R")))

test_that("M3 fastText fits, predicts top-k and passes the contract", {
  skip_if_not_installed("fastText")
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, div2 := substr(nace_21_code, 1, 2)]
  all[, text := paste(company_activity, company_purpose)]
  tr <- all[split == "train" & !is.na(div2)]
  te <- all[split == "test"  & !is.na(div2)]
  cfg <- list(.run_dir = tempfile("m3"), .m3_params = list(
    dim = 10L, epoch = 5L, lr = 0.5, wordNgrams = 1L, minn = 0L, maxn = 0L,
    bucket = 1000L, loss = "softmax", thread = 1L))
  dir.create(cfg$.run_dir)
  m <- get_method("M3_fasttext")
  model <- m$fit(tr[, .(doc_id = orgnr, text)], tr$div2, NULL, cfg)
  expect_true(file.exists(model$model_bin))
  expect_true(model$model_size_bytes > 0)
  labels <- sort(unique(tr$div2))
  pr <- m$predict(model, te[, .(doc_id = orgnr, text)], top_k = 3L)
  expect_true(validate_contract(pr, valid_codes = labels))          # ranks/scores/codes valid
  expect_true(all(pr[, .N, by = doc_id]$N <= 3L))                   # at most k per doc
  expect_true(all(na.omit(pr$code) %in% labels))                    # only trained labels
  # scores non-increasing within a doc (contract already checks; explicit here)
  expect_true(pr[, all(diff(score) <= 1e-9), by = doc_id][, all(V1)])
})
