# R/export_production.R -- task 14b part A: the production export of ONE promoted pipeline (bouwplan section 6, "export by
# construction"; CLAUDE.md v2 rules 8 and 9). A folder with a fixed source() order (reviewer decision 1):
#   export.R          sources R/ in the workbench's load order, loads the artefacts, defines predict_new()
#   R/                the engine files named by the DECLARATIONS of the row's building blocks (+ a small shared base), verbatim
#   artefacts/        the fitted artefacts SAVED BY THE PROMOTION (never refitted; decision 2): model(s), calibrator, routing
#                     thresholds (global + per class, fitted on the promotion's dev predictions), the slim project settings
#   renv.lock         only the declared packages and their recursive dependencies (from the project lockfile)
#   README.md         provenance and model card, generated from the run artefacts
#   MANIFEST.json     sha256 per file
# Never in the export: test-set files, the lockbox log, GUI modules, LLM caches, data/processed, other run folders (tested).
# codetools::findGlobals over the functions reachable from predict_new() is a CHECK (export_check_globals()), not the
# source of the file list. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# the shared base every export needs (text building, the contract, the registry, calibration); everything else comes from
# the declarations of the row's blocks and the method's own registration
EXPORT_BASE_FILES <- c("text_locale.R", "config.R", "project.R", "units.R", "contract.R", "registry.R", "calibrate.R")
EXPORT_BASE_PACKAGES <- c("data.table", "jsonlite", "stringi")      # what the base files themselves load (text_locale.R: stringi)
EXPORT_REGISTER_MAX_MB <- 50
EXPORT_FORBIDDEN <- c("lockbox_access", "test_norwaydata", "/cache/llm", "data/processed", "mod_", "app.R", "gui_actions", "predictions_full", "eval_docs", "test.parquet")

.export_load_order <- function(root) {
  src <- readLines(file.path(root, "R", "load_engine.R"), warn = FALSE); o <- regmatches(src, gregexpr('"[A-Za-z0-9_]+"', src)); o <- gsub('"', "", unlist(o))
  c("text_locale", o[o %in% sub("\\.R$", "", list.files(file.path(root, "R"), pattern = "\\.R$"))])
}
# the row a promotion measured (promotion.json; a promotion made directly through the harness has only its method)
.export_row <- function(run_dir) { f <- file.path(run_dir, "promotion.json"); if (file.exists(f)) jsonlite::read_json(f) else NULL }
.export_blocks <- function(r, method_id) {
  if (!is.null(r) && isTRUE(r$ok)) return(unique(unlist(lapply(r$stages, function(s) vapply(s$branches, `[[`, "", "id")))))
  b <- names(Filter(function(x) identical(x$method, method_id), DESIGN_BLOCKS)); if (length(b)) b else character()
}
# every "model_bin" path inside a (nested) model object
.export_bins <- function(x) { if (!is.list(x) || is.environment(x)) return(character())   # plain lists only (R6 / closures can be cyclic)
  out <- if (is.character(x$model_bin)) x$model_bin else character()
  c(out, unlist(lapply(x, .export_bins))) }
.export_rebin <- function(x, dir) { if (is.list(x)) { if (is.character(x$model_bin)) x$model_bin <- file.path(dir, basename(x$model_bin)); for (k in seq_along(x)) if (is.list(x[[k]])) x[[k]] <- .export_rebin(x[[k]], dir) }; x }
# the project settings predict_new() needs: text roles and variants, the locale, the classes; nothing about files or runs
.export_cfg <- function(cfg) { keep <- c("project", "data", "text", "language", "eval", "labels", "classification", "m3", "m1", "policy", "run")
  x <- cfg[intersect(names(cfg), keep)]; x$data <- x$data[setdiff(names(x$data), c("path", "paths"))]; x$.class_codes <- cfg$.class_codes; x$.valid_div <- cfg$.valid_div; x$.layers <- cfg$.layers; x }

export_production <- function(cfg, root, run_dir, out_dir = NULL, register_max_mb = EXPORT_REGISTER_MAX_MB) {
  af <- file.path(run_dir, "artefacts.rds")
  if (!file.exists(af)) stop("EXPORT: this promotion has no saved artefacts (promotions before task 14b are not exportable; artefacts are saved at promotion time, never refitted)", call. = FALSE)
  a <- readRDS(af); pj <- .export_row(run_dir); method_id <- a$method_id
  r <- if (!is.null(pj$text)) design_parse_row(pj$text, pj$policy %||% "production") else NULL
  blocks <- .export_blocks(r, method_id)
  if (any(blocks %in% c("rag")) || (!is.null(r) && any(vapply(r$stages, function(s) any(vapply(s$branches, function(b) identical(b$id, "rerank") && "llm" %in% b$args$positional, TRUE)), TRUE))))
    stop("EXPORT refused: a row with an LLM step is not exportable in task 14b (token budget 0)", call. = FALSE)
  if ("tiebreak" %in% blocks) stop("EXPORT refused: the top-2 tie-breaker refits a cosine model on the training texts at prediction time; its export would carry the raw training texts (reviewer decision 4)", call. = FALSE)
  er <- get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)                                   # the code; run data from `root`
  proj <- cfg$project$name %||% "project"; out <- out_dir %||% file.path(root, "reports", "out", "production", sprintf("%s_%s", proj, basename(run_dir)))
  if (dir.exists(out)) stop("EXPORT: ", out, " exists; an export is never overwritten", call. = FALSE)
  dir.create(file.path(out, "R"), recursive = TRUE); dir.create(file.path(out, "artefacts"))
  # ---- the files: the base + the declarations of the method and of every block of the row (+ the executor for composed rows)
  m <- get_method(method_id); composed <- startsWith(method_id, "designrow_")
  dec_files <- unique(c(unlist(m$declares$files), unlist(lapply(blocks, function(b) DESIGN_BLOCKS[[b]]$declares$files))))
  dec_pkgs <- unique(c(EXPORT_BASE_PACKAGES, unlist(m$declares$packages), unlist(lapply(blocks, function(b) DESIGN_BLOCKS[[b]]$declares$packages))))
  if (composed) { dec_files <- c(dec_files, DESIGN_EXEC_DECLARES$files); dec_pkgs <- unique(c(dec_pkgs, DESIGN_EXEC_DECLARES$packages)) }
  if (!is.null(m$plugin)) { dec_files <- c(dec_files, PLUGIN_LOADER_DECLARES$files); dec_pkgs <- unique(c(dec_pkgs, PLUGIN_LOADER_DECLARES$packages)) }
  plugin <- m$plugin
  files <- unique(c(EXPORT_BASE_FILES, dec_files)); files <- files[file.exists(file.path(er, "R", files))]
  ord <- .export_load_order(er); files <- files[order(match(sub("\\.R$", "", files), ord))]
  for (f in files) file.copy(file.path(er, "R", f), file.path(out, "R", f))
  if (!is.null(plugin)) { if (is.null(plugin$path) || !file.exists(plugin$path)) stop("EXPORT: the plugin file of ", method_id, " is not found (load the plugins first)", call. = FALSE)
    dir.create(file.path(out, "methods")); file.copy(plugin$path, file.path(out, "methods", basename(plugin$path)))
    if (identical(plugin$lang, "Python")) writeLines(unlist(m$declares$packages), file.path(out, "requirements.txt")) }
  # ---- the artefacts: the slim model (no dev texts, no training core unless a step needs it), the fastText binaries, the calibrator
  model <- a$model; train_derived <- character()
  if (composed) { ctx <- model$ctx; keep_core <- FALSE
    ctx$core <- if (keep_core) ctx$core else data.table(doc_id = character(), text = character(), label = ctx$core$label)   # prior_adjust reads the train label shares only
    ctx$cfg <- .export_cfg(ctx$cfg); ctx$docs <- NULL; ctx$truth <- NULL; ctx$cache <- NULL; ctx$rag_cache <- NULL; ctx$row_dir <- NULL
    ctx$models <- as.list(ctx$models)
    model <- list(row = model$row, ctx = ctx, fitted = model$fitted, objective = model$objective) }
  bins <- unique(.export_bins(model)); for (b in bins) { if (!file.exists(b)) stop("EXPORT: the promotion's fastText model ", basename(b), " is missing (rule 9 keeps it for promotions)", call. = FALSE); file.copy(b, file.path(out, "artefacts", basename(b))) }
  model <- .export_rebin(model, "artefacts")
  if ("knn" %in% blocks || identical(method_id, "B_knn")) train_derived <- c(train_derived, "kNN index: the vectorised training texts and their labels")
  if ("register" %in% blocks || identical(method_id, "B_register")) train_derived <- c(train_derived, "register lookup table: raw training texts and their codes")
  saveRDS(model, file.path(out, "artefacts", "model.rds")); saveRDS(a$calibrator, file.path(out, "artefacts", "calibrator.rds"))
  mb <- file.size(file.path(out, "artefacts", "model.rds")) / 1e6
  if (("register" %in% blocks || identical(method_id, "B_register")) && mb > register_max_mb) { unlink(out, recursive = TRUE); stop(sprintf("EXPORT refused: the register table is %.0f MB (> %d MB)", mb, register_max_mb), call. = FALSE) }
  # ---- the routing thresholds, fitted on the promotion's dev predictions (global; per class with >= 50 dev records, else global)
  dv <- as.data.table(arrow::read_parquet(file.path(run_dir, "dev_routing.parquet")))[!is.na(pred1)]; dv[, weight := 1]
  tgt <- tryCatch(rounds_opts(cfg)$target_accuracy, error = function(e) 0.95) %||% 0.95
  rf <- .routing_fit(dv, tgt, DESIGN_ROUTING_MIN_N, FALSE, DESIGN_SHRINK_K)
  th <- list(target_accuracy = tgt, global = rf$global, min_n = DESIGN_ROUTING_MIN_N, per_class = as.data.frame(rf$per_class[, .(class, n, threshold, source)]),
             fitted_on = sprintf("the promotion's dev predictions (%d records), calibrated with the promotion's calibrator", nrow(dv)))
  jsonlite::write_json(th, file.path(out, "artefacts", "thresholds.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, na = "null")
  saveRDS(list(cfg = .export_cfg(cfg), variant = a$text_variant, method_id = method_id, composed = composed, valid = a$valid, blocks = blocks,
               plugin = if (!is.null(plugin)) list(file = basename(plugin$file), lang = plugin$lang) else NULL), file.path(out, "artefacts", "settings.rds"))
  # ---- the entry points, the lockfile, README / model card, manifest
  writeLines(.export_entry(files, !is.null(plugin)), file.path(out, "export.R")); writeLines(.export_predict(), file.path(out, "predict.R"))
  writeLines(.export_cli(), file.path(out, "predict_cli.R"))
  writeLines(.export_dockerfile(jsonlite::read_json(file.path(er, "renv.lock"))$R$Version), file.path(out, "Dockerfile"))
  pk <- export_lockfile(er, dec_pkgs, file.path(out, "renv.lock"))
  rd <- .export_readme(cfg, root, run_dir, pj, a, blocks, files, pk, th, train_derived, mb); writeLines(rd, file.path(out, "README.md"))
  fs <- setdiff(list.files(out, recursive = TRUE), "MANIFEST.json")
  jsonlite::write_json(list(created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), promotion = basename(run_dir), method = method_id, row = pj$text %||% NA_character_,
                            engine_commit = tryCatch(.git_commit(root), error = function(e) NA_character_), source_order = files, packages = pk,
                            files = lapply(fs, function(f) list(file = f, sha256 = digest::digest(file = file.path(out, f), algo = "sha256"), bytes = file.size(file.path(out, f))))),
                       file.path(out, "MANIFEST.json"), auto_unbox = TRUE, pretty = TRUE)
  out
}

# renv.lock with only the declared packages and their recursive (hard) dependencies, taken from the project's lockfile
export_lockfile <- function(root, packages, path) {
  lk <- jsonlite::read_json(file.path(root, "renv.lock")); ip <- utils::installed.packages()
  deps <- unique(c(packages, unlist(tools::package_dependencies(packages, db = ip, which = c("Depends", "Imports", "LinkingTo"), recursive = TRUE))))
  base <- rownames(ip)[ip[, "Priority"] %in% "base"]; deps <- setdiff(deps, base)
  keep <- intersect(names(lk$Packages), deps); lk$Packages <- lk$Packages[keep]
  jsonlite::write_json(lk, path, auto_unbox = TRUE, pretty = TRUE, null = "null"); sort(keep)
}

.export_entry <- function(files, plugin) c(
  "# export.R -- load this production export (task 14b). Fixed source() order; no other files are read. Usage:",
  "#   source('<export folder>/export.R', chdir = TRUE); predict_new(texts, covariates = NULL, top_k = 10)",
  "EXPORT_DIR <- normalizePath(getwd())                      # source(..., chdir = TRUE): the export folder",
  "local({ owd <- setwd(EXPORT_DIR); on.exit(setwd(owd))",
  sprintf("  for (f in c(%s)) source(file.path('R', f), local = FALSE)", paste(sprintf("'%s'", files), collapse = ", ")),
  "  if (exists('txt_check_locale')) txt_check_locale()",
  if (plugin) "  st <- plugins_load(EXPORT_DIR, dir = file.path(EXPORT_DIR, 'methods'), validate = FALSE); if (any(st$state != 'valid')) stop('EXPORT: the plugin did not load: ', paste(st$state, collapse = '; '))" else NULL,
  "  source('predict.R', local = FALSE) })")
.export_predict <- function() c(
  "# predict.R -- predict_new(): the promoted pipeline on new texts (task 14b). Returns the output contract (doc_id, code, score,",
  "# rank) plus score_calibrated (the promotion's calibrator, on the rank-1 score), route ('auto' when the calibrated score",
  "# reaches the threshold of the predicted class -- per class with >= 50 dev records, else global -- otherwise 'manual')",
  "# and threshold_used. `texts` = the primary text role; `covariates` = a data frame with the project's other text roles",
  "# (column names = role names, e.g. 'secondary'), from which the document text is built exactly as in the workbench.",
  "EXPORT <- local({ a <- file.path(EXPORT_DIR, 'artefacts'); s <- readRDS(file.path(a, 'settings.rds'))",
  "  owd <- setwd(EXPORT_DIR); on.exit(setwd(owd)); m <- readRDS(file.path(a, 'model.rds'))",
  "  rebin <- function(x) { if (is.list(x)) { if (is.character(x$model_bin)) x$model_bin <- normalizePath(file.path(EXPORT_DIR, x$model_bin)); for (k in seq_along(x)) if (is.list(x[[k]])) x[[k]] <- rebin(x[[k]]) }; x }",
  "  m <- rebin(m); if (isTRUE(s$composed)) { e <- new.env(); for (k in names(m$ctx$models)) assign(k, m$ctx$models[[k]], envir = e); m$ctx$models <- e }",
  "  th <- jsonlite::read_json(file.path(a, 'thresholds.json'), simplifyVector = TRUE)",
  "  meth <- if (isTRUE(s$composed)) list(predict = function(model, docs, top_k = 10L) { ctx <- model$ctx; ctx$docs <- docs[, c('doc_id', 'text'), with = FALSE]; ctx$truth <- NULL",
  "      ctx$applied <- TRUE; ctx$cache <- new.env(); x <- design_exec_row(model$row, ctx, objective = model$objective, top_k = max(as.integer(top_k), 10L), fitted = model$fitted); x$pred[is.na(rank) | rank <= top_k] })",
  "    else get_method(s$method_id)",
  "  list(settings = s, model = m, method = meth, calibrator = readRDS(file.path(a, 'calibrator.rds')), thresholds = th) })",
  "predict_new <- function(texts, covariates = NULL, top_k = 10L, ids = NULL) {",
  "  s <- EXPORT$settings; texts <- as.character(texts); n <- length(texts)",
  "  if (!is.null(covariates) && nrow(as.data.frame(covariates)) != n) stop('predict_new: covariates must have one row per text', call. = FALSE)",
  "  values <- c(list(primary = texts), if (!is.null(covariates)) lapply(as.list(as.data.frame(covariates, stringsAsFactors = FALSE)), as.character))",
  "  doc <- proj_doc_text(s$cfg, values, s$variant); id <- if (is.null(ids)) sprintf('r%06d', seq_len(n)) else as.character(ids)",
  "  docs <- data.table::data.table(doc_id = id, text = doc)",
  "  p <- data.table::as.data.table(predict_units(EXPORT$method, EXPORT$model, docs, top_k = max(as.integer(top_k), 10L)))[rank <= top_k]",
  "  top <- p[rank == 1L]; pc <- apply_calibration(EXPORT$calibrator, top$score); th <- EXPORT$thresholds",
  "  t <- th$per_class$threshold[match(top$code, th$per_class$class)]; t[is.na(t)] <- th$global",
  "  rt <- data.table::data.table(doc_id = top$doc_id, score_calibrated = pc, threshold_used = t, route = ifelse(!is.na(top$code) & pc >= t, 'auto', 'manual'))",
  "  out <- merge(p, rt, by = 'doc_id', all.x = TRUE, sort = FALSE); out[rank != 1L, score_calibrated := NA_real_]",
  "  as.data.frame(out[order(match(doc_id, id), rank), .(doc_id, code, score, rank, score_calibrated, route, threshold_used)]) }")
.export_cli <- function() c(
  "# predict_cli.R -- CSV in, CSV out (the Dockerfile's entry point; task 14b). Usage: Rscript predict_cli.R in.csv out.csv",
  "# in.csv: a column 'text' (the primary role), optional 'id' and columns named after the project's other text roles.",
  "args <- commandArgs(trailingOnly = TRUE); if (length(args) < 2L) stop('usage: Rscript predict_cli.R in.csv out.csv')",
  "source('export.R', chdir = TRUE); x <- utils::read.csv(args[1], stringsAsFactors = FALSE, colClasses = 'character')",
  "cov <- x[, setdiff(names(x), c('text', 'id')), drop = FALSE]; if (!ncol(cov)) cov <- NULL",
  "res <- predict_new(x$text, cov, ids = if ('id' %in% names(x)) x$id else NULL); utils::write.csv(res, args[2], row.names = FALSE)")

.export_readme <- function(cfg, root, run_dir, pj, a, blocks, files, pk, th, train_derived, mb) {
  em <- tryCatch(jsonlite::read_json(file.path(run_dir, "eval_metrics.json"), simplifyVector = TRUE), error = function(e) NULL)
  bs <- tryCatch(jsonlite::read_json(file.path(run_dir, "eval_bootstrap.json"), simplifyVector = TRUE), error = function(e) NULL)
  cal <- tryCatch(jsonlite::read_json(file.path(run_dir, "eval_calibration.json"), simplifyVector = TRUE), error = function(e) NULL)
  ev <- tryCatch(results_test_eval(run_dir), error = function(e) NULL)
  det <- if (!is.null(ev)) results_detail(ev, em$overall$valid_divisions) else NULL
  rep <- Sys.glob(file.path(root, "reports", "out", sprintf("%s_%s_*.html", cfg$project$name %||% "project", pj$design %||% "__none__")))
  rh <- if (length(rep)) digest::digest(file = rep[length(rep)], algo = "sha256") else NA_character_
  w <- em$overall$weighted; f <- function(x) if (!length(x) || is.na(x[1])) "\u2014" else sprintf("%.3f", x[1])
  ci <- function(b) if (is.null(b)) "" else sprintf(" [%.3f, %.3f]", b$ci_lo, b$ci_hi)
  weak <- if (!is.null(det)) det$per_class[records >= 20][order(f1)][seq_len(min(.N, 5L))] else NULL
  cov <- if (!is.null(ev) && "p" %in% names(ev)) { t <- th$per_class$threshold[match(ev$pred1, th$per_class$class)]; t[is.na(t)] <- th$global; a2 <- !is.na(ev$pred1) & ev$p >= t
    sprintf("%.1f%% of the test population coded automatically at these thresholds, %.1f%% accuracy there (evaluation subsample, weighted)", 100 * sum(ev$weight[a2]) / sum(ev$weight), 100 * sum(ev$weight[a2] * ev$hit1[a2]) / max(sum(ev$weight[a2]), 1e-12)) } else "not available"
  c(sprintf("# Production export: %s — %s", cfg$project$name %||% "project", pj$text %||% a$method_id), "",
    "Generated by the Classification Workbench (task 14b) from the run artefacts of one promotion; not written by hand.", "",
    "## Provenance", "",
    sprintf("- Project: **%s**; design row (verbatim): `%s`; canonical: `%s`; method: `%s`", cfg$project$name %||% "project", pj$text %||% NA, pj$canonical %||% NA, a$method_id),
    sprintf("- Design: %s v%s (sha256 %s); information policy: **%s**; objective: %s", pj$design %||% NA, pj$design_version %||% NA, substr(pj$design_sha256 %||% "", 1, 12), pj$policy %||% NA, pj$objective %||% NA),
    sprintf("- Promotion: run `%s`, %s, reason: \"%s\" (one measurement on the locked test set, lockbox scope promotion)", basename(run_dir), pj$date %||% a$saved, pj$reason %||% NA),
    sprintf("- Splits manifest sha256: %s; engine commit at export: %s", pj$splits_sha256 %||% NA, tryCatch(substr(.git_commit(root), 1, 10), error = function(e) NA)),
    sprintf("- Report: %s", if (is.na(rh)) "not rendered at export time" else sprintf("`%s`, sha256 %s", basename(rep[length(rep)]), rh)),
    sprintf("- Contamination caveat: %s", if (any(c("rag", "rerank") %in% blocks)) "the row uses an LLM" else "no LLM step; texts seen in train are reported per record class in the workbench report"),
    "", "## Model card", "",
    sprintf("- **What it does:** codes a text (the project's text roles, variant `%s`) into one of %d classes and says whether the code may be used automatically (route `auto`) or needs a human (route `manual`).", a$text_variant, length(a$valid)),
    sprintf("- **Measured on the locked test set** (evaluation subsample, weighted): top-1 %s%s, top-10 %s, macro-F1 %s; coverage at 95 %% accuracy %s.", f(w$accuracy), ci(bs$accuracy), f(w$topk$top10), f(w$macro_f1), f(cal$coverage_at_95)),
    sprintf("- **Routing:** target accuracy %.0f %%; global threshold %s on the calibrated score; per-class thresholds for classes with >= %d dev records (%d classes); %s.", 100 * th$target_accuracy, f(th$global), th$min_n, sum(th$per_class$source == "class"), cov),
    if (!is.null(det$seen)) sprintf("- **Seen / unseen gap:** top-1 %s on texts seen in train, %s on unseen texts (test).", f(det$seen[seen == TRUE]$top1), f(det$seen[seen == FALSE]$top1)) else NULL,
    if (!is.null(weak) && nrow(weak)) sprintf("- **Weakest classes** (test, >= 20 records): %s.", paste(sprintf("%s (F1 %.2f)", weak$class, weak$f1), collapse = ", ")) else NULL,
    if (length(train_derived)) sprintf("- **Contains training-derived data:** %s.", paste(train_derived, collapse = "; ")) else "- Contains no training texts (fitted parameters only).",
    sprintf("- Size of the fitted model: %.1f MB.", mb), "",
    "## Run", "", "```r", "source('export.R')", "predict_new(texts = c('...'), covariates = data.frame(secondary = c('...')))", "```", "",
    "or `Rscript predict_cli.R in.csv out.csv` (columns `text`, optional `id` and the other text roles). Install the packages from `renv.lock` (`renv::restore()`), or build the image: `docker build -t classify-export .` then `docker run --rm -v \"$PWD/data:/data\" classify-export /data/in.csv /data/out.csv`.", "",
    "## Re-audit", "",
    "Draw an audit sample of the auto-coded records (route `auto`), code it blind, and compare: the workbench's audit batches (screen 3) do this with stored inclusion probabilities; the confusion matrix of that audit corrects the class totals of the auto-coded part (aggregate block, production version).", "",
    "## Contents", "", sprintf("- `R/` (source order): %s", paste(files, collapse = ", ")), sprintf("- Packages (`renv.lock`): %s", paste(pk, collapse = ", ")),
    "- Never included: test-set files, the lockbox log, GUI modules, LLM caches, data/processed, other run folders.")
}

# ---- the declaration check: the functions reachable from predict_new() and the method's predict, and every function they call
# that is defined nowhere in the export, its packages or base R (data.table's NSE helpers are known). Run INSIDE the clean session.
EXPORT_NSE_OK <- c(".", ":=", ".N", ".SD", ".I", ".GRP", ".BY", ".EACHI", "J", ".SDcols")
export_check_globals <- function(roots, env = globalenv()) {
  seen <- character(); todo <- roots; missing <- character()
  while (length(todo)) { nm <- todo[1]; todo <- todo[-1]; if (nm %in% seen) next; seen <- c(seen, nm)
    f <- get0(nm, envir = env, inherits = TRUE); if (!is.function(f) || is.primitive(f)) next
    if (!identical(environment(f), env) && !identical(environment(f), globalenv()) && !is.null(environmentName(environment(f))) && nzchar(environmentName(environment(f)))) next   # a package function
    g <- codetools::findGlobals(f, merge = FALSE)$functions
    for (h in setdiff(g, EXPORT_NSE_OK)) { if (!exists(h, envir = env, inherits = TRUE)) missing <- c(missing, sprintf("%s (called by %s)", h, nm)) else todo <- c(todo, h) } }
  unique(missing)
}

# the job behind screen 5's "Export for production" (task 14b part B adds the button): the folder and its zip
export_production_job <- function(root, run_dir, cfg_path = NULL, cfg = NULL, engine_root = root) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); invisible(plugins_load(engine_root)); job_progress(stage = "production export")
  out <- export_production(cfg, root, run_dir); z <- paste0(out, ".zip"); owd <- setwd(dirname(out)); on.exit(setwd(owd)); utils::zip(z, basename(out), flags = "-qr9X")
  cat("export:", out, "\nzip:", z, "\n"); invisible(z)
}

# ---- the clean session (reviewer decision 5): a temporary library with only the export's packages (renv.lock), linked from
# this session's library; Rscript --vanilla; nothing but the export is sourced. Returns the predictions, the declaration
# check's report (functions called but defined nowhere) and the prediction time.
export_run_clean <- function(out, texts, covariates = NULL, ids = NULL, top_k = 10L) {
  pk <- names(jsonlite::read_json(file.path(out, "renv.lock"))$Packages); lib <- tempfile("exportlib"); dir.create(lib)
  for (p in pk) { src <- find.package(p, quiet = TRUE); if (length(src)) file.symlink(src[1], file.path(lib, p)) }
  inp <- tempfile(fileext = ".rds"); saveRDS(list(texts = texts, covariates = covariates, ids = ids, top_k = top_k), inp); res <- tempfile(fileext = ".rds")
  chk <- paste(deparse(export_check_globals), collapse = "\n"); scr <- tempfile(fileext = ".R")
  writeLines(c(sprintf("EXPORT_NSE_OK <- %s", paste(deparse(EXPORT_NSE_OK), collapse = "")), sprintf("export_check_globals <- %s", chk),
               sprintf("setwd(%s); source('export.R', chdir = TRUE)", deparse(normalizePath(out))),
               sprintf("x <- readRDS(%s); t0 <- proc.time()[['elapsed']]", deparse(inp)),
               "p <- predict_new(x$texts, x$covariates, top_k = x$top_k, ids = x$ids); sec <- proc.time()[['elapsed']] - t0",
               "roots <- c('predict_new', 'proj_doc_text', 'predict_units', 'apply_calibration')",
               "if (is.function(EXPORT$method$predict)) { assign('.export_method_predict', EXPORT$method$predict, envir = globalenv()); roots <- c(roots, '.export_method_predict') }",
               "miss <- export_check_globals(roots)",
               sprintf("saveRDS(list(pred = p, missing = miss, seconds = sec, libpaths = .libPaths(), loaded = loadedNamespaces()), %s)", deparse(res))), scr)
  env <- c(paste0("R_LIBS=", lib), "R_LIBS_USER=", "R_LIBS_SITE=", "RENV_ACTIVATE_PROJECT=FALSE")
  log <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", scr), stdout = TRUE, stderr = TRUE, env = env)
  if (!file.exists(res)) stop("EXPORT CHECK: the clean session failed:\n", paste(utils::tail(log, 25), collapse = "\n"), call. = FALSE)
  c(readRDS(res), list(library = lib, log = log))
}

# classify the clean session's report: a function missing from a file that the row's declarations (or the base) name is a real
# gap (the check fails); one defined only in a file of a building block the row does not use is reachable only through that
# block's branch of the executor -- reported as "not reachable for this row", not a failure
# which engine file defines which top-level function (parsed, so it does not depend on source references)
.export_fn_index <- function(er) {
  fs <- list.files(file.path(er, "R"), pattern = "\\.R$", full.names = TRUE); out <- character()
  for (f in fs) { ex <- tryCatch(parse(f, keep.source = FALSE), error = function(e) expression())
    for (e in ex) if (is.call(e) && as.character(e[[1]]) %in% c("<-", "=") && is.name(e[[2]])) out[as.character(e[[2]])] <- basename(f) }
  out
}
export_classify_missing <- function(missing, out) {
  if (!length(missing)) return(list(fail = character(), unreachable = character()))
  er <- get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()); have <- list.files(file.path(out, "R"))
  fn <- sub(" \\(called by.*$", "", missing)
  idx <- .export_fn_index(er); where <- unname(idx[fn])
  fail <- missing[is.na(where) | where %in% have]                       # defined nowhere, or in a file the export carries (should have resolved)
  list(fail = fail, unreachable = setNames(missing[!(is.na(where) | where %in% have)], where[!(is.na(where) | where %in% have)]))
}

# ---- export validation (task 14b part B; reviewer decision 3): the export predicts the promotion's EVALUATION SUBSAMPLE texts
# in the clean session; codes, ranks, scores, calibrated scores and routes are compared with what the promotion stored. Reading
# those test texts is logged in the lockbox log with scope "export-validation" -- visible, NOT counted: no metric is computed.
export_validate <- function(cfg, root, run_dir, out) {
  ref <- as.data.table(arrow::read_parquet(file.path(run_dir, "predictions.parquet")))
  cal <- as.data.table(arrow::read_parquet(file.path(run_dir, "eval_calibrated.parquet")))
  pj <- .export_row(run_dir); a <- readRDS(file.path(run_dir, "artefacts.rds"))
  log_test_access(list(id = basename(run_dir), dir = run_dir, root = root), a$method_id, "export-validation",
                  reason = sprintf("export validation of promotion %s (predictions compared with stored predictions; no metric)", basename(run_dir)))
  rc <- units_role_cols(cfg); rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test), label = FALSE)
  ids <- unique(ref$doc_id); rr <- rec[match(ids, as.character(rec$orgnr))]
  cov <- as.data.frame(setNames(lapply(setdiff(names(rc), "primary"), function(k) rr[[rc[[k]]]]), setdiff(names(rc), "primary")))
  x <- export_run_clean(out, rr[[rc$primary]], if (ncol(cov)) cov else NULL, ids = ids)
  e <- as.data.table(x$pred); setkey(e, doc_id, rank); r <- copy(ref); setkey(r, doc_id, rank)
  th <- jsonlite::read_json(file.path(out, "artefacts", "thresholds.json"), simplifyVector = TRUE)
  t1 <- merge(r[rank == 1L, .(doc_id, code)], cal, by = "doc_id"); tc <- th$per_class$threshold[match(t1$code, th$per_class$class)]; tc[is.na(tc)] <- th$global
  t1[, route := ifelse(!is.na(code) & p >= tc, "auto", "manual")]; e1 <- e[rank == 1L][match(t1$doc_id, doc_id)]
  cl <- export_classify_missing(x$missing, out)
  list(records = length(ids), rows = nrow(e), same_ids = identical(e$doc_id, r$doc_id), same_codes = identical(e$code, r$code), same_ranks = identical(e$rank, r$rank),
       max_score_diff = max(abs(e$score - r$score)), max_calibrated_diff = max(abs(e1$score_calibrated - t1$p)), same_routes = identical(e1$route, t1$route),
       auto_share = mean(e1$route == "auto"), seconds = x$seconds, texts_per_second = length(ids) / x$seconds,
       size_mb = sum(file.size(list.files(out, recursive = TRUE, full.names = TRUE))) / 1e6, model_mb = file.size(file.path(out, "artefacts", "model.rds")) / 1e6,
       declaration_fail = cl$fail, unreachable = cl$unreachable)
}

# ---- the Dockerfile (vergelijking §3k): an image that installs the export's renv.lock and maps a CSV in to a CSV out ----------
# the R version comes from the export's renv.lock (the version the packages were locked under), not from the running session
.export_dockerfile <- function(r_version) c(
  "# Dockerfile -- the production export as an image (task 14b). Build and run:",
  "#   docker build -t classify-export .",
  "#   docker run --rm -v \"$PWD/data:/data\" classify-export /data/in.csv /data/out.csv",
  "# in.csv: a column 'text' (the primary role), optional 'id' and columns named after the project's other text roles.",
  sprintf("FROM rocker/r-ver:%s", r_version),
  "RUN apt-get update && apt-get install -y --no-install-recommends libcurl4-openssl-dev libssl-dev libxml2-dev && rm -rf /var/lib/apt/lists/*",
  "WORKDIR /export",
  "COPY renv.lock renv.lock",
  "RUN R -q -e \"install.packages('renv', repos = 'https://cloud.r-project.org'); renv::restore(lockfile = 'renv.lock', prompt = FALSE)\"",
  "COPY . /export",
  "ENTRYPOINT [\"Rscript\", \"predict_cli.R\"]")
# a structural check of a Dockerfile (the sandbox may not run docker): known instructions only, FROM first, an ENTRYPOINT in exec form
export_dockerfile_check <- function(path) {
  l <- trimws(readLines(path, warn = FALSE)); l <- l[nzchar(l) & !startsWith(l, "#")]; ins <- toupper(sub("\\s.*$", "", l)); errs <- character()
  ok <- c("FROM", "RUN", "CMD", "LABEL", "EXPOSE", "ENV", "ADD", "COPY", "ENTRYPOINT", "VOLUME", "USER", "WORKDIR", "ARG", "ONBUILD", "STOPSIGNAL", "HEALTHCHECK", "SHELL")
  if (!length(ins) || ins[1] != "FROM") errs <- c(errs, "the first instruction is not FROM")
  if (any(!ins %in% ok)) errs <- c(errs, paste("unknown instruction(s):", paste(unique(ins[!ins %in% ok]), collapse = ", ")))
  ep <- l[ins == "ENTRYPOINT"]; if (length(ep) != 1L || !tryCatch(is.character(jsonlite::fromJSON(sub("^ENTRYPOINT\\s+", "", ep))), error = function(e) FALSE)) errs <- c(errs, "ENTRYPOINT is missing or not in exec (JSON) form")
  if (!any(grepl("renv::restore", l))) errs <- c(errs, "the packages are not restored from renv.lock")
  errs
}
