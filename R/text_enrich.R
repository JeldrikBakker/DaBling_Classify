# R/text_enrich.R -- text-data enrichment helpers (task 06). Cached doc_enrich_v0.3 call
# (v02 schema) reusing the Ollama transport + content-addressed cache from R/llm_ollama.R
# (source it first). No side effects at source time. The `ancillary` field is carried through
# but NEVER enters a document text (task 06 acceptance criterion).

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# valid v0.2/v0.3 enrichment: parsed object carries all five fields (structured output enforces
# them; emptiness of keywords/main_activity is a content check, not invalidity).
is_valid_v02 <- function(p) is.list(p) &&
  all(c("main_activity", "normalised_text", "keywords", "ancillary", "input_language") %in% names(p))

# Enrich one document text (cache + one retry on malformed JSON). Returns a record with the
# parsed fields, metrics and cache flag.
enrich_doc_v03 <- function(text, prompt, schema, cache_dir = "cache/llm",
                           model = "qwen3:14b", api_base = "http://localhost:11434",
                           temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE,
                           timeout_s = 120, use_cache = TRUE, external_allowed = FALSE) {
  sys_p <- prompt$system; user_p <- render_user(prompt$user, text)
  key <- cache_key(prompt$version, model, temperature, seed, num_ctx, think, sys_p, user_p)
  if (use_cache) {
    hit <- cache_get(cache_dir, key); if (!is.null(hit)) { hit$from_cache <- TRUE; return(hit) }
  }
  llm_guard_transport(api_base, external_allowed)       # a cache hit returned above; a miss on a non-local endpoint needs the flag
  parsed <- NULL; last <- NULL
  for (attempt in 1:2) {
    last <- tryCatch(ollama_chat_once(sys_p, user_p, schema, model, api_base,
                                      temperature, seed, num_ctx, think, timeout_s, external_allowed),
                     error = function(e) list(status = -1L, content = "",
                       metrics = list(http_status = -1L, prompt_eval_count = NA, eval_count = NA)))
    parsed <- parse_json_lenient(last$content); if (is_valid_v02(parsed)) break
  }
  valid <- is_valid_v02(parsed)
  rec <- list(from_cache = FALSE, success = isTRUE(last$status == 200L) && valid, valid_json = valid,
              parsed = if (valid) parsed else NULL, metrics = last$metrics, raw = last$content)
  if (use_cache && valid) cache_put(cache_dir, key, rec)
  rec
}

# Enriched document-text variants (task 06 point 7), applied to the subsample records.
#   T_kw   = main_activity + keywords
#   T_norm = normalised_text
#   T_all  = main_activity + keywords + normalised_text
# `ancillary` is NEVER included in any variant (acceptance criterion). Records that failed
# enrichment (valid_json FALSE) or produce empty text fall back to the raw D-B6 text.
# enr: data.table with orgnr, main_activity, keywords_text, normalised_text, valid_json.
# raw_fallback: data.table(orgnr, text) of the raw D-B6 text for the same records.
enriched_doc_text <- function(enr, variant = c("kw", "norm", "all"), raw_fallback) {
  variant <- match.arg(variant)
  e <- as.data.table(enr)
  jn <- function(...) {
    p <- unlist(list(...)); p <- p[!is.na(p)]; p <- trimws(p); p <- p[nzchar(p)]
    paste(p, collapse = ". ")
  }
  txt <- switch(variant,
    kw   = mapply(jn, e$main_activity, e$keywords_text, USE.NAMES = FALSE),
    norm = vapply(e$normalised_text, function(x) if (is.na(x)) "" else trimws(x), character(1)),
    all  = mapply(jn, e$main_activity, e$keywords_text, e$normalised_text, USE.NAMES = FALSE))
  out <- data.table(orgnr = e$orgnr, text = as.character(txt), valid = e$valid_json)
  out <- merge(out, as.data.table(raw_fallback)[, .(orgnr, raw = text)], by = "orgnr", all.x = TRUE)
  bad <- !(out$valid %in% TRUE) | is.na(out$text) | !nzchar(trimws(out$text))
  out[bad, text := raw]
  out[, .(orgnr, text)]
}

# Flatten a parsed enrichment record into a one-row data.frame of storable columns
# (keywords/ancillary joined; never used together in a text). `NA`/empty safe.
enrich_record_row <- function(rec) {
  p <- rec$parsed %||% list()
  jn <- function(x, sep) paste(unlist(x %||% list()), collapse = sep)
  data.frame(
    main_activity   = as.character(p$main_activity %||% NA_character_)[1],
    normalised_text = as.character(p$normalised_text %||% NA_character_)[1],
    keywords_text   = jn(p$keywords, "; "),
    ancillary_text  = jn(p$ancillary, "; "),
    input_language  = as.character(p$input_language %||% NA_character_)[1],
    n_keywords      = length(unlist(p$keywords %||% list())),
    valid_json      = isTRUE(rec$valid_json),
    from_cache      = isTRUE(rec$from_cache),
    stringsAsFactors = FALSE)
}
