# R/report_views.R -- shared read-only views over run folders. The Benchmark tab and the Quarto
# report both call these, so the GUI shows exactly what the report shows. Each takes run directories
# and returns a data.table or draws a base-R plot. No side effects at source time.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
.rd <- function(d, f) fromJSON(file.path(d, f))

# F6: the human-readable name of a method id. The registry (available_methods()) is the single
# source of truth; when it is loaded (GUI, engine) the label comes from there. In the Quarto report,
# where only report_views.R is sourced, available_methods() may be absent -- then the id is shown as
# is (the caller sources the engine to get names). Run folders and tests always key on the id.
.method_label <- function(id) {
  m <- tryCatch(if (exists("available_methods")) available_methods() else NULL, error = function(e) NULL)
  if (!is.null(m) && id %in% m$id) as.character(m$label[match(id, m$id)]) else id
}
# Display label for a run: "Human name (id)" so the readable name leads and the technical id stays
# visible (small, in parentheses -- the plain-text equivalent of a tooltip for kable/DT), plus the
# text-variant / predict-text suffix.
.rlabel <- function(d) { s <- tryCatch(.rd(d, "summary.json"), error = function(e) list())
  v <- s$text_variant %||% "activity_purpose"; pt <- s$predict_text %||% NA
  id <- s$method %||% basename(d)
  name <- .method_label(id)
  lab <- if (identical(name, id)) id else paste0(name, " (", id, ")")
  if (!is.na(pt) && nzchar(as.character(pt))) lab <- paste0(lab, " [", sub("^enriched_", "", pt), "]")
  else if (v != "activity_purpose") lab <- paste0(lab, " [", v, "]")
  lab }

# F4: a run folder is usable only when its metrics were written; incomplete/ABORTED folders are
# skipped with a visible note instead of erroring or spinning forever.
.run_ok <- function(dir) file.exists(file.path(dir, "eval_metrics.json")) &&
                          !file.exists(file.path(dir, "ABORTED"))
.incomplete <- function(dir) sprintf("run %s: incomplete (aborted)", basename(dir))
.note_dt <- function(dir) data.table(note = .incomplete(dir))
.note_plot <- function(dir) { plot.new(); text(0.5, 0.5, .incomplete(dir), col = "firebrick") }

# ---- P1: precomputed per-run view artefacts -----------------------------------------------------
# The results panels used to re-derive each view from the raw/aggregated artefacts on every read (a
# dcast for confusion, a group-by for 00-block, a parquet read + downsample for the curves). Now the
# heavy step runs once: finish_run() writes a small JSON per view, and the rv_ functions below read
# ONLY that JSON. For an old run that predates this (no JSON yet) the rv_ function builds it once and
# writes it, so the second read is fast too. The builders take a run dir and return the view object
# (a data.frame or a list) or NULL when the source artefact is absent (e.g. an enrichment run).
.view_file <- c(strata = "strata.json", per_division = "per_division.json",
                confusion_top20 = "confusion_top20.json", coverage_curve = "coverage_curve.json",
                reliability = "reliability.json", block00 = "block00.json")
.view_builders <- list(
  strata = function(d) { f <- file.path(d, "eval_metrics.json"); if (!file.exists(f)) return(NULL)
    m <- .rd(d, "eval_metrics.json")
    list(seen_acc = m$seen$weighted$accuracy, unseen_acc = m$unseen$weighted$accuracy,
         seen_mf1 = m$seen$weighted$macro_f1, unseen_mf1 = m$unseen$weighted$macro_f1) },
  per_division = function(d) { f <- file.path(d, "per_division.parquet"); if (!file.exists(f)) return(NULL)
    pdv <- as.data.table(read_parquet(f))[order(-support)]
    as.data.frame(pdv[, .(division, precision, recall, f1, support)]) },
  confusion_top20 = function(d) { f <- file.path(d, "confusion.parquet"); if (!file.exists(f)) return(NULL)
    cm <- as.data.table(read_parquet(f))
    tp <- cm[, .(w = sum(w)), by = true][order(-w)][seq_len(min(20L, .N)), true]
    as.data.frame(dcast(cm[true %in% tp & pred1 %in% tp], true ~ pred1, value.var = "w", fill = 0)) },
  coverage_curve = function(d) { f <- file.path(d, "coverage_curve.parquet"); if (!file.exists(f)) return(NULL)
    cv <- as.data.table(read_parquet(f))
    if (nrow(cv) > 2000L) cv <- cv[unique(round(seq(1, .N, length.out = 2000L)))]  # enough for a smooth line
    list(coverage = cv$coverage, accuracy = cv$accuracy) },
  reliability = function(d) { f <- file.path(d, "eval_calibration.json"); if (!file.exists(f)) return(NULL)
    cal <- .rd(d, "eval_calibration.json")
    pack <- function(x) { tb <- as.data.frame(x$table)
      list(mean_pred = tb$mean_pred, obs = tb$obs, ece = x$ece) }
    list(before = pack(cal$before), after = pack(cal$after)) },
  block00 = function(d) { f <- file.path(d, "predictions_excluded.parquet"); if (!file.exists(f)) return(NULL)
    ex <- as.data.table(read_parquet(f)); n <- nrow(ex)
    b <- ex[!is.na(code), .N, by = code][order(-N)][seq_len(min(5L, .N))]
    b[, share := sprintf("%.1f%%", 100 * N / n)]; as.data.frame(b) })

# Read a view's precomputed JSON; if absent, build it once, write it, and return it (or NULL).
.read_or_build <- function(dir, key) {
  fp <- file.path(dir, .view_file[[key]])
  if (file.exists(fp)) return(tryCatch(.rd(dir, .view_file[[key]]), error = function(e) NULL))
  obj <- tryCatch(.view_builders[[key]](dir), error = function(e) NULL)
  if (!is.null(obj)) tryCatch(jsonlite::write_json(obj, fp, auto_unbox = TRUE, pretty = TRUE,
                                                   null = "null", digits = 10), error = function(e) NULL)
  obj
}

# Build (and write) every applicable view artefact for a run. Called by finish_run() so a fresh run
# ships its views; also the backfill entry point (overwrite = TRUE) for older runs. Returns the file
# names written. Safe on non-benchmark runs (builders return NULL when their source artefact is gone).
build_run_views <- function(dir, overwrite = FALSE) {
  written <- character()
  for (key in names(.view_file)) {
    fp <- file.path(dir, .view_file[[key]])
    if (!overwrite && file.exists(fp)) next
    obj <- tryCatch(.view_builders[[key]](dir), error = function(e) NULL)
    if (!is.null(obj)) {
      tryCatch({ jsonlite::write_json(obj, fp, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = 10)
                 written <- c(written, .view_file[[key]]) }, error = function(e) NULL)
    }
  }
  written
}

# comparison table: weighted headline metrics (point [95% CI]) + cost columns
rv_comparison <- function(dirs) {
  rbindlist(lapply(dirs, function(d) {
    if (!.run_ok(d)) return(data.table(method = .incomplete(d)))
    bo <- tryCatch(.rd(d, "eval_bootstrap.json"), error = function(e) NULL)
    co <- tryCatch(.rd(d, "eval_cost.json"), error = function(e) list())
    ci <- function(m) if (is.null(bo[[m]])) "-" else sprintf("%.3f [%.3f, %.3f]", bo[[m]]$estimate, bo[[m]]$ci_lo, bo[[m]]$ci_hi)
    data.table(method = .rlabel(d), `acc (w)` = ci("accuracy"), top5 = ci("top5"), top10 = ci("top10"),
               macroF1 = ci("macro_f1"), wF1 = ci("weighted_f1"),
               `fit s` = round(co$fit_seconds %||% NA, 1), `pred s/1k` = round(co$seconds_per_1000_docs %||% NA, 3),
               `model MB` = round((co$model_size_bytes %||% NA) / 1e6, 0))
  }), fill = TRUE)
}

rv_strata <- function(dirs) {
  rbindlist(lapply(dirs, function(d) {
    if (!.run_ok(d)) return(data.table(method = .incomplete(d)))
    s <- .read_or_build(d, "strata"); if (is.null(s)) return(data.table(method = .incomplete(d)))
    data.table(method = .rlabel(d), `seen acc` = round(s$seen_acc, 3),
      `unseen acc` = round(s$unseen_acc, 3),
      `seen mF1` = round(s$seen_mf1, 3), `unseen mF1` = round(s$unseen_mf1, 3)) }),
    fill = TRUE)
}

rv_per_division <- function(dir, top = 20L) {
  if (!.run_ok(dir)) return(.note_dt(dir))
  p <- .read_or_build(dir, "per_division"); if (is.null(p)) return(.note_dt(dir))
  p <- as.data.table(p)                                   # already ordered by -support at build time
  p[seq_len(min(top, .N)), .(division, precision = round(precision, 3),
    recall = round(recall, 3), f1 = round(f1, 3), support = round(support))]
}

rv_confusion <- function(dir, top = 20L) {
  if (!.run_ok(dir)) return(.note_dt(dir))
  if (top == 20L) { w <- .read_or_build(dir, "confusion_top20")   # the precomputed common case
    return(if (is.null(w)) .note_dt(dir) else as.data.table(w)) }
  f <- file.path(dir, "confusion.parquet"); if (!file.exists(f)) return(.note_dt(dir))  # rare non-20 top
  cm <- as.data.table(read_parquet(f))
  tp <- cm[, .(w = sum(w)), by = true][order(-w)][seq_len(min(top, .N)), true]
  dcast(cm[true %in% tp & pred1 %in% tp], true ~ pred1, value.var = "w", fill = 0)
}

rv_block00 <- function(dir, top = 5L) {
  if (!.run_ok(dir)) return(.note_dt(dir))
  b <- .read_or_build(dir, "block00")                     # NULL when the run has no excluded (00) preds
  if (is.null(b)) return(NULL)
  b <- as.data.table(b); b[seq_len(min(top, .N))]
}

rv_coverage_plot <- function(dir) {
  if (!.run_ok(dir)) return(.note_plot(dir))
  cv <- .read_or_build(dir, "coverage_curve"); if (is.null(cv)) return(.note_plot(dir))
  plot(cv$coverage, cv$accuracy, type = "l", col = "steelblue", lwd = 2, ylim = c(0, 1),
       xlab = "coverage", ylab = "cumulative weighted accuracy", main = paste(.rlabel(dir), "- coverage"))
  abline(h = c(.9, .95), lty = 2, col = "grey")
}

rv_reliability_plot <- function(dir) {
  if (!.run_ok(dir)) return(.note_plot(dir))
  rel <- .read_or_build(dir, "reliability"); if (is.null(rel)) return(.note_plot(dir))
  pr <- function(x, ti) {
    plot(x$mean_pred, x$obs, xlim = c(0, 1), ylim = c(0, 1), pch = 19, col = "steelblue",
         xlab = "mean predicted", ylab = "observed", main = sprintf("%s - %s (ECE %.3f)", .rlabel(dir), ti, x$ece))
    abline(0, 1, lty = 2, col = "grey") }
  op <- par(mfrow = c(1, 2)); pr(rel$before, "before"); pr(rel$after, "after"); par(op)
}

# ---- P2: paired bootstrap cache -----------------------------------------------------------------
# A paired bootstrap (B=1000 over ~hundreds of divisions) took ~35 s; the report ran 32 of them and
# the GUI ran one synchronously on the Shiny thread (which is what froze the other panels). The result
# depends only on (run A, run B, metric, B, seed, valid divisions), so it is cached under
# runs/paired_cache/<hash>.json. Both the GUI (rv_paired) and the report read the cache and compute
# only on a miss. valid_divisions defaults to run A's eval_metrics so the GUI and report share a key.
.paired_cache_dir <- function(root) file.path(root, "runs", "paired_cache")
cached_paired_bootstrap <- function(dirA, dirB, metric = "accuracy", valid_divisions = NULL,
                                    B = 1000L, seed = 1L, root = NULL) {
  if (!exists("paired_bootstrap")) stop("source R/bootstrap.R first")
  idA <- basename(dirA); idB <- basename(dirB)
  if (is.null(root)) root <- dirname(dirname(normalizePath(dirA, mustWork = FALSE)))  # runs/<id> -> root
  if (is.null(valid_divisions))
    valid_divisions <- tryCatch(.rd(dirA, "eval_metrics.json")$overall$valid_divisions, error = function(e) NULL)
  vsig <- if (is.null(valid_divisions)) "na" else substr(digest::digest(sort(as.character(valid_divisions))), 1, 8)
  key <- digest::digest(list(idA, idB, metric, as.integer(B), as.integer(seed), vsig))
  cf <- file.path(.paired_cache_dir(root), paste0(key, ".json"))
  if (file.exists(cf)) { r <- tryCatch(.rd(.paired_cache_dir(root), paste0(key, ".json")),
                                       error = function(e) NULL); if (!is.null(r)) return(r) }
  a <- as.data.table(read_parquet(file.path(dirA, "eval_docs.parquet")))
  b <- as.data.table(read_parquet(file.path(dirB, "eval_docs.parquet")))
  r <- paired_bootstrap(a, b, metric = metric, valid_divisions = valid_divisions,
                        B = as.integer(B), seed = as.integer(seed))
  r$run_a <- idA; r$run_b <- idB
  dir.create(.paired_cache_dir(root), showWarnings = FALSE, recursive = TRUE)
  tryCatch(jsonlite::write_json(r, cf, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = 10),
           error = function(e) NULL)
  r
}

rv_paired <- function(dirA, dirB, metric = "accuracy", B = 1000L, seed = 1L) {
  if (!exists("paired_bootstrap")) stop("source R/bootstrap.R first")
  if (!.run_ok(dirA) || !.run_ok(dirB) ||
      !file.exists(file.path(dirA, "eval_docs.parquet")) || !file.exists(file.path(dirB, "eval_docs.parquet")))
    return(data.table(note = sprintf("cannot pair: %s%s incomplete",
      if (!.run_ok(dirA)) basename(dirA) else "", if (!.run_ok(dirB)) paste0(" ", basename(dirB)) else "")))
  r <- cached_paired_bootstrap(dirA, dirB, metric = metric, B = B, seed = seed)
  data.table(comparison = paste(.rlabel(dirA), "-", .rlabel(dirB)), metric = metric,
             diff = round(r$estimate, 4), ci = sprintf("[%.4f, %.4f]", r$ci_lo, r$ci_hi),
             `same sign` = sprintf("%.0f%%", 100 * r$share_same_sign))
}

# ---- shared report run resolution + pair spec (used by the qmd AND the P2 backfill) --------------
# Resolve the runs the benchmark report is about: newest full run per (method, text_variant), dropping
# sample-mode and predict-text runs, ordered method then variant. Kept here (not inline in the qmd) so
# the backfill primes exactly the run set / cache keys the report will read.
# a run's project signature (from the config it recorded) so a mixed runs/ folder can be split by
# project: (id column, label column). Runs of different projects must not be compared in one report.
.run_project_sig <- function(dir) {
  c <- tryCatch(yaml::read_yaml(file.path(dir, "config.yml")), error = function(e) list())
  paste(c$data$id_col %||% "", c$data$label_col %||% "")
}
resolve_report_runs <- function(root, runs = NULL) {
  explicit <- !is.null(runs)
  cand <- if (explicit) normalizePath(runs, mustWork = FALSE) else {
    d <- list.dirs(file.path(root, "runs"), recursive = FALSE)
    d[file.exists(file.path(d, "eval_metrics.json"))] }
  if (!length(cand)) return(character())
  # when no explicit selection is given, keep only the NEWEST run's project (else a second project's
  # runs would be mixed into the first project's report).
  if (!explicit && length(cand) > 1L) {
    sig <- vapply(cand, .run_project_sig, character(1))
    newest_sig <- sig[which.max(file.info(cand)$mtime)]
    cand <- cand[sig == newest_sig]
  }
  sm <- lapply(cand, function(d) tryCatch(.rd(d, "summary.json"), error = function(e) list()))
  is_full <- vapply(sm, function(s) identical(s$mode %||% "full", "full"), logical(1))
  cand <- cand[is_full]; sm <- sm[is_full]
  is_pt <- vapply(sm, function(s) !is.null(s$predict_text) && !is.na(s$predict_text) &&
                    nzchar(as.character(s$predict_text)), logical(1))
  cand <- cand[!is_pt]; sm <- sm[!is_pt]
  if (!length(cand)) return(character())
  key <- vapply(sm, function(s) paste(s$method, s$text_variant %||% "activity_purpose"), character(1))
  mt <- file.info(cand)$mtime
  keep <- tapply(seq_along(cand), key, function(ix) ix[which.max(mt[ix])])
  cand <- normalizePath(cand[unlist(keep)])
  sm <- lapply(cand, function(d) .rd(d, "summary.json"))
  ord <- order(vapply(sm, function(s) s$method, character(1)),
               vapply(sm, function(s) s$text_variant %||% "", character(1)))
  cand[ord]
}
# info + find() over resolved runs, shared by the qmd and the backfill.
report_run_index <- function(run_dirs) {
  info <- lapply(run_dirs, function(d) { s <- .rd(d, "summary.json")
    list(dir = d, method = s$method, variant = s$text_variant %||% "activity_purpose") })
  find <- function(method, variant = "activity_purpose") {
    for (i in seq_along(info)) if (info[[i]]$method == method && info[[i]]$variant == variant) return(i)
    NA_integer_ }
  list(info = info, find = find)
}
# The exact paired comparisons the report tabulates: each is c(methodA, variantA, methodB, variantB,
# metric). Single source of truth so the report and the cache backfill never drift.
report_pairs <- function() list(
  c("M3_fasttext","activity_purpose","M0b_tfidf_logreg","activity_purpose","accuracy"),
  c("M3_fasttext","activity_purpose","M0b_tfidf_logreg","activity_purpose","top10"),
  c("M3_fasttext","activity_purpose","M0b_tfidf_logreg","activity_purpose","macro_f1"),
  c("M3_fasttext","activity_purpose_name","M3_fasttext","activity_purpose","accuracy"),
  c("M3_fasttext","activity_purpose","M3_fasttext","activity","accuracy"),
  c("M2a_kw_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","accuracy"),
  c("M2a_kw_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","top10"),
  c("M2a_full_maxcode","activity_purpose","M1_notes_incl_maxcode","activity_purpose","accuracy"),
  c("M2a_full_maxcode","activity_purpose","M1_notes_incl_maxcode","activity_purpose","top10"),
  c("M2a_full_maxcode","activity_purpose","M2a_kw_maxcode","activity_purpose","accuracy"),
  c("M2a_full_maxcode","activity_purpose","M2a_kw_maxcode","activity_purpose","top10"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_notes_maxcode","activity_purpose","accuracy"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_notes_maxcode","activity_purpose","top10"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_notes_maxcode","activity_purpose","macro_f1"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","accuracy"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","top5"),
  c("M1_notes_incl_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","top10"),
  c("M1_notes_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","accuracy"),
  c("M1_notes_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","top10"),
  c("M1_notes_maxcode","activity_purpose","M1_stem_maxcode","activity_purpose","macro_f1"),
  c("M1_stem_maxcode","activity_purpose","M1_nb_maxcode","activity_purpose","accuracy"),
  c("M1_stem_maxcode","activity_purpose","M1_nb_maxcode","activity_purpose","weighted_f1"),
  c("M1_stem_maxcode","activity_purpose","M1_nb_maxcode","activity_purpose","macro_f1"),
  c("M1_nb_maxcode","activity_purpose","M1_nb","activity_purpose","accuracy"),
  c("M1_nb_maxcode","activity_purpose","M1_nb","activity_purpose","weighted_f1"),
  c("M1_nb_maxcode","activity_purpose","M1_nb","activity_purpose","macro_f1"),
  c("M1_nb","activity_purpose","M0b_tfidf_logreg","activity_purpose","accuracy"),
  c("M1_nb","activity_purpose","M1_en","activity_purpose","accuracy"),
  c("M0b_tfidf_logreg","activity_purpose","M0b_tfidf_logreg","activity","accuracy"),
  c("M0b_tfidf_logreg","activity_purpose_name","M0b_tfidf_logreg","activity_purpose","accuracy"),
  c("M1_nb","activity_purpose","M1_nb","activity","accuracy"),
  c("M1_nb","activity_purpose_name","M1_nb","activity_purpose","accuracy"))

# lockbox counter: number of test-set evaluations so far, per method. `mode` filters full/sample
# (the log's scope carries a "_sample" suffix for sample-mode reads) or all.
rv_lockbox <- function(root = ".", mode = c("full", "sample", "all")) {
  mode <- match.arg(mode)
  f <- file.path(root, "runs", "lockbox_access.jsonl")
  empty <- data.table(method = character(), `test evaluations` = integer())
  if (!file.exists(f)) return(empty)
  ll <- readLines(f, warn = FALSE); ll <- ll[nzchar(ll)]
  d <- rbindlist(lapply(ll, function(x) { j <- tryCatch(fromJSON(x), error = function(e) NULL)
    if (is.null(j)) NULL else data.table(method = j$method %||% NA_character_, scope = j$scope %||% "") }),
    fill = TRUE)
  if (!nrow(d)) return(empty)
  d[, run_mode := ifelse(grepl("_sample$", scope), "sample", "full")]
  if (mode != "all") d <- d[run_mode == mode]
  if (!nrow(d)) return(empty)
  d[, .(`test evaluations` = .N), by = method][order(-`test evaluations`)]
}
