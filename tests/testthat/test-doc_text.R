# Offline tests for R/doc_text.R
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "doc_text.R"))

test_that("build_document_text follows D-B6", {
  expect_equal(build_document_text("activity", "purpose"), "activity\npurpose")
  expect_equal(build_document_text("activity", ""), "activity")
  expect_equal(build_document_text("activity", NA), "activity")
  expect_equal(build_document_text("Handel", "handel"), "Handel")  # identical (case-insens)
})

test_that("normalise_activity lower-cases, collapses ws, strips trailing punctuation", {
  expect_equal(normalise_activity("Handel med  BLOMSTER!!!"), "handel med blomster")
  expect_equal(normalise_activity("  Eie og  leie ut.  "), "eie og leie ut")
  expect_equal(normalise_activity(NA), "")
  expect_equal(normalise_activity(c("A, b.", "C ")), c("a, b", "c"))
})
