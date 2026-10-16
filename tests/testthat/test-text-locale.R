# Locale independence of the text helpers (D-C4): same result under C, C.UTF-8 and (if present) nl_NL.utf8.
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "text_locale.R"))

with_locales <- function(expr_fun) {
  old_ct <- Sys.getlocale("LC_CTYPE"); old_co <- Sys.getlocale("LC_COLLATE")
  on.exit({ Sys.setlocale("LC_CTYPE", old_ct); Sys.setlocale("LC_COLLATE", old_co) }, add = TRUE)
  avail <- intersect(c("C", "C.UTF-8", "nl_NL.utf8", "en_US.UTF-8"), c("C", "C.UTF-8", system("locale -a", intern = TRUE)))
  lapply(avail, function(l) { suppressWarnings({ Sys.setlocale("LC_CTYPE", l); Sys.setlocale("LC_COLLATE", l) }); expr_fun() })
}
all_same <- function(res) all(vapply(res[-1], identical, logical(1), res[[1]]))

test_that("txt_sort is code-point order and identical across locales", {
  x <- c("å", "a", "Z", "z", "æ", "ø", "B", "10", "9", NA)
  expect_identical(txt_sort(x), c("10", "9", "B", "Z", "a", "z", "\u00e5", "\u00e6", "\u00f8", NA))
  expect_true(all_same(with_locales(function() txt_sort(x))))
})

test_that("txt_order breaks ties by the second key and keeps NA last", {
  expect_identical(txt_order(c(2, 2, 1), c("b", "a", "z")), c(3L, 2L, 1L))
  expect_identical(txt_order(c("b", NA, "a")), c(3L, 1L, 2L))
})

test_that("txt_factor / txt_table / txt_split use radix level order", {
  x <- c("b", "å", "a", "a")
  expect_identical(levels(txt_factor(x)), c("a", "b", "å"))
  expect_identical(names(txt_table(x)), c("a", "b", "å"))
  expect_identical(names(txt_split(1:4, x)), c("a", "b", "å"))
  expect_true(all_same(with_locales(function() levels(txt_factor(x)))))
})

test_that("txt_lower is locale-independent and handles Norwegian capitals", {
  x <- c("ÆØÅ BOKMÅL", "ABC", NA)
  expect_identical(txt_lower(x), c("æøå bokmål", "abc", NA))
  expect_true(all_same(with_locales(function() txt_lower(x))))
})

test_that("txt_tokenizer splits words, skips punctuation, and does not depend on the session locale", {
  x <- c("Eie og forvalte aksjer, i Minnoch-AS.", "Bokm\u00e5l \u00f8l 123", "salg av b.la hamburger, m.v.")
  tk <- txt_tokenizer("nb")
  expect_identical(tk(x)[[1]], c("Eie", "og", "forvalte", "aksjer", "i", "Minnoch", "AS"))
  # ICU's en_US_POSIX (the C.UTF-8 default) would split "b.la" / "m.v"; an explicit real locale must not
  expect_identical(tk(x)[[3]], c("salg", "av", "b.la", "hamburger", "m.v"))
  expect_true(all_same(with_locales(function() tk(x))))
  expect_true(all_same(with_locales(function() txt_word_tokenizer(x))))
})

test_that("txt_check_locale warns only for non-UTF-8 sessions", {
  old <- Sys.getlocale("LC_CTYPE"); on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  suppressWarnings(Sys.setlocale("LC_CTYPE", "C.UTF-8")); expect_no_warning(txt_check_locale())
  suppressWarnings(Sys.setlocale("LC_CTYPE", "C")); expect_warning(txt_check_locale(), "not UTF-8")
})
