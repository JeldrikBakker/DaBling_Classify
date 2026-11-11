# R/crossfit.R -- OUT-OF-FOLD scores on the train split (task 12 part A): the score source for targeted train batches.
# A model that scores its own training data gives no honest uncertainty, so every train unit is scored by a model fitted
# without it: the train core is split into k folds BY UNIT (identical texts never straddle folds -- otherwise the scores
# would still leak), stratified by the unit's label; fold j is predicted by a model fitted on the other folds. Tuning
# data of the method (dev) is as in the harness. The test split is never read. Stored as its own run under
# runs/crossfit/<id>/ (scores.parquet: doc_id, code, score, rank, fold; manifest with method, folds, seed, timings).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

crossfit_run <- function(cfg, root, method_id, folds = 2L, seed = 1L, sample_n = NULL) {
  t00 <- Sys.time(); method <- get_method(method_id)
  splits_dir <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  if (!is.null(v) && !identical(v, "v1")) splits_dir <- file.path(splits_dir, "versions", v)
  train_path <- proj_path(root, cfg$paths$train)
  sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = proj_path(root, cfg$paths$test))
  excl <- cfg$eval$exclude_divisions %||% character(); valid_div <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), excl)
  rec <- proj_read_records(cfg, train_path); ub <- units_build(cfg, rec); tt <- units_record_text(cfg, ub, proj_default_text_variant(cfg), rec)
  core <- merge(sp$train[split == "train" & div2 %in% valid_div], tt, by = "orgnr")
  core <- merge(core, as.data.table(ub$members)[, .(orgnr, unit_id)], by = "orgnr")
  dev <- merge(sp$train[split == "dev" & div2 %in% valid_div], tt, by = "orgnr")
  if (!is.null(sample_n) && nrow(core) > sample_n) { set.seed(seed); core <- core[unit_id %in% sample(unique(unit_id), max(2L, round(as.numeric(sample_n) * uniqueN(unit_id) / .N)))] }
  # folds by unit, stratified by the unit's (majority) label
  ul <- copy(core[, .N, by = .(unit_id, div2)][order(unit_id, -N, div2, method = "radix")][, .SD[1], by = unit_id])
  set.seed(seed); ul[, fold := ((sample.int(.N) - 1L) %% folds) + 1L, by = div2]
  core <- copy(core); core[, fold := ul$fold[match(unit_id, ul$unit_id)]]
  cfg$.tuning <- list(docs = dev[, .(doc_id = orgnr, text)], labels = dev$div2); cfg$.valid_div <- valid_div
  if (proj_classification_source(cfg) != "none") {
    ct <- build_class_text(cfg, train_path = train_path, out_path = tempfile(fileext = ".parquet")); cfg$.class_codes <- ct$class_codes
    cfg$.layers <- layers_attach(cfg, root, layers_build(cfg, root, ct)) } else ct <- list(class_text = NULL)
  id <- paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_", substr(digest::digest(list(method_id, Sys.time(), stats::runif(1))), 1, 6))
  dir <- file.path(root, "runs", "crossfit", id); dir.create(dir, recursive = TRUE); cfg$.run_dir <- dir
  out <- list(); secs <- numeric()
  for (j in seq_len(folds)) { t0 <- Sys.time(); fit_d <- core[fold != j]; pr_d <- core[fold == j]
    m <- method$fit(fit_d[, .(doc_id = orgnr, text)], fit_d$div2, ct$class_text, cfg)
    p <- copy(predict_units(method, m, pr_d[, .(doc_id = orgnr, text)], top_k = 10L)); p[, fold := j]; out[[j]] <- p
    if (exists("ft_model_release", mode = "function")) ft_model_release(m, keep = isTRUE(cfg$.keep_model), record_dir = dir)   # part D1 rule
    secs[j] <- as.numeric(difftime(Sys.time(), t0, units = "secs")) }
  sc <- rbindlist(out); arrow::write_parquet(sc, file.path(dir, "scores.parquet"))
  man <- list(id = id, kind = "crossfit", project = project_name(cfg) %||% NA_character_, method = method_id, folds = as.integer(folds), seed = as.integer(seed), by = "unit (stratified by label)",
              records = nrow(core), units = uniqueN(core$unit_id), sample_n = sample_n %||% NA_integer_, splits_version = v %||% "v1",
              out_of_fold = TRUE, test_read = FALSE, git_commit = tryCatch(.git_commit(root), error = function(e) NA_character_),
              seconds_per_fold = as.list(secs), total_seconds = as.numeric(difftime(Sys.time(), t00, units = "secs")),
              created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
  jsonlite::write_json(man, file.path(dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  invisible(list(dir = dir, manifest = man, scores = sc))
}
crossfit_runs <- function(root, project = NULL) {
  d <- list.dirs(file.path(root, "runs", "crossfit"), recursive = FALSE); d <- d[file.exists(file.path(d, "manifest.json"))]
  x <- rbindlist(lapply(d, function(x) { m <- jsonlite::read_json(file.path(x, "manifest.json"))
    data.table(dir = x, id = m$id, project = m$project %||% NA_character_, method = m$method, folds = m$folds, units = m$units, sample_n = m$sample_n %||% NA) }), fill = TRUE)
  if (!is.null(project) && nrow(x)) { pj <- project; x <- x[project %in% pj] }
  x
}
