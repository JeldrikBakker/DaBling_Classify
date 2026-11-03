# R/layers_embed.R -- the EMBEDDINGS layer (task 11 part B).
#
# A class concept vector is the embedding of the class description (the class's seen positive class text: titles and,
# when present and seen, the includes notes). Use (a) here: CONTRASTIVE keyword selection -- for every class the
# candidate terms are its data terms (train core only, R/data_terms.R); each candidate is embedded and scored
# cos(term, own class) - max over other classes cos(term, other class); the top n_terms with a positive score form the
# layer's text. Use (b), the kNN/centroid method, comes in task 13 and reads the stored class vectors.
#
# Calls go through the provider chosen in Settings (llm_embed) and a content-addressed cache under cache/llm/embed/
# (key: provider + model + text); the cost record counts calls, tokens, seconds and the cache share. Every batch of
# real calls needs the reviewer's approval with a token estimate first (task-11 budget: <= 1,500 calls for Norway):
# the layer is only built by an explicit call (layers_embed_build), never by the harness, which reads the stored
# version. Offline tests use embed_fake(): a deterministic hashed character-trigram embedding, no network.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

EMBED_DEFAULTS <- list(candidates = 50L, n_terms = 15L, batch = 64L)

# deterministic offline embedding: hashed character trigrams (word-boundary padded), L2-normalised
embed_fake <- function(dim = 64L) function(texts) {
  v <- t(vapply(texts, function(s) { s <- paste0(" ", tolower(s), " "); n <- nchar(s); x <- numeric(dim)
    if (n >= 3L) for (g in substring(s, 1:(n - 2L), 3:n)) { h <- strtoi(substr(digest::digest(g, algo = "md5", serialize = FALSE), 1, 7), 16L); x[h %% dim + 1L] <- x[h %% dim + 1L] + 1 }
    x / max(sqrt(sum(x^2)), 1e-12) }, numeric(dim)))
  list(embeddings = unname(v), metrics = list(provider = "fake", model = sprintf("fake-trigram-%d", dim), prompt_tokens = sum(lengths(strsplit(texts, "\\s+")))))
}
# the provider from Settings (Ollama /api/embed or the OpenAI-compatible path; external only where the project allows it)
embed_provider <- function(cfg) function(texts) llm_embed(cfg, texts)

# cached embedding of a character vector: one row per text; cost = fresh calls only (a cached rerun makes 0 calls)
embed_cached <- function(texts, embed_fn, model_id, cache_dir = "cache/llm/embed", batch = EMBED_DEFAULTS$batch) {
  u <- unique(texts); key <- vapply(u, function(s) digest::digest(paste("embed", model_id, s, sep = "\x1f"), algo = "sha1", serialize = FALSE), "")
  vec <- vector("list", length(u)); for (i in seq_along(u)) { h <- cache_get(cache_dir, key[i]); if (!is.null(h)) vec[[i]] <- unlist(h$embedding) }
  miss <- which(vapply(vec, is.null, TRUE)); calls <- 0L; tokens <- 0; t0 <- Sys.time()
  for (b in split(miss, ceiling(seq_along(miss) / batch))) {
    r <- embed_fn(u[b]); calls <- calls + 1L; tokens <- tokens + (as.numeric(r$metrics$prompt_tokens %||% NA))
    for (j in seq_along(b)) { .embed_put(cache_dir, key[b[j]], list(model = model_id, text = u[b[j]], embedding = r$embeddings[j, ]))
      vec[[b[j]]] <- unlist(cache_get(cache_dir, key[b[j]])$embedding) }        # the stored values: a fresh run equals a cached rerun
  }
  M <- do.call(rbind, vec)[match(texts, u), , drop = FALSE]
  list(M = M, cost = list(calls = calls, tokens = tokens, seconds = as.numeric(difftime(Sys.time(), t0, units = "secs")),
                          cache_share = if (length(u)) 1 - length(miss) / length(u) else NA_real_, failures = 0L, inputs = length(u)))
}

# embeddings are stored at full precision (jsonlite's default would keep 4 decimals; part C2 found this)
.embed_put <- function(cache_dir, key, obj) {
  dir.create(cache_dir, showWarnings = FALSE, recursive = TRUE); p <- file.path(cache_dir, paste0(key, ".json")); tmp <- paste0(p, ".tmp")
  obj$precision <- "full"                                  # entries without this marker were cached rounded (before part C2)
  jsonlite::write_json(obj, tmp, auto_unbox = TRUE, null = "null", digits = NA); file.rename(tmp, p); invisible(p)
}
.l2 <- function(M) M / pmax(sqrt(rowSums(M^2)), 1e-12)

# the class concept text: the class's seen positive descriptions (titles; includes notes when present and seen);
# the project's non-classes (proj_exclude) are left out: they are no concept, so they are never the "other" class of
# the contrastive selection, never a relatedness target and never a semantic-search hit
embed_concepts <- function(cfg, layers) {
  key <- proj_default_variant_key(cfg); ti <- layers[[paste0("titles.", key)]]
  if (is.null(ti) || !isTRUE(ti$seen)) stop("LAYER LOCK: the titles layer must be seen before class concepts are embedded", call. = FALSE)
  d <- copy(ti$content); inc <- layers$notes_includes
  if (!is.null(inc) && isTRUE(inc$seen)) d[, inc := inc$content$text[match(code, inc$content$code)]] else d[, inc := NA_character_]
  d <- d[, .(text = paste(unique(c(text[!is.na(text) & nzchar(text)], inc[!is.na(inc) & nzchar(inc)])), collapse = ". ")), by = .(class = div)][txt_order(class)]
  d[!proj_non_class(cfg, class)]                          # task 13 part 0: a non-class ("00") gets no concept vector
}

# build the layer from the data-terms scores (train core) -- the ONLY place that makes embedding calls
layers_embed_build <- function(cfg, layers, scores, embed_fn, model_id, opts = modifyList(EMBED_DEFAULTS, cfg$enrich$embeddings %||% list()),
                               dt_opts = data_terms_opts(cfg), cache_dir = "cache/llm/embed") {
  con <- embed_concepts(cfg, layers)
  cand <- scores[z >= dt_opts$min_z & class_docs >= dt_opts$min_class_docs][order(class, -z, term, method = "radix")][, head(.SD, as.integer(opts$candidates)), by = class]
  cand <- cand[class %in% con$class]
  ec <- embed_cached(con$text, embed_fn, model_id, cache_dir, opts$batch); et <- embed_cached(unique(cand$term), embed_fn, model_id, cache_dir, opts$batch)
  C <- .l2(ec$M); Tm <- .l2(et$M); S <- Tm %*% t(C)                         # terms x classes cosine
  rownames(S) <- unique(cand$term); colnames(S) <- con$class
  cand[, own := S[cbind(match(term, rownames(S)), match(class, colnames(S)))]]
  cand[, other := vapply(seq_len(.N), function(i) { s <- S[term[i], ]; max(s[names(s) != class[i]], -Inf) }, 0)]
  cand[, contrast := own - other]
  sel <- cand[contrast > 0][order(class, -contrast, term, method = "radix")][, rank := seq_len(.N), by = class][rank <= as.integer(opts$n_terms)]
  base <- unique(layers[[paste0("titles.", proj_default_variant_key(cfg))]]$content[, .(code, div)])
  txt <- sel[, .(text = paste(term, collapse = " ")), by = class]; base[, text := txt$text[match(div, txt$class)]][is.na(text), text := ""]
  cost <- list(calls = ec$cost$calls + et$cost$calls, tokens = sum(c(ec$cost$tokens, et$cost$tokens), na.rm = TRUE),
               seconds = ec$cost$seconds + et$cost$seconds, cache_share = 1 - (ec$cost$inputs * (1 - ec$cost$cache_share) + et$cost$inputs * (1 - et$cost$cache_share)) / (ec$cost$inputs + et$cost$inputs),
               failures = 0L, inputs = ec$cost$inputs + et$cost$inputs)
  x <- .layer("embeddings", "embeddings", proj_default_variant_key(cfg), base,
              list(type = "embeddings: contrastive keyword selection", model = model_id, candidates = "data terms (train core)", opts = opts),
              cost, declares = list(files = c("layers.R", "data_terms.R", "layers_embed.R"), packages = c("data.table", "digest", "httr2")))
  x$vectors <- data.table(class = con$class, C); x$selection <- sel; x
}

# estimate before any real call (what the reviewer approves): inputs not in the cache, calls and tokens
embed_estimate <- function(cfg, layers, scores, model_id, opts = modifyList(EMBED_DEFAULTS, cfg$enrich$embeddings %||% list()),
                           dt_opts = data_terms_opts(cfg), cache_dir = "cache/llm/embed") {
  con <- embed_concepts(cfg, layers)
  cand <- scores[z >= dt_opts$min_z & class_docs >= dt_opts$min_class_docs][order(class, -z, term, method = "radix")][, head(.SD, as.integer(opts$candidates)), by = class]
  miss <- function(u) u[!vapply(u, function(s) file.exists(file.path(cache_dir, paste0(digest::digest(paste("embed", model_id, s, sep = "\x1f"), algo = "sha1", serialize = FALSE), ".json"))), TRUE)]
  uc <- unique(con$text); ut <- unique(cand[class %in% con$class]$term); mc <- miss(uc); mt <- miss(ut)
  # two batched passes (class concepts, candidate terms), as layers_embed_build; ~4 characters per token (an estimate)
  list(inputs = length(uc) + length(ut), cached = length(uc) + length(ut) - length(mc) - length(mt),
       calls = ceiling(length(mc) / opts$batch) + ceiling(length(mt) / opts$batch), tokens_est = sum(ceiling(nchar(c(mc, mt)) / 4)))
}
