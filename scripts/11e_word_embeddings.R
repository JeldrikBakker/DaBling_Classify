# scripts/11e_word_embeddings.R -- the word embeddings for the relatedness weights (task 11 part C2), and the re-fetch of
# embeddings that were cached rounded (4 decimals, part B). Approved by the reviewer (2026-10-25): ~35 calls, ~182k tokens.
#
#   Rscript scripts/11e_word_embeddings.R --config config/norway_nace.yml --model text-embedding-3-small \
#       [--key-env OPENAI_API_KEY] [--batch 512] [--max-calls 40] [--go]
#
# 1. Re-fetch: every cache entry of the model whose vector is rounded is fetched again; the new vector is compared with the
#    rounded one (max |difference|; identical API output differs by at most 5e-5 after rounding to 4 decimals) and stored
#    at full precision. This measures the provider's reproducibility.
# 2. Words: the surface words of all layers of the project that are not yet cached are embedded.
# Without --go: a dry run with the counts. Calls and tokens are the API's own counts. The key is never read here.

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
model <- flag("model", "text-embedding-3-small"); batch <- as.integer(flag("batch", "512")); max_calls <- as.integer(flag("max-calls", "40"))
cfg$llm$provider <- "openai"; cfg$llm$embedding_model <- model; cfg$llm[["openai"]] <- list(api_key_env = flag("key-env", "OPENAI_API_KEY"))
model_id <- paste("openai", model, sep = ":"); cache <- "cache/llm/embed"
key <- function(s) digest::digest(paste("embed", model_id, s, sep = "\x1f"), algo = "sha1", serialize = FALSE)

# 1. rounded entries: every stored vector without the full-precision marker (all entries cached before part C2)
fs <- list.files(cache, pattern = "\\.json$", full.names = TRUE)
old <- lapply(fs, function(f) jsonlite::read_json(f, simplifyVector = TRUE)); old <- Filter(function(x) identical(x$model, model_id), old)
rounded <- Filter(function(x) !identical(x$precision, "full"), old)
# 2. words of all layers not in the cache at all
ids <- c(paste0("titles.", proj_default_variant_key(cfg)), "notes_includes", "notes_excludes", "llm_keywords", "llm_typical", "llm_excluded")
words <- relatedness_words(cfg, unlist(lapply(ids, function(id) { x <- layer_load_stored(cfg, root, id); if (is.null(x)) character() else x$content$text })))
cached <- vapply(words, function(w) file.exists(file.path(cache, paste0(key(w), ".json"))), TRUE)
new <- words[!cached]
n_calls <- ceiling(length(rounded) / batch) + ceiling(length(new) / batch)
cat(sprintf("rounded entries to re-fetch: %d | words: %d unique, %d cached, %d new | calls: %d (batch %d) | est. tokens: %d (3 chars/token, words only)\n",
            length(rounded), length(words), sum(cached), length(new), n_calls, batch, ceiling(sum(nchar(new)) / 3)))
if (n_calls > max_calls) stop(sprintf("%d calls exceed --max-calls %d: not started", n_calls, max_calls))
if (!"--go" %in% args) { cat("dry run: add --go\n"); quit(save = "no") }

calls <- 0L; tokens <- 0; t0 <- Sys.time()
# 1. re-fetch and compare
rt <- vapply(rounded, `[[`, "", "text"); diffs <- numeric(length(rt))
for (b in split(seq_along(rt), ceiling(seq_along(rt) / batch))) {
  r <- llm_embed(cfg, rt[b]); calls <- calls + 1L; tokens <- tokens + as.numeric(r$metrics$prompt_tokens %||% NA)
  for (j in seq_along(b)) { i <- b[j]; v <- r$embeddings[j, ]; diffs[i] <- max(abs(v - rounded[[i]]$embedding))
    .embed_put(cache, key(rt[i]), list(model = model_id, text = rt[i], embedding = v)) } }
refetch <- list(entries = length(rt), calls = calls, tokens = tokens, max_abs_diff = max(diffs), within_1e4 = sum(diffs <= 1e-4),
                within_5e5 = sum(diffs <= 5e-5 + 1e-12), quantiles = as.list(stats::quantile(diffs, c(0.5, 0.9, 0.99, 1))))
cat(sprintf("re-fetch: %d entries, %d calls, %s tokens | max |new - rounded| = %.2e | within 1e-4: %d of %d | within 5e-5 (identical up to rounding): %d\n",
            length(rt), calls, format(tokens), max(diffs), sum(diffs <= 1e-4), length(rt), refetch$within_5e5))
# 2. new words
c0 <- calls; k0 <- tokens
for (b in split(seq_along(new), ceiling(seq_along(new) / batch))) {
  r <- llm_embed(cfg, new[b]); calls <- calls + 1L; tokens <- tokens + as.numeric(r$metrics$prompt_tokens %||% NA)
  for (j in seq_along(b)) .embed_put(cache, key(new[b[j]]), list(model = model_id, text = new[b[j]], embedding = r$embeddings[j, ])) }
cat(sprintf("words: %d new, %d calls, %s tokens | total: %d calls, %s tokens, %.0f s\n", length(new), calls - c0, format(tokens - k0), calls, format(tokens),
            as.numeric(difftime(Sys.time(), t0, units = "secs"))))
dir.create("runs/dev", showWarnings = FALSE, recursive = TRUE)
jsonlite::write_json(list(model = model_id, refetch = refetch, words = list(unique = length(words), new = length(new), calls = calls - c0, tokens = tokens - k0),
                          total = list(calls = calls, tokens = tokens), at = format(Sys.time(), "%Y-%m-%d %H:%M:%S")),
                     file.path("runs/dev", paste0(format(Sys.time(), "%Y%m%d_%H%M%S"), "_word_embeddings.json")), auto_unbox = TRUE, pretty = TRUE, digits = NA)
