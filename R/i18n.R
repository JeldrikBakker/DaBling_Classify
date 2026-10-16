# R/i18n.R -- interface strings. Every UI string comes from a translation table (inst/i18n/<lang>.json),
# looked up by key; the interface language is a USER setting, the data language a project setting (v2 rule 7).
# English is the reference and the fallback: a key missing in another language falls back to English and is
# logged once per session. (Part B adds persistence of the user setting and the Dutch/German tables.)
# Named i18n() on purpose: base::t() is the matrix transpose. No side effects at source time.

.i18n_state <- new.env(parent = emptyenv())
.i18n_state$tables <- list(); .i18n_state$missing <- character()

i18n_dir <- function(root = NULL) {
  if (is.null(root)) root <- Sys.getenv("WB_ROOT", "")
  if (!nzchar(root)) root <- tryCatch(project_root(), error = function(e) getwd())
  file.path(root, "inst", "i18n")
}

# flat named list key -> string (a nested JSON object is flattened with dots)
i18n_table <- function(lang = "en", root = NULL) {
  key <- paste(i18n_dir(root), lang)
  if (!is.null(.i18n_state$tables[[key]])) return(.i18n_state$tables[[key]])
  f <- file.path(i18n_dir(root), paste0(lang, ".json"))
  tb <- if (file.exists(f)) unlist(jsonlite::fromJSON(paste(readLines(f, encoding = "UTF-8", warn = FALSE), collapse = "\n"),
                                                     simplifyVector = FALSE)) else character()
  .i18n_state$tables[[key]] <- as.list(tb)
  .i18n_state$tables[[key]]
}
i18n_reset <- function() { .i18n_state$tables <- list(); .i18n_state$missing <- character(); invisible(TRUE) }

i18n_lang <- function() getOption("wb.lang", "en")
i18n_set_lang <- function(lang) { options(wb.lang = lang); invisible(lang) }

# i18n("key") or i18n("key", arg1, arg2) -> sprintf(string, ...). Unknown key -> the key itself (visible, logged).
i18n <- function(key, ..., lang = NULL, root = NULL) {
  lang <- lang %||% i18n_lang()
  v <- i18n_table(lang, root)[[key]]
  if (is.null(v) && !identical(lang, "en")) {
    k <- paste(lang, key)
    if (!(k %in% .i18n_state$missing)) { .i18n_state$missing <- c(.i18n_state$missing, k)
      message("i18n: key '", key, "' missing in '", lang, "', using English") }
    v <- i18n_table("en", root)[[key]]
  }
  if (is.null(v)) {
    k <- paste("en", key)
    if (!(k %in% .i18n_state$missing)) { .i18n_state$missing <- c(.i18n_state$missing, k)
      message("i18n: key '", key, "' missing in English") }
    return(key)
  }
  if (...length()) sprintf(v, ...) else v
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
