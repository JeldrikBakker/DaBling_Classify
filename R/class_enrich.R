# R/class_enrich.R -- division-side (class) enrichment for M2a (task 05 part C).
# One LLM call per unique four-digit code (D-B12): input = division title, code title, the
# code's INCLUDES notes, and its EXCLUDES notes passed separately (D-B12(4)). Output = a search
# vocabulary (keywords, typical_descriptions, excluded). Reuses the Ollama transport, the
# content-addressed cache and the lenient JSON parse from R/llm_ollama.R (source it first).
# No side effects at source time. The LLM `excluded` field is stored, never used in class text.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# JSON schema for the structured output (via Ollama `format`).
class_enrich_schema <- function() {
  list(
    type = "object",
    properties = list(
      keywords             = list(type = "array", items = list(type = "string")),
      typical_descriptions = list(type = "array", items = list(type = "string")),
      excluded             = list(type = "array", items = list(type = "string"))
    ),
    required = list("keywords", "typical_descriptions", "excluded"),
    additionalProperties = FALSE
  )
}

# A valid class-enrichment object: >=1 keyword and >=1 typical description, both character;
# `excluded` may be empty but must be a character vector (list()/NULL both accepted as empty).
is_valid_class_enrich <- function(obj) {
  if (!is.list(obj)) return(FALSE)
  kw <- obj$keywords %||% character()
  td <- obj$typical_descriptions %||% character()
  length(kw) >= 1L && all(nzchar(as.character(kw))) &&
    length(td) >= 1L && all(nzchar(as.character(td)))
}

# Fill the multi-field user template.
render_class_user <- function(user_tmpl, fields) {
  out <- user_tmpl
  for (k in names(fields)) out <- gsub(paste0("{", k, "}"), fields[[k]] %||% "", out, fixed = TRUE)
  out
}

# Enrich one code (cache + one retry on malformed JSON). `fields` supplies the template slots
# (division_code, division_title, code, code_title, notes_or_none, excluded_or_none).
enrich_class_code <- function(fields, prompt, cache_dir = "cache/llm",
                              model = "qwen3:14b", api_base = "http://localhost:11434",
                              temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE,
                              timeout_s = 120, model_digest = NULL, use_cache = TRUE, external_allowed = FALSE) {
  schema <- class_enrich_schema()
  sys_p  <- prompt$system
  user_p <- render_class_user(prompt$user, fields)
  key <- cache_key(prompt$version, model, temperature, seed, num_ctx, think, sys_p, user_p)

  if (use_cache) {
    hit <- cache_get(cache_dir, key)
    if (!is.null(hit)) { hit$from_cache <- TRUE; return(hit) }
  }

  llm_guard_transport(api_base, external_allowed)
  attempts <- 0L; last <- NULL; parsed <- NULL
  for (attempt in 1:2) {
    attempts <- attempt
    last <- tryCatch(
      ollama_chat_once(sys_p, user_p, schema, model, api_base,
                       temperature, seed, num_ctx, think, timeout_s, external_allowed),
      error = function(e) list(status = -1L, content = "",
                               metrics = list(http_status = -1L, error = conditionMessage(e),
                                              model = model, prompt_eval_count = NA,
                                              eval_count = NA, total_duration = NA,
                                              eval_duration = NA)))
    parsed <- parse_json_lenient(last$content)
    if (is_valid_class_enrich(parsed)) break
  }

  valid <- is_valid_class_enrich(parsed)
  rec <- list(
    from_cache = FALSE,
    success    = isTRUE(last$status == 200L) && valid,
    valid_json = valid,
    attempts   = attempts,
    model_digest = model_digest %||% NA_character_,
    metrics    = last$metrics,
    keywords             = if (valid) as.character(parsed$keywords) else character(),
    typical_descriptions = if (valid) as.character(parsed$typical_descriptions) else character(),
    excluded             = if (valid) as.character(parsed$excluded %||% character()) else character(),
    raw = last$content
  )
  if (use_cache && rec$success) cache_put(cache_dir, key, rec)
  rec
}
