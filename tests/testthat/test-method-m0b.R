# Offline test for M0b (TF-IDF + logistic regression) on the synthetic fixture.
suppressMessages({library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
for (f in c("doc_text", "contract", "registry", "method_tfidf_logreg"))
  source(file.path(root, "R", paste0(f, ".R")))

test_that("M0b fits on train, tunes on dev, and returns a valid top-10 contract", {
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, div2 := substr(nace_21_code, 1, 2)]
  all[, text := build_document_text_vec(company_activity, company_purpose)]
  tr <- all[split == "train"]
  set.seed(1); dev_ids <- tr[, .SD[sample(.N, max(1, round(.N * .2)))], by = div2]$orgnr
  dev <- tr[orgnr %in% dev_ids]; core <- tr[!orgnr %in% dev_ids]
  te <- all[split == "test"]

  cfg <- list(m0b = list(cost_grid = c(0.1, 1), vocab = list(ngram_max = 2, min_df = 1, max_terms = 5000)),
              .tuning = list(docs = dev[, .(doc_id = orgnr, text)], labels = dev$div2))
  m <- get_method("M0b_tfidf_logreg")
  model <- m$fit(core[, .(doc_id = orgnr, text)], core$div2, NULL, cfg)
  expect_true(model$best_cost %in% cfg$m0b$cost_grid)
  expect_gt(model$vocab_size, 0)

  pred <- m$predict(model, te[, .(doc_id = orgnr, text)], top_k = 10L)
  expect_true(validate_contract(pred, valid_codes = model$classes))
  # top-1 accuracy should beat chance (8 classes) comfortably on this easy fixture
  top1 <- pred[rank == 1L]
  acc <- mean(top1$code == te[match(top1$doc_id, orgnr), div2])
  expect_gt(acc, 0.5)
  # scores are probabilities in [0,1], non-increasing within a doc (contract already checks)
  expect_true(all(pred$score >= 0 & pred$score <= 1))
})
