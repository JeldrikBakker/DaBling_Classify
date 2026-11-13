# scripts/archive/00d_enrich_v02.R
# Run doc_enrich_v0.2 on the same 100 test documents (seed 1, D-B6), sequentially
# (num_parallel=1 per the concurrency decision), num_ctx=2048. Reports keyword counts
# and seconds/doc, and writes 20 examples (same orgnrs) in the new format.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root); source("R/doc_text.R"); source("R/llm_ollama.R")

OUT <- "runs/task01_throughput/v0.2"; dir.create(OUT, showWarnings = FALSE, recursive = TRUE)
MODEL <- "qwen3:14b"; BASE <- "http://localhost:11434"; NUMCTX <- 2048L
prompt <- load_prompt("prompts/doc_enrich_v0.2.md")
schema <- enrich_schema_v02()
md <- ollama_model_digest(MODEL, BASE)

# same deterministic sample as scripts/00_llm_throughput.R
te <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
        col_select = c("orgnr","company_activity","company_purpose","language","nace_21_code")))
nonempty <- which(!is.na(te$company_activity) & nzchar(trimws(te$company_activity)))
set.seed(1L); idx <- sample(nonempty, 100L)
samp <- te[idx]
samp[, doc_text := mapply(build_document_text, company_activity, company_purpose)]

# warm (excluded from timing)
invisible(ollama_chat_once(prompt$system, render_user(prompt$user, samp$doc_text[1]),
                           schema, MODEL, BASE, 0, 1L, NUMCTX, FALSE, 120))

recs <- vector("list", nrow(samp)); walls <- numeric(nrow(samp))
for (i in seq_len(nrow(samp))) {
  t0 <- proc.time()[["elapsed"]]
  req <- build_chat_request(prompt$system, render_user(prompt$user, samp$doc_text[i]),
                            schema, MODEL, BASE, 0, 1L, NUMCTX, FALSE, 120)
  pr <- parse_chat_resp(req_perform(req), MODEL)
  walls[i] <- proc.time()[["elapsed"]] - t0
  parsed <- parse_json_lenient(pr$content)
  recs[[i]] <- list(row = i, orgnr = samp$orgnr[i], language = samp$language[i],
                    input_text = samp$doc_text[i], content = pr$content, parsed = parsed,
                    metrics = pr$metrics, wall_s = walls[i],
                    n_keywords = length(parsed$keywords %||% list()),
                    n_ancillary = length(parsed$ancillary %||% list()),
                    ok = isTRUE(pr$status == 200L) && !is.null(parsed$main_activity))
  if (i %% 20 == 0) message(sprintf("v0.2 %d/100", i))
}

# persist calls
con <- file(file.path(OUT, "calls.jsonl"), open = "w", encoding = "UTF-8")
for (r in recs) writeLines(toJSON(r, auto_unbox = TRUE, null = "null"), con)
close(con)

kw <- vapply(recs, function(r) r$n_keywords, numeric(1))
anc <- vapply(recs, function(r) r$n_ancillary, numeric(1))
w  <- walls
n_ok <- sum(vapply(recs, function(r) isTRUE(r$ok), logical(1)))
report <- list(prompt_version = prompt$version, model = MODEL, model_digest = md,
               num_ctx = NUMCTX, n = 100L, n_ok = n_ok,
               keywords = list(mean = mean(kw), median = median(kw), min = min(kw), max = max(kw)),
               ancillary = list(mean = mean(anc), median = median(anc)),
               seconds_per_doc = list(mean = mean(w), median = median(w), p90 = as.numeric(quantile(w,.9))))
write_json(report, file.path(OUT, "report.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")

# 20 examples (same orgnrs = first 20 of the sample)
ex <- file("docs/task01_enrichment_examples_v0.2.md", open = "w", encoding = "UTF-8")
writeLines(c("# Task 01 — enrichment examples (doc_enrich_v0.2, qwen3:14b)", "",
             "Same 20 documents (same orgnrs) as the v0.1 set, in the v0.2 format.", ""), ex)
for (i in seq_len(20)) {
  r <- recs[[i]]; p <- r$parsed
  writeLines(c(sprintf("## Example %d (orgnr %s, language %s)", i, r$orgnr, r$language), "",
               "**Input:**", "", paste0("> ", gsub("\n", "\n> ", r$input_text)), "",
               paste0("**main_activity:** ", p$main_activity %||% "(none)"), "",
               "**normalised_text:**", "", paste0("> ", p$normalised_text %||% "(none)"), "",
               paste0("**keywords:** ", paste(unlist(p$keywords %||% list()), collapse = ", ")),
               paste0("**ancillary:** ", if (length(unlist(p$ancillary %||% list()))) paste(unlist(p$ancillary), collapse = ", ") else "(none)"),
               paste0("**input_language:** ", p$input_language %||% "(none)"), ""), ex)
}
close(ex)

cat(sprintf("\nv0.2: n_ok=%d/100\n", n_ok))
cat(sprintf("keywords: mean=%.2f median=%.1f (min=%d max=%d)\n", mean(kw), median(kw), min(kw), max(kw)))
cat(sprintf("ancillary: mean=%.2f median=%.1f\n", mean(anc), median(anc)))
cat(sprintf("seconds/doc: mean=%.2f median=%.2f p90=%.2f\n", mean(w), median(w), as.numeric(quantile(w,.9))))
message("Wrote runs/task01_throughput/v0.2/ + docs/task01_enrichment_examples_v0.2.md")
