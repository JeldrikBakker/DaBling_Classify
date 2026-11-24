# R/population.R -- the UNLABELLED POPULATION path (task 15 part A2, reviewer 2026-11-13). The population is the project's
# intake file with role "unlabelled" (screen 1): the records the pipeline is applied to in production, no labels.
#
#   1. Scoring. A promoted row -- or, under the RESEARCH policy only, a dev row (a "dev fit": the row fitted on the train
#      core as the dev runs fit it, calibrated and thresholded on dev; never measured on the locked test set, and labelled
#      so everywhere) -- scores the population with production_predict() (R/production.R), the export's own predict:
#      the output contract + calibrated score + route + the threshold used. Its own run artefact under
#      runs/population/<project>/<id>/ (population_predictions.parquet, members.parquet, units.parquet, population.json,
#      summary.json). No test set is read and nothing is written to the lockbox log (tested).
#   2. Audit (first phase). audit_frame(role = "unlabelled") gives the units of a population run with their rank-1 code,
#      calibrated score p, the class threshold t and the route. The audit frame is the AUTO-CODED part (route "auto",
#      p >= t); the threshold-weighted design (R/sampling.R) draws PPS on records x g, g highest just above t, on the
#      normalised margin (p - t) / (1 - t) -- with one global threshold exactly the existing design; Poisson, every pi
#      exact and stored. This is the real first-phase audit (the second-phase audit of task 14 is the test-subsample case).
#   3. Coding. Coding batches are drawn from the ROUTED units (route "manual", p < t); labels with purpose coding go to the
#      reference set and the train pool (set "unlabelled": never a test-split unit). The round bookkeeping of task 12
#      (round_add) records the population run, the audit, the thresholds and the check of the previous threshold.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

POPULATION_ROLE <- "unlabelled"
POPULATION_DEV_LABEL <- "dev row (research policy): fitted on the train core, calibrated and thresholded on dev; not measured on the locked test set"

# the project's population file (the first intake file with role "unlabelled"), or NULL
proj_population_path <- function(cfg) {
  f <- Filter(function(x) identical(x$role, POPULATION_ROLE), intake_files(cfg)); if (length(f)) f[[1]]$path else NULL
}
population_dir <- function(cfg, root) file.path(root, "runs", "population", cfg$project$name %||% "project")
population_fit_root <- function(cfg, root) file.path(root, "runs", "population_fit", cfg$project$name %||% "project")
is_population_run <- function(run_dir) file.exists(file.path(run_dir, "population.json"))
.pop_id <- function() paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_", substr(digest::digest(stats::runif(1)), 1, 6))
.pop_rel <- function(root, d) { r <- paste0(normalizePath(root), "/"); x <- normalizePath(d); if (startsWith(x, r)) substring(x, nchar(r) + 1L) else x }

# ---- a dev row fitted for scoring (research policy only) -----------------------------------------------------------------------
population_fit_dev <- function(cfg, root, design, row, by = "user") {
  d <- if (is.character(design)) design_load(design) else design
  if (is.null(d$version) || is.null(d$content_sha256)) stop("POPULATION: only a saved design is fitted", call. = FALSE)
  if (!identical(d$policy, "research")) stop("POPULATION: a dev row scores the population only under the research policy; under the production policy promote the row first", call. = FALSE)
  if (row < 1L || row > length(d$rows)) stop(sprintf("POPULATION: the design has %d rows", length(d$rows)), call. = FALSE)
  r <- design_parse_row(d$rows[[row]]$text, d$policy); if (!r$ok) stop("POPULATION: the row has errors: ", paste(r$errors, collapse = "; "), call. = FALSE)
  if (.row_has(r, "rag") || .row_has(r, "tiebreak") || any(vapply(r$stages, function(s) any(vapply(s$branches, function(b) identical(b$id, "rerank") && "llm" %in% b$args$positional, TRUE)), TRUE)))
    stop("POPULATION: a row with an LLM step or the tie-breaker is not scored here (token budget 0; the tie-breaker refits on training texts)", call. = FALSE)
  out <- file.path(population_fit_root(cfg, root), .pop_id()); dir.create(out, recursive = TRUE); job_note_run(out)
  ctx <- design_ctx_dev(cfg, root); cf <- ctx$cfg; cf$.run_dir <- out; cf$.keep_model <- TRUE                       # the test file is not read
  holder <- new.env(); id <- design_row_method(r, d$objective, d$policy, root, holder); m <- get_method(id)
  model <- m$fit(ctx$core[, .(doc_id, text)], ctx$core$label, ctx$ct$class_text, cf)
  for (k in ls(model$ctx$models)) ft_model_release(get(k, envir = model$ctx$models), keep = TRUE, record_dir = out)
  dp <- as.data.table(model$dev_pred)[rank == 1L, .(doc_id, pred = code, score)]
  dev_tab <- merge(dp, ctx$truth[, .(doc_id, true = true_code)], by = "doc_id")
  cal <- fit_calibration(dev_tab$score, as.integer(!is.na(dev_tab$pred) & dev_tab$pred == dev_tab$true), split = "dev", method = cfg$calibrate$method %||% "isotonic")
  saveRDS(list(method_id = id, model = model, calibrator = cal, text_variant = proj_default_text_variant(cfg), valid = ctx$valid, saved = format(Sys.time(), "%Y-%m-%d %H:%M:%S")),
          file.path(out, "artefacts.rds"))
  arrow::write_parquet(dev_tab[, .(doc_id, pred1 = pred, score1 = score, p = apply_calibration(cal, score), hit1 = as.integer(!is.na(pred) & pred == true), true)], file.path(out, "dev_routing.parquet"))
  f <- list(kind = "dev fit", label = POPULATION_DEV_LABEL, project = cfg$project$name %||% "project", design = d$name, design_version = d$version, design_sha256 = d$content_sha256,
            row = row, text = r$text, canonical = r$canonical, method = id, policy = d$policy, objective = d$objective, splits_sha256 = design_splits_sha(cfg, root),
            dev_records = nrow(dev_tab), dev_top1 = mean(dev_tab$pred == dev_tab$true, na.rm = TRUE), by = by, date = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
            test_read = FALSE)
  jsonlite::write_json(f, file.path(out, "fit.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
  list(dir = out, fit = f)
}

# ---- the scorer of a source (a promotion, or a dev fit) ------------------------------------------------------------------------
population_source <- function(run_dir) {
  if (file.exists(file.path(run_dir, "promotion.json"))) { p <- jsonlite::read_json(file.path(run_dir, "promotion.json")); return(list(kind = "promotion", label = "promoted row (measured once on the locked test set)", info = p)) }
  if (file.exists(file.path(run_dir, "fit.json"))) { p <- jsonlite::read_json(file.path(run_dir, "fit.json")); return(list(kind = "dev fit", label = p$label %||% POPULATION_DEV_LABEL, info = p)) }
  stop("POPULATION: the source must be a promotion or a dev fit (", basename(run_dir), " is neither)", call. = FALSE)
}
population_bundle <- function(cfg, root, run_dir) {
  af <- file.path(run_dir, "artefacts.rds")
  if (!file.exists(af)) stop("POPULATION: the source has no saved artefacts (promotions before task 14b are not usable; artefacts are saved at promotion time, never refitted)", call. = FALSE)
  a <- readRDS(af); composed <- startsWith(a$method_id, "designrow_")
  s <- list(cfg = cfg, variant = a$text_variant, method_id = a$method_id, composed = composed)
  list(settings = s, model = a$model, method = production_method(s, a$model), calibrator = a$calibrator, thresholds = production_thresholds(cfg, run_dir), artefacts = a)
}

# ---- score the population ------------------------------------------------------------------------------------------------------
# Scored in chunks of `chunk` records, each written as a checkpoint (task 16 part B); resume_dir: an interrupted scoring of
# this source -- its finished chunks are kept, the rest is scored. Every text is predicted on its own (the property every
# registered method has, tested), so the joined chunks equal one prediction of all records (tested).
POPULATION_CHUNK <- 5000L
population_score <- function(cfg, root, run_dir, by = "user", resume_dir = NULL, chunk = POPULATION_CHUNK) {
  pf <- proj_population_path(cfg); if (is.null(pf)) stop("POPULATION: the project has no file with role 'unlabelled' (add it on screen 1)", call. = FALSE)
  src <- population_source(run_dir); B <- population_bundle(cfg, root, run_dir); t0 <- proc.time()[["elapsed"]]
  full <- proj_path(root, pf); rec <- proj_read_records(cfg, full, label = FALSE); ub <- units_build(cfg, rec, label_col = NULL)
  rc <- units_role_cols(cfg); other <- setdiff(names(rc), "primary")
  cov <- if (length(other)) as.data.frame(stats::setNames(lapply(other, function(k) if (rc[[k]] %in% names(rec)) as.character(rec[[rc[[k]]]]) else rep("", nrow(rec))), other)) else NULL
  out <- resume_dir %||% file.path(population_dir(cfg, root), .pop_id()); dir.create(out, recursive = TRUE, showWarnings = FALSE); job_note_run(out)
  cdir <- file.path(out, "chunks"); dir.create(cdir, showWarnings = FALSE); unlink(file.path(out, "ABORTED"))
  ck <- list(source = basename(run_dir), file_sha256 = digest::digest(file = full, algo = "sha256"), records = nrow(rec), chunk = as.integer(chunk))
  ckf <- file.path(cdir, "checkpoint.json")
  if (file.exists(ckf) && !identical(jsonlite::read_json(ckf), ck)) stop("POPULATION: ", out, " was scored from another source, file or chunk size: nothing to resume", call. = FALSE)
  jsonlite::write_json(ck, ckf, auto_unbox = TRUE)
  texts <- rec[[rc$primary]]; ids <- as.character(rec$orgnr); n <- nrow(rec); starts <- seq.int(1L, max(n, 1L), by = as.integer(chunk))
  for (j in seq_along(starts)) {
    f <- file.path(cdir, sprintf("chunk_%04d.parquet", j)); if (file.exists(f)) next
    rr <- starts[j]:min(n, starts[j] + as.integer(chunk) - 1L)
    pj <- as.data.table(production_predict(B, texts[rr], if (is.null(cov)) NULL else cov[rr, , drop = FALSE], top_k = 10L, ids = ids[rr]))
    arrow::write_parquet(pj, paste0(f, ".tmp")); file.rename(paste0(f, ".tmp"), f)
    job_progress(stage = sprintf("scoring the population: chunk %d of %d", j, length(starts)), progress = j / length(starts))
    job_test_kill_point(sprintf("population_chunk:%d", j)) }                                    # test hook: killed between chunks
  pred <- rbindlist(lapply(seq_along(starts), function(j) as.data.table(arrow::read_parquet(file.path(cdir, sprintf("chunk_%04d.parquet", j))))))
  arrow::write_parquet(pred, file.path(out, "population_predictions.parquet")); unlink(cdir, recursive = TRUE)
  arrow::write_parquet(ub$members, file.path(out, "members.parquet")); arrow::write_parquet(ub$units, file.path(out, "units.parquet"))
  top <- pred[rank == 1L]; auto <- top$route == "auto"; th <- B$thresholds
  info <- list(kind = "population scoring", scope = "population: no test set read, no lockbox entry", project = cfg$project$name %||% "project",
               source = list(kind = src$kind, label = src$label, run = basename(run_dir), dir = .pop_rel(root, run_dir), design = src$info$design, row = src$info$row, text = src$info$text, method = B$artefacts$method_id),
               policy = src$info$policy %||% cfg$policy$information %||% "research",
               file = list(path = pf, sha256 = digest::digest(file = full, algo = "sha256"), records = nrow(rec), units = nrow(ub$units)),
               thresholds = list(target_accuracy = th$target_accuracy, global = th$global, per_class = sum(th$per_class$source == "class"), min_n = th$min_n),
               routed = list(auto_records = sum(auto), manual_records = sum(!auto), auto_share = mean(auto)), by = by, date = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
               seconds = round(proc.time()[["elapsed"]] - t0, 3), test_read = FALSE)
  jsonlite::write_json(info, file.path(out, "population.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
  jsonlite::write_json(list(method = B$artefacts$method_id, mode = "population", source = basename(run_dir), source_kind = src$kind), file.path(out, "summary.json"), auto_unbox = TRUE, pretty = TRUE)
  list(dir = out, info = info)
}
population_runs <- function(cfg, root) {
  d <- list.dirs(population_dir(cfg, root), recursive = FALSE); d <- d[vapply(d, is_population_run, TRUE)]
  rbindlist(lapply(d, function(x) { j <- jsonlite::read_json(file.path(x, "population.json"))
    data.table(kind = "population", dir = x, id = basename(x), method = paste0(j$source$method, if (identical(j$source$kind, "dev fit")) " [dev fit]" else ""), source_kind = j$source$kind, auto_share = j$routed$auto_share) }), fill = TRUE)
}

# ---- the frame of a population run: per unit the rank-1 code, the calibrated score, the class threshold, the route -------------
population_frame <- function(cfg, root, run_dir) {
  pred <- as.data.table(arrow::read_parquet(file.path(run_dir, "population_predictions.parquet"))); mem <- as.data.table(arrow::read_parquet(file.path(run_dir, "members.parquet")))
  fr <- scores_units(pred[, .(doc_id, code, score, rank)], mem)
  top <- merge(pred[rank == 1L, .(doc_id, p = score_calibrated, t = threshold_used, route)], mem[, .(doc_id = as.character(orgnr), unit_id)], by = "doc_id")[, .SD[1], by = unit_id][, doc_id := NULL]
  fr <- merge(fr, top, by = "unit_id")
  fr[, margin := (p - t) / pmax(1 - t, 1e-9)][]
}

# ---- batches from a population run (batch_from_spec, purpose audit / coding) ----------------------------------------------------
population_batch_selection <- function(cfg, root, spec, purpose) {
  s <- function(k, d = NULL) spec[[k]] %||% d; run_dir <- s("source"); seed <- as.integer(s("seed", 1L))
  fr <- population_frame(cfg, root, run_dir); src <- list(run = basename(run_dir), dir = .pop_rel(root, run_dir), role = POPULATION_ROLE)
  if (identical(purpose, "audit")) {
    fr <- fr[!unit_id %in% labelled_units(cfg, root, c("audit", "gold"))][route == "auto"]                            # every audit is fresh; the auto-coded part
    if (!nrow(fr)) stop("BATCH: no auto-coded unit in the population run is left to audit", call. = FALSE)
    x <- if (identical(s("design", "threshold"), "stratified")) design_audit_stratified(copy(fr)[, score1 := p], as.integer(s("size")), as.integer(s("min_per_class", 5L)), seed, pps = !isFALSE(s("pps", TRUE)))
         else design_audit_threshold(copy(fr)[, score1 := margin], as.integer(s("size")), 0, as.numeric(s("g_min", 0.05)), seed)
    x$units[, score1 := fr$p[match(unit_id, fr$unit_id)]]
    x$design$frame <- "first phase: the unlabelled population, auto-coded part (calibrated score >= the class threshold of the population run)"
    if (identical(x$design$kind, "threshold")) { x$design$threshold <- "per class (the population run's thresholds)"; x$design$score <- "normalised margin (p - t) / (1 - t)" }
    src$population <- "auto-coded part (calibrated score >= class threshold)"
  } else {
    x <- design_coding(copy(fr)[, score1 := margin], 0, if (is.null(s("size"))) NULL else as.integer(s("size")), exclude = labelled_units(cfg, root))
    x$units[, score1 := fr$p[match(unit_id, fr$unit_id)]]; x$design$threshold <- "per class (the population run's thresholds)"
    src$population <- "routed records (calibrated score < class threshold)"; src$pools <- "reference set and train pool"
  }
  x$source <- src; x
}

# the job behind screen 5's "Score the population": a promoted row's run, or (research policy) a dev row fitted first
# resume_dirs (task 16 part B, Resume): a finished dev fit of the interrupted job is used again; an unfinished scoring
# folder is continued from its chunks
population_job <- function(root, run_dir = NULL, design_path = NULL, row = NULL, cfg_path = NULL, cfg = NULL, engine_root = root, resume_dirs = NULL,
                           chunk = POPULATION_CHUNK) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); invisible(plugins_load(engine_root))
  rd <- as.character(resume_dirs %||% character()); rd <- rd[dir.exists(rd)]
  fit_done <- Filter(function(x) grepl("/runs/population_fit/", x, fixed = TRUE) && file.exists(file.path(x, "fit.json")), rd)
  if (is.null(run_dir) && length(fit_done)) { run_dir <- fit_done[[1]]; cat("resuming: the dev fit", run_dir, "is used again\n") }
  if (is.null(run_dir)) { job_progress(stage = "fitting the dev row (research policy)"); run_dir <- population_fit_dev(cfg, root, design_path, as.integer(row))$dir }
  open_out <- Filter(function(x) grepl("/runs/population/", x, fixed = TRUE) && !file.exists(file.path(x, "population.json")), rd)
  if (length(open_out)) cat("resuming the scoring in", open_out[[1]], "\n")
  job_progress(stage = "scoring the population"); r <- population_score(cfg, root, run_dir, resume_dir = if (length(open_out)) open_out[[1]] else NULL, chunk = chunk)
  cat(sprintf("population: %d records, %d units, %.1f%% auto -> %s\n", r$info$file$records, r$info$file$units, 100 * r$info$routed$auto_share, r$dir)); invisible(r$dir)
}
