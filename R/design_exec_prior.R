# R/design_exec_prior.R -- prior_adjust (task 13 part D1), split out of R/design_exec.R in task 15 part B (unchanged
# functions; the step function is the prior_adjust branch of design_exec_row() before the split).
# No side effects at source time beyond registering its step with the executor (design_step_register, R/design_exec.R).

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- prior_adjust (part D1, reviewer 2026-11-11) -----------------------------------------------------------------------------
# Scores corrected towards the gap between the predicted and the true class share: s'(c) = s(c) * (pi_train(c) /
# pi_pred(c))^alpha, pi_train = the class shares of the TRAIN core's labels (needs labels), pi_pred = the previous step's
# top-1 shares on the scored documents (no label: the documents' own predictions; +1 smoothing). alpha is a declared
# tuning parameter, tuned on dev on the design's objective (grid DESIGN_PRIOR_GRID, start 0.5): the reported dev figure is
# 2-fold cross-fitted (alpha chosen on one half, applied to the other); the alpha fitted on all of dev is the one a later
# test run uses. Predicted class shares before and after (and the true dev shares) are reported -- the aggregate block.
DESIGN_PRIOR_GRID <- c(0, 0.25, 0.5, 0.75, 1, 1.5, 2)
.prior_apply <- function(cur, w, ids, alpha) {
  if (identical(alpha, 0)) return(cur)
  # p'(c) proportional to p(c) * w(c)^alpha, renormalised over the record's candidates (the prior-shift correction): the
  # adjusted scores stay on one probability scale, also when the two cross-fitted dev halves get different alphas
  d <- copy(cur[!is.na(code)]); d[, score := pmax(score, 0) * (w[code] %||% 1)^alpha][is.na(score), score := 0]
  d[, score := { t <- sum(score); if (t > 0) score / t else score }, by = doc_id]
  .fill_missing(.rerank(d[, .(doc_id, code, score)]), ids)
}
.obj_value <- function(p, lab, valid, objective) {
  t1 <- p[rank == 1L]; y <- lab$true_code[match(t1$doc_id, lab$doc_id)]; k <- y %in% valid; pr <- ifelse(is.na(t1$code), "", t1$code)
  if (identical(objective, "macro_f1")) .macro_f1_vec(pr[k], y[k], valid) else mean(pr[k] == y[k])
}
design_prior_adjust <- function(cur, ctx, ids, alpha = NULL, objective = "top1", w = NULL) {
  if (is.null(cur)) stop("PRIOR: prior_adjust corrects the scores of the step before it: write <scorer> -> prior_adjust", call. = FALSE)
  if (identical(objective, "coverage95")) stop("TUNE: prior_adjust tunes alpha on top1 / macro_f1, not on coverage95", call. = FALSE)
  tr <- prop.table(table(ctx$core$label)); cls <- names(tr)
  t1 <- cur[rank == 1L & !is.na(code)]; pc <- table(factor(t1$code, levels = cls)); pp <- (as.numeric(pc) + 1) / (sum(pc) + length(cls))
  w <- w %||% stats::setNames(as.numeric(tr) / pp, cls)        # task 14: frozen from dev when applied to another set
  lab <- ctx$truth; valid <- ctx$valid
  shares <- function(p) { x <- p[rank == 1L & !is.na(code)]; as.list(prop.table(table(factor(x$code, levels = cls)))) }
  if (!is.null(alpha)) { a <- as.numeric(alpha); out <- .prior_apply(cur, w, ids, a); sweep <- NULL; tuned <- "fixed (row argument)"; folds_alpha <- NULL }
  else {
    if (is.null(lab)) stop("PRIOR: tuning alpha needs dev labels", call. = FALSE)
    sweep <- data.table(alpha = DESIGN_PRIOR_GRID, value = vapply(DESIGN_PRIOR_GRID, function(a) .obj_value(.prior_apply(cur, w, ids, a), lab, valid, objective), 0))
    a <- sweep$alpha[which.max(sweep$value)]                                  # all of dev: the alpha a later run uses
    f <- .cv_folds(ctx$cfg, ctx$docs[match(ids, doc_id)], 2L); out <- list(); folds_alpha <- c()
    for (j in 1:2) { tr_ids <- ids[f != j]; te_ids <- ids[f == j]
      v <- vapply(DESIGN_PRIOR_GRID, function(x) .obj_value(.prior_apply(cur[doc_id %in% tr_ids], w, tr_ids, x), lab[doc_id %in% tr_ids], valid, objective), 0)
      aj <- DESIGN_PRIOR_GRID[which.max(v)]; folds_alpha <- c(folds_alpha, aj); out[[j]] <- .prior_apply(cur[doc_id %in% te_ids], w, te_ids, aj) }
    out <- rbindlist(out)[order(match(doc_id, ids), rank)]; tuned <- sprintf("tuned on dev on %s (2-fold cross-fitted figure)", objective) }
  true_dev <- if (!is.null(lab)) as.list(prop.table(table(factor(lab$true_code[lab$doc_id %in% ids], levels = cls)))) else NULL
  tv <- function(a, b) if (is.null(b)) NA_real_ else 0.5 * sum(abs(unlist(a) - unlist(b)))
  before <- shares(cur); after <- shares(out)
  list(pred = out, w = w, notes = list(alpha = a, tuned = if (!is.null(alpha) && !is.null(ctx$applied)) "fitted on all of dev (applied)" else tuned, alpha_per_fold = folds_alpha, grid = DESIGN_PRIOR_GRID, sweep = sweep, train_prior = as.list(tr),
                                shares_before = before, shares_after = after, shares_true_dev = true_dev,
                                tv_before = tv(before, true_dev), tv_after = tv(after, true_dev)))
}

# ---- the prior_adjust step (E = the row's state; the executor's code before the split) -------------------------------------------
.design_step_prior <- function(b, i, E) {
  ids <- E$ids; fp <- E$need_fit("prior", i)
  pa <- design_prior_adjust(E$cur, E$ctx, ids, alpha = fp$alpha %||% b$args$named$alpha, objective = E$objective, w = fp$w); E$cur <- pa$pred; E$notes$prior_adjust <- pa$notes
  E$fit_out$prior[[E$fk(i)]] <- list(alpha = pa$notes$alpha, w = pa$w)
  E$stages[[length(E$stages) + 1L]] <- data.table(stage = i, block = "prior_adjust", method = sprintf("alpha %s", format(pa$notes$alpha)), role = "post step", docs = length(ids), share = 1,
                                                  accuracy = E$acc_of(E$cur, ids), fit_s = 0, predict_s = 0)
  invisible(NULL)
}
design_step_register("prior_adjust", .design_step_prior)
