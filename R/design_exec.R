# R/design_exec.R -- executing design rows (task 13 part B): building blocks fitted on the split their declaration
# names, combined by the operators of the grammar, every row returning the output contract on the documents it scores.
#
# Fit routing (v2 rule 5; the code routes this, not the user):
#   - learning methods and representations: fitted on the TRAIN core (ctx$core);
#   - stack / rerank(model): fitted on DEV and evaluated on dev by K-fold cross-fitting within dev (folds by normalised
#     text, so identical texts never straddle folds): a dev figure is never in-sample;
#   - ensemble_select: weights from OUT-OF-FOLD predictions on the train core (crossfit_run(), task 12), applied to the
#     members fitted on the full core;
#   - thresholds of conditions: fixed values of the row (a tuned threshold is a dev sweep);
#   - the test set is never an input of design_exec_row(): ctx holds the train core and the documents to score only.
# Cascades report per stage the share of the documents decided there and, when labels are given, the accuracy there.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# the executor's own declaration (v2 rule 8): every composed row needs these files and packages besides its blocks' (task 14b)
DESIGN_EXEC_DECLARES <- list(files = c("design.R", "design_exec.R"), packages = c("data.table", "digest"))
DESIGN_CV_FOLDS <- 5L
DESIGN_TIEBREAK_DELTA <- 0.1

# the execution context on DEV for a project: the train core, the dev documents (optionally a sample), the class texts
# and layers exactly as the harness attaches them (strict: a layer that differs from every stored version stops; the
# seen lock applies when a layer is used). The test file is not read.
design_ctx_dev <- function(cfg, root, sample_n = NULL, seed = cfg$run$seed %||% 1L, core_n = NULL) {
  splits_dir <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  if (!is.null(v) && !identical(v, "v1")) splits_dir <- file.path(splits_dir, "versions", v)
  train_path <- proj_path(root, cfg$paths$train)
  sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = proj_path(root, cfg$paths$test))   # ids and flags only
  excl <- cfg$eval$exclude_divisions %||% character(); valid <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$train$div2)), excl)
  rec <- proj_read_records(cfg, train_path); tt <- units_record_text(cfg, units_build(cfg, rec), proj_default_text_variant(cfg), rec)
  core <- merge(sp$train[split == "train" & div2 %in% valid], tt, by = "orgnr"); dev <- merge(sp$train[split == "dev" & div2 %in% valid], tt, by = "orgnr")
  set.seed(seed); if (!is.null(sample_n) && nrow(dev) > sample_n) dev <- dev[sort(sample(.N, sample_n))]
  if (!is.null(core_n) && nrow(core) > core_n) core <- core[sort(sample(.N, core_n))]
  ct <- build_class_text(cfg, train_path = train_path, out_path = tempfile(fileext = ".parquet")); cfg$.class_codes <- ct$class_codes
  if (proj_classification_source(cfg) != "none") {
    L <- layers_build(cfg, root, ct, train = list(docs = core[, .(doc_id = orgnr, text)], labels = core$div2))
    for (id in c("embeddings")) { e <- layer_load_stored(cfg, root, id); if (!is.null(e)) L[[id]] <- e }
    cfg$.layers <- layers_attach(cfg, root, L, strict = is.null(core_n)) }
  cfg$.valid_div <- valid; cfg$.root <- root
  cfg$.tuning <- list(docs = dev[, .(doc_id = orgnr, text)], labels = dev$div2)
  nk <- function(x) txt_lower(trimws(gsub("\\s+", " ", x)), proj_text_locale(cfg))
  list(cfg = cfg, root = root, ct = ct, cache = new.env(), rag_cache = new.env(), core = core[, .(doc_id = orgnr, text, label = div2)], docs = dev[, .(doc_id = orgnr, text)],
       truth = dev[, .(doc_id = orgnr, true_code = div2)], valid = valid,
       meta = dev[, .(doc_id = orgnr, weight = 1, seen_in_train = nk(text) %in% unique(nk(core$text)))], sample_n = sample_n, core_n = core_n)
}

# ---- one scorer: a method block with the preprocessing / layers context before it --------------------------------------
.design_scorer <- function(b, context, cfg, objective) {
  cfg$.block_args <- b$args; cfg$.tune_metric <- b$args$named$tune %||% objective
  if (identical(b$id, "cosine")) {
    bb <- b; bb$cond <- NULL                                                    # the condition belongs to the row, not to the scorer
    sig <- .design_row_signature(list(stages = c(context, list(list(branches = list(bb))))), cfg)
    if (is.null(sig) || !is.null(sig$method)) stop("DESIGN: cannot build the cosine scorer of this row", call. = FALSE)
    hit <- NA_character_
    for (id in ls(method_registry)) { r <- get_method(id)$rung
      if (!is.null(r) && all(names(r) %in% c("rep", "tok", "key", "layers", "selectable")) && identical(r$rep, sig$rep) && identical(r$tok, sig$tok) && identical(r$key, sig$key) && setequal(r$layers, sig$layers)) { hit <- id; break } }
    if (is.na(hit)) { hit <- paste0("design:", substr(digest::digest(sig), 1, 10)); if (!exists(hit, envir = method_registry)) register_layer_method(hit, paste("composed", hit), sig) }
    return(list(method = get_method(hit), id = hit, cfg = cfg))
  }
  id <- switch(b$id, majority = "M0a_majority", logreg = "M0b_tfidf_logreg", fasttext = "M3_fasttext", register = "B_register", bm25 = "B_bm25", knn = "B_knn",
               { pm <- DESIGN_BLOCKS[[b$id]]$method %||% NA_character_                      # part D3: a user-added method (plugin)
                 if (!is.na(pm) && exists(pm, envir = method_registry)) pm else stop(sprintf("DESIGN: '%s' is not built yet (%s)", b$id, DESIGN_BLOCKS[[b$id]]$part), call. = FALSE) })
  if (identical(id, "M3_fasttext") && !identical(cfg$.tune_metric, "top1"))
    stop(sprintf("TUNE: fastText's dev grid records the accuracy only; it cannot tune on '%s'", cfg$.tune_metric), call. = FALSE)
  if (b$id %in% c("bm25", "knn")) { sig <- .design_row_signature(list(stages = c(context, list(list(branches = list(list(id = "cosine", kind = "method", args = list(positional = character(), named = list()), layers = character(), cond = NULL)))))), cfg)
    cfg$.block_spec <- sig %||% list(rep = "one_vector", tok = "word", key = "default", layers = "titles") }
  list(method = get_method(id), id = id, cfg = cfg)
}
# a scorer's prediction on the documents is cached in ctx$cache (one fit per scorer, arguments and tuning metric within
# a context), so the members of several rows and the steps of cascades are fitted once; a cascade's second step is
# predicted on all documents and the routed ones are taken (a document's prediction does not depend on the others)
.design_fit_predict <- function(sc, ctx, docs, top_k = 10L) {
  key <- digest::digest(list(sc$id, sc$cfg$.block_args, sc$cfg$.tune_metric, sc$cfg$.block_spec, docs$doc_id, top_k))
  if (!is.null(ctx$cache) && exists(key, envir = ctx$cache)) { r <- get(key, envir = ctx$cache); r$cached <- TRUE; return(r) }
  r <- .design_fit_predict_now(sc, ctx, docs, top_k); if (!is.null(ctx$cache)) assign(key, r, envir = ctx$cache); r
}
# task 14 part A (promotion): with ctx$models (an environment) a scorer's fitted model is kept there and reused for other
# documents (fit on the train core once, then dev, then the test set); without it (every dev run) nothing changes.
.design_model_key <- function(sc) digest::digest(list(sc$id, sc$cfg$.block_args, sc$cfg$.tune_metric, sc$cfg$.block_spec))
.design_fit_predict_now <- function(sc, ctx, docs, top_k = 10L) {
  t0 <- proc.time()[["elapsed"]]; mk <- .design_model_key(sc); m <- if (!is.null(ctx$models)) ctx$models[[mk]] else NULL; now <- is.null(m)
  if (now) m <- sc$method$fit(ctx$core[, .(doc_id, text)], ctx$core$label, ctx$ct$class_text, sc$cfg)
  t1 <- proc.time()[["elapsed"]]; p <- predict_units(sc$method, m, docs, top_k = top_k)
  if (!is.null(ctx$models)) { if (now) assign(mk, m, envir = ctx$models) }                 # kept for the next documents (a promotion keeps its models)
  else ft_model_release(m, keep = isTRUE(sc$cfg$.keep_model), record_dir = ctx$row_dir)  # part D1 rule: no model left behind
  list(pred = p, model = m, fit_s = if (now) t1 - t0 else 0, predict_s = proc.time()[["elapsed"]] - t1)
}

# ---- helpers on contract tables -------------------------------------------------------------------------------------------
.top1 <- function(p, ids) { x <- p[rank == 1L]; x[match(ids, doc_id), .(doc_id = ids, code, score)] }
.rerank <- function(d) { d <- d[!is.na(code)][order(doc_id, -score, code, method = "radix")]; d[, rank := seq_len(.N), by = doc_id][] }
.fill_missing <- function(p, ids) { miss <- setdiff(ids, p$doc_id); if (length(miss)) p <- rbind(p, data.table(doc_id = miss, code = NA_character_, score = 0, rank = 1L)); p }
# CV folds within the scored documents by normalised text (identical texts in one fold)
.cv_folds <- function(cfg, docs, k = DESIGN_CV_FOLDS, seed = 1L) {
  key <- txt_lower(trimws(gsub("\\s+", " ", docs$text)), proj_text_locale(cfg)); u <- unique(key); set.seed(seed)
  f <- ((sample.int(length(u)) - 1L) %% k) + 1L; f[match(key, u)]
}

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

# ---- the top-2 tie-breaker on the neighbour map ------------------------------------------------------------------------
# When the top-2 classes of a document are neighbours (a class pair of the project's SEEN neighbour map) and the relative
# margin (s1 - s2) / s1 is below delta, the two are re-scored by tf-idf cosine against their tie-break texts -- the
# neighbours' own seen positive layers (titles + notes includes, else titles + the LLM typical descriptions and keywords)
# -- and the higher one is put first. Returns the new prediction and the counts.
design_neighbour_pairs <- function(cfg) {
  id <- if (!is.null(cfg$.layers$notes_neighbours)) "notes_neighbours" else if (!is.null(cfg$.layers$llm_neighbours)) "llm_neighbours" else NA_character_
  if (is.na(id)) stop("TIEBREAK: the project has no neighbour map (notes_neighbours from the excludes notes, or llm_neighbours)", call. = FALSE)
  p <- layer_neighbour_map(cfg, id = id); p <- unique(p[class != neighbour_class, .(a = class, b = neighbour_class)])
  attr(p, "layer") <- id; p
}
.tiebreak_texts <- function(cfg) {
  ids <- intersect(c("notes_includes", "llm_typical", "llm_keywords"), names(cfg$.layers)); ids <- if ("notes_includes" %in% ids) "notes_includes" else ids
  spec <- list(rep = "one_vector", tok = "stem", key = "default", layers = c("titles", ids)); tab <- class_texts_joined(cfg, spec)
  list(tab = tab, layers = c("titles", ids), col = paste0("text_", .rung_key(cfg, spec)))
}
design_tiebreak <- function(pred, docs, ctx, delta = DESIGN_TIEBREAK_DELTA) {
  cfg <- ctx$cfg; pairs <- design_neighbour_pairs(cfg); key <- c(paste(pairs$a, pairs$b), paste(pairs$b, pairs$a))
  p <- copy(pred); t2 <- dcast(p[rank <= 2L & !is.na(code)], doc_id ~ rank, value.var = c("code", "score"))
  if (!"code_2" %in% names(t2)) return(list(pred = pred, candidates = 0L, swapped = 0L, layer = attr(pairs, "layer")))
  t2 <- t2[!is.na(code_2) & paste(code_1, code_2) %in% key & (score_1 - score_2) / pmax(abs(score_1), 1e-12) < delta]
  if (!nrow(t2)) return(list(pred = pred, candidates = 0L, swapped = 0L, layer = attr(pairs, "layer")))
  tt <- .tiebreak_texts(cfg); m <- .cosine_fit(ctx$core[, .(doc_id, text)], tt$tab, cfg, .rung_key(cfg, list(key = "default")))
  dd <- docs[match(t2$doc_id, docs$doc_id)]
  A <- .l2_rows(transform(text2vec::create_dtm(text2vec::itoken(dd$text, tokenizer = m$tok, progressbar = FALSE), m$vectorizer), m$tfidf))
  S <- as.matrix(A %*% Matrix::t(m$B)); j1 <- match(t2$code_1, m$class_codes); j2 <- match(t2$code_2, m$class_codes)
  sw <- !is.na(j1) & !is.na(j2) & S[cbind(seq_len(nrow(S)), j2)] > S[cbind(seq_len(nrow(S)), j1)]
  ids <- t2$doc_id[sw]
  if (length(ids)) p[doc_id %in% ids & rank %in% 1:2, rank := 3L - rank][doc_id %in% ids, score := { s <- score; s[rank == 1L] <- max(s[rank <= 2L]); s[rank == 2L] <- min(s[rank <= 2L]); s }, by = doc_id]
  list(pred = p[order(match(doc_id, docs$doc_id), rank)], candidates = nrow(t2), swapped = length(ids), layer = attr(pairs, "layer"), tiebreak_layers = tt$layers)
}

# ---- one row ---------------------------------------------------------------------------------------------------------------
# row: a parsed (ok) row; returns list(pred = contract on ctx$docs, stages = per-stage table, members, timings, notes)
# `fitted` (task 14 part A, promotion): what an earlier call of this row on dev returned as $fitted (the stack / rerank
# models fitted on all of dev, the ensemble weights, prior_adjust's alpha and class weights); the row is then APPLIED to
# ctx$docs with them, nothing is fitted on the scored documents and no labels are needed. NULL = the dev behaviour.
design_exec_row <- function(row, ctx, objective = "top1", top_k = 10L, oof = NULL, fitted = NULL) {
  if (!isTRUE(row$ok)) stop("DESIGN: the row has errors: ", paste(row$errors, collapse = "; "), call. = FALSE)
  docs <- ctx$docs; ids <- docs$doc_id; context <- list(); cur <- NULL; members <- NULL; stages <- list(); notes <- list(); t0 <- proc.time()[["elapsed"]]
  fallback <- NULL                                                       # set by a RAG step: the prediction "with fallback to the previous step"
  owner <- integer(length(ids))                                           # the stage (row of `stages`) that decides each document
  fit_out <- list(comb = list(), ensemble = list(), prior = list())       # what this call fitted on dev (for a later apply)
  fk <- function(i) as.character(i)
  need_fit <- function(what, i) { x <- fitted[[what]][[fk(i)]]; if (!is.null(fitted) && is.null(x)) stop(sprintf("DESIGN: applying the row needs the %s fitted on dev for step %d", what, i), call. = FALSE); x }
  own <- function(sel = rep(TRUE, length(ids))) owner[sel] <<- length(stages)
  lab <- ctx$truth
  acc_of <- function(p, sub) { if (is.null(lab) || !length(sub)) return(NA_real_); x <- .top1(p, sub); y <- lab$true_code[match(sub, lab$doc_id)]; mean(!is.na(x$code) & x$code == y) }
  for (i in seq_along(row$stages)) { s <- row$stages[[i]]; k <- vapply(s$branches, `[[`, "", "kind")
    if (all(k %in% c("preprocessing", "representation", "layers"))) { context <- c(context, list(s)); next }
    if (length(s$branches) > 1L) {                                          # parallel: every branch on all documents
      members <- lapply(s$branches, function(b) { sc <- .design_scorer(b, context, ctx$cfg, objective); r <- .design_fit_predict(sc, ctx, docs, top_k)
        stages[[length(stages) + 1L]] <<- data.table(stage = i, block = b$id, method = sc$id, role = "member", docs = length(ids), share = 1, accuracy = acc_of(r$pred, ids), fit_s = r$fit_s, predict_s = r$predict_s)
        pr <- copy(r$pred); pr[, member := sc$id]; pr })
      next }
    b <- s$branches[[1]]
    if (identical(b$kind, "combiner")) {
      if (is.null(members)) stop("DESIGN: a combiner without members", call. = FALSE)
      mem <- lapply(members, function(p) p[, .(doc_id, code, score, rank)]); tc <- proc.time()[["elapsed"]]
      cur <- switch(b$id,
        vote = comb_vote(mem, ids), rrf = comb_rrf(mem, ids),
        stack = { r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs, fit = need_fit("comb", i)); fit_out$comb[[fk(i)]] <- r$fit
                  notes$stack <- if (is.null(fitted)) list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features) else list(fitted_on = "all of dev (applied)"); r$pred },
        rerank = { if ("llm" %in% b$args$positional) stop("DESIGN: rerank(llm) is part C (LLM calls; needs an estimate and permission)", call. = FALSE)
                   pri <- prop.table(table(ctx$core$label)); pri <- stats::setNames(as.numeric(pri), names(pri))
                   r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs, rich = TRUE, prior = pri, fit = need_fit("comb", i)); fit_out$comb[[fk(i)]] <- r$fit
                   notes$rerank <- if (is.null(fitted)) list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features) else list(fitted_on = "all of dev (applied)"); r$pred },
        ensemble_select = { ew <- need_fit("ensemble", i)
                   if (is.null(ew)) { if (is.null(oof)) stop("DESIGN: ensemble_select needs out-of-fold member predictions on the train core (oof = design_oof(...))", call. = FALSE)
                     ew <- ensemble_weights(oof$pred, oof$labels, ctx$valid, objective) }
                   fit_out$ensemble[[fk(i)]] <- ew; notes$ensemble_select <- c(ew, list(fitted_on = "out-of-fold (train core cross-fit)", members = vapply(members, function(p) p$member[1], "")))
                   comb_weighted(mem, ids, ew$weights) })
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = b$id, role = "combiner", docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = proc.time()[["elapsed"]] - tc, predict_s = 0)
      own(); members <- NULL; next }
    if (identical(b$id, "tiebreak")) { tb <- design_tiebreak(cur, docs, ctx, as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA)); cur <- tb$pred
      notes$tiebreak <- list(candidates = tb$candidates, swapped = tb$swapped, layer = tb$layer, tiebreak_layers = tb$tiebreak_layers %||% NA_character_, delta = as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA))
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = "tiebreak", method = tb$layer, role = "tiebreak", docs = tb$candidates, share = tb$candidates / length(ids), accuracy = acc_of(cur, ids), fit_s = 0, predict_s = 0); next }
    if (identical(b$id, "prior_adjust")) { fp <- need_fit("prior", i)
      pa <- design_prior_adjust(cur, ctx, ids, alpha = fp$alpha %||% b$args$named$alpha, objective = objective, w = fp$w); cur <- pa$pred; notes$prior_adjust <- pa$notes
      fit_out$prior[[fk(i)]] <- list(alpha = pa$notes$alpha, w = pa$w)
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = "prior_adjust", method = sprintf("alpha %s", format(pa$notes$alpha)), role = "post step", docs = length(ids), share = 1,
                                                  accuracy = acc_of(cur, ids), fit_s = 0, predict_s = 0); next }
    if (identical(b$id, "rag")) {
      # part D rule: a RAG row stores the previous step's predictions in its run folder; a rerun of that folder reads them
      # (so the shortlist, the prompts and the cache hits are identical)
      if (!is.null(ctx$row_dir) && !is.null(cur)) { pf <- file.path(ctx$row_dir, sprintf("previous_step_s%02d.parquet", i))
        if (file.exists(pf) && !isFALSE(ctx$reuse_previous)) { cur <- as.data.table(arrow::read_parquet(pf)); notes$previous_step <- list(file = basename(pf), reused = TRUE) }
        else { arrow::write_parquet(cur[, .(doc_id, code, score, rank)], pf); notes$previous_step <- list(file = basename(pf), reused = FALSE) } }
      rg <- design_rag_step(b, cur, ctx, ids)
      cur <- rg$pred; fallback <- rg$fallback; notes$rag <- rg$notes
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = "rag", method = paste0("llm:", rg$notes$cost$model), role = rg$role, docs = length(rg$route),
                                                  share = length(rg$route) / length(ids), accuracy = acc_of(cur, rg$route), candidate_recall = rg$notes$candidate_recall,
                                                  fit_s = 0, predict_s = rg$notes$cost$seconds); own(ids %in% rg$route); next }
    sc <- .design_scorer(b, context, ctx$cfg, objective); cd <- b$cond
    if (is.null(cur)) { r <- .design_fit_predict(sc, ctx, docs, top_k); cur <- r$pred
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = "first", docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = r$fit_s, predict_s = r$predict_s); own(); next }
    t1 <- .top1(cur, ids)
    if (identical(cd$type, "top")) {                                        # shortlist: B ranks only the previous step's top k
      r <- .design_fit_predict(sc, ctx, docs, top_k = 10000L); keep <- cur[rank <= cd$k & !is.na(code), .(doc_id, code)]
      nb <- merge(r$pred[, .(doc_id, code, score)], keep, by = c("doc_id", "code")); cur <- .fill_missing(.rerank(nb), ids)
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = sprintf("shortlist top %d", cd$k), docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = r$fit_s, predict_s = r$predict_s); own(); next }
    route <- if (identical(cd$type, "below")) t1$doc_id[is.na(t1$code) | t1$score < cd$t] else t1$doc_id[is.na(t1$code)]
    if (length(route)) { r <- .design_fit_predict(sc, ctx, docs, top_k); cur <- rbind(cur[!doc_id %in% route], r$pred[doc_id %in% route])[order(match(doc_id, ids), rank)] }
    else r <- list(fit_s = 0, predict_s = 0, pred = cur[0])
    stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = sprintf("cascade (%s)", if (identical(cd$type, "below")) paste("<", cd$t) else "not found"),
                                                docs = length(route), share = length(route) / length(ids), accuracy = acc_of(cur, route), fit_s = r$fit_s, predict_s = r$predict_s); own(ids %in% route) }
  if (!is.null(fallback) && !identical(row$stages[[length(row$stages)]]$branches[[1]]$id, "rag")) { notes$rag$fallback_note <- "steps after RAG: no fallback figure"; fallback <- NULL }
  # per stage: the documents it DECIDES in the end (a cascade stage keeps what no later stage takes), share and accuracy there
  st <- rbindlist(stages, fill = TRUE); st[, `:=`(sid = seq_len(.N), reaches = docs, reaches_share = share)]
  for (j in st$sid[!st$role %in% c("member", "tiebreak", "post step")]) { sel <- ids[owner == j]
    set(st, j, "docs", length(sel)); set(st, j, "share", length(sel) / length(ids)); set(st, j, "accuracy", acc_of(cur, sel)) }
  list(pred = cur[, .(doc_id, code, score, rank)], pred_fallback = fallback, stages = st, notes = notes, owner = data.table(doc_id = ids, sid = owner),
       seconds = proc.time()[["elapsed"]] - t0, fitted = fit_out)
}

# out-of-fold predictions of the parallel members of a row on the train core (for ensemble_select): crossfit_run() of
# each member (folds by unit), restricted to a core sample of `core_n` records when given
design_oof <- function(row, ctx, folds = 2L, core_n = 20000L, objective = "top1") {
  par <- Filter(function(s) length(s$branches) > 1L, row$stages); if (!length(par)) stop("DESIGN: no parallel members", call. = FALSE)
  ctxs <- Filter(function(s) all(vapply(s$branches, `[[`, "", "kind") %in% c("preprocessing", "representation", "layers")), row$stages)
  ms <- lapply(par[[1]]$branches, function(b) .design_scorer(b, ctxs, ctx$cfg, objective)$id)
  cf <- lapply(ms, function(id) crossfit_run(ctx$cfg, ctx$root, id, folds = folds, seed = ctx$cfg$run$seed %||% 1L, sample_n = core_n))
  ids <- Reduce(intersect, lapply(cf, function(x) unique(x$scores$doc_id)))
  lab <- ctx$core[, .(doc_id, true_code = label)]
  list(pred = lapply(cf, function(x) x$scores[doc_id %in% ids, .(doc_id, code, score, rank)]), labels = unique(lab[doc_id %in% ids]), members = ms, dirs = vapply(cf, `[[`, "", "dir"))
}

# ---- the RAG step (part C) -------------------------------------------------------------------------------------------------
# Which documents reach the LLM: all (RAG first, or a shortlist edge (top k)), or the routed ones of a cascade (< t /
# not found). Candidates = the previous step's top k (default 10) + the example classes (rag_plan). The headline
# prediction: the chosen code at rank 1 with its token probability (1 when the logprobs are missing; counted), then the
# other candidates in the previous step's order with vanishing scores (top-k = the shortlist's recall); "none" and every
# failure = no prediction. The fallback prediction keeps the previous step's prediction where RAG gave none.
design_rag_step <- function(b, cur, ctx, ids) {
  cd <- b$cond; k <- if (identical(cd$type, "top")) cd$k else RAG_K
  if (is.null(cur)) { route <- ids; topk <- NULL; role <- "rag (first step)"; kept <- NULL }
  else { t1 <- .top1(cur, ids)
    route <- if (is.null(cd) || identical(cd$type, "top")) ids else if (identical(cd$type, "below")) t1$doc_id[is.na(t1$code) | t1$score < cd$t] else t1$doc_id[is.na(t1$code)]
    tk <- cur[doc_id %in% route & !is.na(code) & rank <= k][order(doc_id, rank)]; topk <- split(tk$code, tk$doc_id)
    role <- if (is.null(cd) || identical(cd$type, "top")) sprintf("rag (top %d)", k) else sprintf("cascade rag (%s)", if (identical(cd$type, "below")) paste("<", cd$t) else "not found")
    kept <- if (!is.null(cd) && !identical(cd$type, "top")) 1 - length(route) / length(ids) else NULL }
  pcfg <- ctx$pcfg %||% llm_resolve(ctx$cfg); cdir <- ctx$llm_cache_dir %||% .rater_cache_dir()
  plan <- rag_plan(ctx, ctx$docs[doc_id %in% route][order(match(doc_id, route))], topk, pcfg, cache_dir = cdir); est <- rag_estimate(plan, pcfg)
  if (is.function(ctx$on_rag_estimate)) ctx$on_rag_estimate(est, plan)
  # all or nothing (C3c): a step that needs more fresh calls than the budget leaves makes no call at all
  if (isTRUE(ctx$rag_all_or_nothing) && !is.null(ctx$llm_guard)) { left <- ctx$llm_budget_calls - ctx$llm_guard$used()[["calls"]]
    if (est$calls > left) stop(sprintf("LLM BUDGET (all or nothing): this RAG step needs %d fresh calls, the budget leaves %d -- no call made", est$calls, left), call. = FALSE) }
  res <- rag_run(ctx, plan, pcfg, chat = ctx$chat, guard = ctx$llm_guard, cache_dir = cdir)
  coded <- res[outcome == "coded"]
  rest <- rbindlist(lapply(seq_len(nrow(coded)), function(j) { d <- coded$doc_id[j]; ord <- topk[[d]] %||% plan$cands[[match(d, plan$doc_id)]]
    o <- setdiff(unique(c(ord, plan$cands[[match(d, plan$doc_id)]])), coded$code[j]); if (!length(o)) return(NULL)
    data.table(doc_id = d, code = o, score = 1e-6 * rev(seq_along(o)) / length(o), rank = seq_along(o) + 1L) }), fill = TRUE)
  if (!nrow(rest)) rest <- data.table(doc_id = character(), code = character(), score = numeric(), rank = integer())
  sc_col <- c(prob = "conf", margin = "margin", self = "self_conf")[[ctx$rag_score %||% RAG_DEFAULT_SCORE]]          # C3: which score is the confidence signal
  sv <- coded[[sc_col]]
  pr <- rbind(coded[, .(doc_id, code, score = ifelse(is.na(sv), 1, sv), rank = 1L)], rest,
              data.table(doc_id = res[outcome != "coded"]$doc_id, code = NA_character_, score = 0, rank = 1L))
  base <- if (is.null(cur)) NULL else cur[!doc_id %in% route]
  head <- rbind(base, pr)[order(match(doc_id, ids), rank)]
  fb_ids <- res[outcome != "coded"]$doc_id
  fallback <- if (is.null(cur)) head else rbind(head[!doc_id %in% fb_ids], cur[doc_id %in% fb_ids])[order(match(doc_id, ids), rank)]
  rec <- if (!is.null(ctx$truth) && nrow(plan)) { y <- ctx$truth$true_code[match(plan$doc_id, ctx$truth$doc_id)]; mean(mapply(function(c, t) t %in% c, plan$cands, y)) } else NA_real_
  cost <- rag_cost(res, pcfg, est)
  if (!is.null(ctx$truth) && nrow(res)) res[, `:=`(true_code = ctx$truth$true_code[match(doc_id, ctx$truth$doc_id)])][, correct := !is.na(code) & code == true_code]
  if (nrow(res)) res[, candidates := vapply(plan$cands[match(doc_id, plan$doc_id)], paste, "", collapse = ";")]      # the prompt is fixed by the candidate set (+ examples)
  list(pred = head, fallback = fallback, route = route, role = role, kept_share = kept,
       notes = list(cost = cost, candidate_recall = rec, candidates_mean = mean(lengths(plan$cands)), examples_mean = mean(plan$n_examples),
                    cand_source = as.list(table(plan$cand_source)), outcomes = as.list(table(res$outcome)), per_call = res, reference_set = rag_reference_index(ctx)$set,
                    prompt = RAG_PROMPT, score = ctx$rag_score %||% RAG_DEFAULT_SCORE, contamination = RAG_CONTAMINATION, policy = ctx$cfg$policy$information %||% NA_character_))
}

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
