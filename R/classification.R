# R/classification.R -- screen 1, classification block (task 10 part C): the classification SKELETON (codes,
# hierarchy, short titles, levels), label validation against it, the sample-classes table, and the EXTRA
# DESCRIPTION SOURCES of the classes (official notes, keyword lists, documents split per code) that are stored here
# and become layers on screen 2. Nothing here changes how the harness computes: the class texts the methods use are
# still built by R/class_text.R / R/klass_notes.R. Counts over the data run out of core (R/sources.R).
# Sources of the skeleton: from_data (title columns in the training file), file (code, title, parent), api (Klass
# snapshot; Eurostat RAMON is a stub), none. An API fetch is stored once as a snapshot with its sha256 and never
# fetched again implicitly. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

CLASS_SOURCES <- c("from_data", "file", "api", "none")
DESC_KINDS <- c("notes", "keywords", "document")

# ---- the skeleton ------------------------------------------------------------------------------------------------
# returns list(source, codes = data.table(code, parent, level, title_<key>...), levels = data.table(level, name, n), note)
skeleton_build <- function(cfg, root = cfg$.root) {
  src <- proj_classification_source(cfg); cl <- cfg$classification
  empty <- data.table(code = character(), parent = character(), level = integer())
  codes <- switch(src,
    none = empty,
    from_data = .skeleton_from_data(cfg, root),
    file = .skeleton_from_file(cfg, root),
    api = .skeleton_from_api(cfg, root),
    stop("unknown classification source: ", src, call. = FALSE))
  if (!nrow(codes)) return(list(source = src, codes = codes, levels = data.table(level = integer(), name = character(), n = integer())))
  if (identical(src, "from_data") && !is.null(cl$from_data$title_snapshot)) codes <- .skeleton_titles_from_snapshot(codes, cl$from_data$title_snapshot, root)
  lv <- codes[, .(n = .N), by = level][order(level)]
  nm <- unlist(cl$level_names %||% list())
  lv[, name := if (length(nm) >= max(level)) nm[level] else paste0("level ", level)]
  list(source = src, codes = codes[], levels = lv[, .(level, name, n)])
}

# from_data: the fine code column with its title columns (one per variant) from the TRAIN file; a second level is
# the evaluation label (labels.target_rule), the parent of every fine code. Out of core: one GROUP BY.
.skeleton_from_data <- function(cfg, root) {
  fd <- cfg$classification$from_data; vars <- proj_class_variants(cfg)
  tcol <- vapply(vars, function(v) v$title_col, character(1)); keys <- vapply(vars, function(v) v$key, character(1))
  g <- src_with(list(path = cfg$paths$train), function(h) src_group_count(h, unique(c(fd$code_col, tcol))), root)
  g <- g[!is.na(get(fd$code_col))]
  fine <- g[, c(list(code = as.character(get(fd$code_col))), lapply(setNames(tcol, paste0("title_", keys)), function(t) get(t)[which.max(n)])),
            by = c(fd$code_col)][, -1L]
  fine[, parent := proj_target(cfg, code)]
  top <- if (identical(proj_target(cfg, fine$code), fine$code)) NULL
         else data.table(code = unique(fine$parent), parent = NA_character_, level = 1L)
  if (is.null(top)) fine[, `:=`(parent = NA_character_, level = 1L)] else fine[, level := 2L]
  out <- rbind(top, fine, fill = TRUE)
  setcolorder(out, c("code", "parent", "level")); out[txt_order(level, code)]
}

# file: a csv/parquet/xlsx with code, title(s), parent; levels follow the parent chain (roots = level 1)
.skeleton_from_file <- function(cfg, root) {
  f <- cfg$classification$file; vars <- proj_class_variants(cfg)
  pcol <- f$parent_col %||% "parent"
  d <- src_with(list(path = f$path), function(h) src_read_cols(h, intersect(unique(c(f$code_col %||% "code", pcol,
         vapply(vars, function(v) v$title_col, character(1)))), src_columns(h))), root)
  out <- data.table(code = as.character(d[[f$code_col %||% "code"]]),
                    parent = if (pcol %in% names(d)) as.character(d[[pcol]]) else NA_character_)
  for (v in vars) if (v$title_col %in% names(d)) out[[paste0("title_", v$key)]] <- as.character(d[[v$title_col]])
  out[!nzchar(parent %||% ""), parent := NA_character_]
  out[, level := .skeleton_depth(code, parent)]
  out[txt_order(level, code)]
}
.skeleton_depth <- function(code, parent) {
  p <- setNames(parent, code); depth <- integer(length(code))
  for (i in seq_along(code)) { d <- 1L; x <- parent[i]; seen <- code[i]
    while (!is.na(x) && x %in% code && !(x %in% seen) && d < 20L) { d <- d + 1L; seen <- c(seen, x); x <- p[[x]] }
    depth[i] <- d }
  depth
}

# api: the Klass provider (dataset-specific by design, v2 rule 1) reads the stored snapshot; RAMON is a stub
.skeleton_from_api <- function(cfg, root) {
  a <- cfg$classification$api
  if (!identical(a$provider %||% "klass", "klass")) stop("API provider '", a$provider, "' is not implemented yet (Eurostat RAMON is planned)", call. = FALSE)
  snap <- a$snapshot %||% cfg$classification$notes
  if (is.null(snap) || !file.exists(proj_path(root, snap)))
    stop("no Klass snapshot stored for this project: fetch it once (classification_fetch_klass) and save the project", call. = FALSE)
  j <- jsonlite::read_json(proj_path(root, snap))
  it <- j$classificationItems
  key <- proj_default_variant_key(cfg) %||% "title"
  out <- data.table(code = vapply(it, function(x) x$code, ""), parent = vapply(it, function(x) x$parentCode %||% NA_character_, ""),
                    level = as.integer(vapply(it, function(x) as.character(x$level), "")))
  out[[paste0("title_", key)]] <- vapply(it, function(x) x$shortName %||% x$name %||% NA_character_, "")
  out[!nzchar(parent), parent := NA_character_]
  out[txt_order(level, code)]
}

# optional title source next to "from the data" (task 10, reviewer): codes that have no title in the data (with a
# truncate rule: the divisions) take their title from a stored Klass snapshot. Only MISSING titles are filled, only for
# the snapshot's variant key, and the source is recorded per code (title_source). Never a network call.
.skeleton_titles_from_snapshot <- function(codes, ts, root) {
  path <- proj_path(root, ts$path %||% ts); key <- ts$key %||% "nb"; col <- paste0("title_", key)
  if (!file.exists(path)) stop("title snapshot not found: ", path, call. = FALSE)
  it <- jsonlite::read_json(path)$classificationItems
  # name_field: "shortName" (default; abbreviated, e.g. "Forretningsm. tjenesteyt. ellers") or "name" (the full name)
  nf <- ts$name_field %||% "shortName"; if (!nf %in% c("shortName", "name")) stop("title_snapshot.name_field must be shortName or name", call. = FALSE)
  pick <- function(x) if (identical(nf, "name")) x$name %||% x$shortName %||% NA_character_ else x$shortName %||% x$name %||% NA_character_
  kl <- setNames(vapply(it, pick, ""), vapply(it, function(x) x$code, ""))
  if (!col %in% names(codes)) codes[[col]] <- NA_character_
  codes[, title_source := fifelse(is.na(get(col)) | !nzchar(get(col)), NA_character_, "data")]
  fill <- (is.na(codes[[col]]) | !nzchar(codes[[col]])) & codes$code %in% names(kl)
  set(codes, which(fill), col, unname(kl[codes$code[fill]])); set(codes, which(fill), "title_source", "klass snapshot")
  codes
}

# fetch a Klass version ONCE and store it as a snapshot (path + sha256 go into the project config). Network.
classification_fetch_klass <- function(version_id, language = "nb", root = getwd(), dest_dir = "data/raw/klass") {
  url <- sprintf("https://data.ssb.no/api/klass/v1/versions/%s.json?language=%s", version_id, language)
  dir.create(file.path(root, dest_dir), recursive = TRUE, showWarnings = FALSE)
  dest <- file.path(dest_dir, sprintf("klass_v%s_%s.json", version_id, language))
  httr2::request(url) |> httr2::req_timeout(60) |> httr2::req_perform(path = file.path(root, dest))
  list(snapshot = dest, sha256 = digest::digest(file = file.path(root, dest), algo = "sha256"), url = url,
       fetched = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
}

# ---- label validation against the skeleton -----------------------------------------------------------------------
# raw label counts per file (out of core) -> unknown codes, codes without a title, level mix, not-a-class codes
classification_label_counts <- function(cfg, root = cfg$.root) {
  lc <- proj_label_col(cfg); if (is.null(lc)) return(data.table(code = character(), n = numeric()))
  rbindlist(lapply(intake_files(cfg), function(f) src_with(f, function(h) {
    if (!lc %in% src_columns(h)) return(NULL)
    g <- src_group_count(h, lc); setnames(g, lc, "code"); g[, role := f$role]; g }, root)))[!is.na(code)][, .(n = sum(n)), by = .(code, role)]
}
classification_validate <- function(cfg, skel, counts) {
  if (!nrow(skel$codes) || !nrow(counts)) return(list(checked = FALSE))
  # a skeleton built from the data comes from the TRAIN file: codes that occur only in test are not "outside the
  # classification" but test-only codes (the health check reports those separately), so only train material is checked
  if (identical(skel$source, "from_data")) counts <- counts[role %in% c("train", "to_split")]
  tot <- counts[, .(n = sum(n)), by = code]
  excl_raw <- unique(c(unlist(cfg$labels$exclude_codes), unlist(cfg$eval$exclude_divisions)))
  not_class <- tot[code %in% excl_raw | proj_target(cfg, code) %in% excl_raw]
  known <- tot[code %in% skel$codes$code]
  unknown <- tot[!code %in% skel$codes$code & !code %in% not_class$code][order(-n)]
  tcols <- grep("^title_", names(skel$codes), value = TRUE)
  no_title <- if (length(tcols)) skel$codes[code %in% known$code & (is.na(get(tcols[1])) | !nzchar(get(tcols[1]))), code] else character()
  lv <- skel$codes[code %in% known$code, .N, by = level]
  list(checked = TRUE, n_label_codes = nrow(tot), unknown = unknown, no_title = no_title,
       label_levels = lv, level_mix = nrow(lv) > 1L, not_a_class = not_class)
}

# the sample-classes table at the evaluation level: code, title, records (train file), sorted by records
classification_class_table <- function(cfg, skel, counts) {
  if (!nrow(counts)) return(data.table(code = character(), title = character(), records = numeric()))
  tr <- counts[role %in% c("train", "to_split")]
  d <- tr[, .(records = sum(n)), by = .(code = proj_target(cfg, code))][!is.na(code)]
  tcols <- grep("^title_", names(skel$codes), value = TRUE)
  ti <- if (length(tcols)) setNames(skel$codes[[tcols[1]]], skel$codes$code) else character()
  # a target code without a title of its own (from_data: the divisions) shows how many fine codes it holds instead
  # of borrowing one of their titles
  d[, title := unname(ti[code])]
  nc <- skel$codes[!is.na(parent), .N, by = parent]
  d[, n_codes := nc$N[match(code, nc$parent)]][is.na(n_codes), n_codes := 0L]
  # and the titles of a few of the codes below it, those with the most records first (task 17 part E): what such a class is about
  below <- tr[, .(n = sum(n)), by = .(target = proj_target(cfg, code), code)][, title := unname(ti[code])][!is.na(title) & nzchar(title) & code != target]
  setorder(below, target, -n, code)
  d[, examples := Map(function(k, t) if (is.na(t) || !nzchar(t)) utils::head(unique(below[target == k]$title), 3L) else character(), code, title)]
  d[order(-records, code, method = "radix")][]
}

# ---- extra description sources ----------------------------------------------------------------------------------
# A source is stored in the project config (classification.descriptions) with its file, kind, sha256 and coverage,
# and its parsed per-code passages under data/processed/<project>/descriptions/<sha16>.parquet (code, part, text).
# They are NOT used by any method yet (screen 2 turns them into layers).
.desc_dir <- function(cfg, root) file.path(dirname(units_project_dir(cfg, root)), "descriptions")

description_parse <- function(path, kind, skel, cfg = NULL) {
  ext <- txt_lower(tools::file_ext(path)); codes <- skel$codes$code
  if (kind == "notes") {
    if (ext == "json") { j <- jsonlite::read_json(path); it <- j$classificationItems
      d <- data.table(code = vapply(it, function(x) x$code, ""), notes = vapply(it, function(x) .klass_strip_html(x$notes %||% ""), ""))
      d <- d[nzchar(notes)]
      parts <- lapply(d$notes, split_klass_notes)
      return(rbind(data.table(code = d$code, part = "includes", text = vapply(parts, `[[`, "", "incl")),
                   data.table(code = d$code, part = "excludes", text = vapply(parts, `[[`, "", "excl")))[nzchar(text)]) }
    t <- .desc_table(path); cn <- names(t)
    if (all(c("includes", "excludes") %in% cn))
      return(rbind(data.table(code = t$code, part = "includes", text = t$includes), data.table(code = t$code, part = "excludes", text = t$excludes))[!is.na(text) & nzchar(text)])
    return(data.table(code = t$code, part = "notes", text = t[[setdiff(cn, "code")[1]]])[!is.na(text) & nzchar(text)])
  }
  if (kind == "keywords") { t <- .desc_table(path)
    return(data.table(code = as.character(t$code), part = "keywords", text = as.character(t[[setdiff(names(t), "code")[1]]]))[!is.na(text) & nzchar(text)]) }
  # document: paragraphs; a paragraph that STARTS with a code of the skeleton opens that code's section and the
  # following paragraphs belong to it until the next such heading. A code mentioned inside a paragraph (e.g. an
  # exclusion "see 46.38") is not an assignment.
  paras <- .desc_paragraphs(path, ext)
  if (!length(paras)) return(data.table(code = character(), part = character(), text = character()))
  esc <- stringi::stri_replace_all_regex(codes[order(-nchar(codes))], "([\\\\.\\[\\](){}^$*+?|])", "\\\\$1")
  head_re <- paste0("^\\s*(", paste(esc, collapse = "|"), ")(?![0-9.])")
  m <- regmatches(paras, regexpr(head_re, paras, perl = TRUE))
  hit <- regexpr(head_re, paras, perl = TRUE) > 0
  cur <- NA_character_; owner <- character(length(paras)); k <- 0L
  for (i in seq_along(paras)) { if (hit[i]) { k <- k + 1L; cur <- trimws(m[k]) }; owner[i] <- cur }
  d <- data.table(code = owner, part = "document", text = paras)[!is.na(code)]
  d[, .(text = paste(text, collapse = "\n")), by = .(code, part)]
}
.desc_table <- function(path) {
  t <- src_with(list(path = path), function(h) src_read_cols(h, src_columns(h)), dirname(path))
  if (!"code" %in% names(t)) setnames(t, 1L, "code"); t[, code := as.character(code)]; t
}
.desc_paragraphs <- function(path, ext) {
  txt <- switch(ext,
    txt = , md = readLines(path, warn = FALSE, encoding = "UTF-8"),
    docx = { x <- tempfile(); utils::unzip(path, files = "word/document.xml", exdir = x)
      xml <- paste(readLines(file.path(x, "word", "document.xml"), warn = FALSE, encoding = "UTF-8"), collapse = "")
      p <- regmatches(xml, gregexpr("<w:p[ >].*?</w:p>", xml, perl = TRUE))[[1]]
      vapply(p, function(s) { t <- regmatches(s, gregexpr("<w:t[^>]*>[^<]*</w:t>", s, perl = TRUE))[[1]]
        paste(gsub("<[^>]+>", "", t), collapse = "") }, "", USE.NAMES = FALSE) },
    pdf = { if (!requireNamespace("pdftools", quietly = TRUE)) stop("PDF needs the optional pdftools package; use txt, md or docx", call. = FALSE)
      unlist(strsplit(paste(pdftools::pdf_text(path), collapse = "\n"), "\n")) },
    stop("documents: txt, md, docx (pdf with the optional pdftools package)", call. = FALSE))
  if (ext %in% c("txt", "md", "pdf")) {                       # paragraphs = blocks separated by blank lines
    g <- cumsum(!nzchar(trimws(txt))); blocks <- split(trimws(txt), g)
    txt <- vapply(blocks, function(b) paste(b[nzchar(b)], collapse = " "), "", USE.NAMES = FALSE)
  }
  txt <- trimws(txt); txt[nzchar(txt)]
}

# coverage: codes of the skeleton with at least one passage, overall and per level
description_coverage <- function(parsed, skel) {
  have <- unique(parsed$code)
  lv <- skel$codes[, .(covered = sum(code %in% have), total = .N), by = level][order(level)]
  lv <- merge(lv, skel$levels[, .(level, name)], by = "level", all.x = TRUE)
  list(covered = sum(skel$codes$code %in% have), total = nrow(skel$codes), by_level = lv[],
       unmatched = setdiff(have, skel$codes$code))
}

# add a description source to the project: parse, store the passages, record file/kind/sha256/coverage in cfg
description_add <- function(cfg, path, kind, root = cfg$.root, skel = skeleton_build(cfg, root)) {
  if (!kind %in% DESC_KINDS) stop("description kind: notes, keywords or document", call. = FALSE)
  full <- proj_path(root, path); sha <- digest::digest(file = full, algo = "sha256")
  parsed <- description_parse(full, kind, skel, cfg)
  cov <- description_coverage(parsed, skel)
  dir.create(.desc_dir(cfg, root), recursive = TRUE, showWarnings = FALSE)
  out <- file.path(.desc_dir(cfg, root), paste0(substr(sha, 1, 16), ".parquet")); arrow::write_parquet(parsed, out)
  best <- cov$by_level[covered > 0][order(-covered / total)][1]
  entry <- list(path = path, kind = kind, sha256 = sha, added = format(Sys.Date()),
                coverage = list(covered = cov$covered, total = cov$total,
                                best_level = if (nrow(best)) list(name = best$name, covered = best$covered, total = best$total) else NULL),
                passages = proj_rel(root, out))
  cfg$classification$descriptions <- c(Filter(function(d) !identical(d$sha256, sha), cfg$classification$descriptions %||% list()), list(entry))
  cfg
}
description_remove <- function(cfg, i) { d <- cfg$classification$descriptions; d[[i]] <- NULL
  cfg$classification$descriptions <- if (length(d)) d else NULL; cfg }
