# D-C2: scores rounded to 12 significant digits, ties broken by code (radix), ranks contiguous.
suppressMessages(library(data.table))
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "text_locale.R")); source(file.path(root, "R", "contract.R"))

mk <- function() data.table(doc_id = rep(c("d2", "d1"), each = 3),
                            code = c("47", "01", "10", "10", "47", "01"),
                            score = c(0.5, 0.5 + 3e-16, 0.2, 0.9, 0.9 - 2e-16, 0.1), rank = rep(1:3, 2))

test_that("near-equal scores become exact ties and are broken by code ascending", {
  r <- canonicalise_predictions(mk())
  expect_identical(r[doc_id == "d2", code], c("01", "47", "10"))   # 0.5 vs 0.5+3e-16 -> tie -> "01" first
  expect_identical(r[doc_id == "d1", code], c("10", "47", "01"))
  expect_identical(r$rank, rep(1:3, 2))
})

test_that("document order (first appearance) and column order are preserved", {
  r <- canonicalise_predictions(mk())
  expect_identical(unique(r$doc_id), c("d2", "d1"))
  expect_identical(names(r), names(mk()))
})

test_that("result is invariant under last-bit noise in the scores", {
  a <- mk(); b <- copy(a)
  b[, score := score * (1 + c(2e-16, -3e-16, 1e-16, -2e-16, 3e-16, 1e-16))]
  expect_identical(canonicalise_predictions(a), canonicalise_predictions(b))
})

test_that("idempotent; scores keep 12 significant digits", {
  r <- canonicalise_predictions(mk())
  expect_identical(canonicalise_predictions(r), r)
  expect_equal(canonicalise_scores(1/3), 0.333333333333)
})

test_that("a single NA-code row (no prediction) survives", {
  p <- data.table(doc_id = c("a", "b", "b"), code = c(NA, "02", "01"), score = c(0, 0.3, 0.3), rank = c(1L, 1L, 2L))
  r <- canonicalise_predictions(p)
  expect_identical(r$code, c(NA, "01", "02")); expect_identical(r$rank, c(1L, 1L, 2L))
})

test_that("canonicalised output passes the contract", {
  expect_silent(validate_contract(canonicalise_predictions(mk()), valid_codes = c("01", "10", "47")))
})
