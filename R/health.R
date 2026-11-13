# R/health.R -- the data health check of screen 1 (task 10 part D). Runs as a background job (v2 rule 7) and writes
# data/processed/<project>/health/health.json: the measurements plus a FLAG LIST (green / amber / red / grey) whose
# texts are i18n keys with parameters, each with its consequence and, where Setup can act, the fix it proposes.
# It reads the unit tables (task 10 part B; built first when missing or stale), the label counts and the skeleton
# (part C), all out of core except the unit tables themselves. The status card's "open flags" (red + amber) reads
# this file when it was computed for the current data (same unit manifest). Thresholds: cfg$health, defaults below.
# Nothing here changes the splits or a run. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

HEALTH_DEFAULTS <- list(overlap_red = 0.10, rare_n = c(50L, 100L), blank_amber = 0.01, short_tokens = 3L,
                        language_amber = 0.05, language_sample = 1000L, covariate_missing_amber = 0.20)
# languages textcat confuses with the setting on short texts (a detected top language from this list is "uncertain")
HEALTH_CONFUSABLE <- list(nb = c("danish", "swedish"), nn = c("danish", "swedish"), no = c("danish", "swedish"),
                          da = c("norwegian", "swedish"), sv = c("norwegian", "danish"), nl = c("afrikaans", "frisian"))
# ISO code -> textcat profile names that count as a match (a generic map, not a dataset)
HEALTH_TEXTCAT <- list(nb = c("norwegian"), nn = c("norwegian"), no = c("norwegian"), en = c("english"), nl = c("dutch"),
                       de = c("german"), fr = c("french"), sv = c("swedish"), da = c("danish"), fi = c("finnish"),
                       es = c("spanish"), it = c("italian"), pt = c("portuguese"), pl = c("polish"))

health_dir <- function(cfg, root = cfg$.root) file.path(dirname(units_project_dir(cfg, root)), "health")

# the unit tables of the project's files: stored ones when they fit the current files and mapping, else built
.health_units <- function(cfg, root, progress) {
  man <- units_manifest(cfg, root)
  fresh <- !is.null(man) && identical(man$mapping_sha256, .units_mapping_hash(cfg)) &&
    all(vapply(c("train", "test"), function(r) is.null(cfg$paths[[r]]) || identical(man$sets[[r]]$file_sha256,
        digest::digest(file = proj_path(root, cfg$paths[[r]]), algo = "sha256")), logical(1)))
  if (!fresh) { progress("unit tables"); man <- units_write_project(cfg, root, progress) }
  d <- units_project_dir(cfg, root)
  out <- lapply(setNames(names(man$sets), names(man$sets)), function(r) list(
    units = as.data.table(arrow::read_parquet(file.path(d, sprintf("units_%s.parquet", r)))),
    labels = as.data.table(arrow::read_parquet(file.path(d, sprintf("labels_%s.parquet", r))))))
  list(sets = out, manifest = man)
}

.wq <- function(x, w, p) { o <- order(x); x <- x[o]; cw <- cumsum(w[o]) / sum(w); vapply(p, function(q) x[which(cw >= q)[1]], numeric(1)) }

health_run <- function(cfg, root = cfg$.root, progress = function(msg, f = NULL) invisible()) {
  H <- utils::modifyList(HEALTH_DEFAULTS, cfg$health %||% list())
  U <- .health_units(cfg, root, function(m) progress(m)); tr <- U$sets$train; te <- U$sets$test
  flags <- list(); add <- function(id, level, key, params = list(), fix = NULL)
    flags[[length(flags) + 1L]] <<- list(id = id, level = level, key = key, params = params, fix = fix)
  M <- list()

  # ---- counts, empty and short texts, length distribution (train file) ----
  progress("texts", 0.2)
  u <- tr$units; tok <- lengths(strsplit(trimws(ifelse(u$blank, "", u$primary)), "\\s+")) * !u$blank
  blank_n <- sum(u$n[u$blank]); rec <- sum(u$n); short <- sum(u$n[!u$blank & tok < H$short_tokens])
  M$texts <- list(records = rec, units = nrow(u), unique_texts = uniqueN(u$text_key[!u$blank]), blank = blank_n,
                  short_share = short / max(1, rec - blank_n), tokens_q = .wq(tok[!u$blank], u$n[!u$blank], c(.1, .25, .5, .75, .9, .99)))
  add("empty", if (blank_n / rec > H$blank_amber) "amber" else "green", "health.empty",
      list(blank_n, sprintf("%.0f%%", 100 * M$texts$short_share), H$short_tokens))

  # ---- duplicates and the frequency view ----
  fr <- units_frequency(cfg, list(units = tr$units, labels = tr$labels))
  dup_share <- 1 - M$texts$unique_texts / max(1, rec - blank_n)
  M$duplicates <- list(share = dup_share, top_text = fr$example[1], top_weight = fr$weight[1])
  add("duplicates", if (dup_share > 0) "amber" else "green", "health.duplicates",
      list(sprintf("%.0f%%", 100 * dup_share), fr$example[1] %||% "", fr$weight[1] %||% 0L, M$texts$unique_texts), fix = "dedup")

  # ---- overlap between sets ----
  progress("overlap", 0.4)
  if (!is.null(te)) {
    tc <- units_train_count(te$units, tr$units); seen <- sum(te$units$n[tc > 0]); tot <- sum(te$units$n)
    M$overlap <- list(test_records_seen = seen, test_records = tot, share = seen / tot,
                      train_count_q = .wq(tc, te$units$n, c(.5, .9, .99)))
    add("overlap", if (seen / tot >= H$overlap_red) "red" else if (seen > 0) "amber" else "green", "health.overlap",
        list(sprintf("%.0f%%", 100 * seen / tot), seen), fix = if (seen > 0) "groupwise" else NULL)
  }
  ref <- Filter(function(f) identical(f$role, "reference"), intake_files(cfg))
  if (length(ref) && !is.null(te)) {
    rr <- tryCatch(units_build(cfg, proj_read_records(cfg, proj_path(root, ref[[1]]$path))), error = function(e) NULL)
    if (!is.null(rr)) { ov <- sum(rr$units$n[rr$units$text_key %in% te$units$text_key])
      M$reference_overlap <- list(records = ov, of = sum(rr$units$n))
      add("reference_overlap", if (ov > 0) "amber" else "green", "health.reference_overlap", list(ov), fix = if (ov > 0) "reference_exclude" else NULL) }
  }

  # ---- inconsistent labels (same normalised text, different evaluation labels) ----
  progress("labels", 0.6)
  if (proj_labelled(cfg) && nrow(tr$labels)) {
    inc <- fr[!is.na(n_labels) & n_labels > 1L][order(-weight)]
    M$inconsistent <- list(texts = nrow(inc), records = sum(inc$weight), mean_entropy_bits = if (nrow(inc)) mean(inc$entropy_bits) else 0,
                           examples = utils::head(inc[, .(text = example, weight, n_labels, entropy_bits)], 5L))
    add("inconsistent", if (nrow(inc)) "amber" else "green", "health.inconsistent", list(nrow(inc)), fix = if (nrow(inc)) "inconsistent" else NULL)

    # ---- label distribution, rare classes, classes in one set only ----
    lab <- function(s) { if (is.null(s)) return(data.table(lab = character(), n = numeric()))
      s$labels[, .(n = sum(n)), by = .(lab = proj_target(cfg, code))][!is.na(lab)] }
    lt <- lab(tr); ls <- lab(te); excl <- proj_exclude(cfg)
    lt <- lt[!lab %in% excl]; ls <- ls[!lab %in% excl]
    rare <- lt[n < H$rare_n[1]]
    M$labels <- list(classes_train = nrow(lt), rare_lt = setNames(vapply(H$rare_n, function(k) sum(lt$n < k), 0L), paste0("lt", H$rare_n)),
                     only_train = setdiff(lt$lab, ls$lab), only_test = setdiff(ls$lab, lt$lab))
    add("rare", if (nrow(rare)) "amber" else "green", "health.rare", list(nrow(rare), H$rare_n[1]), fix = if (nrow(rare)) "eval_sample" else NULL)
    if (length(M$labels$only_test)) add("only_test", "red", "health.only_test", list(length(M$labels$only_test), paste(M$labels$only_test, collapse = ", ")))
    if (length(M$labels$only_train)) add("only_train", "amber", "health.only_train", list(length(M$labels$only_train), paste(utils::head(M$labels$only_train, 10), collapse = ", ")))

    # ---- codes outside the skeleton ----
    sk <- tryCatch(skeleton_build(cfg, root), error = function(e) NULL)
    if (!is.null(sk) && nrow(sk$codes)) {
      v <- classification_validate(cfg, sk, classification_label_counts(cfg, root))
      M$skeleton <- list(unknown = nrow(v$unknown), no_title = length(v$no_title), not_a_class = v$not_a_class$code)
      add("skeleton", if (nrow(v$unknown)) "red" else "green", "health.skeleton", list(nrow(v$unknown), paste(utils::head(v$unknown$code, 5), collapse = ", ")))
    }
  }

  # ---- language: the mapped language column if there is one; else textcat on a weighted sample of unique primary
  # texts. textcat cannot reliably separate closely related languages on short texts (Norwegian Bokmal is mostly
  # detected as Danish), so a top language that is confusable with the setting gives a grey "uncertain" flag with the
  # distribution, never a false amber.
  progress("language", 0.8)
  lc <- cfg$language$code %||% ""; want <- HEALTH_TEXTCAT[[lc]]; lcol <- proj_lang_col(cfg)
  if (!is.null(lcol)) {
    g <- src_with(intake_files(cfg)[[1]], function(h) src_group_count(h, lcol), root); g[, share := n / sum(n)]
    M$language <- list(source = "column", column = lcol, distribution = as.list(setNames(round(g$share, 3), g[[lcol]])))
    add("language", "green", "health.language_column", list(lcol, paste(sprintf("%s %.0f%%", g[[lcol]], 100 * g$share)[1:min(3, nrow(g))], collapse = ", "), lc))
  } else if (requireNamespace("textcat", quietly = TRUE) && length(want)) {
    nb <- u[blank == FALSE & tok >= H$short_tokens]
    set.seed(cfg$run$seed %||% 1L); k <- min(H$language_sample, nrow(nb))
    s <- nb[sample(.N, k, prob = n / sum(n))]
    det <- textcat::textcat(s$primary); tab <- sort(table(det), decreasing = TRUE) / k
    match <- sum(tab[names(tab) %in% want]); top <- names(tab)[1]
    dist <- paste(sprintf("%s %.0f%%", names(tab)[1:min(3, length(tab))], 100 * tab[1:min(3, length(tab))]), collapse = ", ")
    M$language <- list(source = "textcat", sample = k, detected = as.list(round(tab[1:min(5, length(tab))], 3)), match_share = match)
    if (top %in% want) add("language", if (1 - match > H$language_amber) "amber" else "green", "health.language", list(sprintf("%.0f%%", 100 * match), lc, dist))
    else if (top %in% (HEALTH_CONFUSABLE[[lc]] %||% character())) add("language", "grey", "health.language_uncertain", list(lc, dist))
    else add("language", "amber", "health.language", list(sprintf("%.0f%%", 100 * match), lc, dist))
  } else add("language", "grey", "health.language_unmeasured", list(lc))

  # ---- covariates: missing values and the coding-time answer ----
  cv <- cfg$data$covariates %||% list()
  if (length(cv)) {
    miss <- src_with(intake_files(cfg)[[1]], function(h) vapply(cv, function(v) {
      q <- sprintf("SELECT AVG(CASE WHEN %s IS NULL THEN 1.0 ELSE 0.0 END) AS m FROM %s", .qi(h, v$col), h$rel); as.numeric(.q(h, q)$m) }, 0), root)
    M$covariates <- lapply(seq_along(cv), function(i) list(col = cv[[i]]$col, missing = miss[i], available_at_coding = isTRUE(cv[[i]]$available_at_coding)))
    for (i in seq_along(cv)) add(paste0("covariate_", cv[[i]]$col), if (miss[i] > H$covariate_missing_amber) "amber" else "green",
        if (isTRUE(cv[[i]]$available_at_coding)) "health.covariate" else "health.covariate_unavailable",
        list(cv[[i]]$col, sprintf("%.0f%%", 100 * miss[i])))
  }

  progress("writing", 0.95)
  res <- list(created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), units_mapping_sha256 = U$manifest$mapping_sha256,
              files_sha256 = lapply(U$manifest$sets, function(s) s$file_sha256), thresholds = H, measures = M, flags = flags)
  dir.create(health_dir(cfg, root), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(res, file.path(health_dir(cfg, root), "health.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
  res
}

# the stored result, only when it belongs to the current data (same unit manifest)
health_read <- function(cfg, root = cfg$.root) {
  f <- file.path(health_dir(cfg, root), "health.json"); if (!file.exists(f)) return(NULL)
  h <- tryCatch(jsonlite::read_json(f, simplifyVector = FALSE), error = function(e) NULL); man <- units_manifest(cfg, root)
  if (is.null(h) || is.null(man) || !identical(h$units_mapping_sha256, man$mapping_sha256) || !identical(h$units_mapping_sha256, .units_mapping_hash(cfg)) ||
      !identical(unlist(h$files_sha256), unlist(lapply(man$sets, function(s) s$file_sha256)))) return(NULL)
  h
}
health_open_flags <- function(h) if (is.null(h)) NA_integer_ else sum(vapply(h$flags, function(f) f$level %in% c("red", "amber"), logical(1)))

# the background job (callr child through the job manager)
health_job <- function(root, cfg_path, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root)
  h <- health_run(cfg, root, progress = function(msg, f = NULL) job_progress(stage = msg, progress = f))
  cat(sprintf("health check: %d flags (%d red, %d amber)\n", length(h$flags),
              sum(vapply(h$flags, function(f) f$level == "red", TRUE)), sum(vapply(h$flags, function(f) f$level == "amber", TRUE))))
  invisible(TRUE)
}
