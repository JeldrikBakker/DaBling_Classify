# R/text_layers.R -- TEXT ENRICHMENT as layers (task 11 part D, item 14).
#
# The LLM's normalisation of the document texts (prompt doc_enrich_v0.x: main activity, normalised text, keywords,
# ancillary, input language) becomes three document-side text layers: T_kw (main activity + keywords), T_norm (the
# normalised text), T_all (main activity + keywords + normalised text). The ancillary field is NEVER part of a text
# (tested). Invalid or empty records fall back to the raw text and are counted. No new LLM calls in this task: the
# layers are built from the stored enrichment (the evaluation-subsample run of task 05, from the cache).
#
# Before a run: the prompt check (classification-agnostic, enforced: the prompt may not name the classification,
# contain its codes or a list of its class titles) and the cost projection (unique texts in the target, how many are in
# the cache, projected hours and tokens from the stored throughput measurement).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

TEXT_LAYER_VARIANTS <- c(T_kw = "kw", T_norm = "norm", T_all = "all")

# ---- the classification-agnostic prompt check ---------------------------------------------------------------------------
# refuses (returns ok = FALSE with the reasons) when the prompt names the classification or a classification system,
# contains a code of the classification, or contains three or more class titles
prompt_check_agnostic <- function(cfg, prompt_text, titles = NULL) {
  p <- txt_lower(prompt_text, proj_text_locale(cfg)); why <- character()
  nm <- txt_lower(cfg$classification$name %||% "", proj_text_locale(cfg))
  if (nzchar(nm) && grepl(nm, p, fixed = TRUE)) why <- c(why, sprintf("names the classification ('%s')", cfg$classification$name))
  sys <- c("nace", "isco", "isic", "naics", "esco", "sn2007", "sn2025", "nomenclature", "classification code", "klassifikasjon", "næringskode")
  hit <- sys[vapply(sys, function(k) grepl(paste0("\\b", k, "\\b"), p, perl = TRUE), TRUE)]
  if (length(hit)) why <- c(why, sprintf("names a classification system or code (%s)", paste(hit, collapse = ", ")))
  if (grepl("\\b[0-9]{2}\\.[0-9]{1,3}\\b", p, perl = TRUE)) why <- c(why, "contains a code pattern (nn.n)")
  if (length(titles)) { t <- unique(txt_lower(titles[!is.na(titles) & nchar(titles) >= 12L], proj_text_locale(cfg)))
    n <- sum(vapply(t, function(x) grepl(x, p, fixed = TRUE), TRUE)); if (n >= 3L) why <- c(why, sprintf("contains %d class titles (a class list)", n)) }
  list(ok = !length(why), reasons = why)
}
prompt_read <- function(root, version) { f <- file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root), "prompts", paste0(version, ".md")); if (!file.exists(f)) stop("PROMPT: no prompts/", version, ".md", call. = FALSE)
  paste(readLines(f, warn = FALSE, encoding = "UTF-8"), collapse = "\n") }

# ---- the layers ---------------------------------------------------------------------------------------------------------
# one layer per variant: content (doc_id, text, fallback), the set the documents come from, the cost record of the run
text_layers_build <- function(cfg, root, raw_text) {
  ep <- proj_path(root, cfg$paths$text_enrich %||% "data/processed/doc_enrich_v0.3_subsample.parquet")
  if (!file.exists(ep)) return(list())
  e <- as.data.table(arrow::read_parquet(ep)); pv <- unique(e$prompt_version %||% NA_character_)
  out <- list()
  for (id in names(TEXT_LAYER_VARIANTS)) {
    t <- enriched_doc_text(e, TEXT_LAYER_VARIANTS[[id]], raw_text)
    bad <- e[!(valid_json %in% TRUE)]$orgnr
    content <- t[, .(doc_id = as.character(orgnr), text, fallback = orgnr %in% bad | is.na(e$main_activity[match(orgnr, e$orgnr)]))]
    out[[id]] <- list(id = id, kind = "text_enrichment", key = proj_default_variant_key(cfg), content = content,
      source = list(type = "llm text enrichment", file = cfg$paths$text_enrich %||% "data/processed/doc_enrich_v0.3_subsample.parquet",
                    sha256 = digest::digest(file = ep, algo = "sha256"), prompt = paste(pv, collapse = ","), model_digest = unique(e$model_digest %||% NA)[1],
                    set = "evaluation subsample (test); no labels shown", fields = TEXT_LAYER_VARIANTS[[id]]),
      cost = c(cfg$text$enrich_cost %||% list(calls = nrow(e), tokens = NA, seconds = NA, cache_share = NA, failures = sum(!(e$valid_json %in% TRUE))),
               list(fingerprints = fingerprint_summary(e$model_digest %||% rep(NA_character_, nrow(e))))),
      weight = 1, declares = list(files = c("text_layers.R", "text_enrich.R", "cost.R"), packages = c("data.table", "arrow")),
      content_sha256 = .content_hash(content[, .(code = doc_id, div = "", text)]))
  }
  out
}
# inspection of a text layer: empty, fallbacks, language, padding, codes/classification terms, ancillary in text, 20 examples
text_layer_inspect <- function(cfg, x, enr, raw_text, n_examples = 20L) {
  txt <- x$content$text; loc <- proj_text_locale(cfg)
  chk <- list(docs = nrow(x$content), empty = sum(is.na(txt) | !nzchar(trimws(txt))), fallback_raw = sum(x$content$fallback))
  e <- as.data.table(enr)[match(x$content$doc_id, as.character(orgnr))]
  anc <- strsplit(ifelse(is.na(e$ancillary_text), "", e$ancillary_text), ";\\s*")
  chk$ancillary_in_text <- sum(mapply(function(a, t) { a <- trimws(a); a <- a[nchar(a) >= 8L]; length(a) > 0L && any(vapply(a, function(z) grepl(z, t, fixed = TRUE), TRUE)) }, anc, txt))
  chk$codes_in_text <- sum(grepl("\\b[0-9]{2}\\.[0-9]{1,3}\\b", txt, perl = TRUE))
  nt <- lengths(.layer_terms(txt, loc)); chk$terms_per_doc <- as.list(stats::quantile(nt, c(0, .5, .9, 1), names = FALSE))
  set.seed(1L); k <- sample.int(nrow(x$content), min(n_examples, nrow(x$content)))
  raw <- as.data.table(raw_text)[, .(doc_id = as.character(orgnr), raw = text)]
  ex <- data.table(doc_id = x$content$doc_id[k], set = "test (evaluation subsample)", before = raw$raw[match(x$content$doc_id[k], raw$doc_id)], after = txt[k])
  list(checks = chk, examples = ex)
}

# ---- cost projection before the click -----------------------------------------------------------------------------------
# unique texts of the target (evaluation subsample or the full test set), how many are cached (by the prompt's cache
# key), and the projection from the stored throughput measurement (seconds and tokens per document)
text_enrich_projection <- function(cfg, root, texts, prompt_version, cache_dir = "cache/llm", throughput = "runs/task01_throughput/report.json") {
  u <- unique(texts[!is.na(texts) & nzchar(texts)]); pr <- tryCatch(load_prompt(file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root), "prompts", paste0(prompt_version, ".md"))), error = function(e) NULL)
  pcfg <- llm_resolve(cfg)
  cached <- if (!is.null(pr)) sum(vapply(u, function(t) file.exists(file.path(root, cache_dir, paste0(llm_cache_key(pcfg, pr$version, pr$system, render_user(pr$user, t)), ".json"))), TRUE)) else NA_integer_
  tp <- tryCatch(jsonlite::read_json(file.path(root, throughput)), error = function(e) NULL)
  fresh <- length(u) - (cached %||% 0L)
  list(unique = length(u), cached = cached, fresh = fresh, model = tp$model %||% pcfg$model, measured_on = tp$prompt_version %||% NA,
       hours = if (!is.null(tp)) fresh * tp$seconds_per_doc$mean / 3600 else NA_real_,
       tokens = if (!is.null(tp)) round(fresh * (tp$tokens_per_doc$prompt_mean + tp$tokens_per_doc$completion_mean)) else NA_real_)
}

# store the text layers (Apply on the Texts tab): a content equal to the latest version is not written again; a new
# content is the next version, unseen until inspected. Raw texts of the test file give the "before" of the examples.
text_layers_write <- function(cfg, root, progress = function(m) invisible()) {
  rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test), label = FALSE)
  raw <- units_record_text(cfg, units_build(cfg, rec, label_col = NULL), proj_default_text_variant(cfg), rec)
  T <- text_layers_build(cfg, root, raw); if (!length(T)) return(list())
  enr <- arrow::read_parquet(proj_path(root, cfg$paths$text_enrich %||% "data/processed/doc_enrich_v0.3_subsample.parquet"))
  dir.create(layers_dir(cfg, root), recursive = TRUE, showWarnings = FALSE); out <- list()
  for (id in names(T)) { progress(id); x <- T[[id]]; vs <- layer_versions(cfg, root, id)
    if (length(vs) && identical(vs[[length(vs)]]$content_sha256, x$content_sha256)) { out[[id]] <- vs[[length(vs)]]; next }
    v <- if (length(vs)) max(vapply(vs, function(m) as.integer(m$version), 0L)) + 1L else 1L
    d <- file.path(layers_dir(cfg, root), sprintf("%s_v%d", id, v)); dir.create(d)
    arrow::write_parquet(x$content, file.path(d, "content.parquet"))
    m <- list(id = id, kind = x$kind, key = x$key, version = v, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), source = x$source, cost = x$cost,
              weight = 1, declares = x$declares, content_sha256 = x$content_sha256, n_docs = nrow(x$content),
              inspection = c(text_layer_inspect(cfg, x, enr, raw), list(seen = FALSE, seen_by = NULL, seen_at = NULL, seen_basis = NULL)))
    jsonlite::write_json(m, file.path(d, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA); out[[id]] <- m }
  out
}
text_layers_job <- function(root, cfg_path, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root); w <- text_layers_write(cfg, root, progress = function(m) job_progress(stage = m))
  cat(sprintf("text layers: %s\n", paste(sprintf("%s v%s", names(w), vapply(w, function(m) as.character(m$version), "")), collapse = ", "))); invisible(TRUE)
}
