# R/project.R -- the PROJECT ABSTRACTION (task 08). A project is one text-to-code problem expressed
# entirely as configuration (see config/schema.yml). validate_project() checks a loaded config against
# the schema; the proj_*() accessors are the single place the engine reads a project's column names and
# rules, so no dataset-specific column name or rule is hard-wired anywhere else. The engine's internal
# canonical columns stay `orgnr` (id) and `div2` (derived eval label); a project maps its own columns
# onto them via data.id_col and labels.target_rule. No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- validation -------------------------------------------------------------------------------
# Returns the (unchanged) cfg invisibly when valid; otherwise stops with every problem found. Kept
# permissive about the harness sections that already have method-level defaults; strict about the
# genericity-critical sections (data, labels, classification, language, text) the engine now reads.
validate_project <- function(cfg) {
  errs <- character()
  need <- function(cond, msg) if (!isTRUE(cond)) errs <<- c(errs, msg)
  has  <- function(x) !is.null(x) && length(x) > 0L && !all(is.na(x))

  # data
  d <- cfg$data
  need(!is.null(d), "data: section missing")
  if (!is.null(d)) {
    need(has(d$id_col) || isTRUE(d$id_generated), "data.id_col: required (unique record id column), or data.id_generated: true")
    need(is.list(d$text_roles) && has(d$text_roles$primary),
         "data.text_roles.primary: required (main text column)")
  }
  # labels
  lb <- cfg$labels
  need(!is.null(lb), "labels: section missing")
  if (!is.null(lb)) {
    need(is.logical(lb$labelled %||% NA) && !is.na(lb$labelled %||% NA), "labels.labelled: required (true/false)")
    if (isTRUE(lb$labelled)) {
      need(has(cfg$data$label_col), "data.label_col: required when labels.labelled is true")
      tr <- lb$target_rule
      need(!is.null(tr) && has(tr$kind), "labels.target_rule.kind: required (as_is | truncate | map)")
      if (!is.null(tr) && identical(tr$kind, "truncate")) need(has(tr$n_chars), "labels.target_rule.n_chars: required for truncate")
      if (!is.null(tr) && identical(tr$kind, "map"))      need(has(tr$map_file), "labels.target_rule.map_file: required for map")
      if (!is.null(tr)) need(tr$kind %in% c("as_is", "truncate", "map"),
                             sprintf("labels.target_rule.kind '%s' invalid (as_is | truncate | map)", tr$kind %||% "NA"))
    }
  }
  # classification
  cl <- cfg$classification
  need(!is.null(cl) && has(cl$source), "classification.source: required (from_data | file | api | none)")
  if (!is.null(cl) && has(cl$source)) {
    need(cl$source %in% c("from_data", "file", "api", "none"),
         sprintf("classification.source '%s' invalid", cl$source))
    if (identical(cl$source, "from_data")) {
      need(has(cl$from_data$code_col), "classification.from_data.code_col: required")
      need(length(cl$from_data$title_variants) > 0L, "classification.from_data.title_variants: required (>=1)")
    }
    if (identical(cl$source, "file")) need(has(cl$file$path), "classification.file.path: required")
    if (identical(cl$source, "api"))  need(identical(cl$api$provider, "klass"), "classification.api.provider: only 'klass' supported")
    # task 10 part C: level names, stored API snapshot, extra description sources (optional)
    if (!is.null(cl$level_names)) need(all(vapply(cl$level_names, is.character, logical(1))), "classification.level_names: a list of names, one per level")
    if (!is.null(cl$api$snapshot)) need(is.character(cl$api$snapshot) && has(cl$api$sha256 %||% "x"), "classification.api.snapshot: a file path")
    for (i in seq_along(cl$descriptions)) { d <- cl$descriptions[[i]]; w <- sprintf("classification.descriptions[%d]", i)
      need(has(d$path), sprintf("%s.path: required", w))
      need(has(d$kind) && d$kind %in% c("notes", "keywords", "document"), sprintf("%s.kind: notes | keywords | document", w))
      need(has(d$sha256), sprintf("%s.sha256: required (recorded when the source is added)", w)) }
  }
  # language
  lg <- cfg$language
  need(!is.null(lg) && has(lg$code), "language.code: required (ISO code)")
  # YAML trap: an unquoted language code such as `no` parses as boolean false. Codes must be strings.
  need(is.null(lg$code) || is.character(lg$code),
       "language.code must be a quoted string (unquoted `no` is YAML boolean false -> write \"no\")")
  if (!is.null(lg)) {
    need(!is.null(lg$stemmer) && (has(lg$stemmer$snowball) || isTRUE(lg$stemmer$none)),
         "language.stemmer: required ({snowball: <name>} or {none: true})")
    need(has(lg$stopwords), "language.stopwords: required (stopwords language code, e.g. no/en)")
    # YAML trap: an unquoted `no` parses as boolean false. Stopwords/stemmer codes must be strings.
    need(is.null(lg$stopwords) || is.character(lg$stopwords),
         "language.stopwords must be a quoted string (unquoted `no` is YAML boolean false -> write \"no\")")
    if (!is.null(lg$stopwords_by_variant))
      need(all(vapply(lg$stopwords_by_variant, is.character, logical(1))),
           "language.stopwords_by_variant values must be quoted strings (quote `no`)")
  }
  # text
  tx <- cfg$text
  need(!is.null(tx) && is.list(tx$variants) && length(tx$variants) > 0L, "text.variants: required (>=1 variant)")
  need(!is.null(tx) && has(tx$default_variant), "text.default_variant: required")
  if (!is.null(tx) && has(tx$default_variant))
    need(tx$default_variant %in% names(tx$variants),
         sprintf("text.default_variant '%s' not among text.variants", tx$default_variant))
  # harness essentials
  need(has(cfg$run$seed), "run.seed: required")
  need(has(cfg$run$dev_fraction), "run.dev_fraction: required")
  need(has(cfg$run$subsample_target), "run.subsample_target: required")
  need(length(cfg$eval$topk) > 0L, "eval.topk: required")
  # data source: either a split column, or train+test paths
  if (is.null(cfg$data$split_col) || !has(cfg$data$split_col))
    need(has(cfg$paths$train) && has(cfg$paths$test),
         "paths.train + paths.test: required unless data.split_col is set")

  # task 10 part A: files (roles, provenance), column roles, label kind. All optional and additive: a config
  # without them behaves exactly as before.
  fl <- cfg$files
  if (!is.null(fl)) {
    need(is.list(fl) && length(fl) > 0L, "files: must be a list of sources when given")
    for (i in seq_along(fl)) { f <- fl[[i]]; w <- sprintf("files[%d]", i)
      need(has(f$role) && f$role %in% SRC_ROLES, sprintf("%s.role: one of %s", w, paste(SRC_ROLES, collapse = ", ")))
      k <- f$kind %||% tryCatch(src_kind_from_path(f$path), error = function(e) NA_character_)
      need(!is.na(k) && k %in% SRC_KINDS, sprintf("%s.kind: one of %s", w, paste(SRC_KINDS, collapse = ", ")))
      if (identical(k, "sql")) need(has(f$sql$table) || has(f$sql$query), sprintf("%s.sql: a table or a query is required", w))
      else need(has(f$path), sprintf("%s.path: required", w))
      if (identical(f$role, "reference")) {
        need(has(f$period), sprintf("%s.period: required for a reference file (e.g. 2019-2024)", w))
        need(has(f$code_version), sprintf("%s.code_version: required for a reference file (classification version of its codes)", w))
      }
    }
    roles <- vapply(fl, function(f) f$role %||% "", character(1))
    for (r in c("train", "test")) need(sum(roles == r) <= 1L, sprintf("files: at most one '%s' file (the engine reads one per role)", r))
    # the engine still reads paths.train / paths.test: they must name the same files as the roles
    for (r in c("train", "test")) if (sum(roles == r) == 1L && !is.null(cfg$paths[[r]]))
      need(identical(fl[[which(roles == r)]]$path, cfg$paths[[r]]), sprintf("files: the '%s' file must equal paths.%s", r, r))
  }
  cv <- cfg$data$covariates
  if (!is.null(cv) && length(cv)) for (i in seq_along(cv)) { v <- cv[[i]]; w <- sprintf("data.covariates[%d]", i)
    need(has(v$col), sprintf("%s.col: required", w))
    need(has(v$type) && v$type %in% c("numeric", "categorical", "date"), sprintf("%s.type: numeric | categorical | date", w))
    need(is.logical(v$available_at_coding) && length(v$available_at_coding) == 1L && !is.na(v$available_at_coding),
         sprintf("%s.available_at_coding: true or false (false = never used as a feature)", w)) }
  if (isTRUE(cfg$data$id_generated)) need(!has(cfg$data$id_col), "data.id_generated: true means there is no id column; drop data.id_col")
  lk <- cfg$labels$kind %||% "single"
  need(lk %in% c("single", "multi", "hierarchical"), "labels.kind: single | multi | hierarchical")
  if (identical(lk, "multi")) need(has(cfg$labels$multi$separator) || length(cfg$labels$multi$columns) > 1L,
                                   "labels.multi: a separator or two or more label columns")
  if (identical(lk, "hierarchical")) need(length(cfg$labels$levels) > 0L, "labels.levels: required for hierarchical labels (a column or a derivation rule per level)")

  # task 10 part D: evaluation rules, information policy, setup lock
  pol <- cfg$policy$information
  if (!is.null(pol)) {
    need(pol %in% c("research", "production"), "policy.information: research | production")
    # v2 rule 6: under the research policy no identifying field enters the model input
    dv <- as.character(unlist(cfg$text$variants[[cfg$text$default_variant %||% ""]]))
    if (identical(pol, "research")) need(!"name" %in% dv, "policy.information research: the default text variant may not use the name / identifier role (production only)")
  }
  if (!is.null(cfg$eval$levels_used)) need(cfg$eval$levels_used %in% c("target_only", "target_and_below", "all"), "eval.levels_used: target_only | target_and_below | all")
  if (!is.null(cfg$reference_use)) need(all(vapply(cfg$reference_use, function(x) is.logical(x) && length(x) == 1L, logical(1))), "reference_use: true/false per use (lookup, example_pool, extra_train)")
  if (isTRUE(cfg$setup$locked)) need(has(cfg$setup$splits_version) && has(cfg$setup$test_sha256), "setup.locked: needs setup.splits_version and setup.test_sha256")

  # optional display name
  if (!is.null(cfg$project$name))
    need(is.character(cfg$project$name) && length(cfg$project$name) == 1L && nzchar(trimws(cfg$project$name)),
         "project.name: must be a non-empty text when given")

  # external-LLM policy: external_allowed is a single true/false (default false); true requires a non-empty reason
  l <- cfg$llm
  if (!is.null(l) && !is.null(l$external_allowed)) {
    ok_flag <- is.logical(l$external_allowed) && length(l$external_allowed) == 1L && !is.na(l$external_allowed)
    need(ok_flag, "llm.external_allowed: must be true or false (default false)")
    if (ok_flag && isTRUE(l$external_allowed))
      need(is.character(l$external_reason) && length(l$external_reason) == 1L && nzchar(trimws(l$external_reason)),
           "llm.external_reason: required (non-empty text) when llm.external_allowed is true")
  }

  if (length(errs)) stop("invalid project config:\n  - ", paste(errs, collapse = "\n  - "), call. = FALSE)
  invisible(cfg)
}

# May this project's texts be sent to an EXTERNAL LLM provider (anything but a local Ollama)? Default FALSE.
# The task-09 provider layer calls this before every external request; validate_project() guarantees a reason.
proj_external_allowed <- function(cfg) isTRUE(cfg$llm$external_allowed)

# ---- accessors (the ONLY place the engine reads a project's columns / rules) -------------------
proj_id_col     <- function(cfg) cfg$data$id_col
proj_label_col  <- function(cfg) cfg$data$label_col
proj_role_col   <- function(cfg, role) cfg$data$text_roles[[role]]      # NULL if the project has no such role
proj_labelled   <- function(cfg) isTRUE(cfg$labels$labelled)
proj_split_col  <- function(cfg) { s <- cfg$data$split_col; if (is.null(s) || !nzchar(s)) NULL else s }
proj_lang_col   <- function(cfg) { s <- cfg$data$language_col; if (is.null(s) || !nzchar(s)) NULL else s }
proj_exclude    <- function(cfg) cfg$eval$exclude_divisions %||% cfg$labels$exclude_codes %||% character()
# a code (or its target-level class) that the project excludes ("00" Uoppgitt in Norway): not a class -- no concept
# vector, no suggestion, no search hit (task 13 part 0; was .non_class in label_store.R)
proj_non_class  <- function(cfg, code) { ex <- as.character(unlist(proj_exclude(cfg))); code %in% ex | proj_target(cfg, code) %in% ex }
proj_prompt_language <- function(cfg) cfg$language$prompt_language %||% cfg$language$code
proj_classification_source <- function(cfg) cfg$classification$source %||% "from_data"
# human name of the classification and the domain of the units it classifies -- injected into the
# generic class-enrichment prompt (class_enrich_v0.2) so nothing dataset-specific lives in the prompt.
proj_classification_name   <- function(cfg) cfg$classification$name %||% "an official classification"
proj_classification_domain <- function(cfg) cfg$classification$domain %||% "units"

# derive the evaluation label (div2) from a raw code vector, per labels.target_rule.
proj_target <- function(cfg, code, root = cfg$.root) {
  tr <- cfg$labels$target_rule %||% list(kind = "as_is")
  switch(tr$kind %||% "as_is",
    as_is    = as.character(code),
    truncate = substr(as.character(code), 1L, as.integer(tr$n_chars)),
    map = {
      mp <- .proj_read_table(file.path(root, tr$map_file))
      setNames(as.character(mp$to), as.character(mp$from))[as.character(code)]
    },
    stop("unknown labels.target_rule.kind: ", tr$kind))
}

# stemmer name for the stemmed cosine variant (NULL disables stemming).
proj_stemmer <- function(cfg) { st <- cfg$language$stemmer
  if (is.null(st) || isTRUE(st$none)) NULL else st$snowball }
# stopwords language for a class-text variant key (falls back to the default).
proj_stopwords <- function(cfg, variant_key = NULL) {
  by <- cfg$language$stopwords_by_variant
  if (!is.null(variant_key) && !is.null(by) && !is.null(by[[variant_key]])) by[[variant_key]] else cfg$language$stopwords
}

# ordered list of class-text variants ({key, title_col}) for from_data / file sources.
proj_class_variants <- function(cfg) {
  src <- proj_classification_source(cfg)
  tv <- if (src == "file") cfg$classification$file$title_variants else cfg$classification$from_data$title_variants
  lapply(tv, function(v) list(key = v$key, title_col = v$title_col))
}
proj_class_variant_keys <- function(cfg) vapply(proj_class_variants(cfg), function(v) v$key, character(1))
proj_default_variant_key <- function(cfg) proj_class_variant_keys(cfg)[1]
# the project's default DOCUMENT text variant (text.default_variant, else its first variant): never a dataset-specific
# literal in the engine or on the command line (v2 rule 1)
proj_default_text_variant <- function(cfg) {
  v <- cfg$text$default_variant %||% names(cfg$text$variants)[1]
  if (is.null(v) || !nzchar(v)) stop("CONFIG: the project defines no text variant (text.variants / text.default_variant)", call. = FALSE)
  v
}

# ---- document-text rule (D-B6 generalised) ----------------------------------------------------
# roles: ordered character vector of role names (from text.variants[[variant]]); values: a named list
# role -> character vector. The first role is taken as-is; the second is appended only when non-empty
# AND (skip_if_identical) not equal to the first (case-insensitive) -- this is the D-B6 rule; any
# further roles are appended when non-empty. Vectorised over the columns.
proj_doc_text <- function(cfg, values, variant = cfg$text$default_variant) {
  roles <- cfg$text$variants[[variant]]
  if (is.null(roles)) stop("unknown text variant: ", variant)
  roles <- as.character(unlist(roles))                    # yaml may give a list; want a char vector
  join <- cfg$text$join %||% "\n"
  skip <- cfg$text$skip_if_identical %||% TRUE
  tv <- function(r) { v <- values[[r]]; if (is.null(v)) "" else ifelse(is.na(v), "", trimws(v)) }
  out <- tv(roles[1])
  if (length(roles) >= 2L) {
    v2 <- tv(roles[2]); keep <- nzchar(v2) & (if (skip) txt_lower(v2, proj_text_locale(cfg)) != txt_lower(out, proj_text_locale(cfg)) else TRUE)
    out <- ifelse(keep, paste0(out, join, v2), out)
  }
  for (r in roles[-(seq_len(min(2L, length(roles))))]) {
    v <- tv(r); out <- ifelse(nzchar(v), paste0(out, join, v), out)
  }
  out
}

# text-normalisation for the seen/unseen flag (D-B1): lower-case, collapse whitespace, strip trailing
# punctuation. Applied to the primary role. (Kept dataset-neutral; was normalise_activity.)
# Text key for exact-duplicate / "seen in train" matching. Locale-independent (stringi, explicit
# locale; D-C3): NFC -> lower-case -> every Unicode white-space (incl. U+00A0, U+202F, U+3000) to one
# plain space -> trim -> strip trailing punctuation/symbols/space. `locale` is the project's language
# code (cfg$language$code); TXT_DEFAULT_LOCALE when none is given.
proj_normalise_text <- function(x, locale = TXT_DEFAULT_LOCALE) {
  x <- as.character(x); x[is.na(x)] <- ""
  x <- stringi::stri_trans_nfc(x)
  x <- stringi::stri_trans_tolower(x, locale = locale)
  x <- stringi::stri_trans_nfc(x)
  x <- stringi::stri_replace_all_regex(x, "[\\p{White_Space}\\p{Z}]+", " ")
  x <- stringi::stri_trim_both(x)
  stringi::stri_replace_last_regex(x, "[\\p{P}\\p{S}\\p{White_Space}\\p{Z}]+$", "")
}
proj_text_locale <- function(cfg) {
  l <- cfg$language$code
  if (is.null(l) || !nzchar(l)) TXT_DEFAULT_LOCALE else as.character(l)
}

# resolve a project path: absolute paths are used as-is; relative paths are taken from the project
# root (the engine convention). Relative paths behave exactly as before (file.path(root, p)).
proj_path <- function(root, p) if (grepl("^([A-Za-z]:[\\\\/]|[\\\\/])", p)) p else file.path(root, p)

# The one way the workbench reads a parquet file (task 17 part B). arrow maps a file into memory by default; on Windows a
# mapped file cannot be overwritten, replaced or deleted while anything read from it is alive ("Windows error 1224"), and
# the app reads and rewrites the same files in one session (batches, layers, splits). The values are the same either way.
pq_read <- function(path, ...) arrow::read_parquet(path, ..., mmap = FALSE)

# a path inside the project as shown and stored: relative to the root, with forward slashes; a path outside it unchanged.
# Never a regular expression built from the root: a Windows root holds backslashes (task 17 part A). On Windows the root
# and the path may differ in slashes and in case.
proj_rel <- function(root, p, win = identical(.Platform$OS.type, "windows")) {
  sl <- function(x) if (win) gsub("\\", "/", x, fixed = TRUE) else x
  ci <- function(x) if (win) tolower(x) else x
  g <- sl(p); hit <- rep(FALSE, length(p)); out <- p
  for (r in unique(c(sl(root), sl(normalizePath(root, mustWork = FALSE))))) { r <- paste0(sub("/+$", "", r), "/")
    k <- !hit & startsWith(ci(g), ci(r)); out[k] <- substring(g[k], nchar(r) + 1L); hit <- hit | k }
  out
}

.proj_read_table <- function(path) {
  if (!file.exists(path)) stop("project file not found: ", path)
  if (grepl("\\.parquet$", path, ignore.case = TRUE)) as.data.frame(pq_read(path))
  else utils::read.csv(path, stringsAsFactors = FALSE)
}
