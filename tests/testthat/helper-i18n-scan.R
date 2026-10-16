# helper (auto-sourced): find hard-coded UI strings in the GUI source files with the R parser.
# A "UI string" is a string constant that ends up in a text-bearing call (a SINK: headings, buttons, labels,
# notifications, help text, table 'metric' names). Strings that look like technical ids (lower-case letters,
# digits, _ . : / # % -) and CSS/layout arguments are exempt; so is everything inside i18n(...) / ns(...).
.ui_sinks <- c(paste0("h", 1:6), "p", "strong", "em", "small", "span", "div", "a", "b", "label", "code", "li", "td", "th",
  "helpText", "actionButton", "downloadButton", "radioButtons", "checkboxInput", "checkboxGroupInput", "selectInput",
  "numericInput", "textInput", "textAreaInput", "tabPanel", "modalDialog", "showNotification", "need", "validate",
  "updateSelectInput", "data.frame", "title", "button", "option", "section", "header", "nav")
.ui_skip_args <- c("class", "style", "id", "inputId", "href", "type", "icon", "value", "selected", "width", "height", "min", "max",
  "step", "inline", "target", "rownames", "escape", "options", "dom", "pageLength", "scrollX", "simplifyVector", "outputId",
  "onclick", "onchange", "pattern", "data-s", "data-sub", "data-state", "name", "col_select", "key", "title.id")
.ui_technical <- function(s) !nzchar(trimws(s)) || grepl("^[a-z0-9_.:/#%$-]+$", s) || !grepl("[A-Za-z]", s)

ui_string_offenders <- function(files) {
  out <- list()
  walk <- function(e, file, in_sink = FALSE) {
    if (is.call(e)) {
      fn <- e[[1]]
      nm <- if (is.name(fn)) as.character(fn) else if (is.call(fn) && length(fn) == 3L && as.character(fn[[1]]) %in% c("::", "$", ":::")) as.character(fn[[3]]) else ""
      if (nm %in% c("i18n", "ns", "file.path", "paste0_id", "rp", "loadNamespace", "requireNamespace", "library", "source",
                    "stop", "warning", "message", "cat", "tryCatch_id", "grepl", "sub", "gsub", "regexpr", "Sys.getenv", "exists",
                    "switch_id", "identical", "inherits", "%in%", "is.null")) return(invisible())
      if (nm == "option") return(invisible())      # language autonyms (English / Nederlands / Deutsch) are not translated
      sink <- in_sink || nm %in% .ui_sinks
      if (length(e) > 1L) for (i in 2:length(e)) {
        if (identical(e[[i]], quote(expr = ))) next      # an empty argument, e.g. x[, 1]
        an <- names(e)[i] %||% ""; a <- e[[i]]
        if (nzchar(an) && an %in% .ui_skip_args) next
        if (nm == "data.frame" && !(an %in% "metric")) next
        walk(a, file, sink)
      }
    } else if (is.character(e) && in_sink) {
      for (s in e) if (!.ui_technical(s)) out[[length(out) + 1L]] <<- data.frame(file = basename(file), string = s)
    } else if (is.expression(e) || is.pairlist(e) || is.list(e)) {
      for (i in seq_along(e)) { if (identical(e[[i]], quote(expr = ))) next; walk(e[[i]], file, in_sink) }
    }
    invisible()
  }
  `%||%` <- function(a, b) if (is.null(a)) b else a
  for (f in files) { ex <- parse(f, keep.source = FALSE, encoding = "UTF-8"); for (e in ex) walk(e, f) }
  if (length(out)) do.call(rbind, out) else data.frame(file = character(), string = character())
}
