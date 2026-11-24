# R/design_search.R -- automatic search on dev (task 13 part D2): successive halving in the style of ASHA.
#
#   space      generated from the grammar with BUILT building blocks and SEEN layers only (design_search_space()):
#              label-free cosine rungs over the seen positive layers, BM25, the supervised methods, combiners of the
#              supervised members, prior_adjust on top; RAG rows only when the design's LLM budget is above 0 (the
#              default is 0) and the policy is production; register only under production. Not searched (declared):
#              ensemble_select (its out-of-fold cross-fit per candidate and rung is too costly for a search), the
#              tie-breaker (a negative result, registered but in no preset), rerank(llm) (part C left it out).
#   fidelity   the number of TRAIN-core records a candidate is fitted on: r_min, r_min * eta, ... up to the whole core
#              (r_max); every rung is evaluated on the SAME fixed dev sample (eval_n records), so scores are comparable
#              across rungs; within a rung the members' fits are shared (cached).
#   halving    all candidates at r_min; the best ceil(n / eta) by the design's objective go to the next rung; until
#              one is left, the top rung is reached, or the time budget is spent (checked before every evaluation).
#              Synchronous (a rung finishes before the next starts) -- "ASHA-style", parameters declared and logged.
#   log        one row per candidate and rung: candidate, row, rung, fidelity (train records), dev records, objective,
#              top-1, macro-F1, seconds, promoted; a convergence curve (best objective so far at the highest rung
#              reached, against elapsed time and evaluations).
#   winner     the best candidate at the highest rung reached becomes a NORMAL ROW of a saved design
#              (<name>_winner_v<n>.yml), with the note "chosen from N candidates: expect the test figure to be lower".
#   BBC-CV     optional (Tsamardinos et al. 2018, bootstrap bias-corrected): on the candidates of the last rung with
#              at least two, B bootstraps of the dev records -- the best candidate on the in-bag records, scored on the
#              out-of-bag records; the mean is the bias-corrected estimate of the winner's dev figure.
# The search space itself is saved as a design before the search runs (rows written before anything runs).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

`%|na|%` <- function(a, b) if (is.null(a) || all(is.na(a))) b else a
SEARCH_DEFAULTS <- list(r_min = 5000L, eta = 3L, eval_n = 5000L, time_budget_min = 60, B = 1000L, min_candidates_top = 2L)
SEARCH_EXCLUDED <- c(ensemble_select = "its out-of-fold cross-fit per candidate and rung is too costly for a search",
                     tiebreak = "a negative result (task 13 part B2): registered, in no preset, not searched",
                     `rerank(llm)` = "LLM reranking was left out of part C")

# the layers a row uses must be SEEN in the context (the seen lock would refuse them at run time anyway)
.row_layers_seen <- function(row, cfg) {
  # the layers of the row's layers[...] blocks, plus the titles for every class-text scorer (cosine, BM25, tie-breaker)
  blocks <- unlist(lapply(row$stages, function(s) s$branches), recursive = FALSE)
  lay <- unlist(lapply(blocks, function(b) if (identical(b$id, "layers")) b$layers))
  lay <- unlist(lapply(lay, function(l) DESIGN_LAYER_ALIASES[[l]] %||% l))
  if (any(vapply(blocks, function(b) "class_text" %in% DESIGN_BLOCKS[[b$id]]$uses || identical(b$id, "tiebreak"), TRUE))) lay <- unique(c("titles", lay))
  lay <- sub("^titles\\.(default|second)$", "titles", lay)
  if (!length(lay)) return(TRUE)
  ids <- unlist(lapply(lay, function(l) if (identical(l, "titles")) paste0("titles.", proj_default_variant_key(cfg)) else l))
  all(vapply(ids, function(id) isTRUE(cfg$.layers[[id]]$seen), TRUE))
}
design_search_space <- function(cfg, policy = "research", llm_calls = 0) {
  L <- cfg$.layers %||% list(); seen <- function(id) isTRUE(L[[id]]$seen)
  pos <- intersect(c("notes_includes", "llm_keywords", "llm_typical", "data_terms"), names(L)); pos <- pos[vapply(pos, seen, TRUE)]
  al <- c(notes_includes = "notes", llm_keywords = "llm_keywords", llm_typical = "llm_typical", data_terms = "data_terms")
  lay <- function(x) if (length(x)) sprintf("layers[titles+%s] -> ", paste(al[x], collapse = "+")) else ""
  combos <- c(list(character()), as.list(pos), if (all(c("notes_includes", "llm_keywords", "llm_typical") %in% pos)) list(c("notes_includes", "llm_keywords", "llm_typical")))
  rows <- c("tf-idf", "tf-idf(max over codes)", vapply(combos, function(x) paste0("stemming -> ", lay(x), "tf-idf(max over codes)"), ""),
            if (length(pos)) paste0("stemming -> ", lay(pos[1]), "BM25") else "stemming -> BM25",
            "logreg", "fastText", "kNN",
            "logreg + fastText + kNN -> vote", "logreg + fastText + kNN -> RRF", "logreg + fastText + kNN -> stack", "logreg + fastText + kNN -> rerank(model)",
            "fastText + kNN -> stack", "fastText -> prior_adjust", "logreg + fastText + kNN -> stack -> prior_adjust")
  if ((cfg$language$code %||% "") %in% c("nb", "nn", "no", "nl", "de", "da", "sv")) rows <- c(rows, "split compounds -> stemming -> tf-idf(max over codes)")
  if (identical(policy, "production")) rows <- c(rows, "register -> fastText")
  if (isTRUE(llm_calls > 0) && identical(policy, "production")) rows <- c(rows, "fastText -> RAG (top 10)")
  rows <- unique(rows)
  ok <- vapply(rows, function(t) { r <- design_parse_row(t, policy); isTRUE(r$ok) && all(design_declare(r)$steps$available) && .row_layers_seen(r, cfg) }, TRUE)
  structure(unname(rows[ok]), dropped = unname(rows[!ok]), excluded = SEARCH_EXCLUDED)
}

# the rung schedule: r_min * eta^k, the last rung the whole core
search_rungs <- function(r_min, eta, r_max) { r <- r_min; out <- integer(); while (r < r_max) { out <- c(out, as.integer(r)); r <- r * eta }; c(out, as.integer(r_max)) }

.search_objective <- function(tb, ctx, objective, owner = NULL) {
  v <- tb[true %in% ctx$valid]; m <- as.list(fast_weighted_metrics(v, ctx$valid))
  val <- switch(objective, top1 = m$accuracy, macro_f1 = m$macro_f1,
                coverage95 = design_stage_coverage(v, owner %||% data.table(doc_id = v$doc_id, sid = 1L), ctx$cfg, ctx$docs)$coverage95)
  list(value = val, top1 = m$accuracy, macro_f1 = m$macro_f1)
}

# bootstrap bias-corrected estimate of the best candidate's figure (BBC-CV): hits = records x candidates (0/1 top-1
# hits, or the per-record table for macro-F1 via `metric`)
bbc_estimate <- function(pred_list, truth, valid, objective = "top1", B = 1000L, seed = 1L) {
  ids <- Reduce(intersect, lapply(pred_list, function(p) unique(p$doc_id))); y <- truth$true_code[match(ids, truth$doc_id)]; keep <- y %in% valid; ids <- ids[keep]; y <- y[keep]
  P <- vapply(pred_list, function(p) { t1 <- p[rank == 1L]; x <- t1$code[match(ids, t1$doc_id)]; ifelse(is.na(x), "", x) }, character(length(ids)))
  if (is.null(dim(P))) P <- matrix(P, ncol = length(pred_list))
  f <- function(pr, yy) if (identical(objective, "macro_f1")) .macro_f1_vec(pr, yy, valid) else mean(pr == yy)
  set.seed(seed); n <- length(ids); est <- numeric(B); pick <- integer(B)
  for (b in seq_len(B)) { ib <- sample.int(n, n, replace = TRUE); oob <- setdiff(seq_len(n), ib); if (!length(oob)) { est[b] <- NA; next }
    s <- vapply(seq_len(ncol(P)), function(j) f(P[ib, j], y[ib]), 0); j <- which.max(s); pick[b] <- j; est[b] <- f(P[oob, j], y[oob]) }
  naive <- vapply(seq_len(ncol(P)), function(j) f(P[, j], y), 0)
  list(estimate = mean(est, na.rm = TRUE), ci = unname(stats::quantile(est, c(0.025, 0.975), na.rm = TRUE)), naive_best = max(naive), naive = naive,
       candidates = ncol(P), records = n, B = as.integer(B), picked = as.list(table(names(pred_list)[pick])), method = "BBC-CV (Tsamardinos et al. 2018): best on in-bag, scored out-of-bag")
}

design_search <- function(cfg, root, name, objective = "top1", policy = cfg$policy$information %||% "research", constraints = list(),
                          r_min = SEARCH_DEFAULTS$r_min, eta = SEARCH_DEFAULTS$eta, eval_n = SEARCH_DEFAULTS$eval_n, seed = cfg$run$seed %||% 1L,
                          min_candidates_top = SEARCH_DEFAULTS$min_candidates_top,
                          rows = NULL, bbc = FALSE, B = SEARCH_DEFAULTS$B, ctx = NULL, out_dir = NULL, progress = function(...) invisible(),
                          resume_dir = NULL) {
  cons <- design_constraints(modifyList(list(time_budget_min = SEARCH_DEFAULTS$time_budget_min), constraints))
  cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = 1L))                       # part D rule: deterministic fastText
  if (is.null(ctx)) { progress(DESIGN_LOADING_STAGE, 0, if (is.na(cons$time_budget_min)) NA_real_ else 60 * cons$time_budget_min); job_progress(stage = DESIGN_LOADING_STAGE, progress = 0) }   # task 14 part 0: its own phase in the status box
  ctx <- ctx %||% design_ctx_dev(cfg, root, sample_n = eval_n, seed = seed); ctx$cfg$m3$thread <- 1L; ctx$cfg$policy$information <- policy
  space <- rows %||% design_search_space(ctx$cfg, policy, cons$llm_calls)
  # preregistration: the search space is saved as a design before anything runs
  d <- design_new(ctx$cfg, root, paste0(name, "_search"), paste(space, collapse = "\n"), objective = objective, policy = policy, constraints = cons)
  if (!d$ok) stop("SEARCH: the search space is not a valid design:\n  ", paste(d$errors, collapse = "\n  "), call. = FALSE)
  dfile <- design_save(d, ctx$cfg, root)
  ctx$llm_guard <- design_llm_guard(cons); ctx$llm_budget_calls <- cons$llm_calls
  core_all <- ctx$core; rungs <- search_rungs(min(r_min, nrow(core_all)), eta, nrow(core_all))
  dir <- resume_dir %||% out_dir %||% file.path(root, "runs", "search", ctx$cfg$project$name %||% "project", name, format(Sys.time(), "%Y%m%d_%H%M%S")); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  job_note_run(dir)
  budget_s <- 60 * cons$time_budget_min; t0 <- proc.time()[["elapsed"]]; el <- function() proc.time()[["elapsed"]] - t0
  cand <- data.table(candidate = sprintf("c%02d", seq_along(space)), text = space); alive <- cand$candidate
  log <- list(); curve <- list(); preds <- list(); stopped <- NA_character_; n_eval <- 0L; reached <- 0L; k0 <- 1L; resumed <- NULL
  # resume (task 16 part B): the checkpoint of the last finished rung; the elapsed time counted against the budget is the
  # recorded one plus the new one, so the result equals an uninterrupted search while the budget does not bind
  ck <- file.path(dir, "checkpoint.rds")
  if (!is.null(resume_dir) && file.exists(ck)) { cp <- readRDS(ck)
    if (!identical(cp$space, space) || !identical(cp$rungs, rungs)) stop("SEARCH: ", dir, " is a search of another space or schedule: nothing to resume", call. = FALSE)
    log <- cp$log; curve <- cp$curve; preds <- cp$preds; alive <- cp$alive; n_eval <- cp$n_eval; reached <- cp$reached; k0 <- cp$k + 1L
    t0 <- proc.time()[["elapsed"]] - cp$elapsed; resumed <- list(after_rung = cp$k, elapsed_at_checkpoint = cp$elapsed); unlink(file.path(dir, "ABORTED"))
    cat(sprintf("search resumed after rung %d (%.0f s of the budget counted)\n", cp$k, cp$elapsed)) }
  for (k in if (k0 <= length(rungs)) seq.int(k0, length(rungs)) else integer()) { r <- rungs[k]
    set.seed(seed + k); ctx_r <- ctx; ctx_r$core <- if (r < nrow(core_all)) core_all[sort(sample(.N, r))] else core_all; ctx_r$cache <- new.env()
    res_k <- list(); prev <- if (k > 1L) log[[k - 1L]] else NULL
    for (cid in alive) {
      if (el() >= budget_s) { stopped <- sprintf("time budget (%s min) spent before %s at rung %d", cons$time_budget_min, cid, k); break }
      # D2b (reviewer 2026-11-11): skip a candidate whose projected time (its previous rung x eta) exceeds the remaining
      # budget -- the budget bounds the end, not only the start. The members' fits are shared within a rung, so the
      # FIRST candidate of a rung pays them all: its projection is eta x the previous rung's summed seconds
      if (!is.null(prev)) { first <- !length(res_k); own <- prev[candidate == cid]$seconds
        proj <- eta * if (first) sum(prev[candidate %in% alive]$seconds, na.rm = TRUE) else (own %||% 0)
        if (length(proj) && is.finite(proj) && el() + proj > budget_s) {
          res_k[[cid]] <- data.table(candidate = cid, text = cand$text[cand$candidate == cid], rung = k, fidelity = r, dev_n = nrow(ctx$docs), objective = NA_real_, top1 = NA_real_, macro_f1 = NA_real_,
                                     seconds = 0, error = sprintf("skipped: projected over budget (%.0f s projected, %.0f s left)", proj, budget_s - el()))
          next } }
      txt <- cand$text[cand$candidate == cid]; progress(sprintf("rung %d/%d (%d train records): %s", k, length(rungs), r, txt), el(), budget_s)
      job_progress(stage = sprintf("search rung %d/%d (%d train records): %s", k, length(rungs), r, txt), progress = min(1, el() / budget_s))
      te <- proc.time()[["elapsed"]]
      x <- tryCatch(design_exec_row(design_parse_row(txt, policy), ctx_r, objective = objective), error = function(e) e)
      sec <- proc.time()[["elapsed"]] - te; n_eval <- n_eval + 1L
      if (inherits(x, "error")) { res_k[[cid]] <- data.table(candidate = cid, text = txt, rung = k, fidelity = r, dev_n = nrow(ctx$docs), objective = NA_real_, top1 = NA_real_, macro_f1 = NA_real_,
                                                             seconds = sec, error = substr(conditionMessage(x), 1, 200)); next }
      tb <- build_eval_table(x$pred, ctx$truth, ctx$meta, c(1L, 5L, 10L)); o <- .search_objective(tb, ctx, objective, x$owner)
      res_k[[cid]] <- data.table(candidate = cid, text = txt, rung = k, fidelity = r, dev_n = nrow(ctx$docs), objective = o$value, top1 = o$top1, macro_f1 = o$macro_f1, seconds = sec, error = NA_character_)
      preds[[sprintf("%s@%d", cid, k)]] <- x$pred
      job_test_kill_point(sprintf("search_rung_mid:%d", k))                                   # test hook: killed halfway through a rung
      rk <- rbindlist(res_k); best <- max(rk$objective, na.rm = TRUE)
      curve[[length(curve) + 1L]] <- data.table(evaluations = n_eval, elapsed = el(), rung = k, fidelity = r, best_at_rung = best,
                                                best_at_top_rung_reached = if (k >= reached) best else NA_real_) }
    rk <- rbindlist(res_k, fill = TRUE); if (!nrow(rk)) break
    reached <- k; rk[, promoted := FALSE]
    done <- rk[!is.na(objective)][order(-objective, candidate)]
    # D2b: at least min_candidates_top go on (default 2), so the top rungs stay a comparison and BBC-CV has something to correct
    nxt <- if (k < length(rungs) && is.na(stopped)) head(done$candidate, max(as.integer(min_candidates_top), ceiling(length(alive) / eta), 1L)) else character()
    rk[candidate %in% nxt, promoted := TRUE]
    ne <- sum(!is.na(rk$objective)); rk[, selection := if (ne > 1L) sprintf("selection among %d", ne) else if (ne == 1L) "learning curve (1 candidate): no selection" else "no evaluation"]
    log[[k]] <- rk
    if (!is.na(stopped) || !length(nxt)) break
    alive <- nxt
    saveRDS(list(k = k, space = space, rungs = rungs, log = log, curve = curve, preds = preds, alive = alive, n_eval = n_eval, reached = reached, elapsed = el()), ck) }                                              # a single survivor still climbs to the top rung (its full-fidelity figure)
  lg <- rbindlist(log, fill = TRUE); cv <- rbindlist(curve, fill = TRUE); unlink(ck)
  # reviewer (task 16, decision 4): when the budget bound, a resumed search says it was resumed (its end point may differ)
  resumed_note <- if (!is.null(resumed) && !is.na(stopped)) c(resumed, list(note = "the search was interrupted and resumed; the time budget bound, so its end point may differ from an uninterrupted search")) else NULL
  if (!nrow(lg) || !any(!is.na(lg$objective))) {                              # nothing evaluated (budget, failures): no winner, said so
    sm <- list(name = name, objective = objective, evaluations = n_eval, seconds = el(), stopped = stopped %|na|% "no candidate could be evaluated", search_design = dfile,
               winner = NULL, failures = if (nrow(lg)) lg[!is.na(error), .(candidate, text, rung, error)] else NULL, resumed = resumed_note)
    jsonlite::write_json(sm, file.path(dir, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
    return(list(dir = dir, log = lg, curve = cv, winner = NULL, bbc = NULL, summary = sm)) }
  top <- lg[!is.na(objective)][rung == max(rung)][order(-objective, candidate)]          # the highest rung that was evaluated (skips do not count)
  reached <- max(lg[!is.na(objective)]$rung)
  winner <- top[1]
  arrow::write_parquet(lg, file.path(dir, "log.parquet")); arrow::write_parquet(cv, file.path(dir, "curve.parquet"))
  bb <- NULL
  if (isTRUE(bbc)) { lr <- max(lg[!is.na(objective), .N, by = rung][N >= 2L]$rung, -Inf)
    if (is.finite(lr)) { ids <- lg[rung == lr & !is.na(objective)]$candidate; pl <- stats::setNames(lapply(ids, function(c) preds[[sprintf("%s@%d", c, lr)]]), ids)
      bb <- c(bbc_estimate(pl, ctx$truth, ctx$valid, objective, B = B, seed = seed), list(rung = lr)) } }
  # the winner as a normal row of a saved design
  wd <- design_new(ctx$cfg, root, paste0(name, "_winner"), winner$text, objective = objective, policy = policy, constraints = cons)
  wfile <- if (isTRUE(wd$ok)) design_save(wd, ctx$cfg, root) else NA_character_
  sm <- list(name = name, objective = objective, policy = policy, parameters = list(r_min = r_min, eta = eta, min_candidates_top = as.integer(min_candidates_top), rungs = rungs, eval_n = nrow(ctx$docs), seed = seed, time_budget_min = cons$time_budget_min,
                                                                                    llm_calls = cons$llm_calls, scheduler = "synchronous successive halving (ASHA-style)"),
             space = list(candidates = length(space), rows = space, dropped = attr(space, "dropped") %||% character(), excluded = as.list(attr(space, "excluded") %||% SEARCH_EXCLUDED)),
             search_design = dfile, evaluations = n_eval, seconds = el(), stopped = stopped, highest_rung = reached,
             winner = list(candidate = winner$candidate, text = winner$text, rung = winner$rung, fidelity = winner$fidelity, objective = winner$objective, design = wfile,
                           warning = sprintf("chosen from %d candidates on dev: expect the test figure to be lower", length(space)),
                           excluded = as.list(attr(space, "excluded") %||% SEARCH_EXCLUDED),
                           note = sprintf("the best within the search space; not searched: %s", paste(names(attr(space, "excluded") %||% SEARCH_EXCLUDED), collapse = ", "))),
             bbc = bb, failures = lg[!is.na(error), .(candidate, text, rung, error)], resumed = resumed_note)
  jsonlite::write_json(sm, file.path(dir, "summary.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  list(dir = dir, log = lg, curve = cv, winner = winner, bbc = bb, summary = sm)
}

# ---- the Design tab's background job (task 13 part D4): the automatic search on dev ----------------------------------------
design_search_job <- function(root, name, objective = "top1", policy = "research", time_budget_min = 60, llm_calls = 0, llm_tokens = 0,
                              cfg_path = NULL, cfg = NULL, engine_root = root, resume_dirs = NULL, ...) {   # ...: r_min, eta, rows, eval_n (scripts, tests)
  setwd(engine_root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- cfg %||% load_config(path = cfg_path, root = root); invisible(plugins_load(engine_root))
  job_progress(stage = "automatic search (dev)")
  s <- design_search(cfg, root, name, objective = objective, policy = policy,
                     constraints = list(time_budget_min = as.numeric(time_budget_min), llm_calls = as.numeric(llm_calls), llm_tokens = as.numeric(llm_tokens)), ...,
                     progress = function(stage, el, budget) cat(sprintf("[%5.0fs / %5.0fs] %s\n", el, budget, stage)),
                     resume_dir = Filter(function(x) dir.exists(x) && grepl("/runs/search/", x, fixed = TRUE) && !file.exists(file.path(x, "summary.json")), as.character(resume_dirs %||% character()))[1] %|na|% NULL)
  if (!is.null(s$winner)) cat(sprintf("winner: %s (rung %d, objective %.4f) -> %s\n", s$winner$text, s$winner$rung, s$winner$objective, s$summary$winner$design %||% ""))
  invisible(list(dir = s$dir, winner = s$winner$text %||% NA_character_))
}
