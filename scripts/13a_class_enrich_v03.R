#!/usr/bin/env Rscript
# scripts/13a_class_enrich_v03.R -- class enrichment v0.3 through the provider layer (task 13 part 0).
# One call per unique code, prompt class_enrich_v0.3, temperature 0, cache first; every batch of real calls needs the
# reviewer's approval with this script's estimate first. Three steps:
#   Rscript scripts/13a_class_enrich_v03.R --config config/esco_isco.yml --provider openai --model gpt-4o-mini
#       estimate only (0 calls); writes an example prompt
#   ... --run --max-calls 450      the calls (cache first; refuses when the estimate exceeds --max-calls); writes
#       data/processed/<project>/class_enrich_v0.3.parquet and the run record runs/class_enrich_v03/<project>_<ts>/
#   ... --apply                    after the project config points paths.class_enrich at the v0.3 file: stores the new
#       layer versions (unseen) and writes the 20 inspection examples per layer to docs/
#   --prompt class_enrich_v0.4     the v0.4 prompt (task 13 part 0b: defined, NOT run; a run needs its own permission);
#       writes class_enrich_v0.4.parquet; --apply then expects the config to point at that file
# The Ollama v0.1/v0.2 path (scripts/03_class_enrich.R) is unchanged.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- normalizePath(".", mustWork = TRUE)
suppressWarnings(suppressMessages({ source(file.path(root, "R", "load_engine.R")); load_engine(root) }))
cfg_path <- opt("--config", "config/esco_isco.yml"); cfg <- load_config(path = cfg_path, root = root); validate_project(cfg)
provider <- opt("--provider", "openai"); model <- opt("--model", "gpt-4o-mini"); max_calls <- as.integer(opt("--max-calls", 0L))
# list prices in USD per million tokens as known when written (not read from the API); NA for any other model
LIST_PRICE <- list(`gpt-4o-mini` = list(input = 0.15, output = 0.60))
cfg$llm <- modifyList(cfg$llm, list(provider = provider, model = model, max_tokens = 800L, seed = 1L,
                                    price_per_mtok = LIST_PRICE[[model]] %||% list(input = NA_real_, output = NA_real_)))
if (provider == "openai") cfg$llm[["openai"]] <- modifyList(cfg$llm[["openai"]] %||% list(), list(api_key_env = "OPENAI_API_KEY"))
pc <- llm_resolve(cfg); proj <- project_name(cfg); prompt_id <- opt("--prompt", CLASS_ENRICH_V3)

if ("--apply" %in% args) {
  cfg0 <- load_config(path = cfg_path, root = root)
  if (!grepl(prompt_id, cfg0$paths$class_enrich %||% "", fixed = TRUE)) stop("--apply: paths.class_enrich in ", cfg_path, " does not point at the ", prompt_id, " file", call. = FALSE)
  w <- layers_write_project(cfg0, root)
  ids <- intersect(c("llm_keywords", "llm_typical", "llm_neighbours", "llm_excluded"), names(w))   # v0.3+ gives a neighbour map, not llm_excluded (part 0b)
  md <- c(sprintf("# Task 13 — inspection examples of the %s LLM layers (%s)", proj, prompt_id), "",
    "Twenty examples per layer (`set.seed(1)` sample, as stored in each manifest) and the automated checks. A layer enters a run only after it is marked seen. Generated from the manifests by `scripts/13a_class_enrich_v03.R --apply`; nothing here was edited by hand.", "")
  e <- as.data.table(arrow::read_parquet(proj_path(root, cfg0$paths$class_enrich)))
  for (id in ids) { m <- w[[id]]; ck <- m$inspection$checks; ex <- as.data.table(m$inspection$examples)   # a table in memory, a list of columns when read back
    md <- c(md, sprintf("## `%s` v%s — %s", id, m$version, m$kind), "",
      sprintf("Source: %s, prompt %s, model %s. Codes: %s, empty: %s. Terms per code (min/median/p90/max): %s. Codes or classification name in text: %s / %s. Shared terms across classes: %s. Language: %s (top %s, %.0f%% match).%s",
        m$source$type, m$source$prompt, m$source$model, ck$codes, ck$empty, paste(unlist(ck$terms_per_code), collapse = "/"), ck$codes_in_text, ck$classification_terms_in_text,
        ck$shared_terms, ck$language$status %||% "not measured", ck$language$top %||% "-", 100 * (ck$language$match_share %||% NA),
        if (id == "llm_excluded") " Negative evidence: never positive text." else ""), "",
      "| # | code | before (title) | after (this layer) |", "|---|---|---|---|")
    for (i in seq_len(nrow(ex))) { after <- ex$after[i]
      if (id == "llm_excluded") after <- sprintf("%s  ⟶ codes: %s", after, e$excluded_codes_text[match(ex$code[i], e$code)])
      md <- c(md, sprintf("| %d | %s | %s | %s |", i, ex$code[i], gsub("\\|", "/", ex$before[i]), gsub("\\|", "/", after))) }
    md <- c(md, "") }
  out <- file.path(root, "docs", if (identical(prompt_id, CLASS_ENRICH_V3)) sprintf("task13_part0_%s_layer_examples.md", proj) else sprintf("task13_%s_%s_layer_examples.md", proj, prompt_id)); writeLines(md, out)
  for (id in ids) cat(sprintf("stored: %s v%s (seen = %s)\n", id, w[[id]]$version, isTRUE(w[[id]]$inspection$seen)))
  cat("examples:", out, "\n"); quit(save = "no")
}

pl <- class_enrich_v3_plan(cfg, root, pc, prompt = prompt_id); est <- class_enrich_v3_estimate(pl, pc)
cat(sprintf("%s: %d codes | estimate: %d cached, %d fresh calls, ~%d input + %d output tokens with %s/%s, list price $%.3f | neighbours per code median %s, max %d\n",
            proj, est$codes, est$cached, est$calls, est$tokens_in, est$tokens_out, pc$provider, pc$model, est$cost_usd, est$neighbours_median, est$neighbours_max))
ts <- format(Sys.time(), "%Y%m%d_%H%M%S"); od <- file.path(root, "runs", "class_enrich_v03", sprintf("%s_%s", proj, ts)); dir.create(od, recursive = TRUE)
writeLines(c(pl$system[1], "----", pl$user[1]), file.path(od, "example_prompt.txt"))
jsonlite::write_json(list(estimate = est, prompt = prompt_id, run = "--run" %in% args), file.path(od, "estimate.json"), auto_unbox = TRUE, pretty = TRUE)
if (!"--run" %in% args) { cat("estimate only (0 calls); --run --max-calls <n> to call; example prompt:", file.path(od, "example_prompt.txt"), "\n"); quit(save = "no") }
if (est$calls > max_calls) stop(sprintf("estimate %d calls exceeds --max-calls %d: not started", est$calls, max_calls), call. = FALSE)
if (provider != "ollama" && !isTRUE(llm_key_status(pc)$found)) stop("no API key in the environment", call. = FALSE)

r <- class_enrich_v3_run(cfg, root, pl, max_calls, pc, log_file = file.path(od, "calls.jsonl")); k <- r$cost   # written per call, also if stopped
f <- file.path(root, "data", "processed", proj, paste0(prompt_id, ".parquet")); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
arrow::write_parquet(r$result, f)
k$output <- sub(paste0("^", root, "/"), "", f); k$output_sha256 <- digest::digest(file = f, algo = "sha256")
jsonlite::write_json(k, file.path(od, "cost.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
arrow::write_parquet(r$per_call, file.path(od, "per_call.parquet")); if (nrow(r$invalid)) data.table::fwrite(r$invalid, file.path(od, "invalid.csv"))
if (!is.na(k$aborted)) cat(sprintf("ABORTED after %d call(s): %s; %d codes not called\n", k$calls, k$aborted, k$not_called_aborted))
cat(sprintf("calls %d, cache hits %d, invalid %d, not called (budget) %d | tokens %d + %d (API) | %.1f s | fingerprints: %d distinct over %d answers\n",
            k$calls, k$cache_hits, k$failures, k$not_called_budget, as.integer(k$prompt_tokens), as.integer(k$completion_tokens), k$seconds, k$fingerprints$distinct, k$fingerprints$answers))
cat(sprintf("language (typical descriptions, textcat): %d of %d match %s; detected: %s\n", k$language$match, k$language$checked, cfg$language$code,
            paste(sprintf("%s %d", names(k$language$detected_typical), unlist(k$language$detected_typical)), collapse = ", ")))
cat(sprintf("keywords per code: %s | exclusions per code: %s\n", paste(stats::quantile(r$result$n_keywords, c(0, .5, .9, 1)), collapse = "/"),
            paste(stats::quantile(r$result$n_excluded, c(0, .5, .9, 1)), collapse = "/")))
cat("written:", f, "and", od, "\n")
