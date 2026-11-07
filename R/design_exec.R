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
  list(cfg = cfg, root = root, ct = ct, cache = new.env(), core = core[, .(doc_id = orgnr, text, label = div2)], docs = dev[, .(doc_id = orgnr, text)],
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
               stop(sprintf("DESIGN: '%s' is not built yet (%s)", b$id, DESIGN_BLOCKS[[b$id]]$part), call. = FALSE))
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
.design_fit_predict_now <- function(sc, ctx, docs, top_k = 10L) {
  t0 <- proc.time()[["elapsed"]]
  m <- sc$method$fit(ctx$core[, .(doc_id, text)], ctx$core$label, ctx$ct$class_text, sc$cfg)
  t1 <- proc.time()[["elapsed"]]; p <- predict_units(sc$method, m, docs, top_k = top_k)
  list(pred = p, model = m, fit_s = t1 - t0, predict_s = proc.time()[["elapsed"]] - t1)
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
design_exec_row <- function(row, ctx, objective = "top1", top_k = 10L, oof = NULL) {
  if (!isTRUE(row$ok)) stop("DESIGN: the row has errors: ", paste(row$errors, collapse = "; "), call. = FALSE)
  docs <- ctx$docs; ids <- docs$doc_id; context <- list(); cur <- NULL; members <- NULL; stages <- list(); notes <- list(); t0 <- proc.time()[["elapsed"]]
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
        stack = { r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs); notes$stack <- list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features); r$pred },
        rerank = { if ("llm" %in% b$args$positional) stop("DESIGN: rerank(llm) is part C (LLM calls; needs an estimate and permission)", call. = FALSE)
                   pri <- prop.table(table(ctx$core$label)); pri <- stats::setNames(as.numeric(pri), names(pri))
                   r <- comb_learned(mem, ids, ctx$cfg, labels = lab, docs = docs, rich = TRUE, prior = pri); notes$rerank <- list(fitted_on = "dev, cross-fitted in K folds", folds = r$folds, features = r$features); r$pred },
        ensemble_select = { if (is.null(oof)) stop("DESIGN: ensemble_select needs out-of-fold member predictions on the train core (oof = design_oof(...))", call. = FALSE)
                   ew <- ensemble_weights(oof$pred, oof$labels, ctx$valid, objective); notes$ensemble_select <- c(ew, list(fitted_on = "out-of-fold (train core cross-fit)", members = vapply(members, function(p) p$member[1], "")))
                   comb_weighted(mem, ids, ew$weights) })
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = b$id, role = "combiner", docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = proc.time()[["elapsed"]] - tc, predict_s = 0)
      members <- NULL; next }
    if (identical(b$id, "tiebreak")) { tb <- design_tiebreak(cur, docs, ctx, as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA)); cur <- tb$pred
      notes$tiebreak <- list(candidates = tb$candidates, swapped = tb$swapped, layer = tb$layer, tiebreak_layers = tb$tiebreak_layers %||% NA_character_, delta = as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA))
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = "tiebreak", method = tb$layer, role = "tiebreak", docs = tb$candidates, share = tb$candidates / length(ids), accuracy = acc_of(cur, ids), fit_s = 0, predict_s = 0); next }
    sc <- .design_scorer(b, context, ctx$cfg, objective); cd <- b$cond
    if (is.null(cur)) { r <- .design_fit_predict(sc, ctx, docs, top_k); cur <- r$pred
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = "first", docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = r$fit_s, predict_s = r$predict_s); next }
    t1 <- .top1(cur, ids)
    if (identical(cd$type, "top")) {                                        # shortlist: B ranks only the previous step's top k
      r <- .design_fit_predict(sc, ctx, docs, top_k = 10000L); keep <- cur[rank <= cd$k & !is.na(code), .(doc_id, code)]
      nb <- merge(r$pred[, .(doc_id, code, score)], keep, by = c("doc_id", "code")); cur <- .fill_missing(.rerank(nb), ids)
      stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = sprintf("shortlist top %d", cd$k), docs = length(ids), share = 1, accuracy = acc_of(cur, ids), fit_s = r$fit_s, predict_s = r$predict_s); next }
    route <- if (identical(cd$type, "below")) t1$doc_id[is.na(t1$code) | t1$score < cd$t] else t1$doc_id[is.na(t1$code)]
    kept <- setdiff(ids, route); prev_role <- stages[[length(stages)]]
    stages[[length(stages)]] <- prev_role[, `:=`(role = paste(role, "(kept)"), docs = length(kept), share = length(kept) / length(ids), accuracy = acc_of(cur, kept))]
    if (length(route)) { r <- .design_fit_predict(sc, ctx, docs, top_k); cur <- rbind(cur[!doc_id %in% route], r$pred[doc_id %in% route])[order(match(doc_id, ids), rank)] }
    else r <- list(fit_s = 0, predict_s = 0, pred = cur[0])
    stages[[length(stages) + 1L]] <- data.table(stage = i, block = b$id, method = sc$id, role = sprintf("cascade (%s)", if (identical(cd$type, "below")) paste("<", cd$t) else "not found"),
                                                docs = length(route), share = length(route) / length(ids), accuracy = acc_of(cur, route), fit_s = r$fit_s, predict_s = r$predict_s) }
  list(pred = cur[, .(doc_id, code, score, rank)], stages = rbindlist(stages, fill = TRUE), notes = notes, seconds = proc.time()[["elapsed"]] - t0)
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
