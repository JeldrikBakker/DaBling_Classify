# methods/TEMPLATE_method.R -- the template of a user-added R method (task 13 part D3; v2 rule 8).
#
# Copy this file to methods/<your_method>.R, change `id`, `label` and the two functions. On load the workbench
# (plugins_load(), R/plugins.R) reads the list `plugin` from the file, checks the fields and the declared packages, and
# fits and predicts it on the synthetic fixture; a method that fails shows as "invalid: <reason>" and is not usable.
#
#   fit(train_docs, train_labels, class_text, cfg)  train_docs: data.table(doc_id, text) of the TRAIN core;
#                                                   train_labels: their target codes; class_text: the class texts (or
#                                                   NULL); cfg: the project configuration. Returns any R object.
#   predict(model, docs, top_k)                     docs: data.table(doc_id, text). Returns the output contract:
#                                                   data.table(doc_id, code, score, rank), rank 1..k per document,
#                                                   score non-increasing, code a class or NA.
#   needs_labels                                    TRUE when fit uses train_labels.
#   declares                                        list(files = the engine files used, packages = the R packages used).
# Never read dev or test data inside a method: the harness gives fit the train core and routes everything else.
# WHAT THE VALIDATION CHECKS: the fixture validates the CONTRACT (fields, packages, the output table, two edge cases: a
# class without words must not win the records, a text without known words must be answered) -- not whether the method
# is right on real data. Your first dev run (scripts/13b_design_dev.R) is the real check.
#
# This template is a working method: multinomial naive Bayes on lower-cased words (Laplace smoothing).
plugin <- list(
  id = "template_nb_r",
  label = "Template: naive Bayes on words (R plugin)",
  needs_labels = TRUE,
  declares = list(files = c("contract.R", "text_locale.R"), packages = c("data.table")),
  fit = function(train_docs, train_labels, class_text, cfg) {
    w <- strsplit(tolower(gsub("[^[:alnum:][:space:]]+", " ", train_docs$text)), "\\s+")
    d <- data.table::data.table(word = unlist(w), code = rep(train_labels, lengths(w)))[nzchar(word)]
    cnt <- d[, .N, by = .(code, word)]; tot <- d[, .(n = .N), by = code]; V <- data.table::uniqueN(d$word)
    prior <- table(train_labels) / length(train_labels)
    list(cnt = cnt, tot = tot, V = V, prior = log(as.numeric(prior)), classes = names(prior))
  },
  predict = function(model, docs, top_k = 10L) {
    w <- strsplit(tolower(gsub("[^[:alnum:][:space:]]+", " ", docs$text)), "\\s+")
    out <- data.table::rbindlist(lapply(seq_along(w), function(i) {
      words <- w[[i]][nzchar(w[[i]])]
      s <- vapply(seq_along(model$classes), function(j) { k <- model$classes[j]; ck <- model$cnt[code == k]
        n <- model$tot$n[match(k, model$tot$code)]; if (is.na(n)) n <- 0                # a class whose texts have no words: 0 words, not "no value"
        nw <- ck$N[match(words, ck$word)]; nw[is.na(nw)] <- 0                     # the word's count in class k (0 if unseen)
        model$prior[j] + sum(log((nw + 1) / (n + model$V))) }, 0)
      p <- exp(s - max(s)); p <- p / sum(p); o <- order(-p, model$classes)[seq_len(min(top_k, length(p)))]
      data.table::data.table(doc_id = docs$doc_id[i], code = model$classes[o], score = p[o], rank = seq_along(o)) }))
    out[]
  })
