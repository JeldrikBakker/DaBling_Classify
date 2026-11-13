# scripts/archive/00c_concurrency.R
# Concurrency probe for task C. Runs the SAME 100 sampled test documents (seed 1,
# D-B6 doc text) against the running Ollama server at a given client concurrency,
# bypassing the cache, and writes the raw model output per row so runs can be
# compared byte-for-byte. The server must be started with a matching
# OLLAMA_NUM_PARALLEL (handled by the PowerShell orchestrator).
#
# Args: --concurrency=N --out=<path.jsonl> [--num_ctx=2048]

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root); source("R/doc_text.R"); source("R/llm_ollama.R")

args <- commandArgs(trailingOnly = TRUE)
getarg <- function(k, d) { v <- grep(paste0("^--", k, "="), args, value = TRUE)
  if (length(v)) sub(paste0("^--", k, "="), "", v[1]) else d }
CONC   <- as.integer(getarg("concurrency", "4"))
OUT    <- getarg("out", "runs/task01_throughput/concurrency/raw.jsonl")
NUMCTX <- as.integer(getarg("num_ctx", "2048"))
dir.create(dirname(OUT), showWarnings = FALSE, recursive = TRUE)

prompt <- load_prompt("prompts/doc_enrich_v0.1.md")

# same deterministic sample as scripts/00_llm_throughput.R
te <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
        col_select = c("orgnr","company_activity","company_purpose","language","nace_21_code")))
nonempty <- which(!is.na(te$company_activity) & nzchar(trimws(te$company_activity)))
set.seed(1L); idx <- sample(nonempty, 100L)
samp <- te[idx]
samp[, doc_text := mapply(build_document_text, company_activity, company_purpose)]

# warm the model (excluded from timing; not written out)
invisible(ollama_chat_once(prompt$system, render_user(prompt$user, samp$doc_text[1]),
                           enrich_schema(), "qwen3:14b", "http://localhost:11434",
                           0, 1L, NUMCTX, FALSE, 120))

batch <- run_chat_batch(samp$doc_text, prompt, concurrency = CONC,
                        num_ctx = NUMCTX, model = "qwen3:14b")

con <- file(OUT, open = "w", encoding = "UTF-8")
for (r in batch$results)
  writeLines(toJSON(list(row = r$row, content = r$content, valid = r$valid_json),
                    auto_unbox = TRUE, null = "null"), con)
close(con)

n_ok <- sum(vapply(batch$results, function(r) isTRUE(r$success), logical(1)))
cat(sprintf("concurrency=%d num_ctx=%d n=100 wall=%.2fs docs_per_sec=%.2f success=%d\n",
            CONC, NUMCTX, batch$wall_s, batch$docs_per_sec, n_ok))
