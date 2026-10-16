# proj_normalise_text(): NFC + explicit Unicode white-space + locale-independent lower-casing (D-C3).
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "text_locale.R")); source(file.path(root, "R", "project.R"))

test_that("every Unicode white-space becomes one plain space", {
  ws <- c(" ", " ", " ", "　", "\t", "\n", " ")
  for (w in ws) expect_identical(proj_normalise_text(paste0("a", w, "b")), "a b", info = sprintf("U+%04X", utf8ToInt(w)))
  expect_identical(proj_normalise_text("a   \t b"), "a b")
})

test_that("trailing NBSP / punctuation do not change the key (the two known test rows)", {
  expect_identical(proj_normalise_text("Produksjon av fyringsved. "), proj_normalise_text("Produksjon av fyringsved."))
  expect_identical(proj_normalise_text("Produksjon av fyringsved. "), "produksjon av fyringsved")
})

test_that("NFC: composed and decomposed forms give the same key", {
  expect_identical(proj_normalise_text("Bokmål"), proj_normalise_text("Bokmål"))
  expect_identical(proj_normalise_text("Å"), "å")
})

test_that("NA and empty input give the empty string; the function is idempotent", {
  expect_identical(proj_normalise_text(c(NA, "")), c("", ""))
  x <- c("  Eie og forvalte aksjer. ", "A B")
  expect_identical(proj_normalise_text(proj_normalise_text(x)), proj_normalise_text(x))
})

test_that("result does not depend on the session locale", {
  x <- c("ÆØÅ Bokmål .", "ISTANBUL I", "straße")
  a <- proj_normalise_text(x)
  old <- Sys.getlocale("LC_CTYPE"); on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  for (l in c("C", "C.UTF-8")) { suppressWarnings(Sys.setlocale("LC_CTYPE", l)); expect_identical(proj_normalise_text(x), a) }
})

test_that("proj_text_locale reads the language code, else the fixed default", {
  expect_identical(proj_text_locale(list(language = list(code = "nb"))), "nb")
  expect_identical(proj_text_locale(list()), TXT_DEFAULT_LOCALE)
})
