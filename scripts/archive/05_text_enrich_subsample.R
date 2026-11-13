# scripts/archive/05_text_enrich_subsample.R -- Task 06 Part B point 4-5: enrich all 10,000 evaluation-
# subsample records with doc_enrich_v0.3 (unique texts only), sequential (num_parallel=1), cached
# and therefore resumable. Writes the per-record artefact and a cost record with projections.
# Usage: Rscript scripts/archive/05_text_enrich_subsample.R

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/load_engine.R"); load_engine(root)   # one explicit load order

cfg    <- load_config()
prompt <- load_prompt("prompts/doc_enrich_v0.3.md")
schema <- enrich_schema_v02()
MODEL  <- cfg$llm$model %||% "qwen3:14b"; BASE <- cfg$llm$api_base %||% "http://localhost:11434"
NUMCTX <- as.integer(cfg$llm$num_ctx %||% 2048L); SEED <- as.integer(cfg$run$seed %||% 1L)
CACHE  <- "cache/llm"; md <- ollama_model_digest(MODEL, BASE)

# ---- target: evaluation subsample (default) or the full valid test (B1) ----
args <- commandArgs(trailingOnly = TRUE)
TARGET <- if (any(grepl("^--target(=full)?$", args)) &&
              (any(args == "--target=full") ||
               ("--target" %in% args && identical(args[which(args == "--target") + 1], "full")))) "full" else "subsample"
if (TARGET == "full") {
  te <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
          col_select = c("orgnr", "company_activity", "company_purpose", "nace_21_code")))
  te[, div2 := substr(nace_21_code, 1, 2)]
  valid <- setdiff(sort(unique(te$div2)), cfg$eval$exclude_divisions %||% "00")
  d <- te[div2 %in% valid, .(orgnr, div2, weight = 1, seen_in_train = NA)]
  d[, doc_text := build_document_text_vec(te[div2 %in% valid, company_activity],
                                          te[div2 %in% valid, company_purpose])]
  OUT_ART  <- "data/processed/doc_enrich_v0.3_fulltest.parquet"
  OUT_COST <- "runs/task06_text_enrich_full_cost.json"
  cat("TARGET: full valid test, ~44.5 h projected\n")
} else {
  sub <- as.data.table(read_parquet("splits/eval_subsample.parquet"))
  te  <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
          col_select = c("orgnr", "company_activity", "company_purpose")))
  d <- merge(sub, te, by = "orgnr", all.x = TRUE)
  d[, doc_text := mapply(build_document_text, company_activity, company_purpose)]
  OUT_ART  <- "data/processed/doc_enrich_v0.3_subsample.parquet"
  OUT_COST <- "runs/task06_text_enrich_cost.json"
}
utext <- unique(d$doc_text)                                  # unique texts only
cat(sprintf("target=%s records=%d | unique texts=%d (cache/dedup saves %d calls)\n",
            TARGET, nrow(d), length(utext), nrow(d) - length(utext)))

# ---- enrich unique texts (sequential, cached, resumable) ----
nz <- function(v) { v <- suppressWarnings(as.integer(v)); if (length(v) != 1L || is.na(v)) 0L else v }
rows <- vector("list", length(utext)); walls <- numeric(length(utext))
tok_p <- 0L; tok_e <- 0L; n_cache <- 0L; n_invalid <- 0L; t0all <- proc.time()[["elapsed"]]
for (i in seq_along(utext)) {
  t0 <- proc.time()[["elapsed"]]
  r <- enrich_doc_v03(utext[i], prompt, schema, cache_dir = CACHE, model = MODEL, api_base = BASE,
                      temperature = 0, seed = SEED, num_ctx = NUMCTX, think = FALSE,
                      external_allowed = proj_external_allowed(cfg))
  walls[i] <- proc.time()[["elapsed"]] - t0
  if (isTRUE(r$from_cache)) n_cache <- n_cache + 1L
  if (!isTRUE(r$valid_json)) n_invalid <- n_invalid + 1L
  m <- r$metrics %||% list(); tok_p <- tok_p + nz(m$prompt_eval_count); tok_e <- tok_e + nz(m$eval_count)
  row <- enrich_record_row(r); row$doc_text <- utext[i]; rows[[i]] <- row
  if (i %% 200L == 0L || i == length(utext))
    cat(sprintf("  [%d/%d] cache=%d invalid=%d elapsed=%.0fs\n",
                i, length(utext), n_cache, n_invalid, proc.time()[["elapsed"]] - t0all))
}
wall <- proc.time()[["elapsed"]] - t0all
enr <- as.data.table(rbindlist(rows))
enr[, `:=`(prompt_version = prompt$version, model_digest = md)]

# ---- map unique-text enrichment back to all 10,000 records (keyed by orgnr) ----
out <- merge(d[, .(orgnr, div2, weight, seen_in_train, doc_text)], enr, by = "doc_text", all.x = TRUE)
setcolorder(out, c("orgnr", "div2", "weight", "seen_in_train", "main_activity", "normalised_text",
                   "keywords_text", "ancillary_text", "input_language", "n_keywords",
                   "valid_json", "prompt_version", "model_digest"))
dir.create("data/processed", showWarnings = FALSE, recursive = TRUE)
write_parquet(out[, !c("from_cache")], OUT_ART)

# ---- cost record + projections (unique texts) ----
proj_unique <- function(path) {
  t <- as.data.table(read_parquet(path, col_select = c("company_activity", "company_purpose")))
  t[, dt := mapply(build_document_text, company_activity, company_purpose)]
  length(unique(t[nzchar(trimws(dt)), dt]))
}
u_test  <- proj_unique("test_norwaydata_2026-01-13.parquet")
u_train <- proj_unique("train_norwaydata_2026-01-13.parquet")
spr <- mean(walls[walls > 0], na.rm = TRUE)                  # seconds per fresh call
report <- list(prompt_version = prompt$version, model = MODEL, model_digest = md, seed = SEED,
  num_ctx = NUMCTX, subsample_records = nrow(d), unique_texts = length(utext),
  calls_fresh = length(utext) - n_cache, calls_from_cache = n_cache, invalid_json = n_invalid,
  prompt_tokens = tok_p, completion_tokens = tok_e, tokens_total = tok_p + tok_e,
  wall_seconds = round(wall, 1), wall_hours = round(wall / 3600, 2),
  seconds_per_record = round(spr, 3),
  projection = list(
    subsample = list(records = nrow(d), unique_texts = length(utext), hours = round(length(utext) * spr / 3600, 2)),
    full_valid_test = list(records = 99874L, unique_texts = u_test, hours = round(u_test * spr / 3600, 2)),
    whole_register  = list(records_train = NA, unique_texts = u_train + u_test,
                           hours = round((u_train + u_test) * spr / 3600, 2))))
write_json(report, OUT_COST, auto_unbox = TRUE, pretty = TRUE, null = "null")
cat(sprintf("DONE: %d unique texts | fresh=%d cache=%d invalid=%d | tokens=%d | %.1fs (%.2f h)\n",
            length(utext), length(utext) - n_cache, n_cache, n_invalid, tok_p + tok_e, wall, wall / 3600))
cat(sprintf("projections (unique texts): full-test=%d (%.2f h) | register=%d (%.2f h)\n",
            u_test, u_test * spr / 3600, u_train + u_test, (u_train + u_test) * spr / 3600))
