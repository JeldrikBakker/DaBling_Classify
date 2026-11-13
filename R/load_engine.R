# R/load_engine.R -- the SINGLE explicit load order for the whole project. Shiny's automatic R/
# sourcing is disabled (R/_disable_autoload.R) because it is alphabetical and order-blind; here the
# order is fixed once: registry + helpers first, then the method_*.R files (which call
# register_method() at source time and so need registry loaded), then gui_actions and the mod_*.R
# GUI modules last. app.R, scripts/*.R and the tests all call load_engine() instead of keeping their
# own source lists, so the load order lives in exactly one place. No side effects at source time.

load_engine <- function(root = NULL) {
  if (is.null(root)) {
    root <- getwd()
    while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
  }
  assign("ENGINE_ROOT", normalizePath(root, mustWork = FALSE), envir = globalenv())   # the code root: prompts/ live here, not in a project
  source(file.path(root, "R", "text_locale.R"), local = FALSE)   # locale-independent text helpers first (D-C4)
  txt_check_locale()
  order <- c(
    # --- base / helpers (define functions only; no register_method() at source time) ---
    "config", "project", "sources", "doc_text", "splits", "units", "classification", "health", "setup", "class_text", "contract", "registry", "runs", "proc_guard", "jobs", "i18n", "project_state",
    "metrics", "bootstrap", "calibrate", "coverage", "cost", "klass_notes", "text_enrich",
    "llm_ollama", "llm_provider", "hardware", "class_enrich", "layers", "overlap", "weighting", "preprocess", "text_layers", "synthetic", "data_terms", "layers_human", "layers_embed", "report_views", "run_benchmark", "sampling", "labelling", "label_store", "agreement", "llm_rater", "rounds", "crossfit",
    # --- methods (register_method() runs at source time -> registry must already be loaded) ---
    "method_tfidf_logreg", "method_tfidf_cosine", "method_fasttext", "methods_b",
    # --- the design grammar (task 13; resolves rows to the registered methods at call time) ---
    "design", "design_exec", "rag", "design_run", "design_search", "design_promote", "production", "population", "results", "aggregate", "report_design", "export", "export_production", "plugins", "screens_cli",
    # --- GUI action layer + modules (last) ---
    "intake", "gui_actions", "mod_project", "mod_enrichment", "mod_labelling", "mod_benchmark", "mod_settings", "mod_data", "mod_setup", "mod_classes", "mod_texts", "mod_batches", "mod_coding", "mod_design", "mod_results", "shell")
  for (f in order) {
    p <- file.path(root, "R", paste0(f, ".R"))
    if (file.exists(p)) source(p, local = FALSE)   # into the global environment
  }
  invisible(root)
}
