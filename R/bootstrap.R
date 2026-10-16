# R/bootstrap.R -- percentile bootstrap and paired bootstrap over documents,
# stratified by true division (task 02 part B). Uses a fast vectorised weighted-metric
# so B=1000 stays cheap. Headline metrics: accuracy, top5, top10, macro_f1, weighted_f1.

suppressMessages(library(data.table))

# Fast weighted headline metrics from a per-doc table d (columns: true, pred1, weight,
# hit1/hit5/hit10). Returns a named numeric vector.
fast_weighted_metrics <- function(d, valid, topk = c(1L, 5L, 10L)) {
  w <- d$weight; W <- sum(w)
  acc <- sum(w * d$hit1) / W
  tk <- vapply(topk, function(k) sum(w * d[[paste0("hit", k)]]) / W, numeric(1))
  tp <- d[pred1 == true, .(tp = sum(weight)), by = .(c = true)]
  pp <- d[, .(pp = sum(weight)), by = .(c = pred1)]
  tt <- d[, .(tt = sum(weight)), by = .(c = true)]
  base <- data.table(c = valid)
  m <- Reduce(function(a, b) merge(a, b, by = "c", all.x = TRUE), list(base, tp, pp, tt))
  m[is.na(tp), tp := 0][is.na(pp), pp := 0][is.na(tt), tt := 0]
  m[, prec := fifelse(pp > 0, tp / pp, 0)]
  m[, rec  := fifelse(tt > 0, tp / tt, 0)]
  m[, f1   := fifelse(prec + rec > 0, 2 * prec * rec / (prec + rec), 0)]
  macro <- mean(m$f1)
  wf1 <- if (sum(m$tt) > 0) sum(m$tt * m$f1) / sum(m$tt) else 0
  setNames(c(acc, tk, macro, wf1), c("accuracy", paste0("top", topk), "macro_f1", "weighted_f1"))
}

.strat_resample_idx <- function(dd) dd[, .(i = .I[sample(.N, .N, replace = TRUE)]), by = true]$i

# Percentile bootstrap for headline weighted metrics.
bootstrap_metrics <- function(dd, valid_divisions = NULL, B = 1000L, seed = 1L,
                              topk = c(1L, 5L, 10L)) {
  valid <- valid_divisions %||% txt_sort(unique(dd$true))
  d0 <- dd[true %in% valid]
  point <- fast_weighted_metrics(d0, valid, topk)
  set.seed(seed)
  boots <- matrix(NA_real_, nrow = B, ncol = length(point),
                  dimnames = list(NULL, names(point)))
  for (b in seq_len(B)) {
    idx <- .strat_resample_idx(d0)
    boots[b, ] <- fast_weighted_metrics(d0[idx], valid, topk)
  }
  ci <- apply(boots, 2, quantile, probs = c(0.025, 0.975), na.rm = TRUE)
  lapply(names(point), function(m)
    list(metric = m, estimate = unname(point[m]),
         ci_lo = unname(ci[1, m]), ci_hi = unname(ci[2, m]))) |>
    setNames(names(point))
}

# Paired bootstrap for the difference between two methods on the SAME documents.
# dd_a, dd_b: per-doc tables for method A and B (same doc_id universe). metric: name.
paired_bootstrap <- function(dd_a, dd_b, metric = "weighted_f1", valid_divisions = NULL,
                             B = 1000L, seed = 1L, topk = c(1L, 5L, 10L)) {
  valid <- valid_divisions %||% txt_sort(unique(dd_a$true))
  a0 <- dd_a[true %in% valid]; setkey(a0, doc_id)
  b0 <- dd_b[true %in% valid]; setkey(b0, doc_id)
  stopifnot(nrow(a0) == nrow(b0))
  point <- fast_weighted_metrics(a0, valid, topk)[metric] -
           fast_weighted_metrics(b0, valid, topk)[metric]
  set.seed(seed)
  diffs <- numeric(B)
  ids_by_div <- txt_split(a0$doc_id, a0$true)
  for (bi in seq_len(B)) {
    ids <- unlist(lapply(ids_by_div, function(v) sample(v, length(v), replace = TRUE)),
                  use.names = FALSE)
    da <- a0[.(ids)]; db <- b0[.(ids)]
    diffs[bi] <- fast_weighted_metrics(da, valid, topk)[metric] -
                 fast_weighted_metrics(db, valid, topk)[metric]
  }
  ci <- quantile(diffs, c(0.025, 0.975), na.rm = TRUE)
  same_sign <- mean(sign(diffs) == sign(point))
  list(metric = metric, estimate = unname(point),
       ci_lo = unname(ci[1]), ci_hi = unname(ci[2]),
       share_same_sign = same_sign, B = B)
}

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
