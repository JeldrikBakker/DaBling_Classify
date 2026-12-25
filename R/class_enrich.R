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

# ==== v0.3: provider-generic class enrichment (task 13 part 0) =========================================================
# One call per unique code through the provider layer (llm_chat: Ollama /api/chat or the OpenAI path, the project's
# external policy enforced there), prompt class_enrich_v0.3, temperature 0, the provider-generic cache key
# (llm_cache_key: provider + model + prompt version + params + rendered prompt). Cache first; a rerun makes 0 calls.
# Fail fast on the first HTTP / transport error (the same error would repeat). An answer that misses a field, has no
# exclusion or names a code outside the neighbour list is INVALID: counted, listed, its code gets empty texts -- never
# filled. The output language is checked per code (textcat, the health check's map; counted, never corrected). Every
# call's provider fingerprint is kept (per-call table + fingerprint_summary in the cost record).
# The Ollama v0.1/v0.2 path above (enrich_class_code, scripts/03_class_enrich.R) is unchanged: its cache keys stay.
CLASS_ENRICH_V3 <- "class_enrich_v0.3"
CLASS_ENRICH_V3_NEIGHBOURS <- list(min_siblings = 3L, max = 30L)
CLASS_ENRICH_V3_DECLARES <- list(files = c("class_enrich.R", "llm_provider.R", "llm_ollama.R", "cost.R", "class_text.R", "klass_notes.R", "health.R"),
                                 packages = c("data.table", "jsonlite", "httr2", "digest", "textcat"))

# v0.4 (task 13 part 0b, DEFINED, NOT RUN): keywords without any number ("stop when you run out"); `excluded` = the
# neighbouring codes only (the neighbour map; the v0.3 texts were the neighbours' titles), zero or more
CLASS_ENRICH_V4 <- "class_enrich_v0.4"
.ce_codes_only <- function(prompt) !identical(prompt, CLASS_ENRICH_V3)
class_enrich_v3_schema <- function(neighbours, prompt = CLASS_ENRICH_V3) list(type = "object",
  properties = list(keywords = list(type = "array", items = list(type = "string")),
                    typical_descriptions = list(type = "array", items = list(type = "string")),
                    excluded = if (.ce_codes_only(prompt)) list(type = "array", items = list(type = "string", enum = as.list(neighbours)))
                               else list(type = "array", items = list(type = "object",
                      properties = list(text = list(type = "string"), code = list(type = "string", enum = as.list(neighbours))),
                      required = list("text", "code"), additionalProperties = FALSE))),
  required = list("keywords", "typical_descriptions", "excluded"), additionalProperties = FALSE)

# the codes to enrich (codes that occur in train, as script 03), with title, class, notes when the project has them
class_enrich_v3_inputs <- function(cfg, root, ct = NULL) {
  ct <- ct %||% build_class_text(cfg, train_path = proj_path(root, cfg$paths$train), out_path = tempfile(fileext = ".parquet"))
  key <- proj_default_variant_key(cfg); tcol <- paste0("text_", key)
  uc <- unique(as.data.table(ct$class_codes)[, .(code, div, code_title = get(tcol))], by = "code")
  kn <- cfg$paths$klass_notes %||% ""
  if (nzchar(kn) && file.exists(proj_path(root, kn))) {
    cn <- build_class_codes_notes(ct$class_codes, proj_path(root, kn), key)[, .SD[1], by = code]
    uc <- merge(uc, cn[, .(code, notes_incl, notes_excl)], by = "code", all.x = TRUE)
  } else uc[, `:=`(notes_incl = "", notes_excl = "")]
  uc[is.na(notes_incl), notes_incl := ""][is.na(notes_excl), notes_excl := ""]
  uc[!proj_non_class(cfg, code) & !proj_non_class(cfg, div)][txt_order(code)][]
}

# neighbours of a code: the other codes of its class; when the class has fewer than min_siblings other codes, the other
# codes that share the class code without its last character (the parent prefix: a generic rule for prefix-coded
# hierarchies, no dataset knowledge). At most `max`, in code order.
class_enrich_v3_neighbours <- function(uc, opts = CLASS_ENRICH_V3_NEIGHBOURS) {
  lapply(seq_len(nrow(uc)), function(i) { c0 <- uc$code[i]; d0 <- uc$div[i]
    nb <- uc[div == d0 & code != c0]
    if (nrow(nb) < opts$min_siblings && nchar(d0) > 1L) nb <- uc[startsWith(div, substr(d0, 1L, nchar(d0) - 1L)) & code != c0]
    utils::head(nb[txt_order(code)], as.integer(opts$max))[, .(code, code_title)] })
}

.cap_words <- function(s, n) { s <- s %||% ""; if (nchar(s) <= n) s else sub("\\s+\\S*$", "", substr(s, 1, n)) }

# the rendered prompts, cache keys and cache state (0 calls)
class_enrich_v3_plan <- function(cfg, root, pcfg = llm_resolve(cfg), uc = class_enrich_v3_inputs(cfg, root), cache_dir = file.path(root, "cache/llm"), prompt = CLASS_ENRICH_V3) {
  stopifnot(prompt %in% c(CLASS_ENRICH_V3, CLASS_ENRICH_V4))
  pr <- load_prompt(file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "prompts", paste0(prompt, ".md"))); nb <- class_enrich_v3_neighbours(uc)
  g <- list(classification_name = proj_classification_name(cfg), domain = proj_classification_domain(cfg), language = proj_prompt_language(cfg))
  sys <- render_class_user(pr$system, g)
  rows <- lapply(seq_len(nrow(uc)), function(i) { r <- uc[i]; n <- nb[[i]]
    u <- render_class_user(pr$user, c(g, list(code = r$code, code_title = r$code_title, division_code = r$div,
      notes_or_none = if (nzchar(r$notes_incl)) .cap_words(r$notes_incl, 1500L) else "None",
      excluded_or_none = if (nzchar(r$notes_excl)) .cap_words(r$notes_excl, 800L) else "None",
      neighbours = paste(sprintf("- %s: %s", n$code, n$code_title), collapse = "\n"))))
    k <- llm_cache_key(pcfg, pr$version, sys, u)
    data.table(code = r$code, div = r$div, code_title = r$code_title, user = u, ckey = k, neighbours = list(n$code),
               cached = file.exists(file.path(cache_dir, paste0(k, ".json")))) })
  out <- rbindlist(rows); out[, system := sys][]; setattr(out, "prompt", pr$version); setattr(out, "prompt_id", prompt); out
}

# estimate before any call: fresh calls, input tokens from the rendered prompts (~4 characters per token for English;
# the Norwegian embeddings showed this rule underestimates other languages) and ~250 output tokens per answer
class_enrich_v3_estimate <- function(plan, pcfg, out_tokens = 250L, chars_per_token = 4) {
  f <- plan[cached == FALSE]
  tin <- sum(ceiling((nchar(f$system) + nchar(f$user)) / chars_per_token)); tout <- nrow(f) * as.integer(out_tokens)
  list(codes = nrow(plan), cached = sum(plan$cached), calls = nrow(f), tokens_in = tin, tokens_out = tout, provider = pcfg$provider, model = pcfg$model,
       cost_usd = if (is.na(pcfg$price_in)) NA_real_ else (tin * pcfg$price_in + tout * pcfg$price_out) / 1e6,
       neighbours_median = stats::median(lengths(plan$neighbours)), neighbours_max = max(lengths(plan$neighbours)))
}

# the exclusions as a table, from a fresh answer (list of objects) or a cached one (read back as a data.frame)
.ce_excl <- function(ex) {
  if (is.null(ex) || !length(ex)) return(data.table(text = character(), code = character()))
  if (is.data.frame(ex)) return(data.table(text = as.character(ex$text %||% NA), code = as.character(ex$code %||% NA)))
  if (is.character(ex) || (is.list(ex) && all(vapply(ex, is.character, TRUE)))) return(data.table(text = "", code = as.character(unlist(ex))))   # v0.4: codes only
  data.table(text = vapply(ex, function(e) as.character(e$text %||% NA), ""), code = vapply(ex, function(e) as.character(e$code %||% NA), ""))
}
.class_enrich_v3_valid <- function(p, nb, prompt = CLASS_ENRICH_V3) {
  if (!is.list(p)) return("not a JSON object")
  kw <- as.character(unlist(p$keywords)); td <- as.character(unlist(p$typical_descriptions)); ex <- p$excluded
  if (!length(kw) || !all(nzchar(trimws(kw)))) return("no keywords")
  if (!length(td) || !all(nzchar(trimws(td)))) return("no typical descriptions")
  e <- .ce_excl(ex)
  if (.ce_codes_only(prompt)) { if (any(is.na(e$code) | !e$code %in% nb)) return("an exclusion names a code outside the neighbour list"); return(NA_character_) }   # v0.4: zero or more codes
  if (!nrow(e)) return("no exclusion")
  if (any(is.na(e$code) | !e$code %in% nb)) return("an exclusion names a code outside the neighbour list")
  if (any(is.na(e$text) | !nzchar(trimws(e$text)))) return("an exclusion without text")
  NA_character_
}

# per code: the detected language of its typical descriptions (sentences) and of its keywords (textcat; the health map)
class_enrich_v3_language <- function(cfg, res) {
  want <- HEALTH_TEXTCAT[[cfg$language$code %||% ""]]
  if (!requireNamespace("textcat", quietly = TRUE) || !length(want)) return(res[, `:=`(lang_typical = NA_character_, lang_keywords = NA_character_, lang_ok = NA)][])
  det <- function(x) { o <- rep(NA_character_, length(x)); k <- nzchar(x); if (any(k)) o[k] <- as.character(textcat::textcat(x[k])); o }
  res[, lang_typical := det(gsub(" | ", " ", typical_descriptions_text, fixed = TRUE))][, lang_keywords := det(gsub(";", ",", keywords_text, fixed = TRUE))]
  res[, lang_ok := fifelse(is.na(lang_typical), NA, lang_typical %in% want)][]
}

# log_file: every fresh call is appended to it AT ONCE (jsonl: code, status, validity, fingerprint, tokens), so a run
# that is stopped half-way still leaves the record of the calls it made (task 13 part 0: the first ESCO session did not)
# answered: codes with an invalid answer earlier in the SAME run (a resumed job): counted again, not asked again
# progress(i, n, calls): called after every code
class_enrich_v3_run <- function(cfg, root, plan, max_calls, pcfg = llm_resolve(cfg), chat = NULL, cache_dir = file.path(root, "cache/llm"), log_file = NULL,
                                answered = NULL, progress = function(i, n, calls) invisible()) {
  llm_assert_allowed(cfg, pcfg); pid <- attr(plan, "prompt_id") %||% CLASS_ENRICH_V3
  # no server, a time-out or a prompt that does not fit: a failed call like any other (the run stops and is recorded)
  chat <- chat %||% function(s, u, sc) tryCatch(llm_chat(cfg, s, u, sc, "class_enrichment", pcfg), wb_external_refused = function(e) stop(e),
                                                error = function(e) llm_record(pcfg, -1L, "", http_status = -1L, error = conditionMessage(e)))
  calls <- 0L; hits <- 0L; tin <- 0; tout <- 0; secs <- 0; aborted <- NA_character_; out <- list(); clog <- list(); bad <- list()
  for (i in seq_len(nrow(plan))) { progress(i - 1L, nrow(plan), calls); p <- plan[i]; nb <- p$neighbours[[1]]; rec <- cache_get(cache_dir, p$ckey); fresh <- is.null(rec)
    if (fresh && p$code %in% answered$code) { why <- answered$invalid[match(p$code, answered$code)]
      bad[[length(bad) + 1L]] <- data.table(code = p$code, invalid = why, raw = ""); out[[i]] <- data.table(code = p$code, status = "invalid"); next }
    if (fresh) {
      if (calls >= max_calls || !is.na(aborted)) { out[[i]] <- data.table(code = p$code, status = if (is.na(aborted)) "not_called_budget" else "not_called_aborted"); next }
      r <- chat(p$system, p$user, class_enrich_v3_schema(nb, pid)); calls <- calls + 1L
      tin <- tin + sum(c(r$metrics$prompt_tokens), na.rm = TRUE); tout <- tout + sum(c(r$metrics$completion_tokens), na.rm = TRUE)
      secs <- secs + as.numeric(r$metrics$duration_s %||% 0)
      parsed <- tryCatch(jsonlite::fromJSON(r$content %||% "", simplifyVector = FALSE), error = function(e) NULL)
      why <- if (!isTRUE(r$status == 200L)) sprintf("HTTP %s", r$status) else if (identical(r$metrics$finish_reason, "length")) "truncated (max_tokens)" else .class_enrich_v3_valid(parsed, nb, pid)
      rec <- list(code = p$code, ok = is.na(why), invalid = why, parsed = if (is.na(why)) parsed else NULL, raw = substr(r$content %||% "", 1, 2000),
                  status = r$status, error = r$metrics$error %||% NA, model_id = r$metrics$model_id %||% pcfg$model, fingerprint = as.character(r$metrics$fingerprint %||% NA),
                  prompt_tokens = r$metrics$prompt_tokens %||% NA, completion_tokens = r$metrics$completion_tokens %||% NA, finish_reason = r$metrics$finish_reason %||% NA)
      if (isTRUE(rec$ok)) cache_put(cache_dir, p$ckey, rec)
      if (!is.null(log_file)) cat(jsonlite::toJSON(list(at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), code = p$code, status = rec$status, ok = rec$ok, invalid = rec$invalid,
        fingerprint = rec$fingerprint, model_id = rec$model_id, prompt_tokens = rec$prompt_tokens, completion_tokens = rec$completion_tokens), auto_unbox = TRUE, na = "null"), "\n", file = log_file, append = TRUE, sep = "")
      if (!isTRUE(r$status == 200L)) aborted <- sprintf("HTTP %s: %s", r$status, substr(as.character(r$metrics$error %||% ""), 1, 200))
    } else hits <- hits + 1L
    clog[[length(clog) + 1L]] <- data.table(code = p$code, from_cache = !fresh, fingerprint = as.character(rec$fingerprint %||% NA), model_id = as.character(rec$model_id %||% NA),
                                            status = as.character(rec$status %||% NA), prompt_tokens = as.numeric(rec$prompt_tokens %||% NA), completion_tokens = as.numeric(rec$completion_tokens %||% NA))
    if (!isTRUE(rec$ok)) { bad[[length(bad) + 1L]] <- data.table(code = p$code, invalid = as.character(rec$invalid %||% NA), raw = as.character(rec$raw %||% ""))
      out[[i]] <- data.table(code = p$code, status = "invalid"); next }
    q <- rec$parsed; ex <- .ce_excl(q$excluded)
    out[[i]] <- data.table(code = p$code, status = "ok", keywords_text = paste(trimws(unlist(q$keywords)), collapse = "; "),
      typical_descriptions_text = paste(trimws(unlist(q$typical_descriptions)), collapse = " | "),
      excluded_text = paste(trimws(ex$text), collapse = "; "), excluded_codes_text = paste(ex$code, collapse = "; "),
      n_keywords = length(unlist(q$keywords)), n_typicals = length(unlist(q$typical_descriptions)), n_excluded = nrow(ex)) }
  res <- merge(plan[, .(code, division_code = div, code_title, n_neighbours = lengths(neighbours))], rbindlist(out, fill = TRUE), by = "code", all.x = TRUE, sort = FALSE)
  for (cl in c("keywords_text", "typical_descriptions_text", "excluded_text", "excluded_codes_text")) { if (!cl %in% names(res)) res[, (cl) := NA_character_]; res[is.na(get(cl)), (cl) := ""] }
  for (cl in c("n_keywords", "n_typicals", "n_excluded")) { if (!cl %in% names(res)) res[, (cl) := NA_integer_]; res[is.na(get(cl)), (cl) := 0L] }
  res[, valid_json := status == "ok"]; res <- class_enrich_v3_language(cfg, res)
  cl <- rbindlist(clog, fill = TRUE)
  cost <- list(prompt = pid, provider = pcfg$provider, model = pcfg$model, codes = nrow(plan), calls = calls, cache_hits = hits,
               cache_share = if (nrow(plan)) hits / nrow(plan) else NA_real_, failures = length(bad),
               not_called_budget = sum(res$status == "not_called_budget", na.rm = TRUE), not_called_aborted = sum(res$status == "not_called_aborted", na.rm = TRUE),
               aborted = aborted, prompt_tokens = tin, completion_tokens = tout, tokens = tin + tout, seconds = round(secs, 1), max_calls = max_calls,
               tokens_all_answers = list(prompt = sum(cl$prompt_tokens, na.rm = TRUE), completion = sum(cl$completion_tokens, na.rm = TRUE)),
               fingerprints = fingerprint_summary(cl$fingerprint), fingerprints_fresh = fingerprint_summary(cl[from_cache == FALSE]$fingerprint),
               language = list(checked = sum(!is.na(res$lang_ok)), match = sum(res$lang_ok %in% TRUE), differs = sum(res$lang_ok %in% FALSE),
                               detected_typical = as.list(table(res$lang_typical)), detected_keywords = as.list(table(res$lang_keywords))))
  list(result = res[], cost = cost, invalid = rbindlist(bad, fill = TRUE), per_call = cl)
}

# ==== enrichment from the app (task 17 part D, item 10) =================================================================
# Estimate, trial and full run on the Enrich screen, for the provider, model and prompt the user chose there. The settings
# of a call are those of scripts/13a_class_enrich_v03.R, so answers in the cache are shared. A trial never makes a layer;
# its valid answers are in the cache and count in the full run. A complete full run writes a NEW file and NEW, unseen layer
# versions and then points the project's own config at them; a run that stopped, or reached its maximum, stores no layer.
CLASS_ENRICH_PROMPTS <- c(CLASS_ENRICH_V3, CLASS_ENRICH_V4)
CLASS_ENRICH_MAX_TOKENS <- 800L
CLASS_ENRICH_TRIAL_N <- 10L
# list prices in USD per million tokens as known when written (not read from the API); any other model: unknown
LLM_LIST_PRICE <- list(openai = list(`gpt-4o-mini` = list(input = 0.15, output = 0.60)))

# the project config with the settings of an enrichment call
class_enrich_cfg <- function(cfg, choice) {
  cfg <- llm_confirmed_cfg(cfg, choice); cfg$llm$max_tokens <- CLASS_ENRICH_MAX_TOKENS; cfg$llm$seed <- 1L
  cfg$llm$price_per_mtok <- LLM_LIST_PRICE[[choice$provider]][[choice$model]] %||% cfg$llm$price_per_mtok
  if (identical(choice$provider, "ollama") && !llm_is_external(llm_resolve(cfg))) cfg$llm$price_per_mtok <- list(input = 0, output = 0)      # this machine
  cfg
}
# Ollama cuts a prompt that does not fit its context window. The window for a run: the project's, doubled until the longest
# prompt of ALL codes (3 characters per token) and the answer fit. It is part of the cache key, so a trial uses the same.
class_enrich_num_ctx <- function(plan, num_ctx) {
  need <- max(estimate_tokens(paste(plan$system, plan$user))) + CLASS_ENRICH_MAX_TOKENS; while (num_ctx < need) num_ctx <- 2L * num_ctx
  as.integer(num_ctx)
}
# config, provider settings and plan of all codes (0 calls)
class_enrich_prepare <- function(cfg, root, prompt, uc = class_enrich_v3_inputs(cfg, root)) {
  pc <- llm_resolve(cfg); plan <- class_enrich_v3_plan(cfg, root, pc, uc, prompt = prompt)
  if (identical(pc$provider, "ollama") && (n <- class_enrich_num_ctx(plan, pc$num_ctx)) > pc$num_ctx) {
    cfg$llm$num_ctx <- n; pc <- llm_resolve(cfg); plan <- class_enrich_v3_plan(cfg, root, pc, uc, prompt = prompt) }
  list(cfg = cfg, pcfg = pc, plan = plan)
}
# n codes spread over the classes: the classes in a fixed random order, one code of each in turn
class_enrich_trial_codes <- function(plan, n = CLASS_ENRICH_TRIAL_N, seed = 1L) {
  old <- get0(".Random.seed", envir = globalenv(), inherits = FALSE); on.exit(if (!is.null(old)) assign(".Random.seed", old, envir = globalenv())); set.seed(seed)
  d <- as.data.table(plan)[, .(code, div)][txt_order(code)]; cl <- txt_sort(unique(d$div)); cl <- cl[sample.int(length(cl))]
  d <- d[sample.int(.N)]; d[, turn := seq_len(.N), by = div]; d <- d[order(turn, match(div, cl))]; utils::head(d$code, n) }
.ce_subset <- function(plan, codes) { x <- plan[code %in% codes]; setattr(x, "prompt", attr(plan, "prompt")); setattr(x, "prompt_id", attr(plan, "prompt_id")); x }   # else v0.4 answers are checked as v0.3

# the estimate on the screen: the whole classification and the trial (0 calls); choice is what a job gets
class_enrich_app_estimate <- function(cfg, root, choice, prompt, n = CLASS_ENRICH_TRIAL_N) {
  cfg <- class_enrich_cfg(cfg, choice); llm_assert_allowed(cfg); x <- class_enrich_prepare(cfg, root, prompt); tr <- .ce_subset(x$plan, class_enrich_trial_codes(x$plan, n))
  est <- function(p) class_enrich_v3_estimate(p, x$pcfg, chars_per_token = 3)                 # 3: the upper side for other languages than English
  list(choice = choice, prompt = prompt, num_ctx = if (identical(choice$provider, "ollama")) x$pcfg$num_ctx, full = est(x$plan), trial = est(tr), trial_n = nrow(tr))
}

.ce_dir <- function(root) file.path(root, "runs", "class_enrich")
# the last run of this project that got as far as a result: its record and its answers (a trial's are shown next to the titles)
class_enrich_last <- function(cfg, root) {
  d <- list.dirs(.ce_dir(root), recursive = FALSE); d <- d[file.exists(file.path(d, "run.json"))]
  for (x in rev(txt_sort(d))) { k <- tryCatch(jsonlite::read_json(file.path(x, "run.json")), error = function(e) NULL)
    if (is.null(k) || !identical(k$project, project_name(cfg))) next
    f <- file.path(x, "result.parquet"); return(c(k, list(dir = x, result = if (file.exists(f)) as.data.table(pq_read(f))))) }
  NULL
}

# the background job of the trial (trial_n > 0) and of the full run. max_calls: the hard maximum the user confirmed, over
# the whole run, also when it is resumed. The provider check comes before anything else.
class_enrich_job <- function(root, cfg_path, choice, prompt, max_calls, trial_n = 0L, engine_root = root, resume_dirs = NULL) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  own <- load_config(path = cfg_path, root = root); cfg <- class_enrich_cfg(own, choice); llm_assert_allowed(cfg); trial <- trial_n > 0L; max_calls <- as.integer(max_calls)
  if (!isTRUE(llm_key_status(llm_resolve(cfg))$found)) stop("LLM: no API key found (environment variable, project reference or dashboard); 0 calls made", call. = FALSE)
  job_progress(stage = "prompts"); x <- class_enrich_prepare(cfg, root, prompt); cfg <- x$cfg; pc <- x$pcfg; pl <- x$plan
  if (trial) pl <- .ce_subset(pl, class_enrich_trial_codes(pl, trial_n))
  d <- utils::tail(Filter(dir.exists, as.character(resume_dirs %||% character())), 1L); pn <- gsub("[^A-Za-z0-9_.-]", "_", project_name(cfg))
  if (!length(d)) { t0 <- Sys.time(); repeat { d <- file.path(.ce_dir(root), sprintf("%s_%s%s", format(t0, "%Y%m%d_%H%M%S"), pn, if (trial) "_trial" else "")); if (!file.exists(d)) break; t0 <- t0 + 1 }
    dir.create(d, recursive = TRUE) }
  job_note_run(d); lf <- file.path(d, "calls.jsonl")
  # a resumed run: the calls it made before count in the maximum; its invalid answers are not asked again
  before <- if (file.exists(lf)) lapply(readLines(lf, warn = FALSE), function(z) tryCatch(jsonlite::fromJSON(z), error = function(e) list())) else list()
  bad0 <- Filter(function(z) identical(z$ok, FALSE) && identical(as.integer(z$status), 200L), before)
  answered <- if (length(bad0)) data.table(code = vapply(bad0, function(z) as.character(z$code), ""), invalid = vapply(bad0, function(z) as.character(z$invalid), ""))
  left <- max(0L, max_calls - length(before)); fresh <- sum(!pl$cached & !pl$code %in% answered$code)
  if (fresh > left) stop(sprintf("LLM: %d calls are needed and the maximum is %d: not started, 0 calls made", fresh, left), call. = FALSE)
  k0 <- list(project = project_name(cfg), config = basename(cfg_path), kind = if (trial) "trial" else "full", choice = choice, prompt = prompt, num_ctx = if (identical(pc$provider, "ollama")) pc$num_ctx, max_calls = max_calls)
  r <- class_enrich_v3_run(cfg, root, pl, left, pc, log_file = lf, answered = answered,
         progress = function(i, n, calls) { job_progress(stage = sprintf("%d / %d", i, n), progress = i / n); if (i == 2L) { job_test_hold_point("enrich_call"); job_test_kill_point("enrich_call") } })
  k <- r$cost; k$calls <- k$calls + length(before); ok <- sum(r$result$status == "ok"); complete <- is.na(k$aborted) && k$not_called_budget == 0L && ok > 0L
  .ce_write(r$result, file.path(d, "result.parquet")); .ce_write(r$per_call, file.path(d, "per_call.parquet"))
  res <- c(k0, list(at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), complete = complete, codes = nrow(pl), valid = ok, aborted = if (!is.na(k$aborted)) k$aborted,
                    invalid = lapply(seq_len(nrow(r$invalid)), function(i) as.list(r$invalid[i, .(code, invalid)])), dir = proj_rel(root, d)), list(cost = k))
  if (!trial && complete) { res <- c(res, class_enrich_store(own, root, r$result, k, choice, prompt, basename(d))); job_test_hold_point("enrich_job")
    # the job points the config of ITS project at the new file: another project may be open when it ends
    res$config_path <- class_enrich_point(load_config(path = cfg_path, root = root), root, res$file, k, choice, prompt) }
  jsonlite::write_json(res, file.path(d, "run.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
  job_progress(stage = sprintf("%d / %d", nrow(pl), nrow(pl)), progress = 1)
  cat(sprintf("class enrichment (%s) with %s %s, %s: %d codes, %d calls, %d from the cache, %d valid, %d invalid%s\n", res$kind, choice$provider, choice$model, prompt, res$codes, k$calls, k$cache_hits, ok, nrow(r$invalid),
              if (!is.na(k$aborted)) paste0("; STOPPED: ", k$aborted) else if (!complete) "; not complete" else if (trial) "" else paste0("; ", res$file)))
  if (!trial && !complete) cat("no layer stored\n")
  res
}
.ce_write <- function(x, f) { tmp <- paste0(f, ".tmp"); arrow::write_parquet(x, tmp); if (!file.rename(tmp, f)) stop("could not write ", f, call. = FALSE); f }
# what the project config says about an enrichment: file, prompt, model and cost record, always together
.ce_config <- function(cfg, file, k, choice, prompt) {
  cfg$paths$class_enrich <- file; cfg$classification$enrich <- file; cfg$classification$enrich_prompt <- prompt; cfg$classification$enrich_model <- paste0(choice$provider, ":", choice$model)
  cfg$classification$enrich_cost <- list(calls = k$calls, tokens = k$tokens_all_answers$prompt + k$tokens_all_answers$completion, prompt_tokens = k$tokens_all_answers$prompt, completion_tokens = k$tokens_all_answers$completion,
    seconds = k$seconds, cache_share = k$cache_share, failures = k$failures, fingerprints = k$fingerprints$distinct, source = sprintf("Enrich screen, %s", format(Sys.time(), "%Y-%m-%d %H:%M")))
  cfg
}
# the new file (named after the run; never an existing one) and its layer versions, unseen
class_enrich_store <- function(cfg, root, result, k, choice, prompt, run) {
  file <- file.path(proj_rel(root, dirname(units_project_dir(cfg, root))), sprintf("%s_%s.parquet", prompt, substr(run, 1L, 15L))); f <- file.path(root, file); dir.create(dirname(f), recursive = TRUE, showWarnings = FALSE)
  if (!file.exists(f)) .ce_write(result, f)              # there already: this run was stopped after writing it
  job_progress(stage = "layers"); w <- layers_write_project(.ce_config(cfg, file, k, choice, prompt), root, data_terms = FALSE, only = LAYER_FROM_ENRICHMENT)
  list(file = file, layers = lapply(w, function(m) as.integer(m$version)))
}
class_enrich_point <- function(cfg, root, file, k, choice, prompt) project_save(.ce_config(cfg, file, k, choice, prompt), root)
# scripts 03 and 13a: an existing file is replaced only with --overwrite; asked before any call
class_enrich_no_overwrite <- function(files, args) {
  f <- files[file.exists(files)]
  if (length(f) && !"--overwrite" %in% args) stop(paste(f, collapse = ", "), if (length(f) > 1L) " exist" else " exists", " already: not started, 0 calls made. Use --overwrite to replace it.", call. = FALSE)
  invisible(TRUE)
}
