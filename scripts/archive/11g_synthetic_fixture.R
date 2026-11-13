# scripts/archive/11g_synthetic_fixture.R -- synthetic examples on the FIXTURE (task 11 part D, item 15). Approved by the reviewer
# (2026-10-25): OpenAI gpt-4.1-nano, ~8 calls; the fixture project allows external providers ("synthetic test fixture,
# no real data"). Only class descriptions of the synthetic mini-NACE fixture are sent.
#
#   Rscript scripts/archive/11g_synthetic_fixture.R [--n 10] [--max-calls 10] [--go]
#
# Without --go: the estimate (calls, tokens). With --go: one call per class (cache first), de-duplication against all
# real fixture texts (train and test), and a summary under runs/dev/<id>_synthetic.json with every kept and dropped
# example; the layer is unusable until coder review (task 12).

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
source(file.path("tests", "testthat", "helper-fixture.R"))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
n <- as.integer(flag("n", "10")); max_calls <- as.integer(flag("max-calls", "10"))
p <- fixture_project(); cfg <- p$cfg
cfg$llm$provider <- "openai"; cfg$llm$model <- "gpt-4.1-nano"; cfg$llm[["openai"]] <- list(api_key_env = "OPENAI_API_KEY"); cfg$llm$max_tokens <- 1200L
ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
L <- layers_attach(cfg, p$root, layers_build(cfg, p$root, ct)); desc <- synth_class_descriptions(cfg, L)
cache <- file.path(getwd(), "cache", "llm")
est <- synth_estimate(cfg, getwd(), desc, n, cache_dir = cache)
cat(sprintf("fixture classes: %d (%s) | cached %d | calls %d | est. tokens %d (3 chars/token + %d x 25 output) | model %s\n",
            est$classes, paste(desc$class, collapse = ","), est$cached, est$calls, est$tokens_est, n, est$model))
if (est$calls > max_calls) stop(sprintf("%d calls exceed --max-calls %d", est$calls, max_calls))
if (!"--go" %in% args) { cat("dry run: add --go\n"); quit(save = "no") }
g <- synth_generate(cfg, getwd(), desc, n, cache_dir = cache)
dd <- synth_dedup(cfg, p$root, g$examples)
cat(sprintf("calls %d, tokens %s (API), %.1f s, failures %d | generated %d, leakage train %d, test %d, duplicates %d, kept %d\n",
            g$cost$calls, format(g$cost$tokens), g$cost$seconds, g$cost$failures, dd$counts$generated, dd$counts$leakage_train, dd$counts$leakage_test, dd$counts$duplicates, dd$counts$kept))
x <- synth_layer(cfg, g, dd)
dir.create("runs/dev", showWarnings = FALSE, recursive = TRUE); f <- file.path("runs/dev", paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_synthetic_fixture.json"))
jsonlite::write_json(list(model = g$model, provider = g$provider, prompt = g$prompt, cost = g$cost, dedup = dd$counts, review = x$review,
                          descriptions = desc, kept = dd$kept, dropped = dd$dropped), f, auto_unbox = TRUE, pretty = TRUE, digits = NA)
print(dd$kept[, .(class, text = substr(text, 1, 90))], nrows = 200); if (nrow(dd$dropped)) { cat("dropped (leakage):\n"); print(dd$dropped) }
cat("summary:", f, "\n")
