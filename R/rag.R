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
# No side effects at source time beyond registering the RAG step with the executor (design_step_register).

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

RAG_PROMPT <- "classify_rag_v1.2"                     # C3: + self-reported confidence (v1.1: code + reason)
RAG_TOP_LOGPROBS <- 5L
RAG_DEFAULT_SCORE <- "margin"                             # reviewer 2026-11-10: the margin, consistently best in C3 (prob and self reported next to it)
RAG_SCORES <- c(prob = "token probability of the code", margin = "margin best - second candidate (top logprobs)", self = "self-reported confidence / 100")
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

# the answer schema of v1.2: code (a candidate or "none"), confidence (integer; 0-100 is checked in R -- the strict JSON
# schema mode does not take every range keyword), reason
rag_schema <- function(cands) list(type = "object", properties = list(code = list(type = "string", enum = as.list(c(cands, "none"))), confidence = list(type = "integer"),
                                                                       reason = list(type = "string")), required = list("code", "confidence", "reason"), additionalProperties = FALSE)

# the margin between the chosen code and the best competing candidate, from the top logprobs: at the FIRST token of the
# code value where an alternative token continues the code's prefix towards another candidate (or "none"), margin =
# p(chosen token) - p(best such alternative). When no competing candidate is among the top alternatives at any code
# position, margin = p(the first code token) and basis "no competitor among the top alternatives" (an upper bound).
rag_margin <- function(content, logprobs, cands, code) {
  na <- list(margin = NA_real_, p_second = NA_real_, basis = "no logprobs")
  if (is.null(logprobs) || !length(logprobs) || is.na(code)) return(na)
  tok <- vapply(logprobs, function(t) as.character(t$token %||% ""), ""); lp <- vapply(logprobs, function(t) as.numeric(t$logprob %||% NA), 0)
  if (!identical(paste(tok, collapse = ""), content)) return(modifyList(na, list(basis = "logprobs do not cover the answer")))
  m <- regexpr('"code"\\s*:\\s*"([^"]*)"', content, perl = TRUE); if (m < 0) return(modifyList(na, list(basis = "no code in the answer")))
  a <- attr(m, "capture.start")[1]; b <- a + attr(m, "capture.length")[1] - 1L
  end <- cumsum(nchar(tok)); start <- end - nchar(tok) + 1L; idx <- which(start <= b & end >= a)
  others <- setdiff(c(cands, "none"), code); if (!length(idx)) return(modifyList(na, list(basis = "no code tokens")))
  for (j in idx) {
    pre_tok <- if (start[j] < a) substr(content, start[j], a - 1L) else ""          # characters of the token before the code value
    done <- if (start[j] > a) substr(content, a, start[j] - 1L) else ""              # code characters before this token
    alts <- Filter(function(x) !identical(x$token, tok[j]), logprobs[[j]]$top %||% list())
    comp <- vapply(alts, function(x) { t <- x$token; if (nzchar(pre_tok)) { if (!startsWith(t, pre_tok)) return(NA_real_); t <- substring(t, nchar(pre_tok) + 1L) }
      cp <- sub('".*$', "", paste0(done, t)); if (!nzchar(cp)) return(NA_real_)
      if (any(startsWith(others, cp))) exp(as.numeric(x$logprob)) else NA_real_ }, 0)
    if (length(comp) && any(!is.na(comp))) { p2 <- max(comp, na.rm = TRUE); return(list(margin = exp(lp[j]) - p2, p_second = p2, basis = "first token with a competing candidate")) } }
  list(margin = exp(lp[idx[1]]), p_second = 0, basis = "no competitor among the top alternatives")
}
.rag_self <- function(x) { v <- suppressWarnings(as.numeric(x)); if (length(v) != 1L || is.na(v) || v < 0 || v > 100) NA_real_ else v / 100 }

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
  if (!nrow(plan)) { e <- data.table(doc_id = character(), code = character(), conf = numeric(), margin = numeric(), p_second = numeric(), margin_basis = character(), self_conf = numeric(), outcome = character(), from_cache = logical(), model_id = character(),
                                      fingerprint = character(), prompt_tokens = numeric(), completion_tokens = numeric(), duration_s = numeric(), status = character(), reason = character())
                     attr(e, "aborted") <- NA_character_; return(e) }
  out <- vector("list", nrow(plan)); aborted <- NA_character_
  for (i in seq_len(nrow(plan))) { p <- plan[i]; cands <- p$cands[[1]]; rec <- cache_get(cache_dir, p$ckey); fresh <- is.null(rec)
    if (fresh) {
      if (!is.na(aborted)) { out[[i]] <- data.table(doc_id = p$doc_id, code = NA_character_, conf = NA_real_, outcome = "not called (aborted)", from_cache = FALSE); next }
      ok_budget <- tryCatch({ if (!is.null(guard)) guard$add(1, p$est_tokens); TRUE }, error = function(e) FALSE)
      if (!ok_budget) { out[[i]] <- data.table(doc_id = p$doc_id, code = NA_character_, conf = NA_real_, outcome = "not called (budget)", from_cache = FALSE); next }
      r <- chat(p$system, p$user, rag_schema(cands))
      if (!is.null(guard)) { act <- sum(c(as.numeric(r$metrics$prompt_tokens %||% NA), as.numeric(r$metrics$completion_tokens %||% NA)))
        guard$settle(p$est_tokens, if (is.na(act)) NA_real_ else act) }                # the budget counts the API's tokens, not the estimate
      parsed <- tryCatch(jsonlite::fromJSON(r$content %||% ""), error = function(e) NULL)
      valid <- isTRUE(r$status == 200L) && !is.null(parsed$code) && length(parsed$code) == 1L && parsed$code %in% c(cands, "none")
      mg <- if (valid && !identical(parsed$code, "none")) rag_margin(r$content, r$logprobs, cands, parsed$code) else list(margin = NA_real_, p_second = NA_real_, basis = NA_character_)
      rec <- list(status = r$status, valid = valid, code = if (valid) parsed$code else NA, reason = as.character(parsed$reason %||% ""),
                  conf = if (valid) rag_logprob_conf(r$content, r$logprobs) else NA_real_, margin = mg$margin, p_second = mg$p_second, margin_basis = mg$basis,
                  self_conf = if (valid) .rag_self(parsed$confidence) else NA_real_,
                  logprobs = r$logprobs,                                             # raw, so every score can be recomputed without a call raw = substr(r$content %||% "", 1, 500), error = r$metrics$error %||% NA,
                  model_id = r$metrics$model_id %||% pcfg$model, fingerprint = as.character(r$metrics$fingerprint %||% NA),
                  prompt_tokens = r$metrics$prompt_tokens %||% NA, completion_tokens = r$metrics$completion_tokens %||% NA, duration_s = as.numeric(r$metrics$duration_s %||% 0),
                  prompt = RAG_PROMPT)
      if (isTRUE(r$status == 200L)) cache_put(cache_dir, p$ckey, rec)              # every answer of the model, valid or not: a rerun is free
      else aborted <- sprintf("HTTP %s: %s", r$status, substr(as.character(r$metrics$error %||% ""), 1, 200))   # fail fast: the same error would repeat
    }
    outcome <- if (!isTRUE(rec$status == 200L)) "http error" else if (!isTRUE(rec$valid)) "invalid" else if (identical(rec$code, "none")) "none" else "coded"
    out[[i]] <- data.table(doc_id = p$doc_id, code = if (identical(outcome, "coded")) as.character(rec$code) else NA_character_, conf = as.numeric(rec$conf %||% NA),
                           margin = as.numeric(rec$margin %||% NA), p_second = as.numeric(rec$p_second %||% NA), margin_basis = as.character(rec$margin_basis %||% NA),
                           self_conf = as.numeric(rec$self_conf %||% NA),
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

# ---- the RAG step (part C; moved here from R/design_exec.R in task 15 part B) ----------------------------------------------------
# Which documents reach the LLM: all (RAG first, or a shortlist edge (top k)), or the routed ones of a cascade (< t /
# not found). Candidates = the previous step's top k (default 10) + the example classes (rag_plan). The headline
# prediction: the chosen code at rank 1 with its token probability (1 when the logprobs are missing; counted), then the
# other candidates in the previous step's order with vanishing scores (top-k = the shortlist's recall); "none" and every
# failure = no prediction. The fallback prediction keeps the previous step's prediction where RAG gave none.
design_rag_step <- function(b, cur, ctx, ids) {
  cd <- b$cond; k <- if (identical(cd$type, "top")) cd$k else RAG_K
  if (is.null(cur)) { route <- ids; topk <- NULL; role <- "rag (first step)"; kept <- NULL }
  else { t1 <- .top1(cur, ids)
    route <- if (is.null(cd) || identical(cd$type, "top")) ids else if (identical(cd$type, "below")) t1$doc_id[is.na(t1$code) | t1$score < cd$t] else t1$doc_id[is.na(t1$code)]
    tk <- cur[doc_id %in% route & !is.na(code) & rank <= k][order(doc_id, rank)]; topk <- split(tk$code, tk$doc_id)
    role <- if (is.null(cd) || identical(cd$type, "top")) sprintf("rag (top %d)", k) else sprintf("cascade rag (%s)", if (identical(cd$type, "below")) paste("<", cd$t) else "not found")
    kept <- if (!is.null(cd) && !identical(cd$type, "top")) 1 - length(route) / length(ids) else NULL }
  pcfg <- ctx$pcfg %||% llm_resolve(ctx$cfg); cdir <- ctx$llm_cache_dir %||% .rater_cache_dir()
  plan <- rag_plan(ctx, ctx$docs[doc_id %in% route][order(match(doc_id, route))], topk, pcfg, cache_dir = cdir); est <- rag_estimate(plan, pcfg)
  if (is.function(ctx$on_rag_estimate)) ctx$on_rag_estimate(est, plan)
  # all or nothing (C3c): a step that needs more fresh calls than the budget leaves makes no call at all
  if (isTRUE(ctx$rag_all_or_nothing) && !is.null(ctx$llm_guard)) { left <- ctx$llm_budget_calls - ctx$llm_guard$used()[["calls"]]
    if (est$calls > left) stop(sprintf("LLM BUDGET (all or nothing): this RAG step needs %d fresh calls, the budget leaves %d -- no call made", est$calls, left), call. = FALSE) }
  res <- rag_run(ctx, plan, pcfg, chat = ctx$chat, guard = ctx$llm_guard, cache_dir = cdir)
  coded <- res[outcome == "coded"]
  rest <- rbindlist(lapply(seq_len(nrow(coded)), function(j) { d <- coded$doc_id[j]; ord <- topk[[d]] %||% plan$cands[[match(d, plan$doc_id)]]
    o <- setdiff(unique(c(ord, plan$cands[[match(d, plan$doc_id)]])), coded$code[j]); if (!length(o)) return(NULL)
    data.table(doc_id = d, code = o, score = 1e-6 * rev(seq_along(o)) / length(o), rank = seq_along(o) + 1L) }), fill = TRUE)
  if (!nrow(rest)) rest <- data.table(doc_id = character(), code = character(), score = numeric(), rank = integer())
  sc_col <- c(prob = "conf", margin = "margin", self = "self_conf")[[ctx$rag_score %||% RAG_DEFAULT_SCORE]]          # C3: which score is the confidence signal
  sv <- coded[[sc_col]]
  pr <- rbind(coded[, .(doc_id, code, score = ifelse(is.na(sv), 1, sv), rank = 1L)], rest,
              data.table(doc_id = res[outcome != "coded"]$doc_id, code = NA_character_, score = 0, rank = 1L))
  base <- if (is.null(cur)) NULL else cur[!doc_id %in% route]
  head <- rbind(base, pr)[order(match(doc_id, ids), rank)]
  fb_ids <- res[outcome != "coded"]$doc_id
  fallback <- if (is.null(cur)) head else rbind(head[!doc_id %in% fb_ids], cur[doc_id %in% fb_ids])[order(match(doc_id, ids), rank)]
  rec <- if (!is.null(ctx$truth) && nrow(plan)) { y <- ctx$truth$true_code[match(plan$doc_id, ctx$truth$doc_id)]; mean(mapply(function(c, t) t %in% c, plan$cands, y)) } else NA_real_
  cost <- rag_cost(res, pcfg, est)
  if (!is.null(ctx$truth) && nrow(res)) res[, `:=`(true_code = ctx$truth$true_code[match(doc_id, ctx$truth$doc_id)])][, correct := !is.na(code) & code == true_code]
  if (nrow(res)) res[, candidates := vapply(plan$cands[match(doc_id, plan$doc_id)], paste, "", collapse = ";")]      # the prompt is fixed by the candidate set (+ examples)
  list(pred = head, fallback = fallback, route = route, role = role, kept_share = kept,
       notes = list(cost = cost, candidate_recall = rec, candidates_mean = mean(lengths(plan$cands)), examples_mean = mean(plan$n_examples),
                    cand_source = as.list(table(plan$cand_source)), outcomes = as.list(table(res$outcome)), per_call = res, reference_set = rag_reference_index(ctx)$set,
                    prompt = RAG_PROMPT, score = ctx$rag_score %||% RAG_DEFAULT_SCORE, contamination = RAG_CONTAMINATION, policy = ctx$cfg$policy$information %||% NA_character_))
}

# ---- the RAG step of a design row (E = the row's state; the executor's code before the split, task 15 part B) --------------------
.design_step_rag <- function(b, i, E) {
  ids <- E$ids; ctx <- E$ctx; cur <- E$cur
  # part D rule: a RAG row stores the previous step's predictions in its run folder; a rerun of that folder reads them
  # (so the shortlist, the prompts and the cache hits are identical)
  if (!is.null(ctx$row_dir) && !is.null(cur)) { pf <- file.path(ctx$row_dir, sprintf("previous_step_s%02d.parquet", i))
    if (file.exists(pf) && !isFALSE(ctx$reuse_previous)) { cur <- as.data.table(arrow::read_parquet(pf)); E$notes$previous_step <- list(file = basename(pf), reused = TRUE) }
    else { arrow::write_parquet(cur[, .(doc_id, code, score, rank)], pf); E$notes$previous_step <- list(file = basename(pf), reused = FALSE) } }
  rg <- design_rag_step(b, cur, ctx, ids)
  E$cur <- rg$pred; E$fallback <- rg$fallback; E$notes$rag <- rg$notes
  E$stages[[length(E$stages) + 1L]] <- data.table(stage = i, block = "rag", method = paste0("llm:", rg$notes$cost$model), role = rg$role, docs = length(rg$route),
                                                  share = length(rg$route) / length(ids), accuracy = E$acc_of(E$cur, rg$route), candidate_recall = rg$notes$candidate_recall,
                                                  fit_s = 0, predict_s = rg$notes$cost$seconds); E$own(ids %in% rg$route)
  invisible(NULL)
}
design_step_register("rag", .design_step_rag)
