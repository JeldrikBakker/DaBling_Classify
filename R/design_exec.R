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

# ---- the step registry (task 15 part B, the executor split) ------------------------------------------------------------------
# design_exec_row() runs the scorers and the routing (conditions, shortlists, cascades) itself; every other block family --
# the combiners (R/design_exec_comb.R), the tie-breaker (R/design_exec_tiebreak.R), prior_adjust (R/design_exec_prior.R) and
# the RAG step (R/rag.R) -- registers a step function here when its file is sourced. A step gets the block, the stage
# number and the row's state E (the environment of design_exec_row: cur, members, notes, fit_out, stages, ...) and updates
# E as the code in design_exec_row did before the split. A row therefore needs only the files its blocks declare: the
# executor holds no reference to another family's functions (findGlobals, task 14b).
DESIGN_STEP_IDS <- c("tiebreak", "prior_adjust", "rag")        # the non-combiner steps; every combiner is a step
.design_steps <- new.env(parent = emptyenv())
design_step_register <- function(ids, fn) { for (id in ids) assign(id, fn, envir = .design_steps); invisible(ids) }
.design_step <- function(id) {
  f <- get0(id, envir = .design_steps, inherits = FALSE)
  if (is.null(f)) stop(sprintf("DESIGN: no executor step for block '%s' (the file its declaration names is not loaded)", id), call. = FALSE)
  f
}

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
  E <- environment()                                                     # the row's state, read and updated by the registered steps
  for (i in seq_along(row$stages)) { s <- row$stages[[i]]; k <- vapply(s$branches, `[[`, "", "kind")
    if (all(k %in% c("preprocessing", "representation", "layers"))) { context <- c(context, list(s)); next }
    if (length(s$branches) > 1L) {                                          # parallel: every branch on all documents
      members <- lapply(s$branches, function(b) { sc <- .design_scorer(b, context, ctx$cfg, objective); r <- .design_fit_predict(sc, ctx, docs, top_k)
        stages[[length(stages) + 1L]] <<- data.table(stage = i, block = b$id, method = sc$id, role = "member", docs = length(ids), share = 1, accuracy = acc_of(r$pred, ids), fit_s = r$fit_s, predict_s = r$predict_s)
        pr <- copy(r$pred); pr[, member := sc$id]; pr })
      next }
    b <- s$branches[[1]]
    if (identical(b$kind, "combiner") || b$id %in% DESIGN_STEP_IDS) { .design_step(b$id)(b, i, E); next }   # another family's step (registry above)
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
