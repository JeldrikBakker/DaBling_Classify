# R/label_store.R -- LABELS with provenance, queues, pools and the coder's helpers (task 12 part B).
#
# Labels are append-only: every label is one small parquet file under labels/<project>/labels/<batch>/ (tracked in git:
# provenance, not regenerable; concurrent coders never overwrite each other), read together as one dataset. Every
# field of LABEL_FIELDS is filled for every label -- "not applicable" is an explicit value, never a missing one (tested).
# A coder only ever reads their own labels (queues and the card filter on coder); "later" is an event in the batch's
# events.jsonl, not a label.
# Pools (spec 3C): the GOLD pool = labels of audit and gold batches (measurement only, never training); the TRAIN pool =
# labels of train and coding batches and accepted synthetic texts (never a quality figure); re-using audit labels for
# training is an explicit option with a warning, off by default.
# Coder helpers, all without an LLM call: suggestions = the top-5 of the batch's score source (absent in blind mode);
# search in the class descriptions -- lexical (tf-idf over the stored, seen class-side layers) and semantic (the mean of
# the CACHED word embeddings of the query against the cached class-concept vectors; words without a cached vector are
# skipped and counted); search in the reference set ("how was this coded before": the labelled TRAIN-split units; test
# labels never enter it).
# Part C: an LLM rater (coder "llm:<model>", R/llm_rater.R) writes labels into the same store, on overlap units only;
# its labels never enter a pool, a queue or the reference set. Non-classes of the project (eval.exclude_divisions,
# e.g. "00" Uoppgitt) are never offered: not in the class search, not among the suggestions. The reference set is a
# stored preprocessing artefact (reference_index_build, with declares and a hash of the train units); the card reads
# it and never builds it. It grows with validated workbench labels (final labels; never of a test-split unit, under
# either information policy -- that would be evaluation leakage). No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

LABEL_FIELDS <- c("label_id", "project", "batch_id", "purpose", "mode", "round", "unit_id", "set", "n_records", "coder", "at", "duration_s",
                  "codebook_version", "status", "label", "label_target", "label_secondary", "comment", "via", "suggestion_source",
                  "suggestions_shown", "chosen_rank", "first_choice", "changed_after_suggestion", "prior_knowledge", "is_gold_item",
                  "is_overlap", "edited_text")
LABEL_STATUS <- c("coded", "cannot_code", "ambiguous", "accepted", "rejected", "edited")
LABEL_VIA    <- c("suggestion", "search_lexical", "search_semantic", "reference", "drilldown", "typed", "none", "given", "llm")
NA_TEXT <- "n/a"                                                    # the explicit "not applicable" value

labels_store_dir <- function(cfg, root = cfg$.root) file.path(labels_dir(cfg, root), "labels")

# write one label: fills the batch context, checks every field, refuses a second final label by the same coder
label_write <- function(cfg, root, batch, unit_id, coder, status, label = NA_TEXT, label_secondary = NA_TEXT, comment = "", via = "none",
                        suggestions_shown = character(), suggestion_source = NA_TEXT, chosen_rank = -1L, first_choice = NA_TEXT,
                        duration_s = 0, edited_text = NA_TEXT) {
  m <- batch$manifest; uid <- unit_id; cid <- coder                    # indices outside [ ]: inside, unit_id would be the column
  a <- if (startsWith(coder, "llm:")) {                                 # an LLM rater: overlap units only, never a gold item
    x <- batch$assignments[which(batch$assignments$unit_id == uid & batch$assignments$is_overlap & !batch$assignments$is_gold)][1]
    if (is.na(x$unit_id)) stop(sprintf("LABEL: the LLM rater codes overlap units only (%s is not one in %s)", unit_id, m$id), call. = FALSE); x
  } else batch$assignments[which(batch$assignments$unit_id == uid & batch$assignments$coder == cid)]
  if (!nrow(a)) stop(sprintf("LABEL: unit %s is not assigned to %s in batch %s", unit_id, coder, m$id), call. = FALSE)
  status <- match.arg(status, LABEL_STATUS); via <- match.arg(via, LABEL_VIA)
  if (identical(m$purpose, "synthetic-review") != (status %in% c("accepted", "rejected", "edited")))
    stop("LABEL: a synthetic-review batch takes accepted / rejected / edited; other batches take coded / cannot code / ambiguous", call. = FALSE)
  if (status == "coded" && (is.na(label) || identical(label, NA_TEXT) || !nzchar(label))) stop("LABEL: a coded record needs a label", call. = FALSE)
  if (identical(m$mode, "blind") && length(suggestions_shown)) stop("LABEL: a blind batch never shows suggestions", call. = FALSE)
  if (status == "edited" && (identical(edited_text, NA_TEXT) || !nzchar(edited_text))) stop("LABEL: an edited text is required", call. = FALSE)
  prev <- labels_read(cfg, root, batch = m$id, coder = coder)
  if (nrow(prev) && uid %in% prev$unit_id) stop(sprintf("LABEL: %s already labelled %s in %s (labels are append-only; corrections are adjudication, part C)", coder, unit_id, m$id), call. = FALSE)
  u <- batch$units[which(batch$units$unit_id == uid)]
  set <- if (identical(m$purpose, "synthetic-review")) "synthetic" else m$source$role %||% NA_TEXT
  tgt <- if (status == "coded" || (status == "ambiguous" && !identical(label, NA_TEXT) && !is.na(label) && nzchar(label))) proj_target(cfg, label) else if (status %in% c("accepted", "edited")) as.character(u$class %||% NA_TEXT) else NA_TEXT
  rec <- data.table(label_id = paste0(format(Sys.time(), "%Y%m%d%H%M%OS3"), "_", substr(digest::digest(list(m$id, unit_id, coder, Sys.time(), stats::runif(1))), 1, 8)),
    project = m$project %||% NA_TEXT, batch_id = m$id, purpose = m$purpose, mode = m$mode, round = as.integer(m$round %||% -1L) %||% -1L, unit_id = unit_id,
    set = as.character(set), n_records = as.integer(u$n %||% 1L), coder = coder, at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), duration_s = as.numeric(duration_s),
    codebook_version = m$codebook_version %||% NA_TEXT, status = status, label = as.character(label), label_target = as.character(tgt),
    label_secondary = as.character(label_secondary), comment = as.character(comment), via = via, suggestion_source = as.character(suggestion_source),
    suggestions_shown = if (length(suggestions_shown)) paste(suggestions_shown, collapse = ";") else "none", chosen_rank = as.integer(chosen_rank),
    first_choice = as.character(first_choice), changed_after_suggestion = !identical(first_choice, NA_TEXT) && !identical(first_choice, label),
    prior_knowledge = identical(m$mode, "suggestions-first") && length(suggestions_shown) > 0L, is_gold_item = isTRUE(a$is_gold[1]),
    is_overlap = isTRUE(a$is_overlap[1]), edited_text = as.character(edited_text))
  rec[, unit_id := uid]
  rec[is.na(round), round := -1L]
  for (k in names(rec)) if (is.character(rec[[k]]) && is.na(rec[[k]])) set(rec, j = k, value = NA_TEXT)
  if (!identical(names(rec), LABEL_FIELDS) || anyNA(rec)) stop("LABEL: a provenance field is missing", call. = FALSE)
  d <- file.path(labels_store_dir(cfg, root), m$id); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  arrow::write_parquet(rec, file.path(d, paste0(rec$label_id, "_", .coder_file(coder), ".parquet"))); invisible(rec)
}

.coder_file <- function(coder) gsub("[^A-Za-z0-9_.-]", "-", coder)   # "llm:gpt-4.1-nano" -> a valid file name everywhere
labels_read <- function(cfg, root, batch = NULL, coder = NULL) {
  d <- labels_store_dir(cfg, root); if (!is.null(batch)) d <- file.path(d, batch)
  f <- if (dir.exists(d)) list.files(d, pattern = "\\.parquet$", recursive = TRUE, full.names = TRUE) else character()
  if (!is.null(coder)) f <- f[endsWith(basename(f), paste0("_", .coder_file(coder), ".parquet"))]
  if (!length(f)) return(setnames(data.table(matrix(character(), 0, length(LABEL_FIELDS))), LABEL_FIELDS))
  x <- rbindlist(lapply(f, function(z) as.data.table(pq_read(z))), use.names = TRUE)
  if (!is.null(coder)) { cid <- coder; x <- x[which(x$coder == cid)] }
  x[order(at, label_id, method = "radix")]
}

# ---- queues ---------------------------------------------------------------------------------------------------------------
label_later <- function(cfg, root, batch_id, unit_id, coder) batch_event(cfg, root, batch_id, "later", coder, list(unit_id = unit_id, coder = coder))
coder_queue <- function(cfg, root, batch, coder) {
  cid <- coder; a <- batch$assignments[which(batch$assignments$coder == cid)][order(queue_pos)]
  done <- labels_read(cfg, root, batch = batch$manifest$id, coder = coder)$unit_id
  f <- file.path(batches_dir(cfg, root), batch$manifest$id, "events.jsonl")
  later <- if (file.exists(f)) { ev <- lapply(readLines(f, warn = FALSE), jsonlite::fromJSON); unlist(lapply(Filter(function(e) identical(e$event, "later") && identical(e$coder, coder), ev), `[[`, "unit_id")) } else character()
  open <- a[!unit_id %in% done]; open[, n_later := vapply(unit_id, function(u) sum(later == u), 0L)]
  list(todo = open[order(n_later, queue_pos)], done = length(unique(done)), total = nrow(a))
}
coder_batches <- function(cfg, root, coder) {
  b <- batches_list(cfg, root); if (!nrow(b)) return(b)
  b[vapply(id, function(i) coder %in% batch_read(cfg, root, i)$assignments$coder, TRUE) & status == "open"]
}

# ---- pools ----------------------------------------------------------------------------------------------------------------
# human labels only (an LLM rater never enters a pool); the train pool never holds a label of a test-split unit (the
# test split is the evaluation set under either information policy) -- those are counted in attr "test_split_excluded"
.human <- function(l) l[!startsWith(coder, "llm:")]
.split_of <- function(set) fifelse(grepl("^train", set), "train", fifelse(grepl("^test", set), "test", set))
gold_pool <- function(cfg, root) { l <- .human(labels_read(cfg, root)); l[purpose %in% c("audit", "gold")] }
train_pool <- function(cfg, root, reuse_audit = FALSE) {
  l <- .human(labels_read(cfg, root)); out <- l[purpose %in% c("train", "coding") | (purpose == "synthetic-review" & status %in% c("accepted", "edited"))]
  if (isTRUE(reuse_audit)) { warning("POOLS: audit labels re-used for training -- they can no longer serve an unbiased quality figure for this model", call. = FALSE)
    out <- rbind(out, l[purpose == "audit"]) }
  ex <- sum(.split_of(out$set) == "test"); out <- out[.split_of(set) != "test"]
  if (ex > 0L) warning(sprintf("POOLS: %d label(s) of test-split units left out of the train pool (evaluation leakage)", ex), call. = FALSE)
  attr(out, "test_split_excluded") <- ex; out
}

# ---- what the card shows --------------------------------------------------------------------------------------------------
# the text of units (the unit table's role texts joined as the default document text); synthetic units carry their text
unit_texts <- function(cfg, root, batch) {
  u <- batch$units; if ("text" %in% names(u)) return(u[, .(unit_id, text, class = class %||% NA_character_)])
  role <- if (grepl("^train", batch$manifest$source$role %||% "test")) "train" else "test"
  pop <- identical(batch$manifest$source$role, "unlabelled")                                                  # task 15 part A2: a population run's units
  uf <- if (pop) proj_path(root, batch$manifest$source$dir) |> file.path("units.parquet") else file.path(units_project_dir(cfg, root), sprintf("units_%s.parquet", role))
  ut <- if (file.exists(uf)) as.data.table(pq_read(uf)) else { rec <- proj_read_records(cfg, proj_path(root, cfg$paths[[role]]), label = FALSE); as.data.table(units_build(cfg, rec, label_col = NULL)$units) }
  ut <- ut[unit_id %in% u$unit_id]; roles <- proj_text_variant_roles(cfg)
  ut[, text := .join_texts(lapply(intersect(roles, names(ut)), function(r) ut[[r]]))]
  ut[, .(unit_id, text, class = NA_character_)]
}
# the role texts of a unit joined into one: empty and repeated parts skipped; ". " only where the text before does not
# already end in a sentence mark (no "..")
.join_texts <- function(cols) {
  if (!length(cols)) return(character()); out <- rep("", length(cols[[1]])); prev <- list()
  for (x in cols) { x <- trimws(ifelse(is.na(x), "", as.character(x))); dup <- logical(length(x)); for (p in prev) dup <- dup | x == p
    add <- nzchar(x) & !dup; sep <- ifelse(nzchar(out), ifelse(grepl("[.!?:;]$", out), " ", ". "), "")
    out[add] <- paste0(out[add], sep[add], x[add]); prev <- c(prev, list(x)) }
  out
}
# a project's non-classes ("00" Uoppgitt): never offered in search or suggestions
.non_class <- function(cfg, code) proj_non_class(cfg, code)
proj_text_variant_roles <- function(cfg) { v <- cfg$text$variants[[proj_default_text_variant(cfg)]]; r <- as.character(unlist(v)); r[r %in% c("primary", "secondary", "name")] }
# top-5 suggestions of the batch's score source for a unit (absent for blind batches -- the caller does not ask)
unit_suggestions <- function(cfg, root, batch, unit_id, k = 5L) {
  run <- batch$manifest$source$run; if (is.null(run)) return(data.table(code = character(), score = numeric(), rank = integer()))
  pop <- identical(batch$manifest$source$role, "unlabelled")                                                  # task 15 part A2: a population run
  dir <- if (pop) proj_path(root, batch$manifest$source$dir) else if (dir.exists(file.path(root, "runs", "crossfit", run))) file.path(root, "runs", "crossfit", run) else file.path(root, "runs", run)
  f <- if (pop) "population_predictions.parquet" else if (file.exists(file.path(dir, "predictions_full.parquet"))) "predictions_full.parquet" else "scores.parquet"
  role <- if (grepl("^train", batch$manifest$source$role %||% "test")) "train" else "test"
  mf <- if (pop) file.path(dir, "members.parquet") else file.path(units_project_dir(cfg, root), sprintf("members_%s.parquet", role))
  mem <- if (file.exists(mf)) as.data.table(pq_read(mf)) else { rec <- proj_read_records(cfg, proj_path(root, cfg$paths[[role]]), label = FALSE); as.data.table(units_build(cfg, rec, label_col = NULL)$members) }
  uid <- unit_id; ids <- as.character(mem$orgnr[which(mem$unit_id == uid)])
  p <- as.data.table(pq_read(file.path(dir, f)))[as.character(doc_id) %in% ids]
  if (!nrow(p)) return(data.table(code = character(), score = numeric(), rank = integer()))
  p <- p[as.character(doc_id) == as.character(doc_id[1])][order(rank)]; p <- p[!.non_class(cfg, code)][seq_len(min(.N, k))]
  p[, .(code, score, rank)]
}

# ---- search: class descriptions (lexical, semantic) and the reference set --------------------------------------------------
class_search_index <- function(cfg, root) {
  key <- proj_default_variant_key(cfg); L <- layers_load_project(cfg, root, need = c(paste0("titles.", key), "notes_includes", "llm_keywords"))
  ids <- intersect(c(paste0("titles.", key), "notes_includes", "llm_keywords"), names(L)); ids <- ids[vapply(ids, function(i) isTRUE(L[[i]]$seen), TRUE)]
  if (!length(ids)) return(NULL)
  base <- unique(L[[ids[1]]]$content[, .(code, div, title = text)], by = "code"); base <- base[!.non_class(cfg, code) & !.non_class(cfg, div)]
  for (i in ids[-1]) base[, (i) := L[[i]]$content$text[match(code, L[[i]]$content$code)]]
  base[, doc := do.call(paste, c(.SD, sep = " ")), .SDcols = setdiff(names(base), c("code", "div"))]
  tok <- .stem_tok(cfg); it <- itoken(base$doc, tokenizer = tok, progressbar = FALSE)
  v <- vocab_vectorizer(create_vocabulary(it)); tf <- TfIdf$new(); M <- .l2_rows(fit_transform(create_dtm(it, v), tf))
  list(codes = base, M = M, vectorizer = v, tfidf = tf, tok = tok, layers = ids)
}
class_search_lexical <- function(ix, query, k = 8L) {
  if (is.null(ix) || !nzchar(trimws(query))) return(data.table())
  q <- .l2_rows(transform(suppressWarnings(create_dtm(itoken(query, tokenizer = ix$tok, progressbar = FALSE), ix$vectorizer)), ix$tfidf))   # a query without a known word: no hit
  s <- as.numeric(ix$M %*% Matrix::t(q)); o <- utils::head(order(-s), k); o <- o[s[o] > 0]
  ix$codes[o, .(code, div, title, score = s[o])]
}
# semantic: mean cached word vector of the query against the cached class concepts; 0 calls (uncached words skipped)
class_search_semantic <- function(cfg, root, query, k = 8L) {
  mid <- cfg$enrich$embeddings$model_id; if (is.null(mid)) return(list(hits = data.table(), note = "no embedding model in this project"))
  L <- tryCatch(layers_load_project(cfg, root, need = c(paste0("titles.", proj_default_variant_key(cfg)), "notes_includes")), error = function(e) conditionMessage(e))
  if (is.character(L)) return(list(hits = data.table(), note = L)); con <- tryCatch(embed_concepts(cfg, L), error = function(e) NULL)
  if (is.null(con)) return(list(hits = data.table(), note = "no class concepts"))
  cache <- "cache/llm/embed"; key <- function(s) file.path(cache, paste0(digest::digest(paste("embed", mid, s, sep = "\x1f"), algo = "sha1", serialize = FALSE), ".json"))
  w <- relatedness_words(cfg, query); have <- w[file.exists(vapply(w, key, "", USE.NAMES = FALSE))]
  ck <- vapply(con$text, key, "", USE.NAMES = FALSE); if (!length(have) || !all(file.exists(ck))) return(list(hits = data.table(), note = sprintf("%d of %d query words in the embedding cache", length(have), length(w))))
  E <- do.call(rbind, lapply(have, function(x) unlist(jsonlite::read_json(key(x))$embedding))); qv <- colMeans(E); qv <- qv / sqrt(sum(qv^2))
  C <- .l2(do.call(rbind, lapply(ck, function(f) unlist(jsonlite::read_json(f)$embedding)))); s <- as.numeric(C %*% qv)
  o <- utils::head(order(-s), k); list(hits = data.table(code = con$class[o], score = s[o]), note = sprintf("%d of %d query words in the embedding cache", length(have), length(w)))
}
# the reference set: labelled TRAIN-split units (text, register label, records); test labels never enter it. Built once
# as a preprocessing artefact (prep/reference_index.rds + .json with declares and the hash of the train units it was
# built from); the card loads it and refuses a stale one.
REFERENCE_INDEX_VERSION <- "reference_index_v2"          # v2: texts joined without ".." (task 12 part C)
REFERENCE_INDEX_DECLARES <- list(files = c("label_store.R", "units.R", "method_tfidf_cosine.R", "text_locale.R", "project.R", "preprocess.R"),
                                 packages = c("data.table", "arrow", "text2vec", "Matrix", "digest", "SnowballC"))
.reference_inputs <- function(cfg, root, read = TRUE) {
  ud <- units_project_dir(cfg, root); uf <- file.path(ud, "units_train.parquet"); lf <- file.path(ud, "labels_train.parquet")
  stored <- file.exists(uf) && file.exists(lf)
  if (stored) { h <- c(units = digest::digest(file = uf, algo = "sha256"), labels = digest::digest(file = lf, algo = "sha256"))
    ut <- if (read) as.data.table(pq_read(uf)); lt <- if (read) as.data.table(pq_read(lf)) }
  else { b <- units_build(cfg, proj_read_records(cfg, proj_path(root, cfg$paths$train))); ut <- as.data.table(b$units); lt <- as.data.table(b$labels)
    h <- c(units = digest::digest(ut, algo = "sha256"), labels = digest::digest(lt, algo = "sha256")) }
  roles <- proj_text_variant_roles(cfg)
  list(units = ut, labels = lt, roles = roles, stored = stored,
       hash = digest::digest(list(REFERENCE_INDEX_VERSION, h, roles, proj_stemmer(cfg), proj_text_locale(cfg)), algo = "sha256"))
}
reference_index <- function(cfg, root, inputs = .reference_inputs(cfg, root)) {
  ut <- copy(inputs$units); lt <- inputs$labels; roles <- intersect(inputs$roles, names(ut))
  ut[, text := .join_texts(lapply(roles, function(r) ut[[r]]))]
  lab <- lt[order(-n)][, .(code = code[1], n_label = sum(n)), by = unit_id]; ut <- merge(ut[, .(unit_id, text, n)], lab, by = "unit_id")
  tok <- .stem_tok(cfg); it <- itoken(ut$text, tokenizer = tok, progressbar = FALSE)
  v <- vocab_vectorizer(prune_vocabulary(create_vocabulary(it), doc_count_min = 2L)); tf <- TfIdf$new(); M <- .l2_rows(fit_transform(create_dtm(it, v), tf))
  list(units = ut, M = M, vectorizer = v, tfidf = tf, tok = tok, set = "train", hash = inputs$hash)
}
reference_index_paths <- function(cfg, root) { d <- prep_dir(cfg, root); list(rds = file.path(d, "reference_index.rds"), json = file.path(d, "reference_index.json")) }
reference_index_build <- function(cfg, root) {
  t0 <- Sys.time(); inp <- .reference_inputs(cfg, root); ix <- reference_index(cfg, root, inp); p <- reference_index_paths(cfg, root)
  dir.create(dirname(p$rds), recursive = TRUE, showWarnings = FALSE); ix$tok <- NULL; saveRDS(ix, p$rds)
  meta <- list(version = REFERENCE_INDEX_VERSION, hash = inp$hash, from = if (inp$stored) "stored unit table (units_train / labels_train)" else "train file (units built)",
               units = nrow(ix$units), vocabulary = ncol(ix$M), roles = as.list(inp$roles), built_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
               seconds = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1), sha256 = digest::digest(file = p$rds, algo = "sha256"),
               declares = REFERENCE_INDEX_DECLARES)
  jsonlite::write_json(meta, p$json, auto_unbox = TRUE, pretty = TRUE); invisible(meta)
}
# the card's reader: list(ix, status = "ok" | "not_built" | "stale" | "changed", meta); never builds
reference_index_load <- function(cfg, root) {
  s <- reference_index_status(cfg, root); if (!identical(s$status, "ok")) return(c(list(ix = NULL), s))
  ix <- readRDS(reference_index_paths(cfg, root)$rds); ix$tok <- .stem_tok(cfg); list(ix = ix, status = "ok", meta = s$meta)
}
# the same checks without reading the index (the Batches screen shows only the state and the unit count; task 15 part B)
reference_index_status <- function(cfg, root) {
  p <- reference_index_paths(cfg, root); if (!file.exists(p$rds) || !file.exists(p$json)) return(list(status = "not_built"))
  meta <- jsonlite::read_json(p$json); if (!identical(meta$hash, .reference_inputs(cfg, root, read = FALSE)$hash)) return(list(status = "stale", meta = meta))
  if (!identical(digest::digest(file = p$rds, algo = "sha256"), meta$sha256)) return(list(status = "changed", meta = meta))
  list(status = "ok", meta = meta)
}
reference_index_job <- function(root, cfg_path, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root); job_progress(stage = "reference index")
  m <- reference_index_build(cfg, root); cat(sprintf("reference index: %d train units, %d terms, %.1f s\n", m$units, m$vocabulary, m$seconds)); invisible(TRUE)
}
# validated workbench labels that may join the reference set: final labels that are codes (single / agreed /
# adjudicated), human, of real units (not synthetic texts), NEVER of a test-split unit
reference_validated <- function(cfg, root) {
  f <- final_labels(cfg, root); empty <- data.table(unit_id = character(), text = character(), code = character(), records = integer(), round = integer(),
                                                   purpose = character(), batch_id = character(), basis = character())
  if (!nrow(f)) { attr(empty, "test_split_excluded") <- 0L; return(empty) }
  f <- f[.is_code(final) & purpose != "synthetic-review"]; ex <- sum(.split_of(f$set) == "test"); f <- f[.split_of(set) != "test"]
  if (!nrow(f)) { attr(empty, "test_split_excluded") <- ex; return(empty) }
  tx <- rbindlist(lapply(unique(f$batch_id), function(i) cbind(batch_id = i, unit_texts(cfg, root, batch_read(cfg, root, i))[, .(unit_id, text)])))
  out <- merge(f, tx, by = c("batch_id", "unit_id"))[, .(unit_id, text, code = final, records = n_records, round, purpose, batch_id, basis)]
  attr(out, "test_split_excluded") <- ex; out
}
reference_search <- function(ix, query, k = 5L, validated = NULL) {
  if (is.null(ix) || !nzchar(trimws(query))) return(data.table())
  tr <- function(x) .l2_rows(transform(suppressWarnings(create_dtm(itoken(x, tokenizer = ix$tok, progressbar = FALSE), ix$vectorizer)), ix$tfidf))
  q <- tr(query); s <- as.numeric(ix$M %*% Matrix::t(q)); o <- utils::head(order(-s), k); o <- o[s[o] > 0]
  out <- ix$units[o, .(text, code, records = n, score = s[o], source = "register", round = NA_integer_, purpose = NA_character_)]
  if (!is.null(validated) && nrow(validated)) { sv <- as.numeric(tr(validated$text) %*% Matrix::t(q)); ov <- utils::head(order(-sv), k); ov <- ov[sv[ov] > 0]
    out <- rbind(validated[ov, .(text, code, records, score = sv[ov], source = "label", round = as.integer(round), purpose)], out)[order(-score)][seq_len(min(.N, k))] }
  out
}
