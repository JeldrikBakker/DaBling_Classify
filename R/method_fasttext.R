# R/method_fasttext.R -- M3: fastText supervised classifier (task 07). Char n-grams over the
# D-B6 text; labels = division (00 excluded, D-B7). Route (a): CRAN `fastText` 1.0.8 (bundled
# facebook binary, no compilation). autotune in the CRAN wrapper is not usable, so the settings
# come from a small dev grid (scripts/07_fasttext_tune.R) recorded in a tuning artefact; the fit
# here uses those fixed settings (no re-tuning -- so the text-field ablation is comparable).
# Contract output (doc_id, code, score, rank). No side effects at source time.

suppressMessages({library(fastText); library(data.table); library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# fastText needs one line per document; normalise to lower-case single-line text.
.ft_norm <- function(x, locale = TXT_DEFAULT_LOCALE) {
  x <- ifelse(is.na(x), "", x)
  x <- txt_lower(x, locale)
  x <- gsub("[\r\n\t]+", " ", x)
  x <- gsub("\\s+", " ", x, perl = TRUE)
  x <- trimws(x)
  ifelse(nzchar(x), x, "__empty__")            # keep line alignment for empty docs
}

.ft_write_train <- function(docs, labels, path, locale = TXT_DEFAULT_LOCALE) {
  writeLines(paste0("__label__", labels, " ", .ft_norm(docs$text, locale)), path, useBytes = TRUE)
}

# One supervised fit with explicit params -> model at paste0(out, ".bin"). Returns fit seconds.
.ft_fit_one <- function(train_file, out, p, log_file = tempfile()) {
  t0 <- proc.time()[["elapsed"]]
  invisible(fasttext_interface(list(
    command = "supervised", input = train_file, output = out,
    dim = as.integer(p$dim %||% 100L), epoch = as.integer(p$epoch %||% 15L),
    lr = p$lr %||% 0.5, wordNgrams = as.integer(p$wordNgrams %||% 1L),
    minn = as.integer(p$minn %||% 0L), maxn = as.integer(p$maxn %||% 0L),
    bucket = as.integer(p$bucket %||% 2000000L), loss = p$loss %||% "softmax",
    thread = as.integer(p$thread %||% 8L), verbose = 1L), path_output = log_file))
  proc.time()[["elapsed"]] - t0
}

# Predict top-k for a set of docs. Writes a test file, runs predict-prob, parses "label prob ..."
# lines (fastText preserves input order). Returns the ranked contract table.
# The input and output files are temporary per call (task 16 part B): they used to stay in the model's folder as
# ft_test.txt / ft_pred.txt holding whatever batch was predicted last -- scratch, not a result, and different between a
# resumed and an uninterrupted job. The predictions themselves are unchanged.
.ft_predict_file <- function(model_bin, docs, top_k, workdir, locale = TXT_DEFAULT_LOCALE) {
  test_file <- tempfile("ft_test_", fileext = ".txt"); pred_file <- tempfile("ft_pred_", fileext = ".txt")
  on.exit(unlink(c(test_file, pred_file)), add = TRUE)
  writeLines(.ft_norm(docs$text, locale), test_file, useBytes = TRUE)
  invisible(fasttext_interface(list(command = "predict-prob", model = model_bin,
    test_data = test_file, k = as.integer(top_k), th = 0.0), path_output = pred_file))
  lines <- readLines(pred_file, warn = FALSE, encoding = "UTF-8")
  stopifnot(length(lines) == nrow(docs))
  ids <- docs$doc_id
  out <- vector("list", length(lines))
  for (i in seq_along(lines)) {
    toks <- strsplit(trimws(lines[i]), "\\s+")[[1]]
    if (length(toks) < 2L) { out[[i]] <- data.table(doc_id = ids[i], code = NA_character_, score = 0, rank = 1L); next }
    labs <- sub("^__label__", "", toks[seq(1, length(toks), 2)])
    prob <- suppressWarnings(as.numeric(toks[seq(2, length(toks), 2)]))
    k <- length(labs)
    out[[i]] <- data.table(doc_id = ids[i], code = labs, score = prob, rank = seq_len(k))
  }
  rbindlist(out)
}

# Load the chosen fastText settings: cfg$.m3_params if the harness supplied them, else the tuning
# artefact (config paths$fasttext_tuning), else sane defaults.
.ft_params <- function(cfg) {
  if (!is.null(cfg$.m3_params)) return(cfg$.m3_params)
  tp <- file.path(cfg$.root %||% ".", cfg$paths$fasttext_tuning %||% "data/processed/fasttext_tuning.json")
  if (file.exists(tp)) return(jsonlite::read_json(tp, simplifyVector = TRUE)$best)
  list(dim = 100L, epoch = 15L, lr = 0.5, wordNgrams = 2L, minn = 3L, maxn = 6L,
       bucket = 2000000L, loss = "softmax")
}

fit_m3 <- function(train_docs, train_labels, class_text, cfg) {
  p <- .ft_params(cfg)
  # thread is explicit and recorded with the model. thread = 1 is deterministic (the regression gate uses it);
  # benchmark runs may stay multithreaded. The bundled fastText binary has no -seed option: its internal seed is
  # the constant default (0, per-thread rng = seed + thread id), so the seed is fixed by construction.
  if (!is.null(cfg$m3$thread)) p$thread <- as.integer(cfg$m3$thread)
  p$thread <- p$thread %||% 8L
  workdir <- cfg$.run_dir %||% tempdir()
  train_file <- file.path(workdir, "ft_train.txt")
  out <- file.path(workdir, "ft_model")
  .ft_write_train(train_docs, train_labels, train_file, proj_text_locale(cfg))
  t_fit <- .ft_fit_one(train_file, out, p, log_file = file.path(workdir, "ft_train_log.txt"))
  model_bin <- paste0(out, ".bin")
  list(model_bin = model_bin, params = p, workdir = workdir, locale = proj_text_locale(cfg),
       fit_seconds = t_fit, model_size_bytes = file.size(model_bin),
       timings = list(fit = t_fit))
}

predict_m3 <- function(model, docs, top_k = 10L) {
  .ft_predict_file(model$model_bin, docs, top_k, model$workdir, model$locale %||% TXT_DEFAULT_LOCALE)
}

register_method("M3_fasttext", "fastText, supervised",
                fit_m3, predict_m3, needs_labels = TRUE, needs_llm = FALSE)
declare_methods("M3_fasttext", files = "method_fasttext.R", packages = c("fastText", "jsonlite"))

# ---- the model file after the predictions (task 13 part D1, reviewer 2026-11-11) ------------------------------------------
# A run keeps its fastText model only with --keep-model (cfg$.keep_model) or for a promotion; otherwise the model (.bin
# ~0.9 GB, .vec) and the training file are deleted after the last prediction, and the run records the model's sha256,
# size and settings in ft_model_record.json (22 kept models had filled 21.7 GB of the disk and stopped a gate).
ft_model_release <- function(model, keep = FALSE, record_dir = NULL) {
  if (is.null(model$model_bin)) return(invisible(NULL))
  bin <- model$model_bin; vec <- sub("\\.bin$", ".vec", bin); tr <- file.path(model$workdir %||% dirname(bin), "ft_train.txt")
  rec <- list(model_file = basename(bin), sha256 = if (file.exists(bin)) digest::digest(file = bin, algo = "sha256") else NA_character_,
              size_bytes = if (file.exists(bin)) file.size(bin) else NA_real_, params = model$params, locale = model$locale %||% NA_character_,
              kept = isTRUE(keep), rule = "kept only with --keep-model or for a promotion; otherwise deleted after the predictions")
  if (!is.null(record_dir) && dir.exists(record_dir)) jsonlite::write_json(rec, file.path(record_dir, "ft_model_record.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
  if (!isTRUE(keep)) for (f in c(bin, vec, tr)) if (file.exists(f)) unlink(f)
  invisible(rec)
}
