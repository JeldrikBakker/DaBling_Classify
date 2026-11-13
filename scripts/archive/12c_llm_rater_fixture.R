#!/usr/bin/env Rscript
# scripts/archive/12c_llm_rater_fixture.R -- the LLM as an extra rater on the SYNTHETIC FIXTURE (task 12 part C; budget <= 50
# calls, with the reviewer's approval after the estimate). Never on real data in task 12.
#   Rscript scripts/archive/12c_llm_rater_fixture.R                      estimate only: 0 calls
#   Rscript scripts/archive/12c_llm_rater_fixture.R --run --max-calls 50  the calls (cache first; a rerun is free)
# Options: --provider openai --model gpt-4o-mini (default; reviewer's choice after gpt-4.1-nano returned 404 deprecated) | --sample <units> (the batch size, default 50)
# The fixture project is built in a temporary folder (the test helper). The two coders are SIMULATED and say so:
# coder_01 gives the register label of the unit's records (majority), coder_02 the same with 20 % replaced by another
# fixture class (seed 12) -- they exist only to exercise agreement and the LLM-coder comparison; the meaningful number
# is the LLM against the register label. The summary (estimate, cost record, report) is written to runs/llm_rater/.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- normalizePath(".", mustWork = TRUE)
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root)); source(file.path(root, "tests", "testthat", "helper-fixture.R"))
.fixture_code_root <- function() root
n_units <- as.integer(opt("--sample", 50L)); max_calls <- as.integer(opt("--max-calls", 50L)); do_run <- "--run" %in% args
if (max_calls > 50L) stop("task 12 budget: at most 50 calls on the fixture", call. = FALSE)

# list prices in USD per million tokens as known when written (not read from the API); NA for any other model
LIST_PRICE <- list(`gpt-4o-mini` = list(input = 0.15, output = 0.60), `gpt-4.1-mini` = list(input = 0.40, output = 1.60), `gpt-4.1-nano` = list(input = 0.10, output = 0.40))
p <- fixture_project(); cfg <- p$cfg; cfg$.root <- p$root; cfg$labels$coders <- list("coder_01", "coder_02")
cfg$llm <- modifyList(cfg$llm, list(provider = opt("--provider", "openai"), model = opt("--model", "gpt-4o-mini"), max_tokens = 200L, seed = 1L,
                                    price_per_mtok = LIST_PRICE[[opt("--model", "gpt-4o-mini")]] %||% list(input = NA_real_, output = NA_real_)))
r <- suppressMessages(run_benchmark(cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE))
pth <- intake_save_config(cfg, "fx", root = p$root); cfg <- load_config(path = pth, root = p$root); cfg$.root <- p$root
b <- batch_from_spec(cfg, p$root, list(purpose = "audit", design = "stratified", source = r$run_dir, size = n_units, min_per_class = 1L,
                                       coders = c("coder_01", "coder_02"), overlap = 1, by = "script 12c", seed = 12L))
# simulated coders (see the header)
tl <- as.data.table(units_build(cfg, proj_read_records(cfg, file.path(p$root, "test.parquet")))$labels)
reg <- tl[order(-n)][, .(code = code[1]), by = unit_id]; cls <- unique(reg$code); set.seed(12)
for (u in unique(b$assignments$unit_id)) { c1 <- reg$code[match(u, reg$unit_id)]
  c2 <- if (stats::runif(1) < 0.2) sample(setdiff(cls, c1), 1) else c1
  label_write(cfg, p$root, b, u, "coder_01", "coded", label = c1, via = "typed"); label_write(cfg, p$root, b, u, "coder_02", "coded", label = c2, via = "typed") }

pc <- llm_resolve(cfg); plan <- llm_rater_plan(cfg, p$root, b, pc); est <- llm_rater_estimate(cfg, plan, max_calls, pc)
# an example identical to the text itself (an exact train duplicate of a test text) makes the task a lookup: counted
est$examples_identical <- sum(vapply(seq_len(nrow(plan)), function(i) grepl(sprintf("- \"%s\" ->", plan$text[i]), plan$user[i], fixed = TRUE), TRUE))
cat(sprintf("fixture batch %s: %d overlap units | estimate: %d in the cache, %d fresh calls (budget %d), ~%d input + %d output tokens with %s/%s, list price $%.4f\n",
            b$manifest$id, est$units, est$cached, est$calls, max_calls, est$tokens_in, est$tokens_out, pc$provider, pc$model, est$cost_usd))
cat(sprintf("units whose own text is among the retrieved train examples: %d of %d\n", est$examples_identical, nrow(plan)))
# near-duplicates the rule does not catch: an example that CONTAINS the unit's whole text (after normalisation)
loc <- proj_text_locale(cfg); nn <- function(x) proj_normalise_text(x, loc)
est$examples_containing <- sum(vapply(seq_len(nrow(plan)), function(i) { ex <- regmatches(plan$user[i], gregexpr('- "[^"]*" ->', plan$user[i]))[[1]]
  any(grepl(nn(plan$text[i]), nn(gsub('^- "|" ->$', "", ex)), fixed = TRUE)) }, TRUE))
cat(sprintf("units with a retrieved example that contains their whole text (near-duplicate): %d of %d\n", est$examples_containing, nrow(plan)))
out <- file.path(root, "runs", "llm_rater", format(Sys.time(), "%Y%m%d_%H%M%S")); dir.create(out, recursive = TRUE)
jsonlite::write_json(list(estimate = est, batch = b$manifest$id, units = n_units, prompt = RATER_PROMPT, run = do_run), file.path(out, "estimate.json"), auto_unbox = TRUE, pretty = TRUE)
writeLines(c(plan$system[1], "----", plan$user[1]), file.path(out, "example_prompt.txt"))
if (!do_run) { cat("estimate only (0 calls); --run to call\n"); quit(save = "no") }

key <- llm_key_status(pc); if (!isTRUE(key$found)) stop("no API key in the environment", call. = FALSE)
res <- llm_rater_run(cfg, p$root, b, max_calls, pc, plan = plan, by = "script 12c")
rep <- llm_rater_report(cfg, p$root, b$manifest$id)
l <- labels_read(cfg, p$root, batch = b$manifest$id, coder = llm_rater_id(pc))[, .(unit_id, llm = .outcome(status, label_target))]
vs_reg <- merge(l, reg[, .(unit_id, register = proj_target(cfg, code))], by = "unit_id")
k <- res$cost
if (!is.na(k$aborted)) cat(sprintf("ABORTED after %d call(s): %s; %d units not rated\n", k$calls, k$aborted, k$not_rated_aborted))
cat(sprintf("calls %d, cache hits %d, labels %d, invalid %d, not rated (budget) %d, tokens %d + %d, %.1f s\n", k$calls, k$cache_hits, k$labels_written, k$invalid, k$not_rated_budget,
            as.integer(k$prompt_tokens), as.integer(k$completion_tokens), k$seconds))
cat(sprintf("LLM vs register label: %d of %d agree (%.1f%%); 'none': %d\n", sum(vs_reg$llm == vs_reg$register), nrow(vs_reg), 100 * mean(vs_reg$llm == vs_reg$register), sum(vs_reg$llm == "<cannot_code>")))
hum <- labels_read(cfg, p$root, batch = b$manifest$id)[!startsWith(coder, "llm:")][, .(unit_id, coder, human = .outcome(status, label_target))]
cr <- merge(hum, reg[, .(unit_id, register = proj_target(cfg, code))], by = "unit_id")[, .(units = .N, agree = mean(human == register)), by = coder]
cat("coders vs register label (coder_01 IS the register label by construction):\n"); print(cr)
cat("LLM vs coders (blind):\n"); print(rep$coders); cat("coder vs coder:\n"); print(rep$coder_coder$pairs)
jsonlite::write_json(list(cost = k, invalid = res$invalid, llm_vs_register = list(units = nrow(vs_reg), agree = sum(vs_reg$llm == vs_reg$register)),
                          llm_vs_coders = rep$coders, coder_coder = rep$coder_coder$pairs, coders_vs_register = cr, alpha = rep$coder_coder$alpha, note = "coders simulated (see script header)"),
                     file.path(out, "result.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
fwrite(merge(vs_reg, plan[, .(unit_id, text)], by = "unit_id"), file.path(out, "llm_vs_register.csv"))
