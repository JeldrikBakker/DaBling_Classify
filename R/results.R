# R/results.R -- the reader of screen 5, Results & report (task 14 part A; spec 5A-5C). Read-only: everything comes from
# run folders that already exist (design runs: runs/design/<project>/<design>_v<n>/<id>/rowNN/; promotions: harness run
# folders with promotion.json). The GUI (R/mod_results.R) and the report (part C) call these functions, so their figures
# are the same. Nothing here reads the locked test set: test figures exist only as the artefacts of a promotion.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

RESULTS_B <- 1000L; RESULTS_SEED <- 1L

# ---- design runs -------------------------------------------------------------------------------------------------------------
# every saved design of this project with at least one run on dev: name, version, file, runs, the latest run folder
results_designs <- function(cfg, root) {
  base <- file.path(root, "runs", "design", cfg$project$name %||% "project")
  dd <- list.dirs(base, recursive = FALSE)
  out <- rbindlist(lapply(dd, function(x) { runs <- sort(list.dirs(x, recursive = FALSE)); runs <- runs[file.exists(file.path(runs, "summary.json"))]
    if (!length(runs)) return(NULL); nm <- basename(x); v <- suppressWarnings(as.integer(sub("^.*_v([0-9]+)$", "\\1", nm)))
    f <- file.path(design_dir(cfg, root), paste0(nm, ".yml"))
    data.table(design_key = nm, design = sub("_v[0-9]+$", "", nm), version = v, file = if (file.exists(f)) f else NA_character_, runs = length(runs),
               latest_run = runs[length(runs)], date = basename(runs[length(runs)])) }))
  if (!nrow(out)) return(data.table(design_key = character(), design = character(), version = integer(), file = character(), runs = integer(), latest_run = character(), date = character()))
  out[order(-as.numeric(gsub("_", "", date)))]
}

# ---- per-row evaluation tables ------------------------------------------------------------------------------------------------
# a dev row: rowNN/eval_docs.parquet (written by design_run since task 14 part A); NULL for older runs
results_row_eval <- function(run_dir, row) {
  f <- file.path(run_dir, sprintf("row%02d", row), "eval_docs.parquet"); if (!file.exists(f)) return(NULL)
  as.data.table(pq_read(f))
}
# a promoted row: the harness's evaluation table on the test subsample (weighted), its calibrated score (eval_calibrated,
# since task 14 part A) and the rank of the true class from its predictions
results_test_eval <- function(run_dir) {
  f <- file.path(run_dir, "eval_docs.parquet"); if (!file.exists(f)) return(NULL)
  ev <- as.data.table(pq_read(f))
  cf <- file.path(run_dir, "eval_calibrated.parquet"); if (file.exists(cf)) ev <- merge(ev, as.data.table(pq_read(cf)), by = "doc_id", all.x = TRUE)
  pf <- file.path(run_dir, "predictions.parquet")
  if (file.exists(pf)) { p <- as.data.table(pq_read(pf))[!is.na(code)]
    tr <- merge(p, ev[, .(doc_id, true)], by = "doc_id")[code == true, .(true_rank = min(rank)), by = doc_id]; ev <- merge(ev, tr, by = "doc_id", all.x = TRUE) }
  ev
}

# ---- uncertainty ---------------------------------------------------------------------------------------------------------------
# percentile bootstrap (stratified by true class, as the harness) of top-1, top-10, macro-F1 and coverage@95; coverage
# with the calibration held fixed (the per-record calibrated score as stored). Cached next to the evaluation table.
.cov95 <- function(p, y, w) { ok <- !is.na(p); if (!any(ok)) return(NA_real_); coverage_curve(p[ok], y[ok], w[ok])$coverage_at_95 }
# coverage at >= 95 % as coverage_curve() computes it (stable descending order), for one weight vector
.cov95_w <- function(p, y, w) { o <- order(-p); cw <- cumsum(w[o]); cc <- cumsum(w[o] * y[o]); ok <- which(cc / cw >= 0.95 & cw > 0)
  if (length(ok)) cw[max(ok)] / cw[length(cw)] else 0 }
# The bootstrap draws, per true class, as many records as the class has (with replacement) -- the harness's stratified
# scheme -- and evaluates each resample as a WEIGHTED pass over the records (weight x number of draws), so one resample
# costs a few vector operations, also on 44,000 dev records.
results_ci <- function(ev, valid, B = RESULTS_B, seed = RESULTS_SEED, cache = NULL) {
  key <- digest::digest(list(nrow(ev), sum(ev$hit1), sum(ev$p %||% 0, na.rm = TRUE), valid, B, seed, "v2"))
  if (!is.null(cache) && file.exists(cache)) { x <- tryCatch(jsonlite::read_json(cache, simplifyVector = TRUE), error = function(e) NULL)
    if (identical(x$key, key)) return(lapply(x$ci, function(v) stats::setNames(as.numeric(unlist(v)), c("est", "lo", "hi")))) }
  d0 <- ev[true %in% valid]; has_p <- "p" %in% names(d0) && any(!is.na(d0$p)); n <- nrow(d0)
  pt <- fast_weighted_metrics(d0, valid, c(1L, 5L, 10L)); c0 <- if (has_p) .cov95(d0$p, d0$hit1, d0$weight) else NA_real_
  K <- length(valid); ti <- match(d0$true, valid); pi <- match(d0$pred1, valid); w <- d0$weight; h1 <- as.numeric(d0$hit1); h10 <- as.numeric(d0$hit10)
  tp1 <- h1 * (!is.na(pi) & pi == ti); okp <- !is.na(pi); pp_i <- pi[okp]
  pc <- if (has_p) which(!is.na(d0$p)) else integer(); pv <- d0$p[pc]; yv <- h1[pc]
  strata <- split(seq_len(n), ti); set.seed(seed)
  M <- matrix(NA_real_, B, 4L, dimnames = list(NULL, c("top1", "top10", "macro_f1", "coverage95")))
  agg <- function(x, g) { r <- numeric(K); s <- rowsum(x, g, reorder = FALSE); r[as.integer(rownames(s))] <- s[, 1]; r }
  for (b in seq_len(B)) {
    cnt <- tabulate(unlist(lapply(strata, function(ix) ix[sample.int(length(ix), length(ix), replace = TRUE)]), use.names = FALSE), n)
    wc <- w * cnt; W <- sum(wc)
    tt <- agg(wc, ti); tp <- agg(wc * tp1, ti); pp <- agg(wc[okp], pp_i)
    prec <- ifelse(pp > 0, tp / pp, 0); rec <- ifelse(tt > 0, tp / tt, 0); f1 <- ifelse(prec + rec > 0, 2 * prec * rec / (prec + rec), 0)
    M[b, ] <- c(sum(wc * h1) / W, sum(wc * h10) / W, mean(f1), if (has_p) .cov95_w(pv, yv, wc[pc]) else NA_real_) }
  q <- apply(M, 2, stats::quantile, probs = c(0.025, 0.975), na.rm = TRUE)
  ci <- list(top1 = c(pt[["accuracy"]], q[, "top1"]), top10 = c(pt[["top10"]], q[, "top10"]), macro_f1 = c(pt[["macro_f1"]], q[, "macro_f1"]),
             coverage95 = if (has_p) c(c0, q[, "coverage95"]) else c(NA_real_, NA_real_, NA_real_))
  ci <- lapply(ci, function(v) stats::setNames(unname(v), c("est", "lo", "hi")))
  if (!is.null(cache)) tryCatch(jsonlite::write_json(list(key = key, B = B, seed = seed, ci = lapply(ci, as.list)), cache, auto_unbox = TRUE, digits = NA, na = "null"), error = function(e) NULL)
  ci
}

# ---- the table as designed (spec 5A) ------------------------------------------------------------------------------------------
# rows in design order; dev figures with CIs; cost; split; policy; failed rows imputed with their failure type; promoted
# rows (an earlier promotion of the same row on the same splits) with their test figures next to the dev ones
# compute = FALSE (the screen): CIs only from the caches the run jobs wrote (design_run, design_promote_row); never a
# bootstrap in the GUI's process. compute = TRUE (scripts, the report): computed and cached where missing.
results_table <- function(cfg, root, run_dir, B = RESULTS_B, compute = TRUE) {
  sm <- jsonlite::read_json(file.path(run_dir, "summary.json"), simplifyVector = TRUE)
  stt <- jsonlite::read_json(file.path(run_dir, "status.json"), simplifyVector = TRUE)
  dkey <- basename(dirname(run_dir)); f <- file.path(design_dir(cfg, root), paste0(dkey, ".yml")); d <- if (file.exists(f)) design_load(f) else NULL
  rows <- as.data.table(stt$rows); n_dev <- as.numeric(sm$n_dev %||% stt$n_dev %||% NA)
  policy <- sm$policy %||% d$policy %||% NA_character_
  rbindlist(lapply(seq_len(nrow(rows)), function(k) { i <- rows$row[k]; txt <- rows$text[k]; rd <- file.path(run_dir, sprintf("row%02d", i))
    r <- design_parse_row(txt, policy %||% "research"); can <- r$canonical %||% NA_character_; res_m <- if (isTRUE(r$ok)) design_resolve_row(r, cfg) else NA_character_
    failed <- identical(rows$state[k], "failed"); rj <- if (file.exists(file.path(rd, "result.json"))) jsonlite::read_json(file.path(rd, "result.json"), simplifyVector = TRUE) else NULL
    ev <- results_row_eval(run_dir, i); valid <- sm$valid %||% (if (!is.null(ev)) txt_sort(unique(ev$true)) else character())
    ci <- if (!is.null(ev) && !failed) .results_ci_maybe(ev, valid, B, file.path(rd, "results_ci.json"), compute) else NULL
    calls <- if (file.exists(file.path(rd, "calls.parquet"))) as.data.table(pq_read(file.path(rd, "calls.parquet"))) else NULL
    mt <- rj$metrics; num <- function(x) if (is.null(x)) NA_real_ else as.numeric(x)
    im <- sm$table[sm$table$row == i, , drop = FALSE]
    pr <- if (!failed && isTRUE(r$ok)) design_promotion_of(cfg, root, can, res_m) else NULL
    te <- if (!is.null(pr)) .results_test_figures(pr$run_dir, B, compute) else NULL
    data.table(row = i, text = txt, id = if (!is.na(res_m)) res_m else can, failed = failed, failure_type = if (failed) rows$type[k] %||% NA_character_ else NA_character_,
               imputed = failed,
               top1 = if (failed) num(im$top1) else num(mt$accuracy), top1_lo = ci$top1[["lo"]] %||% NA_real_, top1_hi = ci$top1[["hi"]] %||% NA_real_,
               top10 = if (failed) num(im$top10) else num(mt$top10), top10_lo = ci$top10[["lo"]] %||% NA_real_, top10_hi = ci$top10[["hi"]] %||% NA_real_,
               coverage95 = if (failed) num(im$coverage95) else num(mt$coverage95), coverage95_lo = ci$coverage95[["lo"]] %||% NA_real_, coverage95_hi = ci$coverage95[["hi"]] %||% NA_real_,
               macro_f1 = if (failed) num(im$macro_f1) else num(mt$macro_f1),
               sec_per_1000 = if (!is.null(rj$seconds) && !is.na(n_dev)) 1000 * as.numeric(rj$seconds) / n_dev else NA_real_,
               llm_per_record = if (!is.null(calls) && !is.na(n_dev)) nrow(calls) / n_dev else 0,
               tokens_per_record = if (!is.null(calls) && !is.na(n_dev)) sum(calls[!(from_cache %in% TRUE), prompt_tokens + completion_tokens], na.rm = TRUE) / n_dev else 0,
               n_dev = n_dev, split = if (!is.null(pr)) "dev → test" else "dev", policy = policy,
               llm = isTRUE(r$ok) && (.row_has(r, "rag") || any(vapply(r$stages, function(s) any(vapply(s$branches, function(b) identical(b$id, "rerank") && "llm" %in% b$args$positional, TRUE)), TRUE))),
               promoted_run = pr$run_dir %||% NA_character_, promoted_date = pr$date %||% NA_character_, promoted_reason = pr$reason %||% NA_character_,
               test_top1 = te$top1[["est"]] %||% NA_real_, test_top1_lo = te$top1[["lo"]] %||% NA_real_, test_top1_hi = te$top1[["hi"]] %||% NA_real_,
               test_top10 = te$top10[["est"]] %||% NA_real_, test_coverage95 = te$coverage95[["est"]] %||% NA_real_,
               test_coverage95_lo = te$coverage95[["lo"]] %||% NA_real_, test_coverage95_hi = te$coverage95[["hi"]] %||% NA_real_, test_macro_f1 = te$macro_f1[["est"]] %||% NA_real_) }), fill = TRUE)
}
# the test figures of a promotion run: the harness's own point estimates and bootstrap CIs; coverage@95 with a CI from the
# stored calibrated scores (runs before task 14 part A: point estimate only)
.results_ci_maybe <- function(ev, valid, B, cache, compute) {
  if (compute || (file.exists(cache) && !is.null(tryCatch(jsonlite::read_json(cache), error = function(e) NULL)))) results_ci(ev, valid, B, cache = cache) else NULL }
.results_test_figures <- function(dir, B = RESULTS_B, compute = TRUE) {
  em <- jsonlite::read_json(file.path(dir, "eval_metrics.json"), simplifyVector = TRUE); w <- em$overall$weighted
  bs <- tryCatch(jsonlite::read_json(file.path(dir, "eval_bootstrap.json"), simplifyVector = TRUE), error = function(e) NULL)
  cal <- tryCatch(jsonlite::read_json(file.path(dir, "eval_calibration.json"), simplifyVector = TRUE), error = function(e) NULL)
  b3 <- function(est, b) stats::setNames(c(est, b$ci_lo %||% NA_real_, b$ci_hi %||% NA_real_), c("est", "lo", "hi"))
  ev <- results_test_eval(dir); valid <- em$overall$valid_divisions
  cv <- if (!is.null(ev) && "p" %in% names(ev)) .results_ci_maybe(ev, valid, B, file.path(dir, "results_ci.json"), compute)$coverage95 else NULL
  cov <- cv %||% c(est = cal$coverage_at_95 %||% NA_real_, lo = NA_real_, hi = NA_real_)
  list(top1 = b3(w$accuracy, bs$accuracy), top10 = b3(w$topk$top10 %||% NA_real_, bs$top10), macro_f1 = b3(w$macro_f1, bs$macro_f1), coverage95 = cov)
}

# ---- drill-down per row (spec 5B) ---------------------------------------------------------------------------------------------
results_topk_curve <- function(ev, kmax = 10L) {
  if (!"true_rank" %in% names(ev)) return(data.table(k = integer(), accuracy = numeric()))
  W <- sum(ev$weight); data.table(k = seq_len(kmax), accuracy = vapply(seq_len(kmax), function(k) sum(ev$weight[!is.na(ev$true_rank) & ev$true_rank <= k]) / W, 0))
}
results_reliability <- function(ev, bins = 10L) {
  d <- ev[!is.na(p)]; if (!nrow(d)) return(NULL)
  d[, bin := pmin(bins, 1L + floor(p * bins))]
  tab <- d[, .(records = .N, weight = sum(weight), mean_p = sum(weight * p) / sum(weight), accuracy = sum(weight * hit1) / sum(weight)), by = bin][order(bin)]
  W <- sum(d$weight); list(table = tab, ece = sum(tab$weight * abs(tab$accuracy - tab$mean_p)) / W, brier = sum(d$weight * (d$p - d$hit1)^2) / W)
}
results_detail <- function(ev, valid = NULL) {
  valid <- valid %||% txt_sort(unique(ev$true)); d <- ev[true %in% valid]; W <- sum(d$weight)
  seen <- if ("seen_in_train" %in% names(d)) d[, .(records = .N, share = sum(weight) / W, top1 = sum(weight * hit1) / sum(weight)), by = .(seen = seen_in_train)][order(-seen)] else NULL
  tp <- d[pred1 == true, .(tp = sum(weight)), by = .(class = true)]; pp <- d[!is.na(pred1), .(pp = sum(weight)), by = .(class = pred1)]; tt <- d[, .(support = sum(weight), records = .N), by = .(class = true)]
  pc <- Reduce(function(a, b) merge(a, b, by = "class", all.x = TRUE), list(data.table(class = valid), tt, tp, pp))
  for (k in c("support", "records", "tp", "pp")) set(pc, which(is.na(pc[[k]])), k, 0)
  pc[, `:=`(precision = fifelse(pp > 0, tp / pp, 0), recall = fifelse(support > 0, tp / support, 0))][, f1 := fifelse(precision + recall > 0, 2 * precision * recall / (precision + recall), 0)]
  pc[, `:=`(true_share = support / W, predicted_share = pp / W)]
  conf <- d[!is.na(pred1) & pred1 != true, .(weight = sum(weight), records = .N), by = .(true, predicted = pred1)][order(-weight)][seq_len(min(.N, 20L))]
  cov <- if ("p" %in% names(d) && any(!is.na(d$p))) coverage_curve(d$p[!is.na(d$p)], d$hit1[!is.na(d$p)], d$weight[!is.na(d$p)]) else NULL
  list(seen = seen, per_class = pc[order(-support), .(class, records, support = support, true_share, predicted_share, precision, recall, f1)], confusion = conf,
       reliability = if ("p" %in% names(d)) results_reliability(d) else NULL, coverage = cov, topk = results_topk_curve(d))
}
# what else a row's folder holds: per-stage figures (cascades), the RAG outcomes and the distinct provider fingerprints
results_row_extras <- function(run_dir, row) {
  rd <- file.path(run_dir, sprintf("row%02d", row)); rj <- if (file.exists(file.path(rd, "result.json"))) jsonlite::read_json(file.path(rd, "result.json"), simplifyVector = TRUE) else NULL
  calls <- if (file.exists(file.path(rd, "calls.parquet"))) as.data.table(pq_read(file.path(rd, "calls.parquet"))) else NULL
  list(stages = if (!is.null(rj$stages)) as.data.table(rj$stages) else NULL, coverage_per_stage = rj$coverage$per_stage, routing = rj$routing,
       rag = if (!is.null(calls)) list(outcomes = calls[, .N, by = outcome][order(-N)], fingerprints = uniqueN(calls$fingerprint[!is.na(calls$fingerprint)]),
                                        calls = nrow(calls), from_cache = sum(calls$from_cache %in% TRUE),
                                        tokens = sum(calls$prompt_tokens + calls$completion_tokens, na.rm = TRUE)) else NULL,
       failed = if (file.exists(file.path(rd, "FAILED"))) paste(readLines(file.path(rd, "FAILED"), warn = FALSE), collapse = " ") else NULL)
}
# the "00" / not-a-class block of a promoted row: what the records of the excluded classes were coded as
results_excluded_block <- function(run_dir) {
  f <- file.path(run_dir, "predictions_excluded.parquet"); if (is.null(run_dir) || is.na(run_dir) || !file.exists(f)) return(NULL)
  p <- as.data.table(pq_read(f)); list(records = uniqueN(p$doc_id), predicted = p[, .N, by = .(code)][order(-N)][seq_len(min(.N, 10L))])
}
# the search log and convergence curve when the design is a search winner (runs/search/<project>/<name>/<id>/)
results_search_of <- function(cfg, root, design_key) {
  for (f in Sys.glob(file.path(root, "runs", "search", cfg$project$name %||% "project", "*", "*", "summary.json"))) {
    s <- tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) NULL); w <- s$winner$design %||% ""
    if (nzchar(w) && identical(sub("\\.yml$", "", basename(w)), design_key)) {
      d <- dirname(f); return(list(dir = d, log = if (file.exists(file.path(d, "log.parquet"))) as.data.table(pq_read(file.path(d, "log.parquet"))) else NULL,
                                   curve = if (file.exists(file.path(d, "curve.parquet"))) as.data.table(pq_read(file.path(d, "curve.parquet"))) else NULL, summary = s)) } }
  NULL
}

# ---- paired comparison (spec 5B): two rows on the same records ---------------------------------------------------------------
# the same stratified scheme as results_ci(): per resample one weight vector (weight x draws), both rows evaluated on it;
# the metric definitions are fast_weighted_metrics()'s (the harness's); point estimate = the difference on all records
.paired_parts <- function(ev, valid) { list(h1 = as.numeric(ev$hit1), h10 = as.numeric(ev$hit10), ti = match(ev$true, valid), pi = match(ev$pred1, valid)) }
.metric_w <- function(x, wc, metric, K) {
  if (metric == "accuracy") return(sum(wc * x$h1) / sum(wc)); if (metric == "top10") return(sum(wc * x$h10) / sum(wc))
  agg <- function(v, g) { r <- numeric(K); ok <- !is.na(g); if (!any(ok)) return(r); s <- rowsum(v[ok], g[ok], reorder = FALSE); r[as.integer(rownames(s))] <- s[, 1]; r }
  tt <- agg(wc, x$ti); tp <- agg(wc * (x$h1 * (!is.na(x$pi) & x$pi == x$ti)), x$ti); pp <- agg(wc, x$pi)
  prec <- ifelse(pp > 0, tp / pp, 0); rec <- ifelse(tt > 0, tp / tt, 0); mean(ifelse(prec + rec > 0, 2 * prec * rec / (prec + rec), 0)) }
results_paired <- function(ev_a, ev_b, metric = "accuracy", valid = NULL, B = RESULTS_B, seed = RESULTS_SEED) {
  if (!metric %in% c("accuracy", "top10", "macro_f1")) stop("PAIRED: metric is one of accuracy, top10, macro_f1", call. = FALSE)
  valid <- valid %||% txt_sort(unique(c(ev_a$true, ev_b$true)))
  a <- ev_a[true %in% valid]; b <- ev_b[true %in% valid]
  if (nrow(a) != nrow(b) || !setequal(a$doc_id, b$doc_id))
    stop(sprintf("PAIRED: the two rows were not measured on the same records (%d and %d records, %d in common): a paired difference needs the same records",
                 nrow(a), nrow(b), length(intersect(a$doc_id, b$doc_id))), call. = FALSE)
  b <- b[match(a$doc_id, doc_id)]; K <- length(valid)
  point <- fast_weighted_metrics(a, valid)[[metric]] - fast_weighted_metrics(b, valid)[[metric]]
  xa <- .paired_parts(a, valid); xb <- .paired_parts(b, valid); w <- a$weight; n <- nrow(a)
  strata <- split(seq_len(n), match(a$true, valid)); set.seed(seed); diffs <- numeric(B)
  for (i in seq_len(B)) { wc <- w * tabulate(unlist(lapply(strata, function(ix) ix[sample.int(length(ix), length(ix), replace = TRUE)]), use.names = FALSE), n)
    diffs[i] <- .metric_w(xa, wc, metric, K) - .metric_w(xb, wc, metric, K) }
  ci <- stats::quantile(diffs, c(0.025, 0.975), na.rm = TRUE)
  list(metric = metric, estimate = unname(point), ci_lo = unname(ci[1]), ci_hi = unname(ci[2]), share_same_sign = mean(sign(diffs) == sign(point)), B = B, records = n)
}

# ---- experiment log (spec 5B): everything tried on this project ----------------------------------------------------------------
results_log <- function(cfg, root) {
  proj <- cfg$project$name %||% "project"; out <- list()
  for (f in list.files(design_dir(cfg, root), pattern = "_v[0-9]+\\.yml$", full.names = TRUE)) { b <- tryCatch(yaml::read_yaml(f), error = function(e) NULL); if (is.null(b)) next
    out[[length(out) + 1L]] <- data.table(kind = "design saved", what = sub("\\.yml$", "", basename(f)), rows = length(b$rows), split = "-", policy = b$policy %||% NA_character_, date = b$saved %||% NA_character_, where = f) }
  for (i in seq_len(nrow(ds <- results_designs(cfg, root)))) for (r in sort(list.dirs(file.path(root, "runs", "design", proj, ds$design_key[i]), recursive = FALSE))) {
    s <- tryCatch(jsonlite::read_json(file.path(r, "summary.json"), simplifyVector = TRUE), error = function(e) NULL); if (is.null(s)) next
    out[[length(out) + 1L]] <- data.table(kind = "design run", what = ds$design_key[i], rows = NROW(s$table), split = "dev", policy = s$policy %||% NA_character_,
                                          date = format(as.POSIXct(substr(basename(r), 1, 15), format = "%Y%m%d_%H%M%S"), "%Y-%m-%d %H:%M:%S"), where = r) }
  for (f in Sys.glob(file.path(root, "runs", "search", proj, "*", "*", "summary.json"))) { s <- tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) NULL); if (is.null(s)) next
    out[[length(out) + 1L]] <- data.table(kind = "automatic search", what = s$name %||% basename(dirname(dirname(f))), rows = s$space$candidates %||% NA_integer_, split = "dev",
                                          policy = s$policy %||% NA_character_, date = format(as.POSIXct(substr(basename(dirname(f)), 1, 15), format = "%Y%m%d_%H%M%S"), "%Y-%m-%d %H:%M:%S"), where = dirname(f)) }
  pr <- design_promotions(cfg, root)
  for (k in seq_len(nrow(pr))) out[[length(out) + 1L]] <- data.table(kind = "promotion", what = pr$canonical[k], rows = 1L, split = "test", policy = pr$policy[k], date = pr$date[k], where = pr$run_dir[k])
  for (f in Sys.glob(file.path(root, "reports", "out", "production", "*", "MANIFEST.json"))) { m <- tryCatch(jsonlite::read_json(f), error = function(e) NULL)
    if (is.null(m) || !m$promotion %in% basename(pr$run_dir)) next                      # this project's promotions only
    out[[length(out) + 1L]] <- data.table(kind = "production export", what = m$row %||% m$method, rows = 1L, split = "test", policy = pr$policy[match(m$promotion, basename(pr$run_dir))], date = m$created, where = dirname(f)) }
  for (f in Sys.glob(file.path(population_dir(cfg, root), "*", "population.json"))) { j <- tryCatch(jsonlite::read_json(f), error = function(e) NULL); if (is.null(j)) next   # task 15 part A2
    out[[length(out) + 1L]] <- data.table(kind = "population scoring", what = paste0(j$source$text %||% j$source$method, if (identical(j$source$kind, "dev fit")) " [dev fit]" else ""), rows = 1L,
                                          split = "population", policy = j$policy %||% NA_character_, date = j$date, where = dirname(f)) }
  x <- rbindlist(out, fill = TRUE); if (!nrow(x)) return(data.table(kind = character(), what = character(), rows = integer(), split = character(), policy = character(), date = character(), where = character()))
  x[order(date, decreasing = TRUE)]
}

# ---- the promotion job (one background job; the reason is logged with every lockbox access) -----------------------------------
# resume_dirs (task 16 part B, Resume): the run folders the interrupted job noted. Rows promoted before are found again by
# design_promote_row (shown, not counted again); the interrupted row's unfinished run folder is resumed under its run id.
results_promote_job <- function(root, design_path, rows, reason, cfg_path = NULL, cfg = NULL, engine_root = root, resume_dirs = NULL) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); invisible(plugins_load(engine_root)); out <- list()
  open_runs <- Filter(function(d) dir.exists(d) && file.exists(file.path(d, "run_meta.json")) && !file.exists(file.path(d, "summary.json")), as.character(resume_dirs %||% character()))
  for (k in seq_along(rows)) { job_progress(stage = sprintf("promotion %d/%d: row %d", k, length(rows), rows[k]), progress = (k - 1) / length(rows))
    rr <- if (length(open_runs)) open_runs[[length(open_runs)]] else NULL      # the last unfinished run: the row that was running
    r <- tryCatch(design_promote_row(cfg, root, design_path, rows[k], reason, resume_run = rr), error = function(e) list(error = conditionMessage(e)))
    if (!is.null(rr) && identical(r$run_dir, rr)) open_runs <- open_runs[-length(open_runs)]
    cat(sprintf("row %d: %s\n", rows[k], if (!is.null(r$error)) paste("REFUSED/FAILED:", r$error) else if (isTRUE(r$reused)) paste("earlier promotion", r$run_id, "shown, not counted again") else paste("promoted ->", r$run_dir)))
    out[[k]] <- r }
  job_progress(stage = "promotions done", progress = 1); invisible(out)
}

# ---- routing (spec 5B, part B): one threshold on the calibrated score of a row ----------------------------------------------
# share auto-coded (weighted), the EXPECTED error in the auto part (1 - mean calibrated score there) and the MEASURED error on
# the evaluation records, records to manual coding in the population the evaluation set represents (dev: its records;
# test subsample: the sum of its weights). With per-class thresholds (a dev row's routing$thresholds) a record is auto-coded
# when its score reaches the threshold of its predicted class (as fitted on all of dev).
results_routing <- function(ev, t, thresholds = NULL) {
  d <- ev[!is.na(p)]; if (!nrow(d)) return(NULL); W <- sum(d$weight)
  th <- if (!is.null(thresholds) && nrow(thresholds)) { x <- thresholds$threshold[match(d$pred1, thresholds$class)]; x[is.na(x)] <- t; x } else rep(t, nrow(d))
  a <- !is.na(d$pred1) & d$p >= th; wa <- sum(d$weight[a])
  list(threshold = t, per_class = !is.null(thresholds), coverage = wa / W, auto_records = wa, auto_n = sum(a), manual_records = W - wa, population = W,
       expected_error = if (wa > 0) 1 - sum(d$weight[a] * d$p[a]) / wa else NA_real_, measured_error = if (wa > 0) 1 - sum(d$weight[a] * d$hit1[a]) / wa else NA_real_)
}
# a dev row's per-class thresholds (fitted on all of dev by design_routing; NULL when the row has none)
results_row_thresholds <- function(run_dir, row) {
  f <- file.path(run_dir, sprintf("row%02d", row), "result.json"); if (!file.exists(f)) return(NULL)
  r <- tryCatch(jsonlite::read_json(f, simplifyVector = TRUE)$routing, error = function(e) NULL); th <- r$thresholds
  if (is.null(th) || !length(th)) return(NULL); th <- as.data.table(th); if (!all(c("class", "threshold") %in% names(th))) return(NULL)
  th[, threshold := suppressWarnings(as.numeric(threshold))][is.finite(threshold)]
}

# ---- the two curves (bouwplan §7: every headline figure that summarises a curve is also shown as a curve) -----------------
# curves: a named list (row label -> evaluation table); the GUI draws them interactively, the report statically
# the legend stands below the axis title, never over the lines (task 17 part E): as many columns as fit, a long row text is cut
.legend_plan <- function(labels, cex = 0.8) {
  if (!length(labels)) return(list(lines = 0, labels = labels, ncol = 1L, cex = cex))
  w <- graphics::par("fin")[1]; ch <- 0.6 * graphics::par("cin")[1] * cex; k <- max(12L, as.integer((w - 0.6) / ch))
  labels <- ifelse(nchar(labels) > k, paste0(substr(labels, 1L, k - 1L), "\u2026"), labels)
  nc <- min(length(labels), max(1L, as.integer((w - 0.1) / (max(nchar(labels)) * ch + 0.5))))
  list(lines = ceiling(length(labels) / nc) * cex * 1.15 + 0.6, labels = labels, ncol = nc, cex = cex)
}
# returns where it stands, as shares of the figure (from below): its top and bottom, and the bottom of the plot area
.legend_below <- function(p, cols) {
  mai <- graphics::par("mai")[1]; fin <- graphics::par("fin")[2]; top <- (mai - 3.9 * graphics::par("csi")) / fin
  r <- graphics::legend(graphics::grconvertX(0.02, "nfc"), graphics::grconvertY(top, "nfc"), legend = p$labels, col = cols[seq_along(p$labels)], lwd = 2, bty = "n", cex = p$cex,
                        ncol = p$ncol, xpd = NA, xjust = 0, yjust = 1, seg.len = 1.4, x.intersp = 0.6, y.intersp = 1)$rect
  list(top = top, bottom = graphics::grconvertY(r$top - r$h, "user", "nfc"), right = graphics::grconvertX(r$left + r$w, "user", "nfc"), plot_bottom = mai / fin)
}
results_plot_topk <- function(curves, lang = NULL, kmax = 10L) {
  cv <- lapply(curves, results_topk_curve, kmax = kmax); cv <- cv[vapply(cv, nrow, 0L) > 0L]
  lg <- .legend_plan(names(cv)); graphics::par(mar = c(4 + lg$lines, 4, 1, 1)); cols <- grDevices::hcl.colors(max(3L, length(cv)), "Dark 3")
  graphics::plot(NA, xlim = c(1, kmax), ylim = c(0, 1), xlab = i18n("results.ax_k", lang = lang), ylab = i18n("results.ax_topk", lang = lang), xaxt = "n")
  graphics::axis(1, at = seq_len(kmax)); graphics::grid(col = "grey90")
  for (i in seq_along(cv)) graphics::lines(cv[[i]]$k, cv[[i]]$accuracy, type = "b", pch = 19, cex = 0.6, lwd = 2, col = cols[i])
  if (length(cv)) attr(cv, "legend") <- .legend_below(lg, cols)
  invisible(cv)
}
results_plot_coverage <- function(curves, lang = NULL, marker = NULL) {
  cv <- lapply(curves, function(ev) { d <- ev[!is.na(p)]; if (!nrow(d)) NULL else coverage_curve(d$p, d$hit1, d$weight)$curve }); cv <- Filter(Negate(is.null), cv)
  lg <- .legend_plan(names(cv)); graphics::par(mar = c(4 + lg$lines, 4, 1, 1)); cols <- grDevices::hcl.colors(max(3L, length(cv)), "Dark 3")
  graphics::plot(NA, xlim = c(0, 1), ylim = c(0.3, 1), xlab = i18n("results.ax_coverage", lang = lang), ylab = i18n("results.ax_accuracy", lang = lang))
  graphics::grid(col = "grey90"); graphics::abline(h = c(0.95, 0.90), lty = c(2, 3), col = "grey40")
  for (i in seq_along(cv)) graphics::lines(cv[[i]]$coverage, cv[[i]]$accuracy, lwd = 2, col = cols[i])
  if (!is.null(marker) && !is.na(marker$coverage)) graphics::points(marker$coverage, 1 - marker$measured_error, pch = 21, bg = "white", cex = 1.6, lwd = 2)
  if (length(cv)) attr(cv, "legend") <- .legend_below(lg, cols)
  invisible(cv)
}

# ---- the aggregate block of a row (R/aggregate.R), cached in the row folder ----------------------------------------------------
# dev row: dev halves; promoted row: the matrix from its dev evaluation applied to its test subsample (reviewer decision 3)
results_aggregate <- function(cfg, root, run_dir, r, B = AGG_B) {
  rd <- file.path(run_dir, sprintf("row%02d", r$row)); dev <- results_row_eval(run_dir, r$row)
  if (is.null(dev)) stop("AGGREGATE: this run has no stored evaluation table (run the design again)", call. = FALSE)
  promoted <- !is.na(r$promoted_run %||% NA)
  key <- digest::digest(list(nrow(dev), sum(dev$hit1), if (promoted) r$promoted_run, B, "agg2")); cf <- file.path(rd, "aggregate.rds")
  if (file.exists(cf)) { x <- tryCatch(readRDS(cf), error = function(e) NULL); if (identical(x$key, key)) return(x$value) }
  sm <- tryCatch(jsonlite::read_json(file.path(run_dir, "summary.json"), simplifyVector = TRUE), error = function(e) NULL)
  v <- if (promoted) { te <- results_test_eval(r$promoted_run); vd <- jsonlite::read_json(file.path(r$promoted_run, "eval_metrics.json"), simplifyVector = TRUE)$overall$valid_divisions
    aggregate_promoted(dev[true %in% vd], te[true %in% vd], classes = vd, B = B) }
    else aggregate_dev_halves(dev, cfg, root, classes = sm$valid %||% NULL, B = B)
  tryCatch(saveRDS(list(key = key, value = v), cf), error = function(e) NULL); v
}

# the audit batch from the routing slider (second phase), as the one background job
results_audit_job <- function(root, spec, cfg_path = NULL, cfg = NULL, engine_root = root) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); job_progress(stage = "drawing the audit batch (second phase)")
  b <- batch_from_spec(cfg, root, spec); m <- b$manifest
  cat(sprintf("batch %s: %s, %d units, second phase of %s (threshold %s)\n", m$id, m$purpose, m$size$units, m$source$run %||% "", format(spec$threshold))); invisible(m$id)
}
