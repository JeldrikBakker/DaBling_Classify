# Task 14 part B: the aggregate block (R/aggregate.R) -- naive vs true class shares, misclassification bias, corrected
# shares by the calibration estimator (primary) and matrix inversion (secondary), bootstrap CIs; the matrix is estimated
# on a sample other than the target (dev halves; dev -> test for promoted rows; the audit sample in production).
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

# the 3-class example, by hand: calibration counts a -> (a 8, b 2), b -> (a 1, b 9), c -> (b 1, c 9); target q = (.3, .5, .2)
CAL <- data.table(true = rep(c("a", "a", "b", "b", "c", "c"), c(8, 2, 1, 9, 1, 9)), pred = rep(c("a", "b", "a", "b", "b", "c"), c(8, 2, 1, 9, 1, 9)), w = 1)
TGT <- data.table(pred = rep(c("a", "b", "c"), c(30, 50, 20)), w = 1)

test_that("the calibration estimator and matrix inversion reproduce the hand-computed values", {
  a <- aggregate_correct(CAL, TGT, c("a", "b", "c"), ci = FALSE)
  # p_cal = P(true | pred) q: a = 8/9*.3 + 2/12*.5 = .35; b = 1/9*.3 + 9/12*.5 = .408333; c = 1/12*.5 + .2 = .241667
  expect_equal(a$table$corrected_cal, c(0.35, 0.3 / 9 + 0.375, 0.5 / 12 + 0.2), tolerance = 1e-12)
  # inversion: q = M'p with M = P(pred | true) -> pc = .2/.9, pb = (.5 - .2*.375 - .1*pc) / .875, pa = .375 - .125*pb
  pc <- 0.2 / 0.9; pb <- (0.5 - 0.1 * pc - 0.075) / 0.875; pa <- 0.375 - 0.125 * pb
  expect_equal(a$table$corrected_inv, c(pa, pb, pc), tolerance = 1e-12); expect_equal(c(pa, pb, pc), c(0.3174603, 0.4603175, 0.2222222), tolerance = 1e-6)
  expect_equal(sum(a$table$corrected_cal), 1); expect_equal(a$table$naive_share, c(0.3, 0.5, 0.2))
  expect_true(all(is.na(a$table$true_share)))                                                   # truth unknown: no bias column
})

test_that("weights count; on its own calibration sample the calibration estimator returns the truth (why the matrix comes from elsewhere)", {
  self <- aggregate_correct(CAL, CAL[, .(true, pred, w)], ci = FALSE)
  expect_equal(self$table$corrected_cal, self$table$true_share, tolerance = 1e-12); expect_equal(self$tv_cal, 0, tolerance = 1e-12)
  w2 <- copy(CAL)[true == "a", w := 2]; a2 <- aggregate_correct(w2, TGT, c("a", "b", "c"), ci = FALSE)
  expect_equal(a2$table$corrected_cal[1], 16 / 17 * 0.3 + 4 / 14 * 0.5, tolerance = 1e-12)      # P(true = a | pred = a) = 16/17, | pred = b = 4/(4 + 9 + 1)
})

test_that("bias, CIs, negative inversion shares reported (not clipped), a singular M reported", {
  set.seed(3); n <- 4000; tr <- sample(c("a", "b", "c"), n, TRUE, prob = c(.5, .3, .2))
  pr <- ifelse(tr == "b" & runif(n) < .3, "a", ifelse(runif(n) < .1, sample(c("a", "b", "c"), n, TRUE), tr))       # b is confused into a
  d <- data.table(true = tr, pred = pr, w = 1); half <- seq_len(n) <= n / 2
  a <- aggregate_correct(d[half], d[!half], B = 200)
  expect_true(a$table[class == "a"]$bias_naive > 0.05)                                               # a over-predicted
  expect_true(abs(a$table[class == "a"]$bias_cal) < abs(a$table[class == "a"]$bias_naive)); expect_true(a$tv_cal < a$tv_naive)
  expect_true(all(a$table$cal_lo <= a$table$corrected_cal + 1e-12 & a$table$corrected_cal <= a$table$cal_hi + 1e-12))
  # a target whose predicted shares lie outside what M can produce -> a negative inversion share, reported as such
  neg <- aggregate_correct(CAL, data.table(pred = rep(c("a", "b", "c"), c(5, 90, 5)), w = 1), c("a", "b", "c"), ci = FALSE)
  expect_true(any(neg$table$corrected_inv < 0)); expect_identical(neg$negative_inv, neg$table[corrected_inv < 0]$class)
  # a class without calibration records: inversion not computable (said so); the calibration estimator still is
  s <- aggregate_correct(CAL[true != "c"], TGT, c("a", "b", "c"), ci = FALSE)
  expect_true(all(is.na(s$table$corrected_inv))); expect_match(s$inv_reason, "not computable"); expect_false(anyNA(s$table$corrected_cal))
  # records without a prediction: a column of their own in the calibration estimator
  t2 <- rbind(TGT, data.table(pred = NA_character_, w = 10)); x <- aggregate_correct(rbind(CAL, data.table(true = "c", pred = NA_character_, w = 1)), t2, c("a", "b", "c"), ci = FALSE)
  expect_equal(x$none_share, 10 / 110); expect_equal(sum(x$table$corrected_cal), 1)
})

test_that("the three settings: dev halves, promoted (dev -> test, weighted), production (audit, weighted)", {
  set.seed(5); n <- 3000; tr <- sample(c("a", "b", "c"), n, TRUE, prob = c(.5, .3, .2)); pr <- ifelse(tr == "b" & runif(n) < .3, "a", tr)
  ev <- data.table(doc_id = sprintf("d%d", seq_len(n)), true = tr, pred1 = pr, weight = 1)
  h <- aggregate_dev_halves(ev, B = 100); expect_match(h$setting, "^dev halves"); expect_identical(h$split, "records")
  expect_equal(sum(h$table$true_share), 1); expect_true(h$tv_cal < h$tv_naive); expect_length(h$halves, 2L)
  expect_equal(h$tv_cal, h$halves[["half1"]]); expect_true(h$target_n < nrow(ev))                  # one direction (half 1), not an average of the two
  te <- copy(ev)[, weight := ifelse(true == "c", 3, 1)]; p <- aggregate_promoted(ev, te, B = 100)
  expect_equal(p$table[class == "c"]$true_share, sum(te[true == "c"]$weight) / sum(te$weight)); expect_match(p$setting, "applied to the test subsample")
  au <- aggregate_from_audit(data.table(true = tr[1:500], pred = pr[1:500], w = 2), data.table(pred = pr[501:n], w = 1), B = 50)
  expect_match(au$setting, "^production"); expect_true(all(is.na(au$table$true_share))); expect_equal(sum(au$table$corrected_cal), 1)
})
