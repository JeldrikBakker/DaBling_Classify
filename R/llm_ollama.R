# R/llm_ollama.R
# Ollama provider targeting the NATIVE /api/chat endpoint (not the OpenAI-compatible
# /v1). This lets us disable thinking (think = FALSE), pass a JSON schema via `format`,
# and set options (temperature, seed, num_ctx) explicitly.
#
# Reuse notes (see docs/DECISIONS.md):
#  - digest-keyed cache + lenient JSON parse : from base R/utils_openai.R
#  - httr2 call shape + `%||%`               : from dabling R/embed-provider.R
#  - normalize_api_base contract             : from dabling tests/testthat/test-llm-client.R
#
# No side effects at source time (functions only).

suppressMessages({
  library(httr2)
  library(jsonlite)
  library(digest)
})

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- URL / config helpers --------------------------------------------------

normalize_api_base <- function(x) {
  if (is.null(x) || !nzchar(trimws(x %||% ""))) stop("api_base is leeg")
  sub("/+$", "", trimws(x))
}

ollama_chat_url <- function(api_base) paste0(normalize_api_base(api_base), "/api/chat")
ollama_tags_url <- function(api_base) paste0(normalize_api_base(api_base), "/api/tags")

# Exact model digest from /api/tags (logged with each call). NA if unreachable.
ollama_model_digest <- function(model, api_base = "http://localhost:11434",
                                timeout_s = 5) {
  out <- tryCatch({
    resp <- request(ollama_tags_url(api_base)) |>
      req_timeout(timeout_s) |>
      req_error(is_error = function(r) FALSE) |>
      req_perform()
    if (resp_status(resp) != 200L) return(NA_character_)
    body <- resp_body_json(resp, simplifyVector = FALSE)
    for (m in body$models %||% list()) {
      if (identical(as.character(m$name), model)) return(as.character(m$digest %||% NA))
    }
    NA_character_
  }, error = function(e) NA_character_)
  out
}

# ---- prompt template -------------------------------------------------------

# Prompt files hold a `## system` and a `## user` section (see prompts/*.md).
load_prompt <- function(path) {
  lines <- readLines(path, warn = FALSE, encoding = "UTF-8")
  h <- grep("^##\\s+", lines)
  stopifnot(length(h) >= 2)
  sec <- function(name) {
    i <- grep(paste0("^##\\s+", name, "\\s*$"), lines)
    stopifnot(length(i) == 1L)
    j <- h[h > i]; end <- if (length(j)) min(j) - 1L else length(lines)
    paste(trimws(paste(lines[(i + 1L):end], collapse = "\n")))
  }
  list(system = sec("system"), user = sec("user"),
       version = tools::file_path_sans_ext(basename(path)))
}

# Substitute the template slots. {text} is the record text; {language} (when present in the template)
# is the project's prompt language name -- so the prompt language comes from config, not hard-wired.
# Committed prompts that already spell out the language contain no {language} slot, so passing it is a
# no-op for them (cache keys unchanged).
render_user <- function(user_tmpl, text, language = NULL) {
  out <- gsub("{text}", text, user_tmpl, fixed = TRUE)
  if (!is.null(language)) out <- gsub("{language}", language, out, fixed = TRUE)
  out
}

# ---- document text ---------------------------------------------------------
# build_document_text() (D-B6) lives in R/doc_text.R; source it alongside this file.

# ---- enrichment JSON schema ------------------------------------------------

enrich_schema <- function() {
  list(
    type = "object",
    properties = list(
      normalised_text = list(type = "string"),
      keywords        = list(type = "array", items = list(type = "string")),
      input_language  = list(type = "string")
    ),
    required = list("normalised_text", "keywords", "input_language"),
    additionalProperties = FALSE
  )
}

# doc_enrich_v0.2 schema: adds main_activity + ancillary; output always Bokmål.
enrich_schema_v02 <- function() {
  list(
    type = "object",
    properties = list(
      main_activity   = list(type = "string"),
      normalised_text = list(type = "string"),
      keywords        = list(type = "array", items = list(type = "string")),
      ancillary       = list(type = "array", items = list(type = "string")),
      input_language  = list(type = "string")
    ),
    required = list("main_activity", "normalised_text", "keywords", "ancillary", "input_language"),
    additionalProperties = FALSE
  )
}

# ---- lenient JSON parse (from base utils_openai.R) -------------------------

parse_json_lenient <- function(txt) {
  if (!is.character(txt) || !nzchar(txt)) return(NULL)
  s <- trimws(gsub("^\\s*```(json)?\\s*|\\s*```\\s*$", "", txt))
  ok <- tryCatch(jsonlite::validate(s), error = function(e) FALSE)
  if (isTRUE(ok)) return(jsonlite::fromJSON(s, simplifyVector = TRUE))
  m <- regexpr("\\{[\\s\\S]*\\}", s, perl = TRUE)
  if (m[1] != -1) {
    sub <- substr(s, m[1], m[1] + attr(m, "match.length") - 1)
    if (isTRUE(tryCatch(jsonlite::validate(sub), error = function(e) FALSE)))
      return(jsonlite::fromJSON(sub, simplifyVector = TRUE))
  }
  NULL
}

# valid enrichment object? (fields present, right shape)
is_valid_enrichment <- function(obj) {
  is.list(obj) &&
    is.character(obj$normalised_text %||% NULL) && nzchar(obj$normalised_text %||% "") &&
    length(obj$keywords %||% NULL) >= 1L &&
    is.character(obj$input_language %||% NULL) && nzchar(obj$input_language %||% "")
}

# ---- content-addressed cache (one JSON file per key under cache/llm/) -------

cache_key <- function(prompt_version, model, temperature, seed, num_ctx, think,
                      system_prompt, user_prompt) {
  digest::digest(paste(prompt_version, model, temperature, seed, num_ctx, think,
                       system_prompt, user_prompt, sep = "\x1f"),
                 algo = "sha1", serialize = FALSE)
}

cache_get <- function(cache_dir, key) {
  p <- file.path(cache_dir, paste0(key, ".json"))
  if (!file.exists(p)) return(NULL)
  tryCatch(jsonlite::read_json(p, simplifyVector = TRUE), error = function(e) NULL)
}

cache_put <- function(cache_dir, key, obj) {
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE)
  p <- file.path(cache_dir, paste0(key, ".json"))
  tmp <- paste0(p, ".tmp")
  jsonlite::write_json(obj, tmp, auto_unbox = TRUE, null = "null", pretty = FALSE)
  file.rename(tmp, p)
  invisible(p)
}

# ---- context-length guard --------------------------------------------------

# Rough token estimate (Norwegian ~3-4 chars/token; we deliberately over-estimate
# with /3 so the guard trips early rather than late). Used only for the guard,
# never for billing.
estimate_tokens <- function(text) as.integer(ceiling(nchar(text %||% "") / 3))

# Error out if prompt + input would not comfortably fit in num_ctx (reserving room
# for the completion). With num_ctx = 2048 and inputs of at most ~341 tokens this
# never triggers; it exists to fail loudly if that assumption is ever violated.
guard_context <- function(system_prompt, user_prompt, num_ctx, reserve = 256L) {
  est <- estimate_tokens(paste(system_prompt, user_prompt))
  if (est + reserve > num_ctx) {
    stop(sprintf(
      "Context guard: estimated prompt+input tokens (%d) + reserve (%d) exceed num_ctx (%d). Raise num_ctx or shorten the input.",
      est, reserve, num_ctx))
  }
  invisible(est)
}

# ---- request construction (shared by single and parallel paths) ------------

build_chat_request <- function(system_prompt, user_prompt, schema,
                               model, api_base, temperature, seed, num_ctx, think,
                               timeout_s) {
  guard_context(system_prompt, user_prompt, num_ctx)
  body <- list(
    model = model,
    messages = list(
      list(role = "system", content = system_prompt),
      list(role = "user",   content = user_prompt)
    ),
    stream = FALSE,
    think  = think,                 # disable Qwen3 reasoning
    format = schema,                # structured output via JSON schema
    options = list(temperature = temperature, seed = seed, num_ctx = num_ctx)
  )
  request(ollama_chat_url(api_base)) |>
    req_body_json(body, auto_unbox = TRUE) |>
    req_timeout(timeout_s) |>
    req_error(is_error = function(r) FALSE)
}

parse_chat_resp <- function(resp, model) {
  status <- resp_status(resp)
  b <- tryCatch(resp_body_json(resp, simplifyVector = FALSE), error = function(e) NULL)
  r <- list(
    status  = status,
    content = if (!is.null(b)) as.character(b$message$content %||% "") else "",
    metrics = list(
      http_status       = status,
      model             = if (!is.null(b)) as.character(b$model %||% model) else model,
      prompt_eval_count = if (!is.null(b)) (b$prompt_eval_count %||% NA) else NA,
      eval_count        = if (!is.null(b)) (b$eval_count %||% NA) else NA,
      total_duration    = if (!is.null(b)) (b$total_duration %||% NA) else NA,
      eval_duration     = if (!is.null(b)) (b$eval_duration %||% NA) else NA
    )
  )
  if (!is.null(b$error)) r$metrics$error <- as.character(b$error)[1]          # e.g. "model 'x' not found"
  r
}

# ---- one raw HTTP call to /api/chat ----------------------------------------

ollama_chat_once <- function(system_prompt, user_prompt, schema,
                             model, api_base, temperature, seed, num_ctx, think,
                             timeout_s, external_allowed = FALSE) {
  llm_guard_transport(api_base, external_allowed)       # defence in depth: a non-local endpoint needs llm.external_allowed
  req <- build_chat_request(system_prompt, user_prompt, schema, model, api_base,
                            temperature, seed, num_ctx, think, timeout_s)
  parse_chat_resp(req_perform(req), model)
}

# ---- parallel batch (for concurrency measurement; bypasses the cache) ------

# Runs a vector of document texts concurrently against the server, up to
# `concurrency` requests in flight (needs the server started with a matching
# OLLAMA_NUM_PARALLEL). Returns raw content + metrics per document and the total
# wall-clock, so callers can compute docs/second and compare outputs byte-for-byte.
run_chat_batch <- function(texts, prompt, concurrency = 4L, cache_dir = NULL,
                           model = "qwen3:14b", api_base = "http://localhost:11434",
                           temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE,
                           timeout_s = 120, external_allowed = FALSE) {
  llm_guard_transport(api_base, external_allowed)
  schema <- enrich_schema()
  reqs <- lapply(texts, function(t)
    build_chat_request(prompt$system, render_user(prompt$user, t), schema,
                       model, api_base, temperature, seed, num_ctx, think, timeout_s))
  t0 <- proc.time()[["elapsed"]]
  resps <- httr2::req_perform_parallel(reqs, max_active = concurrency, on_error = "continue")
  wall <- proc.time()[["elapsed"]] - t0
  out <- lapply(seq_along(resps), function(i) {
    r <- resps[[i]]
    if (inherits(r, "httr2_response")) {
      pr <- parse_chat_resp(r, model)
      parsed <- parse_json_lenient(pr$content)
      list(row = i, input_text = texts[i], content = pr$content, metrics = pr$metrics,
           valid_json = is_valid_enrichment(parsed),
           success = isTRUE(pr$status == 200L) && is_valid_enrichment(parsed))
    } else {
      list(row = i, input_text = texts[i], content = "",
           metrics = list(http_status = -1L, error = conditionMessage(r)),
           valid_json = FALSE, success = FALSE)
    }
  })
  list(results = out, wall_s = wall, concurrency = concurrency,
       docs_per_sec = length(texts) / wall)
}

# ---- enrich one document (cache + retry-once-on-bad-json) -------------------

enrich_document <- function(text, prompt, cache_dir = "cache/llm",
                            model = "qwen3:14b", api_base = "http://localhost:11434",
                            temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE,
                            timeout_s = 120, model_digest = NULL, use_cache = TRUE, external_allowed = FALSE) {
  schema  <- enrich_schema()
  sys_p   <- prompt$system
  user_p  <- render_user(prompt$user, text)
  key <- cache_key(prompt$version, model, temperature, seed, num_ctx, think, sys_p, user_p)

  if (use_cache) {
    hit <- cache_get(cache_dir, key)
    if (!is.null(hit)) {
      hit$from_cache <- TRUE
      return(hit)
    }
  }

  llm_guard_transport(api_base, external_allowed)       # a cache hit never reaches here; a miss on a non-local endpoint needs the flag
  attempts <- 0L; last <- NULL; parsed <- NULL
  for (attempt in 1:2) {                 # initial try + one retry on malformed JSON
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
    if (is_valid_enrichment(parsed)) break
  }

  valid <- is_valid_enrichment(parsed)
  rec <- list(
    from_cache   = FALSE,
    success      = isTRUE(last$status == 200L) && valid,
    valid_json   = valid,
    attempts     = attempts,
    model_digest = model_digest %||% NA_character_,
    metrics      = last$metrics,
    parsed       = if (valid) parsed else NULL,
    raw          = last$content,
    input_text   = text
  )
  if (use_cache && rec$success) cache_put(cache_dir, key, rec)
  rec
}

# ---- external-endpoint guard (task 09 part C) ----------------------------------------------------------------------
# Lives with the Ollama transport so that EVERY route that can reach a non-local endpoint (the provider layer, enrich_document,
# enrich_class_code, the scripts) is covered by the same rule: a non-local endpoint needs llm.external_allowed: true.
llm_is_local <- function(base_url) {
  host <- tryCatch(tolower(httr2::url_parse(base_url)$hostname %||% ""), error = function(e) "")
  host <- gsub("^\\[|\\]$", "", host)
  nzchar(host) && (host %in% c("localhost", "::1") || grepl("^127\\.[0-9]+\\.[0-9]+\\.[0-9]+$", host))
}
llm_refusal <- function(msg) structure(class = c("wb_external_refused", "error", "condition"), list(message = msg, call = NULL))
# a remote api_base needs the project flag (called on a cache miss, right before the request)
llm_guard_transport <- function(api_base, external_allowed = FALSE) {
  if (!llm_is_local(api_base) && !isTRUE(external_allowed))
    stop(llm_refusal(sprintf("External LLM endpoint refused: '%s' is not local and the project does not set llm.external_allowed: true.", api_base)))
  invisible(TRUE)
}

