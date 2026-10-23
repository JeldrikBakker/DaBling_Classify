# R/weighting.R -- GRADED WEIGHTS in the composition (task 11 part C2).
#
# A word's membership of a class is graded, not hard (reviewer, part C): instead of dropping, down-weighting or assigning
# shared words, every word occurrence in a class description gets a weight per (word, class). The class matrix of a
# max-over-codes rung is then built from weighted counts: per layer part, the counts of the code text are multiplied by
# the layer weight lambda_l and by W[class, term], summed over the parts, and transformed with the rung's tf-idf (fitted,
# as always, on train + the composed class texts). Without weighting the old path is used unchanged (ladder byte-identical).
#
#   class_idf    -- label-free and embedding-free: a word that occurs in k class descriptions counts with 1/f(k),
#                   f = "k" or "sqrt"; k is counted over the classes' texts of the weighted layers (stemmed terms).
#   relatedness  -- label-free: r(w, c) = softmax over classes of cos(embedding(w), concept(c)) / T, the concept vector
#                   being the embedding of the class DESCRIPTION (titles + includes notes, as in the embeddings layer --
#                   never labelled examples); T is a run parameter. Surface words are embedded (lower-case, unstemmed);
#                   a stemmed term takes the max over its surface words. Embeddings come from the cache only: the harness
#                   never makes a call (a missing word stops the run with the count; build the cache with the approved
#                   script first). A word without an embedding (no letters) gets the uniform 1/C.
#   layer weights -- lambda per layer (spec$layer_weights); a negative-evidence layer may enter as POSITIVE text only
#                   with an explicit weight < 1 (reviewer, part C2: excludes as a low-weight positive layer).
# No side effects at source time.

suppressMessages({library(data.table); library(Matrix)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

CLASS_IDF_F <- list(k = function(k) k, sqrt = function(k) sqrt(k))

# an embed function that only reads the cache (the harness never calls a provider)
embed_cache_only <- function(model_id) function(texts) stop(sprintf("EMBED: %d word(s) not in the embedding cache for %s (e.g. '%s'); build it first with the approved script",
                                                                  length(texts), model_id, texts[1]), call. = FALSE)

# the weight function a rung's fit uses: function(vectorizer, tok, keep) -> sparse counts (kept code rows x vocabulary)
.weighting_counts <- function(cfg, spec, parts, div, layers) {
  lw <- spec$layer_weights %||% list(); wt <- spec$weighting
  function(vectorizer, tok, keep) {
    dtm <- lapply(parts, function(p) create_dtm(itoken(p[keep], tokenizer = tok, progressbar = FALSE), vectorizer))
    dv <- div[keep]; cls <- txt_sort(unique(dv)); ci <- match(dv, cls)
    W <- NULL
    if (!is.null(wt)) {
      wl <- intersect(wt$layers %||% names(parts), names(parts))
      W <- switch(wt$kind,
        class_idf = { pres <- Reduce(`+`, lapply(dtm[wl], function(m) (m > 0) * 1)); P <- Matrix::sparseMatrix(i = ci, j = seq_along(ci), x = 1, dims = c(length(cls), length(ci)))
                      k <- Matrix::colSums((P %*% pres) > 0); f <- CLASS_IDF_F[[wt$f %||% "sqrt"]]
                      if (is.null(f)) stop("WEIGHTING: class_idf f must be one of ", paste(names(CLASS_IDF_F), collapse = ", "), call. = FALSE)
                      w <- ifelse(k > 0, 1 / f(pmax(k, 1)), 1); matrix(w, nrow = length(cls), ncol = length(w), byrow = TRUE) },
        relatedness = .relatedness_W(cfg, wt, parts[wl], keep, dv, cls, colnames(dtm[[1]]), tok, layers),
        stop("WEIGHTING: unknown kind '", wt$kind, "'", call. = FALSE))
      dimnames(W) <- list(cls, colnames(dtm[[1]]))
    }
    out <- NULL
    for (id in names(dtm)) { m <- dtm[[id]]; lam <- as.numeric(lw[[id]] %||% 1)
      if (!is.null(W) && id %in% (wt$layers %||% names(parts))) { tm <- as(m, "TsparseMatrix"); tm@x <- tm@x * W[cbind(ci[tm@i + 1L], tm@j + 1L)]; m <- as(tm, "CsparseMatrix") }
      m <- lam * m; out <- if (is.null(out)) m else out + m }
    out
  }
}

# relatedness weights: classes x vocabulary terms
.relatedness_W <- function(cfg, wt, parts, keep, dv, cls, terms, tok, layers) {
  model_id <- wt$model_id %||% cfg$enrich$embeddings$model_id
  if (is.null(model_id)) stop("WEIGHTING: relatedness needs an embedding model id (enrich.embeddings.model_id)", call. = FALSE)
  T <- as.numeric(wt$temperature %||% 0.05); efn <- wt$embed_fn %||% embed_cache_only(model_id); cache <- wt$cache_dir %||% "cache/llm/embed"
  con <- embed_concepts(cfg, layers); con <- con[class %in% cls]
  words <- relatedness_words(cfg, unlist(lapply(parts, `[`, keep)))
  C <- .l2(embed_cached(con$text, efn, model_id, cache)$M); E <- .l2(embed_cached(words, efn, model_id, cache)$M)
  S <- (E %*% t(C)) / T; S <- exp(S - apply(S, 1, max)); R <- S / rowSums(S)          # words x classes, rows sum to 1
  colnames(R) <- con$class
  st <- vapply(tok(words), function(s) if (length(s)) s[1] else NA_character_, "")
  W <- matrix(1 / length(cls), nrow = length(cls), ncol = length(terms), dimnames = list(cls, terms))
  ok <- !is.na(st) & st %in% terms
  if (any(ok)) { Rk <- R[ok, , drop = FALSE]                                          # a stem takes the max over its surface words
    d <- data.table(s = rep(st[ok], ncol(Rk)), c = rep(colnames(Rk), each = nrow(Rk)), v = as.vector(Rk))[, .(v = max(v)), by = .(s, c)]
    W[cbind(match(d$c, cls), match(d$s, terms))] <- d$v }
  W
}

# the surface words embedded for relatedness: lower-case word tokens with at least one letter, length >= 2
relatedness_words <- function(cfg, text) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc)
  w <- unique(unlist(lapply(tk(txt_lower(text[!is.na(text)], loc)), function(v) v[nchar(v) >= 2L & grepl("\\p{L}", v, perl = TRUE)])))
  w[order(w, method = "radix")]
}
