# R/llm_rater.R -- the LLM as an extra, BLIND rater (task 12 part C, spec 3C "De LLM als extra beoordelaar").
# On the overlap units of a batch the LLM codes with the classification prompt prompts/classify_rag_v1.0.md (RAG-style:
# candidate classes recall first: the source run's top-10 plus the classes of similar train-split reference texts, the
# full list for projects with at most 20 classes; 0 calls for the retrieval). Its labels are written to the label store as rater "llm:<model>" (via "llm", the reason in the
# comment); they never enter a pool, a queue, the reference set or a final label. Reported next to coder-coder
# agreement, against the final labels, and LLM-coder disagreements are a selectable design for the next train batch.
# Only BLIND human labels count for LLM-coder agreement: a blind batch's labels and a decide-first coder's first choice;
# a coder who saw suggestions first is not an independent rater.
# LLM discipline: the project's provider policy (llm_assert_allowed), cache first (cache/llm in the code root, keyed by
# provider + model + prompt version + parameters + input), an estimate before any call, a hard call budget, invalid
# answers counted and reported (never filled), temperature 0, a JSON schema. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

RATER_PROMPT <- "classify_rag_v1.0"
llm_rater_id <- function(pcfg) paste0("llm:", pcfg$model)
.rater_cache_dir <- function() file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "cache", "llm")
.rater_schema <- function(cands) list(type = "object", properties = list(code = list(type = "string", enum = as.list(c(cands, "none"))), reason = list(type = "string")),
                                      required = list("code", "reason"), additionalProperties = FALSE)

# candidates for one text -- RECALL FIRST (reviewer, task 13 part 0b: with the correct class among the candidates the
# fixture rater agreed 20 of 21 times, without it 0 of 10): the source run's top-k target classes (k = 10) plus the
# classes of the retrieved reference examples, deduplicated; the FULL class list when the project has at most
# RATER_FULL_LIST_MAX classes. Without a source ranking (a batch without a score source) the lexical class-search hits
# stand in for it (recorded per unit as cand_source). All classes when fewer than three are found.
# desc: synth_class_descriptions() (class, title, includes, excludes); topk: the unit's ranked target classes or NULL
RATER_TOPK <- 10L
RATER_FULL_LIST_MAX <- 20L
.rater_candidates <- function(cfg, ix, rix, desc, text, topk = NULL, k_classes = RATER_TOPK, k_examples = 3L) {
  ex <- if (!is.null(rix)) utils::head(rag_drop_identical(cfg, reference_search(rix, text, k_examples + 20L), text), k_examples) else data.table()
  exd <- if (nrow(ex)) ex[, .(text, code = proj_target(cfg, code))] else data.table(text = character(), code = character())
  if (length(desc$class) <= RATER_FULL_LIST_MAX) return(list(cands = txt_sort(desc$class), examples = exd, source = "full list"))
  if (length(topk)) { c1 <- topk; src <- "source run top-k" }
  else { lx <- class_search_lexical(ix, text, 30L); c1 <- if (nrow(lx)) unique(proj_target(cfg, lx$div)) else character(); src <- "lexical search (no source run)" }
  c1 <- utils::head(unique(c1[c1 %in% desc$class]), k_classes)
  cands <- unique(c(c1, exd$code)); cands <- cands[cands %in% desc$class]
  if (length(cands) < 3L) { cands <- desc$class; src <- "full list (fewer than 3 found)" }
  list(cands = txt_sort(cands), examples = exd, source = src)
}
# the source run's ranking of each unit as target classes (non-classes dropped), first document of the unit (a unit is
# one text: its documents carry the same ranking); NULL when the batch has no score source
rater_source_topk <- function(cfg, root, batch, unit_ids, k = RATER_TOPK) {
  run <- batch$manifest$source$run; if (is.null(run) || !length(unit_ids)) return(NULL)
  dir <- if (dir.exists(file.path(root, "runs", "crossfit", run))) file.path(root, "runs", "crossfit", run) else file.path(root, "runs", run)
  f <- if (file.exists(file.path(dir, "predictions_full.parquet"))) "predictions_full.parquet" else "scores.parquet"
  if (!file.exists(file.path(dir, f))) return(NULL)
  role <- if (grepl("^train", batch$manifest$source$role %||% "test")) "train" else "test"
  mf <- file.path(units_project_dir(cfg, root), sprintf("members_%s.parquet", role))
  mem <- if (file.exists(mf)) as.data.table(pq_read(mf)) else { rec <- proj_read_records(cfg, proj_path(root, cfg$paths[[role]]), label = FALSE); as.data.table(units_build(cfg, rec, label_col = NULL)$members) }
  mem <- mem[unit_id %in% unit_ids, .(doc_id = as.character(orgnr), unit_id)]
  p <- as.data.table(pq_read(file.path(dir, f)))[, doc_id := as.character(doc_id)][doc_id %in% mem$doc_id]
  p <- merge(p, mem, by = "doc_id")[order(unit_id, doc_id, rank)]
  p <- p[, .SD[doc_id == doc_id[1]], by = unit_id]
  p <- p[!is.na(code)]                                            # a document with no class score has no ranking
  p[, tgt := proj_target(cfg, code)]; p <- p[!proj_non_class(cfg, tgt)]
  out <- p[, .(cands = list(utils::head(unique(tgt), k))), by = unit_id]
  stats::setNames(out$cands, out$unit_id)
}
# RAG rule (reviewer, task 12 part C; CLAUDE.md, for every RAG prompt): a retrieved example is dropped when, after the
# project's text normalisation (Unicode NFC, case, whitespace, trailing punctuation: proj_normalise_text), one text
# CONTAINS the other -- either direction, identical texts included. Such an example turns classification into a
# lookup of its label ("Legetjenester." vs "Legetjenester. Formaal: Legetjenester.").
rag_drop_identical <- function(cfg, examples, text) {
  if (is.null(examples) || !nrow(examples)) return(examples)
  loc <- proj_text_locale(cfg); q <- proj_normalise_text(text, loc)               # outside [ ]: inside, `text` is the column
  e <- proj_normalise_text(examples$text, loc)
  hit <- vapply(e, function(x) grepl(q, x, fixed = TRUE) || grepl(x, q, fixed = TRUE), TRUE, USE.NAMES = FALSE) & nzchar(q)
  examples[which(!hit)]
}
.rater_render <- function(pr, cfg, desc, cand, text) {
  d <- desc[match(cand$cands, class)]; sh <- function(x, n = 240L) ifelse(nchar(x) > n, paste0(substr(x, 1, n - 3L), "..."), x)
  cl <- paste(sprintf("- %s: %s%s", d$class, d$title, ifelse(nzchar(d$includes), paste0(". Includes: ", sh(d$includes)), "")), collapse = "\n")
  ex <- if (nrow(cand$examples)) paste(sprintf("- \"%s\" -> %s", sh(cand$examples$text, 160L), cand$examples$code), collapse = "\n") else "- (none)"
  r <- function(x) { x <- gsub("{candidates}", cl, x, fixed = TRUE); x <- gsub("{examples}", ex, x, fixed = TRUE); x <- gsub("{language}", proj_prompt_language(cfg), x, fixed = TRUE); x }
  list(system = r(pr$system), user = gsub("{text}", text, r(pr$user), fixed = TRUE))
}

# the units the rater codes (overlap units of the batch, not gold items, not yet rated by this rater) with the rendered
# prompts and whether each is in the cache
llm_rater_plan <- function(cfg, root, batch, pcfg = llm_resolve(cfg), ix = class_search_index(cfg, root), rix = reference_index_load(cfg, root)$ix %||% reference_index(cfg, root),
                           cache_dir = .rater_cache_dir()) {
  m <- batch$manifest; a <- batch$assignments[is_overlap == TRUE & is_gold == FALSE]; u <- unique(a$unit_id)
  done <- labels_read(cfg, root, batch = m$id, coder = llm_rater_id(pcfg))$unit_id; u <- setdiff(u, done)
  if (!length(u)) return(data.table())
  pr <- load_prompt(.prompt_path(RATER_PROMPT)); desc <- synth_class_descriptions(cfg, layers_load_project(cfg, root, need = c(paste0("titles.", proj_default_variant_key(cfg)), "notes_includes", "notes_excludes")))
  tx <- unit_texts(cfg, root, batch)[unit_id %in% u][order(match(unit_id, u))]
  tk <- if (length(desc$class) > RATER_FULL_LIST_MAX) rater_source_topk(cfg, root, batch, tx$unit_id) else NULL
  rbindlist(lapply(seq_len(nrow(tx)), function(i) { cd <- .rater_candidates(cfg, ix, rix, desc, tx$text[i], topk = tk[[tx$unit_id[i]]]); p <- .rater_render(pr, cfg, desc, cd, tx$text[i])
    key <- llm_cache_key(pcfg, pr$version, p$system, p$user)
    data.table(unit_id = tx$unit_id[i], text = tx$text[i], system = p$system, user = p$user, cands = list(cd$cands), cand_source = cd$source, ckey = key,
               cached = file.exists(file.path(cache_dir, paste0(key, ".json"))), chars = nchar(p$system) + nchar(p$user)) }))
}
# the estimate before any call: fresh calls (capped by the budget), tokens from the rendered prompts (3 characters per
# token, an upper-side rule of thumb for these languages) plus ~60 output tokens per answer; the list price when the project gives one
llm_rater_estimate <- function(cfg, plan, max_calls = 50L, pcfg = llm_resolve(cfg)) {
  fresh <- if (nrow(plan)) plan[cached == FALSE] else plan; take <- utils::head(fresh, max_calls)
  tin <- sum(ceiling(take$chars / 3)); tout <- 60L * nrow(take)
  list(units = nrow(plan), cached = sum(plan$cached), calls = nrow(take), over_budget = max(0L, nrow(fresh) - max_calls), tokens_in = tin, tokens_out = tout,
       tokens = tin + tout, cost_usd = if (!is.na(pcfg$price_in)) (tin * pcfg$price_in + tout * pcfg$price_out) / 1e6 else NA_real_,
       model = pcfg$model, provider = pcfg$provider, prompt = RATER_PROMPT)
}
# run: cache first, at most max_calls fresh calls; valid answers become rater labels; invalid ones are counted and listed
llm_rater_run <- function(cfg, root, batch, max_calls = 50L, pcfg = llm_resolve(cfg), chat = NULL, plan = NULL, by = "user", cache_dir = .rater_cache_dir()) {
  llm_assert_allowed(cfg, pcfg); plan <- plan %||% llm_rater_plan(cfg, root, batch, pcfg, cache_dir = cache_dir)
  chat <- chat %||% function(s, u, sc) llm_chat(cfg, s, u, sc, "classification", pcfg)
  rater <- llm_rater_id(pcfg); cdir <- cache_dir; calls <- 0L; hits <- 0L; tin <- 0; tout <- 0; secs <- 0; bad <- list(); written <- 0L; skipped <- character()
  aborted <- NA_character_
  clog <- list()                                                          # per call / answer: fingerprint, model, status
  for (i in seq_len(nrow(plan))) { p <- plan[i]; cands <- p$cands[[1]]; rec <- cache_get(cdir, p$ckey); fresh_now <- FALSE
    if (is.null(rec)) { fresh_now <- TRUE
      if (calls >= max_calls || !is.na(aborted)) { skipped <- c(skipped, p$unit_id); next }   # not called: no log row
      r <- chat(p$system, p$user, .rater_schema(cands)); calls <- calls + 1L
      tin <- tin + sum(c(r$metrics$prompt_tokens, r$metrics$prompt_eval_count), na.rm = TRUE); tout <- tout + sum(c(r$metrics$completion_tokens, r$metrics$eval_count), na.rm = TRUE)
      secs <- secs + as.numeric(r$metrics$duration_s %||% 0)
      parsed <- tryCatch(jsonlite::fromJSON(r$content %||% ""), error = function(e) NULL)
      ok <- isTRUE(r$status == 200L) && !is.null(parsed$code) && length(parsed$code) == 1L && parsed$code %in% c(cands, "none")
      rec <- list(ok = ok, code = if (ok) parsed$code else NA, reason = as.character(parsed$reason %||% ""), status = r$status, error = r$metrics$error %||% NA,
                  model_id = r$metrics$model_id %||% pcfg$model, fingerprint = as.character(r$metrics$fingerprint %||% NA), prompt_tokens = r$metrics$prompt_tokens %||% NA,
                  completion_tokens = r$metrics$completion_tokens %||% NA, raw = substr(r$content %||% "", 1, 500), duration_s = as.numeric(r$metrics$duration_s %||% 0))
      if (ok) cache_put(cdir, p$ckey, rec)
      # fail fast: an HTTP or transport error (not an invalid answer) stops further calls -- the same error would
      # repeat on every call (wrong model, key, quota); the remaining units stay unrated and the reason is recorded
      if (!isTRUE(r$status == 200L)) aborted <- sprintf("HTTP %s: %s", r$status, substr(as.character(r$metrics$error %||% ""), 1, 200))
    } else hits <- hits + 1L
    clog[[length(clog) + 1L]] <- data.table(unit_id = p$unit_id, from_cache = !fresh_now, fingerprint = as.character(rec$fingerprint %||% NA),
                                            model_id = as.character(rec$model_id %||% NA), status = as.character(rec$status %||% NA))
    if (!isTRUE(rec$ok)) { bad[[length(bad) + 1L]] <- data.table(unit_id = p$unit_id, status = as.character(rec$status), error = as.character(rec$error %||% NA), raw = as.character(rec$raw)); next }
    label_write(cfg, root, batch, p$unit_id, rater, if (identical(rec$code, "none")) "cannot_code" else "coded", label = if (identical(rec$code, "none")) NA_TEXT else rec$code,
                comment = substr(rec$reason %||% "", 1, 300), via = "llm", suggestion_source = RATER_PROMPT, duration_s = as.numeric(rec$duration_s %||% 0))
    written <- written + 1L }
  cost <- list(batch = batch$manifest$id, rater = rater, provider = pcfg$provider, model = pcfg$model, prompt = RATER_PROMPT, at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), by = by,
               units = nrow(plan), calls = calls, cache_hits = hits, labels_written = written, invalid = length(bad), not_rated_budget = if (is.na(aborted)) length(skipped) else 0L, not_rated_aborted = if (is.na(aborted)) 0L else length(skipped), aborted = aborted,
               prompt_tokens = tin, completion_tokens = tout, seconds = round(secs, 2), max_calls = max_calls)
  cl <- rbindlist(clog); cost$fingerprints <- fingerprint_summary(cl$fingerprint); cost$fingerprints_fresh <- fingerprint_summary(cl[from_cache == FALSE]$fingerprint)
  cost$per_call <- cl
  d <- file.path(labels_dir(cfg, root), "raters"); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(cost, file.path(d, sprintf("%s__%s__%s.json", batch$manifest$id, .coder_file(rater), format(Sys.time(), "%Y%m%d_%H%M%S"))), auto_unbox = TRUE, pretty = TRUE)
  list(cost = cost, invalid = rbindlist(bad), skipped = skipped)
}
# choice: provider, model and address of the estimate the user confirmed (llm_choice); max_calls: the fresh calls it showed
llm_rater_job <- function(root, cfg_path, batch_id, max_calls = 50L, choice, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- llm_confirmed_cfg(load_config(path = cfg_path, root = root), choice); llm_assert_allowed(cfg); job_progress(stage = "LLM rater")
  r <- llm_rater_run(cfg, root, batch_read(cfg, root, batch_id), max_calls, cache_dir = file.path(root, "cache", "llm")); k <- r$cost
  cat(sprintf("LLM rater %s on %s: %d calls, %d cached, %d labels, %d invalid, %d not rated (budget), %d + %d tokens\n", k$rater, k$batch, k$calls, k$cache_hits,
              k$labels_written, k$invalid, k$not_rated_budget, k$prompt_tokens, k$completion_tokens)); invisible(TRUE)
}

# ---- report -----------------------------------------------------------------------------------------------------------------
# blind human outcomes of a batch: blind mode -> the label; decide-first -> the first choice; suggestions-first -> none
.blind_outcomes <- function(cfg, root, batch_id) {
  o <- coder_outcomes(cfg, root, batch_id); if (!nrow(o)) return(o)
  o[mode == "decide-first", outcome := fifelse(first_choice != NA_TEXT, proj_target(cfg, first_choice), outcome)]
  o[mode %in% c("blind", "decide-first")]
}
llm_rater_report <- function(cfg, root, batch_id) {
  l <- labels_read(cfg, root, batch = batch_id); r <- l[startsWith(coder, "llm:")]
  if (!nrow(r)) return(list(raters = character(), coders = data.table(), final = data.table(), coder_coder = batch_agreement(cfg, root, batch_id)))
  r[, outcome := .outcome(status, label_target)]; h <- .blind_outcomes(cfg, root, batch_id); f <- final_labels(cfg, root, batch_id); f <- if (nrow(f)) f[basis %in% c("agreed", "adjudicated")] else data.table(unit_id = character(), final = character(), basis = character())
  vs <- rbindlist(lapply(unique(r$coder), function(rt) { x <- merge(r[coder == rt, .(unit_id, llm = outcome)], h[, .(unit_id, coder, human = outcome)], by = "unit_id")
    if (!nrow(x)) return(NULL); x[, .(rater = rt, units = .N, agree = mean(llm == human), kappa = kappa_cohen(llm, human)), by = coder] }))
  fin <- rbindlist(lapply(unique(r$coder), function(rt) { x <- merge(r[coder == rt, .(unit_id, llm = outcome)], f[, .(unit_id, final, basis)], by = "unit_id")
    if (!nrow(x)) return(NULL); x[, .(rater = rt, units = .N, agree = mean(llm == final)), by = basis] }))
  list(raters = unique(r$coder), coders = vs, final = fin, coder_coder = batch_agreement(cfg, root, batch_id), runs = llm_rater_runs(cfg, root, batch_id),
       note = "LLM-coder agreement uses blind human labels only (blind batches; the first choice in decide-first)")
}
# the rater's runs on a batch with their cost and the number of distinct provider fingerprints of the answers used
llm_rater_runs <- function(cfg, root, batch_id) {
  f <- list.files(file.path(labels_dir(cfg, root), "raters"), pattern = paste0("^", batch_id, "__.*\\.json$"), full.names = TRUE)
  rbindlist(lapply(f, function(x) { k <- jsonlite::read_json(x)
    data.table(at = k$at, rater = k$rater, calls = k$calls, cache_hits = k$cache_hits, labels = k$labels_written, invalid = k$invalid,
               prompt_tokens = k$prompt_tokens, completion_tokens = k$completion_tokens,
               fingerprints = if (is.list(k$fingerprints) && !is.null(k$fingerprints$distinct)) k$fingerprints$distinct else length(k$fingerprints %||% list()),
               without_fingerprint = k$fingerprints$without %||% NA_integer_) }), fill = TRUE)
}
# LLM-coder disagreements as a selection signal: the unordered class pairs (human code, LLM code) where they differ
llm_disagreement_pairs <- function(cfg, root, batches = NULL) {
  ids <- batches %||% unique(labels_read(cfg, root)[startsWith(coder, "llm:")]$batch_id)
  rbindlist(lapply(ids, function(i) { l <- labels_read(cfg, root, batch = i); r <- l[startsWith(coder, "llm:") & status == "coded"]; if (!nrow(r)) return(NULL)
    h <- .blind_outcomes(cfg, root, i)[.is_code(outcome)]; x <- merge(r[, .(unit_id, llm = label_target)], h[, .(unit_id, human = outcome)], by = "unit_id")[llm != human]
    if (!nrow(x)) NULL else x[, .(batch_id = i, unit_id, human, llm)] }))
}
