# scripts/03_class_enrich.R -- class-side LLM enrichment for M2a (task 05 point 8; made generic in
# task 08 point 8). One sequential, cached qwen3:14b call per UNIQUE fine code: think off,
# temperature 0, seed 1, num_ctx 2048. The prompt, the classification name/domain and the output
# language all come from the PROJECT CONFIG, so nothing dataset-specific lives in the prompt text.
# Codes come from build_class_text() (train-derived, i.e. the codes that occur in the data); the
# includes/excludes notes are attached only when the project has a notes file (the Klass provider).
# Writes cfg$paths$class_enrich (never over an existing file without --overwrite; a column per output field) + a metrics json.
# Usage: Rscript scripts/03_class_enrich.R [--config config/<name>.yml] [--prompt class_enrich_v0.2] [--limit N] [--overwrite]
#   Norwegian reference (committed) was built with config/norway_nace.yml + class_enrich_v0.1; do NOT
#   re-run it. Run v0.2 on other projects (e.g. config/esco_isco.yml).
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/load_engine.R"); load_engine(root)
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

args   <- commandArgs(trailingOnly = TRUE)
getflag <- function(n, d = NULL) { i <- which(args == paste0("--", n)); if (length(i)) args[i + 1] else d }
limit    <- as.integer(getflag("limit", NA))
cfg_path <- getflag("config", NULL)
prompt_v <- getflag("prompt", "class_enrich_v0.2")

cfg <- if (!is.null(cfg_path)) load_config(path = cfg_path, root = root) else load_config(root = root)
validate_project(cfg)
# an existing file (and its record) is replaced only with --overwrite; asked before any call, also with --limit
out_path <- proj_path(root, cfg$paths$class_enrich %||% sprintf("data/processed/%s.parquet", prompt_v))
mp <- file.path(root, "runs", sprintf("%s_metrics.json", tools::file_path_sans_ext(basename(out_path))))
class_enrich_no_overwrite(c(out_path, mp), args)
prompt  <- load_prompt(file.path(root, "prompts", paste0(prompt_v, ".md")))
model   <- cfg$llm$model %||% "qwen3:14b"
api     <- cfg$llm$api_base %||% cfg$llm$base_url %||% "http://localhost:11434"
num_ctx <- as.integer(cfg$llm$num_ctx %||% 2048L)
seed    <- as.integer(cfg$run$seed %||% 1L)
digest_ <- ollama_model_digest(model, api)
def_key <- proj_default_variant_key(cfg)
cname   <- proj_classification_name(cfg); cdomain <- proj_classification_domain(cfg)
clang   <- proj_prompt_language(cfg)

# ---- per-code enrichment input (unique fine codes that occur in the data) ----
ct <- build_class_text(cfg)                                  # class_codes: code, div, text_<key...>
cc <- as.data.table(ct$class_codes)
tcol <- paste0("text_", def_key)
uc <- unique(cc[, .(code, div, code_title = get(tcol))])[order(code)]
# division-level title = the concatenated group titles (from build_class_text's division rows)
dv <- as.data.table(ct$class_text)[, .(div = code, division_title = get(tcol))]
uc <- merge(uc, dv, by = "div", all.x = TRUE)[order(code)]

# notes (includes/excludes) only when the project has a notes file (the Klass provider)
klass_rel <- cfg$paths$klass_notes %||% ""
has_notes <- nzchar(klass_rel) && file.exists(proj_path(root, klass_rel))
if (has_notes) {
  cn <- build_class_codes_notes(ct$class_codes, proj_path(root, klass_rel), def_key)
  cn <- cn[, .SD[1], by = code]
  uc <- merge(uc, cn[, .(code, notes_incl, notes_excl)], by = "code", all.x = TRUE)
} else { uc[, notes_incl := ""]; uc[, notes_excl := ""] }
uc[is.na(notes_incl), notes_incl := ""][is.na(notes_excl), notes_excl := ""]
uc[is.na(division_title), division_title := ""]
setorder(uc, code)
if (!is.na(limit)) uc <- uc[seq_len(min(limit, .N))]

cap <- function(s, n) { s <- s %||% ""; if (nchar(s) <= n) return(s); sub("\\s+\\S*$", "", substr(s, 1, n)) }
NOTE_CAP <- 1500L; EXCL_CAP <- 800L
uc[, incl_capped := as.integer(nchar(notes_incl) > NOTE_CAP)]
uc[, excl_capped := as.integer(nchar(notes_excl) > EXCL_CAP)]

cat(sprintf("class enrichment [%s]: %d codes | %s / %s / %s | model=%s digest=%s seed=%d\n",
            prompt_v, nrow(uc), cname, cdomain, clang, model, substr(digest_ %||% "NA", 1, 12), seed))

out <- vector("list", nrow(uc)); tok_prompt <- 0L; tok_eval <- 0L; n_cache <- 0L; n_invalid <- 0L; n_trunc <- 0L
t0 <- proc.time()[["elapsed"]]
for (i in seq_len(nrow(uc))) {
  r <- uc[i]
  fields <- list(
    classification_name = cname, domain = cdomain, language = clang,
    division_code = r$div, division_title = r$division_title, code = r$code, code_title = r$code_title,
    notes_or_none    = if (nzchar(r$notes_incl)) cap(r$notes_incl, NOTE_CAP) else "None",
    excluded_or_none = if (nzchar(r$notes_excl)) cap(r$notes_excl, EXCL_CAP) else "None")
  rec <- enrich_class_code(fields, prompt, cache_dir = file.path(root, "cache/llm"),
                           model = model, api_base = api, temperature = 0, seed = seed,
                           num_ctx = num_ctx, think = FALSE, model_digest = digest_,
                           external_allowed = proj_external_allowed(cfg))
  if (isTRUE(rec$from_cache)) n_cache <- n_cache + 1L
  if (!isTRUE(rec$valid_json)) n_invalid <- n_invalid + 1L
  if (r$incl_capped || r$excl_capped) n_trunc <- n_trunc + 1L
  m <- rec$metrics %||% list()
  nz <- function(v) { v <- suppressWarnings(as.integer(v)); if (length(v) != 1L || is.na(v)) 0L else v }
  tok_prompt <- tok_prompt + nz(m$prompt_eval_count); tok_eval <- tok_eval + nz(m$eval_count)
  out[[i]] <- data.table(code = r$code, division_code = r$div, code_title = r$code_title,
    keywords_text = paste(rec$keywords, collapse = "; "),
    typical_descriptions_text = paste(rec$typical_descriptions, collapse = " | "),
    excluded_text = paste(rec$excluded, collapse = "; "),
    n_keywords = length(rec$keywords), n_typicals = length(rec$typical_descriptions),
    n_excluded = length(rec$excluded), valid_json = isTRUE(rec$valid_json), from_cache = isTRUE(rec$from_cache))
  if (i %% 25L == 0L || i == nrow(uc))
    cat(sprintf("  [%d/%d] cache=%d invalid=%d elapsed=%.0fs\n", i, nrow(uc), n_cache, n_invalid, proc.time()[["elapsed"]] - t0))
}
wall <- proc.time()[["elapsed"]] - t0
res <- rbindlist(out)

dir.create(dirname(out_path), showWarnings = FALSE, recursive = TRUE)
write_parquet(res, out_path)
metrics <- list(prompt_version = prompt$version, classification = cname, domain = cdomain, language = clang,
  model = model, model_digest = digest_, seed = seed, num_ctx = num_ctx, think = FALSE, temperature = 0,
  n_codes = nrow(uc), n_calls_made = nrow(uc) - n_cache, n_from_cache = n_cache, n_invalid_json = n_invalid,
  n_notes_truncated = n_trunc, prompt_tokens = tok_prompt, completion_tokens = tok_eval,
  tokens_total = tok_prompt + tok_eval, wall_seconds = round(wall, 1), wall_minutes = round(wall / 60, 2))
dir.create(file.path(root, "runs"), showWarnings = FALSE)
write_json(metrics, mp, auto_unbox = TRUE, pretty = TRUE, null = "null")
cat(sprintf("DONE %s: %d codes | calls=%d cache=%d invalid=%d | tokens=%d | %.1f min -> %s\n",
            prompt_v, nrow(uc), nrow(uc) - n_cache, n_cache, n_invalid, tok_prompt + tok_eval, wall / 60, out_path))
