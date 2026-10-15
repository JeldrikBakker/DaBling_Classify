# Offline test for R/text_enrich.R -- the enriched document-text variants. Acceptance criterion:
# `ancillary` never enters any document text; invalid/empty records fall back to raw D-B6 text.
suppressMessages({library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "text_enrich.R"))

enr <- data.table(
  orgnr = c("A", "B", "C"),
  main_activity   = c("Bakeri", "Regnskap", NA),                 # C failed enrichment
  keywords_text   = c("brød; kaker", "bokføring; årsoppgjør", ""),
  normalised_text = c("Virksomheten driver bakeri.", "Fører regnskap for andre.", NA),
  ancillary_text  = c("ZZANCILLARYZZ eie aksjer", "ZZANCILLARYZZ eiendom", "ZZANCILLARYZZ"),
  valid_json = c(TRUE, TRUE, FALSE))
raw <- data.table(orgnr = c("A", "B", "C"), text = c("bakeri raw", "regnskap raw", "RAWFALLBACKC"))

test_that("ancillary never appears in any text variant", {
  for (v in c("kw", "norm", "all")) {
    out <- enriched_doc_text(enr, v, raw)
    expect_false(any(grepl("ZZANCILLARYZZ", out$text)), info = v)   # ancillary excluded
  }
})

test_that("variants compose the right fields and invalid records fall back to raw", {
  kw   <- enriched_doc_text(enr, "kw", raw)
  norm <- enriched_doc_text(enr, "norm", raw)
  all  <- enriched_doc_text(enr, "all", raw)
  expect_match(kw[orgnr == "A", text], "Bakeri")
  expect_match(kw[orgnr == "A", text], "brød")
  expect_false(grepl("Virksomheten", kw[orgnr == "A", text]))       # kw has no normalised_text
  expect_match(norm[orgnr == "A", text], "Virksomheten driver bakeri")
  expect_false(grepl("Bakeri\\b", norm[orgnr == "A", text]))        # norm is normalised_text only
  expect_match(all[orgnr == "A", text], "Bakeri")
  expect_match(all[orgnr == "A", text], "Virksomheten driver bakeri")
  # invalid record C falls back to raw D-B6 text in every variant
  expect_identical(kw[orgnr == "C", text],   "RAWFALLBACKC")
  expect_identical(norm[orgnr == "C", text], "RAWFALLBACKC")
  expect_identical(all[orgnr == "C", text],  "RAWFALLBACKC")
})
