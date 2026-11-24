# R/run_benchmark.R -- the shared benchmark core. Both scripts/02_harness.R (CLI) and
# gui_run_benchmark() call this, so the GUI and the CLI cannot drift apart (the parity test guards
# the wiring: config, seed, order). Engine files + method files must be sourced before calling.
# Behaviour is identical to the previous inline harness body; nothing here changed but the wrapping.
# No side effects at source time.

suppressMessages({library(arrow); library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# Runs one method/variant end-to-end and writes a run folder. Returns the run id, dir and metrics.
run_benchmark <- function(cfg, method_id = "M0a_majority", text_variant = NULL,
                          mode = c("sample", "full"), sample_n = 10000L, predict_text = NA_character_,
                          root = project_root(), regression = FALSE, splits_version = NULL, promote = NULL, run_id = NULL) {
  mode <- match.arg(mode)
  lockbox_check(method_id, mode, regression, promote, project = cfg$project$name, root = root)   # before anything is read: a full run is a regression or a promotion
  # the document-text variant defaults to the project's configured default variant (not a hard-wired
  # "activity_purpose", which only exists for the Norwegian project).
  if (is.null(text_variant) || !nzchar(text_variant)) text_variant <- proj_default_text_variant(cfg)
  # refresh the hardware fingerprint's Ollama model block; robust if Ollama is down (NA fields).
  if (exists("ensure_hardware_fingerprint"))
    try({ pc <- llm_resolve(cfg)
          ensure_hardware_fingerprint(file.path(root, "runs", "hardware.json"), pc$model %||% "qwen3:14b", pc$base_url, pc$provider) }, silent = TRUE)
  method <- get_method(method_id)
  # classification.source = none: no class texts exist, so only supervised methods (needs_labels) run;
  # the label-free methods score documents against class texts and cannot (point 7).
  has_class <- proj_classification_source(cfg) != "none"
  if (!has_class && !isTRUE(method$needs_labels))
    stop(sprintf("method '%s' needs class texts, but classification.source is 'none' for this project; only supervised methods run.",
                 method_id), call. = FALSE)
  t_all <- proc.time()[["elapsed"]]
  run <- start_run(cfg, method = method_id, mode = mode, label = text_variant, run_id = run_id)   # run_id: resume an interrupted run (task 16)
  cfg$.run_dir <- run$dir   # methods that persist a model on disk (e.g. fastText) write it here
  cat(sprintf("run %s  method=%s  text=%s  mode=%s%s\n", run$id, method_id, text_variant, mode,
              if (mode == "sample") sprintf(" (n=%d)", sample_n) else ""))

  train_path <- proj_path(root, cfg$paths$train); test_path <- proj_path(root, cfg$paths$test)
  if (mode == "sample") {
    set.seed(cfg$run$seed)
    samp_one <- function(path, out) {
      d <- as.data.table(read_parquet(path)); if (nrow(d) > sample_n) d <- d[sample(.N, sample_n)]
      write_parquet(d, out); out
    }
    train_path <- samp_one(train_path, file.path(run$dir, "sample_train.parquet"))
    test_path  <- samp_one(test_path,  file.path(run$dir, "sample_test.parquet"))
  }

  # ---- splits + valid divisions (D-B7 exclusion) ----
  # Full-mode splits + class text are project-scoped so a second project cannot clobber the first's.
  # cfg$paths$splits / cfg$paths$class_text default to the historical shared locations, so the
  # Norwegian project (which sets neither) is byte-identical; other projects set project-specific paths.
  # D-C5: in full mode the canonical splits are READ and verified against their sealed content hashes
  # (an optional versioned set via splits_version); the harness never writes splits/ or data/processed/.
  # Derived class texts are rebuilt in memory and a copy goes to the run folder. Sample mode generates
  # throw-away splits inside the run folder.
  ct_path <- file.path(run$dir, "class_text.parquet")
  t <- proc.time()[["elapsed"]]
  excl <- cfg$eval$exclude_divisions %||% character()
  if (mode == "full") {
    splits_dir <- file.path(root, cfg$paths$splits %||% "splits")
    # the version locked on screen 1B (cfg$setup) unless the caller names one; "v1" = the canonical set
    splits_version <- splits_version %||% cfg$setup$splits_version
    if (!is.null(splits_version) && !identical(splits_version, "v1")) splits_dir <- file.path(splits_dir, "versions", splits_version)
    sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = test_path)
    all_truth <- txt_sort(unique(sp$test$div2))
    valid_div <- setdiff(cfg$eval$valid_divisions %||% all_truth, excl)
    sub <- splits_eval_subsample(cfg, sp, valid_div, dir = splits_dir)
  } else {
    splits_dir <- file.path(run$dir, "splits")
    sp <- make_splits(cfg, train_path = train_path, test_path = test_path, out_dir = splits_dir)
    all_truth <- txt_sort(unique(sp$test$div2))
    valid_div <- setdiff(cfg$eval$valid_divisions %||% all_truth, excl)
    sub <- make_eval_subsample(cfg, sp$test[div2 %in% valid_div], out_dir = splits_dir)
  }
  log_stage(run, "splits", proc.time()[["elapsed"]] - t)
  cat(sprintf("splits: train=%d dev=%d test=%d | valid divisions=%d (excl %s) | subsample n=%d sum_w=%.0f\n",
              sp$manifest$counts$train, sp$manifest$counts$dev, sp$manifest$counts$test,
              length(valid_div), paste(excl, collapse = ","), sub$n, sub$sum_weights))

  # ---- class texts (skipped entirely when classification.source = none) ----
  t <- proc.time()[["elapsed"]]
  ct <- if (has_class) build_class_text(cfg, train_path = train_path, out_path = ct_path)
        else list(class_text = NULL, class_codes = NULL)
  cfg$.class_codes <- ct$class_codes   # fine-code titles for the max-over-codes method
  if (has_class) {
    # task 11: the class texts of the label-free rungs come from LAYERS (R/layers.R): built in memory from the same
    # sources, each matched to its stored, inspected version (full mode: a build that differs from every stored version
    # is fatal; sample mode inherits the state of the latest version), composed per rung in the method's fit.
    cfg$.layers <- layers_attach(cfg, root, layers_build(cfg, root, ct), strict = identical(mode, "full"), inherit = identical(mode, "sample"))
    .write_layers_used(cfg$.layers, NULL, run$dir)       # rewritten with the rung's parameters once every layer is attached
    klass_path <- proj_path(root, cfg$paths$klass_notes %||% "")
    if (nzchar(cfg$paths$klass_notes %||% "") && file.exists(klass_path))     # kept for the reports: the notes split per code
      write_parquet(build_class_codes_notes(ct$class_codes, klass_path, proj_default_variant_key(cfg)), file.path(run$dir, "class_notes_split.parquet"))
  }
  log_stage(run, "class_text", proc.time()[["elapsed"]] - t)

  # ---- the unit tables (task 10 part B, D-D2): unique raw text-role tuples with weights, built in memory ----
  # The document text of every record comes through its unit (the same function of the same role values).
  # D-D5: a stored artefact for the same file content must equal this build (fatal HARD CHECK otherwise).
  t <- proc.time()[["elapsed"]]
  rec_train <- proj_read_records(cfg, train_path); rec_test <- proj_read_records(cfg, test_path)
  ub_train <- units_build(cfg, rec_train); ub_test <- units_build(cfg, rec_test)
  units_status <- if (mode == "full") c(train = units_verify(cfg, root, "train", ub_train, train_path),
                                        test  = units_verify(cfg, root, "test",  ub_test,  test_path)) else c(train = "sample", test = "sample")
  train_text <- units_record_text(cfg, ub_train, text_variant, rec_train); test_text <- units_record_text(cfg, ub_test, text_variant, rec_test)
  rm(rec_train, rec_test)
  if (identical(sp$manifest$layout, "pooled")) {        # a setup version that reassigned records across the files
    train_text <- test_text <- rbind(train_text, test_text)
  }
  # train_count (records in the train file with the same normalised primary text); seen = train_count > 0 must
  # reproduce the sealed D-B1 flag for every test record (HARD CHECK)
  # (counted over the records of the version's train set incl. dev; for version 1 that is the whole train file)
  rec_key <- rbind(data.table(file = "train", orgnr = ub_train$members$orgnr, text_key = ub_train$units$text_key[match(ub_train$members$unit_id, ub_train$units$unit_id)]),
                   data.table(file = "test",  orgnr = ub_test$members$orgnr,  text_key = ub_test$units$text_key[match(ub_test$members$unit_id, ub_test$units$unit_id)]))
  pooled <- identical(sp$manifest$layout, "pooled")     # ids are unique across the files only where a version requires it
  tk_train <- rec_key[(pooled | file == "train") & orgnr %in% sp$train$orgnr, .(train_count = .N), by = text_key]
  test_tc <- rec_key[(pooled | file == "test") & orgnr %in% sp$test$orgnr][, train_count := tk_train$train_count[match(text_key, tk_train$text_key)]][is.na(train_count), train_count := 0L]
  chk <- merge(sp$test[, .(orgnr, seen_in_train)], test_tc[, .(orgnr, train_count)], by = "orgnr")
  if (nrow(chk) != nrow(sp$test) || any((chk$train_count > 0L) != chk$seen_in_train))
    stop(sprintf("HARD CHECK failed: train_count > 0 differs from the sealed seen_in_train flag for %d of %d test records",
                 sum((chk$train_count > 0L) != chk$seen_in_train) + abs(nrow(sp$test) - nrow(chk)), nrow(sp$test)), call. = FALSE)
  log_stage(run, "units", proc.time()[["elapsed"]] - t)
  train_core <- merge(sp$train[split == "train" & div2 %in% valid_div], train_text, by = "orgnr")
  dev_valid  <- merge(sp$train[split == "dev"   & div2 %in% valid_div], train_text, by = "orgnr")
  cfg$.tuning <- list(docs = dev_valid[, .(doc_id = orgnr, text)], labels = dev_valid$div2)
  cfg$.valid_div <- valid_div
  # part-B layers a rung needs: data terms from THIS train core (never dev/test); layers the harness does not build itself
  # (embeddings: an explicit, approved call) from their stored version; each matched to its stored, inspected version
  need <- c(method$rung$layers, method$rung$neg$layers)
  stored_only <- setdiff(need[!need %in% c("titles", "titles_top", "data_terms")], names(cfg$.layers))   # layers built by an explicit step
  if (has_class && ("data_terms" %in% need || length(stored_only))) {
    add <- list()
    if ("data_terms" %in% need) add$data_terms <- data_terms_layer(cfg, ct, train_core[, .(doc_id = orgnr, text)], train_core$div2)
    for (id in stored_only) add[[id]] <- layer_load_stored(cfg, root, id)
    add <- Filter(Negate(is.null), add)
    cfg$.layers <- c(cfg$.layers, layers_attach(cfg, root, add, strict = identical(mode, "full"), inherit = identical(mode, "sample")))
  }
  if (has_class) .write_layers_used(cfg$.layers, method$rung, run$dir, cfg)
  # task 13 part 0c: a regression run must use the layer versions of its reference (before the fit, before any metric or log)
  lockbox_check_layers(cfg, root, method_id, mode, regression, if (has_class) cfg$.layers else list(), method$rung, run$dir)

  # ---- fit ----
  t <- proc.time()[["elapsed"]]
  model <- method$fit(train_core[, .(doc_id = orgnr, text)], train_core$div2, ct$class_text, cfg)
  log_stage(run, "fit", proc.time()[["elapsed"]] - t)

  # ---- predict on the evaluation subsample (TEST read -> lockbox) ----
  t <- proc.time()[["elapsed"]]
  log_test_access(run, method_id, if (mode == "sample") "subsample_sample" else "subsample", regression = regression, promote = promote)
  if (!is.na(predict_text)) {
    variant <- sub("^enriched_", "", predict_text)
    enr <- as.data.table(read_parquet(file.path(root, cfg$paths$text_enrich %||%
             "data/processed/doc_enrich_v0.3_subsample.parquet")))
    raw_fb <- merge(sub$subsample[, .(orgnr)], test_text, by = "orgnr")
    enr_sub <- merge(sub$subsample[, .(orgnr)], enr, by = "orgnr")
    etext <- enriched_doc_text(enr_sub, variant, raw_fb)
    sub_docs <- merge(sub$subsample[, .(orgnr)], etext, by = "orgnr")[, .(doc_id = orgnr, text)]
  } else {
    sub_docs <- merge(sub$subsample, test_text, by = "orgnr")[, .(doc_id = orgnr, text)]
  }
  pred <- predict_units(method, model, sub_docs, top_k = 10L)   # D-C2; one prediction per distinct text, expanded
  code_universe <- setdiff(txt_sort(unique(c(sp$train$div2, sp$test$div2))), excl)
  validate_contract(pred, valid_codes = code_universe)
  write_parquet(pred, file.path(run$dir, "predictions.parquet"))
  log_stage(run, "predict", proc.time()[["elapsed"]] - t)

  # ---- predict on the full valid test set (skipped in --predict-text mode) ----
  t <- proc.time()[["elapsed"]]
  if (is.na(predict_text)) {
    log_test_access(run, method_id, if (mode == "sample") "full_valid_sample" else "full_valid", regression = regression, promote = promote)
    full_valid <- merge(sp$test[div2 %in% valid_div], test_text, by = "orgnr")[, .(doc_id = orgnr, text)]
    pred_full <- predict_units(method, model, full_valid, top_k = 10L)
    write_parquet(pred_full, file.path(run$dir, "predictions_full.parquet"))
    excl_recs <- sp$test[div2 %in% excl]
    if (nrow(excl_recs)) {
      excl_docs <- merge(excl_recs, test_text, by = "orgnr")[, .(doc_id = orgnr, text)]
      pred_excl <- predict_units(method, model, excl_docs, top_k = 1L)
      write_parquet(pred_excl[rank == 1L, .(doc_id, code, score)], file.path(run$dir, "predictions_excluded.parquet"))
    }
  } else pred_full <- pred
  log_stage(run, "predict_full", proc.time()[["elapsed"]] - t)
  cat(sprintf("%s: predictions subsample=%d full=%d (contract OK)\n", method_id, nrow(pred), nrow(pred_full)))

  # ---- evaluation: metrics, uncertainty, calibration, coverage, cost ----
  t <- proc.time()[["elapsed"]]
  topk <- as.integer(cfg$eval$topk %||% c(1L, 5L, 10L))
  truth <- sub$subsample[, .(doc_id = orgnr, true_code = div2)]
  meta  <- sub$subsample[, .(doc_id = orgnr, weight, seen_in_train)]
  dd <- build_eval_table(pred, truth, meta, topk)                     # per evaluation record (bootstrap, calibration, artefacts)
  dd_u <- build_eval_table_units(pred, sub_docs, truth, meta, topk)   # per unit: (text, truth, seen), weight = sum of record weights
  # Reported metrics: on the expanded records (byte-identical to the references; reviewer decision (b), D-D6). The same
  # metrics on the unit table are computed in every run and must agree up to the order of summation: relative
  # difference |a - b| / max(1, |b|) <= 1e-12 (weighted counts reach ~1e5, where one unit in the last place is ~1e-11).
  mets <- compute_metrics_strata(dd, valid_div, topk)
  ud <- metrics_diff(compute_metrics_strata(dd_u, valid_div, topk), mets); unit_diff <- ud$abs
  if (is.na(ud$rel) || ud$rel > 1e-12)
    stop(sprintf("HARD CHECK failed: metrics on the unit table differ from the metrics on the records (max relative diff %s at %s)",
                 format(ud$rel), ud$key), call. = FALSE)
  boot <- bootstrap_metrics(dd, valid_div, B = as.integer(cfg$bootstrap$B),
                            seed = cfg$bootstrap$seed, topk = topk)

  dev_pred <- predict_units(method, model, dev_valid[, .(doc_id = orgnr, text)], top_k = 10L)
  # part D1 rule: the fastText model is kept only with --keep-model or for a promotion (hash and settings recorded)
  if (exists("ft_model_release", mode = "function")) ft_model_release(model, keep = isTRUE(cfg$.keep_model) || (!is.null(promote) && nzchar(trimws(promote))), record_dir = run$dir)
  dev_tab <- merge(dev_pred[rank == 1L, .(doc_id, score, pred = code)],
                   dev_valid[, .(doc_id = orgnr, true = div2)], by = "doc_id")
  dev_cal  <- data.table(score = dev_tab$score,
                         correct = as.integer(!is.na(dev_tab$pred) & dev_tab$pred == dev_tab$true), weight = 1)
  test_cal <- data.table(score = dd$score1, correct = as.integer(dd$hit1), weight = dd$weight)
  calrep <- calibration_report(dev_cal, test_cal, method = cfg$calibrate$method %||% "isotonic",
                               n_bins = cfg$calibrate$n_bins %||% 10L)
  cov <- coverage_curve(calrep$calibrated_score, dd$hit1, dd$weight)
  mtim <- model$timings
  cost <- cost_summary(run$stages, n_docs = data.table::uniqueN(pred$doc_id), llm = NULL,
                       hardware_path = file.path(run$dir, "hardware.json"))
  cost$fit_seconds <- unname(vapply(run$stages, function(s) if (s$stage == "fit") s$seconds else NA_real_, numeric(1)))
  cost$fit_seconds <- cost$fit_seconds[!is.na(cost$fit_seconds)][1]
  cost$method_timings <- mtim
  log_stage(run, "evaluate", proc.time()[["elapsed"]] - t)

  wshare <- dd[, .(w = sum(weight)), by = true][, .(true, share = w / sum(w))]
  pop_share_largest <- max(wshare$share)
  acc_w <- mets$overall$weighted$accuracy
  # M0a predicts ONE division (the most frequent in TRAIN) for every document, so its weighted accuracy must equal the
  # population share of THAT division in the evaluation population. On full data this is the largest division (same
  # as before); on small samples/fixtures the largest in train and in the evaluation population may differ (D-C6).
  pop_share_predicted <- NA_real_
  if (method_id == "M0a_majority" && data.table::uniqueN(dd$pred1) == 1L) {
    pop_share_predicted <- sum(wshare[true == dd$pred1[1], share]); if (!length(pop_share_predicted)) pop_share_predicted <- 0 }
  check_ok <- if (method_id == "M0a_majority") isTRUE(abs(acc_w - pop_share_predicted) < 1e-8) else NA

  wj <- function(x, name) jsonlite::write_json(x, file.path(run$dir, name),
                                               auto_unbox = TRUE, pretty = TRUE, null = "null")
  if (!is.null(model$model_size_bytes)) cost$model_size_bytes <- model$model_size_bytes
  wj(mets, "eval_metrics.json"); wj(boot, "eval_bootstrap.json"); wj(cost, "eval_cost.json")
  wj(list(before = calrep$before[c("table","ece","brier")], after = calrep$after[c("table","ece","brier")],
          calibrator_kind = calrep$calibrator$kind,
          coverage_at_95 = cov$coverage_at_95, coverage_at_90 = cov$coverage_at_90), "eval_calibration.json")
  write_parquet(cov$curve, file.path(run$dir, "coverage_curve.parquet"))
  # task 14 part A: the per-record calibrated score (the coverage curve's input) for the coverage CI and the routing slider
  write_parquet(data.table(doc_id = dd$doc_id, p = calrep$calibrated_score), file.path(run$dir, "eval_calibrated.parquet"))
  # task 14b part A (reviewer decision 2): a PROMOTION saves its fitted artefacts -- the model, the calibrator and the dev
  # table the routing thresholds are fitted on -- so the production export packages them and never refits. Other runs
  # (regression, sample) write nothing new.
  if (!is.null(promote) && nzchar(trimws(promote))) {
    saveRDS(list(method_id = method_id, model = model, calibrator = calrep$calibrator, text_variant = text_variant, valid = valid_div,
                 saved = format(Sys.time(), "%Y-%m-%d %H:%M:%S")), file.path(run$dir, "artefacts.rds"))
    write_parquet(dev_tab[, .(doc_id, pred1 = pred, score1 = score, p = apply_calibration(calrep$calibrator, score), hit1 = as.integer(!is.na(pred) & pred == true), true)],
                  file.path(run$dir, "dev_routing.parquet"))
  }
  write_parquet(dd, file.path(run$dir, "eval_docs.parquet"))
  write_parquet(dd_u[, !"text"], file.path(run$dir, "eval_units.parquet"))
  wj(list(version = UNITS_VERSION, artefact = as.list(units_status),
          train_file = list(records = nrow(ub_train$members), units = nrow(ub_train$units)),
          test_file = list(records = nrow(ub_test$members), units = nrow(ub_test$units)),
          eval_records = nrow(dd), eval_units = nrow(dd_u), predicted_texts_eval = attr(pred, "n_units"),
          predicted_texts_full = attr(pred_full, "n_units") %||% NA, max_abs_diff_units_vs_records = unit_diff, max_rel_diff_units_vs_records = ud$rel, max_rel_diff_key = ud$key,
          fit_weights = method$fit_weights %||% "expand"), "eval_units.json")
  write_parquet(dd[, .(w = sum(weight)), by = .(true, pred1)], file.path(run$dir, "confusion.parquet"))
  write_parquet(mets$overall$weighted$per_division, file.path(run$dir, "per_division.parquet"))
  if (!is.null(model$best_cost)) wj(list(best_cost = model$best_cost, cost_grid = model$cost_grid,
       dev_accuracy = model$dev_accuracy, vocab_size = model$vocab_size,
       n_train = model$n_train, timings = model$timings), "model_tuning.json")
  if (!is.null(model$params))
    wj(list(route = "CRAN fastText 1.0.8", params = model$params,
            fit_seconds = model$fit_seconds, model_size_bytes = model$model_size_bytes,
            model_size_mb = round((model$model_size_bytes %||% NA) / 1e6, 1)), "model_tuning.json")

  cat(sprintf("metrics(weighted): acc=%.4f top5=%.4f top10=%.4f macroF1=%.4f wF1=%.4f | classes=%d\n",
              acc_w, mets$overall$weighted$topk$top5, mets$overall$weighted$topk$top10,
              mets$overall$weighted$macro_f1, mets$overall$weighted$weighted_f1,
              length(mets$overall$valid_divisions)))
  if (method_id == "M0a_majority")
    cat(sprintf("HARD CHECK weighted-acc == pop share of the predicted division: %.6f == %.6f -> %s\n",
                acc_w, pop_share_predicted, if (isTRUE(check_ok)) "OK" else "FAIL"))
  if (identical(check_ok, FALSE)) {            # a failed hard check stops the run, in sample mode too
    writeLines(sprintf("aborted: HARD CHECK failed (weighted accuracy %.8f vs population share %.8f) at %s", acc_w, pop_share_predicted, format(Sys.time())),
               file.path(run$dir, "ABORTED"))
    stop(sprintf("HARD CHECK failed for M0a_majority: weighted accuracy %.8f != population share of the predicted division %.8f", acc_w, pop_share_predicted), call. = FALSE)
  }
  if (!is.null(model$best_cost))
    cat(sprintf("M0b: best_cost=%.3g grid=[%s] vocab=%d fit=%.1fs tune=%.1fs vec=%.1fs\n",
                model$best_cost, paste(model$cost_grid, collapse = ","), model$vocab_size,
                model$timings$fit, model$timings$tune, model$timings$vectorize))
  cat(sprintf("calib=%s ECE %.4f->%.4f | coverage@>=95%%=%.3f @>=90%%=%.3f\n",
              calrep$calibrator$kind, calrep$before$ece, calrep$after$ece,
              cov$coverage_at_95, cov$coverage_at_90))

  total <- proc.time()[["elapsed"]] - t_all
  finish_run(run, extra = list(
    method = method_id, text_variant = text_variant,
    predict_text = predict_text %||% NA,
    n_predictions = nrow(pred), subsample_n = sub$n,
    subsample_sum_weights = sub$sum_weights, seen_share = sp$seen_share,
    n_valid_divisions = length(mets$overall$valid_divisions),
    weighted_accuracy = acc_w, weighted_macro_f1 = mets$overall$weighted$macro_f1,
    pop_share_largest = pop_share_largest, pop_share_predicted = pop_share_predicted, hard_check_ok = check_ok,
    best_cost = model$best_cost %||% NA, wall_seconds = total))
  cat(sprintf("DONE %s %s in %.1fs -> %s\n", method_id, mode, total, run$dir))
  invisible(list(run_id = run$id, run_dir = run$dir, metrics = mets, weighted_accuracy = acc_w))
}

# the layers of a run, with the rung's parameters (negative weight, hierarchy preset): a run parameter is never silent
.write_layers_used <- function(layers, rung, dir, cfg = NULL) {
  u <- lapply(layers, function(x) list(kind = x$kind, version = x$version %||% NA, seen = isTRUE(x$seen),
                                       content_sha256 = x$content_sha256, inherited = isTRUE(x$inherited)))
  if (!is.null(rung$neg) || !is.null(rung$hier) || !is.null(rung$resolve))
    u$.rung <- list(layers = rung$layers, neg_layers = rung$neg$layers, neg_weight = rung$neg$weight, hier = rung$hier,
                    resolve = if (!is.null(rung$resolve)) lapply(.rung_resolutions(cfg, rung, layers), function(r) list(name = r$name, version = r$version, sha256 = r$sha256, counts = r$counts)))
  jsonlite::write_json(u, file.path(dir, "layers_used.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")
}

# ---- the lockbox rule (after task 11) ----------------------------------------------------------------------------------
# A full run reads the locked test set. It is either a REGRESSION run -- allowed only for a method with a reference run in
# tests/reference (the gates; scope "regression", not counted) -- or a PROMOTION, which needs an explicit reason
# (--promote "<reason>"; scope "promotion", counted, the reason logged). Anything else is refused before any data is
# read; exploration belongs in sample mode or on dev (scripts/11b_layer_rungs_dev.R).
reference_methods <- function(ref_dir = file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "tests", "reference")) {
  f <- list.files(ref_dir, pattern = "^summary\\.json$", recursive = TRUE, full.names = TRUE)
  sort(unique(vapply(f, function(x) tryCatch(as.character(jsonlite::read_json(x)$method), error = function(e) NA_character_), "")))
}
# task 13 part 0c (reviewer decision 2026-11-05): a regression is a regression only on the layers of its reference. The
# reference manifest (tests/reference/layers_manifest.json; a project's own tests/reference/ first, then the engine's) holds
# per PROJECT and method the reference and the versions + content hashes of the layers the method's rung uses. A project
# without an entry has no reference: --regression is refused there (before task 13 the method name alone was enough, so
# ESCO passed on the Norwegian references). Entries are written only by scripts/11c_reference_manifest.R (D-C1).
REFERENCE_MANIFEST <- "layers_manifest.json"
reference_manifest_path <- function(root = NULL) {
  own <- if (!is.null(root)) file.path(root, "tests", "reference", REFERENCE_MANIFEST) else ""
  if (nzchar(own) && file.exists(own)) own else file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "tests", "reference", REFERENCE_MANIFEST)
}
reference_manifest <- function(root = NULL) { p <- reference_manifest_path(root); if (file.exists(p)) jsonlite::read_json(p) else list(projects = list()) }
# the layers a rung uses, by id or base id (titles -> titles.nb, titles.en), with version and content hash; none without a rung
rung_layers_used <- function(layers, rung) {
  need <- c(rung$layers, rung$neg$layers); ids <- names(layers)
  keep <- sort(ids[ids %in% need | sub("\\..*$", "", ids) %in% need])
  stats::setNames(lapply(keep, function(id) list(version = as.integer(layers[[id]]$version %||% NA), content_sha256 = layers[[id]]$content_sha256 %||% NA_character_)), keep)
}
lockbox_check_layers <- function(cfg, root, method_id, mode, regression, layers, rung, run_dir = NULL) {
  if (!identical(mode, "full") || !isTRUE(regression)) return(invisible(TRUE))
  proj <- cfg$project$name %||% NA_character_; ent <- reference_manifest(root)$projects[[proj]][[method_id]]
  ref <- ent$layers %||% list(); run <- rung_layers_used(layers, rung)
  d <- c(sprintf("%s: not in the reference", setdiff(names(run), names(ref))), sprintf("%s: missing (reference v%s)", setdiff(names(ref), names(run)), vapply(ref[setdiff(names(ref), names(run))], function(x) as.character(x$version), "")))
  for (id in intersect(names(run), names(ref)))
    if (!identical(as.integer(run[[id]]$version), as.integer(ref[[id]]$version)) || !identical(run[[id]]$content_sha256, ref[[id]]$content_sha256))
      d <- c(d, sprintf("%s: v%s, reference v%s", id, run[[id]]$version, ref[[id]]$version))
  if (is.null(ent)) d <- "no reference entry"
  if (!length(d)) return(invisible(TRUE))
  msg <- sprintf(paste0("LOCKBOX: --regression needs the layer versions of the reference of '%s' in project '%s' (%s); this run differs: %s. ",
                        "A run on other layers is a new measurement on the locked test set: pass --promote \"<reason>\" (or re-reference on the reviewer's decision, D-C1)"),
                 method_id, proj, reference_manifest_path(root), paste(d, collapse = "; "))
  if (!is.null(run_dir) && dir.exists(run_dir)) writeLines(msg, file.path(run_dir, "LOCKBOX_REFUSED"))   # the started run folder is marked, never reused
  stop(msg, call. = FALSE)
}
lockbox_check <- function(method_id, mode, regression = FALSE, promote = NULL, project = NULL, root = NULL) {
  if (!identical(mode, "full")) return(invisible(TRUE))
  has_reason <- !is.null(promote) && nzchar(trimws(promote))
  if (isTRUE(regression) && has_reason) stop("LOCKBOX: --regression and --promote exclude each other", call. = FALSE)
  if (isTRUE(regression) && !is.null(project)) {
    ms <- names(reference_manifest(root)$projects[[project]] %||% list())
    if (!method_id %in% ms)
      stop(sprintf(paste0("LOCKBOX: --regression is only for methods with a reference run in tests/reference for project '%s' (%s); a full run of '%s' reads ",
                          "the locked test set and is a PROMOTION: pass --promote \"<reason>\", or explore in sample mode (--sample) or on dev"),
                   project, if (length(ms)) paste(sort(ms), collapse = ", ") else "none", method_id), call. = FALSE)
    return(invisible(TRUE))
  }
  if (isTRUE(regression)) {
    if (!method_id %in% reference_methods())
      stop(sprintf(paste0("LOCKBOX: --regression is only for methods with a reference run in tests/reference (%s); a full run of '%s' reads ",
                          "the locked test set and is a PROMOTION: pass --promote \"<reason>\", or explore in sample mode (--sample) or on dev"),
                   paste(reference_methods(), collapse = ", "), method_id), call. = FALSE)
    return(invisible(TRUE))
  }
  if (!has_reason) stop(sprintf(paste0("LOCKBOX: a full run of '%s' reads the locked test set and is a PROMOTION: pass --promote \"<reason>\" ",
                                       "(logged in runs/lockbox_access.jsonl, scope \"promotion\"), or explore in sample mode (--sample) or on dev"), method_id), call. = FALSE)
  invisible(TRUE)
}

