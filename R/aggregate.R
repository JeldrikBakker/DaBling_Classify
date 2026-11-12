# R/aggregate.R -- the aggregate block of screen 5 (task 14 part B; spec 5B): the statistical-office level of quality.
#
# A classifier that is right on 75 % of the records can still bias the TOTALS: if class a is confused into class b more
# often than the other way round, the predicted share of b is too high. For a row this block reports, per class, the
# true share, the naive (predicted) share and the misclassification bias (naive - true), and CORRECTED shares that use a
# confusion matrix estimated on a labelled calibration sample:
#
#   calibration estimator (primary; reviewer decision 3):  p_hat_i = sum_j P(true = i | pred = j) * q_j
#   matrix inversion      (secondary):                     q = M' p  ->  p_hat = solve(M', q),  M_ij = P(pred = j | true = i)
#
# with q the predicted shares on the TARGET set. The calibration estimator is always a distribution (non-negative, sums
# to 1); the inversion estimator is unbiased under a stable M but can give negative shares (reported, never clipped) and
# is not computable when M is singular (reported as such). Both carry a percentile bootstrap CI that resamples the
# calibration sample (the matrix) and the target sample (the predicted shares).
#
# The matrix must be estimated on a sample OTHER than the target: on the target itself the calibration estimator
# reproduces the true shares exactly, which validates nothing. Hence (reviewer decision 3): dev rows -- the matrix from one
# half of dev applied to the other half, one direction reported, the other as a check -- never averaged (halves by text unit when the unit table is there); promoted rows --
# the matrix from the row's dev predictions applied to its test subsample (weighted). The PRODUCTION version is the audit
# variant: the matrix from a round's blind audit sample (weighted by its inclusion probabilities) corrects the totals of
# the auto-coded part (aggregate_from_audit()). Records without a prediction form their own column "(none)" in the
# calibration estimator; the inversion estimator is computed on the classes only (the "(none)" mass is reported).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

AGG_NONE <- "(none)"; AGG_B <- 1000L; AGG_SEED <- 1L

.agg_wshare <- function(x, w, levels) { s <- tapply(w, factor(x, levels = levels), sum); s[is.na(s)] <- 0; s / sum(w) }
# the weighted counts N[true, pred] (pred columns = classes + "(none)")
.agg_counts <- function(true, pred, w, classes) {
  pred <- ifelse(is.na(pred) | !pred %in% classes, AGG_NONE, pred)
  N <- tapply(w, list(factor(true, levels = classes), factor(pred, levels = c(classes, AGG_NONE))), sum); N[is.na(N)] <- 0; N }
# the two estimators for one calibration matrix N and target predicted shares q (over classes + "(none)")
.agg_estimate <- function(N, q, classes) {
  cs <- colSums(N); R <- sweep(N, 2, pmax(cs, .Machine$double.xmin), "/")
  # a predicted class that never occurs in the calibration sample: its mass cannot be redistributed -> kept on itself (counted)
  miss <- which(cs <= 0 & q > 0); for (j in miss) { R[, j] <- 0; if (j <= length(classes)) R[j, j] <- 1 }
  p_cal <- as.numeric(R %*% q); names(p_cal) <- classes
  if (q[length(q)] > 0 && cs[length(cs)] <= 0) p_cal <- p_cal / sum(p_cal)                    # "(none)" never seen in calibration: renormalised
  K <- length(classes); M <- N[, seq_len(K), drop = FALSE]; rs <- rowSums(M)
  inv <- if (any(rs <= 0)) NULL else tryCatch({ Mt <- t(sweep(M, 1, rs, "/")); qc <- q[seq_len(K)] / sum(q[seq_len(K)]); x <- solve(Mt, qc); names(x) <- classes; x }, error = function(e) NULL)
  list(p_cal = p_cal, p_inv = inv, unredistributed = classes[miss[miss <= K]], none_share = unname(q[length(q)]),
       inv_reason = if (any(rs <= 0)) sprintf("not computable: %d class(es) without records in the calibration sample (M singular)", sum(rs <= 0)) else if (is.null(inv)) "not computable: M is singular" else NA_character_)
}

# calib: data.table(true, pred, w) -- a labelled sample with its predictions and weights (the matrix);
# target: data.table(pred, w[, true]) -- the set whose totals are corrected (true optional: then the bias is reported)
aggregate_correct <- function(calib, target, classes = NULL, B = AGG_B, seed = AGG_SEED, ci = TRUE) {
  classes <- classes %||% txt_sort(unique(c(calib$true, if (!is.null(target$true)) target$true)))
  N <- .agg_counts(calib$true, calib$pred, calib$w, classes); lev <- c(classes, AGG_NONE)
  tp <- ifelse(is.na(target$pred) | !target$pred %in% classes, AGG_NONE, target$pred); q <- .agg_wshare(tp, target$w, lev)
  est <- .agg_estimate(N, q, classes)
  truth <- if (!is.null(target$true)) as.numeric(.agg_wshare(target$true, target$w, classes)) else rep(NA_real_, length(classes))
  tab <- data.table(class = classes, true_share = truth, naive_share = as.numeric(q[seq_along(classes)]), corrected_cal = est$p_cal,
                    corrected_inv = if (!is.null(est$p_inv)) as.numeric(est$p_inv) else NA_real_)
  tab[, `:=`(bias_naive = naive_share - true_share, bias_cal = corrected_cal - true_share, bias_inv = corrected_inv - true_share)]
  if (isTRUE(ci) && B > 0) {
    set.seed(seed); K <- length(classes)
    cs <- split(seq_len(nrow(calib)), factor(calib$true, levels = classes)); ts <- if (!is.null(target$true)) split(seq_len(nrow(target)), target$true) else list(seq_len(nrow(target)))
    Pc <- matrix(NA_real_, B, K); Pi <- matrix(NA_real_, B, K); Pn <- matrix(NA_real_, B, K)
    for (b in seq_len(B)) {
      ic <- unlist(lapply(cs, function(ix) ix[sample.int(length(ix), length(ix), replace = TRUE)]), use.names = FALSE)
      it <- unlist(lapply(ts, function(ix) ix[sample.int(length(ix), length(ix), replace = TRUE)]), use.names = FALSE)
      Nb <- .agg_counts(calib$true[ic], calib$pred[ic], calib$w[ic], classes); qb <- .agg_wshare(tp[it], target$w[it], lev)
      e <- .agg_estimate(Nb, qb, classes); Pc[b, ] <- e$p_cal; Pn[b, ] <- qb[seq_len(K)]; if (!is.null(e$p_inv)) Pi[b, ] <- e$p_inv }
    qq <- function(M) apply(M, 2, function(v) if (all(is.na(v))) c(NA_real_, NA_real_) else stats::quantile(v, c(0.025, 0.975), na.rm = TRUE))
    a <- qq(Pc); b2 <- qq(Pi); n2 <- qq(Pn)
    tab[, `:=`(cal_lo = a[1, ], cal_hi = a[2, ], inv_lo = b2[1, ], inv_hi = b2[2, ], naive_lo = n2[1, ], naive_hi = n2[2, ])]
    inv_fail <- mean(is.na(Pi[, 1])) }
  else inv_fail <- NA_real_
  tv <- function(x) if (all(is.na(x)) || all(is.na(tab$true_share))) NA_real_ else 0.5 * sum(abs(x - tab$true_share), na.rm = TRUE)
  list(table = tab, classes = classes, tv_naive = tv(tab$naive_share), tv_cal = tv(tab$corrected_cal), tv_inv = if (is.null(est$p_inv)) NA_real_ else tv(tab$corrected_inv),
       negative_inv = if (is.null(est$p_inv)) character() else classes[est$p_inv < 0], inv_reason = est$inv_reason, inv_failed_share_boot = inv_fail,
       unredistributed = est$unredistributed, none_share = est$none_share, B = if (isTRUE(ci)) B else 0L, calib_n = nrow(calib), target_n = nrow(target))
}

# ---- the three settings ----------------------------------------------------------------------------------------------------
# a dev row: two halves of dev (by text unit when the unit table exists, else by record). The figures are those of ONE
# direction -- half 1 corrected with the matrix of half 2, compared with half 1's own true shares -- and the other direction
# is reported as a check (its total variation). The two directions are NOT averaged: together the two half-matrices
# approximately rebuild the matrix of all of dev, and an average then nearly reproduces dev's own shares (the in-sample
# identity, found on Norway: averaged TV 0.0011 against 0.017 per half).
aggregate_dev_halves <- function(ev, cfg = NULL, root = NULL, classes = NULL, B = AGG_B, seed = AGG_SEED) {
  classes <- classes %||% txt_sort(unique(ev$true)); set.seed(seed)
  u <- NULL; if (!is.null(cfg) && !is.null(root)) { mf <- file.path(units_project_dir(cfg, root), "members_train.parquet")
    if (file.exists(mf)) { m <- as.data.table(arrow::read_parquet(mf)); u <- m$unit_id[match(ev$doc_id, as.character(m$orgnr))] } }
  by_unit <- !is.null(u) && !anyNA(u); key <- if (by_unit) u else ev$doc_id; ku <- unique(key); half <- (sample.int(length(ku)) %% 2L) + 1L; h <- half[match(key, ku)]
  d <- data.table(true = ev$true, pred = ev$pred1, w = ev$weight)
  r1 <- aggregate_correct(d[h == 2L], d[h == 1L], classes, B = B, seed = seed)                 # half 1 corrected with half 2's matrix (the figures)
  r2 <- aggregate_correct(d[h == 1L], d[h == 2L], classes, B = 0L, seed = seed, ci = FALSE)    # the other direction (a check)
  c(r1, list(halves = c(half1 = r1$tv_cal, half2 = r2$tv_cal), halves_naive = c(half1 = r1$tv_naive, half2 = r2$tv_naive),
             split = if (by_unit) "text units" else "records", setting = "dev halves (half 1 corrected with the matrix of half 2)",
             inv_reason = unique(stats::na.omit(c(r1$inv_reason, r2$inv_reason))), negative_inv = unique(c(r1$negative_inv, r2$negative_inv))))
}
# a promoted row: the matrix from the row's dev evaluation (design run), applied to its test subsample (weighted)
aggregate_promoted <- function(dev_ev, test_ev, classes = NULL, B = AGG_B, seed = AGG_SEED) {
  classes <- classes %||% txt_sort(unique(c(dev_ev$true, test_ev$true)))
  r <- aggregate_correct(data.table(true = dev_ev$true, pred = dev_ev$pred1, w = dev_ev$weight), data.table(true = test_ev$true, pred = test_ev$pred1, w = test_ev$weight), classes, B = B, seed = seed)
  c(r, list(setting = "matrix from dev, applied to the test subsample (weighted)"))
}
# the production version: the matrix from a round's blind audit sample (weights = the batch's analysis weights) corrects the
# predicted totals of the auto-coded part; `target` = the auto-coded predictions with their weights (truth unknown)
aggregate_from_audit <- function(audit, target, classes = NULL, B = AGG_B, seed = AGG_SEED) {
  classes <- classes %||% txt_sort(unique(c(audit$true, stats::na.omit(target$pred))))
  r <- aggregate_correct(data.table(true = audit$true, pred = audit$pred, w = audit$w), data.table(pred = target$pred, w = target$w), classes, B = B, seed = seed)
  c(r, list(setting = "production: matrix from the audit sample (weighted), applied to the auto-coded part"))
}
# the classes with the largest |naive bias|, for the screen's one-line summary
aggregate_top_bias <- function(a, n = 2L) { t <- a$table[!is.na(bias_naive)][order(-abs(bias_naive))]; utils::head(t, n) }
