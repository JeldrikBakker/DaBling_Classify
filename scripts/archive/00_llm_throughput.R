# scripts/archive/00_llm_throughput.R
# Task C / S0 -- measure LLM enrichment throughput on Ollama qwen3:14b.
# Draws 100 random test records, enriches each via the native /api/chat provider,
# stores raw/parsed/timings under runs/task01_throughput/, and reports throughput +
# extrapolations. A second pass confirms the cache makes reruns free.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})

# resolve project root (so this runs from anywhere)
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/doc_text.R"); source("R/llm_ollama.R")

OUT <- "runs/task01_throughput"
dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
CACHE <- "cache/llm"

MODEL <- "qwen3:14b"; BASE <- "http://localhost:11434"
SEED <- 1L; N <- 100L
prompt <- load_prompt("prompts/doc_enrich_v0.1.md")
model_digest <- ollama_model_digest(MODEL, BASE)
message("model digest: ", model_digest)

# ---- draw sample -----------------------------------------------------------
te <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
        col_select = c("orgnr","company_activity","company_purpose","language","nace_21_code")))
nonempty <- which(!is.na(te$company_activity) & nzchar(trimws(te$company_activity)))
set.seed(SEED)
idx <- sample(nonempty, N)
samp <- te[idx]
samp[, doc_text := mapply(build_document_text, company_activity, company_purpose)]

# ---- unique document texts in the FULL test set ----------------------------
all_doc <- te[, mapply(build_document_text, company_activity, company_purpose)]
n_unique_full <- uniqueN(all_doc)
n_total_full  <- nrow(te)

# ---- run 1 (cold cache) ----------------------------------------------------
run_pass <- function(dt, tag) {
  recs <- vector("list", nrow(dt))
  walls <- numeric(nrow(dt))
  for (i in seq_len(nrow(dt))) {
    t0 <- proc.time()[["elapsed"]]
    r <- enrich_document(dt$doc_text[i], prompt, cache_dir = CACHE,
                         model = MODEL, api_base = BASE, model_digest = model_digest)
    walls[i] <- proc.time()[["elapsed"]] - t0
    r$wall_s <- walls[i]; r$row <- i
    recs[[i]] <- r
    if (i %% 20 == 0) message(sprintf("[%s] %d/%d", tag, i, nrow(dt)))
  }
  recs
}

message("== run 1 (cold) ==")
recs1 <- run_pass(samp, "run1")

# ---- persist calls ---------------------------------------------------------
to_row <- function(r, s) data.table(
  row = r$row, orgnr = s$orgnr, nace_21_code = s$nace_21_code, language = s$language,
  from_cache = r$from_cache, success = r$success, valid_json = r$valid_json,
  attempts = r$attempts,
  prompt_eval_count = as.numeric(r$metrics$prompt_eval_count %||% NA),
  eval_count        = as.numeric(r$metrics$eval_count %||% NA),
  total_duration_ns = as.numeric(r$metrics$total_duration %||% NA),
  eval_duration_ns  = as.numeric(r$metrics$eval_duration %||% NA),
  wall_s = r$wall_s)
rows1 <- rbindlist(Map(to_row, recs1, split(samp, seq_len(nrow(samp)))))
fwrite(rows1, file.path(OUT, "records_run1.csv"))

# JSONL with input + raw + parsed + metrics
con <- file(file.path(OUT, "calls_run1.jsonl"), open = "w", encoding = "UTF-8")
for (i in seq_along(recs1)) {
  r <- recs1[[i]]
  writeLines(toJSON(list(row = r$row, orgnr = samp$orgnr[i], nace_21_code = samp$nace_21_code[i],
                         language = samp$language[i], input_text = r$input_text,
                         raw = r$raw, parsed = r$parsed, metrics = r$metrics,
                         success = r$success, valid_json = r$valid_json, wall_s = r$wall_s),
                    auto_unbox = TRUE, null = "null"), con)
}
close(con)

# ---- run 2 (warm cache) ----------------------------------------------------
message("== run 2 (warm) ==")
recs2 <- run_pass(samp, "run2")
rows2 <- rbindlist(Map(to_row, recs2, split(samp, seq_len(nrow(samp)))))
fwrite(rows2, file.path(OUT, "records_run2.csv"))

# ---- GPU confirmation ------------------------------------------------------
ps  <- tryCatch(paste(system2("ollama", "ps", stdout = TRUE, stderr = TRUE), collapse = "\n"),
                error = function(e) paste("ollama ps failed:", conditionMessage(e)))
smi <- tryCatch(paste(system2("nvidia-smi",
          c("--query-gpu=name,memory.total,memory.used,utilization.gpu","--format=csv,noheader"),
          stdout = TRUE, stderr = TRUE), collapse = "\n"),
          error = function(e) paste("nvidia-smi failed:", conditionMessage(e)))
writeLines(c("== ollama ps ==", ps, "", "== nvidia-smi ==", smi), file.path(OUT, "gpu.txt"))

# ---- metrics ---------------------------------------------------------------
q <- function(x, p) as.numeric(quantile(x, p, na.rm = TRUE))
n_calls_run1 <- sum(!rows1$from_cache)
n_calls_run2 <- sum(!rows2$from_cache)
n_fail  <- sum(!rows1$success)
n_bad   <- sum(!rows1$valid_json)
w <- rows1$wall_s[!rows1$from_cache]

mean_wall <- mean(w)
report <- list(
  model = MODEL, model_digest = model_digest, prompt_version = prompt$version,
  n = N, seed = SEED, run_at = as.character(Sys.time()),
  seconds_per_doc = list(mean = mean(w), median = median(w), p90 = q(w, .90)),
  tokens_per_doc  = list(prompt_mean = mean(rows1$prompt_eval_count, na.rm = TRUE),
                         completion_mean = mean(rows1$eval_count, na.rm = TRUE)),
  failure_rate = n_fail / N, invalid_json_rate = n_bad / N,
  n_llm_calls_run1 = n_calls_run1, n_llm_calls_run2 = n_calls_run2,
  extrapolation_hours = list(
    per_doc_seconds = mean_wall,
    n10k_all_hours   = mean_wall * 10000 / 3600,
    n110k_all_hours  = mean_wall * 110182 / 3600,
    n_total_full = n_total_full, n_unique_full = n_unique_full,
    unique_fraction = n_unique_full / n_total_full,
    n_unique_full_hours = mean_wall * n_unique_full / 3600),
  gpu = list(ollama_ps = ps)
)
write_json(report, file.path(OUT, "report.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")

# ---- 20 examples for human inspection --------------------------------------
ex <- file(file.path("docs", "task01_enrichment_examples.md"), open = "w", encoding = "UTF-8")
writeLines(c("# Task 01 — enrichment examples (doc_enrich_v0.1, qwen3:14b)", "",
             "20 input -> output pairs for human inspection. Descriptive only; flag only obvious",
             "breakage (empty fields, wrong language, refusal, classification codes / NACE terms).", ""), ex)
for (i in seq_len(min(20, length(recs1)))) {
  r <- recs1[[i]]
  writeLines(c(sprintf("## Example %d (orgnr %s, language %s)", i, samp$orgnr[i], samp$language[i]),
               "", "**Input:**", "", paste0("> ", gsub("\n", "\n> ", r$input_text)), "",
               "**normalised_text:**", "", paste0("> ", r$parsed$normalised_text %||% "(none)"), "",
               paste0("**keywords:** ", paste(unlist(r$parsed$keywords %||% list()), collapse = ", ")),
               paste0("**input_language:** ", r$parsed$input_language %||% "(none)"), ""), ex)
}
close(ex)

# ---- console summary -------------------------------------------------------
cat("\n===== THROUGHPUT REPORT =====\n")
cat(sprintf("model=%s digest=%s prompt=%s\n", MODEL, substr(model_digest,1,12), prompt$version))
cat(sprintf("seconds/doc: mean=%.2f median=%.2f p90=%.2f\n",
            report$seconds_per_doc$mean, report$seconds_per_doc$median, report$seconds_per_doc$p90))
cat(sprintf("tokens/doc: prompt_mean=%.1f completion_mean=%.1f\n",
            report$tokens_per_doc$prompt_mean, report$tokens_per_doc$completion_mean))
cat(sprintf("failure_rate=%.1f%% invalid_json_rate=%.1f%%\n",
            100*report$failure_rate, 100*report$invalid_json_rate))
cat(sprintf("LLM calls: run1=%d run2=%d (run2 should be 0)\n", n_calls_run1, n_calls_run2))
cat(sprintf("full test: %d rows, %d unique doc texts (%.1f%% unique)\n",
            n_total_full, n_unique_full, 100*n_unique_full/n_total_full))
cat(sprintf("extrapolation @mean: 10k=%.2f h | 110k=%.2f h | unique(%d)=%.2f h\n",
            report$extrapolation_hours$n10k_all_hours, report$extrapolation_hours$n110k_all_hours,
            n_unique_full, report$extrapolation_hours$n_unique_full_hours))
cat("GPU (ollama ps):\n"); cat(ps, "\n")
message("Wrote runs/task01_throughput/ + docs/task01_enrichment_examples.md")
