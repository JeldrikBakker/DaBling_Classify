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
                                tok = txt_tokenizer(proj_text_locale(cfg)), codes = cfg$.class_codes, term_factor = NULL, weigh = NULL) {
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
  Bcode <- if (is.null(weigh)) .l2_rows(transform(create_dtm(
             itoken(ctext, tokenizer = tok, progressbar = FALSE), vectorizer), tfidf))
           else .l2_rows(transform(weigh(vectorizer, tok, keep), tfidf))    # part C2: weighted per-layer counts (R/weighting.R)
  # overlap resolution (task 11 part C): down-weighted words scale their (tokenized) columns, then rows are re-normalised
  if (length(term_factor)) {
    tt <- tok(names(term_factor)); f <- rep(unname(term_factor), lengths(tt)); tt <- unlist(tt)
    cf <- tapply(f, tt, min); j <- match(names(cf), colnames(Bcode)); ok <- !is.na(j)
    w <- rep(1, ncol(Bcode)); w[j[ok]] <- cf[ok]; Bcode <- .l2_rows(Bcode %*% Matrix::Diagonal(x = w))
  }
  # negative evidence (task 11 part B): the codes' negative texts in the SAME space (vocabulary and IDF from train +
  # positive texts only, so weight 0 is the positive rung exactly); a code without negative text has a zero row
  Bneg <- if (!is.null(cc$neg_text)) .l2_rows(transform(create_dtm(
             itoken(cc$neg_text[keep], tokenizer = tok, progressbar = FALSE), vectorizer), tfidf)) else NULL
  list(vectorizer = vectorizer, tfidf = tfidf, code_div = div, B = Bcode, tok = tok,
       variant_key = variant_key, vocab_size = nrow(vocab), n_codes = length(div), Bneg = Bneg)
}

.cosine_maxcode_predict <- function(model, docs, top_k = 10L) {
  tok <- model$tok %||% txt_word_tokenizer
  A <- .l2_rows(transform(create_dtm(
         itoken(docs$text, tokenizer = tok, progressbar = FALSE),
         model$vectorizer), model$tfidf))
  Scode <- as.matrix(A %*% Matrix::t(model$B))       # n x (#codes) dense; DTM stays sparse
  if (!is.null(model$Bneg)) Scode <- Scode - (model$neg_w %||% 1) * as.matrix(A %*% Matrix::t(model$Bneg))   # subtracted similarity
  div <- model$code_div; udiv <- txt_sort(unique(div))
  # collapse code columns to divisions by row-wise max within each division
  S <- vapply(udiv, function(dv) {
    cols <- which(div == dv)
    if (length(cols) == 1L) Scode[, cols] else Reduce(pmax, asplit(Scode[, cols, drop = FALSE], 2L))
  }, numeric(nrow(Scode)))
  if (is.null(dim(S))) S <- matrix(S, nrow = nrow(Scode))
  .topk_contract(S, docs$doc_id, udiv, top_k)
}

# ---- hierarchy-weighted one vector per class (task 11 part B): class vector = L2( sum_l w_l * L2(tf-idf(level text)) );
#      vocabulary + IDF on train documents + all level texts; predicted with .cosine_predict
.cosine_hier_fit <- function(train_docs, levels, w, cfg, variant_key = proj_default_variant_key(cfg)) {
  codes <- txt_sort(unique(unlist(lapply(levels, `[[`, "code"))))
  codes <- codes[codes %in% (cfg$.valid_div %||% codes)]
  texts <- lapply(levels, function(d) { v <- d$text[match(codes, d$code)]; v[is.na(v)] <- ""; v })
  stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg, variant_key)), error = function(e) character())
  tok <- txt_tokenizer(proj_text_locale(cfg))
  it_fit <- itoken(c(train_docs$text, unlist(texts)), tokenizer = tok, progressbar = FALSE)
  vocab <- prune_vocabulary(create_vocabulary(it_fit, stopwords = stopw), vocab_term_max = as.integer(cfg$m1$max_terms %||% 50000L))
  vectorizer <- vocab_vectorizer(vocab); tfidf <- TfIdf$new(); fit_transform(create_dtm(it_fit, vectorizer), tfidf)
  B <- Reduce(`+`, Map(function(tx, wl) wl * .l2_rows(transform(create_dtm(itoken(tx, tokenizer = tok, progressbar = FALSE), vectorizer), tfidf)), texts, w))
  list(vectorizer = vectorizer, tfidf = tfidf, class_codes = codes, B = .l2_rows(B), tok = tok, variant_key = variant_key,
       vocab_size = nrow(vocab), hier_weights = w)
}

# Registered variants differ only in the class-text variant used. The variant KEYS and the stemmer
# come from the project config: the default variant (proj_default_variant_key) is the main class text,
# the second configured variant is the "alternate-language" one (M1_en for Norway). The method IDS
# keep their historical nb/en suffixes (runs and tests key on the id); the LOGIC is config-driven.
# The task-05 ladder as RUNGS over layers (task 11 part A): each id is a composition of seen layers (R/layers.R LADDER):
# representation (one vector per class / max over codes), tokenizer (word / stem) and the layers in a fixed order.
# The ids and their behaviour are those of task 05; the class texts now come from layer_compose().
LADDER_LABELS <- c(M1_nb = "Title similarity (TF-IDF cosine)", M1_en = "Title similarity, English titles",
                   M1_nb_maxcode = "Title similarity, per code", M1_stem_maxcode = "+ stemming",
                   M1_notes_maxcode = "+ official notes (includes and excludes)", M1_notes_incl_maxcode = "+ official notes (includes only)",
                   M2a_kw_maxcode = "+ LLM keywords", M2a_full_maxcode = "+ LLM keywords, notes and examples")
for (.id in names(LADDER)) register_layer_method(.id, LADDER_LABELS[[.id]], LADDER[[.id]])
RUNGS_B_LABELS <- c(M1_dt_maxcode = "+ data terms", M1_notes_incl_dt_maxcode = "+ notes (includes) + data terms",
                    M1_notes_incl_neg_maxcode = "+ notes (includes), excludes as negative evidence",
                    M2a_full_neg_maxcode = "LLM full, excludes (notes + LLM) as negative evidence", M1_emb_maxcode = "+ embedding-selected keywords",
                    M1_nb_hier_equal = "Title similarity, hierarchy weights equal", M1_nb_hier_123 = "Title similarity, hierarchy weights 1-2-3",
                    M1_nb_hier_248 = "Title similarity, hierarchy weights 2-4-8")
for (.id in names(RUNGS_B)) register_layer_method(.id, RUNGS_B_LABELS[[.id]], RUNGS_B[[.id]])
RUNGS_C2_LABELS <- c(M1_notes_incl_excl10_maxcode = "+ notes, excludes as positive text (weight 0.10)", M1_notes_incl_excl25_maxcode = "+ notes, excludes as positive text (weight 0.25)",
                     M1_notes_incl_excl50_maxcode = "+ notes, excludes as positive text (weight 0.50)", M1_notes_incl_cidf_maxcode = "+ notes (includes), class-level IDF (1/sqrt k)",
                     M2a_kw_cidf_sqrt_maxcode = "+ LLM keywords, class-level IDF (1/sqrt k)", M2a_kw_cidf_k_maxcode = "+ LLM keywords, class-level IDF (1/k)",
                     M2a_full_cidf_sqrt_maxcode = "LLM full, class-level IDF (1/sqrt k)", M2a_kw_rel_maxcode = "+ LLM keywords, graded relatedness weights", M1_notes_incl_rel_maxcode = "+ notes (includes), graded relatedness weights",
                     M2a_full_rel_maxcode = "LLM full, graded relatedness weights")
for (.id in names(RUNGS_C2)) register_layer_method(.id, RUNGS_C2_LABELS[[.id]], RUNGS_C2[[.id]])
register_layer_method("M1_stem_split_maxcode", "+ stemming, compounds split (corpus-based, from train)", RUNGS_D$M1_stem_split_maxcode)
RUNGS_C_LABELS <- c(M2a_kw_drop_maxcode = "+ LLM keywords, shared words dropped", M2a_kw_down_maxcode = "+ LLM keywords, shared words down-weighted (1/classes)")
for (.id in names(RUNGS_C)) register_layer_method(.id, RUNGS_C_LABELS[[.id]], RUNGS_C[[.id]])
rm(.id)
declare_methods(c("M1_nb", "M1_en", "M1_nb_maxcode", "M1_stem_maxcode", "M1_notes_maxcode", "M1_notes_incl_maxcode",
                  "M2a_kw_maxcode", "M2a_full_maxcode", "M1_notes_incl_neg_maxcode", "M2a_full_neg_maxcode",
                  "M1_nb_hier_equal", "M1_nb_hier_123", "M1_nb_hier_248"),
                files = c("layers.R", "method_tfidf_cosine.R"), packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi"))
declare_methods(c("M1_dt_maxcode", "M1_notes_incl_dt_maxcode"), files = c("layers.R", "data_terms.R", "method_tfidf_cosine.R"),
                packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi"))
declare_methods("M1_emb_maxcode", files = c("layers.R", "data_terms.R", "layers_embed.R", "method_tfidf_cosine.R"),
                packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi", "digest"))
declare_methods(names(RUNGS_C), files = c("layers.R", "overlap.R", "method_tfidf_cosine.R"), packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi", "digest", "jsonlite"))
declare_methods(names(RUNGS_C2), files = c("layers.R", "weighting.R", "layers_embed.R", "method_tfidf_cosine.R"), packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi", "digest"))
declare_methods("M1_stem_split_maxcode", files = c("layers.R", "preprocess.R", "method_tfidf_cosine.R"), packages = c("text2vec", "Matrix", "stopwords", "SnowballC", "stringi"))
