# R/klass_notes.R -- attach SN 2025 (Klass) explanatory notes to the project's class codes.
# Codes are the register's NACE four-digit groups (D-B12). The class text of a code becomes
# its title plus its notes; when the code itself has no notes it inherits the nearest
# ancestor's (group -> division). Notes split into an INCLUDES part ("Omfatter ...") and an
# EXCLUDES part ("Ekskluderer" / "Omfatter ikke" / "Ekskl.") -- the excludes text must never
# get positive weight in a class vector (D-B11/D-B12), so it is kept as a separate field.
# Bokmaal. No side effects at source time. Klass provenance (URL, version, SHA-256) is in
# docs/DECISIONS.md (D-B10).

suppressMessages({library(jsonlite); library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.klass_strip_html <- function(s) {
  s <- gsub("<[^>]+>", " ", s)          # drop tags
  s <- gsub("&[a-z]+;", " ", s)         # drop entities
  trimws(gsub("[ \t]+", " ", s))        # collapse spaces/tabs, keep newlines
}

# Excludes heading forms seen in SN2025 notes: "Ekskluderer" (dominant), "Omfatter ikke",
# "Ekskl.". Split at the first such heading (line start). Returns list(incl, excl); when no
# excludes heading is present the whole text is includes.
.EXCL_HEADING <- "(^|\n)[ ]*(Omfatter ikke|Ekskluderer|Ekskl\\.)"
split_klass_notes <- function(s) {
  if (is.na(s) || !nzchar(s)) return(list(incl = "", excl = ""))
  m <- regexpr(.EXCL_HEADING, s, ignore.case = TRUE, perl = TRUE)
  if (m[1] == -1L) return(list(incl = trimws(s), excl = ""))
  pos  <- m[1]
  incl <- trimws(substr(s, 1L, pos - 1L))
  excl <- trimws(substr(s, pos, nchar(s)))
  excl <- trimws(sub("^[ \n]*(Omfatter ikke|Ekskluderer|Ekskl\\.)[: ]*", "", excl, ignore.case = TRUE))
  list(incl = incl, excl = excl)
}

# class_codes: data.table(code, div, text_nb, text_en) from build_class_text().
# Returns one row per code with: title (= original text_nb), text_en, notes_full (resolved,
# ancestor-filled), notes_incl, notes_excl, has_notes, has_excludes.
build_class_codes_notes <- function(class_codes, klass_path, lang = "nb") {
  stopifnot(file.exists(klass_path))
  j  <- read_json(klass_path)
  kl <- rbindlist(lapply(j$classificationItems, function(x) data.table(
    code = x$code, parent = x$parentCode %||% NA_character_,
    notes = .klass_strip_html(if (is.null(x$notes)) "" else as.character(x$notes)))))
  setkey(kl, code)
  notes_for <- function(code) {                # nearest-ancestor notes
    cur <- code
    for (.i in 1:8) {
      if (is.na(cur)) break
      row <- kl[.(cur)]
      if (nrow(row) && !is.na(row$notes[1]) && nzchar(row$notes[1])) return(row$notes[1])
      cur <- if (nrow(row)) row$parent[1] else NA_character_
    }
    ""
  }
  cc <- copy(as.data.table(class_codes))
  setnames(cc, "text_nb", "title")
  cc[, notes_full := vapply(code, notes_for, character(1))]
  sp <- lapply(cc$notes_full, split_klass_notes)
  cc[, notes_incl := vapply(sp, `[[`, character(1), "incl")]
  cc[, notes_excl := vapply(sp, `[[`, character(1), "excl")]
  cc[, has_notes := nzchar(notes_full)]
  cc[, has_excludes := nzchar(notes_excl)]
  cc[, .(code, div, title, text_en, notes_full, notes_incl, notes_excl, has_notes, has_excludes)]
}

# Build a (code, div, text_<key>) class-text table from a build_class_codes_notes() result, using one
# notes field ("notes_full" or "notes_incl"). text_<key> = "title. <field>". `key` is the project's
# default variant key (the column the cosine methods read); defaults to "nb" for the Norwegian case.
class_text_from_notes <- function(codes_notes, field = "notes_full", key = "nb") {
  d <- copy(as.data.table(codes_notes))
  v <- d[[field]]; col <- paste0("text_", key)
  d[, (col) := ifelse(!is.na(v) & nzchar(v), paste0(title, ". ", v), title)]
  d[, c("code", "div", col), with = FALSE]
}

# M2a class text: join the per-code LLM enrichment (keyed by unique code) onto every code-title
# vector and assemble text_nb. kind "kw" = title + keywords; kind "full" = title + INCLUDES notes
# + keywords + typical_descriptions (D-B12(4): never the excludes text, never the LLM `excluded`).
build_m2a_class_text <- function(codes_notes, enrich, kind = c("kw", "full"), key = "nb") {
  kind <- match.arg(kind)
  e <- as.data.table(enrich)[, .(code, keywords_text, typical_descriptions_text)]
  d <- merge(copy(as.data.table(codes_notes)), e, by = "code", all.x = TRUE)
  d[is.na(keywords_text), keywords_text := ""]
  d[is.na(typical_descriptions_text), typical_descriptions_text := ""]
  if (!"notes_incl" %in% names(d)) d[, notes_incl := ""]      # projects without notes
  join <- function(...) paste(Filter(nzchar, list(...)), collapse = ". ")
  col <- paste0("text_", key)
  if (kind == "kw") {
    d[, (col) := mapply(join, title, keywords_text, USE.NAMES = FALSE)]
  } else {
    d[, (col) := mapply(join, title, notes_incl, keywords_text, typical_descriptions_text,
                        USE.NAMES = FALSE)]
  }
  d[, c("code", "div", col), with = FALSE]
}

# For a project WITHOUT notes: a minimal codes-notes table (empty notes) so build_m2a_class_text /
# class_text_from_notes work from the code titles alone. `class_codes` is build_class_text()$class_codes.
codes_notes_from_titles <- function(class_codes, key = "nb") {
  d <- copy(as.data.table(class_codes))
  d[, title := d[[paste0("text_", key)]]]
  d[, notes_incl := ""][, notes_full := ""]
  d[, .(code, div, title, notes_incl, notes_full)]
}
