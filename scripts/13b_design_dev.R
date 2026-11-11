# scripts/13b_design_dev.R -- design rows on DEV (task 13 part B): every row fitted by design_exec_row() on the train
# core of the locked splits and evaluated on the dev split (natural class distribution, valid classes), paired,
# class-stratified bootstrap against baseline rows. The test set is not read (no lockbox use). 0 LLM calls (a row that
# needs the LLM is refused by the parser's budget rule and by the executor).
#
#   Rscript scripts/13b_design_dev.R --config config/norway_nace.yml --rows rows.txt --baselines 1,2 [--objective top1]
#       [--policy production] [--sample 10000] [--B 1000] [--oof-core 20000] [--seed 1] [--watch 64,68]
#       [--provider openai --model gpt-4o-mini --llm-calls N --llm-tokens T]   (part C: rows with RAG)
#       [--fixture]                                                           (the synthetic fixture project instead of --config)
#       [--top-logprobs 5] [--rag-score prob|margin|self] [--first N]          (C3: alternatives per position; the confidence
#                                                                             signal of RAG rows; the first N records of the dev sample)
# RAG rows: the estimate is printed before the first call of every RAG step; the design's LLM budget (--llm-calls,
# --llm-tokens; default 0 = estimate only, no call) is checked before every call; answers are cached in cache/llm.
#
# rows.txt: one design row per line (# comments). --baselines: row numbers the others are compared against.
# Coverage@95 is computed with a calibration that is CROSS-FITTED within dev (2 folds by text: isotonic on one half,
# applied to the other), so no dev figure uses a calibration fitted on the same records.
# Output: runs/dev/<id>/ (rows, metrics.json, paired.json, stages.json, notes.json) and a markdown table on stdout.

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); out_root <- root
invisible(plugins_load(getwd()))      # part D3: user-added methods in methods/ (validated on the fixture, cached by file hash)
if ("--fixture" %in% args) { source(file.path(root, "tests", "testthat", "helper-fixture.R")); fx <- fixture_project(); cfg <- fx$cfg; root <- fx$root
} else cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
LIST_PRICE <- list(`gpt-4o-mini` = list(input = 0.15, output = 0.60))          # USD per million tokens, list price as known when written (scripts/12c)
if (!is.null(flag("provider"))) cfg$llm <- modifyList(cfg$llm %||% list(), list(provider = flag("provider"), model = flag("model", "gpt-4o-mini"), max_tokens = 200L, seed = 1L,
                                                                               logprobs = TRUE, top_logprobs = as.integer(flag("top-logprobs", "0")), price_per_mtok = LIST_PRICE[[flag("model", "gpt-4o-mini")]] %||% list(input = NA_real_, output = NA_real_)))
cfg$m3$thread <- as.integer(flag("m3-thread", "1"))      # part D rule: design rows fit fastText with thread = 1 (deterministic); --m3-thread overrides
llm_calls <- as.numeric(flag("llm-calls", "0")); llm_tokens <- as.numeric(flag("llm-tokens", "0"))
objective <- flag("objective", "top1"); policy <- flag("policy", cfg$policy$information %||% "research")
sample_n <- if (identical(flag("sample", "10000"), "full")) NULL else as.integer(flag("sample", "10000")); B <- as.integer(flag("B", "1000"))
rows_txt <- readLines(flag("rows") %||% stop("--rows <file> is required", call. = FALSE)); bl <- as.integer(strsplit(flag("baselines", "1"), ",")[[1]])
p <- design_parse(rows_txt, policy); if (!p$ok) stop("DESIGN: ", paste(unlist(lapply(seq_along(p$rows), function(i) if (length(p$rows[[i]]$errors)) sprintf("row %d (%s): %s", i, p$rows[[i]]$text, p$rows[[i]]$errors))), collapse = "\n"), call. = FALSE)
for (i in seq_along(p$rows)) { d <- design_declare(p$rows[[i]], cfg, root, objective)
  if (length(d$errors)) stop(sprintf("DESIGN: row %d (%s): %s", i, p$rows[[i]]$text, paste(d$errors, collapse = "; ")), call. = FALSE)
  if (d$llm_calls_per_record_max > 0 && is.null(flag("provider"))) stop(sprintf("DESIGN: row %d uses the LLM: name the provider and model (--provider, --model)", i), call. = FALSE) }
uses_llm <- any(vapply(p$rows, function(r) "rag" %in% unlist(lapply(r$stages, function(s) vapply(s$branches, `[[`, "", "id"))), TRUE))
if (uses_llm && llm_calls == 0) cat("LLM budget 0: ESTIMATE ONLY -- RAG steps make no call; their documents count as 'not called (budget)'\n")

run <- start_run(cfg, method = "design_dev", mode = if (is.null(sample_n)) "full" else "sample", label = "dev")
dir <- file.path(out_root, "runs", "dev", run$id); dir.create(dirname(dir), showWarnings = FALSE); file.rename(run$dir, dir); run$dir <- dir
t <- proc.time()[["elapsed"]]; ctx <- design_ctx_dev(cfg, root, sample_n = sample_n, seed = as.integer(flag("seed", cfg$run$seed %||% 1L))); run <- log_stage(run, "context", proc.time()[["elapsed"]] - t)
writeLines(vapply(p$rows, `[[`, "", "text"), file.path(run$dir, "rows.txt"))
ctx$cfg$policy$information <- policy; ctx$rag_score <- flag("rag-score", RAG_DEFAULT_SCORE)
if (!is.null(flag("first"))) { n1 <- as.integer(flag("first")); keep <- head(ctx$docs$doc_id, n1)      # the first N of the sample (in its order): a subset of the full run's records
  ctx$docs <- ctx$docs[doc_id %in% keep]; ctx$truth <- ctx$truth[doc_id %in% keep]; ctx$meta <- ctx$meta[doc_id %in% keep]; cat(sprintf("first %d records of the dev sample\n", length(keep))) }
if (uses_llm) { ctx$pcfg <- llm_resolve(ctx$cfg)
  ctx$llm_guard <- design_llm_guard(design_constraints(list(llm_calls = llm_calls, llm_tokens = llm_tokens)))     # one budget for the whole run
  ctx$llm_budget_calls <- llm_calls; ctx$rag_all_or_nothing <- "--rag-all-or-nothing" %in% args
  ctx$on_rag_estimate <- function(est, plan) cat(sprintf("RAG estimate (before any call): %d prompts, %d cached, %d fresh calls, %.0f + %.0f tokens (%s), list price $%.4f; budget used so far %s calls / %s tokens of %s / %s\n",
    est$prompts, est$cached, est$calls, est$tokens_in, est$tokens_out, est$rule, est$cost_usd %||% NA, ctx$llm_guard$used()[["calls"]], ctx$llm_guard$used()[["tokens"]], llm_calls, llm_tokens)) }
valid <- ctx$valid; dd <- list(); res <- list(); stages <- list(); notes <- list()
cov95 <- function(tb) {                                                           # 2-fold cross-fitted isotonic calibration within dev
  f <- .cv_folds(ctx$cfg, ctx$docs, 2L)[match(tb$doc_id, ctx$docs$doc_id)]; s <- ifelse(is.na(tb$score1), 0, tb$score1); cal <- numeric(nrow(tb))
  for (j in 1:2) { c0 <- fit_calibration(s[f != j], tb$hit1[f != j], "dev"); cal[f == j] <- apply_calibration(c0, s[f == j]) }
  coverage_curve(cal, tb$hit1, tb$weight)$coverage_at_95 }
for (i in seq_along(p$rows)) { r <- p$rows[[i]]; t <- proc.time()[["elapsed"]]; id <- sprintf("row%02d", i)
  oof <- if (any(unlist(lapply(r$stages, function(s) vapply(s$branches, `[[`, "", "id"))) == "ensemble_select"))
    design_oof(r, ctx, folds = 2L, core_n = as.integer(flag("oof-core", "20000")), objective = objective) else NULL
  x <- tryCatch(design_exec_row(r, ctx, objective = objective, oof = oof), error = function(e) { cat(sprintf("row %d FAILED: %s\n", i, conditionMessage(e))); NULL })
  if (is.null(x)) { res[[id]] <- list(row = r$canonical, failed = TRUE); next }
  tb <- build_eval_table(x$pred, ctx$truth, ctx$meta, c(1L, 5L, 10L)); dd[[id]] <- tb
  m <- as.list(fast_weighted_metrics(tb[true %in% valid], valid))
  res[[id]] <- c(list(row = r$text, canonical = r$canonical, seconds = round(proc.time()[["elapsed"]] - t, 1)), m,
                 list(coverage95 = (sc <- design_stage_coverage(tb[true %in% valid], x$owner, ctx$cfg, ctx$docs))$coverage95,     # part D1: per-stage calibration
                      routing = (rt <- design_routing(tb[true %in% valid], sc$calibrated, ctx$cfg, ctx$docs))[c("per_class_thresholds", "global_threshold", "target", "min_n")],
                      coverage95_single_calibration = cov95(tb[true %in% valid]), abstain = mean(is.na(tb$pred1)), acc_seen = tb[seen_in_train == TRUE, mean(hit1)], acc_unseen = tb[seen_in_train == FALSE, mean(hit1)]))
  if (!is.null(x$notes$rag)) { rn <- x$notes$rag
    fb <- build_eval_table(x$pred_fallback %||% x$pred, ctx$truth, ctx$meta, c(1L, 5L, 10L)); mf <- as.list(fast_weighted_metrics(fb[true %in% valid], valid))
    res[[id]]$rag <- list(candidate_recall = rn$candidate_recall, candidates_mean = rn$candidates_mean, examples_mean = rn$examples_mean, outcomes = rn$outcomes,
                          fallback_accuracy = mf$accuracy, fallback_macro_f1 = mf$macro_f1, calls = rn$cost$calls, cache_hits = rn$cost$cache_hits,
                          prompt_tokens = rn$cost$prompt_tokens, completion_tokens = rn$cost$completion_tokens, cost_usd = rn$cost$cost_usd, llm_seconds = rn$cost$seconds,
                          fingerprints = rn$cost$fingerprints$distinct, conf_missing = rn$cost$conf_missing, aborted = rn$cost$aborted, estimate = rn$cost$estimate,
                          model = rn$cost$model, provider = rn$cost$provider, prompt = rn$prompt, policy = rn$policy, contamination = rn$contamination, reference_set = rn$reference_set)
    arrow::write_parquet(rn$per_call, file.path(run$dir, sprintf("calls_%s.parquet", id))); rn$per_call <- NULL; x$notes$rag <- rn
    cat(sprintf("%s  RAG: candidate recall %.4f; outcomes %s; with fallback to the previous step: acc %.4f macroF1 %.4f; %d calls, %d cached, %s + %s tokens, $%.4f, %d fingerprint(s)\n", id, rn$candidate_recall,
                paste(sprintf("%s %d", names(rn$outcomes), unlist(rn$outcomes)), collapse = ", "), mf$accuracy, mf$macro_f1, rn$cost$calls, rn$cost$cache_hits, rn$cost$prompt_tokens, rn$cost$completion_tokens,
                rn$cost$cost_usd %||% NA, rn$cost$fingerprints$distinct)) }
  stages[[id]] <- x$stages; notes[[id]] <- c(x$notes, if (!is.null(oof)) list(oof_dirs = oof$dirs, oof_members = oof$members))
  run <- log_stage(run, id, proc.time()[["elapsed"]] - t)
  cat(sprintf("%s  acc %.4f  macroF1 %.4f  top5 %.4f  cov95 %.4f (per stage; single calibration %.4f)  routed auto %.4f at %.4f (per-class thresholds)  (%.0fs)  %s\n", id, m$accuracy, m$macro_f1, m$top5,
              res[[id]]$coverage95, res[[id]]$coverage95_single_calibration, res[[id]]$routing$per_class_thresholds$coverage, res[[id]]$routing$per_class_thresholds$auto_accuracy %||% NA, res[[id]]$seconds, r$text))
  if (!is.null(x$notes$prior_adjust)) { pa <- x$notes$prior_adjust; cat(sprintf("%s  prior_adjust: alpha %s (%s; per fold %s); TV(predicted, true dev shares) %.4f -> %.4f\n", id, pa$alpha, pa$tuned, paste(pa$alpha_per_fold, collapse = "/"), pa$tv_before, pa$tv_after))
    if (!is.null(pa$sweep)) cat(sprintf("%s  sweep (all dev, %s): %s\n", id, objective, paste(sprintf("%s:%.4f", pa$sweep$alpha, pa$sweep$value), collapse = " "))) } }
# watched classes (--watch 64,68): true and predicted share, recall, and the confusions between them, per row
watch <- strsplit(flag("watch", ""), ",")[[1]]
wb <- if (length(watch)) rbindlist(lapply(names(dd), function(id) { d <- dd[[id]][true %in% valid]
  sh <- rbindlist(lapply(watch, function(k) data.table(row = id, kind = "class", a = k, b = NA_character_, true_share = mean(d$true == k), pred_share = mean(d$pred1 %in% k),
                                                        recall = d[true == k, mean(hit1)], n = d[true == k, .N])))
  pr <- CJ(a = watch, b = watch)[a != b][, `:=`(row = id, kind = "confusion", n = mapply(function(x, y) d[true == x & pred1 %in% y, .N], a, b))]
  rbind(sh, pr, fill = TRUE) })) else NULL
pairs <- rbindlist(lapply(sprintf("row%02d", bl), function(b) rbindlist(lapply(setdiff(names(dd), b), function(id) {
  x <- lapply(c("accuracy", "macro_f1"), function(mt) paired_bootstrap(dd[[id]], dd[[b]], mt, valid, B = B, seed = cfg$bootstrap$seed %||% 1L))
  data.table(row = id, vs = b, metric = c("accuracy", "macro_f1"), diff = sapply(x, `[[`, "estimate"), lo = sapply(x, `[[`, "ci_lo"), hi = sapply(x, `[[`, "ci_hi"), same_sign = sapply(x, `[[`, "share_same_sign")) }))))
jsonlite::write_json(list(objective = objective, policy = policy, watch = if (!is.null(wb)) as.data.frame(wb), n_dev = nrow(ctx$docs), n_core = nrow(ctx$core), sample = sample_n %||% "full", B = B, metrics = res,
                          layers = lapply(ctx$cfg$.layers, function(x) list(version = x$version %||% NA, seen = isTRUE(x$seen)))),
                     file.path(run$dir, "metrics.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
jsonlite::write_json(pairs, file.path(run$dir, "paired.json"), pretty = TRUE, digits = NA)
jsonlite::write_json(lapply(stages, as.data.frame), file.path(run$dir, "stages.json"), pretty = TRUE, digits = NA)
jsonlite::write_json(notes, file.path(run$dir, "notes.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
finish_run(run, list(scope = "dev", n_dev = nrow(ctx$docs)))
cat(sprintf("\ndev n=%d (core n=%d)%s, objective %s, policy %s\n\n", nrow(ctx$docs), nrow(ctx$core), if (is.null(sample_n)) "" else sprintf(" [sample %d]", sample_n), objective, policy))
cat("| row | design row | top-1 | macro-F1 | top-5 | coverage@95 | seconds |\n|---|---|---|---|---|---|---|\n")
for (id in names(res)) { m <- res[[id]]; if (isTRUE(m$failed)) { cat(sprintf("| %s | `%s` | failed | | | | |\n", id, m$row)); next }
  cat(sprintf("| %s | `%s` | %.4f | %.4f | %.4f | %.4f | %.0f |\n", id, m$row, m$accuracy, m$macro_f1, m$top5, m$coverage95, m$seconds)) }
cat("\n| row | vs | metric | difference | 95 % CI | same sign |\n|---|---|---|---|---|---|\n")
for (k in seq_len(nrow(pairs))) cat(sprintf("| %s | %s | %s | %+.4f | [%+.4f, %+.4f] | %.3f |\n", pairs$row[k], pairs$vs[k], pairs$metric[k], pairs$diff[k], pairs$lo[k], pairs$hi[k], pairs$same_sign[k]))
if (!is.null(wb)) { cat("\nwatched classes:\n| row | class | true share | predicted share | recall | n |\n|---|---|---|---|---|---|\n")
  for (k in which(wb$kind == "class")) cat(sprintf("| %s | %s | %.4f | %.4f | %.4f | %d |\n", wb$row[k], wb$a[k], wb$true_share[k], wb$pred_share[k], wb$recall[k], wb$n[k]))
  cat("\n| row | true -> predicted | n |\n|---|---|---|\n"); for (k in which(wb$kind == "confusion")) cat(sprintf("| %s | %s -> %s | %d |\n", wb$row[k], wb$a[k], wb$b[k], wb$n[k])) }
cat("\nnotes (tie-breaker):\n"); for (id in names(notes)) if (!is.null(notes[[id]]$tiebreak)) { x <- notes[[id]]$tiebreak; cat(sprintf("%s: candidates %d, swapped %d, map %s, texts %s, delta %s\n", id, x$candidates, x$swapped, x$layer, paste(x$tiebreak_layers, collapse = "+"), x$delta)) }
rr <- Filter(function(m) !is.null(m$rag), res)
if (length(rr)) { cat(sprintf("\nRAG rows (%s, %s; policy %s; %s):\n| row | candidate recall | top-1 (headline: none/failure = error) | top-1 with fallback to the previous step | calls | tokens in + out | $ | fingerprints |\n|---|---|---|---|---|---|---|---|\n",
                          rr[[1]]$rag$provider, rr[[1]]$rag$model, rr[[1]]$rag$policy, rr[[1]]$rag$contamination))
  for (id in names(rr)) { m <- rr[[id]]; cat(sprintf("| %s | %.4f | %.4f | %.4f | %d (+%d cached) | %s + %s | %.4f | %d |\n", id, m$rag$candidate_recall, m$accuracy, m$rag$fallback_accuracy,
                                                    m$rag$calls, m$rag$cache_hits, m$rag$prompt_tokens, m$rag$completion_tokens, m$rag$cost_usd %||% NA, m$rag$fingerprints)) } }
cat("\nstages (cascades, combiners):\n"); for (id in names(stages)) { s <- stages[[id]]; if (nrow(s) > 1L) cat(id, ":", paste(sprintf("%s/%s share %.3f acc %.3f", s$block, s$role, s$share, s$accuracy), collapse = " | "), "\n") }
cat("run:", run$dir, "\n")
