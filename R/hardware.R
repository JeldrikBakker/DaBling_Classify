# R/hardware.R -- hardware/software fingerprint helpers. The Ollama model block (quantisation,
# parameter count, manifest digest) is captured via `ollama show` + /api/tags so every run records
# exactly which model produced any LLM output. Source R/llm_ollama.R first (ollama_model_digest).
# No side effects at source time.

suppressMessages({library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# Parse a value out of `ollama show <model>` (indented "key   value" lines). Robust to Ollama
# being down (returns NA fields).
ollama_model_info <- function(model = "qwen3:14b", api_base = "http://localhost:11434") {
  show <- tryCatch(system2("ollama", c("show", model), stdout = TRUE, stderr = FALSE),
                   error = function(e) character())
  g <- function(key) {
    ln <- grep(paste0("^\\s*", key, "\\b"), show, ignore.case = TRUE, value = TRUE)
    ln <- ln[grepl("\\S\\s{2,}\\S", ln)]              # only "key  <value>" lines, not headers
    if (!length(ln)) return(NA_character_)
    trimws(sub(paste0("^\\s*", key, "\\s+"), "", ln[1], ignore.case = TRUE))
  }
  digest <- tryCatch(ollama_model_digest(model, api_base), error = function(e) NA_character_)
  list(model = model, architecture = g("architecture"), parameters = g("parameters"),
       quantization = g("quantization"), context_length = g("context length"),
       manifest_digest = digest %||% NA_character_)
}

# Refresh the `ollama_model` block in runs/hardware.json (preserving the rest); write it back.
# Called at the start of every harness run so the model fingerprint is always current.
ensure_hardware_fingerprint <- function(path, model = "qwen3:14b",
                                        api_base = "http://localhost:11434", provider = "ollama") {
  hw <- if (file.exists(path)) tryCatch(read_json(path, simplifyVector = TRUE),
                                        error = function(e) list()) else list()
  # the Ollama quantisation/digest block only for a local Ollama as before; other providers report their fingerprint per call
  if (identical(provider, "ollama")) hw$ollama_model <- ollama_model_info(model, api_base)
  host <- tryCatch(httr2::url_parse(api_base)$hostname %||% "", error = function(e) "")
  hw$llm_provider <- list(provider = provider, model = model, endpoint_host = host,
                          external = identical(provider, "openai") || !llm_is_local(api_base),
                          note = if (identical(provider, "ollama")) "model digest: see ollama_model" else "hosted/remote model: exact repetition is not guaranteed; the cache is the only guarantee; per-call fingerprints are in the call records")
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  tmp <- paste0(path, ".tmp")
  write_json(hw, tmp, auto_unbox = TRUE, pretty = TRUE, null = "null")
  file.rename(tmp, path)
  invisible(hw)
}
