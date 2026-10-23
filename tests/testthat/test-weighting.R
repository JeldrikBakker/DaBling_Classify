# Task 11 part C2: graded weights in the composition. Without weighting the ladder is unchanged (test-layers.R proves the
# byte identity of the class texts; here: a weighted path with all weights 1 equals the unweighted rung); class-level IDF;
# relatedness from (fake) embeddings, cache only; the excludes only as a low-weight positive layer; negative results
# are not selectable in designs.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.fx_setup <- function() {
  p <- fixture_project(); ct <- build_class_text(p$cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct)); cc <- unique(ct$class_codes[, .(code, div)])
  kw <- c(`01` = "korn; drift av gård", `10` = "fisk; drift av fabrikk", `41` = "bygg; boliger", `47` = "butikk; salg; drift",
          `62` = "programvare; utvikling", `68` = "eiendom; utleie; salg", `86` = "lege; helse", `99` = "")
  ex <- c(`01` = "fiske", `10` = "jordbruk", `41` = "eiendom", `47` = "engros", `62` = "salg", `68` = "bygg", `86` = "", `99` = "")
  L$llm_keywords <- c(.layer("llm_keywords", "llm_keywords", "nb", cc[, .(code, div, text = kw[div])], list(type = "test")), list(seen = TRUE, version = 1L))
  L$notes_excludes <- c(.layer("notes_excludes", "notes_excludes", "nb", cc[, .(code, div, text = ex[div])], list(type = "test")), list(seen = TRUE, version = 1L))
  cfg <- p$cfg; cfg$.layers <- L; cfg$.valid_div <- setdiff(unique(cc$div), "00"); cfg$.root <- p$root
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet")))
  list(p = p, ct = ct, cfg = cfg, docs = tr[, .(doc_id = orgnr, text = paste(company_activity, company_purpose))], labels = tr$nace_21_code)
}
.run <- function(s, spec) { id <- paste0("tmp_", digest::digest(spec)); register_layer_method(id, "tmp", spec); m <- get_method(id)
  mod <- m$fit(s$docs, s$labels, s$ct$class_text, s$cfg); list(model = mod, pred = m$predict(mod, s$docs, top_k = 20L)[order(doc_id, code)]) }
.base <- list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords"))

test_that("the weighted path with all weights 1 equals the unweighted rung; no weighting = no parts attached", {
  s <- .fx_setup()
  expect_null(attr(layer_compose(s$cfg, .base), "parts"))
  a <- .run(s, .base); b <- .run(s, c(.base, list(layer_weights = list(llm_keywords = 1))))
  expect_equal(a$pred, b$pred, tolerance = 1e-12)
  expect_equal(as.matrix(a$model$B), as.matrix(b$model$B), tolerance = 1e-12)
})

test_that("class-level IDF: a term in k class descriptions counts with 1/f(k)", {
  s <- .fx_setup(); spec <- c(.base, list(weighting = list(kind = "class_idf", f = "k")))
  tab <- layer_compose(s$cfg, spec); w <- .weighting_counts(s$cfg, spec, attr(tab, "parts"), tab$div, s$cfg$.layers)
  tok <- .stem_tok(s$cfg); txt <- tab$text_nb; keep <- !is.na(txt) & nzchar(txt) & tab$div %in% s$cfg$.valid_div
  voc <- vocab_vectorizer(create_vocabulary(itoken(txt[keep], tokenizer = tok, progressbar = FALSE)))
  raw <- create_dtm(itoken(txt[keep], tokenizer = tok, progressbar = FALSE), voc); wc <- w(voc, tok, keep)
  j <- which(colnames(raw) == tok("drift")[[1]]); i <- which(raw[, j] > 0)
  k <- length(unique(tab$div[keep][i])); expect_equal(k, 3L)
  expect_equal(unname(wc[i, j]), unname(raw[i, j]) / 3)
  j2 <- which(colnames(raw) == tok("korn")[[1]]); i2 <- which(raw[, j2] > 0); expect_equal(unname(wc[i2, j2]), unname(raw[i2, j2]))
  expect_false(isTRUE(all.equal(.run(s, .base)$pred$score, .run(s, spec)$pred$score)))
})

test_that("relatedness: softmax over classes of cos(word, class concept); highest where the word is the concept; cache only", {
  s <- .fx_setup(); cache <- tempfile("emb"); fe <- embed_fake(64L)
  con <- embed_concepts(s$cfg, s$cfg$.layers); expect_false(any(grepl("korn|programvare", con$text)))      # concept = description, not examples
  spec <- c(.base, list(weighting = list(kind = "relatedness", temperature = 0.05, model_id = "fake-64", cache_dir = cache)))
  expect_error(.run(s, spec), "not in the embedding cache")                                                 # the harness never calls
  spec$weighting$embed_fn <- fe; r <- .run(s, spec)                                                          # fills the cache (fake)
  spec$weighting$embed_fn <- NULL; r2 <- .run(s, spec); expect_equal(r$pred, r2$pred)                         # cache only now works
  tab <- layer_compose(s$cfg, spec); parts <- attr(tab, "parts"); tok <- .stem_tok(s$cfg)
  keep <- !is.na(tab$text_nb) & nzchar(tab$text_nb) & tab$div %in% s$cfg$.valid_div
  voc <- vocab_vectorizer(create_vocabulary(itoken(tab$text_nb[keep], tokenizer = tok, progressbar = FALSE)))
  terms <- colnames(create_dtm(itoken(tab$text_nb[keep], tokenizer = tok, progressbar = FALSE), voc))
  W <- .relatedness_W(s$cfg, spec$weighting, parts, keep, tab$div[keep], txt_sort(unique(tab$div[keep])), terms, tok, s$cfg$.layers)
  expect_equal(unname(colSums(W[, colSums(W) > 0, drop = FALSE]) <= 1 + 1e-9), rep(TRUE, sum(colSums(W) > 0)))   # a softmax over classes per word
  expect_gt(W["68", tok("eiendom")[[1]]], W["01", tok("eiendom")[[1]]])
})

test_that("the excludes enter as positive text only with an explicit weight < 1; the weight moves the scores", {
  s <- .fx_setup(); incl <- list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords", "notes_excludes"))
  expect_error(layer_compose(s$cfg, incl), "never positive text")
  expect_error(layer_compose(s$cfg, c(incl, list(layer_weights = list(notes_excludes = 1)))), "never positive text")
  a <- .run(s, c(incl, list(layer_weights = list(notes_excludes = 0.1)))); b <- .run(s, c(incl, list(layer_weights = list(notes_excludes = 0.5))))
  expect_false(isTRUE(all.equal(a$pred$score, b$pred$score)))
  expect_true(all(c("M1_notes_incl_excl10_maxcode", "M1_notes_incl_excl25_maxcode", "M1_notes_incl_excl50_maxcode") %in% ls(method_registry)))
})

test_that("measured negative results are registered but not selectable in designs", {
  for (id in c("M1_notes_incl_neg_maxcode", "M2a_full_neg_maxcode", "M1_nb_hier_equal", "M1_nb_hier_123", "M1_nb_hier_248")) expect_false(get_method(id)$selectable, info = id)
  for (id in c(names(LADDER), names(RUNGS_C2), "M1_dt_maxcode")) expect_true(get_method(id)$selectable, info = id)
})
