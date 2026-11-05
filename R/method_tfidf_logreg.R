# R/method_tfidf_logreg.R -- M0b: multinomial logistic regression on word TF-IDF
# (LiblineaR L2-regularised logistic regression, one-vs-rest). Supervised reference.
# Vocabulary + IDF fitted on TRAIN documents only; sparse throughout (never densify the
# document-term matrix). Regularisation cost tuned on DEV (grid + choice recorded).
# No side effects at source time.

suppressMessages({library(text2vec); library(Matrix); library(data.table)
                  library(LiblineaR); library(SparseM)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# LiblineaR densifies a Matrix dgCMatrix; feed it a SparseM row-compressed matrix instead
# so nothing is ever densified (the hard rule from CLAUDE.md).
.to_csr <- function(X) {
  Xr <- as(X, "RsparseMatrix")          # dgRMatrix (row-compressed), still sparse
  new("matrix.csr", ra = Xr@x, ja = Xr@j + 1L, ia = Xr@p + 1L, dimension = dim(Xr))
}

# Build a pruned vocabulary + vectoriser from training text.
.m0b_vocab <- function(text, ngram_max, min_df, max_terms, tok = txt_word_tokenizer) {
  it <- itoken(text, tokenizer = tok, progressbar = FALSE)
  vocab <- create_vocabulary(it, ngram = c(1L, as.integer(ngram_max)))
  vocab <- prune_vocabulary(vocab, doc_count_min = as.integer(min_df),
                            vocab_term_max = as.integer(max_terms))
  list(vocab = vocab, vectorizer = vocab_vectorizer(vocab))
}

.m0b_matrix <- function(text, vectorizer, tfidf, fit = FALSE, tok = txt_word_tokenizer) {
  it <- itoken(text, tokenizer = tok, progressbar = FALSE)
  dtm <- create_dtm(it, vectorizer)
  if (fit) fit_transform(dtm, tfidf) else transform(dtm, tfidf)
}

fit_m0b <- function(train_docs, train_labels, class_text, cfg) {
  # Defaults so M0b works for any project even when the config omits the m0b section; a project that
  # sets m0b (e.g. norway_nace.yml) is unchanged (its values are present, so the defaults never apply).
  p <- cfg$m0b %||% list()
  p$vocab     <- p$vocab %||% list()
  p$vocab$ngram_max <- p$vocab$ngram_max %||% 2L
  p$vocab$min_df    <- p$vocab$min_df %||% 5L
  p$vocab$max_terms <- p$vocab$max_terms %||% 200000L
  p$cost_grid <- p$cost_grid %||% c(1.0, 3.0, 10.0, 30.0, 100.0)
  t0 <- proc.time()[["elapsed"]]
  tok <- txt_tokenizer(proj_text_locale(cfg))
  vz <- .m0b_vocab(train_docs$text, p$vocab$ngram_max, p$vocab$min_df, p$vocab$max_terms, tok)
  tfidf <- TfIdf$new()
  X_tr <- .to_csr(.m0b_matrix(train_docs$text, vz$vectorizer, tfidf, fit = TRUE, tok = tok))
  y <- txt_factor(train_labels)
  vec_seconds <- proc.time()[["elapsed"]] - t0

  # tune cost on DEV (dev passed via cfg$.tuning; never touches test).
  # D-B8: the grid loop fits on a stratified TRAIN subsample; the final fit uses full train.
  tune <- cfg$.tuning
  X_dev <- .to_csr(.m0b_matrix(tune$docs$text, vz$vectorizer, tfidf, fit = FALSE, tok = tok))
  grid <- as.numeric(p$cost_grid)
  sub_n <- as.integer(p$tune_subsample_n %||% nrow(train_docs))
  set.seed(cfg$run$seed %||% 1L)
  idx <- if (sub_n < length(y)) {
    frac <- sub_n / length(y)                       # double, avoids integer overflow
    dt <- data.table(i = seq_along(y), g = y)
    dt[, .SD[sample(.N, max(1L, round(.N * frac)))], by = g]$i
  } else seq_along(y)
  X_sub <- X_tr[idx, ]; y_sub <- y[idx]
  t1 <- proc.time()[["elapsed"]]
  # task 13 part B: the tuning metric is the design's objective (cfg$.tune_metric; default top1 = the dev accuracy, the
  # historical rule, unchanged); macro_f1 = the unweighted mean F1 over the valid classes on dev
  tm <- cfg$.tune_metric %||% "top1"
  if (!tm %in% M0B_TUNES) stop(sprintf("TUNE: logreg tunes its cost on %s, not on '%s'", paste(M0B_TUNES, collapse = " / "), tm), call. = FALSE)
  dev_acc <- vapply(grid, function(C) {
    m <- LiblineaR(data = X_sub, target = y_sub, type = 0L, cost = C, bias = 1)
    pr <- as.character(predict(m, X_dev)$predictions)
    if (identical(tm, "top1")) mean(pr == tune$labels) else .macro_f1_vec(pr, tune$labels, cfg$.valid_div %||% unique(tune$labels))
  }, numeric(1))
  best_C <- grid[which.max(dev_acc)]
  tune_seconds <- proc.time()[["elapsed"]] - t1

  t2 <- proc.time()[["elapsed"]]
  model <- LiblineaR(data = X_tr, target = y, type = 0L, cost = best_C, bias = 1)
  fit_seconds <- proc.time()[["elapsed"]] - t2

  list(vectorizer = vz$vectorizer, tfidf = tfidf, tok = tok, model = model, classes = levels(y),
       best_cost = best_C, cost_grid = grid, dev_accuracy = dev_acc, tune_metric = tm,
       tune_n = length(idx), vocab_size = nrow(vz$vocab), n_train = nrow(train_docs),
       timings = list(vectorize = vec_seconds, tune = tune_seconds, fit = fit_seconds))
}

predict_m0b <- function(model, docs, top_k = 10L) {
  X <- .to_csr(.m0b_matrix(docs$text, model$vectorizer, model$tfidf, fit = FALSE, tok = model$tok %||% txt_word_tokenizer))
  pr <- predict(model$model, X, proba = TRUE)
  P <- canonicalise_scores(pr$probabilities)  # rows = docs, cols = classes; D-C2 noise-free before top-k
  cls <- colnames(P); n <- nrow(P); k <- min(as.integer(top_k), ncol(P))
  top_idx <- apply(P, 1, function(r) order(r, decreasing = TRUE)[seq_len(k)])  # k x n
  rows <- rep(seq_len(n), each = k); cols <- as.vector(top_idx)
  data.table(doc_id = rep(docs$doc_id, each = k),
             code = cls[cols],
             score = P[cbind(rows, cols)],
             rank = rep(seq_len(k), times = n))[]
}

register_method("M0b_tfidf_logreg", "Logistic regression on TF-IDF",
                fit_m0b, predict_m0b, needs_labels = TRUE, needs_llm = FALSE)
declare_methods("M0b_tfidf_logreg", files = "method_tfidf_logreg.R", packages = c("text2vec", "Matrix", "LiblineaR", "SparseM", "stringi"))

# task 13 part B: the metrics logreg can tune its cost on (declared in R/design.R); coverage95 needs a calibration of every
# grid point and is not offered
M0B_TUNES <- c("top1", "macro_f1")
.macro_f1_vec <- function(pred, truth, classes) {
  f <- vapply(classes, function(k) { tp <- sum(pred == k & truth == k); fp <- sum(pred == k & truth != k); fn <- sum(pred != k & truth == k)
    if (tp == 0) 0 else 2 * tp / (2 * tp + fp + fn) }, numeric(1)); mean(f)
}
