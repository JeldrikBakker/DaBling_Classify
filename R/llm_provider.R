# R/llm_provider.R -- the provider layer (task 09 part C). One interface for chat, embeddings and the model list over
#   ollama         native /api/chat (needed for think:false and the JSON schema in `format`)  -- local by default
#   openai         api.openai.com (OpenAI-compatible)                                        -- always external
#   openai_compat  any OpenAI-compatible base URL (SSPCloud llm.lab / vLLM)                  -- external unless local
# Rules enforced here (CLAUDE.md, spec_instellingen_llm.md):
#   * a provider that is not a local Ollama is REFUSED unless the project says llm.external_allowed: true (with a reason);
#   * the API key comes from the environment, a yaml *reference* to an environment variable, or the dashboard (session or
#     OS keyring) - never from a project file, and it is never written to a file, a run folder or a log;
#   * everything runs at temperature 0 with a fixed seed and a JSON schema; the per-call record keeps provider, exact model
#     id, the provider's fingerprint (system_fingerprint / digest), tokens and duration;
#   * the cache key of the EXISTING Ollama route is untouched (cache_key() in llm_ollama.R, guarded by test-llm-invariants.R);
#     other providers get a key that includes provider and exact model.
# Source R/llm_ollama.R first. No side effects at source time.

suppressMessages({library(httr2); library(jsonlite); library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

LLM_PROVIDERS <- c("ollama", "openai", "openai_compat")
LLM_DEFAULT_KEY_ENV <- c(openai = "OPENAI_API_KEY", openai_compat = "OPENAI_API_KEY", ollama = NA_character_)
LLM_OPENAI_BASE <- "https://api.openai.com/v1"

# ---- resolving the active LLM settings of a project ---------------------------------------------------------------
llm_resolve <- function(cfg) {
  l <- cfg$llm %||% list(); provider <- l$provider %||% "ollama"
  if (!provider %in% LLM_PROVIDERS) stop("llm.provider must be one of: ", paste(LLM_PROVIDERS, collapse = ", "), call. = FALSE)
  base <- switch(provider,
    ollama = l$base_url %||% l$api_base %||% "http://localhost:11434",
    openai = l[["openai"]][["base_url"]] %||% LLM_OPENAI_BASE,      # [[ ]]: `$` would partially match openai_compat
    openai_compat = l$openai_compat$base_url %||% "")
  key_env <- switch(provider, openai = l$api_key_env %||% l[["openai"]][["api_key_env"]], openai_compat = l$openai_compat$api_key_env, ollama = NULL)
  temperature <- l$temperature %||% 0
  if (!isTRUE(all.equal(as.numeric(temperature), 0))) stop("llm.temperature must be 0 (everything runs at temperature 0)", call. = FALSE)
  list(provider = provider, base_url = sub("/+$", "", base), model = l$model %||% NA_character_,
       embedding_model = l$embedding_model %||% NA_character_, temperature = 0, seed = as.integer(l$seed %||% 1L),
       num_ctx = as.integer(l$num_ctx %||% 2048L), think = isTRUE(l$think), max_tokens = as.integer(l$max_tokens %||% 1024L),
       timeout = as.numeric(l$request_timeout_sec %||% 120), key_env = key_env,
       logprobs = isTRUE(l$logprobs), top_logprobs = as.integer(l$top_logprobs %||% 0L), price_in = l$price_per_mtok$input %||% NA_real_, price_out = l$price_per_mtok$output %||% NA_real_,
       project = project_name(cfg))
}

# the settings screen / later screens: the user's picks (provider, models) overlay the project's yaml, per project
llm_apply_pick <- function(cfg, pick) {
  if (is.null(pick)) return(cfg); own <- cfg$llm
  for (k in c("provider", "model", "embedding_model", "base_url")) if (!is.null(pick[[k]]) && nzchar(pick[[k]])) {
    if (k == "base_url" && identical(pick$provider %||% cfg$llm$provider, "openai_compat")) cfg$llm$openai_compat$base_url <- pick[[k]]
    else cfg$llm[[k]] <- pick[[k]] }
  # the project's price belongs to the project's own model: for another one the cost is unknown (task 17 part D)
  if (!identical(cfg$llm$provider %||% "ollama", own$provider %||% "ollama") || !identical(cfg$llm$model, own$model)) cfg$llm$price_per_mtok <- NULL
  cfg
}
llm_effective_cfg <- function(cfg) llm_apply_pick(cfg, user_setting_get("llm_choice", list())[[project_name(cfg) %||% "-"]])

# What the user saw in an estimate and confirmed (task 17 part D): provider, model and address. A job gets exactly this, never
# the project config's or the Settings choice of the moment it starts; when that provider now has another
# fixed address (llm$openai$base_url was changed after the estimate), it stops before any call.
llm_choice <- function(pcfg) pcfg[c("provider", "model", "base_url")]
llm_confirmed_cfg <- function(cfg, choice) {
  cfg <- llm_apply_pick(cfg, choice); now <- llm_choice(llm_resolve(cfg))
  if (!identical(lapply(now, as.character), lapply(choice[names(now)], as.character)))
    stop(sprintf("LLM: confirmed was %s, the project now gives %s; make the estimate again (0 calls made)", paste(unlist(choice[names(now)]), collapse = " / "), paste(unlist(now), collapse = " / ")), call. = FALSE)
  cfg
}
# the dashboard's key for a job: handed over in its environment only, never in a file
llm_job_env <- function(pcfg) { k <- tryCatch(llm_key(pcfg), error = function(e) NULL)
  if (!is.null(k) && isTRUE(k$found) && !is.null(k$value) && grepl("^dashboard|keyring", k$source)) c(WB_LLM_SESSION_KEY = k$value) else character() }

# ---- the external-provider policy (hard refusal, not a warning) ------------------------------------------------------
llm_is_external <- function(pcfg) identical(pcfg$provider, "openai") || !llm_is_local(pcfg$base_url)

llm_assert_allowed <- function(cfg, pcfg = llm_resolve(cfg)) {
  if (llm_is_external(pcfg) && !proj_external_allowed(cfg))
    stop(llm_refusal(sprintf(paste0("External LLM provider refused: '%s' (%s) is not a local Ollama and this project does not allow it. ",
      "Set llm.external_allowed: true with an llm.external_reason in the project config if the data may leave the machine."),
      pcfg$provider, if (nzchar(pcfg$base_url)) pcfg$base_url else "no base URL")))
  invisible(TRUE)
}
# ---- API key resolution: environment -> yaml reference -> dashboard (session / keyring). Never stored in files ------
.llm_session_keys <- new.env(parent = emptyenv())
LLM_KEYRING_SERVICE <- "classification-workbench"

# only a real OS keyring counts: keyring's fallbacks "env" (process environment) and "file" are not an OS store, so they
# are treated as unavailable and the key stays session-only (honest label "dashboard (this session)")
llm_keyring_available <- function() {
  if (!requireNamespace("keyring", quietly = TRUE)) return(FALSE)
  b <- tryCatch(suppressWarnings(keyring::default_backend()$name), error = function(e) "")
  isTRUE(b %in% c("macos", "wincred", "secret service", "kwallet"))
}
llm_keyring_get <- function(provider) tryCatch(if (llm_keyring_available()) keyring::key_get(LLM_KEYRING_SERVICE, provider) else NULL, error = function(e) NULL)
llm_keyring_set <- function(provider, key) {
  if (!llm_keyring_available()) return(FALSE)
  tryCatch({ keyring::key_set_with_value(LLM_KEYRING_SERVICE, provider, key); TRUE }, error = function(e) FALSE)
}
llm_session_key_set <- function(provider, key, keyring = FALSE) {
  if (!nzchar(key %||% "")) { rm(list = intersect(provider, ls(.llm_session_keys)), envir = .llm_session_keys); return(invisible("cleared")) }
  assign(provider, key, envir = .llm_session_keys)
  if (isTRUE(keyring) && !llm_keyring_set(provider, key)) return(invisible("session_only"))   # no keyring: stays session-only
  invisible(if (isTRUE(keyring)) "keyring" else "session")
}

# the key and where it came from; `value` is for the transport only - llm_key_status() is what the screen shows
llm_key <- function(pcfg) {
  if (identical(pcfg$provider, "ollama")) return(list(found = TRUE, source = "not needed (local Ollama)", value = NULL))
  std <- LLM_DEFAULT_KEY_ENV[[pcfg$provider]]
  for (nm in unique(c(std, pcfg$key_env))) if (!is.na(nm) && nzchar(nm %||% "")) {
    v <- Sys.getenv(nm, ""); if (nzchar(v))
      return(list(found = TRUE, source = if (identical(nm, std)) sprintf("environment variable %s", nm) else sprintf("environment variable %s (named in the project config)", nm), value = v)) }
  v <- .llm_session_keys[[pcfg$provider]]
  if (is.null(v) && nzchar(Sys.getenv("WB_LLM_SESSION_KEY", ""))) v <- Sys.getenv("WB_LLM_SESSION_KEY")   # handed to a background job by the app
  if (!is.null(v)) return(list(found = TRUE, source = "dashboard (this session)", value = v))
  v <- llm_keyring_get(pcfg$provider)
  if (!is.null(v)) return(list(found = TRUE, source = "OS keyring", value = v))
  list(found = FALSE, source = "none", value = NULL)
}
llm_key_status <- function(pcfg) { k <- llm_key(pcfg); list(found = k$found, source = k$source) }   # never the key
.llm_scrub <- function(x, key) if (is.null(key) || !nzchar(key)) x else gsub(key, "[key]", x, fixed = TRUE)

# ---- the per-call record --------------------------------------------------------------------------------------------
llm_record <- function(pcfg, status, content, http_status = status, model_id = NA_character_, fingerprint = NA_character_,
                       prompt_tokens = NA, completion_tokens = NA, duration_s = NA_real_, finish_reason = NA_character_, error = NULL) {
  list(status = status, content = content %||% "",
       metrics = list(http_status = http_status, provider = pcfg$provider, model = pcfg$model, model_id = model_id,
                      fingerprint = fingerprint, prompt_tokens = prompt_tokens, completion_tokens = completion_tokens,
                      duration_s = duration_s, finish_reason = finish_reason, error = error))
}

# ---- chat -----------------------------------------------------------------------------------------------------------
.llm_openai_body <- function(pcfg, system, user, schema = NULL, schema_name = "response") {
  body <- list(model = pcfg$model, messages = list(list(role = "system", content = system), list(role = "user", content = user)),
               temperature = 0, seed = pcfg$seed, max_tokens = pcfg$max_tokens)
  if (isTRUE(pcfg$logprobs)) body$logprobs <- TRUE                # task 13 part C: token log-probabilities (the RAG confidence)
  if (isTRUE(pcfg$logprobs) && isTRUE(pcfg$top_logprobs > 0)) body$top_logprobs <- as.integer(pcfg$top_logprobs)   # C3: the alternatives per position (margin)
  if (!is.null(schema)) body$response_format <- list(type = "json_schema", json_schema = list(name = schema_name, strict = TRUE, schema = schema))
  body
}
.llm_openai_request <- function(pcfg, path, key, body = NULL, method = "POST") {
  req <- request(paste0(pcfg$base_url, path)) |> req_headers(Authorization = paste("Bearer", key %||% ""), .redact = "Authorization") |>
    req_timeout(pcfg$timeout) |> req_error(is_error = function(r) FALSE)
  if (!is.null(body)) req <- req |> req_body_json(body, auto_unbox = TRUE, digits = NA)
  if (identical(method, "GET")) req <- req |> req_method("GET")
  req
}

llm_chat <- function(cfg, system, user, schema = NULL, schema_name = "response", pcfg = llm_resolve(cfg), model_digest = NULL) {
  llm_assert_allowed(cfg, pcfg)                                   # refuses BEFORE any request is built
  if (identical(pcfg$provider, "ollama")) {
    t0 <- Sys.time()
    r <- ollama_chat_once(system, user, schema, pcfg$model, pcfg$base_url, 0, pcfg$seed, pcfg$num_ctx, pcfg$think, pcfg$timeout,
                           external_allowed = TRUE)         # the project policy was checked above
    m <- r$metrics
    return(modifyList(r, list(metrics = c(m, list(provider = "ollama", model_id = m$model %||% pcfg$model, fingerprint = model_digest %||% NA_character_,
      prompt_tokens = m$prompt_eval_count %||% NA, completion_tokens = m$eval_count %||% NA,
      duration_s = (m$total_duration %||% NA) / 1e9, finish_reason = NA_character_, error = NULL)))))
  }
  k <- llm_key(pcfg)
  if (!isTRUE(k$found)) return(llm_record(pcfg, -2L, "", http_status = -2L, error = "no API key found (environment variable, project reference or dashboard)"))
  t0 <- Sys.time()
  resp <- tryCatch(req_perform(.llm_openai_request(pcfg, "/chat/completions", k$value, .llm_openai_body(pcfg, system, user, schema, schema_name))),
                   error = function(e) e)
  dur <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (inherits(resp, "error")) return(llm_record(pcfg, -1L, "", http_status = -1L, duration_s = dur, error = .llm_scrub(conditionMessage(resp), k$value)))
  st <- resp_status(resp); b <- tryCatch(resp_body_json(resp, simplifyVector = FALSE), error = function(e) NULL)
  if (st >= 400 || is.null(b$choices))
    return(llm_record(pcfg, st, "", http_status = st, duration_s = dur, error = .llm_scrub(as.character(b$error$message %||% paste("HTTP", st)), k$value)))
  rec <- llm_record(pcfg, st, as.character(b$choices[[1]]$message$content %||% ""), http_status = st, model_id = as.character(b$model %||% NA),
             fingerprint = as.character(b$system_fingerprint %||% NA), prompt_tokens = b$usage$prompt_tokens %||% NA,
             completion_tokens = b$usage$completion_tokens %||% NA, duration_s = dur, finish_reason = as.character(b$choices[[1]]$finish_reason %||% NA))
  if (isTRUE(pcfg$logprobs)) rec$logprobs <- lapply(b$choices[[1]]$logprobs$content %||% list(), function(t)
    list(token = as.character(t$token), logprob = as.numeric(t$logprob),
         top = lapply(t$top_logprobs %||% list(), function(a) list(token = as.character(a$token), logprob = as.numeric(a$logprob)))))
  rec
}

# ---- embeddings (same interface) ------------------------------------------------------------------------------------
llm_embed <- function(cfg, texts, pcfg = llm_resolve(cfg), model = pcfg$embedding_model) {
  llm_assert_allowed(cfg, pcfg)
  if (is.na(model) || !nzchar(model)) stop("no embedding model chosen", call. = FALSE)
  t0 <- Sys.time()
  if (identical(pcfg$provider, "ollama")) {
    resp <- req_perform(request(paste0(pcfg$base_url, "/api/embed")) |> req_body_json(list(model = model, input = as.list(texts)), auto_unbox = TRUE) |>
                          req_timeout(pcfg$timeout) |> req_error(is_error = function(r) FALSE))
    b <- resp_body_json(resp, simplifyVector = FALSE)
    emb <- do.call(rbind, lapply(b$embeddings, unlist)); tok <- b$prompt_eval_count %||% NA; mid <- b$model %||% model; fp <- NA_character_
  } else {
    k <- llm_key(pcfg); if (!isTRUE(k$found)) stop("no API key found", call. = FALSE)
    p2 <- pcfg; p2$model <- model
    resp <- req_perform(.llm_openai_request(p2, "/embeddings", k$value, list(model = model, input = as.list(texts))))
    b <- resp_body_json(resp, simplifyVector = FALSE)
    if (resp_status(resp) >= 400) stop(.llm_scrub(as.character(b$error$message %||% paste("HTTP", resp_status(resp))), k$value), call. = FALSE)
    emb <- do.call(rbind, lapply(b$data[order(vapply(b$data, function(d) d$index, 0))], function(d) unlist(d$embedding)))
    tok <- b$usage$prompt_tokens %||% NA; mid <- b$model %||% model; fp <- NA_character_
  }
  list(embeddings = emb, metrics = list(provider = pcfg$provider, model = model, model_id = mid, fingerprint = fp, prompt_tokens = tok,
                                        duration_s = as.numeric(difftime(Sys.time(), t0, units = "secs"))))
}

# ---- the model list: fetched live, nothing hard-coded ---------------------------------------------------------------
# kind is a pattern on the id (what the provider's list does not say): "embedding", "chat" or "other"
llm_model_kind <- function(id) {
  if (grepl("embed|bge-|e5-|gte-|minilm|nomic", id, ignore.case = TRUE)) "embedding"
  else if (grepl("whisper|tts|dall-e|image|audio|realtime|moderation|transcribe|sora|search-preview|diarize|live|deep-research|codex", id, ignore.case = TRUE)) "other"
  else "chat"
}
# Listing sends no project data (only the key), so it is not blocked by the external-data policy.
llm_list_models <- function(cfg, pcfg = llm_resolve(cfg)) {
  empty <- data.table(id = character(), owned_by = character(), created = as.Date(character()), kind = character())
  if (identical(pcfg$provider, "ollama")) {
    resp <- req_perform(request(paste0(pcfg$base_url, "/api/tags")) |> req_timeout(pcfg$timeout) |> req_error(is_error = function(r) FALSE))
    if (resp_status(resp) >= 400) stop(sprintf("model list failed (HTTP %d)", resp_status(resp)), call. = FALSE)
    m <- resp_body_json(resp, simplifyVector = FALSE)$models
    if (!length(m)) return(empty)
    d <- data.table(id = vapply(m, function(x) as.character(x$name %||% x$model), ""), owned_by = "local",
                    created = as.Date(vapply(m, function(x) substr(as.character(x$modified_at %||% NA), 1, 10), "")))
  } else {
    k <- llm_key(pcfg); if (!isTRUE(k$found)) stop("no API key found", call. = FALSE)
    resp <- req_perform(.llm_openai_request(pcfg, "/models", k$value, method = "GET"))
    b <- resp_body_json(resp, simplifyVector = FALSE)
    if (resp_status(resp) >= 400) stop(.llm_scrub(as.character(b$error$message %||% paste("HTTP", resp_status(resp))), k$value), call. = FALSE)
    if (!length(b$data)) return(empty)
    d <- data.table(id = vapply(b$data, function(x) as.character(x$id), ""), owned_by = vapply(b$data, function(x) as.character(x$owned_by %||% ""), ""),
                    created = as.Date(as.POSIXct(vapply(b$data, function(x) as.numeric(x$created %||% NA), 0), origin = "1970-01-01", tz = "UTC")))
  }
  d[, kind := vapply(id, llm_model_kind, "")]
  d[txt_order(id)]
}

# ---- test connection: reachability, latency, JSON schema, seed. ONE small chat call (~60 tokens) -------------------------
LLM_TEST_SCHEMA <- list(type = "object", properties = list(ok = list(type = "boolean")), required = list("ok"), additionalProperties = FALSE)
llm_test_connection <- function(cfg, pcfg = llm_resolve(cfg)) {
  out <- list(provider = pcfg$provider, model = pcfg$model, reachable = FALSE, latency_s = NA_real_, json_schema = FALSE, seed = FALSE, message = "")
  t0 <- Sys.time()
  ml <- tryCatch(llm_list_models(cfg, pcfg), error = function(e) e)
  if (inherits(ml, "error")) { out$message <- conditionMessage(ml); return(out) }
  out$reachable <- TRUE; out$n_models <- nrow(ml)
  out$model_listed <- is.na(pcfg$model) || pcfg$model %in% ml$id
  r <- tryCatch(llm_chat(cfg, "Answer with the JSON object only.", "Return {\"ok\": true}.", LLM_TEST_SCHEMA, "connection_test", pcfg), error = function(e) e)
  out$latency_s <- as.numeric(difftime(Sys.time(), t0, units = "secs"))
  if (inherits(r, "error")) { out$message <- conditionMessage(r); return(out) }
  parsed <- parse_json_lenient(r$content)
  out$json_schema <- r$status == 200L && is.list(parsed) && isTRUE(parsed$ok)
  out$seed <- r$status == 200L                      # the seed parameter was sent and accepted (determinism itself needs two calls)
  out$fingerprint <- r$metrics$fingerprint; out$model_id <- r$metrics$model_id
  out$tokens <- sum(unlist(r$metrics[c("prompt_tokens", "completion_tokens")]), na.rm = TRUE)
  if (r$status != 200L) out$message <- r$metrics$error %||% paste("HTTP", r$status)
  out
}

# ---- cache key: provider + model + prompt version + params + input (the existing digest pattern) -----------------------
# Ollama keeps the historic key BYTE FOR BYTE (cache/llm holds 10 529 entries; a rerun must stay free).
llm_cache_key <- function(pcfg, prompt_version, system, user) {
  if (identical(pcfg$provider, "ollama"))
    return(cache_key(prompt_version, pcfg$model, pcfg$temperature, pcfg$seed, pcfg$num_ctx, pcfg$think, system, user))
  digest::digest(paste(c("provider", pcfg$provider, pcfg$model, prompt_version, pcfg$temperature, pcfg$seed, pcfg$max_tokens, system, user,
                         if (isTRUE(pcfg$logprobs)) "logprobs", if (isTRUE(pcfg$top_logprobs > 0)) paste0("top_logprobs=", pcfg$top_logprobs)), collapse = "\x1f"),   # part C: unchanged keys without logprobs
                 algo = "sha1", serialize = FALSE)
}

# Provider-generic twin of enrich_document() with the SAME record shape. Ollama delegates to the existing function.
llm_enrich_document <- function(cfg, text, prompt, cache_dir = "cache/llm", pcfg = llm_resolve(cfg), model_digest = NULL, use_cache = TRUE) {
  llm_assert_allowed(cfg, pcfg)
  if (identical(pcfg$provider, "ollama"))
    return(enrich_document(text, prompt, cache_dir = cache_dir, model = pcfg$model, api_base = pcfg$base_url, temperature = 0, seed = pcfg$seed,
                           num_ctx = pcfg$num_ctx, think = pcfg$think, timeout_s = pcfg$timeout, model_digest = model_digest, use_cache = use_cache,
                           external_allowed = proj_external_allowed(cfg)))
  user_p <- render_user(prompt$user, text); key <- llm_cache_key(pcfg, prompt$version, prompt$system, user_p)
  if (use_cache) { hit <- cache_get(cache_dir, key); if (!is.null(hit)) { hit$from_cache <- TRUE; return(hit) } }
  last <- NULL; parsed <- NULL; attempts <- 0L
  for (attempt in 1:2) { attempts <- attempt
    last <- llm_chat(cfg, prompt$system, user_p, enrich_schema_v02(), "doc_enrich", pcfg)
    parsed <- parse_json_lenient(last$content); if (is_valid_enrichment(parsed)) break }
  valid <- is_valid_enrichment(parsed)
  rec <- list(from_cache = FALSE, success = isTRUE(last$status == 200L) && valid, valid_json = valid, attempts = attempts,
              model_digest = last$metrics$fingerprint %||% NA_character_, metrics = last$metrics,
              parsed = if (valid) parsed else NULL, raw = last$content, input_text = text)
  if (use_cache && rec$success) cache_put(cache_dir, key, rec)
  rec
}

# ---- throughput record: environment-specific (hardware, provider, model), gitignored under runs/ -----------------------
llm_throughput_path <- function(root, pcfg) {
  s <- function(x) gsub("[^A-Za-z0-9._-]+", "-", as.character(x))
  file.path(root, "runs", "throughput", sprintf("%s_%s_%s.json", s(pcfg$project %||% "project"), s(pcfg$provider), s(pcfg$model)))
}
llm_throughput_read <- function(root, pcfg) { f <- llm_throughput_path(root, pcfg); if (file.exists(f)) tryCatch(read_json(f, simplifyVector = TRUE), error = function(e) NULL) else NULL }

# Measure n texts of the project through the chosen model (bypasses the cache: a real measurement). Texts come from the
# TRAIN side, never the locked test set. `chat_fun` is injectable for tests. Cost per 1,000 texts only when prices are configured.
llm_measure_throughput <- function(cfg, root, texts, prompt, n = 100L, chat_fun = llm_chat, progress = NULL) {
  pcfg <- llm_resolve(cfg); llm_assert_allowed(cfg, pcfg)
  texts <- utils::head(texts, n); recs <- vector("list", length(texts))
  for (i in seq_along(texts)) {
    r <- chat_fun(cfg, prompt$system, render_user(prompt$user, texts[i]), enrich_schema_v02(), "doc_enrich", pcfg)
    p <- parse_json_lenient(r$content)
    recs[[i]] <- list(seconds = r$metrics$duration_s, prompt_tokens = r$metrics$prompt_tokens, completion_tokens = r$metrics$completion_tokens,
                      valid = is_valid_enrichment(p), ok = r$status == 200L)
    if (!is.null(progress)) progress((i - 1L) / length(texts), sprintf("%d/%d", i, length(texts)))
  }
  num <- function(f) as.numeric(vapply(recs, function(x) as.numeric(x[[f]] %||% NA), 0))
  pt <- num("prompt_tokens"); ct <- num("completion_tokens"); sec <- num("seconds")
  cost <- if (!is.na(pcfg$price_in) && !is.na(pcfg$price_out)) 1000 * (mean(pt, na.rm = TRUE) * pcfg$price_in + mean(ct, na.rm = TRUE) * pcfg$price_out) / 1e6 else NA_real_
  hw <- tryCatch(read_json(file.path(root, "runs", "hardware.json"), simplifyVector = TRUE), error = function(e) list())
  out <- list(project = pcfg$project, provider = pcfg$provider, model = pcfg$model, n_texts = length(texts), measured = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
              seconds_per_text = mean(sec, na.rm = TRUE), seconds_per_text_median = stats::median(sec, na.rm = TRUE),
              prompt_tokens_per_text = mean(pt, na.rm = TRUE), completion_tokens_per_text = mean(ct, na.rm = TRUE),
              valid_json_share = mean(vapply(recs, function(x) isTRUE(x$valid), TRUE)), failures = sum(!vapply(recs, function(x) isTRUE(x$ok), TRUE)),
              cost_per_1000_texts_usd = cost, cost_note = if (is.na(cost)) "no price configured (llm.price_per_mtok.input/output): tokens only" else "list price from the project config",
              prompt_version = prompt$version, hardware = hw[intersect(names(hw), c("cpu", "ram_gb", "gpu", "os", "date"))], external = llm_is_external(pcfg))
  f <- llm_throughput_path(root, pcfg); dir.create(dirname(f), showWarnings = FALSE, recursive = TRUE)
  write_json(out, f, auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null"); out
}

# ---- the external-data switch of the settings screen: a surgical edit of two yaml lines (comments stay) -----------------
# Sets llm.external_allowed and llm.external_reason in the project config FILE without re-writing the rest of it.
proj_set_external <- function(path, allowed, reason = "") {
  if (isTRUE(allowed) && !nzchar(trimws(reason))) stop("llm.external_reason is required when external data are allowed", call. = FALSE)
  ln <- readLines(path, encoding = "UTF-8", warn = FALSE)
  i <- grep("^llm:[ \t]*(#.*)?$", ln); if (length(i) != 1L) stop("no unique 'llm:' section in ", path, call. = FALSE)
  block_end <- function() { nx <- which(seq_along(ln) > i & grepl("^[^ \t#]", ln)); if (length(nx)) min(nx) - 1L else length(ln) }
  q <- function(x) paste0("\"", gsub("([\\\\\"])", "\\\\\\1", x), "\"")
  set <- function(key, value) {
    e <- block_end(); blk <- if (e > i) (i + 1L):e else integer()
    j <- blk[grepl(paste0("^  ", key, ":"), ln[blk])]
    new <- paste0("  ", key, ": ", value)
    if (length(j)) ln[j[1]] <<- new
    else { last <- if (length(blk)) max(blk[nzchar(trimws(ln[blk])) & !grepl("^[ \t]*#", ln[blk])], i) else i; ln <<- append(ln, new, after = last) }
  }
  set("external_allowed", if (isTRUE(allowed)) "true" else "false")
  if (nzchar(trimws(reason))) set("external_reason", q(trimws(reason)))
  writeLines(ln, path, useBytes = TRUE); invisible(path)
}
