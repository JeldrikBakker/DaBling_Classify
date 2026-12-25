# R/intake.R -- data-intake core for the Project & data tab (task 08 part B). Pure, headless-testable
# functions: read a preview, infer a column mapping, build a project config from an intake mapping,
# save it as config/<name>.yml, profile ANY mapped dataset generically, and make splits respecting a
# provided split column (else the configured train/test files). The GUI (R/mod_project.R) is a thin
# layer over these; a script can call them without the GUI. No side effects at source time.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- reading files (csv or parquet), path or uploaded temp path -------------------------------
intake_read <- function(path, n = Inf) {
  ext <- txt_lower(tools::file_ext(path))
  if (ext %in% c("parquet", "parq", "pq")) {
    if (is.finite(n)) as.data.table(head(as.data.frame(pq_read(path)), n))
    else as.data.table(pq_read(path))
  } else if (ext == "csv") {
    data.table::fread(path, nrows = if (is.finite(n)) n else Inf, encoding = "UTF-8")
  } else stop("unsupported file type: ", ext, " (use csv or parquet)")
}

# a best-effort default mapping from column names (the GUI pre-fills these; the user confirms).
intake_infer_mapping <- function(cols) {
  pick <- function(cands) { hit <- intersect(cands, cols); if (length(hit)) hit[1] else NA_character_ }
  # generic, dataset-neutral guesses only (the user confirms the mapping in the form). Nothing
  # dataset-specific here -- specific column names live in each project's config, not the engine.
  list(
    id_col    = pick(c("id", "doc_id", "record_id", "uid")),
    primary   = pick(c("text", "description", "title", "content", "answer", "activity", "occupation")),
    secondary = pick(c("purpose", "notes", "detail", "body", "summary")),
    name      = pick(c("name", "entity", "title2")),
    label_col = pick(c("label", "code", "class", "target", "category")),
    split_col = pick(c("split", "set", "partition")),
    language_col = pick(c("language", "lang", "locale")))
}

# ---- build a project config (schema-conforming) from an intake mapping ------------------------
# `m` is a flat list of the intake choices; harness sections get sensible defaults (overridable).
intake_build_config <- function(m, root = getwd()) {
  role <- function(x) if (is.null(x) || is.na(x) || !nzchar(x)) NULL else x
  text_roles <- Filter(Negate(is.null), list(primary = role(m$primary), secondary = role(m$secondary),
                                             name = role(m$name)))
  # text variants built from the roles present, in order; a compact default set.
  present <- names(text_roles)
  variants <- list()
  if ("primary" %in% present) variants[["primary"]] <- list("primary")
  if (all(c("primary","secondary") %in% present)) variants[["primary_secondary"]] <- list("primary","secondary")
  full_roles <- present
  variants[["full"]] <- as.list(full_roles)
  default_variant <- if (length(variants) >= 2L) names(variants)[2] else names(variants)[1]

  labelled <- isTRUE(m$labelled)
  target_rule <- if (!labelled) NULL else switch(m$target_kind %||% "as_is",
    as_is    = list(kind = "as_is"),
    truncate = list(kind = "truncate", n_chars = as.integer(m$target_n %||% 2L)),
    map      = list(kind = "map", map_file = m$target_map_file))

  # classification block
  src <- m$classification_source %||% "none"
  classification <- list(source = src)
  if (!is.null(role(m$classification_name)))   classification$name   <- m$classification_name
  if (!is.null(role(m$classification_domain))) classification$domain <- m$classification_domain
  if (src == "from_data") {
    classification$from_data <- list(code_col = m$code_col %||% m$label_col,
      title_variants = m$title_variants %||% list(list(key = "primary", title_col = m$title_col)))
  } else if (src == "file") {
    classification$file <- list(path = m$class_file, code_col = m$code_col %||% "code",
      title_variants = m$title_variants %||% list(list(key = "primary", title_col = "title")))
  } else if (src == "api") {
    classification$api <- list(provider = "klass", id = m$klass_id, version = m$klass_version,
                               language = m$klass_language)
  }
  if (!is.null(role(m$notes_file)))  classification$notes  <- m$notes_file
  if (!is.null(role(m$enrich_file))) classification$enrich <- m$enrich_file

  cfg <- list(
    data = c(list(id_col = m$id_col, label_col = role(m$label_col),
                  split_col = role(m$split_col), language_col = role(m$language_col)),
             list(text_roles = text_roles)),
    labels = list(labelled = labelled, target_rule = target_rule,
                  exclude_codes = as.list(m$exclude_codes %||% character())),
    classification = classification,
    language = list(code = m$language_code %||% "en",
                    stemmer = if (!is.null(role(m$stemmer))) list(snowball = m$stemmer) else list(none = TRUE),
                    stopwords = m$stopwords %||% "en",
                    prompt_language = m$prompt_language %||% (m$language_code %||% "en")),
    text = list(variants = variants, default_variant = default_variant, join = "\n", skip_if_identical = TRUE),
    run = list(seed = as.integer(m$seed %||% 1L), dev_fraction = as.numeric(m$dev_fraction %||% 0.10),
               subsample_target = as.integer(m$subsample_target %||% 10000L), sample_size = 10000L),
    eval = list(valid_divisions = NULL, exclude_divisions = as.list(m$exclude_codes %||% character()),
                topk = list(1L, 5L, 10L)),
    bootstrap = list(B = as.integer(m$bootstrap_B %||% 1000L), seed = 1L),
    calibrate = list(method = "isotonic", n_bins = 10L),
    m1 = list(max_terms = as.integer(m$m1_max_terms %||% 50000L)),
    m0b = list(cost_grid = list(1.0, 3.0, 10.0, 30.0, 100.0),
               vocab = list(ngram_max = 2L, min_df = as.integer(m$m0b_min_df %||% 5L), max_terms = 200000L)),
    llm = list(provider = "ollama", base_url = "http://localhost:11434", model = "qwen3:14b",
               temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE),
    paths = Filter(Negate(is.null), list(train = m$train_path, test = m$test_path, data = role(m$data_path),
                   klass_notes = role(m$notes_file), class_enrich = role(m$enrich_file),
                   # project-scoped full-mode splits + class text so projects never clobber each other
                   splits = if (!is.null(role(m$project_key))) file.path("splits", m$project_key),
                   class_text = if (!is.null(role(m$project_key))) file.path("data/processed", m$project_key, "class_text.parquet"),
                   processed = "data/processed", cache_llm = "cache/llm", runs = "runs")))
  cfg$.root <- root
  cfg
}

CONFIG_APP_HEADER <- "project configuration written by the Classification Workbench"      # marks a file as the app's own (R/projects.R)
# validate + write config/<name>.yml (dot-prefixed transient fields dropped). Returns the path.
intake_save_config <- function(cfg, name, root = getwd()) {
  validate_project(cfg)
  name <- gsub("[^A-Za-z0-9_.-]", "_", name)
  if (!nzchar(name)) stop("project name is empty")
  dir.create(file.path(root, "config"), showWarnings = FALSE, recursive = TRUE)
  p <- file.path(root, "config", paste0(name, ".yml"))
  # written by the dashboard: comments of a hand-written config are not kept (field meanings: config/schema.yml)
  body <- yaml::as.yaml(cfg[!grepl("^\\.", names(cfg))])
  writeLines(c(sprintf("# config/%s.yml -- %s (%s).", name, CONFIG_APP_HEADER, format(Sys.Date())),
               "# Field meanings: config/schema.yml. Runnable without the dashboard (scripts/02_harness.R --config ...).", "", body),
             p, useBytes = TRUE)
  p
}

# ---- generic profiler (task-01 profiler, made dataset-agnostic) -------------------------------
.n_tokens  <- function(x) { x <- trimws(ifelse(is.na(x), "", x)); ifelse(nzchar(x), lengths(strsplit(x, "\\s+")), 0L) }
.is_blank  <- function(x) is.na(x) | trimws(x) == ""
.norm_txt  <- function(x) proj_normalise_text(x)

profile_project <- function(cfg, root = cfg$.root) {
  roles <- Filter(Negate(is.null), setNames(lapply(c("primary","secondary","name"),
             function(r) proj_role_col(cfg, r)), c("primary","secondary","name")))
  sc <- proj_split_col(cfg)
  if (!is.null(sc)) {                                   # one file with a split column
    d <- intake_read(proj_path(root, cfg$paths$data %||% cfg$paths$train)); lvl <- txt_lower(as.character(d[[sc]]))
    tr <- d[lvl != "test"]; te <- d[lvl == "test"]
  } else { tr <- intake_read(proj_path(root, cfg$paths$train)); te <- intake_read(proj_path(root, cfg$paths$test)) }
  P <- list(meta = list(train = cfg$paths$train, test = cfg$paths$test, generated = as.character(Sys.time())),
            rows = list(train = nrow(tr), test = nrow(te)))
  P$columns <- names(tr)
  # labels
  if (proj_labelled(cfg)) {
    lab <- proj_label_col(cfg)
    trd <- proj_target(cfg, tr[[lab]]); ted <- proj_target(cfg, te[[lab]])
    dtr <- as.data.table(table(div = txt_factor(trd)))[txt_order(-N, div)]
    P$labels <- list(label_col = lab, n_raw_train = data.table::uniqueN(tr[[lab]]),
      n_target_train = data.table::uniqueN(trd), n_target_test = data.table::uniqueN(ted),
      top10_share = sum(head(dtr$N, 10)) / sum(dtr$N),
      n_lt50 = sum(dtr$N < 50), n_lt100 = sum(dtr$N < 100),
      same_class_set = setequal(unique(trd), unique(ted)),
      only_in_train = setdiff(unique(trd), unique(ted)), only_in_test = setdiff(unique(ted), unique(trd)))
  }
  # text roles
  P$text <- lapply(roles, function(col) { x <- tr[[col]]; tok <- .n_tokens(x)
    list(column = col, share_blank = mean(.is_blank(x)), share_under3 = mean(tok < 3),
         tok_quantiles = as.numeric(quantile(tok, c(0,.25,.5,.75,.9,.99,1)))) })
  # language field
  lc <- proj_lang_col(cfg)
  if (!is.null(lc) && lc %in% names(tr)) P$language <- as.data.table(table(language = txt_factor(tr[[lc]])))[txt_order(-N, language)]
  # duplicates + cross-split leakage on the PRIMARY text
  pc <- roles$primary
  if (!is.null(pc)) {
    dup <- function(x) { xn <- x[!.is_blank(x)]; list(n_dup = length(xn) - data.table::uniqueN(xn),
                          share_dup = (length(xn) - data.table::uniqueN(xn)) / max(1L, length(x))) }
    trset <- unique(.norm_txt(tr[[pc]][!.is_blank(tr[[pc]])]))
    te_in_tr <- .norm_txt(te[[pc]]) %in% trset & !.is_blank(te[[pc]])
    P$dup <- list(train = dup(tr[[pc]]), test = dup(te[[pc]]),
                  cross_test_in_train = sum(te_in_tr), cross_share = sum(te_in_tr) / max(1L, nrow(te)))
  }
  P
}

# a compact markdown summary of a profile_project() result.
write_project_profile_md <- function(P, path) {
  pc <- function(x) sprintf("%.2f%%", 100 * x); f <- function(x) formatC(x, format="d", big.mark=" ")
  L <- c("# Data profile", "",
    sprintf("_Generated %s. Rows: train **%s**, test **%s**. Columns: %s._", P$meta$generated,
            f(P$rows$train), f(P$rows$test), paste(P$columns, collapse=", ")), "")
  if (!is.null(P$labels)) { lb <- P$labels
    L <- c(L, "## Label", sprintf("- `%s`: %d distinct raw codes -> %d target labels (train), %d (test)",
             lb$label_col, lb$n_raw_train, lb$n_target_train, lb$n_target_test),
      sprintf("- 10 largest classes: **%s** of train; classes <50: **%d**, <100: **%d**", pc(lb$top10_share), lb$n_lt50, lb$n_lt100),
      sprintf("- train/test share the same class set: **%s**", lb$same_class_set), "") }
  L <- c(L, "## Text fields (train)")
  for (nm in names(P$text)) { tf <- P$text[[nm]]
    L <- c(L, sprintf("- **%s** (`%s`): blank %s, <3 tokens %s; token q(0/25/50/75/90/99/max): %s",
        nm, tf$column, pc(tf$share_blank), pc(tf$share_under3), paste(round(tf$tok_quantiles), collapse="/"))) }
  if (!is.null(P$dup)) L <- c(L, "", "## Duplicates / leakage (primary text)",
    sprintf("- train dup records: %s (%s); test: %s (%s)", f(P$dup$train$n_dup), pc(P$dup$train$share_dup),
            f(P$dup$test$n_dup), pc(P$dup$test$share_dup)),
    sprintf("- **cross-split:** %s test rows share a normalised primary text with train (%s of test)",
            f(P$dup$cross_test_in_train), pc(P$dup$cross_share)))
  writeLines(L, path); invisible(path)
}

# ---- make splits for a project: split column if configured, else the two files ----------------
# Returns the make_splits()/make_eval_subsample() result. When data.split_col is set, the single file
# (paths.data, or paths.train) is partitioned by that column into train/test (and dev if present),
# written to temp train/test parquets that make_splits() then consumes -- so the split column is
# RESPECTED and the rest of the pipeline is unchanged.
make_project_splits <- function(cfg, root = cfg$.root, out_dir = file.path(root, "splits")) {
  sc <- proj_split_col(cfg)
  if (is.null(sc)) {
    sp <- make_splits(cfg, out_dir = out_dir)
  } else {
    data_p <- proj_path(root, cfg$paths$data %||% cfg$paths$train)
    d <- intake_read(data_p); stopifnot(sc %in% names(d))
    lvl <- txt_lower(as.character(d[[sc]]))
    tmp <- file.path(tempdir(), paste0("proj_", as.integer(runif(1,1,1e7)))); dir.create(tmp, showWarnings=FALSE)
    tr_p <- file.path(tmp, "train.parquet"); te_p <- file.path(tmp, "test.parquet")
    arrow::write_parquet(d[lvl != "test"], tr_p)   # train+dev material; dev carved by make_splits
    arrow::write_parquet(d[lvl == "test"], te_p)
    cfg2 <- cfg; cfg2$data$split_col <- NULL         # from here, two-file path
    sp <- make_splits(cfg2, train_path = tr_p, test_path = te_p, out_dir = out_dir)
  }
  excl <- proj_exclude(cfg)
  valid <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), excl)
  sub <- make_eval_subsample(cfg, sp$test[div2 %in% valid], out_dir = out_dir)
  list(splits = sp, subsample = sub, valid = valid, out_dir = out_dir)
}

# =================================================================================================================
# task 10 part A -- screen 1 "Data": files with roles, one column mapping for all files, composed-text preview,
# labelled share. Pure functions over a project config (cfg); the GUI (R/mod_data.R) is a thin layer over them.
# Everything goes through the out-of-core source layer (R/sources.R): previews and counts run in DuckDB / the DB.
# =================================================================================================================

# the project's sources: cfg$files, or (older configs) derived from paths.train / paths.test
intake_files <- function(cfg) {
  if (length(cfg$files)) return(cfg$files)
  out <- list()
  for (r in c("train", "test")) if (!is.null(cfg$paths[[r]])) out[[length(out) + 1L]] <- list(path = cfg$paths[[r]], role = r)
  if (!is.null(cfg$paths$data)) out[[length(out) + 1L]] <- list(path = cfg$paths$data, role = "to_split")
  out
}
.intake_label <- function(f) if (identical(f$kind, "sql")) (f$sql$table %||% "query") else basename(f$path %||% "")

# keep paths.train / paths.test (what the harness reads) in step with the file roles
.intake_sync_paths <- function(cfg) {
  fl <- cfg$files; roles <- vapply(fl, function(f) f$role %||% "", character(1))
  for (r in c("train", "test")) { i <- which(roles == r)
    if (length(i) == 1L && !identical(fl[[i]]$kind, "sql")) cfg$paths[[r]] <- fl[[i]]$path
    else if (!length(i)) cfg$paths[[r]] <- NULL }
  ts <- which(roles == "to_split"); if (length(ts) == 1L) cfg$paths$data <- fl[[ts]]$path
  cfg
}

# provenance of one source (sha256, rows, modified) + kind/options as detected
intake_describe <- function(spec, root) {
  spec$kind <- spec$kind %||% src_kind_from_path(spec$path)
  h <- src_open(spec, root); on.exit(src_close(h))
  info <- src_file_info(spec, root, h)
  spec$sha256 <- info$sha256; spec$rows <- info$rows; spec$added <- spec$added %||% format(Sys.Date())
  if (!is.null(h$options)) spec$options <- h$options[c("delim", "header", "encoding")]
  spec
}
intake_add_file <- function(cfg, spec, root = cfg$.root) {
  if (!spec$role %in% SRC_ROLES) stop("unknown file role: ", spec$role, call. = FALSE)
  cfg$files <- c(intake_files(cfg), list(intake_describe(spec, root))); .intake_sync_paths(cfg)
}
intake_remove_file <- function(cfg, i) { fl <- intake_files(cfg); cfg$files <- fl[-i]; if (!length(cfg$files)) cfg$files <- NULL; .intake_sync_paths(cfg) }
intake_replace_file <- function(cfg, i, spec, root = cfg$.root) {
  fl <- intake_files(cfg); spec$role <- spec$role %||% fl[[i]]$role
  for (k in c("period", "code_version")) spec[[k]] <- spec[[k]] %||% fl[[i]][[k]]
  fl[[i]] <- intake_describe(spec, root); cfg$files <- fl; .intake_sync_paths(cfg)
}
intake_set_role <- function(cfg, i, role) { fl <- intake_files(cfg); fl[[i]]$role <- role; cfg$files <- fl; .intake_sync_paths(cfg) }

# ---- column roles ------------------------------------------------------------------------------------------------
INTAKE_COL_ROLES <- c("id", "text_primary", "text_secondary", "text_more", "name", "label", "covariate", "time", "language", "split", "ignore")

# one row per column of the first file: column, sample, role, and the role details (covariate type/availability)
intake_column_roles <- function(cfg, root = cfg$.root, columns = NULL, sample = NULL) {
  if (is.null(columns)) { fl <- intake_files(cfg)
    pv <- src_with(fl[[1]], function(h) src_preview(h, 1L), root); columns <- names(pv)
    sample <- vapply(columns, function(c) { v <- as.character(pv[[c]][1]); if (is.na(v)) "" else v }, character(1)) }
  d <- cfg$data; tr <- d$text_roles %||% list()
  role <- setNames(rep("ignore", length(columns)), columns)
  set <- function(cols, r) for (c in cols) if (!is.null(c) && c %in% columns) role[[c]] <<- r
  set(d$id_col, "id"); set(tr$primary, "text_primary"); set(tr$secondary, "text_secondary"); set(unlist(tr$aux), "text_more")
  set(tr$name, "name"); set(d$label_col, "label"); set(unlist(cfg$labels$multi$columns), "label")
  set(vapply(d$covariates %||% list(), function(v) v$col, character(1)), "covariate")
  set(d$time_col, "time"); set(d$language_col, "language"); set(d$split_col, "split")
  cv <- d$covariates %||% list(); cvn <- vapply(cv, function(v) v$col, character(1))
  data.table::data.table(column = columns, sample = sample %||% rep("", length(columns)), role = unname(role),
    cov_type = vapply(columns, function(c) { i <- match(c, cvn); if (is.na(i)) NA_character_ else cv[[i]]$type }, character(1)),
    cov_available = vapply(columns, function(c) { i <- match(c, cvn); if (is.na(i)) NA else isTRUE(cv[[i]]$available_at_coding) }, logical(1)))
}

# write a roles table back into the config (only these keys change; everything else is kept)
intake_apply_roles <- function(cfg, roles) {
  one <- function(r) { x <- roles$column[roles$role == r]; if (length(x) > 1L) stop(sprintf("only one column can be '%s' (got %s)", r, paste(x, collapse = ", ")), call. = FALSE)
    if (length(x)) x else NULL }
  if (is.null(one("text_primary"))) stop("one column must be 'text (primary)'", call. = FALSE)
  id <- one("id"); cfg$data$id_col <- id; cfg$data$id_generated <- if (is.null(id)) TRUE else NULL
  tr <- list(primary = one("text_primary"), secondary = one("text_secondary"), name = one("name"))
  aux <- roles$column[roles$role == "text_more"]; if (length(aux)) tr$aux <- as.list(aux)
  cfg$data$text_roles <- Filter(Negate(is.null), tr)
  labs <- roles$column[roles$role == "label"]
  if (length(labs) > 1L) { cfg$labels$kind <- "multi"; cfg$labels$multi <- list(columns = as.list(labs)) }
  cfg$data$label_col <- if (length(labs)) labs[1] else NULL
  cfg$labels$labelled <- length(labs) > 0L
  cv <- roles[role == "covariate"]
  cfg$data$covariates <- lapply(seq_len(nrow(cv)), function(i) list(col = cv$column[i], type = cv$cov_type[i] %||% "categorical",
                                                                    available_at_coding = isTRUE(cv$cov_available[i])))
  cfg$data$time_col <- one("time"); cfg$data$language_col <- one("language"); cfg$data$split_col <- one("split")
  cfg
}

# the columns every file must have under the one mapping; missing ones reported per file
intake_check_columns <- function(cfg, root = cfg$.root) {
  d <- cfg$data; need <- unique(unlist(c(d$id_col, d$text_roles, d$label_col, d$time_col, d$language_col, d$split_col,
                                         lapply(d$covariates %||% list(), function(v) v$col))))
  rbindlist(lapply(intake_files(cfg), function(f) {
    cols <- src_with(f, src_columns, root); miss <- setdiff(if (identical(f$role, "unlabelled")) setdiff(need, d$label_col) else need, cols)   # an unlabelled file has no label column (task 15 part A)
    data.table(file = .intake_label(f), role = f$role, missing = paste(miss, collapse = ", "), ok = !length(miss)) }))
}

# ten records of the first file with the composed document text, exactly as the models will see it
intake_doc_preview <- function(cfg, root = cfg$.root, n = 10L, variant = cfg$text$default_variant) {
  tr <- cfg$data$text_roles; cols <- unique(unlist(tr))
  pv <- src_with(intake_files(cfg)[[1]], function(h) src_preview(h, n, cols), root)
  vals <- lapply(tr, function(c) as.character(pv[[c]]))
  data.table(text = proj_doc_text(cfg, vals, variant))
}

# which records carry a label: count and share per file
intake_labelled <- function(cfg, root = cfg$.root) {
  lc <- cfg$data$label_col
  rbindlist(lapply(intake_files(cfg), function(f) src_with(f, function(h) {
    n <- src_count(h); k <- if (is.null(lc) || !lc %in% src_columns(h)) 0 else src_labelled_count(h, lc)
    data.table(file = .intake_label(f), role = f$role, records = n, labelled = k, share = if (n > 0) k / n else NA_real_) }, root)))
}
