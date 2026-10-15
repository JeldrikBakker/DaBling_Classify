# Offline test for R/klass_notes.R -- notes attachment, nearest-ancestor fallback, and the
# includes/excludes split.
suppressMessages({library(data.table); library(jsonlite)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "klass_notes.R"))

mk_klass <- function() {
  items <- list(
    list(code = "41",    parentCode = NULL,   level = 2L, name = "Bygg",    notes = "Omfatter bygging."),
    list(code = "41.2",  parentCode = "41",   level = 3L, name = "Bygg2",   notes = ""),                    # no own notes
    list(code = "41.20", parentCode = "41.2", level = 4L, name = "Boliger",
         notes = "<p>Omfatter: Oppføring av boliger.</p>\nEkskluderer:\nOppføring av veier."),     # incl + excl
    list(code = "43.99", parentCode = "43",   level = 4L, name = "Annen",   notes = ""))                    # no notes anywhere
  f <- tempfile(fileext = ".json")
  write_json(list(classificationItems = items), f, auto_unbox = TRUE, null = "null")
  f
}

test_that("own notes attach, HTML strips, and includes/excludes split on the heading", {
  f <- mk_klass()
  cc <- data.table(code = "41.20", div = "41", text_nb = "Boliger", text_en = "Dwellings")
  out <- build_class_codes_notes(cc, f, "nb")
  expect_true(out$has_notes[1] && out$has_excludes[1])
  expect_false(grepl("<[^>]+>", out$notes_full[1]))                 # HTML stripped
  expect_match(out$notes_incl[1], "Oppføring av boliger")      # includes kept
  expect_false(grepl("veier", out$notes_incl[1]))                   # excludes NOT in includes
  expect_match(out$notes_excl[1], "Oppføring av veier")        # excludes captured
  expect_false(grepl("Ekskluderer", out$notes_excl[1]))            # heading word stripped
  # class text from includes only excludes the "veier" term; from full it is present
  expect_false(grepl("veier", class_text_from_notes(out, "notes_incl")$text_nb[1]))
  expect_true(grepl("veier",  class_text_from_notes(out, "notes_full")$text_nb[1]))
})

test_that("a code without own notes inherits the nearest ancestor's notes", {
  f <- mk_klass()
  cc <- data.table(code = "41.2", div = "41", text_nb = "Bygg2", text_en = "")
  out <- build_class_codes_notes(cc, f, "nb")
  expect_true(out$has_notes[1])
  expect_match(out$notes_full[1], "Omfatter bygging")               # from division 41
  expect_false(out$has_excludes[1])                                 # ancestor note has no excludes
})

test_that("a code with no notes anywhere gets none and keeps its bare title", {
  f <- mk_klass()
  cc <- data.table(code = "43.99", div = "43", text_nb = "Annen", text_en = "")
  out <- build_class_codes_notes(cc, f, "nb")
  expect_false(out$has_notes[1])
  expect_identical(class_text_from_notes(out, "notes_full")$text_nb[1], "Annen")
})
