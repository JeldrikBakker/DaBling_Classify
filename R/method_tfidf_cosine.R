# R/method_tfidf_cosine.R -- M1: plain TF-IDF cosine between documents and class texts.
# Ported from the base R/utils_vectorize.R with the two fixes from CLAUDE.md:
#  (1) vocabulary + IDF are fitted on TRAIN documents + class texts ONLY, then applied to
#      any documents scored (dev/test) -- never fitted on evaluation documents;
#  (2) the doc x class scoring is vectorised (no row-by-row data.table build). The
#      document-term matrix stays sparse; only the small doc x class score matrix is dense.
# needs_labels = FALSE, needs_llm = FALSE. Class language (nb/en) is set per registered id.
# No side effects at source time.

suppressMessages({library(text2vec); library(Matrix); library(data.table); library(stopwords)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.l2_rows <- function(m) {
  rs <- sqrt(Matrix::rowSums(m^2)); rs[rs == 0] <- 1
  Matrix::Diagonal(x = 1 / rs) %*% m
}

# Class-text variant is selected by KEY (from the project config), not a hard-wired nb/en switch:
# the class-text column is text_<variant_key> and the stopword language comes from proj_stopwords().
.cosine_fit <- function(train_docs, class_text, cfg, variant_key = proj_default_variant_key(cfg)) {
  ctext <- class_text[[paste0("text_", variant_key)]]
  codes <- class_text$code
  keep <- codes %in% (cfg$.valid_div %||% codes)     # drop excluded divisions (e.g. 00)
  ctext <- ctext[keep]; codes <- codes[keep]

  stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg, variant_key)), error = function(e) character())
  # FIX (1): fit vocabulary + IDF on train documents + class texts only
  tok <- txt_tokenizer(proj_text_locale(cfg))
  it_fit <- itoken(c(train_docs$text, ctext), tokenizer = tok, progressbar = FALSE)
  vocab <- prune_vocabulary(create_vocabulary(it_fit, stopwords = stopw),
                            vocab_term_max = as.integer(cfg$m1$max_terms %||% 50000L))
  vectorizer <- vocab_vectorizer(vocab)
  tfidf <- TfIdf$new()
  # fit IDF on the same train+class corpus
  fit_transform(create_dtm(it_fit, vectorizer), tfidf)
  # class matrix, L2-normalised
  Bc <- .l2_rows(transform(create_dtm(
          itoken(ctext, tokenizer = tok, progressbar = FALSE), vectorizer), tfidf))
  list(vectorizer = vectorizer, tfidf = tfidf, class_codes = codes, B = Bc, tok = tok,
       variant_key = variant_key, vocab_size = nrow(vocab))
}

# Shared: turn an n x C dense score matrix (columns labelled by `codes`) into the ranked
# (doc_id, code, score, rank) contract; all-zero rows -> a single NA prediction.
.topk_contract <- function(S, ids, codes, top_k) {
  S <- canonicalise_scores(S)                                  # D-C2: top-k is chosen on noise-free scores
  n <- nrow(S); k <- min(as.integer(top_k), ncol(S))
  ord <- apply(S, 1L, function(r) order(r, decreasing = TRUE)[seq_len(k)])  # k x n
  rows <- rep(seq_len(n), each = k); cols <- as.vector(ord)
  out <- data.table(doc_id = rep(ids, each = k), code = codes[cols],
                    score = S[cbind(rows, cols)], rank = rep(seq_len(k), times = n))
  best <- S[cbind(seq_len(n), max.col(S, ties.method = "first"))]
  zero <- ids[best <= 0]
  if (length(zero)) out <- rbind(out[!doc_id %in% zero],
                                 data.table(doc_id = zero, code = NA_character_, score = 0, rank = 1L))
  out[]
}

.cosine_predict <- function(model, docs, top_k = 10L) {
  A <- .l2_rows(transform(create_dtm(
         itoken(docs$text, tokenizer = model$tok %||% txt_word_tokenizer, progressbar = FALSE),
         model$vectorizer), model$tfidf))
  S <- as.matrix(A %*% Matrix::t(model$B))          # n x C dense (C ~ 83); DTM stays sparse
  .topk_contract(S, docs$doc_id, model$class_codes, top_k)
}

# A Snowball-stemming tokenizer factory: lower-case, word_tokenizer, then stem every token.
# Used for the stemmed variant (M1_stem_maxcode). The Snowball algorithm is defined on
# lower-cased input, so case-folding is part of the stemming step (this is the one difference
# from the case-sensitive M1_nb_maxcode: lexical normalisation = lower-case + stem). Passing it
# as `tok` to the maxcode fit/predict normalises the document text AND the code titles
# identically (they share the vocabulary), so case and morphology (singular/plural, compounds)
# no longer block a match. word_tokenizer is the default (case-sensitive, no stemming).
.stem_tokenizer <- function(lang, locale = TXT_DEFAULT_LOCALE) {
  tk <- txt_tokenizer(locale)
  function(x) lapply(tk(txt_lower(x, locale)), function(w) SnowballC::wordStem(w, language = lang))
}
# the stemming tokenizer for a project (language.stemmer); word_tokenizer when no stemmer configured.
.stem_tok <- function(cfg) { s <- proj_stemmer(cfg); if (is.null(s)) txt_tokenizer(proj_text_locale(cfg)) else .stem_tokenizer(s, proj_text_locale(cfg)) }

# ---- M1_nb_maxcode: vectorise the individual four-digit code (NACE group) titles in the SAME tf-idf space;
#      a document's score for a division = max cosine over the codes within that division.
#      Class-code titles come from cfg$.class_codes (set by the harness). No labels, no LLM.
#      `tok` is the tokenizer (word_tokenizer by default; a stemming tokenizer for the
#      stemmed variant); it is applied identically to documents, code titles and stopwords.
.cosine_maxcode_fit <- function(train_docs, class_text, cfg, variant_key = proj_default_variant_key(cfg),
                                tok = txt_tokenizer(proj_text_locale(cfg)), codes = cfg$.class_codes) {
  cc <- codes
  if (is.null(cc)) stop("maxcode method requires a code-title table (cfg$.class_codes / .class_codes_notes)")
  ctext <- cc[[paste0("text_", variant_key)]]
  div   <- cc$div
  keep  <- !is.na(ctext) & nzchar(ctext) & div %in% (cfg$.valid_div %||% div)
  ctext <- ctext[keep]; div <- div[keep]
  stopw_raw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg, variant_key)), error = function(e) character())
  # put the stopword list through the SAME tokenizer so it matches the (possibly stemmed) tokens
  stopw <- if (length(stopw_raw)) unique(unlist(tok(paste(stopw_raw, collapse = " ")))) else character()
  # vocabulary + IDF on train documents + the four-digit code (NACE group) titles only
  it_fit <- itoken(c(train_docs$text, ctext), tokenizer = tok, progressbar = FALSE)
  vocab  <- prune_vocabulary(create_vocabulary(it_fit, stopwords = stopw),
                             vocab_term_max = as.integer(cfg$m1$max_terms %||% 50000L))
  vectorizer <- vocab_vectorizer(vocab)
  tfidf <- TfIdf$new(); fit_transform(create_dtm(it_fit, vectorizer), tfidf)
  Bcode <- .l2_rows(transform(create_dtm(
             itoken(ctext, tokenizer = tok, progressbar = FALSE), vectorizer), tfidf))
  list(vectorizer = vectorizer, tfidf = tfidf, code_div = div, B = Bcode, tok = tok,
       variant_key = variant_key, vocab_size = nrow(vocab), n_codes = length(div))
}

.cosine_maxcode_predict <- function(model, docs, top_k = 10L) {
  tok <- model$tok %||% txt_word_tokenizer
  A <- .l2_rows(transform(create_dtm(
         itoken(docs$text, tokenizer = tok, progressbar = FALSE),
         model$vectorizer), model$tfidf))
  Scode <- as.matrix(A %*% Matrix::t(model$B))       # n x (#codes) dense; DTM stays sparse
  div <- model$code_div; udiv <- txt_sort(unique(div))
  # collapse code columns to divisions by row-wise max within each division
  S <- vapply(udiv, function(dv) {
    cols <- which(div == dv)
    if (length(cols) == 1L) Scode[, cols] else Reduce(pmax, asplit(Scode[, cols, drop = FALSE], 2L))
  }, numeric(nrow(Scode)))
  if (is.null(dim(S))) S <- matrix(S, nrow = nrow(Scode))
  .topk_contract(S, docs$doc_id, udiv, top_k)
}

# Registered variants differ only in the class-text variant used. The variant KEYS and the stemmer
# come from the project config: the default variant (proj_default_variant_key) is the main class text,
# the second configured variant is the "alternate-language" one (M1_en for Norway). The method IDS
# keep their historical nb/en suffixes (runs and tests key on the id); the LOGIC is config-driven.
register_method("M1_nb", "Title similarity (TF-IDF cosine)",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg)),
                .cosine_predict, needs_labels = FALSE, needs_llm = FALSE)
register_method("M1_en", "Title similarity, English titles",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_fit(train_docs, class_text, cfg, proj_class_variant_keys(cfg)[2]),
                .cosine_predict, needs_labels = FALSE, needs_llm = FALSE)
register_method("M1_nb_maxcode", "Title similarity, per code",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg)),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
register_method("M1_stem_maxcode", "+ stemming",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg), tok = .stem_tok(cfg)),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
# M1_notes_maxcode: as M1_stem_maxcode, but each code title is enriched with its official notes
# (full = includes + excludes, ancestor-filled); from cfg$.class_codes_notes (the notes provider).
register_method("M1_notes_maxcode", "+ official notes (includes and excludes)",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg),
                                      tok = .stem_tok(cfg), codes = cfg$.class_codes_notes),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
# M1_notes_incl_maxcode: as M1_notes_maxcode, but only the INCLUDES part of the notes (the excludes
# text is dropped -- it must not get positive weight).
register_method("M1_notes_incl_maxcode", "+ official notes (includes only)",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg),
                                      tok = .stem_tok(cfg), codes = cfg$.class_codes_notes_incl),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
# M2a: LLM-enriched class side (division-side enrichment, no per-record LLM at predict time).
# M2a_kw   = code title + keywords;  M2a_full = code title + includes-notes + keywords +
# typical_descriptions (D-B12(4): never the excludes text nor the LLM `excluded` field).
register_method("M2a_kw_maxcode", "+ LLM keywords",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg),
                                      tok = .stem_tok(cfg), codes = cfg$.class_codes_m2a_kw),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
register_method("M2a_full_maxcode", "+ LLM keywords, notes and examples",
                function(train_docs, train_labels, class_text, cfg)
                  .cosine_maxcode_fit(train_docs, class_text, cfg, proj_default_variant_key(cfg),
                                      tok = .stem_tok(cfg), codes = cfg$.class_codes_m2a_full),
                .cosine_maxcode_predict, needs_labels = FALSE, needs_llm = FALSE)
declare_methods(c("M1_nb", "M1_en", "M1_nb_maxcode", "M1_stem_maxcode", "M1_notes_maxcode", "M1_notes_incl_maxcode",
                  "M2a_kw_maxcode", "M2a_full_maxcode"),
                files = "method_tfidf_cosine.R", packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi"))
