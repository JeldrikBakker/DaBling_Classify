# scripts/13d_design_search.R -- automatic search on DEV (task 13 part D2; R/design_search.R).
#
#   Rscript scripts/13d_design_search.R --config config/norway_nace.yml --name nor_search [--objective top1] [--policy research]
#       [--r-min 5000] [--eta 3] [--eval-n 5000] [--time-budget 60] [--bbc] [--B 1000] [--seed 1]
#       [--llm-calls 0 --llm-tokens 0 --provider openai --model gpt-4o-mini]   (RAG rows are searched only with an LLM budget > 0)
#
# Successive halving (ASHA-style, synchronous): all candidates fitted on r-min train-core records, the best 1/eta to the next
# rung (eta times more records), until one is left, the whole core is reached or the time budget (minutes) is spent;
# every rung scored on the same eval-n dev records. The space is saved as a design before the search runs; the winner is
# saved as a design row. Output: runs/search/<project>/<name>/<id>/ (log.parquet, curve.parquet, summary.json).
# The test set is not read. fastText with thread = 1 (part D rule).
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
invisible(plugins_load(getwd()))      # part D3: user-added methods in methods/ (validated on the fixture, cached by file hash)
if (!is.null(flag("provider"))) cfg$llm <- modifyList(cfg$llm %||% list(), list(provider = flag("provider"), model = flag("model", "gpt-4o-mini"), max_tokens = 200L, seed = 1L,
                                                                               logprobs = TRUE, top_logprobs = 5L))
s <- design_search(cfg, root, flag("name") %||% stop("--name is required", call. = FALSE), objective = flag("objective", "top1"),
                   policy = flag("policy", cfg$policy$information %||% "research"),
                   constraints = list(time_budget_min = as.numeric(flag("time-budget", "60")), llm_calls = as.numeric(flag("llm-calls", "0")), llm_tokens = as.numeric(flag("llm-tokens", "0"))),
                   r_min = as.integer(flag("r-min", "5000")), eta = as.integer(flag("eta", "3")), eval_n = as.integer(flag("eval-n", "5000")), seed = as.integer(flag("seed", "1")),
                   bbc = "--bbc" %in% args, B = as.integer(flag("B", "1000")), min_candidates_top = as.integer(flag("min-candidates-top", "2")),
                   progress = function(stage, el, budget) cat(sprintf("[%5.0fs / %5.0fs] %s\n", el, budget, stage)))
sm <- s$summary
cat(sprintf("\nsearch %s: %d candidates, %d evaluations, %.0f s, highest rung %s, rungs %s, eta %d, dev records %d%s\n", sm$name, sm$space$candidates %||% NA, sm$evaluations, sm$seconds,
            sm$highest_rung %||% NA, paste(sm$parameters$rungs, collapse = "/"), sm$parameters$eta %||% NA, sm$parameters$eval_n %||% NA, if (is.null(sm$stopped) || is.na(sm$stopped)) "" else paste0("; STOPPED: ", sm$stopped)))
cat("\n| rung | train records | candidate | design row | objective | top-1 | macro-F1 | seconds | promoted | rung is |\n|---|---|---|---|---|---|---|---|---|---|\n")
for (k in seq_len(nrow(s$log))) with(s$log[k], cat(sprintf("| %d | %d | %s | `%s` | %s | %s | %s | %.0f | %s | %s |\n", rung, fidelity, candidate, text,
                                                       if (is.na(objective)) paste("failed:", substr(error, 1, 60)) else sprintf("%.4f", objective), if (is.na(top1)) "" else sprintf("%.4f", top1),
                                                       if (is.na(macro_f1)) "" else sprintf("%.4f", macro_f1), seconds, if (isTRUE(promoted)) "yes" else "", selection %||% "")))
if (!is.null(s$winner)) cat(sprintf("\nwinner: %s `%s` (rung %d, %d train records, objective %.4f) -> %s\n%s\n", s$winner$candidate, s$winner$text, s$winner$rung, s$winner$fidelity, s$winner$objective,
                                    sm$winner$design, paste0(sm$winner$warning, "\n", sm$winner$note)))
if (!is.null(s$bbc)) cat(sprintf("BBC-CV on rung %d (%d candidates, %d records, B = %d): %.4f [%.4f, %.4f]; naive best %.4f\n", s$bbc$rung, s$bbc$candidates, s$bbc$records, s$bbc$B,
                                 s$bbc$estimate, s$bbc$ci[1], s$bbc$ci[2], s$bbc$naive_best))
cat("search design (saved before the run):", sm$search_design, "\nrun:", s$dir, "\n")
