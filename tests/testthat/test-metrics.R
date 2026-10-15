# Offline tests for task-02 part B: metrics, bootstrap, calibration, coverage.
suppressMessages(library(data.table))
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
for (f in c("metrics", "bootstrap", "calibrate", "coverage"))
  source(file.path(root, "R", paste0(f, ".R")))

# --- hand-computed tiny example: 10 docs, 3 classes -------------------------
# true : A A A A B B B C C C   pred1: A A A B B B C C C A  -> accuracy 7/10
make_case <- function(weights = rep(1, 10)) {
  true  <- c("A","A","A","A","B","B","B","C","C","C")
  pred1 <- c("A","A","A","B","B","B","C","C","C","A")
  ids <- as.character(1:10)
  pred <- data.table(doc_id = ids, code = pred1, score = 0.5, rank = 1L)
  truth <- data.table(doc_id = ids, true_code = true)
  meta <- data.table(doc_id = ids, weight = weights, seen_in_train = TRUE)
  build_eval_table(pred, truth, meta, topk = c(1L, 5L))
}

test_that("point metrics match hand-computed values", {
  dd <- make_case()
  m <- compute_metrics(dd, valid_divisions = c("A","B","C"), topk = c(1L, 5L))$unweighted
  expect_equal(m$accuracy, 0.7)
  expect_equal(m$macro_f1, (0.75 + 2/3 + 2/3) / 3, tolerance = 1e-9)   # 0.6944444
  expect_equal(m$weighted_f1, 0.7, tolerance = 1e-9)
  expect_equal(m$n_classes, 3L)
})

test_that("weighted differs from unweighted as computed by hand", {
  w <- c(rep(1, 9), 10)          # doc 10 (wrong) heavily weighted
  both <- compute_metrics(make_case(w), valid_divisions = c("A","B","C"), topk = c(1L, 5L))
  expect_equal(both$unweighted$accuracy, 0.7)
  expect_equal(both$weighted$accuracy, 7 / 19, tolerance = 1e-9)
  expect_false(isTRUE(all.equal(both$weighted$accuracy, both$unweighted$accuracy)))
})

test_that("top-k accuracy exceeds top-1 when truth sits below rank 1", {
  # one doc: true A, rank1 = B (miss@1) but rank2 = A (hit@5)
  pred <- data.table(doc_id = c("1","1","2"), code = c("B","A","C"),
                     score = c(0.9,0.4,0.5), rank = c(1L,2L,1L))
  truth <- data.table(doc_id = c("1","2"), true_code = c("A","C"))
  meta <- data.table(doc_id = c("1","2"), weight = 1, seen_in_train = TRUE)
  dd <- build_eval_table(pred, truth, meta, topk = c(1L, 5L))
  m <- compute_metrics(dd, valid_divisions = c("A","B","C"), topk = c(1L, 5L))$unweighted
  expect_equal(m$accuracy, 0.5)          # only doc 2 correct @1
  expect_equal(m$topk$top5, 1.0)         # both correct within top-5
})

test_that("bootstrap returns estimate within its own CI and correct shape", {
  dd <- make_case()
  b <- bootstrap_metrics(dd, valid_divisions = c("A","B","C"), B = 200L, seed = 1L, topk = c(1L,5L))
  expect_true(all(c("accuracy","macro_f1","weighted_f1") %in% names(b)))
  expect_equal(b$accuracy$estimate, 0.7)
  expect_lte(b$accuracy$ci_lo, b$accuracy$estimate)
  expect_gte(b$accuracy$ci_hi, b$accuracy$estimate)
})

test_that("calibration refuses to fit on anything but dev", {
  expect_error(fit_calibration(runif(20), rbinom(20,1,.5), split = "test"), "only be fit on dev")
  cal <- fit_calibration(c(0.2,0.4,0.6,0.8,0.4,0.6), c(0,0,1,1,0,1), split = "dev")
  expect_s3_class(cal, "calibrator")
  p <- apply_calibration(cal, c(0.3, 0.7))
  expect_true(all(p >= 0 & p <= 1))
})

test_that("coverage curve matches a known ordering", {
  cc <- coverage_curve(score = c(0.9,0.8,0.7,0.6), correct = c(1,1,0,0))
  expect_equal(cc$curve$accuracy, c(1, 1, 2/3, 0.5), tolerance = 1e-9)
  expect_equal(cc$coverage_at_90, 0.5)   # highest coverage with acc >= 0.90
  expect_equal(cc$coverage_at_95, 0.5)
})
