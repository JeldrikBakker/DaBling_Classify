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
# the phase before the first row (building the dev context: splits, units, class texts, layers; ~70 s on Norway)
DESIGN_LOADING_STAGE <- "loading dev context\u2026"
DESIGN_OOF_FOLDS <- 2L; DESIGN_OOF_CORE_N <- 20000L
.row_has <- function(r, id) id %in% unlist(lapply(r$stages, function(s) vapply(s$branches, `[[`, "", "id")))
design_row_oof <- function(r, ctx, objective = "top1") if (.row_has(r, "ensemble_select")) design_oof(r, ctx, folds = DESIGN_OOF_FOLDS, core_n = DESIGN_OOF_CORE_N, objective = objective) else NULL
# resume_dir (task 16 part B): an interrupted run of the SAME saved design -- its finished rows (done or failed, with their
# row checkpoint) are taken over, the others run again in that folder; the result equals an uninterrupted run (tested).
design_run <- function(cfg, root, design, sample_n = 10000L, seed = cfg$run$seed %||% 1L, rows = NULL, ctx = NULL, out_dir = NULL,
                       llm = list(), progress = function(...) invisible(), resume_dir = NULL) {
  d <- if (is.character(design)) design_load(design) else design
  if (is.null(d$version) || is.null(d$content_sha256)) stop("DESIGN: a design runs only after it is saved (design_save): rows are written before anything runs", call. = FALSE)
  if (!isTRUE(d$ok)) stop("DESIGN: the saved design has errors", call. = FALSE)
  cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = 1L))                      # reviewer rule (part D): deterministic fastText in design runs
  if (is.null(ctx)) { progress(DESIGN_LOADING_STAGE, 0, 0, NA_real_); job_progress(stage = DESIGN_LOADING_STAGE, progress = 0) }   # task 14 part 0: its own phase in the status box
  ctx <- ctx %||% design_ctx_dev(cfg, root, sample_n = sample_n, seed = seed); ctx$cfg$m3$thread <- 1L; ctx$cfg$policy$information <- d$policy
  if (length(llm)) { for (k in names(llm)) ctx[[k]] <- llm[[k]] }
  ctx$llm_guard <- ctx$llm_guard %||% design_llm_guard(design_constraints(d$constraints[names(d$constraints) %in% names(DESIGN_CONSTRAINTS)])); ctx$llm_budget_calls <- d$constraints$llm_calls %||% 0
  dir <- resume_dir %||% out_dir %||% file.path(design_run_dir(cfg, root, d), format(Sys.time(), "%Y%m%d_%H%M%S")); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  job_note_run(dir)
  idx <- rows %||% seq_along(d$rows); n <- length(idx)
  st <- data.table(row = idx, text = vapply(d$rows[idx], `[[`, "", "text"), state = "pending", seconds = NA_real_, error = NA_character_, type = NA_character_)
  prev <- NULL
  if (!is.null(resume_dir)) {
    ps <- tryCatch(jsonlite::read_json(file.path(dir, "status.json"), simplifyVector = TRUE), error = function(e) NULL)
    if (is.null(ps) || !identical(ps$content_sha256, d$content_sha256)) stop("DESIGN: ", dir, " is not a run of this saved design: nothing to resume", call. = FALSE)
    if (file.exists(file.path(dir, "summary.json"))) stop("DESIGN: ", dir, " is finished: nothing to resume", call. = FALSE)
    prev <- as.data.table(ps$rows); unlink(file.path(dir, "ABORTED")) }
  wst <- function() jsonlite::write_json(list(design = d$name, version = d$version, content_sha256 = d$content_sha256, split = "dev", n_dev = nrow(ctx$docs), rows = st),
                                         file.path(dir, "status.json"), auto_unbox = TRUE, pretty = TRUE, na = "null", null = "null")
  wst()
  # the imputation reference for failed rows: the majority row on the same records
  maj <- .eval_row(design_exec_row(design_parse_row("majority"), ctx), ctx)
  # the measured seconds of each row in earlier dev runs of this project (NA: not measured); the only basis of the remaining
  # time and of the filling of a running row (task 17 part E: the mean of the rows done said 14 s for a row of 31 minutes)
  est <- design_measured_seconds(cfg, root, lapply(d$rows[idx], function(x) design_parse_row(x$text, d$policy)), nrow(ctx$docs))
  res <- list(); t_all <- proc.time()[["elapsed"]]
  for (k in seq_len(n)) { i <- idx[k]; r <- design_parse_row(d$rows[[i]]$text, d$policy); el <- proc.time()[["elapsed"]] - t_all
    # resume: a row that finished in the interrupted run is taken over from its checkpoint (done) or its FAILED record
    if (!is.null(prev)) { pr <- prev[row == i]; rd0 <- file.path(dir, sprintf("row%02d", i))
      if (nrow(pr) && identical(pr$state[1], "done") && file.exists(file.path(rd0, "row_result.rds")) && file.exists(file.path(rd0, "result.json"))) {
        res[[sprintf("row%02d", i)]] <- readRDS(file.path(rd0, "row_result.rds")); st[k, `:=`(state = "done", seconds = pr$seconds[1])]; wst(); next }
      if (nrow(pr) && identical(pr$state[1], "failed") && file.exists(file.path(rd0, "FAILED"))) {
        st[k, `:=`(state = "failed", seconds = pr$seconds[1], error = pr$error[1], type = pr$type[1])]
        res[[sprintf("row%02d", i)]] <- c(maj$metrics, list(row = i, text = r$text, imputed = TRUE)); wst(); next }
      if (dir.exists(rd0)) unlink(setdiff(list.files(rd0, full.names = TRUE), list.files(rd0, pattern = "^previous_step_s[0-9]+\\.parquet$", full.names = TRUE)), recursive = TRUE) }
    eta <- sum(est[k:n])                                                                       # NA as soon as one of the rows to come was never measured
    progress(sprintf("row %d/%d: %s", k, n, r$text), (k - 1L) / n, el, eta); job_progress(stage = sprintf("row %d/%d: %s", k, n, r$text), progress = (k - 1L) / n, eta_s = eta, item = list(n = i, estimate_s = est[k]))
    st[k, state := "running"]; wst()
    rd <- file.path(dir, sprintf("row%02d", i)); dir.create(rd, showWarnings = FALSE); ctx$row_dir <- rd; t0 <- proc.time()[["elapsed"]]
    # task 14 part A: an ensemble_select row gets its members' out-of-fold predictions on the train core (as 13b does;
    # 2 folds on a core sample of DESIGN_OOF_CORE_N records); without them the row failed in every design run
    x <- tryCatch(design_exec_row(r, ctx, objective = d$objective, oof = design_row_oof(r, ctx, d$objective)), error = function(e) e)
    if (inherits(x, "error")) { msg <- conditionMessage(x); st[k, `:=`(state = "failed", seconds = proc.time()[["elapsed"]] - t0, error = substr(msg, 1, 300), type = .failure_type(msg))]
      writeLines(msg, file.path(rd, "FAILED")); res[[sprintf("row%02d", i)]] <- c(maj$metrics, list(row = i, text = r$text, imputed = TRUE)); wst(); next }
    e <- .eval_row(x, ctx)
    arrow::write_parquet(x$pred, file.path(rd, "predictions.parquet")); if (!is.null(x$pred_fallback)) arrow::write_parquet(x$pred_fallback, file.path(rd, "predictions_fallback.parquet"))
    arrow::write_parquet(x$owner, file.path(rd, "owner.parquet"))
    job_test_hold_point(sprintf("design_row_mid:%d", k))                                       # test hook: held halfway through a row
    job_test_kill_point(sprintf("design_row_mid:%d", k))                                       # test hook: killed halfway through a row
    # task 14 part A: the row's evaluation table (valid classes) with the cross-fitted calibrated score and the rank of the
    # true class -- what screen 5 reads for CIs, curves, the routing slider and the drill-down (no metric changes)
    ev <- merge(e$tb[true %in% ctx$valid], e$coverage$calibrated, by = "doc_id", all.x = TRUE)
    tr <- merge(x$pred[!is.na(code), .(doc_id, code, rank)], ctx$truth, by = "doc_id")[code == true_code, .(true_rank = min(rank)), by = doc_id]
    ev <- merge(ev, tr, by = "doc_id", all.x = TRUE); arrow::write_parquet(ev, file.path(rd, "eval_docs.parquet"))
    tryCatch(results_ci(ev, ctx$valid, cache = file.path(rd, "results_ci.json")), error = function(e) writeLines(conditionMessage(e), file.path(rd, "results_ci_FAILED")))   # screen 5 reads it
    if (!is.null(x$notes$rag$per_call)) { arrow::write_parquet(x$notes$rag$per_call, file.path(rd, "calls.parquet")); x$notes$rag$per_call <- NULL }
    jsonlite::write_json(list(row = i, text = r$text, canonical = r$canonical, metrics = e$metrics, coverage = e$coverage[c("coverage95", "coverage90", "per_stage", "method")],
                              routing = e$routing, stages = as.data.frame(x$stages), notes = x$notes, seconds = proc.time()[["elapsed"]] - t0),
                         file.path(rd, "result.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
    res[[sprintf("row%02d", i)]] <- c(e$metrics, list(row = i, text = r$text, imputed = FALSE, routing_coverage = e$routing$per_class_thresholds$coverage))
    saveRDS(res[[sprintf("row%02d", i)]], file.path(rd, "row_result.rds"))                   # the row's checkpoint (removed when the run is finished)
    st[k, `:=`(state = "done", seconds = proc.time()[["elapsed"]] - t0)]; wst() }
  tab <- rbindlist(lapply(res, function(m) data.table(row = m$row, text = m$text, imputed = m$imputed, top1 = m$accuracy, macro_f1 = m$macro_f1, top5 = m$top5, top10 = m$top10,
                                                      coverage95 = m$coverage95, routing_coverage = m$routing_coverage %||% NA_real_)), fill = TRUE)
  fails <- st[state == "failed", .N, by = type]
  jsonlite::write_json(list(table = tab, valid = ctx$valid, n_dev = nrow(ctx$docs), policy = d$policy, objective = d$objective, hardware = design_hardware(), failures = st[state == "failed", .(row, text, type, error)], failures_by_type = fails, majority = maj$metrics[c("accuracy", "macro_f1")],
                            imputation = "failed rows carry the majority row's figures (imputed = TRUE)", fasttext_thread = ctx$cfg$m3$thread, seconds = proc.time()[["elapsed"]] - t_all),
                       file.path(dir, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  unlink(file.path(dir, sprintf("row%02d", idx), "row_result.rds"))                          # finished: the checkpoints go
  progress("done", 1, proc.time()[["elapsed"]] - t_all, 0); job_progress(stage = "Done, rows are in Results", progress = 1)
  list(dir = dir, table = tab, status = st, failures = fails)
}

# ---- the cost box of the Design tab (task 13 part D4): MEASURED times only, never invented ------------------------------
# An index of the stage timings that earlier dev runs recorded (runs/dev/<id>/stages.json with rows.txt, written by
# scripts/13b_design_dev.R; runs/design/<project>/<design>/<id>/rowNN/result.json, written by design_run), this project only.
# One line per measured stage: the row's canonical text, block, method, role, records, fit and predict seconds, run, time.
.time_entries <- function(st, text, run) {
  if (!length(st)) return(NULL); num <- function(x) { x <- suppressWarnings(as.numeric(x %||% NA)); if (length(x) != 1L) NA_real_ else x }
  chr <- function(x) if (is.null(x) || !length(x)) NA_character_ else as.character(x[[1]])
  can <- if (is.na(text)) NA_character_ else tryCatch(design_parse_row(text, "production")$canonical %||% NA_character_, error = function(e) NA_character_)
  rbindlist(lapply(st, function(e) data.table(text = text, canonical = can, stage = as.integer(num(e$stage)), block = chr(e$block), method = chr(e$method), role = chr(e$role),
                                             docs = num(e$docs), fit_s = num(e$fit_s), predict_s = num(e$predict_s), run = run))) }
design_time_index <- function(cfg, root) {
  proj <- cfg$project$name %||% "project"; out <- list()
  for (d in list.dirs(file.path(root, "runs", "dev"), recursive = FALSE)) {
    f <- file.path(d, "stages.json"); rf <- file.path(d, "rows.txt"); if (!file.exists(f) || !file.exists(rf)) next
    pc <- tryCatch(suppressWarnings(yaml::read_yaml(file.path(d, "config.yml")))$project$name, error = function(e) NULL); if (!identical(pc %||% "project", proj)) next
    s <- tryCatch(jsonlite::read_json(f), error = function(e) NULL); rows <- readLines(rf, warn = FALSE)
    for (k in names(s)) { i <- suppressWarnings(as.integer(sub("^row", "", k))); txt <- if (!is.na(i) && i <= length(rows)) rows[i] else NA_character_
      out[[length(out) + 1L]] <- .time_entries(s[[k]], txt, basename(d)) } }
  for (f in Sys.glob(file.path(root, "runs", "design", proj, "*", "*", "row*", "result.json"))) {
    r <- tryCatch(jsonlite::read_json(f), error = function(e) NULL); if (is.null(r$stages)) next
    out[[length(out) + 1L]] <- .time_entries(r$stages, r$text %||% NA_character_, basename(dirname(dirname(f)))) }
  x <- rbindlist(out, fill = TRUE)
  if (!nrow(x)) return(data.table(text = character(), canonical = character(), stage = integer(), block = character(), method = character(), role = character(),
                                  docs = numeric(), fit_s = numeric(), predict_s = numeric(), run = character()))
  x[order(run)]
}
# the dev records of the splits the project uses now (their manifest); NULL when there are none yet
design_dev_available <- function(cfg, root) { f <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  f <- file.path(if (!is.null(v) && !identical(v, "v1")) file.path(f, "versions", v) else f, "manifest.json")
  n <- if (file.exists(f)) tryCatch(jsonlite::read_json(f)$counts$dev, error = function(e) NULL); if (is.null(n)) NULL else as.numeric(n) }
# seconds per parsed row as an earlier dev run of this project measured the same row; NA when none did (nothing is estimated)
design_measured_seconds <- function(cfg, root, rows, n) tryCatch({ k <- design_cost(rows, n, design_time_index(cfg, root), cfg)
  x <- k$seconds[match(seq_along(rows), k$row)]; x[!k$source[match(seq_along(rows), k$row)] %in% "row"] <- NA_real_; x }, error = function(e) rep(NA_real_, length(rows)))
# seconds of one measured stage for n records: fit (on the train core, independent of the dev sample) + predict scaled to n
.stage_seconds <- function(e, n) sum(e$fit_s, na.rm = TRUE) + sum(e$predict_s * n / pmax(e$docs, 1), na.rm = TRUE)
# per parsed row: the seconds on n dev records and the LLM calls (reviewer 2026-11-12: strictly measured is the rule).
# MEASURED (seconds) = the same canonical row measured on dev -> its latest run's stages (fit as measured; predict scaled
# to n when n differs from the measured records -- n_measured says so). A composed row whose steps ALL have a measurement
# gets steps_seconds = the sum of the step measurements (shown as "~ sum of step measurements", grey and labelled, never in
# the total); one step without a measurement -> both NA = "not measured". Never an estimate without a label.
# LLM calls: the same row measured -> the records that reached its LLM steps, scaled to n; otherwise the declared upper bound.
design_cost <- function(rows, n, index, cfg = NULL) {
  out <- rbindlist(fill = TRUE, lapply(seq_along(rows), function(i) { r <- rows[[i]]
    if (!isTRUE(r$ok)) return(data.table(row = i, seconds = NA_real_, source = "error", llm_calls = NA_real_, llm_bound = FALSE))
    d <- design_declare(r, cfg, NULL); llm_max <- d$llm_calls_per_record_max %||% 0
    m <- index[!is.na(canonical) & canonical == r$canonical]
    if (nrow(m)) { m <- m[run == max(run)]; n0 <- suppressWarnings(max(m$docs, na.rm = TRUE)); if (!is.finite(n0)) n0 <- n
      llm <- m[block %in% names(Filter(function(b) isTRUE(b$llm > 0), DESIGN_BLOCKS))]
      calls <- if (llm_max > 0 && nrow(llm)) sum(llm$docs * vapply(llm$block, function(b) DESIGN_BLOCKS[[b]]$llm, 0), na.rm = TRUE) * n / n0 else llm_max * n
      return(data.table(row = i, seconds = .stage_seconds(m, n), source = "row", llm_calls = calls, llm_bound = llm_max > 0 && !nrow(llm), n_measured = n0)) }
    keys <- list(); res <- design_resolve_row(r, cfg)
    if (!is.na(res)) keys <- list(list(method = res, member = FALSE))
    else for (s in seq_along(r$stages)) { br <- r$stages[[s]]$branches; mem <- length(br) > 1L
      for (b in br) { B <- DESIGN_BLOCKS[[b$id]]
        if (identical(B$kind, "method")) {
          # a cosine step inside a composed row is one rung among many: its time is not looked up by the block alone
          if (is.na(B$method) && identical(b$id, "cosine")) return(data.table(row = i, seconds = NA_real_, source = "not measured", llm_calls = llm_max * n, llm_bound = llm_max > 0))
          keys[[length(keys) + 1L]] <- if (is.na(B$method)) list(block = b$id, member = mem) else list(method = B$method, member = mem) }
        else if (identical(B$kind, "combiner")) keys[[length(keys) + 1L]] <- list(block = b$id, member = FALSE) } }   # preprocessing / representation / layers: inside the scorer's time
    if (!length(keys)) return(data.table(row = i, seconds = NA_real_, source = "not measured", llm_calls = llm_max * n, llm_bound = llm_max > 0))
    sec <- 0
    for (k in keys) { e <- if (!is.null(k$method)) index[!is.na(method) & method == k$method] else index[!is.na(block) & block == k$block]
      if (!nrow(e)) return(data.table(row = i, seconds = NA_real_, source = "not measured", llm_calls = llm_max * n, llm_bound = llm_max > 0))
      pref <- e[(role == "member") == k$member]; e <- if (nrow(pref)) pref else e; sec <- sec + .stage_seconds(e[.N], n) }
    data.table(row = i, seconds = NA_real_, source = "steps", llm_calls = llm_max * n, llm_bound = llm_max > 0, steps_seconds = sec) }))
  for (k in c("n_measured", "steps_seconds")) if (!k %in% names(out)) out[, (k) := NA_real_]
  out
}

# ---- the Design tab's background job (R/jobs.R; one job app-wide): a SAVED design on dev ----------------------------------
design_run_job <- function(root, design_path, sample_n = 10000L, cfg_path = NULL, cfg = NULL, engine_root = root, resume_dirs = NULL) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); invisible(plugins_load(engine_root))
  job_progress(stage = "design run (dev)")
  sha <- design_load(design_path)$content_sha256        # Resume (task 16 part B): the interrupted run of the same saved design
  rd <- Filter(function(x) dir.exists(x) && !file.exists(file.path(x, "summary.json")) &&
                 identical(tryCatch(jsonlite::read_json(file.path(x, "status.json"))$content_sha256, error = function(e) NULL), sha), as.character(resume_dirs %||% character()))
  if (length(rd)) cat("resuming the interrupted run", rd[[1]], "\n")
  r <- design_run(cfg, root, design_path, sample_n = if (is.na(sample_n %||% NA)) NULL else as.integer(sample_n), resume_dir = if (length(rd)) rd[[1]] else NULL,
                  progress = function(stage, frac, el, eta) cat(sprintf("[%3.0f%%] %s (elapsed %.0fs%s)\n", 100 * frac, stage, el, if (is.na(eta)) "" else sprintf(", ETA %.0fs", eta))))
  cat(sprintf("design run: %d rows on dev, %d failed -> %s\n", nrow(r$table), sum(r$status$state == "failed"), r$dir))
  invisible(list(dir = r$dir, table = r$table))
}
# the last harness run per registered method in this project (runs/<id>/summary.json): shown per row as "last harness run",
# labelled with its mode; not part of the dev total (it fitted on train and predicted the evaluation set of that run).
# Newest run first, stopping when every asked method is found; what a run folder holds is read once per session (memo).
.harness_memo <- new.env(parent = emptyenv())
.run_project_name <- function(x) { l <- tryCatch(suppressWarnings(readLines(file.path(x, "config.yml"), n = 400L, warn = FALSE)), error = function(e) character())
  i <- grep("^project:", l); if (!length(i)) return("project"); j <- grep("^\\s+name:", l); j <- j[j > i[1]]
  if (!length(j)) "project" else trimws(gsub("[\"']", "", sub("^\\s+name:\\s*", "", l[j[1]]))) }
design_harness_times <- function(cfg, root, methods) {
  proj <- cfg$project$name %||% "project"; methods <- unique(methods[!is.na(methods)])
  empty <- data.table(method = character(), seconds = numeric(), mode = character(), run = character()); if (!length(methods)) return(empty)
  d <- list.dirs(file.path(root, "runs"), recursive = FALSE); d <- rev(sort(d[grepl("^[0-9]{8}_[0-9]{6}_", basename(d))])); out <- list()
  for (x in d) { m <- .harness_memo[[x]]
    if (is.null(m)) { f <- file.path(x, "summary.json"); s <- if (file.exists(f)) tryCatch(jsonlite::read_json(f), error = function(e) NULL) else NULL
      m <- if (is.null(s$method) || is.null(s$total_seconds)) list(method = NA_character_)
           else list(method = as.character(s$method), seconds = as.numeric(s$total_seconds), mode = as.character(s$mode %||% NA), project = .run_project_name(x))
      if (!is.null(s) || !file.exists(f)) assign(x, m, envir = .harness_memo) }
    if (is.na(m$method) || !m$method %in% methods || !identical(m$project, proj) || !is.null(out[[m$method]])) next
    out[[m$method]] <- data.table(method = m$method, seconds = m$seconds, mode = m$mode, run = basename(x))
    if (length(out) == length(methods)) break }
  if (length(out)) rbindlist(out) else empty
}
