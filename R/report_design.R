# R/report_design.R -- what the design report (reports/design_report.qmd; task 14 part C, spec 5D) needs beyond the
# reader of screen 5 (R/results.R): the banner, the design verbatim, the prompts, the error framework, the hardware and the
# figures file the GUI-report parity test compares. Every number in the report comes from R/results.R or R/aggregate.R --
# the same functions the screen calls. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# the machine a run or a report ran on (recorded by design_run from task 14 part C on; CLAUDE.md: costed and reproducible)
design_hardware <- function() {
  cpu <- tryCatch({ l <- readLines("/proc/cpuinfo", warn = FALSE); sub("^model name\\s*:\\s*", "", grep("^model name", l, value = TRUE)[1]) }, error = function(e) NA_character_)
  if (is.na(cpu) || !nzchar(cpu)) cpu <- tryCatch(system("sysctl -n machdep.cpu.brand_string", intern = TRUE), error = function(e) Sys.getenv("PROCESSOR_IDENTIFIER", NA_character_))
  ram <- tryCatch({ l <- readLines("/proc/meminfo", warn = FALSE); round(as.numeric(gsub("[^0-9]", "", grep("^MemTotal", l, value = TRUE))) / 1024^2, 1) }, error = function(e) NA_real_)
  gpu <- tryCatch(suppressWarnings(system("nvidia-smi --query-gpu=name,memory.total --format=csv,noheader", intern = TRUE, ignore.stderr = TRUE)), error = function(e) character())
  list(cpu = cpu, cores_physical = parallel::detectCores(logical = FALSE), cores_logical = parallel::detectCores(), ram_gb = ram,
       gpu = if (length(gpu)) paste(gpu, collapse = "; ") else "none detected", os = paste(Sys.info()[["sysname"]], Sys.info()[["release"]]), r = R.version.string)
}

# ---- banner ------------------------------------------------------------------------------------------------------------------
report_banner <- function(cfg, root, run_dir, rows_tab) {
  sm <- tryCatch(jsonlite::read_json(file.path(run_dir, "summary.json"), simplifyVector = TRUE), error = function(e) list())
  st <- tryCatch(jsonlite::read_json(file.path(run_dir, "status.json"), simplifyVector = TRUE), error = function(e) list())
  fp <- unlist(lapply(rows_tab$row, function(i) { f <- file.path(run_dir, sprintf("row%02d", i), "calls.parquet"); if (file.exists(f)) unique(stats::na.omit(arrow::read_parquet(f)$fingerprint)) }))
  mdl <- unlist(lapply(rows_tab$row, function(i) { f <- file.path(run_dir, sprintf("row%02d", i), "calls.parquet"); if (file.exists(f)) unique(stats::na.omit(arrow::read_parquet(f)$model_id)) }))
  list(date = format(Sys.time(), "%Y-%m-%d %H:%M"), project = cfg$project$name %||% "project", design = st$design %||% NA_character_, version = st$version %||% NA,
       design_sha256 = st$content_sha256 %||% NA_character_, run = basename(run_dir), engine_commit = tryCatch(.git_commit(root), error = function(e) NA_character_),
       llm_models = unique(mdl), fingerprints = length(unique(fp)), n_dev = sm$n_dev %||% NA, fasttext_thread = sm$fasttext_thread %||% NA)
}

# ---- the design verbatim ----------------------------------------------------------------------------------------------------
report_design_verbatim <- function(cfg, root, run_dir) {
  f <- file.path(design_dir(cfg, root), paste0(basename(dirname(run_dir)), ".yml")); if (!file.exists(f)) return(NULL)
  d <- design_load(f)
  lay <- rbindlist(lapply(names(d$layers %||% list()), function(id) rbindlist(lapply(names(d$layers[[id]]), function(v) { x <- d$layers[[id]][[v]]
    data.table(layer = v, version = x$version %||% NA, seen = x$seen %||% NA, content_sha256 = substr(x$content_sha256 %||% "", 1, 12)) }))), fill = TRUE)
  cons <- d$constraints[names(d$constraints) %in% names(DESIGN_CONSTRAINTS)]
  list(file = sub(paste0(root, "/"), "", f, fixed = TRUE), name = d$name, version = d$version, text = d$text, objective = d$objective, policy = d$policy,
       constraints = cons, splits = d$splits, seed = d$seed, saved = d$saved, git_commit = d$git_commit, content_sha256 = d$content_sha256, layers = lay)
}

# ---- prompts verbatim (CLAUDE.md: the exact text of every prompt in the report) --------------------------------------------------
# the prompts behind the LLM layers the design's rows use (layer manifest source$prompt) and behind RAG rows
report_prompts <- function(cfg, root, run_dir, rows_tab) {
  dv <- report_design_verbatim(cfg, root, run_dir); out <- list()
  if (!is.null(dv) && nrow(dv$layers)) for (k in seq_len(nrow(dv$layers))) { v <- tryCatch(layer_versions(cfg, root, dv$layers$layer[k]), error = function(e) list())
    x <- Filter(function(m) identical(as.integer(m$version), as.integer(dv$layers$version[k])), v); p <- if (length(x)) x[[1]]$source$prompt else NULL
    if (!is.null(p)) out[[p]] <- list(name = p, used_by = paste("layer", dv$layers$layer[k])) }
  if (any(rows_tab$llm)) out[[RAG_PROMPT]] <- list(name = RAG_PROMPT, used_by = "RAG rows")
  er <- get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)
  lapply(out, function(x) { f <- file.path(er, "prompts", paste0(x$name, ".md")); c(x, list(file = if (file.exists(f)) sub(paste0(er, "/"), "", f, fixed = TRUE) else NA_character_,
                                                                                           text = if (file.exists(f)) paste(readLines(f, warn = FALSE), collapse = "\n") else "(prompt file not found)")) })
}

# ---- the error framework (one line per source; filled from the run, not boilerplate) ---------------------------------------------
report_error_framework <- function(cfg, root, run_dir, rows_tab) {
  sm <- tryCatch(jsonlite::read_json(file.path(run_dir, "summary.json"), simplifyVector = TRUE), error = function(e) list())
  dv <- report_design_verbatim(cfg, root, run_dir); ev <- results_row_eval(run_dir, rows_tab$row[1])
  seen <- if (!is.null(ev) && "seen_in_train" %in% names(ev)) mean(ev$seen_in_train) else NA_real_
  prom <- sum(!is.na(rows_tab$promoted_run)); llm <- any(rows_tab$llm)
  pc <- function(x) if (is.na(x)) "not measured" else sprintf("%.1f%%", 100 * x)
  data.table(source = c("representation", "measurement", "processing", "model", "contamination", "output", "time"),
    line = c(sprintf("Text variant '%s'; the unit of work is the unique text with a weight (%s).", proj_default_text_variant(cfg), "units built from the records"),
             sprintf("Labels: %s; evaluation weighted on the natural class distribution; dev rows on %s dev records (exploratory); test figures only for promoted rows (%d), on the sealed evaluation subsample with its weights.",
                     cfg$data$label_col %||% "the register label", format(sm$n_dev %||% NA, big.mark = ","), prom),
             sprintf("Preprocessing and layers as written in the design rows; layers at the versions listed (seen before use); everything derived from data fitted on train; thresholds and combiners on dev (policy '%s').", dv$policy %||% NA),
             sprintf("%d rows; learning steps fitted on the train core; fastText thread = %s (deterministic); failed rows imputed with the majority row's figures (%d).", nrow(rows_tab), format(sm$fasttext_thread %||% NA), sum(rows_tab$failed)),
             sprintf("Share of dev texts seen in train: %s (reported per row as seen / unseen).%s", pc(seen), if (llm) " LLM rows: the provider may have seen public classification material; RAG drops examples that contain the text (rag_drop_identical)." else " No LLM rows."),
             "Calibrated scores (isotonic, 2-fold cross-fitted within dev per stage); coverage at 95 % accuracy; routing thresholds on dev; corrected class totals by a confusion matrix from another sample than the one corrected.",
             sprintf("Splits version '%s' (manifest %s); data as of the files in config; the design saved %s (commit %s).", dv$splits$version %||% "canonical", substr(dv$splits$manifest_sha256 %||% "", 1, 12), dv$saved %||% NA, substr(dv$git_commit %||% "", 1, 10))))
}

# ---- the figures the report shows for the table (the parity test compares them with the screen's results_table) ------------------
report_figures <- function(tab) {
  cols <- c("row", "text", "id", "split", "policy", "top1", "top1_lo", "top1_hi", "top10", "top10_lo", "top10_hi", "coverage95", "coverage95_lo", "coverage95_hi", "macro_f1",
            "sec_per_1000", "llm_per_record", "tokens_per_record", "test_top1", "test_top1_lo", "test_top1_hi", "test_top10", "test_coverage95", "test_macro_f1", "failed")
  as.data.frame(tab[, intersect(cols, names(tab)), with = FALSE])
}

# ---- rendering (scripts/14c_report.R, the screen's "Make report") ---------------------------------------------------------------
# formats: html, pdf (through Typst, bundled with Quarto: no LaTeX needed), docx. The Quarto R session gets this session's
# library paths (renv), the run, the rows and a figures file (the parity test). Output: reports/out/<project>_<design>_<run>.<ext>
render_design_report <- function(cfg, root, run_dir, rows = NULL, formats = c("html", "pdf", "docx"), out_dir = file.path(root, "reports", "out"), figures_out = NULL, quiet = TRUE) {
  if (!nzchar(Sys.which("quarto")) && is.null(tryCatch(quarto::quarto_path(), error = function(e) NULL))) stop("REPORT: the Quarto CLI is not installed", call. = FALSE)
  dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  cp <- if (!is.null(cfg$.path)) { p <- cfg$.path; if (!file.exists(p)) p <- file.path(root, p); normalizePath(p) } else { f <- tempfile(fileext = ".rds"); saveRDS(cfg, f); f }
  er <- get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root); src <- file.path(er, "reports", "design_report.qmd")
  base <- sprintf("%s_%s_%s", cfg$project$name %||% "project", basename(dirname(run_dir)), basename(run_dir)); out <- character()
  # the copy carries the OUTPUT name, so the HTML's "Other formats" links (Quarto names them after the source) point at the
  # files that land next to it in out_dir; the links list only the formats rendered in this call (task 15 part B)
  tmp <- tempfile("report"); dir.create(tmp); qmd <- file.path(tmp, paste0(base, ".qmd")); file.copy(src, qmd)
  others <- unname(c(pdf = "typst", docx = "docx")[intersect(c("pdf", "docx"), formats)])
  links <- if (length(others)) others else FALSE
  old <- Sys.getenv("R_LIBS"); Sys.setenv(R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)); on.exit(Sys.setenv(R_LIBS = old), add = TRUE)
  run_dir <- normalizePath(run_dir); root <- normalizePath(root); out_dir <- normalizePath(out_dir); er <- normalizePath(er)   # absolute before the cd
  if (!is.null(figures_out)) figures_out <- normalizePath(figures_out, mustWork = FALSE)
  owd <- setwd(tmp); on.exit(setwd(owd), add = TRUE)       # Quarto resolves the Typst output link against the working directory
  for (fm in formats) { qf <- switch(fm, html = "html", pdf = "typst", docx = "docx", stop("REPORT: format is html, pdf or docx", call. = FALSE)); ext <- if (fm == "pdf") "pdf" else fm
    quarto::quarto_render(qmd, output_format = qf, quiet = quiet, metadata = if (fm == "html") list(`format-links` = links) else NULL,
                          execute_params = list(config = cp, run = normalizePath(run_dir), rows = if (is.null(rows)) NULL else as.list(as.integer(rows)), root = normalizePath(root), engine = normalizePath(er),
                                                figures_out = if (identical(fm, formats[1])) figures_out else NULL))
    f <- file.path(tmp, paste0(base, ".", ext)); if (!file.exists(f)) stop("REPORT: Quarto produced no ", ext, call. = FALSE)
    dest <- file.path(out_dir, paste0(base, ".", ext)); file.copy(f, dest, overwrite = TRUE); out <- c(out, dest) }
  out
}
report_job <- function(root, run_dir, rows = NULL, formats = c("html", "pdf", "docx"), cfg_path = NULL, cfg = NULL, engine_root = root) {
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); job_progress(stage = "rendering the report")
  f <- render_design_report(cfg, root, run_dir, rows, formats); cat("report:", f, sep = "\n"); invisible(f)
}
