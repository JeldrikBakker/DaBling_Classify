# i18n (task 09 part B): tables, fallback, user setting, NL/DE rendering, and the rule that no UI string is
# hard-coded in the GUI sources (R/mod_*.R, R/shell.R, app.R).
suppressMessages({library(testthat); library(shiny)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
html <- function(x) paste(as.character(x), collapse = "")
flat_keys <- function(lang) names(i18n_table(lang, root))

test_that("nl and de are subsets of en with identical % placeholders and no empty strings", {
  en <- i18n_table("en", root)
  for (l in c("nl", "de")) {
    tb <- i18n_table(l, root); expect_true(length(tb) > 100, info = l)
    expect_true(all(names(tb) %in% names(en)), info = paste(l, "keys not in en:", paste(setdiff(names(tb), names(en)), collapse = ", ")))
    expect_true(all(nzchar(unlist(tb))), info = l)
    ph <- function(x) regmatches(x, gregexpr("%[sd%]", x))
    for (k in names(tb)) expect_identical(ph(tb[[k]]), ph(en[[k]]), info = paste(l, k))
  }
})

test_that("COMPLETE: every English key exists in nl and de, and no table has a key English lacks (task 15 part B)", {
  en <- flat_keys("en")
  for (l in c("nl", "de")) {
    expect_identical(setdiff(en, flat_keys(l)), character(), info = paste(l, "missing"))
    expect_identical(setdiff(flat_keys(l), en), character(), info = paste(l, "extra"))
  }
})

test_that("every i18n(\"key\") used in the GUI/engine sources exists in the English table", {
  files <- c(list.files(file.path(root, "R"), pattern = "[.]R$", full.names = TRUE), file.path(root, "app.R"))
  used <- character()
  walk <- function(e) { if (is.call(e)) { if (identical(e[[1]], as.name("i18n")) && length(e) > 1 && is.character(e[[2]])) used <<- c(used, e[[2]])
                          for (i in seq_along(e)[-1]) if (!identical(e[[i]], quote(expr = ))) walk(e[[i]]) }
                        else if (is.pairlist(e) || is.list(e) || is.expression(e)) for (i in seq_along(e)) if (!identical(e[[i]], quote(expr = ))) walk(e[[i]]) }
  for (f in files) for (e in parse(f, keep.source = FALSE, encoding = "UTF-8")) walk(e)
  expect_true(length(used) > 100)
  expect_identical(setdiff(unique(used), flat_keys("en")), character())
  # keys built from a name: step.<s>, title.<s>, sub.<screen>.<sub>, placeholder.<task>, step.state.<state>
  dyn <- c(paste0("step.", WB_STEPS), paste0("title.", WB_STEPS), paste0("placeholder.", unlist(WB_TASK)), paste0("step.state.", c("done", "current", "todo", "blocked")),
           unlist(lapply(names(WB_SUBS), function(s) paste0("sub.", s, ".", WB_SUBS[[s]]))))
  expect_identical(setdiff(dyn, flat_keys("en")), character())
  for (l in c("nl", "de")) expect_identical(setdiff(dyn, flat_keys(l)), character(), info = l)
})

test_that("a key missing in a language falls back to English and is logged once; an unknown key returns itself", {
  i18n_reset()
  expect_message(a <- i18n("nav.previous", lang = "nl"), NA)               # translated in nl: no message
  expect_identical(a, i18n_table("nl", root)[["nav.previous"]])
  expect_message(b <- i18n("results.fake_key_x", lang = "nl"), "missing in English")
  expect_identical(b, "results.fake_key_x")
  expect_silent(suppressMessages(i18n("results.fake_key_x", lang = "nl")))      # second time: silent
  # a key only present in en: the real tables are complete, so a temporary table set with one Dutch key removed
  tr <- tempfile("i18n"); dir.create(file.path(tr, "inst", "i18n"), recursive = TRUE)
  file.copy(file.path(i18n_dir(root), "en.json"), file.path(tr, "inst", "i18n", "en.json"))
  nlr <- jsonlite::fromJSON(file.path(i18n_dir(root), "nl.json"), simplifyVector = FALSE); nlr$nav$previous <- NULL
  writeLines(jsonlite::toJSON(nlr, auto_unbox = TRUE, pretty = TRUE), file.path(tr, "inst", "i18n", "nl.json"))
  expect_message(v <- i18n("nav.previous", lang = "nl", root = tr), "using English"); expect_identical(v, i18n_table("en", tr)[["nav.previous"]])
  expect_no_message(i18n("nav.previous", lang = "nl", root = tr))
})

test_that("Dutch and German render the stepper, titles, navigation, status card and primary buttons", {
  st <- list(data = "done", enrich = "todo", label = "blocked", design = "blocked", results = "blocked")
  nl <- html(wb_stepper_ui(st, "data", "nl")); de <- html(wb_stepper_ui(st, "data", "de"))
  for (t in c("1 Data &amp; opzet", "2 Verrijken", "3 Labelen", "4 Ontwerpen &amp; draaien", "5 Resultaten &amp; rapport", "Instellingen")) expect_match(nl, t, fixed = TRUE)
  for (t in c("1 Daten &amp; Aufbau", "2 Anreichern", "3 Kodieren", "4 Entwerfen &amp; ausführen", "5 Ergebnisse &amp; Bericht", "Einstellungen")) expect_match(de, t, fixed = TRUE)
  expect_match(html(wb_nav_bar_ui("data", "setup", "nl")), "Vorige: Data"); expect_match(html(wb_nav_bar_ui("data", "setup", "nl")), "Volgende: Klassen")
  expect_match(html(wb_nav_bar_ui("data", "setup", "de")), "Zurück: Daten"); expect_match(html(wb_nav_bar_ui("data", "setup", "de")), "Weiter: Klassen")
  ps <- list(loaded = TRUE, sets = list(train = 10L, dev = 2L, test = 4L), unique = 8L, total = 10L, overlap = 0.4, flags = 1L, lockbox = 3L)
  expect_match(html(wb_status_card_ui(ps, "nl")), "Testteksten gezien in train"); expect_match(html(wb_status_card_ui(ps, "nl")), "vergrendeld")
  expect_match(html(wb_status_card_ui(ps, "de")), "Testtexte im Training gesehen"); expect_match(html(wb_status_card_ui(ps, "de")), "gesperrt")
  expect_match(html(wb_screen_ui("label", "coding", "nl")), "Labelen"); expect_match(html(wb_screen_ui("label", "coding", "de")), "Kodieren")
  expect_match(html(wb_job_bar_ui(list(state = "running", busy = TRUE, action = "x", stage = "", progress = NA_real_, elapsed_s = 5, eta_s = NA_real_), "nl")), "Annuleren")
  expect_match(html(wb_job_bar_ui(list(state = "running", busy = TRUE, action = "x", stage = "", progress = NA_real_, elapsed_s = 5, eta_s = NA_real_), "de")), "Abbrechen")
  expect_match(html(wb_help("help.lockbox", "nl")), "vergrendelde testset"); expect_match(html(wb_help("help.lockbox", "de")), "gesperrte Testset")
})

test_that("the language selector reflects the active language", {
  expect_match(html(wb_header_ui("p", "nl")), 'value="nl" selected')
  expect_match(html(wb_header_ui("p", "de")), 'value="de" selected')
})

test_that("the interface language is a persisted user setting; bad or missing files mean defaults", {
  f <- tempfile(fileext = ".json"); old <- Sys.getenv("WB_USER_SETTINGS", NA); Sys.setenv(WB_USER_SETTINGS = f)
  on.exit(if (is.na(old)) Sys.unsetenv("WB_USER_SETTINGS") else Sys.setenv(WB_USER_SETTINGS = old), add = TRUE)
  expect_identical(interface_language(), "en")                          # no file
  expect_true(user_setting_set("interface_lang", "nl")); expect_identical(interface_language(), "nl")
  expect_true(file.exists(f)); expect_identical(user_setting_get("interface_lang"), "nl")
  user_setting_set("other", 3); expect_identical(user_setting_get("interface_lang"), "nl"); expect_equal(user_setting_get("other"), 3)
  writeLines("{ not json", f); expect_identical(interface_language(), "en")   # corrupt file
  user_setting_set("interface_lang", "xx"); expect_identical(interface_language(), "en")   # unknown language
  Sys.unsetenv("WB_USER_SETTINGS"); expect_match(user_settings_path(), "classification-workbench.*settings.json$")
})

test_that("no UI string is hard-coded in R/mod_*.R, R/shell.R or app.R", {
  files <- c(list.files(file.path(root, "R"), pattern = "^mod_.*[.]R$", full.names = TRUE), file.path(root, "R", "shell.R"), file.path(root, "app.R"))
  off <- ui_string_offenders(files)
  expect_equal(nrow(off), 0L, info = paste(utils::capture.output(print(off)), collapse = "\n"))
})

test_that("the scanner itself finds a hard-coded string (the rule is not vacuous)", {
  f <- tempfile(fileext = ".R"); writeLines(c('x <- function() shiny::tagList(shiny::h3("Hard coded title"), shiny::actionButton(ns("go"), "Go now"),',
    '  shiny::showNotification(sprintf("Started: %s", a)), shiny::h3(i18n("ok.key")), shiny::div(class = "alert", id = "x"))'), f)
  off <- ui_string_offenders(f); expect_setequal(off$string, c("Hard coded title", "Go now", "Started: %s"))
})

test_that("German: a blocked step is 'blockiert', the locked test set is 'gesperrt'", {
  expect_identical(i18n("step.state.blocked", lang = "de"), "blockiert")
  expect_identical(i18n("status.locked", lang = "de"), "gesperrt")
  expect_match(html(wb_stepper_ui(list(data = "blocked"), "enrich", "de")), 'title="blockiert"', fixed = TRUE)
})

test_that("the German table is marked as awaiting native-speaker review, and the marker is not a UI string", {
  raw <- jsonlite::fromJSON(file.path(i18n_dir(root), "de.json"), simplifyVector = FALSE)
  expect_match(raw[["_meta"]][["status"]], "moedertaalspreker")
  expect_false(any(startsWith(names(i18n_table("de", root)), "_meta")))
})
