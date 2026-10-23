# R/overlap.R -- OVERLAP CONTROL (task 11 part C): the term x class overlap matrix and its resolutions.
#
# Overlap matrix: for a layer, or a combination of layers, every word (>= 3 letters/digits, lower-cased, stopwords
# removed, unstemmed) with the number of CLASSES (target level) whose text contains it and which classes. The unit is
# words x classes; the mockup's "1,208 shared terms" is not reproduced by any unit (words x classes gives 1,506 for the
# Norwegian llm_keywords, words x codes 1,869) and is treated as illustrative.
#
# Resolutions: a table (term, action, factor, class) per layer version, stored as
# data/processed/<project>/layers/<id>_v<n>/resolutions/<name>.json (tracked: small, and it is part of the version):
#   keep        -- nothing changes;
#   drop        -- the word is removed from this layer's text in every class;
#   downweight  -- the word's column in the composed class matrix is multiplied by `factor` (the cosine on a composed
#                  text has one weight per term, so the factor acts on the term wherever it occurs in the class text);
#   llm_assign  -- the word stays only in `class` and is dropped from the others. Generating these assignments needs
#                  one LLM call per term (approval and a token estimate first); applying a stored table is offline.
# A resolution only removes or down-weights words of a seen layer and adds no text, so it needs no new "seen" step;
# it is recorded per run in layers_used.json (name + sha256). Rungs name the resolution: spec$resolve = list(<layer> = <name>).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

RESOLUTION_ACTIONS <- c("keep", "drop", "downweight", "llm_assign")

.overlap_words <- function(cfg, text) {
  stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg)), error = function(e) character())
  lapply(.layer_terms(text, proj_text_locale(cfg)), function(w) w[!w %in% stopw])
}

# the matrix for one layer or a combination (list of layers): term, n_classes, classes, layers (where the term comes from)
overlap_matrix <- function(cfg, layers) {
  if (!is.null(layers$content)) layers <- list(layers)
  d <- rbindlist(lapply(layers, function(x) { w <- .overlap_words(cfg, x$content$text)
    data.table(cls = rep(x$content$div, lengths(w)), term = unlist(w), layer = x$id) }))
  if (!nrow(d)) return(data.table(term = character(), n_classes = integer(), classes = character(), layers = character()))
  d <- unique(d)
  out <- d[, .(n_classes = uniqueN(cls), classes = paste(txt_sort(unique(cls)), collapse = ","), layers = paste(sort(unique(layer)), collapse = "+")), by = term]
  out[order(-n_classes, term, method = "radix")][]
}

# pre-declared rules -> a resolution table: every term in >= min_classes classes is dropped, or down-weighted by
# 1/n_classes ("inverse") or a fixed factor
resolution_rule <- function(ov, rule = c("drop_shared", "downweight_shared"), min_classes = 2L, factor = "inverse") {
  rule <- match.arg(rule); s <- ov[n_classes >= min_classes]
  if (rule == "drop_shared") return(s[, .(term, action = "drop", factor = NA_real_, class = NA_character_)])
  f <- if (identical(factor, "inverse")) 1 / s$n_classes else rep(as.numeric(factor), nrow(s))
  s[, .(term, action = "downweight", factor = f, class = NA_character_)]
}

.resolution_dir <- function(cfg, root, id, version) file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, version), "resolutions")
# canonical form for storage and the hash: factors at 12 significant digits (a JSON round trip keeps them exactly)
.resolution_canon <- function(tab) tab[, .(term = as.character(term), action = as.character(action), factor = signif(as.numeric(factor), 12L), class = as.character(class))]
resolution_save <- function(cfg, root, id, version, name, table, rule = NA_character_, by = "user") {
  table <- as.data.table(table); stopifnot(all(c("term", "action") %in% names(table)), all(table$action %in% RESOLUTION_ACTIONS))
  if (!grepl("^[A-Za-z0-9_.-]+$", name)) stop("RESOLUTION: name may contain letters, digits, '_', '.', '-' only", call. = FALSE)
  if (any(table$action == "downweight" & !(table$factor > 0 & table$factor <= 1))) stop("RESOLUTION: a down-weight factor lies in (0, 1]", call. = FALSE)
  if (any(table$action == "llm_assign" & is.na(table$class))) stop("RESOLUTION: llm_assign needs the class", call. = FALSE)
  d <- .resolution_dir(cfg, root, id, version); f <- file.path(d, paste0(name, ".json"))
  if (file.exists(f)) stop("RESOLUTION: '", name, "' exists for ", id, " v", version, "; resolutions are never overwritten", call. = FALSE)
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
  if (is.null(table$factor)) table$factor <- NA_real_
  if (is.null(table$class)) table$class <- NA_character_
  tab <- .resolution_canon(table)
  r <- list(layer = id, version = as.integer(version), name = name, rule = rule, by = by, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
            counts = as.list(table(factor(tab$action, RESOLUTION_ACTIONS))), sha256 = digest::digest(tab, algo = "sha256"), table = tab)
  jsonlite::write_json(r, f, auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null", null = "null"); invisible(r)
}
resolution_load <- function(cfg, root, id, version, name) {
  f <- file.path(.resolution_dir(cfg, root, id, version), paste0(name, ".json"))
  if (!file.exists(f)) stop(sprintf("RESOLUTION: no resolution '%s' for layer %s v%s (Enrich, overlap panel)", name, id, version), call. = FALSE)
  r <- jsonlite::read_json(f, simplifyVector = TRUE); r$table <- as.data.table(r$table)
  r$table <- .resolution_canon(r$table)
  if (!identical(digest::digest(r$table, algo = "sha256"), r$sha256))
    stop("RESOLUTION: ", f, " does not match its stored hash", call. = FALSE)
  r
}
resolutions_list <- function(cfg, root, id, version) {
  d <- .resolution_dir(cfg, root, id, version); sub("\\.json$", "", list.files(d, pattern = "\\.json$"))
}

# apply the drop / llm_assign part of a resolution to a layer's content (words removed at word boundaries, case-
# insensitive; separators left empty by a removal are tidied)
.resolution_apply_text <- function(content, tab) {
  drop_all <- tab[action == "drop"]$term; asg <- tab[action == "llm_assign"]
  w_ok <- function(w) w[grepl("^[\\p{L}\\p{N}]+$", w, perl = TRUE)]       # overlap terms are letters/digits only: no escaping needed
  rx <- function(w) { w <- w_ok(w); if (length(w)) paste0("(?i)(?<![\\p{L}\\p{N}])(", paste(w, collapse = "|"), ")(?![\\p{L}\\p{N}])") else NULL }
  out <- copy(content); txt <- out$text
  cls <- unique(out$div)
  for (k in cls) { i <- which(out$div == k); w <- c(drop_all, asg[class != k]$term); p <- rx(w)
    if (!is.null(p)) txt[i] <- stringi::stri_replace_all_regex(txt[i], p, "") }
  txt <- stringi::stri_replace_all_regex(txt, "[ \\t]{2,}", " ")
  txt <- stringi::stri_replace_all_regex(txt, "\\s*;\\s*(;\\s*)+", "; ")
  txt <- stringi::stri_replace_all_regex(txt, "^\\s*;\\s*|\\s*;\\s*$", ""); txt <- trimws(txt)
  out$text <- txt; out
}
