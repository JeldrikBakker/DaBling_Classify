# R/design_run.R -- running a saved design on dev (task 13 part D1), and what the routing makes of its scores.
#
#   design_run()        one job: the rows of a SAVED design in order, a run folder per row (predictions, stages, notes,
#                       metrics); progress per row (job_progress) with elapsed time and ETA; a status file that says
#                       per row pending / running / done / failed / not run (a cancelled job leaves the finished rows and
#                       an ABORTED marker; rows without a folder are "not run"); failed rows get the MAJORITY row's
#                       figures in the comparison table (flagged "imputed", AMLB rule) and a failure table by type.
#   rules (reviewer)    design runs fit fastText with thread = 1 (a non-deterministic first step makes everything after
#                       it unrepeatable, task 13 part C3c); a RAG row stores the previous step's predictions in its run
#                       folder and a rerun of the same row folder reads them (design_exec_row, ctx$row_dir).
#   design_stage_coverage()  per-stage calibration of a cascade: every stage's own scores calibrated on its own dev
#                       records (2-fold cross-fitted isotonic), then one coverage curve over the calibrated scores --
#                       one calibration over two score scales is an artefact (C2/C3).
#   design_routing()    per-class thresholds on the calibrated score: per predicted class the lowest threshold at which
#                       the auto-coded part of that class reaches the target accuracy (the routing's objective: coverage
#                       at the target); classes with fewer than 50 dev records fall back to the global threshold; an
#                       optional shrinkage variant pulls the class threshold to the global one with weight n / (n + k).
#                       Evaluated cross-fitted (thresholds of one dev half applied to the other); the threshold that
#                       applied is recorded per class.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

DESIGN_ROUTING_MIN_N <- 50L
DESIGN_SHRINK_K <- 50L

# ---- per-stage calibration and coverage ---------------------------------------------------------------------------------
# tb: build_eval_table() rows (doc_id, score1, hit1, weight, ...); owner: data.table(doc_id, sid) -- the stage deciding
# each record; docs: the scored documents (folds by normalised text)
design_stage_coverage <- function(tb, owner, cfg, docs, target = 0.95) {
  tb <- copy(tb); tb[, sid := owner$sid[match(doc_id, owner$doc_id)]][is.na(sid), sid := 0L]
  tb[, s := ifelse(is.na(score1), 0, score1)]; tb[, fold := .cv_folds(cfg, docs, 2L)[match(doc_id, docs$doc_id)]]
  tb[, p := NA_real_]; kinds <- list()
  for (j in sort(unique(tb$sid))) for (f in 1:2) { tr <- tb[sid == j & fold != f]; te <- which(tb$sid == j & tb$fold == f)
    if (!length(te)) next
    cal <- if (nrow(tr) >= 2L) fit_calibration(tr$s, tr$hit1, "dev") else structure(list(kind = "constant", value = if (nrow(tr)) mean(tr$hit1) else 0), class = "calibrator")
    set(tb, te, "p", apply_calibration(cal, tb$s[te])); kinds[[sprintf("%d.%d", j, f)]] <- cal$kind }
  cv <- coverage_curve(tb$p, tb$hit1, tb$weight)
  per <- tb[, .(records = .N, accuracy = mean(hit1), mean_calibrated = mean(p)), by = sid][order(sid)]
  list(coverage95 = cv$coverage_at_95, coverage90 = cv$coverage_at_90, calibrated = tb[, .(doc_id, p)], per_stage = per,
       calibrators = unlist(kinds), method = "per stage, isotonic (Platt below 50 records), 2-fold cross-fitted within dev")
}

# ---- per-class routing thresholds ----------------------------------------------------------------------------------------
# the lowest threshold t such that the records with p >= t reach accuracy >= target; Inf when none does
.thr_at <- function(p, y, w, target) {
  if (!length(p)) return(Inf); o <- order(-p); acc <- cumsum(w[o] * y[o]) / cumsum(w[o]); ok <- which(acc >= target)
  if (!length(ok)) return(Inf); k <- max(ok); p[o][k]
}
.routing_fit <- function(d, target, min_n, shrink, k) {
  tg <- .thr_at(d$p, d$hit1, d$weight, target)
  per <- d[, .(n = .N, t_class = .thr_at(p, hit1, weight, target)), by = .(class = pred1)]
  per[, `:=`(t_global = tg, source = ifelse(n < min_n, sprintf("global (n < %d)", min_n), "class"))]
  per[, threshold := ifelse(n < min_n, tg, t_class)]
  if (isTRUE(shrink)) per[, `:=`(threshold = ifelse(is.finite(t_class) & is.finite(tg), (n * t_class + k * tg) / (n + k), ifelse(is.finite(t_class), t_class, tg)), source = "shrunk to global")]
  list(global = tg, per_class = per[order(class)])
}
design_routing <- function(tb, calibrated, cfg, docs, target = rounds_opts(cfg)$target_accuracy, min_n = DESIGN_ROUTING_MIN_N, shrink = FALSE, k = DESIGN_SHRINK_K) {
  d <- merge(copy(tb), calibrated, by = "doc_id")[!is.na(pred1)]; d[, fold := .cv_folds(cfg, docs, 2L)[match(doc_id, docs$doc_id)]]
  d[, auto := FALSE]; d[, auto_g := FALSE]
  for (f in 1:2) { fit <- .routing_fit(d[fold != f], target, min_n, shrink, k); te <- which(d$fold == f)
    th <- fit$per_class$threshold[match(d$pred1[te], fit$per_class$class)]; th[is.na(th)] <- fit$global          # a class unseen in the fitting half: global
    set(d, te, "auto", d$p[te] >= th); set(d, te, "auto_g", d$p[te] >= fit$global) }
  W <- sum(tb$weight); full <- .routing_fit(d, target, min_n, shrink, k)
  sm <- function(a) list(coverage = sum(d$weight[a]) / W, auto_accuracy = if (any(a)) sum(d$weight[a] * d$hit1[a]) / sum(d$weight[a]) else NA_real_)
  list(target = target, min_n = min_n, shrink = isTRUE(shrink), per_class_thresholds = sm(d$auto), global_threshold = sm(d$auto_g),
       thresholds = full$per_class, global = full$global, evaluated = "2-fold cross-fitted within dev (thresholds of one half applied to the other)")
}

# ---- the run ---------------------------------------------------------------------------------------------------------------
.failure_type <- function(msg) { m <- regmatches(msg, regexpr("^[A-Z][A-Z ()-]+:", msg)); if (length(m)) sub(":$", "", m) else "ERROR" }
design_run_dir <- function(cfg, root, d) file.path(root, "runs", "design", cfg$project$name %||% "project", sprintf("%s_v%s", d$name, d$version))
.eval_row <- function(x, ctx) {
  tb <- build_eval_table(x$pred, ctx$truth, ctx$meta, c(1L, 5L, 10L)); v <- tb[true %in% ctx$valid]
  m <- as.list(fast_weighted_metrics(v, ctx$valid))
  sc <- design_stage_coverage(v, x$owner, ctx$cfg, ctx$docs); rt <- design_routing(v, sc$calibrated, ctx$cfg, ctx$docs)
  list(tb = tb, metrics = c(m, list(coverage95 = sc$coverage95, coverage90 = sc$coverage90, abstain = mean(is.na(tb$pred1)))), coverage = sc, routing = rt)
}
# design: a design saved with design_save() (its path or the loaded list); a design not saved is refused (preregistration)
design_run <- function(cfg, root, design, sample_n = 10000L, seed = cfg$run$seed %||% 1L, rows = NULL, ctx = NULL, out_dir = NULL,
                       llm = list(), progress = function(...) invisible()) {
  d <- if (is.character(design)) design_load(design) else design
  if (is.null(d$version) || is.null(d$content_sha256)) stop("DESIGN: a design runs only after it is saved (design_save): rows are written before anything runs", call. = FALSE)
  if (!isTRUE(d$ok)) stop("DESIGN: the saved design has errors", call. = FALSE)
  cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = 1L))                      # reviewer rule (part D): deterministic fastText in design runs
  ctx <- ctx %||% design_ctx_dev(cfg, root, sample_n = sample_n, seed = seed); ctx$cfg$m3$thread <- 1L; ctx$cfg$policy$information <- d$policy
  if (length(llm)) { for (k in names(llm)) ctx[[k]] <- llm[[k]] }
  ctx$llm_guard <- ctx$llm_guard %||% design_llm_guard(design_constraints(d$constraints[names(d$constraints) %in% names(DESIGN_CONSTRAINTS)])); ctx$llm_budget_calls <- d$constraints$llm_calls %||% 0
  dir <- out_dir %||% file.path(design_run_dir(cfg, root, d), format(Sys.time(), "%Y%m%d_%H%M%S")); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  job_note_run(dir)
  idx <- rows %||% seq_along(d$rows); n <- length(idx)
  st <- data.table(row = idx, text = vapply(d$rows[idx], `[[`, "", "text"), state = "pending", seconds = NA_real_, error = NA_character_, type = NA_character_)
  wst <- function() jsonlite::write_json(list(design = d$name, version = d$version, content_sha256 = d$content_sha256, split = "dev", n_dev = nrow(ctx$docs), rows = st),
                                         file.path(dir, "status.json"), auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null")
  wst()
  # the imputation reference for failed rows: the majority row on the same records
  maj <- .eval_row(design_exec_row(design_parse_row("majority"), ctx), ctx)
  res <- list(); t_all <- proc.time()[["elapsed"]]
  for (k in seq_len(n)) { i <- idx[k]; r <- design_parse_row(d$rows[[i]]$text, d$policy); el <- proc.time()[["elapsed"]] - t_all
    done <- st[state %in% c("done", "failed")]; eta <- if (nrow(done)) mean(done$seconds) * (n - k + 1L) else NA_real_
    progress(sprintf("row %d/%d: %s", k, n, r$text), (k - 1L) / n, el, eta); job_progress(stage = sprintf("row %d/%d: %s (elapsed %.0fs, ETA %s)", k, n, r$text, el, if (is.na(eta)) "-" else sprintf("%.0fs", eta)), progress = (k - 1L) / n)
    st[k, state := "running"]; wst()
    rd <- file.path(dir, sprintf("row%02d", i)); dir.create(rd, showWarnings = FALSE); ctx$row_dir <- rd; t0 <- proc.time()[["elapsed"]]
    x <- tryCatch(design_exec_row(r, ctx, objective = d$objective), error = function(e) e)
    if (inherits(x, "error")) { msg <- conditionMessage(x); st[k, `:=`(state = "failed", seconds = proc.time()[["elapsed"]] - t0, error = substr(msg, 1, 300), type = .failure_type(msg))]
      writeLines(msg, file.path(rd, "FAILED")); res[[sprintf("row%02d", i)]] <- c(maj$metrics, list(row = i, text = r$text, imputed = TRUE)); wst(); next }
    e <- .eval_row(x, ctx)
    arrow::write_parquet(x$pred, file.path(rd, "predictions.parquet")); if (!is.null(x$pred_fallback)) arrow::write_parquet(x$pred_fallback, file.path(rd, "predictions_fallback.parquet"))
    arrow::write_parquet(x$owner, file.path(rd, "owner.parquet"))
    if (!is.null(x$notes$rag$per_call)) { arrow::write_parquet(x$notes$rag$per_call, file.path(rd, "calls.parquet")); x$notes$rag$per_call <- NULL }
    jsonlite::write_json(list(row = i, text = r$text, canonical = r$canonical, metrics = e$metrics, coverage = e$coverage[c("coverage95", "coverage90", "per_stage", "method")],
                              routing = e$routing, stages = as.data.frame(x$stages), notes = x$notes, seconds = proc.time()[["elapsed"]] - t0),
                         file.path(rd, "result.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
    res[[sprintf("row%02d", i)]] <- c(e$metrics, list(row = i, text = r$text, imputed = FALSE, routing_coverage = e$routing$per_class_thresholds$coverage))
    st[k, `:=`(state = "done", seconds = proc.time()[["elapsed"]] - t0)]; wst() }
  tab <- rbindlist(lapply(res, function(m) data.table(row = m$row, text = m$text, imputed = m$imputed, top1 = m$accuracy, macro_f1 = m$macro_f1, top5 = m$top5, top10 = m$top10,
                                                      coverage95 = m$coverage95, routing_coverage = m$routing_coverage %||% NA_real_)), fill = TRUE)
  fails <- st[state == "failed", .N, by = type]
  jsonlite::write_json(list(table = tab, failures = st[state == "failed", .(row, text, type, error)], failures_by_type = fails, majority = maj$metrics[c("accuracy", "macro_f1")],
                            imputation = "failed rows carry the majority row's figures (imputed = TRUE)", fasttext_thread = ctx$cfg$m3$thread, seconds = proc.time()[["elapsed"]] - t_all),
                       file.path(dir, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  progress("done", 1, proc.time()[["elapsed"]] - t_all, 0); job_progress(stage = "Done, rows are in Results", progress = 1)
  list(dir = dir, table = tab, status = st, failures = fails)
}
