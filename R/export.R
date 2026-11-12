# R/export.R -- task 14 part C: the OpenML-style run export (task, flow, run; docs/openml_export_schema.json), a small
# JSON-schema check (no new package), the research bundle (the first form of task 14b's research export: rows, run folders,
# prompts, report, README, a self-contained reproduction script) and the multi-project block (scaled performance, ranks,
# Friedman / Nemenyi with a critical-difference diagram). Read-only on run folders; never reads the locked test set.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

OPENML_SCHEMA_VERSION <- "1.0"

# ---- a JSON-schema check for the subset the export schema uses (type, required, properties, items, enum, pattern,
# minimum, $ref to #/definitions); returns the violations (character(0) = valid) -----------------------------------------------
json_schema_check <- function(x, schema, root_schema = schema, path = "$") {
  errs <- character()
  if (!is.null(schema$`$ref`)) { ref <- sub("^#/definitions/", "", schema$`$ref`); return(json_schema_check(x, root_schema$definitions[[ref]], root_schema, path)) }
  ty <- unlist(schema$type)
  is_ty <- function(t) switch(t, object = is.list(x) && (!is.null(names(x)) || !length(x)), array = (is.list(x) && is.null(names(x))) || (is.atomic(x) && length(x) != 1L) || (is.atomic(x) && !is.null(schema$items)),
                              string = is.character(x) && length(x) == 1L, number = is.numeric(x) && length(x) == 1L, integer = is.numeric(x) && length(x) == 1L && !is.na(x) && x == round(x),
                              boolean = is.logical(x) && length(x) == 1L, null = is.null(x) || (length(x) == 1L && is.na(x)), FALSE)
  if (length(ty) && !any(vapply(ty, is_ty, TRUE))) return(sprintf("%s: expected %s", path, paste(ty, collapse = " or ")))
  if (is.null(x) || (length(x) == 1L && !is.list(x) && is.na(x))) return(errs)
  if (!is.null(schema$enum) && !(x %in% unlist(schema$enum))) errs <- c(errs, sprintf("%s: '%s' is not one of %s", path, x, paste(unlist(schema$enum), collapse = ", ")))
  if (!is.null(schema$pattern) && is.character(x) && !grepl(schema$pattern, x, perl = TRUE)) errs <- c(errs, sprintf("%s: '%s' does not match %s", path, x, schema$pattern))
  if (!is.null(schema$minimum) && is.numeric(x) && x < schema$minimum) errs <- c(errs, sprintf("%s: %s < %s", path, x, schema$minimum))
  if (is.list(x) && !is.null(names(x))) {
    miss <- setdiff(unlist(schema$required), names(x)); if (length(miss)) errs <- c(errs, sprintf("%s: missing %s", path, paste(miss, collapse = ", ")))
    for (k in intersect(names(schema$properties), names(x))) errs <- c(errs, json_schema_check(x[[k]], schema$properties[[k]], root_schema, paste0(path, ".", k))) }
  if (!is.null(schema$items) && length(x)) { xs <- if (is.list(x)) x else as.list(x)
    for (i in seq_along(xs)) errs <- c(errs, json_schema_check(xs[[i]], schema$items, root_schema, sprintf("%s[%d]", path, i))) }
  errs
}
# code files (schema, prompts, report source) live in the ENGINE root; run folders in the project root (the same folder in the app)
.engine_root <- function(root) get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)
openml_schema <- function(root) jsonlite::read_json(file.path(.engine_root(root), "docs", "openml_export_schema.json"))

# ---- the OpenML-style export of one design row (dev, or the locked test set for a promoted row) --------------------------------
.est <- function(e, lo = NA_real_, hi = NA_real_, ci = "95 % percentile bootstrap, stratified by true class") list(estimate = e %||% NA_real_, ci_lo = lo, ci_hi = hi, ci = ci)
.pkg_versions <- function(p) lapply(unique(p[nzchar(p)]), function(n) list(name = n, version = tryCatch(as.character(utils::packageVersion(n)), error = function(e) NA_character_)))
openml_export_row <- function(cfg, root, run_dir, row, split = c("dev", "test"), out_dir = file.path(root, "reports", "out", "openml")) {
  split <- match.arg(split); tab <- results_table(cfg, root, run_dir, compute = TRUE); rr <- row; r <- tab[row == rr]; if (!nrow(r)) stop("EXPORT: no row ", row, call. = FALSE)
  if (r$failed) stop("EXPORT: the row failed; nothing to export", call. = FALSE)
  if (split == "test" && is.na(r$promoted_run)) stop("EXPORT: no test figures without a promotion", call. = FALSE)
  dv <- report_design_verbatim(cfg, root, run_dir); sm <- jsonlite::read_json(file.path(run_dir, "summary.json"), simplifyVector = TRUE)
  pr <- design_parse_row(r$text, dv$policy); ids <- unique(unlist(lapply(pr$stages, function(s) vapply(s$branches, `[[`, "", "id"))))
  blocks <- lapply(ids, function(b) { B <- DESIGN_BLOCKS[[b]]; list(id = b, kind = B$kind, files = as.list(unlist(B$declares$files) %||% character()), packages = .pkg_versions(unlist(B$declares$packages) %||% character())) })
  if (split == "dev") { pf <- file.path(run_dir, sprintf("row%02d", row), "predictions.parquet"); valid <- sm$valid
    ev <- list(top1 = .est(r$top1, r$top1_lo, r$top1_hi), top10 = .est(r$top10, r$top10_lo, r$top10_hi), macro_f1 = .est(r$macro_f1, ci = "point estimate"),
               coverage95 = .est(r$coverage95, r$coverage95_lo, r$coverage95_hi, "95 % percentile bootstrap, calibration held fixed"))
    run_id <- sprintf("%s/row%02d", basename(run_dir), row); lock <- NULL
    procedure <- sprintf("holdout: dev carved from train (stratified on the class, fixed seed), %s records of the valid classes", format(sm$n_dev, big.mark = ","))
    excl <- cfg$eval$exclude_divisions %||% character() }
  else { d <- r$promoted_run; pf <- file.path(d, "predictions.parquet"); em <- jsonlite::read_json(file.path(d, "eval_metrics.json"), simplifyVector = TRUE); valid <- em$overall$valid_divisions
    ev <- list(top1 = .est(r$test_top1, r$test_top1_lo, r$test_top1_hi, "the harness's percentile bootstrap"), top10 = .est(r$test_top10, ci = "the harness's point estimate"),
               macro_f1 = .est(r$test_macro_f1, ci = "the harness's point estimate"), coverage95 = .est(r$test_coverage95, r$test_coverage95_lo, r$test_coverage95_hi, "95 % percentile bootstrap, calibration held fixed"))
    pj <- jsonlite::read_json(file.path(d, "promotion.json")); run_id <- basename(d); lock <- list(scope = "promotion", reason = pj$reason, date = pj$date)
    procedure <- "holdout: the locked test set, its sealed evaluation subsample with inclusion weights (one measurement per promotion)"; excl <- cfg$eval$exclude_divisions %||% character() }
  p <- as.data.table(arrow::read_parquet(pf))
  x <- list(schema_version = OPENML_SCHEMA_VERSION,
    task = list(task_type = "supervised text classification (text -> code)", project = cfg$project$name %||% "project", evidence = cfg$project$evidence %||% "benchmark",
                target = cfg$data$label_col %||% "label", classes = as.list(valid), splits = list(version = dv$splits$version %||% "canonical", manifest_sha256 = dv$splits$manifest_sha256 %||% NA_character_),
                evaluation = list(split = split, procedure = procedure, weighting = "the natural (imbalanced) class distribution, weighted", excluded_classes = as.list(excl),
                                  measures = list("top1", "top10", "macro_f1", "coverage95"))),
    flow = list(name = pr$canonical %||% r$text, design_row = r$text, resolves_to = if (isTRUE(pr$ok)) { m <- design_resolve_row(pr, cfg); if (is.na(m)) NA_character_ else m } else NA_character_,
                design = list(name = dv$name, version = as.integer(dv$version), sha256 = dv$content_sha256), blocks = blocks,
                layers = if (!is.null(dv$layers) && nrow(dv$layers)) lapply(seq_len(nrow(dv$layers)), function(k) as.list(dv$layers[k])) else list(),
                engine_commit = tryCatch(.git_commit(root), error = function(e) NA_character_), policy = dv$policy, objective = dv$objective),
    run = list(run_id = run_id, created = format(Sys.time(), "%Y-%m-%dT%H:%M:%S"), split = split,
               predictions = list(file = sub(paste0(normalizePath(root), "/"), "", normalizePath(pf), fixed = TRUE), sha256 = digest::digest(file = pf, algo = "sha256"),
                                  format = "contract: doc_id, code, score, rank", records = length(unique(p$doc_id))),
               evaluations = ev, setup = list(seed = as.integer(dv$seed %||% NA), fasttext_thread = sm$fasttext_thread %||% NA),
               versions = list(R = R.version.string, packages = .pkg_versions(unique(unlist(lapply(blocks, function(b) vapply(b$packages, `[[`, "", "name")))))),
               hardware = sm$hardware %||% NULL, lockbox = lock))
  bad <- json_schema_check(jsonlite::fromJSON(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null", na = "null", digits = NA), simplifyVector = FALSE), openml_schema(root))
  if (length(bad)) stop("EXPORT: the export does not validate against docs/openml_export_schema.json:\n  ", paste(bad, collapse = "\n  "), call. = FALSE)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  f <- file.path(out_dir, sprintf("%s_%s_%s_row%02d_%s.json", x$task$project, basename(dirname(run_dir)), basename(run_dir), row, split))
  jsonlite::write_json(x, f, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null", digits = NA); f
}

# ---- the research bundle (task 14b's second export form, first version) --------------------------------------------------------
# a folder that reproduces the selected rows' figures as a paper supplement: the design, per row its result, evaluation table
# (CSV: readable without the workbench), predictions and CIs; per promoted row the harness's run files; prompts; the report
# (when rendered); the OpenML-style exports; README.md; reproduce_metrics.R (base R only); MANIFEST.json with sha256 per file.
research_bundle <- function(cfg, root, run_dir, rows = NULL, out_dir = NULL, report_files = character()) {
  tab <- results_table(cfg, root, run_dir, compute = TRUE); if (!is.null(rows)) tab <- tab[row %in% rows]
  dv <- report_design_verbatim(cfg, root, run_dir); proj <- cfg$project$name %||% "project"
  out <- out_dir %||% file.path(root, "reports", "out", "bundles", sprintf("%s_%s_%s", proj, basename(dirname(run_dir)), basename(run_dir)))
  if (dir.exists(out)) stop("BUNDLE: ", out, " exists; a bundle is never overwritten", call. = FALSE)
  dir.create(file.path(out, "rows"), recursive = TRUE); cp <- function(from, to) { dir.create(dirname(to), recursive = TRUE, showWarnings = FALSE); if (file.exists(from)) file.copy(from, to) }
  cp(file.path(root, dv$file), file.path(out, "design", basename(dv$file)))
  for (i in tab$row) { rd <- file.path(run_dir, sprintf("row%02d", i)); od <- file.path(out, "rows", sprintf("row%02d", i))
    for (f in c("result.json", "predictions.parquet", "results_ci.json", "owner.parquet")) cp(file.path(rd, f), file.path(od, f))
    ev <- results_row_eval(run_dir, i); if (!is.null(ev)) { dir.create(od, showWarnings = FALSE, recursive = TRUE); utils::write.csv(ev[, intersect(c("doc_id", "true", "pred1", "hit1", "hit5", "hit10", "weight", "seen_in_train", "p", "true_rank"), names(ev)), with = FALSE], file.path(od, "eval_docs.csv"), row.names = FALSE) }
    if (!tab[row == i]$failed) tryCatch(openml_export_row(cfg, root, run_dir, i, "dev", file.path(out, "openml")), error = function(e) NULL)
    pd <- tab[row == i]$promoted_run
    if (!is.na(pd)) { for (f in c("eval_metrics.json", "eval_bootstrap.json", "eval_calibration.json", "promotion.json", "summary.json", "config.yml", "predictions.parquet", "eval_calibrated.parquet", "results_ci.json"))
        cp(file.path(pd, f), file.path(out, "promotions", basename(pd), f))
      tryCatch(openml_export_row(cfg, root, run_dir, i, "test", file.path(out, "openml")), error = function(e) NULL) } }
  cp(file.path(run_dir, "summary.json"), file.path(out, "run_summary.json")); cp(file.path(run_dir, "status.json"), file.path(out, "run_status.json"))
  for (p in report_prompts(cfg, root, run_dir, tab)) if (!is.na(p$file)) cp(file.path(.engine_root(root), p$file), file.path(out, p$file))
  for (f in report_files) cp(f, file.path(out, "report", basename(f)))
  writeLines(.bundle_reproduce_script(), file.path(out, "reproduce_metrics.R"))
  writeLines(c(sprintf("# Research bundle: %s, design %s v%s, run %s", proj, dv$name, dv$version, basename(run_dir)), "",
               "Made by the Classification Workbench (task 14 part C). Contents:", "",
               "- `design/` -- the design as saved before it ran (rows, objective, policy, constraints, layer and split versions; content sha256).",
               "- `rows/rowNN/` -- per design row on dev: `result.json` (figures, per-stage coverage, routing), `eval_docs.csv` (the evaluation table: true class, predicted class, hits, weight, seen flag, calibrated score, rank of the true class), `predictions.parquet` (the output contract: doc_id, code, score, rank), `results_ci.json` (bootstrap intervals).",
               "- `promotions/<run>/` -- per promoted row: the harness's files of its one measurement on the locked test set (metrics, bootstrap, calibration, predictions on the evaluation subsample, the promotion record with reason and splits hash).",
               "- `openml/` -- one OpenML-style export per row and split (task, flow, run; schema docs/openml_export_schema.json of the workbench).",
               "- `prompts/` -- the exact prompt texts the rows' LLM layers and RAG steps used.", "- `report/` -- the rendered report, when it was rendered with the bundle.",
               "- `MANIFEST.json` -- sha256 of every file.", "",
               "## Reproduce a row's figures (no workbench needed)", "", "```", "Rscript reproduce_metrics.R rows/row01", "```", "",
               "prints top-1, top-10 and macro-F1 recomputed from `eval_docs.csv` (base R only) next to the values in `result.json`.", "",
               sprintf("Information policy: %s. Test figures exist only for promoted rows; dev figures are exploratory.", dv$policy)), file.path(out, "README.md"))
  fs <- list.files(out, recursive = TRUE); fs <- setdiff(fs, "MANIFEST.json")
  jsonlite::write_json(list(created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), engine_commit = tryCatch(.git_commit(root), error = function(e) NA_character_),
                            files = lapply(fs, function(f) list(file = f, sha256 = digest::digest(file = file.path(out, f), algo = "sha256"), bytes = file.size(file.path(out, f))))),
                       file.path(out, "MANIFEST.json"), auto_unbox = TRUE, pretty = TRUE)
  out
}
.bundle_reproduce_script <- function() c(
  "# reproduce_metrics.R -- recompute a row's headline figures from its evaluation table; base R only (no workbench, no packages).",
  "# Usage: Rscript reproduce_metrics.R rows/row01      Definitions as in the workbench: weighted; macro-F1 over the valid classes.",
  "args <- commandArgs(trailingOnly = TRUE); d <- if (length(args)) args[1] else 'rows/row01'",
  "ev <- utils::read.csv(file.path(d, 'eval_docs.csv'), stringsAsFactors = FALSE, colClasses = c(true = 'character', pred1 = 'character'))",
  "W <- sum(ev$weight); top1 <- sum(ev$weight * as.logical(ev$hit1)) / W; top10 <- sum(ev$weight * as.logical(ev$hit10)) / W",
  "rs <- file.path(dirname(dirname(d)), 'run_summary.json'); valid <- if (file.exists(rs)) { x <- readLines(rs, warn = FALSE); m <- regmatches(paste(x, collapse = ''), regexpr('\"valid\"\\\\s*:\\\\s*\\\\[[^]]*\\\\]', paste(x, collapse = ''))); if (length(m)) gsub('\"', '', strsplit(sub('^.*\\\\[', '', sub('\\\\]$', '', m)), ',')[[1]]) else sort(unique(ev$true)) } else sort(unique(ev$true))",
  "valid <- trimws(valid); f1 <- vapply(valid, function(k) { tp <- sum(ev$weight[ev$true == k & ev$pred1 %in% k]); pp <- sum(ev$weight[ev$pred1 %in% k]); tt <- sum(ev$weight[ev$true == k])",
  "  p <- if (pp > 0) tp / pp else 0; r <- if (tt > 0) tp / tt else 0; if (p + r > 0) 2 * p * r / (p + r) else 0 }, 0)",
  "res <- c(top1 = top1, top10 = top10, macro_f1 = mean(f1))",
  "rj <- file.path(d, 'result.json'); stored <- if (file.exists(rj)) { x <- paste(readLines(rj, warn = FALSE), collapse = ''); g <- function(k) { m <- regmatches(x, regexpr(sprintf('\"%s\"\\\\s*:\\\\s*[-0-9.eE]+', k), x)); if (length(m)) as.numeric(sub('^.*:\\\\s*', '', m)) else NA_real_ }",
  "  c(top1 = g('accuracy'), top10 = g('top10'), macro_f1 = g('macro_f1')) } else rep(NA_real_, 3)",
  "out <- data.frame(metric = names(res), recomputed = unname(res), stored = unname(stored), abs_diff = abs(unname(res) - unname(stored)))",
  "print(out, digits = 10, row.names = FALSE); cat(sprintf('max abs diff %.3g\\n', max(out$abs_diff, na.rm = TRUE)))")

# ---- the multi-project block: the same design rows on more than one project ---------------------------------------------------
# For a design NAME, the latest run of that name in every given project; rows matched by canonical text (only rows present in
# all projects). Scaled performance per project: baseline (the majority row when present, else the worst row) = 0, best = 1.
# Ranks (1 = best) per project; Friedman test over projects; Nemenyi critical difference CD = q_alpha * sqrt(k (k + 1) / (6 N))
# (Demsar 2006; q_0.05 for k = 2..10). With fewer than 5 projects the test has little power and CD is large: said so.
NEMENYI_Q05 <- c(`2` = 1.960, `3` = 2.343, `4` = 2.569, `5` = 2.728, `6` = 2.850, `7` = 2.949, `8` = 3.031, `9` = 3.102, `10` = 3.164)
results_multiproject <- function(cfgs, root, design_name, metric = "top1") {
  per <- rbindlist(lapply(cfgs, function(c) { ds <- results_designs(c, root); x <- ds[design == design_name]; if (!nrow(x)) return(NULL)
    tb <- results_table(c, root, x$latest_run[1], compute = FALSE)[failed == FALSE]
    data.table(project = c$project$name %||% "project", evidence = c$project$evidence %||% "benchmark", run = basename(x$latest_run[1]),
               canonical = vapply(tb$text, function(t) design_parse_row(t, "production")$canonical %||% t, ""), text = tb$text, value = tb[[metric]]) }), fill = TRUE)
  if (!nrow(per) || uniqueN(per$project) < 2L) return(NULL)
  common <- Reduce(intersect, split(per$canonical, per$project)); per <- per[canonical %in% common]
  if (length(common) < 2L) return(list(per = per, rows = length(common), note = "fewer than two rows in common"))
  per[, base := { m <- value[canonical %in% design_parse_row("majority")$canonical]; if (length(m)) m[1] else min(value) }, by = project]
  per[, scaled := (value - base) / pmax(max(value) - base, 1e-12), by = project][, rank := rank(-value, ties.method = "average"), by = project]
  M <- as.matrix(dcast(per, project ~ canonical, value.var = "value")[, -1]); N <- nrow(M); k <- ncol(M)
  fr <- tryCatch(stats::friedman.test(M), error = function(e) NULL)
  q <- NEMENYI_Q05[as.character(k)]; cd <- if (!is.na(q)) unname(q) * sqrt(k * (k + 1) / (6 * N)) else NA_real_
  avg <- per[, .(mean_rank = mean(rank), mean_scaled = mean(scaled)), by = .(canonical)][order(mean_rank)]
  list(per = per, average = avg, projects = unique(per[, .(project, evidence, run)]), N = N, k = k, friedman = if (!is.null(fr)) list(statistic = unname(fr$statistic), p = fr$p.value) else NULL,
       cd = cd, metric = metric, warning = if (N < 5L) sprintf("%d projects: the Friedman test has little power and the critical difference (%.2f ranks) is large; read the ranks as a description, not a test", N, cd) else NA_character_)
}
# the critical-difference diagram (average ranks on an axis, CD bar; rows within CD of each other joined)
results_plot_cd <- function(mp) {
  a <- mp$average; k <- nrow(a); graphics::par(mar = c(1, 1, 3, 1))
  graphics::plot(NA, xlim = c(1, k), ylim = c(0, 1), axes = FALSE, xlab = "", ylab = "")
  graphics::axis(3, at = seq_len(k)); graphics::mtext("average rank (1 = best)", 3, line = 2, cex = 0.8)
  y <- seq(0.85, 0.1, length.out = k)
  for (i in seq_len(k)) { graphics::segments(a$mean_rank[i], 1, a$mean_rank[i], y[i], col = "grey50"); graphics::text(a$mean_rank[i], y[i], a$canonical[i], pos = if (a$mean_rank[i] < (k + 1) / 2) 4 else 2, cex = 0.75) }
  if (!is.na(mp$cd)) { graphics::segments(1, 0.97, min(k, 1 + mp$cd), 0.97, lwd = 3); graphics::text(1, 0.93, sprintf("CD = %.2f", mp$cd), pos = 4, cex = 0.75) }
  invisible(a)
}

# the exports as the one background job (screen 5): OpenML-style JSON for every row (dev; test for promoted rows), or the bundle
export_job <- function(root, run_dir, what = c("openml", "bundle"), cfg_path = NULL, cfg = NULL, engine_root = root) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); what <- match.arg(what); job_progress(stage = paste("export:", what))
  if (what == "bundle") { rep <- Sys.glob(file.path(root, "reports", "out", sprintf("%s_%s_%s.*", cfg$project$name %||% "project", basename(dirname(run_dir)), basename(run_dir))))
    b <- research_bundle(cfg, root, run_dir, report_files = rep); cat("bundle:", b, "\n"); return(invisible(b)) }
  tab <- results_table(cfg, root, run_dir); out <- character()
  for (i in tab[failed == FALSE]$row) { out <- c(out, openml_export_row(cfg, root, run_dir, i, "dev"))
    if (!is.na(tab[row == i]$promoted_run)) out <- c(out, openml_export_row(cfg, root, run_dir, i, "test")) }
  cat("exports:", out, sep = "\n"); invisible(out)
}
