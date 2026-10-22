# R/data_terms.R -- the DATA TERMS layer (task 11 part B): discriminative terms per class from the TRAIN core only.
#
# Replaces the prototype's frequency-based seed terms. Per class c and term w, over document frequencies (a term counts
# once per document):
#  - log-odds ratio with an informative Dirichlet prior (Monroe, Colaresi & Quinn 2008): the prior alpha_w = alpha0 *
#    (share of w in the whole train core); z = delta / sqrt(1/(y_cw + alpha_w) + 1/(y_rw + alpha_w)), class c against
#    the rest r;
#  - chi-square of the 2x2 document table (term present / absent x class / rest), positive association only.
# A term is kept for a class when z >= min_z, chi2 >= min_chi2 and it occurs in >= min_class_docs documents of the class;
# the top n_terms by z (ties: term in radix order) form the class's text, joined by " ". The layer is per CLASS (the
# target level); every code of a class carries its class's terms, so max_over_codes adds them to each code text.
#
# Leakage: the caller passes the train core (train split without dev); test and dev documents never enter. The harness
# passes its own train core; layer_train_core() reproduces it for Apply layers (same splits, same record texts), and
# the full-mode content hash ties the two together (layers_attach strict). A test proves dev/test never count.
# The document-term matrix stays sparse; the class x term count matrix is small (classes x vocabulary).
# No side effects at source time.

suppressMessages({library(data.table); library(Matrix); library(text2vec)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

DATA_TERMS_DEFAULTS <- list(n_terms = 25L, min_z = 1.96, min_chi2 = 3.84, min_class_docs = 3L, min_docs = 5L, alpha0 = 1000)
data_terms_opts <- function(cfg) modifyList(DATA_TERMS_DEFAULTS, cfg$enrich$data_terms %||% list())

# lower-cased word tokens of >= 3 letters/digits, stopwords removed (unstemmed: the terms are written as class text
# and a stemming rung stems them like any other text)
.data_terms_tok <- function(cfg) { loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc)
  stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg)), error = function(e) character())
  function(x) lapply(tk(txt_lower(x, loc)), function(w) { w <- w[nchar(w) >= 3L & grepl("\\p{L}", w, perl = TRUE)]; w[!w %in% stopw] }) }

# the scores: one row per (class, term) with z, chi2, class document frequency; `labels` = the class per document
data_terms_scores <- function(cfg, docs, labels, opts = data_terms_opts(cfg)) {
  stopifnot(length(labels) == nrow(docs))
  it <- itoken(docs$text, tokenizer = .data_terms_tok(cfg), progressbar = FALSE)
  voc <- prune_vocabulary(create_vocabulary(it), doc_count_min = as.integer(opts$min_docs))
  X <- create_dtm(it, vocab_vectorizer(voc)); X@x[] <- 1                      # binary, sparse
  cls <- txt_sort(unique(labels)); Y <- Matrix::sparseMatrix(i = seq_along(labels), j = match(labels, cls), x = 1, dims = c(length(labels), length(cls)))
  Nct <- as.matrix(Matrix::crossprod(Y, X))                                   # classes x terms (small, dense)
  df <- colSums(Nct); nd_c <- as.numeric(Matrix::colSums(Y)); N <- length(labels)
  a0 <- as.numeric(opts$alpha0); alpha <- a0 * df / sum(df)
  n_c <- rowSums(Nct); n_tot <- sum(Nct)
  out <- rbindlist(lapply(seq_along(cls), function(k) {
    yc <- Nct[k, ]; yr <- df - yc; nr <- n_tot - n_c[k]
    delta <- log((yc + alpha) / (n_c[k] + a0 - yc - alpha)) - log((yr + alpha) / (nr + a0 - yr - alpha))
    z <- delta / sqrt(1 / (yc + alpha) + 1 / (yr + alpha))
    a <- yc; b <- yr; c <- nd_c[k] - a; d <- N - nd_c[k] - b
    den <- (a + b) * (c + d) * (a + c) * (b + d); chi <- ifelse(den > 0, N * (a * d - b * c)^2 / den, 0)
    data.table(class = cls[k], term = colnames(Nct), z = unname(z), chi2 = unname(chi), class_docs = unname(yc), docs = unname(df))
  }))
  out[order(class, -z, term, method = "radix")][]
}

# the selected terms per class (rank within class)
data_terms_select <- function(scores, opts) {
  s <- scores[z >= opts$min_z & chi2 >= opts$min_chi2 & class_docs >= opts$min_class_docs]
  s <- s[order(class, -z, term, method = "radix")][, rank := seq_len(.N), by = class]
  s[rank <= as.integer(opts$n_terms)][]
}

# the layer: one row per code (code, div, text = its class's terms)
data_terms_layer <- function(cfg, ct, docs, labels, source = list(), opts = data_terms_opts(cfg)) {
  sel <- data_terms_select(data_terms_scores(cfg, docs, labels, opts), opts)
  txt <- sel[, .(text = paste(term, collapse = " ")), by = class]
  base <- unique(ct$class_codes[, .(code, div)]); base[, text := txt$text[match(div, txt$class)]][is.na(text), text := ""]
  src <- c(list(type = "data terms (train core only)", method = "log-odds with informative Dirichlet prior + chi-square",
                documents = nrow(docs), classes = uniqueN(labels), opts = opts), source)
  x <- .layer("data_terms", "data_terms", proj_default_variant_key(cfg), base, src,
              declares = list(files = c("layers.R", "data_terms.R"), packages = c("data.table", "Matrix", "text2vec", "stopwords")))
  x$terms <- sel; x
}

# the train core as the harness builds it in full mode (sealed splits of the locked version, split == "train", valid
# classes, record texts of the default text variant) -- for Apply layers; dev and test are never read into it
layer_train_core <- function(cfg, root) {
  splits_dir <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  if (!is.null(v) && !identical(v, "v1")) splits_dir <- file.path(splits_dir, "versions", v)
  train_path <- proj_path(root, cfg$paths$train); test_path <- proj_path(root, cfg$paths$test)
  sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = test_path)
  excl <- cfg$eval$exclude_divisions %||% character()
  valid_div <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), excl)
  rec <- proj_read_records(cfg, train_path); tt <- units_record_text(cfg, units_build(cfg, rec), cfg$text$default_variant %||% "activity_purpose", rec)
  if (identical(sp$manifest$layout, "pooled")) { rt <- proj_read_records(cfg, test_path)
    tt <- rbind(tt, units_record_text(cfg, units_build(cfg, rt), cfg$text$default_variant %||% "activity_purpose", rt)) }
  core <- merge(sp$train[split == "train" & div2 %in% valid_div], tt, by = "orgnr")
  list(docs = core[, .(doc_id = orgnr, text)], labels = core$div2, splits_version = v %||% "v1")
}
