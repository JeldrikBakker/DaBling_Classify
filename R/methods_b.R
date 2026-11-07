# R/methods_b.R -- the new METHOD building blocks of task 13 part B: register lookup, BM25, kNN on tf-idf.
# Each is a registered method with the output contract (doc_id, code, score, rank) and `declares` (v2 rule 8); options
# come from the design block's arguments via cfg$.block_args (never from the data). All three learn from TRAIN only
# (the reference set, the IDF, the neighbour index); the dev and test documents are only scored.
#   B_register : exact (or fuzzy = token set) lookup of the normalised document text in the labelled reference set;
#                score = share of the most frequent label among the matching reference records; not found -> NA.
#   B_bm25     : Okapi BM25 between the document (query, binary terms) and the class texts (one document per class),
#                IDF from the train documents; k1 = 1.2, b = 0.75 (arguments). Label-free.
#   B_knn      : k nearest train texts by tf-idf cosine (vocabulary + IDF from train; terms in more than `max_df` of the
#                train texts dropped, so the chunked sparse products stay sparse); class score = similarity-weighted
#                label share over the k neighbours. Never document x document on full data: dev/test x train, chunked.
# No side effects at source time.

suppressMessages({library(data.table); library(Matrix); library(text2vec)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.barg <- function(cfg, name, default) { a <- cfg$.block_args; v <- a$named[[name]] %||% NULL; if (is.null(v)) default else type.convert(v, as.is = TRUE) }
.bpos <- function(cfg) cfg$.block_args$positional %||% character()
# the reference key of a text: case- and space-normalised (exact) or the sorted set of its word tokens (fuzzy)
.ref_key <- function(cfg, x, fuzzy = FALSE) {
  loc <- proj_text_locale(cfg); s <- txt_lower(trimws(gsub("\\s+", " ", x)), loc)
  if (!fuzzy) return(s)
  tk <- txt_tokenizer(loc)(gsub("[[:punct:]]+", " ", s)); vapply(tk, function(w) paste(txt_sort(unique(w[nzchar(w)])), collapse = " "), "")
}
.label_dist <- function(keys, labels) { d <- data.table(k = keys, code = labels)[, .N, by = .(k, code)]
  d[, `:=`(share = N / sum(N)), by = k][order(k, -N, code, method = "radix")][, rank := seq_len(.N), by = k][] }

# one text per class from any layer set: the layers composed per code (the max-over-codes composition, which takes any
# seen layer set; a one-vector composition beyond titles is a hierarchy rung and refused), the code texts of a class
# joined. Used by BM25 (a class = one BM25 document) and by the top-2 tie-breaker's texts.
class_texts_joined <- function(cfg, spec) {
  col <- paste0("text_", .rung_key(cfg, spec)); tc <- layer_compose(cfg, modifyList(spec, list(rep = "max_over_codes")))
  tab <- tc[, .(text = paste(get(col)[!is.na(get(col)) & nzchar(get(col))], collapse = " ")), by = .(code = div)]; setnames(tab, "text", col); tab[]
}

# ---- register lookup ----------------------------------------------------------------------------------------------------
.fit_register <- function(train_docs, train_labels, class_text, cfg) {
  fuzzy <- "fuzzy" %in% .bpos(cfg)
  list(exact = .label_dist(.ref_key(cfg, train_docs$text), train_labels),
       fuzzy = if (fuzzy) .label_dist(.ref_key(cfg, train_docs$text, TRUE), train_labels) else NULL, cfg = cfg[c("language", "data")], n_ref = nrow(train_docs))
}
.predict_register <- function(model, docs, top_k = 10L) {
  cfg <- model$cfg; q <- data.table(doc_id = docs$doc_id, k = .ref_key(cfg, docs$text))       # built outside X[Y]: Y is evaluated in X's scope
  hit <- model$exact[rank <= top_k][q, on = "k", allow.cartesian = TRUE, nomatch = NULL]
  if (!is.null(model$fuzzy)) { miss <- docs[!doc_id %in% hit$doc_id]
    if (nrow(miss)) { qf <- data.table(doc_id = miss$doc_id, k = .ref_key(cfg, miss$text, TRUE)); hit <- rbind(hit, model$fuzzy[rank <= top_k][qf, on = "k", allow.cartesian = TRUE, nomatch = NULL]) } }
  out <- hit[, .(doc_id, code, score = share, rank)]
  nf <- setdiff(docs$doc_id, out$doc_id)
  rbind(out, data.table(doc_id = nf, code = NA_character_, score = 0, rank = 1L))[order(match(doc_id, docs$doc_id), rank)]
}
register_method("B_register", "Register lookup (exact / fuzzy over the reference set)", .fit_register, .predict_register, needs_labels = TRUE, needs_llm = FALSE)
declare_methods("B_register", files = c("methods_b.R", "text_locale.R"), packages = "data.table")

# ---- BM25 against the class texts --------------------------------------------------------------------------------------
.fit_bm25 <- function(train_docs, train_labels, class_text, cfg) {
  spec <- cfg$.block_spec %||% list(rep = "one_vector", tok = "word", key = "default", layers = "titles")
  # one text per class: the row's layers composed per code (the max-over-codes composition, which takes any layer set),
  # the code texts of a class joined -- a BM25 "document" is the class
  key <- .rung_key(cfg, spec); col <- paste0("text_", key)
  tab <- if (!is.null(cfg$.layers)) class_texts_joined(cfg, spec) else class_text
  ctext <- tab[[col]]; codes <- tab$code
  keep <- codes %in% (cfg$.valid_div %||% codes); ctext <- ctext[keep]; codes <- codes[keep]
  tok <- if (identical(spec$tok, "stem")) .stem_tok(cfg) else txt_tokenizer(proj_text_locale(cfg))
  sw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg, key)), error = function(e) character()); sw <- if (length(sw)) unique(unlist(tok(paste(sw, collapse = " ")))) else character()
  it <- itoken(c(train_docs$text, ctext), tokenizer = tok, progressbar = FALSE)
  vz <- vocab_vectorizer(prune_vocabulary(create_vocabulary(it, stopwords = sw), vocab_term_max = as.integer(cfg$m1$max_terms %||% 50000L)))
  Dtr <- create_dtm(itoken(train_docs$text, tokenizer = tok, progressbar = FALSE), vz)
  N <- nrow(Dtr); df <- Matrix::colSums(Dtr > 0); idf <- log(1 + (N - df + 0.5) / (df + 0.5))         # BM25 IDF from the TRAIN documents
  C <- create_dtm(itoken(ctext, tokenizer = tok, progressbar = FALSE), vz); len <- Matrix::rowSums(C); avg <- mean(len)
  k1 <- as.numeric(.barg(cfg, "k1", 1.2)); b <- as.numeric(.barg(cfg, "b", 0.75))
  Ct <- as(C, "TsparseMatrix"); den <- Ct@x + k1 * (1 - b + b * len[Ct@i + 1L] / avg)
  W <- Matrix::sparseMatrix(i = Ct@i + 1L, j = Ct@j + 1L, x = idf[Ct@j + 1L] * Ct@x * (k1 + 1) / den, dims = dim(C))
  list(vz = vz, tok = tok, W = W, codes = codes, k1 = k1, b = b)
}
.predict_bm25 <- function(model, docs, top_k = 10L) {
  Q <- create_dtm(itoken(docs$text, tokenizer = model$tok, progressbar = FALSE), model$vz); Q@x[] <- 1      # query terms, binary
  .topk_contract(as.matrix(Q %*% Matrix::t(model$W)), docs$doc_id, model$codes, top_k)
}
register_method("B_bm25", "BM25 against the class texts", .fit_bm25, .predict_bm25, needs_labels = FALSE, needs_llm = FALSE)
declare_methods("B_bm25", files = c("methods_b.R", "method_tfidf_cosine.R", "layers.R"), packages = c("text2vec", "Matrix", "stopwords", "SnowballC"))

# ---- kNN on tf-idf (train index, chunked) --------------------------------------------------------------------------------
.fit_knn <- function(train_docs, train_labels, class_text, cfg) {
  tok <- if ("stem" %in% (cfg$.block_spec$tok %||% "")) .stem_tok(cfg) else txt_tokenizer(proj_text_locale(cfg))
  u <- .label_dist(.ref_key(cfg, train_docs$text), train_labels)                       # unique train texts with their label shares
  uk <- unique(u$k); ut <- train_docs$text[match(uk, .ref_key(cfg, train_docs$text))]
  sw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg)), error = function(e) character())
  it <- itoken(ut, tokenizer = tok, progressbar = FALSE)
  # terms in more than max_df of the train texts are dropped so the chunked products stay sparse; on a small index
  # (< 2,000 texts) nothing is dropped
  mdf <- as.numeric(.barg(cfg, "max_df", if (length(uk) < 2000L) 1 else 0.05))
  vz <- vocab_vectorizer(prune_vocabulary(create_vocabulary(it, stopwords = sw), doc_proportion_max = mdf, term_count_min = if (length(uk) < 2000L) 1L else 2L))
  tfidf <- TfIdf$new(); X <- .l2_rows(fit_transform(create_dtm(it, vz), tfidf))
  codes <- txt_sort(unique(train_labels)); P <- Matrix::sparseMatrix(i = match(u$k, uk), j = match(u$code, codes), x = u$share, dims = c(length(uk), length(codes)))
  list(vz = vz, tok = tok, tfidf = tfidf, X = Matrix::t(X), P = P, codes = codes, k = as.integer(.barg(cfg, "k", 10L)), chunk = as.integer(.barg(cfg, "chunk", 250L)), n_index = length(uk), max_df = mdf)
}
.predict_knn <- function(model, docs, top_k = 10L) {
  A <- .l2_rows(transform(create_dtm(itoken(docs$text, tokenizer = model$tok, progressbar = FALSE), model$vz), model$tfidf))
  n <- nrow(A); S <- matrix(0, n, length(model$codes)); k <- model$k
  for (s in seq(1L, n, by = model$chunk)) { r <- s:min(n, s + model$chunk - 1L)
    M <- as(A[r, , drop = FALSE] %*% model$X, "TsparseMatrix")                       # chunk x train texts, sparse
    if (!length(M@x)) next
    d <- data.table(i = M@i + 1L, j = M@j + 1L, x = M@x)[order(i, -x, j, method = "radix")][, .SD[seq_len(min(.N, k))], by = i]
    W <- Matrix::sparseMatrix(i = d$i, j = d$j, x = d$x, dims = c(length(r), nrow(model$P)))
    Sc <- as.matrix(W %*% model$P); tot <- rowSums(Sc); tot[tot == 0] <- 1; S[r, ] <- Sc / tot }
  .topk_contract(S, docs$doc_id, model$codes, top_k)
}
register_method("B_knn", "kNN on tf-idf (train index, chunked)", .fit_knn, .predict_knn, needs_labels = TRUE, needs_llm = FALSE)
declare_methods("B_knn", files = c("methods_b.R", "method_tfidf_cosine.R"), packages = c("text2vec", "Matrix", "stopwords"))
