# R/rag.R -- the RAG building block of a design (task 13 part C): the LLM chooses one class among candidates, with
# retrieved, already coded examples. Prompt prompts/classify_rag_v1.1.md (rendering B, reviewer 2026-11-08).
#
#   candidates : recall first (task 12 finding): the previous step's top k (default 10) plus the classes of the
#                retrieved examples, deduplicated; the full list for projects with <= 20 classes; the lexical class
#                search when RAG is the first step (.rater_candidates(), shared with the LLM rater);
#   examples   : at most 3, retrieved from the TRAIN CORE of the design's context only -- never a dev or test record
#                (part C: the rater's reference index is built from the whole train file, which contains dev; for a dev
#                figure that would put dev labels into the prompt); the containment rule (rag_drop_identical()) applies;
#   answer     : JSON schema, code = one candidate or "none"; confidence = the token probability of the code value
#                (logprobs; never a self-rating; no self-consistency: temperature 0, one call);
#   failures   : "none", invalid answers, HTTP / transport errors, not called (budget, aborted) -- counted by type; in
#                the headline a failure is an error (no prediction), never filled; a labelled "with fallback to the
#                previous step" prediction is returned next to it;
#   cost       : the estimate before any call (3 characters per token + 60 output tokens, the rater's rule); the
#                design's LLM budget is checked before every call (design_llm_guard); the cache cache/llm is read first
#                (a rerun makes 0 calls); per call: model, fingerprint, tokens, seconds, from cache, status.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

RAG_PROMPT <- "classify_rag_v1.1"
RAG_K <- 10L
RAG_EXAMPLES <- 3L
RAG_INCLUDES_CHARS <- 240L
RAG_CONTAMINATION <- "hosted model, public register: the model may have seen the register (contamination caveat)"

# rendering B: the class's own title at the target level (the top level of the hierarchy) + includes; the joined code
# titles only when the project has no top-level title, then cut at 240 characters
rag_descriptions <- function(cfg, layers) {
  d <- copy(synth_class_descriptions(cfg, layers)); key <- proj_default_variant_key(cfg); top <- layers[[paste0("titles_top.", key)]]
  cut <- function(x, n) ifelse(nchar(x) > n, paste0(substr(x, 1, n - 3L), "..."), x)
  if (!is.null(top)) { tt <- unique(top$content[!is.na(text) & nzchar(text), .(class = div, t = text)], by = "class"); m <- tt$t[match(d$class, tt$class)]
    d[, title := ifelse(is.na(m), cut(title, RAG_INCLUDES_CHARS), m)]; attr(d, "title_source") <- "top-level title" }
  else { d[, title := cut(title, RAG_INCLUDES_CHARS)]; attr(d, "title_source") <- "class title, cut at 240" }
  d[]
}

# the reference set of a design context: the TRAIN CORE only (one unit per normalised text, its records' labels)
rag_reference_index <- function(ctx) {
  if (!is.null(ctx$rag_cache) && exists("rix", envir = ctx$rag_cache)) return(get("rix", envir = ctx$rag_cache))
  cfg <- ctx$cfg; core <- ctx$core; k <- .ref_key(cfg, core$text)
  ut <- data.table(unit_id = k, text = core$text)[, .(text = text[1], n = .N), by = unit_id]
  lt <- data.table(unit_id = k, code = core$label)[, .(n = .N), by = .(unit_id, code)]
  ix <- reference_index(cfg, ctx$root, inputs = list(units = ut, labels = lt, roles = "text", hash = digest::digest(list("rag train core", ut$unit_id, lt))))
  ix$set <- "train core of the design context"; ix$doc_ids <- core$doc_id
  if (!is.null(ctx$rag_cache)) assign("rix", ix, envir = ctx$rag_cache)
  ix
}

# the token probability of the code value in a JSON answer {"code": "...", ...}: the product of the probabilities of
# the tokens that overlap the code's characters; NA when the logprobs are missing or do not cover the content
rag_logprob_conf <- function(content, logprobs) {
  if (is.null(logprobs) || !length(logprobs)) return(NA_real_)
  tok <- vapply(logprobs, function(t) as.character(t$token %||% ""), ""); lp <- vapply(logprobs, function(t) as.numeric(t$logprob %||% NA), 0)
  if (!identical(paste(tok, collapse = ""), content)) return(NA_real_)
  m <- regexpr('"code"\\s*:\\s*"([^"]*)"', content, perl = TRUE); if (m < 0) return(NA_real_)
  a <- attr(m, "capture.start")[1]; b <- a + attr(m, "capture.length")[1] - 1L     # the code's characters
  if (b < a) return(NA_real_)
  end <- cumsum(nchar(tok)); start <- end - nchar(tok) + 1L; use <- start <= b & end >= a
  if (!any(use) || anyNA(lp[use])) return(NA_real_)
  exp(sum(lp[use]))
}

# the prompts of the documents, their candidates, cache keys and the estimate (no call)
rag_plan <- function(ctx, docs, topk = NULL, pcfg, cache_dir = .rater_cache_dir()) {
  if (!nrow(docs)) return(data.table(doc_id = character(), system = character(), user = character(), cands = list(), cand_source = character(), n_examples = integer(),
                                     example_texts = list(), ckey = character(), cached = logical(), chars = integer(), est_tokens = integer()))
  cfg <- ctx$cfg; pr <- load_prompt(.prompt_path(RAG_PROMPT)); desc <- rag_descriptions(cfg, cfg$.layers)
  ix <- if (length(desc$class) > RATER_FULL_LIST_MAX && is.null(topk)) class_search_index(cfg, ctx$root) else NULL
  rix <- rag_reference_index(ctx)
  rbindlist(lapply(seq_len(nrow(docs)), function(i) { d <- docs$doc_id[i]
    cd <- .rater_candidates(cfg, ix, rix, desc, docs$text[i], topk = topk[[d]], k_classes = RAG_K, k_examples = RAG_EXAMPLES)
    p <- .rater_render(pr, cfg, desc, cd, docs$text[i]); key <- llm_cache_key(pcfg, pr$version, p$system, p$user); ch <- nchar(p$system) + nchar(p$user)
    data.table(doc_id = d, system = p$system, user = p$user, cands = list(cd$cands), cand_source = cd$source, n_examples = nrow(cd$examples),
               example_texts = list(cd$examples$text), ckey = key, cached = file.exists(file.path(cache_dir, paste0(key, ".json"))),
               chars = ch, est_tokens = ceiling(ch / 3) + 60L) }))
}
rag_estimate <- function(plan, pcfg) {
  if (!nrow(plan)) return(list(prompts = 0L, cached = 0L, calls = 0L, tokens_in = 0, tokens_out = 0, tokens = 0, cost_usd = 0, rule = "no document reaches the LLM"))
  f <- plan[cached == FALSE]; tin <- sum(f$est_tokens - 60L); tout <- 60L * nrow(f)
  list(prompts = nrow(plan), cached = sum(plan$cached), calls = nrow(f), tokens_in = tin, tokens_out = tout, tokens = tin + tout,
       cost_usd = if (!is.na(pcfg$price_in %||% NA)) (tin * pcfg$price_in + tout * pcfg$price_out) / 1e6 else NA_real_, rule = "3 characters per token + 60 output tokens per answer")
}

# the calls (cache first); returns one row per document with the outcome and a per-call log
rag_run <- function(ctx, plan, pcfg, chat = NULL, guard = NULL, cache_dir = .rater_cache_dir()) {
  cfg <- ctx$cfg; if (is.null(chat)) { llm_assert_allowed(cfg, pcfg); chat <- function(s, u, sc) llm_chat(cfg, s, u, sc, "classification", pcfg) }
  if (!nrow(plan)) { e <- data.table(doc_id = character(), code = character(), conf = numeric(), outcome = character(), from_cache = logical(), model_id = character(),
                                      fingerprint = character(), prompt_tokens = numeric(), completion_tokens = numeric(), duration_s = numeric(), status = character(), reason = character())
                     attr(e, "aborted") <- NA_character_; return(e) }
  out <- vector("list", nrow(plan)); aborted <- NA_character_
  for (i in seq_len(nrow(plan))) { p <- plan[i]; cands <- p$cands[[1]]; rec <- cache_get(cache_dir, p$ckey); fresh <- is.null(rec)
    if (fresh) {
      if (!is.na(aborted)) { out[[i]] <- data.table(doc_id = p$doc_id, code = NA_character_, conf = NA_real_, outcome = "not called (aborted)", from_cache = FALSE); next }
      ok_budget <- tryCatch({ if (!is.null(guard)) guard$add(1, p$est_tokens); TRUE }, error = function(e) FALSE)
      if (!ok_budget) { out[[i]] <- data.table(doc_id = p$doc_id, code = NA_character_, conf = NA_real_, outcome = "not called (budget)", from_cache = FALSE); next }
      r <- chat(p$system, p$user, .rater_schema(cands))
      parsed <- tryCatch(jsonlite::fromJSON(r$content %||% ""), error = function(e) NULL)
      valid <- isTRUE(r$status == 200L) && !is.null(parsed$code) && length(parsed$code) == 1L && parsed$code %in% c(cands, "none")
      rec <- list(status = r$status, valid = valid, code = if (valid) parsed$code else NA, reason = as.character(parsed$reason %||% ""),
                  conf = if (valid) rag_logprob_conf(r$content, r$logprobs) else NA_real_, raw = substr(r$content %||% "", 1, 500), error = r$metrics$error %||% NA,
                  model_id = r$metrics$model_id %||% pcfg$model, fingerprint = as.character(r$metrics$fingerprint %||% NA),
                  prompt_tokens = r$metrics$prompt_tokens %||% NA, completion_tokens = r$metrics$completion_tokens %||% NA, duration_s = as.numeric(r$metrics$duration_s %||% 0),
                  prompt = RAG_PROMPT)
      if (isTRUE(r$status == 200L)) cache_put(cache_dir, p$ckey, rec)              # every answer of the model, valid or not: a rerun is free
      else aborted <- sprintf("HTTP %s: %s", r$status, substr(as.character(r$metrics$error %||% ""), 1, 200))   # fail fast: the same error would repeat
    }
    outcome <- if (!isTRUE(rec$status == 200L)) "http error" else if (!isTRUE(rec$valid)) "invalid" else if (identical(rec$code, "none")) "none" else "coded"
    out[[i]] <- data.table(doc_id = p$doc_id, code = if (identical(outcome, "coded")) as.character(rec$code) else NA_character_, conf = as.numeric(rec$conf %||% NA),
                           outcome = outcome, from_cache = !fresh, model_id = as.character(rec$model_id %||% NA), fingerprint = as.character(rec$fingerprint %||% NA),
                           prompt_tokens = as.numeric(rec$prompt_tokens %||% NA), completion_tokens = as.numeric(rec$completion_tokens %||% NA),
                           duration_s = as.numeric(rec$duration_s %||% 0), status = as.character(rec$status %||% NA), reason = substr(as.character(rec$reason %||% ""), 1, 200)) }
  res <- rbindlist(out, fill = TRUE); attr(res, "aborted") <- aborted; res
}
rag_cost <- function(res, pcfg, est) {
  fr <- res[from_cache == FALSE & !grepl("^not called", outcome)]
  tin <- sum(fr$prompt_tokens, na.rm = TRUE); tout <- sum(fr$completion_tokens, na.rm = TRUE)
  list(provider = pcfg$provider, model = pcfg$model, prompt = RAG_PROMPT, documents = nrow(res), calls = nrow(fr), cache_hits = sum(res$from_cache),
       prompt_tokens = tin, completion_tokens = tout, cost_usd = if (!is.na(pcfg$price_in %||% NA)) (tin * pcfg$price_in + tout * pcfg$price_out) / 1e6 else NA_real_,
       seconds = round(sum(fr$duration_s, na.rm = TRUE), 1), outcomes = as.list(table(res$outcome)), conf_missing = sum(res$outcome == "coded" & is.na(res$conf)),
       fingerprints = fingerprint_summary(res$fingerprint), fingerprints_fresh = fingerprint_summary(fr$fingerprint), aborted = attr(res, "aborted"),
       estimate = est, contamination = RAG_CONTAMINATION)
}
