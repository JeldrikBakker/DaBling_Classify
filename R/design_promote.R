# R/design_promote.R -- promoting a design row to the locked test set (task 14 part A; spec 5C; v2 rule 5).
#
# A row that resolves to a registered method is promoted through the harness as that method. A COMPOSED row is wrapped
# as a temporary registered method (`designrow_<hash>`) and goes through the SAME harness path (run_benchmark: the sealed
# splits, the evaluation subsample and its weights, the bootstrap, the calibration, the lockbox log), so a promoted
# composed row and a promoted method are measured alike. Fit routing of the wrapper (reviewer decision 2, 2026-11-12):
#   - learning steps fitted once on the full train core (the harness's train core) and kept for the test documents;
#   - stack / rerank(model) fitted on ALL of dev, ensemble_select weights from out-of-fold predictions on the train core,
#     prior_adjust's alpha and class weights from all of dev -- then APPLIED unchanged to the test documents;
#   - thresholds of conditions from the row.
# The harness's dev predictions (its calibration step) are the row's dev predictions as a dev run makes them (stack /
# rerank cross-fitted within dev, prior_adjust 2-fold): never in-sample.
# RAG rows are refused BEFORE anything is read (reviewer: only when every call is in the cache; whether they are can only
# be known from the test texts, and reading those is a test access). Without a reason nothing is read either.
# An earlier promotion of the same row (same resolved method or canonical text, same splits manifest hash) is returned
# with its date and reason and is not run or counted again (reviewer decision 1). No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# the sha256 of the splits manifest the harness reads for this project (the version locked on screen 1B)
design_splits_sha <- function(cfg, root) {
  d <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  if (!is.null(v) && !identical(v, "v1")) d <- file.path(d, "versions", v)
  f <- file.path(d, "manifest.json"); if (file.exists(f)) digest::digest(file = f, algo = "sha256") else NA_character_
}

# every promotion of this project: promotion.json in a run folder whose run id the lockbox log records with scope "promotion"
design_promotions <- function(cfg, root) {
  lf <- file.path(root, "runs", "lockbox_access.jsonl"); proj <- cfg$project$name %||% "project"
  ids <- if (file.exists(lf)) { ll <- readLines(lf, warn = FALSE); ll <- ll[nzchar(ll) & grepl('"scope"\\s*:\\s*"promotion"', ll)]   # parse only promotion lines (thousands of others)
    unique(unlist(lapply(ll, function(x) { j <- tryCatch(jsonlite::fromJSON(x), error = function(e) NULL); if (identical(j$scope, "promotion")) j$run_id else NULL }))) } else character()
  out <- rbindlist(lapply(ids, function(id) { f <- file.path(root, "runs", id, "promotion.json"); if (!file.exists(f)) return(NULL)
    p <- tryCatch(jsonlite::read_json(f), error = function(e) NULL); if (is.null(p) || !identical(p$project, proj)) return(NULL)
    data.table(run_id = id, run_dir = file.path(root, "runs", id), method = p$method %||% NA_character_, canonical = p$canonical %||% NA_character_,
               splits_sha = p$splits_sha256 %||% NA_character_, date = p$date %||% NA_character_, reason = p$reason %||% NA_character_,
               design = p$design %||% NA_character_, design_version = as.integer(p$design_version %||% NA), row = as.integer(p$row %||% NA), policy = p$policy %||% NA_character_) }), fill = TRUE)
  if (!nrow(out)) return(data.table(run_id = character(), run_dir = character(), method = character(), canonical = character(), splits_sha = character(),
                                    date = character(), reason = character(), design = character(), design_version = integer(), row = integer(), policy = character()))
  out[order(date)]
}
# the latest earlier promotion of the same row on the same splits (NULL when none)
design_promotion_of <- function(cfg, root, canonical, method = NA_character_) {
  p <- design_promotions(cfg, root); sha <- design_splits_sha(cfg, root); can <- canonical; me <- method
  p <- p[!is.na(splits_sha) & splits_sha == sha & ((!is.na(canonical) & canonical == can) | (!is.na(me) & !is.na(method) & method == me))]
  if (nrow(p)) as.list(p[.N]) else NULL
}

# a composed row as a temporary registered method (fit routing above); `holder` keeps the fitted model for the caller
design_row_method <- function(r, objective = "top1", policy = "research", root = getwd(), holder = new.env()) {
  id <- paste0("designrow_", substr(digest::digest(r$canonical), 1, 10))
  fit <- function(docs, labels, class_text, cfg) {
    cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = 1L)); cfg$policy$information <- policy           # as in the dev runs (part D rule)
    dev <- cfg$.tuning
    ctx <- list(cfg = cfg, root = root, ct = list(class_text = class_text, class_codes = cfg$.class_codes), cache = new.env(), rag_cache = new.env(), models = new.env(),
                core = data.table(doc_id = docs$doc_id, text = docs$text, label = labels), docs = data.table(doc_id = dev$docs$doc_id, text = dev$docs$text),
                truth = data.table(doc_id = dev$docs$doc_id, true_code = dev$labels), valid = cfg$.valid_div)
    t0 <- proc.time()[["elapsed"]]
    dv <- design_exec_row(r, ctx, objective = objective, oof = design_row_oof(r, ctx, objective))     # all of dev: the dev-fitted parts, cross-fitted dev predictions
    ctx$cache <- new.env()
    model <- list(row = r, ctx = ctx, fitted = dv$fitted, objective = objective, dev_pred = dv$pred, dev_text = ctx$docs, dev_stages = dv$stages, dev_notes = dv$notes,
                  fit_seconds = proc.time()[["elapsed"]] - t0)
    holder$model <- model; model
  }
  predict <- function(model, docs, top_k = 10L) {
    k <- max(as.integer(top_k), 10L)
    # the dev set (the harness's calibration step): the row's dev predictions as a dev run makes them, never in-sample
    if (nrow(docs) && all(docs$text %in% model$dev_text$text)) {
      src <- model$dev_text$doc_id[match(docs$text, model$dev_text$text)]
      p <- merge(data.table(doc_id = docs$doc_id, src = src), model$dev_pred, by.x = "src", by.y = "doc_id", allow.cartesian = TRUE)[, src := NULL]
      return(p[rank <= top_k][order(match(doc_id, docs$doc_id), rank)]) }
    ctx <- model$ctx; ctx$docs <- docs[, .(doc_id, text)]; ctx$truth <- NULL; ctx$applied <- TRUE; ctx$cache <- new.env()
    x <- design_exec_row(model$row, ctx, objective = model$objective, top_k = k, fitted = model$fitted)
    x$pred[is.na(rank) | rank <= top_k]
  }
  ids <- unique(unlist(lapply(r$stages, function(s) vapply(s$branches, `[[`, "", "id"))))
  dec <- lapply(ids, function(b) DESIGN_BLOCKS[[b]]$declares)
  register_method(id, paste("design row:", r$canonical), fit, predict, needs_labels = TRUE, needs_llm = FALSE,
                  declares = list(files = unique(c("design.R", "design_exec.R", "design_promote.R", unlist(lapply(dec, `[[`, "files")))), packages = unique(c("data.table", unlist(lapply(dec, `[[`, "packages"))))))
  id
}

# promote row `row` (its index) of a SAVED design: one measurement on the locked test set through the harness
# resume_run (task 16 part B): the folder of this row's interrupted promotion -- resumed under its own run id (counted once)
design_promote_row <- function(cfg, root, design, row, reason, resume_run = NULL) {
  d <- if (is.character(design)) design_load(design) else design
  if (is.null(d$version) || is.null(d$content_sha256)) stop("PROMOTION: only a saved design is promoted", call. = FALSE)
  if (is.null(reason) || !nzchar(trimws(reason))) stop("PROMOTION: a reason is required (it is logged with the lockbox access)", call. = FALSE)
  if (row < 1L || row > length(d$rows)) stop(sprintf("PROMOTION: the design has %d rows", length(d$rows)), call. = FALSE)
  r <- design_parse_row(d$rows[[row]]$text, d$policy); if (!r$ok) stop("PROMOTION: the row has errors: ", paste(r$errors, collapse = "; "), call. = FALSE)
  if (.row_has(r, "rag") || any(vapply(r$stages, function(s) any(vapply(s$branches, function(b) identical(b$id, "rerank") && "llm" %in% b$args$positional, TRUE)), TRUE)))
    stop("PROMOTION refused before anything was read: an LLM row is promoted only when every call is in the cache, and whether it is can only be known from the test texts -- reading them is itself a test access (token budget 0)", call. = FALSE)
  m <- design_resolve_row(r, cfg)
  prev <- design_promotion_of(cfg, root, r$canonical, m)
  if (!is.null(prev)) return(c(prev, list(reused = TRUE)))                                          # shown with date and reason, not counted again
  holder <- new.env(); method_id <- if (is.na(m)) design_row_method(r, d$objective, d$policy, root, holder) else m
  cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = 1L))
  rid <- if (!is.null(resume_run) && dir.exists(resume_run) && !file.exists(file.path(resume_run, "summary.json")) &&
             identical(tryCatch(jsonlite::read_json(file.path(resume_run, "run_meta.json"))$method, error = function(e) NULL), method_id)) basename(resume_run) else NULL
  res <- run_benchmark(cfg, method_id = method_id, mode = "full", root = root, promote = reason, run_id = rid)
  if (!is.null(holder$model)) {                                                                     # the composed row's kept models: their records (a promotion keeps them)
    for (k in ls(holder$model$ctx$models)) ft_model_release(get(k, envir = holder$model$ctx$models), keep = TRUE, record_dir = res$run_dir)
    jsonlite::write_json(list(dev_stages = as.data.frame(holder$model$dev_stages), fit_seconds = holder$model$fit_seconds,
                              fitted = list(stack_or_rerank_steps = names(holder$model$fitted$comb), ensemble = lapply(holder$model$fitted$ensemble, `[[`, "weights"),
                                            prior = lapply(holder$model$fitted$prior, `[[`, "alpha"))),
                         file.path(res$run_dir, "design_fit.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null") }
  p <- list(project = cfg$project$name %||% "project", design = d$name, design_version = d$version, design_sha256 = d$content_sha256, row = row, text = r$text,
            canonical = r$canonical, method = method_id, resolved = !is.na(m), policy = d$policy, objective = d$objective, splits_sha256 = design_splits_sha(cfg, root),
            reason = reason, date = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), scope = "promotion",
            fit_routing = if (is.na(m)) "learning steps on the train core; stack / rerank(model) and prior_adjust on all of dev; ensemble_select weights out-of-fold on train; applied to test" else "the registered method's harness run")
  jsonlite::write_json(p, file.path(res$run_dir, "promotion.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")
  tryCatch(.results_test_figures(res$run_dir, compute = TRUE), error = function(e) NULL)          # the coverage CI for screen 5, computed in the job
  c(list(run_id = basename(res$run_dir), run_dir = res$run_dir, reused = FALSE), p[c("method", "canonical", "splits_sha256", "date", "reason")])
}
