# R/design_exec_tiebreak.R -- the top-2 tie-breaker of the design grammar, split out of R/design_exec.R in task 15 part B
# (unchanged functions; the step function is the tiebreak branch of design_exec_row() before the split).
# No side effects at source time beyond registering its step with the executor (design_step_register, R/design_exec.R).

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

DESIGN_TIEBREAK_DELTA <- 0.1

# ---- the top-2 tie-breaker on the neighbour map ------------------------------------------------------------------------
# When the top-2 classes of a document are neighbours (a class pair of the project's SEEN neighbour map) and the relative
# margin (s1 - s2) / s1 is below delta, the two are re-scored by tf-idf cosine against their tie-break texts -- the
# neighbours' own seen positive layers (titles + notes includes, else titles + the LLM typical descriptions and keywords)
# -- and the higher one is put first. Returns the new prediction and the counts.
design_neighbour_pairs <- function(cfg) {
  id <- if (!is.null(cfg$.layers$notes_neighbours)) "notes_neighbours" else if (!is.null(cfg$.layers$llm_neighbours)) "llm_neighbours" else NA_character_
  if (is.na(id)) stop("TIEBREAK: the project has no neighbour map (notes_neighbours from the excludes notes, or llm_neighbours)", call. = FALSE)
  p <- layer_neighbour_map(cfg, id = id); p <- unique(p[class != neighbour_class, .(a = class, b = neighbour_class)])
  attr(p, "layer") <- id; p
}
.tiebreak_texts <- function(cfg) {
  ids <- intersect(c("notes_includes", "llm_typical", "llm_keywords"), names(cfg$.layers)); ids <- if ("notes_includes" %in% ids) "notes_includes" else ids
  spec <- list(rep = "one_vector", tok = "stem", key = "default", layers = c("titles", ids)); tab <- class_texts_joined(cfg, spec)
  list(tab = tab, layers = c("titles", ids), col = paste0("text_", .rung_key(cfg, spec)))
}
design_tiebreak <- function(pred, docs, ctx, delta = DESIGN_TIEBREAK_DELTA) {
  cfg <- ctx$cfg; pairs <- design_neighbour_pairs(cfg); key <- c(paste(pairs$a, pairs$b), paste(pairs$b, pairs$a))
  p <- copy(pred); t2 <- dcast(p[rank <= 2L & !is.na(code)], doc_id ~ rank, value.var = c("code", "score"))
  if (!"code_2" %in% names(t2)) return(list(pred = pred, candidates = 0L, swapped = 0L, layer = attr(pairs, "layer")))
  t2 <- t2[!is.na(code_2) & paste(code_1, code_2) %in% key & (score_1 - score_2) / pmax(abs(score_1), 1e-12) < delta]
  if (!nrow(t2)) return(list(pred = pred, candidates = 0L, swapped = 0L, layer = attr(pairs, "layer")))
  tt <- .tiebreak_texts(cfg); m <- .cosine_fit(ctx$core[, .(doc_id, text)], tt$tab, cfg, .rung_key(cfg, list(key = "default")))
  dd <- docs[match(t2$doc_id, docs$doc_id)]
  A <- .l2_rows(transform(text2vec::create_dtm(text2vec::itoken(dd$text, tokenizer = m$tok, progressbar = FALSE), m$vectorizer), m$tfidf))
  S <- as.matrix(A %*% Matrix::t(m$B)); j1 <- match(t2$code_1, m$class_codes); j2 <- match(t2$code_2, m$class_codes)
  sw <- !is.na(j1) & !is.na(j2) & S[cbind(seq_len(nrow(S)), j2)] > S[cbind(seq_len(nrow(S)), j1)]
  ids <- t2$doc_id[sw]
  if (length(ids)) p[doc_id %in% ids & rank %in% 1:2, rank := 3L - rank][doc_id %in% ids, score := { s <- score; s[rank == 1L] <- max(s[rank <= 2L]); s[rank == 2L] <- min(s[rank <= 2L]); s }, by = doc_id]
  list(pred = p[order(match(doc_id, docs$doc_id), rank)], candidates = nrow(t2), swapped = length(ids), layer = attr(pairs, "layer"), tiebreak_layers = tt$layers)
}

# ---- the tie-breaker step (E = the row's state; the executor's code before the split) --------------------------------------------
.design_step_tiebreak <- function(b, i, E) {
  ids <- E$ids; tb <- design_tiebreak(E$cur, E$docs, E$ctx, as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA)); E$cur <- tb$pred
  E$notes$tiebreak <- list(candidates = tb$candidates, swapped = tb$swapped, layer = tb$layer, tiebreak_layers = tb$tiebreak_layers %||% NA_character_, delta = as.numeric(b$args$named$delta %||% DESIGN_TIEBREAK_DELTA))
  E$stages[[length(E$stages) + 1L]] <- data.table(stage = i, block = "tiebreak", method = tb$layer, role = "tiebreak", docs = tb$candidates, share = tb$candidates / length(ids), accuracy = E$acc_of(E$cur, ids), fit_s = 0, predict_s = 0)
  invisible(NULL)
}
design_step_register("tiebreak", .design_step_tiebreak)
