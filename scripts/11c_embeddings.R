# scripts/11c_embeddings.R -- build the EMBEDDINGS layer for a project (task 11 part B, item 8).
#
# Every real call needs the reviewer's approval with a token estimate first. The script estimates (cache-aware), refuses
# when the estimate exceeds --max-calls, and only with --go makes the calls. The provider, the embedding model and the
# key's environment variable come from the arguments (the key itself is never read here, printed or stored); the
# project's external-LLM policy is enforced by the provider layer (llm.external_allowed).
#
#   Rscript scripts/11c_embeddings.R --config config/norway_nace.yml --provider openai --model text-embedding-3-small \
#       --key-env OPENAI_API_KEY --max-calls 100 [--batch 128] [--go]
#
# Writes the layer as a new stored version (unseen) via Apply layers; prints calls, tokens, seconds and cache share.

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
provider <- flag("provider", "ollama"); model <- flag("model"); max_calls <- as.integer(flag("max-calls", "100"))
if (is.null(model)) stop("--model is required")
cfg$llm$provider <- provider; cfg$llm$embedding_model <- model
if (provider == "openai") cfg$llm[["openai"]] <- list(api_key_env = flag("key-env", "OPENAI_API_KEY"))   # [[ ]]: no partial match on openai_compat
cfg$enrich$embeddings$batch <- as.integer(flag("batch", "128"))

ct <- build_class_text(cfg, train_path = proj_path(root, cfg$paths$train), out_path = tempfile(fileext = ".parquet"))
L <- layers_attach(cfg, root, layers_build(cfg, root, ct))
tc <- layer_train_core(cfg, root); sc <- data_terms_scores(cfg, tc$docs, tc$labels)
model_id <- paste(provider, model, sep = ":")
est <- embed_estimate(cfg, L, sc, model_id)
cat(sprintf("estimate: %d inputs, %d cached, %d calls, ~%d tokens (4 chars/token)\n", est$inputs, est$cached, est$calls, est$tokens_est))
if (est$calls > max_calls) stop(sprintf("estimate %d calls exceeds --max-calls %d: not started", est$calls, max_calls))
if (!"--go" %in% args) { cat("dry run: add --go to make the calls\n"); quit(save = "no") }

x <- layers_embed_build(cfg, L, sc, embed_provider(cfg), model_id)
cat(sprintf("embeddings: calls %d, tokens %s, %.1f s, cache share %.3f, inputs %d\n", x$cost$calls, format(x$cost$tokens), x$cost$seconds, x$cost$cache_share, x$cost$inputs))
w <- layers_write_project(cfg, root, ct = ct, extra = list(embeddings = x))
cat(sprintf("stored: embeddings v%s (seen = %s); classes with selected terms: %d of %d\n", w$embeddings$version, isTRUE(w$embeddings$inspection$seen),
            uniqueN(x$selection$class), nrow(x$vectors)))
