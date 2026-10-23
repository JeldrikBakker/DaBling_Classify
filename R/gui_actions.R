# R/gui_actions.R -- one function per GUI action. Each wraps existing engine functions, and the
# ones that compute go through start_run()/finish_run() so a GUI action produces exactly the same
# run artefacts a script run would. The scripts in scripts/ call these same functions, so the GUI
# and the CLI cannot drift apart. No side effects at source time. Engine files (config, splits,
# class_text, runs, registry, ...) must be sourced before these are called.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- read-only project summary for the Project & data tab -------------------
gui_load_project <- function(config_name = NULL, root = project_root()) {
  cfg <- if (is.null(config_name) || !nzchar(config_name)) load_config(root = root)
         else {
           p <- file.path(root, "config", config_name)
           if (!file.exists(p) || dir.exists(p)) stop("config file not found: ", p)
           load_config(path = p, root = root)
         }
  nrows <- function(p) tryCatch(as.integer(nrow(arrow::open_dataset(file.path(root, p)))),
                                error = function(e) NA_integer_)
  paths <- list(train = cfg$paths$train, test = cfg$paths$test,
                train_rows = nrows(cfg$paths$train), test_rows = nrows(cfg$paths$test))
  prof <- tryCatch(paste(readLines(file.path(root, "docs/01_data_profile_summary.md"),
                                   warn = FALSE, encoding = "UTF-8"), collapse = "\n"),
                   error = function(e) "(profile summary not found)")
  man <- tryCatch(read_json(file.path(root, "splits/manifest.json"), simplifyVector = TRUE),
                  error = function(e) NULL)
  sub <- tryCatch({
    s <- as.data.table(read_parquet(file.path(root, "splits/eval_subsample.parquet")))
    bydiv <- s[, .(n = .N), by = div2][order(n)]
    list(n = nrow(s), sum_weights = round(sum(s$weight)),
         smallest = bydiv[1], largest = bydiv[.N])
  }, error = function(e) NULL)
  list(config_name = config_name %||% "(default)", cfg = cfg, paths = paths, profile = prof,
       manifest = man, subsample = sub,
       valid_divisions = cfg$eval$valid_divisions %||% "all present in test truth",
       exclude_divisions = cfg$eval$exclude_divisions %||% character(),
       test_readonly = TRUE)
}

# ---- data intake (task 08 part B): build/validate/save a project config, profile, split ------
# Thin wrappers over R/intake.R so the GUI stays a layer over testable functions and a script can do
# the same. gui_new_project() builds + validates + writes config/<name>.yml from an intake mapping.
gui_new_project <- function(mapping, name, root = project_root(), progress = message) {
  progress("building project config ...")
  cfg <- intake_build_config(mapping, root = root)
  validate_project(cfg)
  p <- intake_save_config(cfg, name, root = root)
  progress(paste("saved", p))
  list(path = p, cfg = cfg)
}
gui_profile_project <- function(cfg, root = project_root(), progress = message) {
  progress("profiling dataset ...")
  P <- profile_project(cfg, root = root)
  md <- file.path(root, "docs", sprintf("profile_%s.md",
          tools::file_path_sans_ext(basename(cfg$.path %||% "project"))))
  tryCatch(write_project_profile_md(P, md), error = function(e) NULL)
  list(profile = P, md = md)
}
gui_project_splits <- function(cfg, root = project_root(), progress = message) {
  progress("making splits (respecting split column if configured) ...")
  out_dir <- file.path(root, cfg$paths$splits %||% "splits")
  res <- make_project_splits(cfg, root = root, out_dir = out_dir)
  progress(sprintf("train=%d dev=%d test=%d | subsample n=%d",
                   res$splits$manifest$counts$train, res$splits$manifest$counts$dev,
                   res$splits$manifest$counts$test, res$subsample$n))
  res
}

# ---- regenerate splits with a new seed: a NEW versioned set, never overwriting -------------
# Writes to splits/versions/seed<seed>_<timestamp>/ and records the action as a run. The canonical
# splits/ used by the harness is never touched. Returns the run id and the new split directory.
gui_make_splits <- function(cfg, seed, root = project_root(), progress = message) {
  cfg2 <- cfg; cfg2$run$seed <- as.integer(seed); cfg2$.root <- root
  run <- start_run(cfg2, method = "make_splits", mode = "gui",
                   label = paste0("seed", seed))
  progress(paste0("RUNDIR: ", run$dir))   # emitted early so a cancel can mark this run aborted
  out_dir <- file.path(root, "splits", "versions",
                       sprintf("seed%d_%s", as.integer(seed), format(Sys.time(), "%Y%m%d_%H%M%S")))
  if (dir.exists(out_dir)) stop("versioned split dir already exists (will not overwrite): ", out_dir)
  dir.create(out_dir, recursive = TRUE)
  progress(sprintf("regenerating splits with seed %d -> %s", seed, out_dir))
  t <- proc.time()[["elapsed"]]
  sp <- make_splits(cfg2, train_path = file.path(root, cfg2$paths$train),
                    test_path = file.path(root, cfg2$paths$test), out_dir = out_dir)
  excl <- cfg2$eval$exclude_divisions %||% character()
  valid <- setdiff(cfg2$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), excl)
  sub <- make_eval_subsample(cfg2, sp$test[div2 %in% valid], out_dir = out_dir)
  log_stage(run, "make_splits", proc.time()[["elapsed"]] - t)
  progress(sprintf("train=%d dev=%d test=%d | subsample n=%d sum_w=%.0f",
                   sp$manifest$counts$train, sp$manifest$counts$dev, sp$manifest$counts$test,
                   sub$n, sub$sum_weights))
  finish_run(run, extra = list(action = "make_splits", seed = as.integer(seed),
    split_dir = out_dir, counts = sp$manifest$counts,
    subsample_n = sub$n, subsample_sum_weights = sub$sum_weights))
  progress("done.")
  list(run_id = run$id, run_dir = run$dir, split_dir = out_dir)
}

# ---- benchmark: run one method through the SHARED run_benchmark() core -----------------------
# scripts/02_harness.R calls the same run_benchmark(), so GUI and CLI cannot drift apart; the
# parity test (test-gui-parity.R) confirms the wiring. Returns the run id and dir. Requires the
# engine + method files + R/run_benchmark.R to be sourced (app.R and the parity test do this).
gui_run_benchmark <- function(method, text_variant = NULL, mode = c("sample","full"),
                              sample_n = 10000L, predict_text = NA, root = project_root(),
                              cfg = NULL, progress = message, promote = NULL) {
  mode <- match.arg(mode)
  if (is.null(cfg)) cfg <- load_config(root = root)
  if (is.null(text_variant) || !nzchar(text_variant)) text_variant <- proj_default_text_variant(cfg)
  progress(paste("running:", method, text_variant, mode))
  res <- run_benchmark(cfg, method_id = method, text_variant = text_variant, mode = mode,
                       sample_n = as.integer(sample_n),
                       predict_text = if (is.na(predict_text)) NA_character_ else predict_text,
                       root = root, promote = promote)
  list(run_id = res$run_id, run_dir = res$run_dir, weighted_accuracy = res$weighted_accuracy)
}

# ---- render the Quarto benchmark report for a set of runs -----------------------------------
gui_render_report <- function(run_dirs = NULL, root = project_root(), progress = message) {
  qmd <- file.path(root, "reports", "benchmark_report.qmd")
  progress("rendering benchmark_report.qmd ...")
  # pass the selected runs to the report (params$runs); NULL => the report uses all full runs. Without
  # this the report ignored the selection and always rendered every run (mixing projects).
  ep <- if (!is.null(run_dirs) && length(run_dirs)) list(runs = as.list(normalizePath(run_dirs, mustWork = FALSE))) else list()
  res <- tryCatch({ quarto::quarto_render(qmd, quiet = TRUE, execute_params = ep); "ok" },
                  error = function(e) conditionMessage(e))
  html <- file.path(root, "reports", "benchmark_report.html")
  list(ok = identical(res, "ok"), html = if (file.exists(html)) html else NA_character_, message = res)
}

# ---- enrichment wrappers: each is a run folder with the prompt text, model digest and LLM
#      statistics, exactly as from the script (point 9). The heavy calls are cached, so a GUI
#      re-run is fast; start_run() supplies config/seed/git/hardware (incl. the Ollama model
#      digest), and we copy the prompt + the cost/metrics json into the run folder.
.gui_enrich_run <- function(cfg, action, prompt_version, script, artefact, stats_src, root, progress,
                            script_args = character()) {
  pf <- file.path(root, "prompts", paste0(prompt_version, ".md"))
  if (!file.exists(pf))
    return(list(ok = FALSE, message = paste("prompt not available yet:", prompt_version)))
  if (exists("ensure_hardware_fingerprint"))
    try({ pc <- llm_resolve(cfg)
          ensure_hardware_fingerprint(file.path(root, "runs", "hardware.json"), pc$model %||% "qwen3:14b", pc$base_url, pc$provider) }, silent = TRUE)
  run <- start_run(cfg, method = action, mode = "gui", label = prompt_version)
  progress(paste0("RUNDIR: ", run$dir))
  progress(paste("running", script, paste(script_args, collapse = " "), "(cached calls are free) ..."))
  # preserve the canonical one-time cost record: the script rewrites stats_src with THIS run's
  # (cached) stats; we copy those into the run folder, then restore the canonical file.
  canon <- file.path(root, stats_src)
  bak <- if (file.exists(canon)) readLines(canon, warn = FALSE) else NULL
  t <- proc.time()[["elapsed"]]
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c(script, script_args),
                                  stdout = TRUE, stderr = TRUE))
  for (ln in out) if (grepl("DONE|invalid|calls|tokens|\\[[0-9]", ln)) progress(ln)
  log_stage(run, "enrich", proc.time()[["elapsed"]] - t)
  file.copy(pf, file.path(run$dir, "prompt.md"), overwrite = TRUE)               # prompt text
  stats <- NULL
  if (file.exists(canon)) {
    file.copy(canon, file.path(run$dir, "llm_stats.json"), overwrite = TRUE)     # this run's stats
    stats <- tryCatch(jsonlite::read_json(canon, simplifyVector = TRUE), error = function(e) NULL)
    if (!is.null(bak)) writeLines(bak, canon)                                     # restore canonical
  }
  finish_run(run, extra = list(action = action, prompt_version = prompt_version,
    artefact = artefact, llm_stats = stats))
  list(ok = TRUE, run_id = run$id, run_dir = run$dir,
       artefact = file.path(root, artefact), stats = stats, log = out)
}

gui_enrich_classes <- function(cfg, prompt_version = "class_enrich_v0.1", root = project_root(),
                               progress = message) {
  .gui_enrich_run(cfg, "enrich_classes", prompt_version, "scripts/03_class_enrich.R",
                  "data/processed/class_enrich_v0.1.parquet", "runs/class_enrich_v0.1_metrics.json",
                  root, progress)
}

gui_enrich_texts <- function(cfg, prompt_version = "doc_enrich_v0.3", target = c("subsample","full"),
                             confirmed = FALSE, plan_only = FALSE, root = project_root(),
                             progress = message) {
  target <- match.arg(target)
  # the full valid test is one LLM call per record (~44.5 h projected); it must be explicitly
  # confirmed. B1: the confirmation is now honoured (it was ignored, so full fell back to subsample).
  if (target == "full" && !isTRUE(confirmed))
    return(list(ok = FALSE, target = target,
                message = "full-test text enrichment (~44.5 h) needs explicit confirmation."))
  full <- identical(target, "full")
  progress(if (full) "TARGET: full valid test, ~44.5 h projected"
           else "TARGET: evaluation subsample (10,000 records)")
  plan <- list(ok = TRUE, target = target, projected_hours = if (full) 44.5 else NA,
               script = "scripts/05_text_enrich_subsample.R",
               script_args = if (full) "--target=full" else character(),
               artefact = if (full) "data/processed/doc_enrich_v0.3_fulltest.parquet"
                          else "data/processed/doc_enrich_v0.3_subsample.parquet")
  if (isTRUE(plan_only)) return(plan)                # for the headless gate test; does not run
  stats_src <- if (full) "runs/task06_text_enrich_full_cost.json" else "runs/task06_text_enrich_cost.json"
  .gui_enrich_run(cfg, "enrich_texts", prompt_version, plan$script, plan$artefact, stats_src,
                  root, progress, script_args = plan$script_args)
}
