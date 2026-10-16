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
    if (is.finite(n)) as.data.table(head(as.data.frame(arrow::read_parquet(path)), n))
    else as.data.table(arrow::read_parquet(path))
  } else if (ext == "csv") {
    data.table::fread(path, nrows = if (is.finite(n)) n else Inf, encoding = "UTF-8")
  } else stop("unsupported file type: ", ext, " (use csv or parquet)")
}
intake_columns <- function(path) names(intake_read(path, n = 1L))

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

# validate + write config/<name>.yml (dot-prefixed transient fields dropped). Returns the path.
intake_save_config <- function(cfg, name, root = getwd()) {
  validate_project(cfg)
  name <- gsub("[^A-Za-z0-9_.-]", "_", name)
  if (!nzchar(name)) stop("project name is empty")
  dir.create(file.path(root, "config"), showWarnings = FALSE, recursive = TRUE)
  p <- file.path(root, "config", paste0(name, ".yml"))
  yaml::write_yaml(cfg[!grepl("^\\.", names(cfg))], p)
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
