# Task 14 part 0: every i18n() call with a literal key (or keys chosen by if/else) passes exactly as many arguments as the
# English string has placeholders (found by the cls_codes_under_one warning: a singular key given the plural's argument).
suppressMessages(library(testthat))
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
.flat <- function(x, p = "") { if (!is.list(x)) return(stats::setNames(list(x), p)); do.call(c, lapply(names(x), function(k) .flat(x[[k]], if (nzchar(p)) paste0(p, ".", k) else k))) }
i18n_arity_offenders <- function(files, en) {
  nph <- function(s) { s <- gsub("%%", "", s, fixed = TRUE); m <- regmatches(s, gregexpr("%([0-9]+\\$)?[sd]", s))[[1]]
    pos <- suppressWarnings(as.integer(sub("^%([0-9]+)\\$.*$", "\\1", m[grepl("\\$", m)])))
    if (length(pos)) max(pos) else length(m) }
  out <- list()
  walk <- function(e, file) {
    if (is.call(e)) {
      f <- e[[1]]; fn <- if (is.name(f)) as.character(f) else if (is.call(f) && identical(f[[1]], as.name("::"))) as.character(f[[3]]) else ""
      if (identical(fn, "i18n") && length(e) >= 2L) {
        a <- as.list(e)[-1]; nm <- names(a) %||% rep("", length(a)); un <- a[!nzchar(nm)]
        if (length(un) && !any(vapply(un, function(x) identical(x, as.name("...")), TRUE))) {
          key <- un[[1]]; lits <- if (is.character(key)) key else if (is.call(key) && identical(key[[1]], as.name("if"))) Filter(is.character, as.list(key)[-1]) else list()
          for (k in unlist(lits)) if (!is.null(en[[k]]) && nph(en[[k]]) != length(un) - 1L)
            out[[length(out) + 1L]] <<- data.frame(file = basename(file), key = k, placeholders = nph(en[[k]]), args = length(un) - 1L) } }
      for (x in as.list(e)) if (!missing(x)) walk(x, file) } }
  for (f in files) for (e in parse(f, keep.source = FALSE)) walk(e, f)
  do.call(rbind, out)
}
`%||%` <- function(a, b) if (is.null(a)) b else a

test_that("i18n calls pass as many arguments as the English string has placeholders", {
  en <- .flat(jsonlite::read_json(file.path(root, "inst", "i18n", "en.json")))
  files <- c(list.files(file.path(root, "R"), pattern = "\\.R$", full.names = TRUE), file.path(root, "app.R"))
  off <- i18n_arity_offenders(files, en)
  expect_null(off, info = if (!is.null(off)) paste(capture.output(print(off)), collapse = "\n"))
  # the check itself finds the original bug
  tf <- tempfile(fileext = ".R"); writeLines('x <- i18n(if (n == 1L) "data.cls_codes_under_one" else "data.cls_codes_under", n, lang = l)', tf)
  expect_identical(i18n_arity_offenders(tf, en)$key, "data.cls_codes_under_one")
})
