# R/metrics.R -- point metrics from the contract table + truth (task 02 part B).
# Everything is computed from a per-document table so the bootstrap can resample cheaply.
# valid_divisions is the set of truth divisions scored (config param; default = all present).
# Every metric has an unweighted and a weighted form (subsample weights).

suppressMessages(library(data.table))

# Build the per-document evaluation table from predictions + truth + meta.
# pred: doc_id, code, score, rank ; truth: doc_id, true_code ;
# meta: doc_id, weight, seen_in_train. topk = integer vector (e.g. c(1,5,10)).
build_eval_table <- function(pred, truth, meta, topk = c(1L, 5L, 10L)) {
  setDT(pred); setDT(truth); setDT(meta)
  p <- merge(pred, truth[, .(doc_id, true = true_code)], by = "doc_id")
  top1 <- p[rank == 1L, .(doc_id, true, pred1 = code, score1 = score)]
  # hit@k: is the true code among the top-k predicted codes for this doc?
  hits <- p[, {
    codes <- code[order(rank)]
    as.list(setNames(vapply(topk, function(k) true[1] %in% codes[seq_len(min(k, .N))],
                            logical(1)), paste0("hit", topk)))
  }, by = doc_id]
  Reduce(function(a, b) merge(a, b, by = "doc_id"), list(top1, hits, meta))[]
}

# Core metric set on a per-doc table `dd`, using weight column `wcol`, over `valid`.
.metric_core <- function(dd, valid, wcol, topk = c(1L, 5L, 10L)) {
  d <- dd[true %in% valid]                      # evaluation universe = valid truth divisions
  w <- d[[wcol]]
  W <- sum(w)
  acc  <- sum(w * d$hit1) / W
  topk_acc <- setNames(vapply(topk, function(k) sum(w * d[[paste0("hit", k)]]) / W, numeric(1)),
                       paste0("top", topk))
  # per-division precision/recall/F1 with weighted support
  per <- rbindlist(lapply(valid, function(c) {
    is_pred_c <- d$pred1 %in% c                 # %in% -> FALSE for NA predictions
    tp <- sum(w[is_pred_c & d$true == c])
    pp <- sum(w[is_pred_c])                     # predicted == c
    tt <- sum(w[d$true == c])                   # truth == c (support)
    prec <- if (pp > 0) tp / pp else 0
    rec  <- if (tt > 0) tp / tt else 0
    f1   <- if (prec + rec > 0) 2 * prec * rec / (prec + rec) else 0
    data.table(division = c, precision = prec, recall = rec, f1 = f1, support = tt)
  }))
  # an empty class set (a stratum without valid classes): NA as before, without mean(NULL)'s warning (task 14 part B)
  macro_f1 <- if (nrow(per)) mean(per$f1) else NA_real_
  weighted_f1 <- if (sum(per$support) > 0) sum(per$support * per$f1) / sum(per$support) else 0
  # n = number of evaluation records: on a unit table (task 10, D-D2) each row stands for n_sample records
  list(n = if ("n_sample" %in% names(d)) sum(d$n_sample) else nrow(d), n_classes = length(valid),
       accuracy = acc, topk = as.list(topk_acc),
       macro_f1 = macro_f1, weighted_f1 = weighted_f1, per_division = per)
}

# Unweighted + weighted metric sets over the valid divisions.
compute_metrics <- function(dd, valid_divisions = NULL, topk = c(1L, 5L, 10L)) {
  valid <- valid_divisions %||% txt_sort(unique(dd$true))
  # unweighted = every evaluation record counts once; a unit row counts for its n_sample records
  dd <- copy(dd); if ("n_sample" %in% names(dd)) dd[, .w1 := n_sample] else dd[, .w1 := 1]
  list(valid_divisions = valid,
       unweighted = .metric_core(dd, valid, ".w1", topk),
       weighted   = .metric_core(dd, valid, "weight", topk))
}

# D-B1 strata: overall + seen_in_train TRUE/FALSE (macro over divisions present in stratum).
compute_metrics_strata <- function(dd, valid_divisions = NULL, topk = c(1L, 5L, 10L)) {
  base_valid <- valid_divisions %||% txt_sort(unique(dd$true))
  strat <- function(sub) {
    v <- intersect(base_valid, txt_sort(unique(sub$true)))
    compute_metrics(sub, v, topk)
  }
  list(overall = strat(dd),
       seen    = strat(dd[seen_in_train == TRUE]),
       unseen  = strat(dd[seen_in_train == FALSE]))
}

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
