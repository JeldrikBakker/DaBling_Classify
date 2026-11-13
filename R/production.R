# R/production.R -- the ONE predict function of a fitted pipeline (task 15 part A2, item 4). The production export of task
# 14b (predict.R: predict_new()) and the workbench's population scoring (R/population.R) both call production_predict()
# on the same artefacts -- the model, the calibrator and the routing thresholds -- so the scores of the workbench and of
# an exported package on the same texts are identical (tested). It is shipped in every export (EXPORT_BASE_FILES).
#
#   production_thresholds(cfg, run_dir)  (workbench only; the export ships its result as thresholds.json) the routing
#                                        thresholds fitted on the source's dev predictions (dev_routing.parquet):
#                                        target accuracy (labels.rounds), global + per class with >= DESIGN_ROUTING_MIN_N
#                                        dev records, else global -- the export's thresholds.json
#   production_method(settings, model)   the predictor: a registered method, or a composed design row applied with its
#                                        fitted steps (design_exec_row, apply mode)
#   production_predict(P, texts, ...)    the output contract (doc_id, code, score, rank) + score_calibrated (rank 1),
#                                        route ("auto" when the calibrated score reaches the predicted class's threshold)
#                                        and threshold_used; texts = the primary role, covariates = the other text roles
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

production_thresholds <- function(cfg, run_dir) {
  dv <- as.data.table(arrow::read_parquet(file.path(run_dir, "dev_routing.parquet")))[!is.na(pred1)]; dv[, weight := 1]
  tgt <- tryCatch(rounds_opts(cfg)$target_accuracy, error = function(e) 0.95) %||% 0.95
  rf <- .routing_fit(dv, tgt, DESIGN_ROUTING_MIN_N, FALSE, DESIGN_SHRINK_K)
  list(target_accuracy = tgt, global = rf$global, min_n = DESIGN_ROUTING_MIN_N, per_class = as.data.frame(rf$per_class[, .(class, n, threshold, source)]),
       fitted_on = sprintf("the source's dev predictions (%d records), calibrated with its calibrator", nrow(dv)))
}

production_method <- function(settings, model) {
  if (!isTRUE(settings$composed)) return(get_method(settings$method_id))
  list(predict = function(model, docs, top_k = 10L) { ctx <- model$ctx; ctx$docs <- docs[, c("doc_id", "text"), with = FALSE]; ctx$truth <- NULL
    ctx$applied <- TRUE; ctx$cache <- new.env()
    x <- design_exec_row(model$row, ctx, objective = model$objective, top_k = max(as.integer(top_k), 10L), fitted = model$fitted); x$pred[is.na(rank) | rank <= top_k] })
}

# P: list(settings = list(cfg, variant, method_id, composed), model, method, calibrator, thresholds)
production_predict <- function(P, texts, covariates = NULL, top_k = 10L, ids = NULL) {
  s <- P$settings; texts <- as.character(texts); n <- length(texts)
  if (!is.null(covariates) && nrow(as.data.frame(covariates)) != n) stop("predict_new: covariates must have one row per text", call. = FALSE)
  values <- c(list(primary = texts), if (!is.null(covariates)) lapply(as.list(as.data.frame(covariates, stringsAsFactors = FALSE)), as.character))
  doc <- proj_doc_text(s$cfg, values, s$variant); id <- if (is.null(ids)) sprintf("r%06d", seq_len(n)) else as.character(ids)
  docs <- data.table::data.table(doc_id = id, text = doc)
  p <- data.table::as.data.table(predict_units(P$method, P$model, docs, top_k = max(as.integer(top_k), 10L)))[rank <= top_k]
  top <- p[rank == 1L]; pc <- apply_calibration(P$calibrator, top$score); th <- P$thresholds
  t <- th$per_class$threshold[match(top$code, th$per_class$class)]; t[is.na(t)] <- th$global
  rt <- data.table::data.table(doc_id = top$doc_id, score_calibrated = pc, threshold_used = t, route = ifelse(!is.na(top$code) & pc >= t, "auto", "manual"))
  out <- merge(p, rt, by = "doc_id", all.x = TRUE, sort = FALSE); out[rank != 1L, score_calibrated := NA_real_]
  as.data.frame(out[order(match(doc_id, id), rank), .(doc_id, code, score, rank, score_calibrated, route, threshold_used)])
}
