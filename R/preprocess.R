# R/preprocess.R -- CLEANING steps of the Texts tab (task 11 part D): registered preprocessing steps with `declares`
# (v2 rule 8), a before/after preview, and the corpus-based COMPOUND SPLITTER.
#
# Steps: lowercase, stem (Snowball per language), lemmatise (udpipe per language; optional -- registered, unavailable
# when the package or the language model is missing), compound_split (Germanic languages), ngram (word bigrams; a
# vectorizer setting for task-13 designs). A step that learns (compound_split) is fitted on TRAIN only: the rung's fit
# receives the train core and fits it there; Apply cleaning stores a model fitted on the train core of the locked splits.
#
# Compound splitter (after Koehn & Knight 2003; corpus-based, no external dictionary): word frequencies of the train
# texts; a word w is split into 2-3 parts of >= min_part letters, each a known word with frequency >= min_freq, allowing
# the Norwegian/German linking letters "s" and "e" at a joint; the split with the highest geometric mean of part
# frequencies wins if it beats the frequency of w itself. Memoised per model; deterministic.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

PREP_STEPS <- list(
  lowercase      = list(label = "Lower-case", learns = FALSE, declares = list(files = "preprocess.R", packages = "stringi"), available = function(cfg) TRUE),
  stem           = list(label = "Stemming (Snowball)", learns = FALSE, declares = list(files = "preprocess.R", packages = "SnowballC"),
                        available = function(cfg) !is.null(proj_stemmer(cfg))),
  lemmatise      = list(label = "Lemmatisation (udpipe)", learns = FALSE, declares = list(files = "preprocess.R", packages = "udpipe"),
                        available = function(cfg) requireNamespace("udpipe", quietly = TRUE)),
  compound_split = list(label = "Split compounds", learns = TRUE, declares = list(files = "preprocess.R", packages = c("data.table", "stringi", "arrow", "digest")),
                        available = function(cfg) (cfg$language$code %||% "") %in% c("nb", "nn", "no", "nl", "de", "da", "sv")),
  ngram          = list(label = "Word bigrams", learns = FALSE, declares = list(files = "preprocess.R", packages = "text2vec"), available = function(cfg) TRUE))
COMPOUND_LINKS <- c("", "s", "e")

# ---- the compound model -----------------------------------------------------------------------------------------------
compound_fit <- function(cfg, texts, min_part = 3L, min_freq = 5L) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc)
  w <- unlist(tk(txt_lower(texts[!is.na(texts)], loc))); w <- w[grepl("^\\p{L}+$", w, perl = TRUE)]
  f <- table(w); f <- f[f >= min_freq]
  m <- new.env(parent = emptyenv()); m$freq <- setNames(as.numeric(f), names(f)); m$min_part <- as.integer(min_part); m$min_freq <- as.integer(min_freq)
  m$cache <- character(); m$n_docs <- length(texts); class(m) <- "compound_model"; m
}
.cf <- function(m, w) { v <- unname(m$freq[w]); v[is.na(v)] <- 0; v }
# all candidate 2-part splits of many words at once (joints x linking letters), with the part frequencies
.compound_cands <- function(m, words) {
  d <- data.table(w = unique(words))[, n := nchar(w)][n >= 2L * m$min_part]
  if (!nrow(d)) return(data.table(w = character(), l = character(), r = character(), fl = numeric(), fr = numeric()))
  d <- d[, .(i = m$min_part:(n - m$min_part)), by = .(w, n)]
  d[, `:=`(L = substring(w, 1L, i), R = substring(w, i + 1L, n))]
  out <- rbindlist(lapply(COMPOUND_LINKS, function(lk) {
    x <- if (nzchar(lk)) d[endsWith(L, lk)][, L := substr(L, 1L, nchar(L) - nchar(lk))] else d
    x[nchar(L) >= m$min_part, .(w, l = L, r = R)] }))
  out[, `:=`(fl = .cf(m, l), fr = .cf(m, r))][]
}
# the best 2-part split per word: (w, l, r, s) with s = mean log frequency of the parts
.compound_best2 <- function(c2) { x <- c2[fl > 0 & fr > 0][, s := (log(fl) + log(fr)) / 2]
  if (!nrow(x)) return(data.table(w = character(), l = character(), r = character(), s = numeric()))
  x[x[, .I[which.max(s)], by = w]$V1, .(w, l, r, s)] }
# the best split of many words into 2-3 known parts (3 parts = a known left part + a right part that splits in two);
# a word keeps itself when no split beats its own frequency. Results are cached in the model.
compound_split_vec <- function(m, words) {
  words <- unique(words); new <- setdiff(words, names(m$cache))
  if (length(new)) {
    c2 <- .compound_cands(m, new); b2 <- .compound_best2(c2)
    rr <- unique(c2[fl > 0 & fr == 0 & nchar(r) >= 2L * m$min_part]$r)
    b3 <- if (length(rr)) { br <- .compound_best2(.compound_cands(m, rr)); setnames(br, c("r", "r1", "r2", "sr"))
      x <- merge(c2[fl > 0 & fr == 0, .(w, l, fl, r)], br, by = "r")[, s := (log(fl) + 2 * sr) / 3]
      if (nrow(x)) x[x[, .I[which.max(s)], by = w]$V1, .(w, sp = paste(l, r1, r2), s)] else NULL } else NULL
    res <- data.table(w = new, sp = new, s = ifelse(.cf(m, new) > 0, log(.cf(m, new)), -Inf))
    if (nrow(b2)) { k <- match(b2$w, res$w); better <- b2$s > res$s[k]; res$sp[k[better]] <- paste(b2$l, b2$r)[better]; res$s[k[better]] <- b2$s[better] }
    if (!is.null(b3) && nrow(b3)) { k <- match(b3$w, res$w); better <- b3$s > res$s[k]; res$sp[k[better]] <- b3$sp[better]; res$s[k[better]] <- b3$s[better] }
    m$cache <- c(m$cache, setNames(res$sp, res$w))
  }
  m$cache[words]
}
compound_split_word <- function(m, w) strsplit(compound_split_vec(m, w)[[1]], " ", fixed = TRUE)[[1]]
compound_split_tokens <- function(m, tokens) { ok <- grepl("^\\p{L}+$", tokens, perl = TRUE); out <- as.list(tokens)
  if (any(ok)) out[ok] <- strsplit(unname(compound_split_vec(m, tokens[ok])[tokens[ok]]), " ", fixed = TRUE); unlist(out, use.names = FALSE) }

# coverage of a model on texts (e.g. dev): share of word tokens split, and of the words unknown to train that are split
compound_coverage <- function(cfg, m, texts) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc)
  w <- unlist(tk(txt_lower(texts[!is.na(texts)], loc))); w <- w[grepl("^\\p{L}+$", w, perl = TRUE)]
  u <- unique(w); spl <- compound_split_vec(m, u)[u]; sp <- grepl(" ", spl, fixed = TRUE)
  known <- u %in% names(m$freq); tok_sp <- sp[match(w, u)]
  list(tokens = length(w), tokens_split = mean(tok_sp), types = length(u), types_split = mean(sp),
       unknown_types = sum(!known), unknown_types_split = if (any(!known)) mean(sp[!known]) else NA_real_,
       examples = utils::head(data.table(word = u[sp], split = gsub(" ", "+", spl[sp], fixed = TRUE))[order(-nchar(word), word)], 15))
}

# ---- tokenizers built from steps ---------------------------------------------------------------------------------------
# the stem + split tokenizer of a rung (tok = "stem_split"): lower-case -> words -> split compounds -> stem each part
.stem_split_tok <- function(cfg, m) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc); s <- proj_stemmer(cfg)
  function(x) { tt <- tk(txt_lower(x, loc)); all_w <- unlist(tt, use.names = FALSE); u <- unique(all_w)   # split + stem once per distinct word
    ok <- grepl("^\\p{L}+$", u, perl = TRUE); sp <- as.list(u)
    if (any(ok)) sp[ok] <- strsplit(unname(compound_split_vec(m, u[ok])), " ", fixed = TRUE)
    flat <- unlist(sp, use.names = FALSE); if (!is.null(s)) flat <- SnowballC::wordStem(flat, language = s)
    # reassemble per document in one vectorised pass (a per-document unlist took 98 % of the time: part D follow-up)
    len <- lengths(sp); start <- cumsum(c(1L, utils::head(len, -1L))); idx <- match(all_w, u); n <- len[idx]
    tokens <- flat[rep(start[idx], n) + sequence(n) - 1L]
    doc <- rep(rep(seq_along(tt), lengths(tt)), n)
    unname(split(tokens, factor(doc, levels = seq_along(tt)))) }
}
# a preview pipeline: the chosen steps applied to texts, as the tokens a vectorizer would see (joined by spaces)
prep_apply <- function(cfg, steps, texts, model = NULL) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc); st <- proj_stemmer(cfg)
  unk <- setdiff(steps, names(PREP_STEPS)); if (length(unk)) stop("PREP: unknown step(s) ", paste(unk, collapse = ", "), call. = FALSE)
  na <- steps[!vapply(steps, function(s) isTRUE(PREP_STEPS[[s]]$available(cfg)), TRUE)]
  if (length(na)) stop("PREP: not available in this installation/language: ", paste(na, collapse = ", "), call. = FALSE)
  if ("compound_split" %in% steps && is.null(model)) stop("PREP: compound splitting needs a model fitted on train", call. = FALSE)
  vapply(texts, function(t) { w <- tk(if ("lowercase" %in% steps || "compound_split" %in% steps || "stem" %in% steps) txt_lower(t, loc) else t)[[1]]
    if ("compound_split" %in% steps) w <- compound_split_tokens(model, w)
    if ("stem" %in% steps && !is.null(st)) w <- SnowballC::wordStem(w, language = st)
    if ("ngram" %in% steps && length(w) > 1L) w <- c(w, paste(utils::head(w, -1L), utils::tail(w, -1L), sep = "_"))
    paste(w, collapse = " ") }, "", USE.NAMES = FALSE)
}
prep_preview <- function(cfg, steps, texts, model = NULL) data.table(before = texts, after = prep_apply(cfg, steps, texts, model))

# ---- Apply cleaning: the project's steps and the compound model fitted on the train core, stored ----------------------
prep_dir <- function(cfg, root = cfg$.root) file.path(dirname(units_project_dir(cfg, root)), "prep")
# the identity of a compound model: its train frequencies and parameters (a stored split table is used only for the same model)
compound_model_hash <- function(m) digest::digest(list(freq = m$freq[order(names(m$freq), method = "radix")], min_part = m$min_part, min_freq = m$min_freq), algo = "sha256")
# the distinct letter-words of the project's texts: train and test file (default document text) and the stored class-side
# layers -- what any rung tokenizes. Splitting them applies the train-fitted model (a fixed transformation, like stemming).
.prep_vocabulary <- function(cfg, root) {
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc)
  tx <- unlist(lapply(c(cfg$paths$train, cfg$paths$test), function(p) { rec <- proj_read_records(cfg, proj_path(root, p), label = FALSE)
    units_record_text(cfg, units_build(cfg, rec, label_col = NULL), proj_default_text_variant(cfg), rec)$text }))
  tx <- c(tx, unlist(lapply(layers_load_project(cfg, root), function(x) x$content$text)))
  w <- unique(unlist(tk(txt_lower(tx[!is.na(tx)], loc)), use.names = FALSE)); w[grepl("^\\p{L}+$", w, perl = TRUE)]
}
prep_apply_project <- function(cfg, root, steps, progress = function(m) invisible()) {
  dir.create(prep_dir(cfg, root), recursive = TRUE, showWarnings = FALSE); out <- list(steps = steps, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
  if ("compound_split" %in% steps) { progress("train core"); tc <- layer_train_core(cfg, root); progress("compound model")
    m <- compound_fit(cfg, tc$docs$text); f <- file.path(prep_dir(cfg, root), "compound_model.rds")
    saveRDS(list(freq = m$freq, min_part = m$min_part, min_freq = m$min_freq, n_docs = m$n_docs, splits_version = tc$splits_version), f)
    out$compound <- list(file = basename(f), words = length(m$freq), docs = m$n_docs, splits_version = tc$splits_version,
                         sha256 = digest::digest(file = f, algo = "sha256"), model_hash = compound_model_hash(m))
    # the split vocabulary, once (part D follow-up): every distinct word of the project's texts -> its split
    # layers whose content is not on this machine: their words are not in the table and are split when they are met (same result, slower)
    ub <- layers_unbuilt(cfg, root)$id; if (length(ub)) cat(sprintf("note: layers without content on this machine, not in the split vocabulary: %s\n", paste(ub, collapse = ", ")))
    progress("split vocabulary"); v <- .prep_vocabulary(cfg, root); sv <- compound_split_vec(m, v)
    g <- file.path(prep_dir(cfg, root), "split_vocab.parquet")
    arrow::write_parquet(data.table(word = names(sv), split = unname(sv)), g)
    out$split_vocab <- list(file = basename(g), words = length(sv), split = sum(grepl(" ", sv, fixed = TRUE)), model_hash = compound_model_hash(m),
                            sha256 = digest::digest(file = g, algo = "sha256"), declares = PREP_STEPS$compound_split$declares) }
  jsonlite::write_json(out, file.path(prep_dir(cfg, root), "manifest.json"), auto_unbox = TRUE, pretty = TRUE); invisible(out)
}
prep_load_compound <- function(cfg, root) {
  f <- file.path(prep_dir(cfg, root), "compound_model.rds"); if (!file.exists(f)) return(NULL)
  x <- readRDS(f); m <- new.env(parent = emptyenv()); for (k in names(x)) m[[k]] <- x[[k]]; m$cache <- character(); class(m) <- "compound_model"
  g <- file.path(prep_dir(cfg, root), "split_vocab.parquet")
  if (file.exists(g)) { sv <- as.data.table(pq_read(g)); m$cache <- setNames(sv$split, sv$word) }
  m
}
# the compound model a rung uses: fitted on the rung's train documents; the stored split table is used when the stored
# model is the same model (equal hash), otherwise the splits are computed (same result, slower) -- never a silent swap
compound_model_for <- function(cfg, root, train_texts) {
  m <- compound_fit(cfg, train_texts)
  st <- if (!is.null(root)) tryCatch(prep_load_compound(cfg, root), error = function(e) NULL) else NULL
  if (!is.null(st) && length(st$cache) && identical(compound_model_hash(st), compound_model_hash(m))) { m$cache <- st$cache; m$split_table <- "stored" }
  else m$split_table <- if (is.null(st)) "computed (none stored)" else "computed (stored model differs)"
  m
}
prep_job <- function(root, cfg_path, steps, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root); r <- prep_apply_project(cfg, root, steps, progress = function(m) job_progress(stage = m))
  cat(sprintf("cleaning: %s%s\n", paste(steps, collapse = ", "), if (!is.null(r$compound)) sprintf(" | compound model: %d words from %d train documents", r$compound$words, r$compound$docs) else ""))
  invisible(TRUE)
}
