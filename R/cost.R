# R/cost.R -- per-run cost aggregation (task 02 part B). Compute time, token counts and
# hardware are first-class comparison columns, not footnotes.

suppressMessages({library(jsonlite); library(data.table)})

# stages: list of {stage, seconds}. n_docs: number of UNIQUE documents scored at predict
# time (NOT prediction rows -- a ranked top-k prediction is k rows per document). Throughput
# and calls-per-doc must be per document, so this is the denominator everywhere below.
# llm: optional list with calls / prompt_tokens / completion_tokens. hardware_path: json.
cost_summary <- function(stages, n_docs, llm = NULL, hardware_path = NULL) {
  stage_secs <- setNames(vapply(stages, function(s) s$seconds, numeric(1)),
                         vapply(stages, function(s) s$stage, character(1)))
  predict_s <- unname(stage_secs["predict"]); if (is.na(predict_s)) predict_s <- NA_real_
  hw <- if (!is.null(hardware_path) && file.exists(hardware_path))
          jsonlite::read_json(hardware_path, simplifyVector = TRUE) else NULL
  calls <- if (!is.null(llm)) (llm$calls %||% 0L) else 0L
  list(
    wall_by_stage = as.list(stage_secs),
    total_seconds = sum(stage_secs),
    predict_seconds = predict_s,
    seconds_per_1000_docs = if (!is.na(predict_s) && n_docs > 0)
                              predict_s / n_docs * 1000 else NA_real_,
    n_docs = n_docs,
    llm_calls = calls,
    llm_prompt_tokens = if (!is.null(llm)) (llm$prompt_tokens %||% 0L) else 0L,
    llm_completion_tokens = if (!is.null(llm)) (llm$completion_tokens %||% 0L) else 0L,
    llm_calls_per_doc = if (!is.null(llm) && n_docs > 0) calls / n_docs else 0,
    llm_fingerprints = if (!is.null(llm$fingerprints)) length(unique(stats::na.omit(as.character(llm$fingerprints)))) else NA_integer_,
    hardware = hw
  )
}

# the provider's fingerprints of the answers an LLM run used (stored per call in the cache record / the run's per-call
# table; reviewer, task 12 part C): how many distinct ones, which, and how many answers carry none (older cache
# records, local models) -- reports show the distinct count per run
fingerprint_summary <- function(fp) { fp <- as.character(fp); k <- fp[!is.na(fp) & nzchar(fp) & fp != "NA"]
  list(distinct = length(unique(k)), ids = as.list(sort(unique(k))), answers = length(fp), without = sum(!(fp %in% k))) }

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
