# R/registry.R -- method registry (extends the base register_model()).
# A method is fit(train_docs, train_labels, class_text, cfg) -> model and
# predict(model, docs, top_k) -> contract table (doc_id, code, score, rank).
# No side effects at source time beyond defining the registry env + built-in methods.

suppressMessages(library(data.table))

method_registry <- new.env(parent = emptyenv())

# fit_weights (task 10, D-D3): how a method learns from the unique-text table. "expand" = it is fitted on the
# records (the units expanded back, in the historical order); "native" = it takes unit weights itself (opt-in per
# method, each with its own regression gate). declares (v2 rule 8): the engine files and packages the method
# needs to fit and predict -- the production export is built from these, and a test fits/predicts each declared
# set on the fixture in a clean session.
METHOD_BASE_FILES <- c("text_locale.R", "project.R", "contract.R", "registry.R")
register_method <- function(id, label, fit, predict, needs_labels, needs_llm, fit_weights = "expand", declares = NULL) {
  stopifnot(is.function(fit), is.function(predict),
            is.logical(needs_labels), is.logical(needs_llm), fit_weights %in% c("expand", "native"))
  assign(id, list(id = id, label = label, fit = fit, predict = predict,
                  needs_labels = needs_labels, needs_llm = needs_llm, fit_weights = fit_weights, declares = declares),
         envir = method_registry)
  invisible(id)
}
# attach the dependency declaration to already registered methods (one call per method file)
declare_methods <- function(ids, files, packages) {
  for (id in ids) { m <- get_method(id)
    m$declares <- list(files = unique(c(METHOD_BASE_FILES, files)), packages = unique(c("data.table", packages)))
    assign(id, m, envir = method_registry) }
  invisible(ids)
}
get_method <- function(id) {
  m <- mget(id, envir = method_registry, ifnotfound = list(NULL))[[1]]
  if (is.null(m)) stop("Unknown method id: ", id)
  m
}
available_methods <- function() {
  ids <- ls(method_registry)
  nl <- vapply(ids, function(i) get_method(i)$needs_labels, logical(1))
  data.table(id = ids,
             label = vapply(ids, function(i) get_method(i)$label, character(1)),
             needs_labels = nl,
             # the label-free (cosine) methods score documents against CLASS TEXTS, so they need a
             # classification source; the supervised methods (needs_labels) do not. Used to grey out
             # label-free methods when classification.source = none (task 08 point 7).
             needs_class_text = !nl,
             needs_llm = vapply(ids, function(i) get_method(i)$needs_llm, logical(1)))
}

# ---- M0a: majority-class baseline ------------------------------------------
# Predicts the single most frequent training division for every document (rank 1 only).
# Weighted top-1 accuracy of this method == population share of the largest division.
.fit_majority <- function(train_docs, train_labels, class_text, cfg) {
  tab <- txt_table(train_labels)
  tab <- tab[txt_order(-as.integer(tab), names(tab))]    # most frequent first; ties -> smallest code (radix)
  list(majority = names(tab)[1], share = as.numeric(tab[1]) / sum(tab),
       freq = tab)
}
.predict_majority <- function(model, docs, top_k = 1L) {
  ids <- if (is.data.table(docs)) docs$doc_id else docs
  data.table(doc_id = ids, code = model$majority, score = model$share, rank = 1L)
}
register_method("M0a_majority", "Majority class baseline",
                .fit_majority, .predict_majority,
                needs_labels = TRUE, needs_llm = FALSE)
declare_methods("M0a_majority", files = character(), packages = character())
