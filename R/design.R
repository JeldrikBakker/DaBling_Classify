# R/design.R -- the DESIGN grammar of screen 4 (task 13 part A): building blocks, parser, declarations, design files.
#
# A design is the rows of a results table, written BEFORE anything runs. One line per row (pipeline):
#   A -> B          one after another: a preprocessing chain, or a CASCADE when B takes only what A leaves
#   A + B -> C      in parallel, always followed by a combiner C
#   B (< 0.8)       a condition on B: B gets the records whose score of the previous step is below 0.8;
#                   also (not found) and (top 10) (a shortlist of the previous step's candidates)
#   layers[a+b]     the class-text layers of the label-free scorers
# Five kinds of building block (DESIGN_BLOCKS): preprocessing, representation, layers, method, combiner.
#
# Parsing gives a CANONICAL row object (the same for every way of writing a row; design_row_text() writes it back):
#   - tf-idf(max over codes) == tf-idf -> cosine(max over codes) == cosine(max over codes): the scorer is explicit;
#   - a shortlist is a property of the edge: cosine (top 10) -> RAG == cosine -> RAG (top 10);
#   - register -> B without a condition is the cascade register -> B (not found) (marked implicit).
# Invalid rows are EXPLAINED (design_parse()$rows[[i]]$errors), never refused without a reason.
#
# Per row the declarations (design_declare()): per step whether it learns, on which split it is fitted (train / dev /
# out-of-fold) -- the code routes this, not the user --, LLM calls per record, availability, files and packages (from the
# blocks' `declares`, v2 rule 8), the registered method it resolves to, and the time of its last measured run.
# A design file (experiments/<project>/<name>_v<n>.yml) stores rows, splits version, layer versions, constraints, the one
# objective metric and the information policy; it is written before the run and never overwritten (a change = a new
# version). Building blocks of parts B-D are declared here as planned (available = FALSE, with the part that builds them).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

DESIGN_OBJECTIVES <- c("top1", "macro_f1", "coverage95")
DESIGN_KINDS <- c("preprocessing", "representation", "layers", "method", "combiner")

# ---- the building blocks ---------------------------------------------------------------------------------------------
# learns: FALSE | "train" | "dev" | "out-of-fold"; tunes: the metric a tuning step optimises on dev (must equal the
# design's objective); llm: LLM calls per record it receives; uses: "class_text" (scores against class texts),
# "representation" (needs a document representation); method: the registered method id for single-method rows
.blk <- function(kind, aliases, learns = FALSE, declares, available = TRUE, part = NA_character_, llm = 0, tunes = NA_character_,
                 uses = character(), method = NA_character_, prep = NA_character_, note = "")
  list(kind = kind, aliases = aliases, learns = learns, declares = declares, available = available, part = part, llm = llm,
       tunes = tunes, uses = uses, method = method, prep = prep, note = note)
DESIGN_BLOCKS <- list(
  # preprocessing (R/preprocess.R; split compounds learns its word frequencies on train)
  lowercase       = .blk("preprocessing", c("lowercase", "lower-case"), declares = list(files = "preprocess.R", packages = "stringi"), prep = "lowercase"),
  stemming        = .blk("preprocessing", c("stemming", "stem"), declares = list(files = "preprocess.R", packages = "SnowballC"), prep = "stem"),
  lemmatise       = .blk("preprocessing", c("lemmatise", "lemmatize", "lemmatisation"), declares = list(files = "preprocess.R", packages = "udpipe"), prep = "lemmatise"),
  split_compounds = .blk("preprocessing", c("split compounds", "compound split", "compound splitting"), learns = "train",
                         declares = list(files = "preprocess.R", packages = c("data.table", "stringi", "arrow", "digest")), prep = "compound_split"),
  bigrams         = .blk("preprocessing", c("bigrams", "ngram", "ngrams"), declares = list(files = "preprocess.R", packages = "text2vec"), prep = "ngram"),
  # representation (vocabulary / IDF from train)
  tfidf           = .blk("representation", c("tf-idf", "tfidf"), learns = "train", declares = list(files = c("method_tfidf_cosine.R"), packages = c("text2vec", "Matrix"))),
  embeddings      = .blk("representation", c("embeddings", "embedding"), learns = FALSE, available = FALSE, part = "later (document embeddings: an external-call experiment, needs an estimate and permission)",
                         declares = list(files = c("layers_embed.R", "llm_provider.R"), packages = c("httr2", "digest"))),
  # class-text layers (R/layers.R)
  layers          = .blk("layers", "layers", declares = list(files = "layers.R", packages = "data.table")),
  # methods
  majority        = .blk("method", c("majority", "majority class"), learns = "train", declares = list(files = "registry.R", packages = "data.table"), method = "M0a_majority"),
  register        = .blk("method", c("register", "register lookup", "lookup"), learns = "train", part = "13B", method = NA_character_,
                         declares = list(files = c("methods_b.R", "registry.R"), packages = "data.table"), note = "register(exact) / register(fuzzy) over the reference set; (not found) for the rest"),
  cosine          = .blk("method", c("cosine"), declares = list(files = c("method_tfidf_cosine.R", "layers.R"), packages = c("text2vec", "Matrix")), uses = c("class_text", "representation")),
  bm25            = .blk("method", c("BM25", "bm25"), learns = "train", part = "13B", declares = list(files = c("methods_b.R", "method_tfidf_cosine.R", "layers.R"), packages = c("Matrix", "text2vec", "stopwords")), uses = "class_text",
                         note = "IDF from train; k1 = 1.2, b = 0.75"),
  logreg          = .blk("method", c("logreg", "logistic regression"), learns = "train", tunes = c("top1", "macro_f1"),
                         declares = list(files = "method_tfidf_logreg.R", packages = c("text2vec", "Matrix", "LiblineaR", "SparseM")), method = "M0b_tfidf_logreg", note = "cost tuned on dev on the design's objective"),
  fasttext        = .blk("method", c("fastText", "fasttext"), learns = "train", tunes = "top1", declares = list(files = "method_fasttext.R", packages = "fastText"), method = "M3_fasttext",
                         note = "settings from the dev grid; the grid records the dev accuracy only, so it tunes on top1 only"),
  knn             = .blk("method", c("kNN", "knn"), learns = "train", part = "13B", declares = list(files = c("methods_b.R", "method_tfidf_cosine.R"), packages = c("Matrix", "text2vec", "stopwords")),
                         note = "on tf-idf, chunked against train (0 calls)"),
  rag             = .blk("method", c("RAG", "rag"), learns = FALSE, part = "13C", llm = 1,
                         declares = list(files = c("rag.R", "design_exec.R", "llm_provider.R", "llm_ollama.R", "llm_rater.R", "label_store.R", "synthetic.R", "cost.R"),
                                         packages = c("httr2", "jsonlite", "digest", "text2vec", "Matrix", "data.table")),
                         note = "LLM chooses among the previous step's top k + the example classes (classify_rag_v1.1); examples from the train core; confidence = token probability; calibrated on dev; production policy"),
  # combiners (fitted on dev or out-of-fold, never on test)
  vote            = .blk("combiner", c("vote", "voting"), part = "13B", declares = list(files = c("design_exec.R", "design_exec_comb.R"), packages = "data.table"), note = "top-1 votes; ties by RRF"),
  rrf             = .blk("combiner", c("RRF", "rrf", "reciprocal rank fusion"), part = "13B", declares = list(files = c("design_exec.R", "design_exec_comb.R"), packages = "data.table"), note = "k = 60"),
  stack           = .blk("combiner", c("stack", "stacking"), learns = "dev", part = "13B",
                         declares = list(files = c("design_exec.R", "design_exec_comb.R"), packages = c("data.table", "LiblineaR")), note = "pointwise logistic model on the members' scores and ranks; cross-fitted in K folds within dev; no tuning (fixed cost)"),
  rerank          = .blk("combiner", c("rerank", "reranker"), learns = "dev", part = "13B (model) / 13C (llm)", declares = list(files = c("design_exec.R", "design_exec_comb.R"), packages = c("data.table", "LiblineaR")),
                         note = "rerank(model): pointwise logistic reranker with ranks, votes and the train prior, cross-fitted in K folds within dev; rerank(llm): LLM calls (part C)"),
  ensemble_select = .blk("combiner", c("ensemble_select", "ensemble select", "ensemble selection"), learns = "out-of-fold", tunes = c("top1", "macro_f1"), part = "13B",
                         declares = list(files = c("design_exec.R", "design_exec_comb.R", "crossfit.R"), packages = "data.table"), note = "Caruana hill-climbing on out-of-fold predictions of the train core"),
  # prior_adjust (part D1): a post step -- scores corrected towards the train class shares, alpha tuned on dev
  prior_adjust    = .blk("method", c("prior_adjust", "prior adjust", "prior"), learns = "dev", tunes = c("top1", "macro_f1"), part = "13D",
                         declares = list(files = c("design_exec.R", "design_exec_prior.R", "metrics.R"), packages = "data.table"),
                         note = "s'(c) = s(c) * (train share / predicted share)^alpha; alpha tuned on dev (grid 0-2, start 0.5); needs labels; shares before / after reported"),
  # the top-2 tie-breaker (a post step on the previous scorer: no condition, not first)
  tiebreak        = .blk("method", c("tiebreak", "tie-break", "tiebreaker"), part = "13B", declares = list(files = c("design_exec.R", "design_exec_tiebreak.R", "layers.R", "method_tfidf_cosine.R"), packages = c("data.table", "text2vec", "Matrix")),
                         note = "top-2 classes that are neighbours (seen neighbour map) and closer than delta: re-scored on the neighbours' own seen layers"))
# layer aliases of the grammar (the ids themselves are always accepted): notes = the includes part of the notes,
# llm = the LLM keywords and typical descriptions; titles.default / titles.second = the configured title variants
# methods that build their own document representation: a representation step before them is explained, not guessed
DESIGN_POST_BLOCKS <- c("tiebreak", "prior_adjust")          # steps that act on the previous scorer's ranking
DESIGN_OWN_REPRESENTATION <- c("logreg", "fasttext", "register", "bm25", "majority")
DESIGN_LAYER_ALIASES <- list(notes = "notes_includes", llm = c("llm_keywords", "llm_typical"))

.dnorm <- function(x) gsub("\\s+", " ", trimws(tolower(x)))
design_block_id <- function(name) {
  n <- .dnorm(name); hit <- names(DESIGN_BLOCKS)[vapply(DESIGN_BLOCKS, function(b) n %in% tolower(b$aliases), TRUE)]
  if (length(hit)) hit[1] else NA_character_
}
.design_suggest <- function(name) {
  al <- unlist(lapply(DESIGN_BLOCKS, function(b) stats::setNames(tolower(b$aliases), rep(b$aliases[1], length(b$aliases)))))
  h <- agrep(.dnorm(name), al, max.distance = 0.3); s <- unique(names(al)[h])
  if (length(s)) sprintf(" (did you mean %s?)", paste(head(s, 3), collapse = " / ")) else ""
}

# ---- splitting at the top level (outside brackets) ------------------------------------------------------------------
.dsplit <- function(s, sep) {
  ch <- strsplit(s, "")[[1]]; depth <- 0L; out <- character(); cur <- ""; i <- 1L; L <- length(ch); k <- nchar(sep)
  while (i <= L) { c1 <- ch[i]
    if (c1 %in% c("(", "[")) depth <- depth + 1L else if (c1 %in% c(")", "]")) depth <- depth - 1L
    if (depth == 0L && i + k - 1L <= L && identical(paste(ch[i:(i + k - 1L)], collapse = ""), sep)) { out <- c(out, cur); cur <- ""; i <- i + k; next }
    cur <- paste0(cur, c1); i <- i + 1L }
  if (depth != 0L) return(structure(trimws(c(out, cur)), unbalanced = TRUE))
  trimws(c(out, cur))
}
# a parenthesised group: a CONDITION if it is "< t", "top k" or "not found", else the block's arguments
.dcond <- function(g) {
  g <- .dnorm(g)
  if (grepl("^<\\s*[0-9.]+$", g)) return(list(type = "below", t = as.numeric(sub("^<\\s*", "", g))))
  if (grepl("^top\\s+[0-9]+$", g)) return(list(type = "top", k = as.integer(sub("^top\\s+", "", g))))
  if (g %in% c("not found", "notfound")) return(list(type = "not_found"))
  NULL
}
.dargs <- function(g) {
  parts <- trimws(strsplit(g, ",", fixed = TRUE)[[1]]); parts <- parts[nzchar(parts)]
  nm <- ifelse(grepl("=", parts, fixed = TRUE), trimws(sub("=.*$", "", parts)), ""); val <- ifelse(nzchar(nm), trimws(sub("^[^=]*=", "", parts)), parts)
  list(positional = .dnorm(val[!nzchar(nm)]), named = as.list(stats::setNames(.dnorm(val[nzchar(nm)]), .dnorm(nm[nzchar(nm)]))))
}

# one branch: name [layers] (group) (group)
.dbranch <- function(s, errs) {
  m <- regmatches(s, regexec("^([^()\\[\\]]+?)\\s*(\\[([^\\]]*)\\])?\\s*((\\([^()]*\\)\\s*)*)$", s, perl = TRUE))[[1]]
  if (!length(m)) return(list(block = NULL, errors = c(errs, sprintf("cannot read '%s'", s))))
  name <- trimws(m[2]); id <- design_block_id(name)
  if (is.na(id)) return(list(block = NULL, errors = c(errs, sprintf("unknown building block '%s'%s", name, .design_suggest(name)))))
  groups <- regmatches(m[5], gregexpr("\\(([^()]*)\\)", m[5]))[[1]]; groups <- substr(groups, 2L, nchar(groups) - 1L)
  cond <- NULL; args <- list(positional = character(), named = list())
  for (g in groups) { cd <- .dcond(g)
    if (!is.null(cd)) { if (!is.null(cond)) errs <- c(errs, sprintf("'%s' has two conditions", name)); cond <- cd }
    else { if (length(args$positional) || length(args$named)) errs <- c(errs, sprintf("'%s' has two argument groups", name)); args <- .dargs(g) } }
  lay <- character()
  if (nzchar(m[3])) {
    if (!identical(id, "layers")) errs <- c(errs, sprintf("only layers[...] takes a layer list ('%s' does not)", name))
    lay <- trimws(strsplit(m[4], "+", fixed = TRUE)[[1]]); lay <- lay[nzchar(lay)]
    if (!length(lay)) errs <- c(errs, "layers[] is empty")
  } else if (identical(id, "layers")) errs <- c(errs, "layers needs a list: layers[titles+notes]")
  list(block = list(id = id, kind = DESIGN_BLOCKS[[id]]$kind, args = args, layers = lay, cond = cond), errors = errs)
}

# ---- parse one row -> canonical object + explanations ---------------------------------------------------------------
design_parse_row <- function(text, policy = "research") {
  errs <- character(); warn <- character(); text <- trimws(text)
  st <- .dsplit(text, "->")
  if (isTRUE(attr(st, "unbalanced"))) return(list(text = text, ok = FALSE, errors = "unbalanced brackets", warnings = character(), stages = list()))
  if (any(!nzchar(st))) return(list(text = text, ok = FALSE, errors = "an empty step around '->'", warnings = character(), stages = list()))
  stages <- list()
  for (s in st) { br <- .dsplit(s, "+"); if (any(!nzchar(br))) { errs <- c(errs, sprintf("an empty branch around '+' in '%s'", s)); next }
    bl <- list(); for (b in br) { r <- .dbranch(b, character()); errs <- c(errs, r$errors); if (!is.null(r$block)) bl[[length(bl) + 1L]] <- r$block }
    if (length(bl) == length(br)) stages[[length(stages) + 1L]] <- list(branches = bl) }
  if (length(errs)) return(list(text = text, ok = FALSE, errors = unique(errs), warnings = warn, stages = stages))

  # canonical form 1: the scorer is explicit. A representation that is not followed by a scorer that takes it (cosine,
  # kNN) is followed by cosine with the representation's arguments and condition; a cosine / kNN without a
  # representation before it gets tf-idf
  E <- list(positional = character(), named = list()); takes_rep <- c("cosine", "knn"); can <- list(); has_rep <- FALSE
  for (i in seq_along(stages)) { s <- stages[[i]]; b <- s$branches[[1]]
    if (length(s$branches) == 1L && identical(b$kind, "representation")) {
      has_rep <- TRUE; nxt <- if (i < length(stages) && length(stages[[i + 1L]]$branches) == 1L) stages[[i + 1L]]$branches[[1]]$id else ""
      own <- if (i < length(stages)) vapply(stages[[i + 1L]]$branches, `[[`, "", "id") else character()
      own <- own[own %in% DESIGN_OWN_REPRESENTATION]
      if (length(b$args$positional) || length(b$args$named) || !is.null(b$cond)) own <- character()   # tf-idf(max over codes) is a scorer itself: a cascade may follow
      if (length(own)) { errs <- c(errs, sprintf("%s builds its own representation; write %s", DESIGN_BLOCKS[[own[1]]]$aliases[1], DESIGN_BLOCKS[[own[1]]]$aliases[1])); can <- c(can, list(s)); next }
      if (!nxt %in% takes_rep) {
        cos <- list(id = "cosine", kind = "method", args = b$args, layers = character(), cond = b$cond); b$args <- E; b$cond <- NULL
        can <- c(can, list(list(branches = list(b))), list(list(branches = list(cos)))); next } }
    if (length(s$branches) == 1L && b$id %in% takes_rep && !has_rep) { can <- c(can, list(list(branches = list(list(id = "tfidf", kind = "representation", args = E, layers = character(), cond = NULL))))); has_rep <- TRUE }
    can <- c(can, list(s)) }
  stages <- can
  # canonical form 2: a shortlist (top k) belongs to the edge -> it is stored on the RECEIVING step; on the last step it
  # limits the output ranking
  for (i in seq_along(stages)) for (j in seq_along(stages[[i]]$branches)) { cd <- stages[[i]]$branches[[j]]$cond
    if (!is.null(cd) && identical(cd$type, "top") && i < length(stages) && length(stages[[i]]$branches) == 1L && .dscorer(stages[[i]]$branches[[1]])) {
      nb <- stages[[i + 1L]]$branches
      if (length(nb) == 1L && is.null(nb[[1]]$cond)) { stages[[i]]$branches[[j]]$cond <- NULL; stages[[i + 1L]]$branches[[1]]$cond <- cd } } }

  # rules
  kinds <- lapply(stages, function(s) vapply(s$branches, `[[`, "", "kind")); ids <- lapply(stages, function(s) vapply(s$branches, `[[`, "", "id"))
  first_scorer <- NA_integer_
  for (i in seq_along(stages)) { k <- kinds[[i]]; id <- ids[[i]]; s <- stages[[i]]
    if (length(k) > 1L) {
      if (!all(k == "method")) errs <- c(errs, sprintf("'+' combines methods only (step %d has %s)", i, paste(unique(k[k != "method"]), collapse = ", ")))
      if (i == length(stages) || !identical(kinds[[i + 1L]], "combiner"))
        errs <- c(errs, sprintf("'%s' runs in parallel and needs a combiner next (-> vote / RRF / stack / rerank(model) / ensemble_select)", paste(id, collapse = " + ")))
      if (any(vapply(s$branches, function(b) !is.null(b$cond), TRUE))) errs <- c(errs, "a condition applies to a single step, not to one branch of '+'") }
    if (identical(k, "combiner") && (i == 1L || length(kinds[[i - 1L]]) < 2L))
      errs <- c(errs, sprintf("the combiner '%s' needs parallel inputs: A + B -> %s", id, id))
    nxt_takes <- i < length(stages) && length(stages[[i + 1L]]$branches) == 1L && stages[[i + 1L]]$branches[[1]]$id %in% c("cosine", "knn")
    if (any(k %in% c("preprocessing", "representation", "layers")) && !is.na(first_scorer) && !(identical(k, "representation") && nxt_takes))
      errs <- c(errs, sprintf("'%s' (%s) comes after a method; preprocessing, representation and layers come first", id[1], k[1]))
    if (any(k %in% c("method", "combiner")) && is.na(first_scorer)) first_scorer <- i
    for (b in s$branches) { cd <- b$cond
      if (!is.null(cd) && !identical(cd$type, "top") && (is.na(first_scorer) || first_scorer == i))
        errs <- c(errs, sprintf("the condition on '%s' needs a score of a previous step (A -> %s (%s))", b$id, b$id, if (identical(cd$type, "below")) paste("<", cd$t) else "not found"))
      if (!is.null(cd) && identical(cd$type, "below") && !(cd$t > 0 && cd$t < 1)) errs <- c(errs, sprintf("the threshold (< %s) must lie between 0 and 1", cd$t))
      if (!is.null(cd) && identical(cd$type, "top") && cd$k < 1L) errs <- c(errs, "(top k) needs k >= 1")
      if (!is.null(cd) && identical(cd$type, "not_found") && (i == 1L || !all(ids[[i - 1L]] == "register")))
        errs <- c(errs, sprintf("(not found) follows a register lookup: register -> %s (not found)", b$id))
      if (identical(b$kind, "layers") && !any(vapply(stages[seq_along(stages) > i], function(x) any(vapply(x$branches, function(y) "class_text" %in% DESIGN_BLOCKS[[y$id]]$uses, TRUE)), TRUE)))
        errs <- c(errs, "layers[...] feed a class-text scorer (tf-idf / cosine, BM25) that follows them")
      if (identical(b$id, "split_compounds") && any(vapply(stages[seq_len(i - 1L)], function(x) any(vapply(x$branches, function(y) identical(y$id, "stemming"), TRUE)), TRUE)))
        errs <- c(errs, "split compounds comes before stemming (the splitter needs the full words)")
      if (identical(b$id, "rerank") && !length(b$args$positional) && !length(b$args$named)) errs <- c(errs, "rerank needs its reranker: rerank(model) or rerank(llm)")
      if (identical(b$id, "cosine")) { a <- b$args$positional
        if (length(a) && !all(a %in% c("max over codes", "one vector"))) errs <- c(errs, sprintf("cosine/tf-idf takes (max over codes) or (one vector), not (%s)", paste(a, collapse = ", "))) } } }
  for (i in seq_along(stages)) for (b in stages[[i]]$branches) if (b$id %in% DESIGN_POST_BLOCKS) {
    if (length(stages[[i]]$branches) > 1L) errs <- c(errs, sprintf("%s follows one scorer, not a branch of '+'", b$id))
    else if (i == 1L || !all(kinds[[i - 1L]] %in% c("method", "combiner"))) errs <- c(errs, if (identical(b$id, "tiebreak")) "tiebreak re-orders the top 2 of the step before it: write <scorer> -> tiebreak" else sprintf("%s corrects the scores of the step before it: write <scorer> -> %s", b$id, b$id))
    if (!is.null(b$cond)) errs <- c(errs, if (identical(b$id, "tiebreak")) "tiebreak takes no condition (it acts on neighbouring top-2 classes closer than delta: tiebreak(delta = 0.1))" else sprintf("%s takes no condition", b$id)) }
  if (ids[[1]][1] %in% DESIGN_POST_BLOCKS) first_scorer <- NA_integer_
  if (is.na(first_scorer)) errs <- c(errs, "the row has no method: it needs at least one scorer (e.g. majority, logreg, tf-idf)")
  # preprocessing and layers act on the class-text and tf-idf scorers (cosine, BM25, kNN); before methods with their own
  # representation only they would do nothing -- explained, not ignored
  pre <- which(vapply(kinds, function(k) all(k %in% c("preprocessing", "layers")), TRUE))
  if (length(pre) && !any(vapply(stages[seq_along(stages) > min(pre)], function(x) any(vapply(x$branches, function(y) y$id %in% c("cosine", "bm25", "knn"), TRUE)), TRUE)))
    errs <- c(errs, sprintf("'%s' acts on the class-text and tf-idf scorers (tf-idf / cosine, BM25, kNN); %s builds its own representation", ids[[min(pre)]][1],
                            paste(unique(unlist(ids)[unlist(ids) %in% DESIGN_OWN_REPRESENTATION]), collapse = ", ")))
  # cascades: method -> method needs a condition; register -> B gets (not found) implicitly
  for (i in seq_along(stages)[-1L]) if (identical(kinds[[i]], "method") && !all(ids[[i]] %in% DESIGN_POST_BLOCKS) && all(kinds[[i - 1L]] %in% c("method", "combiner"))) {
    b <- stages[[i]]$branches[[1]]
    if (is.null(b$cond)) {
      if (all(ids[[i - 1L]] == "register")) { stages[[i]]$branches[[1]]$cond <- list(type = "not_found", implicit = TRUE) }
      else errs <- c(errs, sprintf("'%s -> %s' is a cascade: '%s' needs a condition (< t), (not found) or (top k)", paste(ids[[i - 1L]], collapse = " + "), b$id, b$id)) } }
  # (not found) after a register lookup is the cascade's own condition: the same object written or not
  for (i in seq_along(stages)[-1L]) { cd <- stages[[i]]$branches[[1]]$cond
    if (length(stages[[i]]$branches) == 1L && !is.null(cd) && identical(cd$type, "not_found") && all(ids[[i - 1L]] == "register")) stages[[i]]$branches[[1]]$cond <- list(type = "not_found", implicit = TRUE) }
  # one fixed shape per block (a NULL assigned to a list element removes it; empty arguments are list())
  stages <- lapply(stages, function(s) list(branches = lapply(s$branches, function(b)
    list(id = b$id, kind = b$kind, args = list(positional = as.character(b$args$positional %||% character()), named = if (length(b$args$named)) b$args$named else list()),
         layers = as.character(b$layers %||% character()), cond = b$cond))))
  # information policy (spec 4B-bis): under `research` the reference list is a baseline only
  if (identical(policy, "research") && "register" %in% unlist(ids) && length(stages) > 1L)
    errs <- c(errs, "information policy 'research': the reference list (register) is a baseline only, not a step of a pipeline (use the production policy)")
  # part C: RAG shows coded examples of the labelled reference set in its prompt -- the reference set as an example
  # pool is production-only (spec 4B-bis)
  if (identical(policy, "research") && "rag" %in% unlist(ids))
    errs <- c(errs, "information policy 'research': RAG uses the labelled reference set as its example pool, which the production policy allows (spec 4B-bis)")
  list(text = text, ok = !length(errs), errors = unique(errs), warnings = warn, stages = stages, canonical = if (!length(errs)) design_row_text(list(stages = stages)) else NA_character_)
}
.dscorer <- function(b) b$kind %in% c("method", "combiner")

# the canonical text of a row object (the inverse of the parser on canonical rows)
design_row_text <- function(row) {
  one <- function(b) {
    al <- DESIGN_BLOCKS[[b$id]]$aliases[1]; s <- if (identical(b$id, "layers")) sprintf("layers[%s]", paste(b$layers, collapse = "+")) else al
    a <- c(b$args$positional, if (length(b$args$named)) paste0(names(b$args$named), " = ", unlist(b$args$named)))
    if (length(a)) s <- sprintf("%s(%s)", s, paste(a, collapse = ", "))
    cd <- b$cond
    if (!is.null(cd) && !isTRUE(cd$implicit)) s <- paste0(s, switch(cd$type, below = sprintf(" (< %s)", format(cd$t)), top = sprintf(" (top %d)", cd$k), not_found = " (not found)"))
    s }
  paste(vapply(row$stages, function(s) paste(vapply(s$branches, one, ""), collapse = " + "), ""), collapse = " -> ")
}

# a whole design text: one row per non-empty line; lines starting with # are comments
design_parse <- function(text, policy = "research") {
  lines <- trimws(unlist(strsplit(paste(text, collapse = "\n"), "\n", fixed = TRUE))); lines <- lines[nzchar(lines) & !startsWith(lines, "#")]
  rows <- lapply(lines, design_parse_row, policy = policy)
  can <- vapply(rows, function(r) r$canonical %||% NA_character_, ""); dup <- duplicated(can) & !is.na(can)
  for (i in which(dup)) rows[[i]]$warnings <- c(rows[[i]]$warnings, sprintf("the same pipeline as row %d", match(can[i], can)))
  list(rows = rows, ok = all(vapply(rows, `[[`, TRUE, "ok")), n = length(rows))
}

# ---- the builder: click-to-insert (spec, trunk-test round 1) -- the inserted text is parsed like typed text -------------
DESIGN_BUILDER <- c("stemming", "split compounds", "tf-idf", "BM25", "embeddings", "layers[titles+notes]", "register", "logreg", "fastText", "kNN", "RAG",
                    "rerank(llm)", "->", "+", "(< 0.8)", "(top 10)", "(not found)", "vote", "RRF", "stack", "ensemble_select", "majority", "cosine(max over codes)")
# insert a builder token at the cursor (0-based character position; NULL = the end), with a space where needed
design_builder_insert <- function(text, token, cursor = NULL) {
  pos <- cursor %||% nchar(text); before <- substr(text, 1L, pos); after <- substr(text, pos + 1L, nchar(text))
  sep <- if (!nzchar(before) || endsWith(before, "\n") || endsWith(before, " ")) "" else " "
  list(text = paste0(before, sep, token, after), cursor = nchar(before) + nchar(sep) + nchar(token))
}

# ---- resolution: which registered method a row is (the ladder rungs, the baselines) -----------------------------------
.design_row_signature <- function(row, cfg = NULL) {
  ids <- unlist(lapply(row$stages, function(s) vapply(s$branches, `[[`, "", "id")))
  if (length(row$stages) == 1L && length(ids) == 1L && !is.na(DESIGN_BLOCKS[[ids]]$method)) return(list(method = DESIGN_BLOCKS[[ids]]$method))
  sc <- Filter(function(s) length(s$branches) == 1L && identical(s$branches[[1]]$id, "cosine"), row$stages)
  if (length(sc) != 1L || !identical(ids[length(ids)], "cosine") || any(!ids %in% c("stemming", "split_compounds", "tfidf", "layers", "cosine"))) return(NULL)
  cos <- sc[[1]]$branches[[1]]; if (!is.null(cos$cond)) return(NULL)
  tok <- if ("split_compounds" %in% ids && "stemming" %in% ids) "stem_split" else if ("stemming" %in% ids) "stem" else if ("split_compounds" %in% ids) return(NULL) else "word"
  lay <- unlist(lapply(Filter(function(s) identical(s$branches[[1]]$id, "layers"), row$stages), function(s) s$branches[[1]]$layers))
  lay <- if (length(lay)) lay else "titles"
  key <- "default"; out <- character()
  for (l in lay) { if (!is.null(DESIGN_LAYER_ALIASES[[l]])) { out <- c(out, DESIGN_LAYER_ALIASES[[l]]); next }
    if (startsWith(l, "titles.")) { v <- sub("^titles\\.", "", l)
      k <- if (v %in% c("default", "second")) v else if (!is.null(cfg)) { if (identical(v, proj_default_variant_key(cfg))) "default" else "second" } else paste0("variant:", v)
      key <- k; out <- c(out, "titles"); next }
    out <- c(out, l) }
  list(rep = if ("max over codes" %in% cos$args$positional) "max_over_codes" else "one_vector", tok = tok, key = key, layers = unique(out))
}
design_resolve_row <- function(row, cfg = NULL) {
  if (!isTRUE(row$ok %||% TRUE)) return(NA_character_)
  sig <- .design_row_signature(row, cfg); if (is.null(sig)) return(NA_character_)
  if (!is.null(sig$method)) return(sig$method)
  for (id in ls(method_registry)) { r <- get_method(id)$rung
    if (is.null(r) || !all(names(r) %in% c("rep", "tok", "key", "layers", "selectable"))) next
    if (identical(r$rep, sig$rep) && identical(r$tok, sig$tok) && identical(r$key, sig$key) && setequal(r$layers, sig$layers) && length(r$layers) == length(sig$layers)) return(id) }
  NA_character_
}

# ---- declarations per row ----------------------------------------------------------------------------------------------
.fit_on <- function(b) { l <- DESIGN_BLOCKS[[b$id]]$learns
  if (identical(b$id, "rerank") && "llm" %in% b$args$positional) return("-")
  if (isFALSE(l)) "-" else switch(l, train = "train", dev = "dev (cross-fitted in K folds)", `out-of-fold` = "out-of-fold (task-12 cross-fit on train)", l) }
.llm_per_record <- function(b) { n <- DESIGN_BLOCKS[[b$id]]$llm + if (identical(b$id, "rerank") && "llm" %in% b$args$positional) 1 else 0
  if (!n) return(list(value = 0, bound = "0"))
  cd <- b$cond
  if (!is.null(cd) && identical(cd$type, "below")) list(value = n, bound = sprintf("<= %s (only the records below %s; share measured on dev)", n, cd$t))
  else if (!is.null(cd) && identical(cd$type, "not_found")) list(value = n, bound = sprintf("<= %s (only the records not found)", n))
  else list(value = n, bound = as.character(n)) }
# the last measured time of a registered method in this project (summary.json of its latest run); NA = not measured
design_last_time <- function(cfg, root, method_id) {
  if (is.na(method_id) || is.null(root)) return(list(seconds = NA_real_, mode = NA_character_, run = NA_character_))
  d <- list.dirs(file.path(root, "runs"), recursive = FALSE); d <- rev(sort(d[grepl("^[0-9]{8}_[0-9]{6}_", basename(d))]))
  for (x in d) { f <- file.path(x, "summary.json"); if (!file.exists(f)) next
    s <- tryCatch(jsonlite::read_json(f), error = function(e) NULL); if (!identical(s$method, method_id)) next
    pc <- tryCatch(yaml::read_yaml(file.path(x, "config.yml"))$project$name, error = function(e) NULL)
    if (!identical(pc, cfg$project$name)) next
    return(list(seconds = as.numeric(s$total_seconds %||% NA), mode = s$mode %||% NA_character_, run = basename(x))) }
  list(seconds = NA_real_, mode = NA_character_, run = NA_character_)
}
design_declare <- function(row, cfg = NULL, root = NULL, objective = "top1") {
  if (!isTRUE(row$ok)) return(list(steps = data.table(), resolves_to = NA_character_, runnable = FALSE, errors = row$errors))
  steps <- rbindlist(lapply(seq_along(row$stages), function(i) rbindlist(lapply(row$stages[[i]]$branches, function(b) {
    B <- DESIGN_BLOCKS[[b$id]]; lp <- .llm_per_record(b)
    tun <- if (all(is.na(B$tunes))) NA_character_ else b$args$named$tune %||% objective        # a tuning step tunes on the design's objective by default
    cd <- b$cond; cond <- if (is.null(cd)) "" else switch(cd$type, below = sprintf("< %s", cd$t), top = sprintf("top %d", cd$k), not_found = if (isTRUE(cd$implicit)) "not found (implicit)" else "not found")
    data.table(stage = i, block = b$id, kind = B$kind, label = design_row_text(list(stages = list(list(branches = list(b))))), condition = cond,
               learns = !isFALSE(B$learns) && !identical(.fit_on(b), "-"), fit_on = .fit_on(b), tunes_on_dev = tun %||% NA_character_,
               tunable = paste(B$tunes[!is.na(B$tunes)], collapse = " / "),
               llm_calls_per_record = lp$bound, llm_max = lp$value, available = isTRUE(B$available) && !(identical(b$id, "rerank") && "llm" %in% b$args$positional),
               built_in = if (isTRUE(B$available) && !(identical(b$id, "rerank") && "llm" %in% b$args$positional)) "yes" else sprintf("planned (%s)", if (identical(b$id, "rerank")) "13C" else B$part),
               files = paste(B$declares$files, collapse = ", "), packages = paste(B$declares$packages, collapse = ", ")) }))))
  res <- design_resolve_row(row, cfg)
  tm <- if (!is.null(cfg)) design_last_time(cfg, root, res) else list(seconds = NA_real_, mode = NA_character_, run = NA_character_)
  # objective rule (AMLB): every tuning step optimises the design's one objective metric
  # (part B, reviewer 2026-11-05: every tuning step takes the objective by default; refused only where a block CANNOT tune on it)
  mism <- steps[!is.na(tunes_on_dev) & tunes_on_dev != objective]
  errs <- if (nrow(mism)) sprintf("objective '%s', but '%s' is set to tune on %s: one metric for every tuning step and the headline", objective, mism$block, mism$tunes_on_dev) else character()
  cant <- steps[!is.na(tunes_on_dev) & mapply(function(t, ok) !t %in% strsplit(ok, " / ", fixed = TRUE)[[1]], tunes_on_dev, tunable)]
  if (nrow(cant)) errs <- c(errs, sprintf("objective '%s': '%s' cannot tune on it (declared: it tunes on %s; %s)", objective, cant$block, cant$tunable, vapply(cant$block, function(x) DESIGN_BLOCKS[[x]]$note, "")))
  list(steps = steps, resolves_to = res, runnable = all(steps$available), composed = all(steps$available) && is.na(res),
       llm_calls_per_record_max = sum(steps$llm_max), last_seconds = tm$seconds, last_mode = tm$mode, last_run = tm$run,
       packages = unique(unlist(strsplit(paste(steps$packages, collapse = ", "), ",\\s*"))), files = unique(unlist(strsplit(paste(steps$files, collapse = ", "), ",\\s*"))),
       errors = errs)
}

# ---- ablation warning: adjacent rows that differ in more than one building block ----------------------------------------
# one token per building block (a parallel stage and a whole layers[...] list are one block each)
.design_tokens <- function(row) vapply(row$stages, function(s) design_row_text(list(stages = list(s))), "")
# the alignment of two token sequences (Levenshtein: substitute / insert / delete, cost 1 each): pairs (a_i, b_j), NA = gap
.design_align <- function(a, b) {
  n <- length(a); m <- length(b); D <- matrix(0L, n + 1L, m + 1L); D[, 1] <- 0:n; D[1, ] <- 0:m
  for (i in seq_len(n)) for (j in seq_len(m)) D[i + 1L, j + 1L] <- min(D[i, j + 1L] + 1L, D[i + 1L, j] + 1L, D[i, j] + (a[i] != b[j]))
  i <- n; j <- m; pa <- character(); pb <- character()
  while (i > 0L || j > 0L) {
    if (i > 0L && j > 0L && D[i + 1L, j + 1L] == D[i, j] + (a[i] != b[j])) { pa <- c(a[i], pa); pb <- c(b[j], pb); i <- i - 1L; j <- j - 1L }
    else if (i > 0L && D[i + 1L, j + 1L] == D[i, j + 1L] + 1L) { pa <- c(a[i], pa); pb <- c(NA, pb); i <- i - 1L }
    else { pa <- c(NA, pa); pb <- c(b[j], pb); j <- j - 1L } }
  list(a = pa, b = pb, distance = D[n + 1L, m + 1L])
}
design_ablation <- function(parsed, policy = "research") {
  rows <- parsed$rows; out <- list()
  for (i in seq_along(rows)[-1L]) { a <- rows[[i - 1L]]; b <- rows[[i]]; if (!isTRUE(a$ok) || !isTRUE(b$ok)) next
    al <- .design_align(.design_tokens(a), .design_tokens(b)); d <- al$distance
    shared <- sum(!is.na(al$a) & !is.na(al$b) & al$a == al$b)
    if (shared == 0L || d <= 1L) next
    # intermediate rows: the changes from row a to row b applied one at a time, in the order of the row; valid rows only
    diff <- which(is.na(al$a) | is.na(al$b) | al$a != al$b); inter <- character()
    for (k in seq_len(length(diff) - 1L)) { tk <- ifelse(seq_along(al$a) %in% diff[seq_len(k)], al$b, al$a); inter <- c(inter, paste(tk[!is.na(tk)], collapse = " -> ")) }
    inter <- unique(inter); inter <- inter[vapply(inter, function(t) isTRUE(design_parse_row(t, policy)$ok), TRUE)]
    inter <- unique(vapply(inter, function(t) design_parse_row(t, policy)$canonical, "")); inter <- inter[!inter %in% c(a$canonical, b$canonical)]
    out[[length(out) + 1L]] <- list(rows = c(i - 1L, i), differ = d, message = sprintf("rows %d and %d differ in %d building blocks: their difference is not attributable to one of them", i - 1L, i, d),
                                    intermediate = unname(inter)) }
  out
}

# ---- presets (built in; "Save as preset" writes a versioned file under experiments/<project>/presets/) -----------------
DESIGN_PRESETS <- list(
  ladder = c("tf-idf", "layers[titles.second] -> tf-idf", "tf-idf(max over codes)", "stemming -> tf-idf(max over codes)",
             "stemming -> layers[titles+notes_full_legacy] -> tf-idf(max over codes)", "stemming -> layers[titles+notes] -> tf-idf(max over codes)",
             "stemming -> layers[titles+llm_keywords] -> tf-idf(max over codes)", "stemming -> layers[titles+notes+llm] -> tf-idf(max over codes)"),
  baselines = c("majority", "register", "logreg"))
# the Norwegian deliverable = the rows of the full regression gate (M0a, M0b, M3 and the task-05 ladder), in the gate's order
DESIGN_PRESETS$deliverable <- c("majority", "logreg", "fastText", DESIGN_PRESETS$ladder)
design_preset <- function(name, root = NULL, cfg = NULL) {
  if (!is.null(DESIGN_PRESETS[[name]])) return(paste(DESIGN_PRESETS[[name]], collapse = "\n"))
  if (!is.null(root) && !is.null(cfg)) { f <- .design_latest(file.path(design_dir(cfg, root), "presets"), name); if (!is.na(f)) return(yaml::read_yaml(f)$text) }
  stop(sprintf("DESIGN: unknown preset '%s' (built in: %s)", name, paste(names(DESIGN_PRESETS), collapse = ", ")), call. = FALSE)
}

# ---- constraints (AMLB): recorded in every run; the LLM budget stops a run that exceeds it -----------------------------
DESIGN_CONSTRAINTS <- list(time_budget_min = NA_real_, cores = NA_integer_, memory_gb = NA_real_, llm_calls = 0L, llm_tokens = 0L)
design_constraints <- function(x = list()) {
  bad <- setdiff(names(x), names(DESIGN_CONSTRAINTS)); if (length(bad)) stop("DESIGN: unknown constraint(s): ", paste(bad, collapse = ", "), call. = FALSE)
  c0 <- modifyList(DESIGN_CONSTRAINTS, x)
  for (k in names(c0)) { v <- c0[[k]]; if (length(v) != 1L || (!is.na(v) && (!is.numeric(v) || v < 0))) stop(sprintf("DESIGN: constraint %s must be one number >= 0 (or NA)", k), call. = FALSE) }
  if (is.na(c0$cores)) c0$cores <- as.integer(parallel::detectCores(logical = FALSE) %||% 1L)
  c0
}
# a counter for one run: add(calls, tokens) stops with LLM BUDGET when the design's budget would be exceeded
design_llm_guard <- function(constraints) {
  used <- c(calls = 0, tokens = 0)
  list(add = function(calls = 1, tokens = 0) {
         if (used[["calls"]] + calls > constraints$llm_calls || used[["tokens"]] + tokens > constraints$llm_tokens)
           stop(sprintf("LLM BUDGET: the design allows %s calls / %s tokens; this would make %s / %s -- the run stops", constraints$llm_calls, constraints$llm_tokens,
                        used[["calls"]] + calls, used[["tokens"]] + tokens), call. = FALSE)
         used[["calls"]] <<- used[["calls"]] + calls; used[["tokens"]] <<- used[["tokens"]] + tokens; invisible(used) },
       # reviewer 2026-11-10: after a call, the reserved estimate is replaced by the tokens the API reported (when it
       # reported them), so the budget is checked against actual tokens of the calls made + the estimate of the next one
       settle = function(reserved, actual) { if (length(actual) == 1L && !is.na(actual)) used[["tokens"]] <<- used[["tokens"]] - reserved + actual; invisible(used) },
       used = function() used)
}

# ---- the design object and its file ----------------------------------------------------------------------------------
design_dir <- function(cfg, root) file.path(root, "experiments", cfg$project$name %||% "project")
.design_latest <- function(dir, name) {
  f <- list.files(dir, pattern = sprintf("^%s_v[0-9]+\\.yml$", gsub("([.|()\\^{}+$*?\\[\\]\\\\])", "\\\\\\1", name)), full.names = TRUE)
  if (!length(f)) return(NA_character_); v <- as.integer(sub("^.*_v([0-9]+)\\.yml$", "\\1", f)); f[which.max(v)]
}
design_new <- function(cfg, root, name, text, objective = "top1", constraints = list(), policy = cfg$policy$information %||% "research", splits_version = NULL) {
  if (!grepl("^[A-Za-z0-9_-]+$", name)) stop("DESIGN: the name may contain letters, digits, '_' and '-' only", call. = FALSE)
  if (!objective %in% DESIGN_OBJECTIVES) stop(sprintf("DESIGN: the objective metric is one of %s", paste(DESIGN_OBJECTIVES, collapse = ", ")), call. = FALSE)
  p <- design_parse(text, policy); cons <- design_constraints(constraints)
  decl <- lapply(p$rows, design_declare, cfg = cfg, root = root, objective = objective)
  errs <- unlist(lapply(seq_along(p$rows), function(i) { e <- c(p$rows[[i]]$errors, decl[[i]]$errors); if (length(e)) sprintf("row %d (%s): %s", i, p$rows[[i]]$text, e) }))
  llm_rows <- which(vapply(decl, function(d) isTRUE(d$llm_calls_per_record_max > 0), TRUE))
  if (length(llm_rows) && !(cons$llm_calls > 0)) errs <- c(errs, sprintf("row %d uses the LLM, but the design's LLM budget is 0 calls (constraints: llm_calls, llm_tokens; every LLM call needs an estimate and permission)", llm_rows))
  # the layers the rows use, at their latest stored version (the seen lock applies when they run)
  lay <- unique(unlist(lapply(p$rows, function(r) { s <- .design_row_signature(r, cfg); s$layers })))
  tdirs <- if (!is.null(root)) unique(sub("_v[0-9]+$", "", grep("^titles\\.", basename(list.dirs(layers_dir(cfg, root), recursive = FALSE)), value = TRUE))) else character()
  lv <- if (length(lay) && !is.null(root)) lapply(stats::setNames(nm = lay), function(id) { ids <- if (identical(id, "titles")) (if (length(tdirs)) tdirs else paste0("titles.", proj_default_variant_key(cfg))) else id
    lapply(stats::setNames(nm = ids), function(x) { vs <- tryCatch(layer_versions(cfg, root, x), error = function(e) list()); if (!length(vs)) return(list(version = NA, seen = NA))
      v <- vs[[length(vs)]]; list(version = as.integer(v$version), seen = isTRUE(v$inspection$seen), content_sha256 = v$content_sha256) }) }) else list()
  sv <- splits_version %||% "canonical"; sm <- file.path(root, cfg$paths$splits %||% "splits", if (identical(sv, "canonical")) "" else sv, "manifest.json")
  structure(list(name = name, project = cfg$project$name %||% NA_character_, objective = objective, policy = policy, constraints = cons,
                 splits = list(version = sv, manifest_sha256 = if (file.exists(sm)) digest::digest(file = sm, algo = "sha256") else NA_character_),
                 layers = lv, seed = cfg$run$seed %||% NA, text = paste(vapply(p$rows, `[[`, "", "text"), collapse = "\n"),
                 rows = lapply(seq_along(p$rows), function(i) list(row = i, text = p$rows[[i]]$text, canonical = p$rows[[i]]$canonical, ok = p$rows[[i]]$ok,
                                                                   errors = c(p$rows[[i]]$errors, decl[[i]]$errors), warnings = p$rows[[i]]$warnings,
                                                                   resolves_to = decl[[i]]$resolves_to, runnable = decl[[i]]$runnable,
                                                                   llm_calls_per_record_max = decl[[i]]$llm_calls_per_record_max %||% 0,
                                                                   last_seconds = decl[[i]]$last_seconds %||% NA, last_mode = decl[[i]]$last_mode %||% NA,
                                                                   steps = decl[[i]]$steps)),
                 ablation = design_ablation(p, policy), errors = errs, ok = !length(errs)), class = "wb_design")
}
# writes experiments/<project>/<name>_v<n>.yml (n = the next version); never overwrites; an invalid design is not saved
design_save <- function(d, cfg, root, preset = FALSE) {
  if (!isTRUE(d$ok)) stop("DESIGN: not saved -- the design has errors:\n  ", paste(d$errors, collapse = "\n  "), call. = FALSE)
  dir <- if (preset) file.path(design_dir(cfg, root), "presets") else design_dir(cfg, root); dir.create(dir, recursive = TRUE, showWarnings = FALSE)
  last <- .design_latest(dir, d$name); v <- if (is.na(last)) 1L else as.integer(sub("^.*_v([0-9]+)\\.yml$", "\\1", last)) + 1L
  body <- unclass(d); body$rows <- lapply(body$rows, function(r) { r$steps <- as.list(as.data.frame(r$steps)); r }); body$version <- v
  body$saved <- format(Sys.time(), "%Y-%m-%d %H:%M:%S"); body$git_commit <- tryCatch(.git_commit(root), error = function(e) NA_character_)
  body$content_sha256 <- .design_hash(body)
  if (!is.na(last) && identical(yaml::read_yaml(last)$content_sha256, body$content_sha256)) return(invisible(last))   # unchanged: the existing version
  f <- file.path(dir, sprintf("%s_v%d.yml", d$name, v)); if (file.exists(f)) stop("DESIGN: ", f, " exists; a design file is never overwritten", call. = FALSE)
  yaml::write_yaml(body, f); Sys.chmod(f, mode = "0444"); invisible(f)
}
design_load <- function(path) {
  b <- yaml::read_yaml(path)
  if (!identical(.design_hash(b), b$content_sha256)) stop("DESIGN: ", path, " differs from its content hash (edited after saving?)", call. = FALSE)
  b
}
# the content hash of a design body: over its YAML text after one YAML round trip (so the saved and the re-read body hash
# alike), without the save metadata
.design_hash <- function(b) { core <- b[setdiff(names(b), c("saved", "git_commit", "content_sha256", "version"))]
  digest::digest(yaml::as.yaml(yaml::yaml.load(yaml::as.yaml(core))), algo = "sha256", serialize = FALSE) }
