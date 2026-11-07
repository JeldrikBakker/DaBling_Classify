# Task 13 part B: the new building blocks and the executor -- register, BM25, kNN, the combiners, cascades and
# shortlists, the top-2 tie-breaker, the neighbour map from the excludes notes, the tuning metric and the fit routing.
# Offline, on the synthetic fixture and hand-made tables.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); CTX <- suppressWarnings(design_ctx_dev(P$cfg, P$root))
ex <- function(t, ctx = CTX, ...) design_exec_row(design_parse_row(t, "production"), ctx, ...)
ct <- function(...) { x <- rbindlist(list(...)); x[order(doc_id, rank)] }

test_that("the neighbour map from the excludes notes: named codes, higher levels expanded, siblings as derived", {
  ex0 <- data.table(code = c("01.11", "01.12", "01.13", "02.10", "03.11", "03.12"), div = c("01", "01", "01", "02", "03", "03"),
                    text = c("Ris grupperes under 01.12 Dyrking av ris. Se også 02.10.", "Grupperes under 03 Fiske.", "", "Dette er 02.10 selv og 9.5 prosent.", NA, "Annet"))
  nn <- notes_neighbour_content(ex0)
  expect_identical(nn$text[1], "01.12;02.10"); expect_identical(nn$basis[1], "notes")
  expect_identical(nn$text[2], "03.11;03.12")                                        # "03" = the codes under the division
  expect_identical(nn$basis[3], "derived"); expect_identical(nn$text[3], "01.11;01.12") # no reference: siblings (same parent 01.1)
  expect_identical(nn$basis[4], "none"); expect_identical(nn$text[4], "")              # only itself named, no sibling under 02.1
  expect_identical(nn$text[5], "03.12"); expect_identical(nn$basis[6], "derived")
  # stored with its basis (only for neighbour maps) and read as pairs with the basis
  L <- .layer("notes_neighbours", "neighbour_map", "nb", nn, list(type = "test")); expect_true("basis" %in% names(L$content))
  expect_false("basis" %in% names(.layer("x", "notes_includes", "nb", nn, list(type = "test"))$content))
  L$seen <- TRUE; pr <- layer_neighbour_map(list(.layers = list(notes_neighbours = L)), id = "notes_neighbours")
  expect_setequal(names(pr), c("code", "neighbour", "basis", "class", "neighbour_class")); expect_equal(pr[code == "01.11" & neighbour == "02.10"]$neighbour_class, "02")
  L$seen <- FALSE; expect_error(layer_neighbour_map(list(.layers = list(notes_neighbours = L)), id = "notes_neighbours"), "LAYER LOCK")
})

test_that("register: exact and fuzzy lookup in the train reference set; shares as scores; not found -> NA", {
  cfg <- CTX$cfg; cfg$.block_args <- list(positional = "fuzzy", named = list())
  tr <- data.table(doc_id = c("a", "b", "c", "d"), text = c("Bakeri og konditori", "bakeri  OG konditori", "Bakeri og konditori", "konditori, bakeri"))
  m <- get_method("B_register"); mod <- m$fit(tr, c("10", "10", "47", "56"), NULL, cfg)
  p <- m$predict(mod, data.table(doc_id = c("x", "y", "z"), text = c("BAKERI og konditori", "Bakeri konditori.", "frisør")), 10L)
  expect_equal(p[doc_id == "x" & rank == 1]$code, "10"); expect_equal(p[doc_id == "x" & rank == 1]$score, 2 / 3); expect_equal(p[doc_id == "x" & rank == 2]$code, "47")
  expect_equal(p[doc_id == "y"]$code, "56"); expect_equal(p[doc_id == "y"]$score, 1)                        # fuzzy: the token set
  expect_true(is.na(p[doc_id == "z"]$code)); expect_identical(unique(p$doc_id), c("x", "y", "z"))
  cfg$.block_args <- list(positional = character(), named = list()); mod2 <- m$fit(tr, c("10", "10", "47", "56"), NULL, cfg)
  expect_true(is.na(m$predict(mod2, data.table(doc_id = "y", text = "Bakeri konditori."), 10L)$code))      # exact only
})

test_that("BM25: IDF from train, saturation and length normalisation; kNN: train index, chunking does not change the result", {
  cfg <- CTX$cfg; cfg$.block_args <- list(positional = character(), named = list()); cfg$.block_spec <- list(rep = "one_vector", tok = "word", key = "default", layers = "titles")
  b <- ex("BM25")$pred; expect_true(all(c("doc_id", "code", "score", "rank") %in% names(b))); expect_setequal(unique(b$doc_id), CTX$docs$doc_id)
  # with layers (dev run 1, row 6 failed on a one-vector composition): the codes' composed texts joined per class
  bl <- ex("stemming -> layers[titles+data_terms] -> BM25")$pred; expect_setequal(unique(bl$doc_id), CTX$docs$doc_id)
  m <- get_method("B_bm25"); mod <- m$fit(CTX$core[, .(doc_id, text)], CTX$core$label, CTX$ct$class_text, cfg)
  expect_equal(mod$k1, 1.2); expect_equal(mod$b, 0.75); expect_true(all(mod$W@x > 0))
  k <- get_method("B_knn"); km <- k$fit(CTX$core[, .(doc_id, text)], CTX$core$label, NULL, cfg)
  p1 <- k$predict(km, CTX$docs, 5L); km$chunk <- 1L; p2 <- k$predict(km, CTX$docs, 5L); expect_identical(p1, p2)
  expect_equal(km$n_index, uniqueN(.ref_key(cfg, CTX$core$text)))                                            # unique train texts
  s <- p1[, .(tot = sum(score)), by = doc_id]; expect_true(all(s$tot <= 1 + 1e-9))                         # label shares
})

test_that("combiners: vote and RRF by hand; stack is cross-fitted within dev (a fold's own labels never fit its scores)", {
  a <- data.table(doc_id = c("d1", "d1", "d2", "d2"), code = c("01", "02", "01", "02"), score = c(0.9, 0.1, 0.4, 0.6), rank = c(1L, 2L, 2L, 1L))
  b <- data.table(doc_id = c("d1", "d1", "d2", "d2"), code = c("02", "01", "02", "03"), score = c(0.8, 0.2, 0.7, 0.3), rank = c(1L, 2L, 1L, 2L))
  c3 <- data.table(doc_id = c("d1", "d2"), code = c("02", "03"), score = c(0.5, 0.5), rank = 1L)
  v <- comb_vote(list(a, b, c3), c("d1", "d2")); expect_identical(v[rank == 1]$code, c("02", "02"))
  expect_equal(v[doc_id == "d1" & rank == 1]$score, 2 / 3, tolerance = 1e-5)
  r <- comb_rrf(list(a, b), c("d1", "d2")); expect_equal(r[doc_id == "d2" & code == "02"]$score, 2 / 61)
  expect_equal(r[doc_id == "d1" & code == "01"]$score, 1 / 61 + 1 / 62)
  # stack on the fixture: permuting the labels of the documents of one fold does not change that fold's scores
  mem <- lapply(c("logreg", "kNN"), function(t) ex(t)$pred); ids <- CTX$docs$doc_id
  s1 <- comb_learned(mem, ids, CTX$cfg, labels = CTX$truth, docs = CTX$docs)$pred
  f <- .cv_folds(CTX$cfg, CTX$docs); j <- f[1]; lab2 <- copy(CTX$truth); i <- which(f == j); lab2$true_code[i] <- sample(c("99", "98"), length(i), TRUE)
  s2 <- comb_learned(mem, ids, CTX$cfg, labels = lab2, docs = CTX$docs)$pred
  fj <- CTX$docs$doc_id[f == j]; expect_equal(s1[doc_id %in% fj], s2[doc_id %in% fj])
  expect_false(isTRUE(all.equal(s1[!doc_id %in% fj], s2[!doc_id %in% fj])))                                 # the other folds learn from them
})

test_that("ensemble selection: Caruana weights on out-of-fold predictions concentrate on the better member", {
  ids <- sprintf("d%02d", 1:40); lab <- data.table(doc_id = ids, true_code = rep(c("01", "02"), 20))
  good <- data.table(doc_id = ids, code = lab$true_code, score = 0.8, rank = 1L); bad <- data.table(doc_id = ids, code = rev(lab$true_code), score = 0.9, rank = 1L)
  w <- ensemble_weights(list(bad, good), lab, c("01", "02"), "top1", rounds = 10L)
  expect_gt(w$weights[2], w$weights[1]); expect_equal(sum(w$weights), 1); expect_equal(w$history[1], 1)
  x <- ex("logreg + kNN + BM25 -> ensemble_select", oof = design_oof(design_parse_row("logreg + kNN + BM25 -> ensemble_select"), CTX, folds = 2L, core_n = NULL))
  expect_match(x$notes$ensemble_select$fitted_on, "out-of-fold"); expect_equal(sum(x$notes$ensemble_select$weights), 1)
  expect_error(ex("logreg + kNN -> ensemble_select"), "needs out-of-fold member predictions")
})

test_that("cascades and shortlists: the routed share goes to the next step, per-stage coverage and quality", {
  x <- ex("stemming -> tf-idf(max over codes) -> logreg (< 0.6)"); s <- x$stages
  expect_equal(nrow(s), 2L); expect_equal(sum(s$share), 1); expect_match(s$role[2], "cascade \\(< 0.6\\)")
  first <- ex("stemming -> tf-idf(max over codes)")$pred; lr <- ex("logreg")$pred
  t1 <- first[rank == 1L]; route <- t1[is.na(code) | score < 0.6]$doc_id
  expect_equal(s$docs[2], length(route)); expect_equal(x$pred[doc_id %in% route], lr[doc_id %in% route][, .(doc_id, code, score, rank)], ignore_attr = TRUE)
  expect_equal(x$pred[!doc_id %in% route], first[!doc_id %in% route][, .(doc_id, code, score, rank)], ignore_attr = TRUE)
  # register -> logreg: the not-found documents only
  y <- ex("register -> logreg"); expect_match(y$stages$role[2], "not found")
  # shortlist: logreg ranks only the top 2 of the cosine
  z <- ex("cosine(max over codes) (top 2) -> kNN"); cand <- ex("cosine(max over codes)")$pred[rank <= 2L & !is.na(code), .(doc_id, code)]
  expect_true(all(paste(z$pred[!is.na(code)]$doc_id, z$pred[!is.na(code)]$code) %in% paste(cand$doc_id, cand$code)))
  expect_error(ex("logreg + fastText -> rerank(llm)"), "part C")
})

test_that("class texts joined from any layer set (BM25 and the tie-breaker; part B2: a one-vector composition beyond titles is refused)", {
  spec <- list(rep = "one_vector", tok = "stem", key = "default", layers = c("titles", "data_terms"))
  expect_error(layer_compose(CTX$cfg, spec), "hierarchy rung")
  j <- class_texts_joined(CTX$cfg, spec); col <- paste0("text_", .rung_key(CTX$cfg, spec))
  expect_setequal(j$code, unique(CTX$cfg$.class_codes$div)); expect_true(all(nzchar(j[[col]])))
  t1 <- class_texts_joined(CTX$cfg, modifyList(spec, list(layers = "titles"))); expect_true(all(nchar(j[[col]]) >= nchar(t1[[col]][match(j$code, t1$code)])))
})

test_that("the top-2 tie-breaker: only neighbouring top-2 classes within delta, re-scored on the neighbours' own seen layers", {
  ctx <- CTX; ctx$cfg <- CTX$cfg
  cc <- unique(ctx$cfg$.class_codes[, .(code, div)], by = "code"); cls <- txt_sort(unique(cc$div))
  nb <- cc[, .(code, div, text = "")]; nb[div == cls[1], text := cc[div == cls[2]]$code[1]]       # class 1 <-> class 2 are neighbours
  ctx$cfg$.layers$llm_neighbours <- list(kind = "neighbour_map", content = nb, seen = TRUE, version = 1L)
  d1 <- ctx$docs$doc_id[1:3]
  pred <- ct(data.table(doc_id = d1, code = cls[1], score = c(0.50, 0.50, 0.90), rank = 1L), data.table(doc_id = d1, code = cls[2], score = c(0.48, 0.48, 0.10), rank = 2L))
  # the tie-break texts: make document 1 read like class 2's titles, document 2 like class 1's
  docs <- copy(ctx$docs[match(d1, doc_id)]); t2 <- layer_compose(ctx$cfg, list(rep = "one_vector", tok = "stem", key = "default", layers = "titles"))
  docs$text[1] <- t2[[paste0("text_", .rung_key(ctx$cfg, list(key = "default")))]][t2$code == cls[2]]; docs$text[2] <- t2[[paste0("text_", .rung_key(ctx$cfg, list(key = "default")))]][t2$code == cls[1]]
  tb <- design_tiebreak(pred, docs, ctx, delta = 0.1)
  expect_equal(tb$candidates, 2L)                                                     # doc 3: margin 0.89 > delta
  expect_equal(tb$swapped, 1L); expect_identical(tb$pred[doc_id == d1[1] & rank == 1]$code, cls[2]); expect_identical(tb$pred[doc_id == d1[2] & rank == 1]$code, cls[1])
  expect_equal(tb$pred[doc_id == d1[1] & rank == 1]$score, 0.50)                      # scores stay monotone in rank
  expect_equal(design_tiebreak(pred, docs, ctx, delta = 0.01)$candidates, 0L)
  ctx$cfg$.layers$llm_neighbours$seen <- FALSE; expect_error(design_tiebreak(pred, docs, ctx), "LAYER LOCK")
  ctx$cfg$.layers$llm_neighbours <- NULL; expect_error(design_tiebreak(pred, docs, ctx), "no neighbour map")
})

test_that("tuning on the design's objective: logreg's cost on macro-F1 when asked, top-1 by default (unchanged); fastText refuses", {
  m <- get_method("M0b_tfidf_logreg"); cfg <- CTX$cfg
  a <- m$fit(CTX$core[, .(doc_id, text)], CTX$core$label, NULL, cfg); expect_identical(a$tune_metric, "top1")
  dev <- cfg$.tuning; cfg$.tune_metric <- "macro_f1"; b <- m$fit(CTX$core[, .(doc_id, text)], CTX$core$label, NULL, cfg)
  expect_identical(b$tune_metric, "macro_f1"); expect_length(b$dev_accuracy, length(b$cost_grid))
  cfg$.tune_metric <- "coverage95"; expect_error(m$fit(CTX$core[, .(doc_id, text)], CTX$core$label, NULL, cfg), "TUNE: logreg tunes its cost on top1 / macro_f1")
  expect_error(ex("fastText", objective = "macro_f1"), "fastText's dev grid records the accuracy only")
  expect_equal(.macro_f1_vec(c("a", "a", "b"), c("a", "b", "b"), c("a", "b")), mean(c(2 / 3, 2 / 3)))
})

test_that("fit routing: the context holds the train core and dev only; nothing of the test split", {
  sp <- splits_load(P$cfg, dir = file.path(P$root, "splits"), train_path = file.path(P$root, "train.parquet"), test_path = file.path(P$root, "test.parquet"))
  expect_true(all(CTX$core$doc_id %in% sp$train[split == "train"]$orgnr)); expect_true(all(CTX$docs$doc_id %in% sp$train[split == "dev"]$orgnr))
  expect_false(any(c(CTX$core$doc_id, CTX$docs$doc_id) %in% sp$test$orgnr))
  expect_false(any(grepl("test", names(formals(design_exec_row)))))
})
