# R/design_exec_comb.R -- the combiners of the design grammar (vote, rrf, stack, rerank(model), ensemble_select), split out
# of R/design_exec.R in task 15 part B so a row needs only the files its blocks declare. The functions are unchanged; the
# step function is the combiner branch of design_exec_row() before the split, working on the row's state E.
# No side effects at source time beyond registering its step with the executor (design_step_register, R/design_exec.R).

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- combiners -------------------------------------------------------------------------------------------------------------
comb_vote <- function(members, ids) {
  M <- length(members); v <- rbindlist(lapply(members, function(p) p[rank == 1L & !is.na(code), .(doc_id, code)]))[, .(votes = .N), by = .(doc_id, code)]
  r <- comb_rrf(members, ids)[, .(doc_id, code, rrf = score)]
  d <- merge(r, v, by = c("doc_id", "code"), all.x = TRUE)[is.na(votes), votes := 0L][, score := votes / M + 1e-6 * rrf]     # ties: reciprocal rank fusion
  .fill_missing(.rerank(d[, .(doc_id, code, score)]), ids)
}
comb_rrf <- function(members, ids, k = 60) {
  d <- rbindlist(lapply(members, function(p) p[!is.na(code), .(doc_id, code, s = 1 / (k + rank))]))[, .(score = sum(s)), by = .(doc_id, code)]
  .fill_missing(.rerank(d), ids)
}
# per-candidate features over the union of the members' candidates: member scores (0 if absent), reciprocal ranks,
# how many members propose the candidate (and, for rerank(model), the class's train prior)
.comb_features <- function(members, prior = NULL) {
  M <- length(members)
  d <- unique(rbindlist(lapply(members, function(p) p[!is.na(code), .(doc_id, code)])))
  for (m in seq_len(M)) { p <- members[[m]][!is.na(code), .(doc_id, code, s = score, rr = 1 / rank)]
    d <- merge(d, p, by = c("doc_id", "code"), all.x = TRUE); setnames(d, c("s", "rr"), paste0(c("s", "rr"), m)) }
  for (cn in grep("^(s|rr)[0-9]+$", names(d), value = TRUE)) set(d, which(is.na(d[[cn]])), cn, 0)
  d[, n_prop := Reduce(`+`, lapply(seq_len(M), function(m) get(paste0("rr", m)) > 0))]
  if (!is.null(prior)) d[, prior := log(prior[code] %||% 1e-6)][is.na(prior), prior := log(1e-6)]
  d
}
.comb_fit_lr <- function(X, y) { LiblineaR::LiblineaR(data = X, target = factor(as.integer(y), levels = c(0L, 1L)), type = 0L, cost = 1, bias = 1) }
.comb_predict_lr <- function(m, X) { pr <- predict(m, X, proba = TRUE)$probabilities; pr[, "1"] }
# stack / rerank(model): a pointwise logistic model "is this candidate the true class" on the candidate features, fitted
# on DEV labels and evaluated by K-fold cross-fitting within dev; `predict_docs` (not dev) are scored by the model fitted
# on all dev documents
comb_learned <- function(members, ids, cfg, labels = NULL, docs = NULL, rich = FALSE, prior = NULL, fit = NULL) {
  d <- .comb_features(members, if (rich) prior else NULL); xc <- setdiff(names(d), c("doc_id", "code"))
  X <- as.matrix(d[, ..xc])
  if (!is.null(fit)) { d[, score := .comb_predict_lr(fit, X)]; return(list(pred = .fill_missing(.rerank(d[, .(doc_id, code, score)]), ids), fit = fit)) }
  y <- d$code == labels$true_code[match(d$doc_id, labels$doc_id)]
  fo <- .cv_folds(cfg, docs)[match(d$doc_id, docs$doc_id)]; d[, score := NA_real_]
  for (j in sort(unique(fo))) { tr <- fo != j
    if (length(unique(y[tr])) < 2L) { d[!tr, score := 0]; next }
    d[!tr, score := .comb_predict_lr(.comb_fit_lr(X[tr, , drop = FALSE], y[tr]), X[!tr, , drop = FALSE])] }
  full <- if (length(unique(y)) == 2L) .comb_fit_lr(X, y) else NULL
  list(pred = .fill_missing(.rerank(d[, .(doc_id, code, score)]), ids), fit = full, folds = DESIGN_CV_FOLDS, features = xc)
}
# ensemble selection (Caruana et al. 2004): greedy forward selection WITH replacement of members on out-of-fold
# predictions, maximising the design objective; member scores are normalised to shares per document first
.share <- function(p) { p <- p[!is.na(code)]; p[, s := score / sum(pmax(score, 0)), by = doc_id][is.na(s) | !is.finite(s), s := 0][, .(doc_id, code, s)] }
ensemble_weights <- function(oof, labels, valid, objective = "top1", rounds = 20L) {
  sh <- lapply(oof, .share); cnt <- integer(length(oof)); hist <- numeric()
  score_of <- function(w) { d <- rbindlist(lapply(which(w > 0), function(m) sh[[m]][, .(doc_id, code, s = s * w[m])]))[, .(s = sum(s)), by = .(doc_id, code)]
    top <- d[order(doc_id, -s, code, method = "radix")][, .SD[1], by = doc_id]; top <- merge(labels, top, by = "doc_id", all.x = TRUE)
    if (identical(objective, "macro_f1")) .macro_f1_vec(ifelse(is.na(top$code), "", top$code), top$true_code, valid) else mean(!is.na(top$code) & top$code == top$true_code) }
  for (r in seq_len(rounds)) { cand <- vapply(seq_along(oof), function(m) { w <- cnt; w[m] <- w[m] + 1L; score_of(w) }, 0)
    best <- which.max(cand); cnt[best] <- cnt[best] + 1L; hist <- c(hist, cand[best]) }
  list(weights = cnt / sum(cnt), counts = cnt, history = hist)
}
comb_weighted <- function(members, ids, w) {
  d <- rbindlist(lapply(which(w > 0), function(m) .share(members[[m]])[, .(doc_id, code, s = s * w[m])]))[, .(score = sum(s)), by = .(doc_id, code)]
  .fill_missing(.rerank(d), ids)
}

# ---- the combiner step: E = the row's state (design_exec_row); the code of the executor before the split, on E -----------------
.design_step_combiner <- function(b, i, E) {
  if (is.null(E$members)) stop("DESIGN: a combiner without members", call. = FALSE)
  ids <- E$ids; ctx <- E$ctx; lab <- E$lab; docs <- E$docs; fk <- E$fk; need_fit <- E$need_fit
  mem <- lapply(E$members, function(p) p[, .(doc_id, code, score, rank)]); tc <- proc.time()[["elapsed"]]
  E$cur <- switch(b$id,
    vote = comb_vote(mem, ids), rrf = comb_rrf(mem, ids),
    stack = { r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs, fit = need_fit("comb", i)); E$fit_out$comb[[fk(i)]] <- r$fit
              E$notes$stack <- if (is.null(E$fitted)) list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features) else list(fitted_on = "all of dev (applied)"); r$pred },
    rerank = { if ("llm" %in% b$args$positional) stop("DESIGN: rerank(llm) is part C (LLM calls; needs an estimate and permission)", call. = FALSE)
               pri <- prop.table(table(ctx$core$label)); pri <- stats::setNames(as.numeric(pri), names(pri))
               r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs, rich = TRUE, prior = pri, fit = need_fit("comb", i)); E$fit_out$comb[[fk(i)]] <- r$fit
               E$notes$rerank <- if (is.null(E$fitted)) list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features) else list(fitted_on = "all of dev (applied)"); r$pred },
    ensemble_select = { ew <- need_fit("ensemble", i)
               if (is.null(ew)) { if (is.null(E$oof)) stop("DESIGN: ensemble_select needs out-of-fold member predictions on the train core (oof = design_oof(...))", call. = FALSE)
                 ew <- ensemble_weights(E$oof$pred, E$oof$labels, ctx$valid, E$objective) }
               E$fit_out$ensemble[[fk(i)]] <- ew; E$notes$ensemble_select <- c(ew, list(fitted_on = "out-of-fold (train core cross-fit)", members = vapply(E$members, function(p) p$member[1], "")))
               comb_weighted(mem, ids, ew$weights) })
  E$stages[[length(E$stages) + 1L]] <- data.table(stage = i, block = b$id, method = b$id, role = "combiner", docs = length(ids), share = 1, accuracy = E$acc_of(E$cur, ids), fit_s = proc.time()[["elapsed"]] - tc, predict_s = 0)
  E$own(); E$members <- NULL
  invisible(NULL)
}
design_step_register(c("vote", "rrf", "stack", "rerank", "ensemble_select"), .design_step_combiner)
