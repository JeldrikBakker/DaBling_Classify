# Task 11 part B: the new layers. Data terms never from dev/test; negative evidence is subtracted, never positive text
# (weight 0 = the positive rung exactly); human edits with provenance, examples from train/dev only (never test);
# embeddings with a cache and a cost record (fake, offline); hierarchy weights as a run parameter.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.fx_splits <- function(p) splits_load(p$cfg, dir = file.path(p$root, "splits"), train_path = file.path(p$root, "train.parquet"), test_path = file.path(p$root, "test.parquet"))
.fx_ct <- function(p) build_class_text(p$cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))

test_that("log-odds + chi-square pick the discriminative terms", {
  p <- fixture_project()
  docs <- data.table(doc_id = 1:40, text = c(rep("eple pære frukt salg", 20), rep("banan frukt salg", 20)))
  s <- data_terms_scores(p$cfg, docs, rep(c("A", "B"), each = 20), modifyList(data_terms_opts(p$cfg), list(min_docs = 1L, alpha0 = 10)))
  sel <- data_terms_select(s, modifyList(data_terms_opts(p$cfg), list(min_class_docs = 1L)))
  expect_setequal(sel[class == "A"]$term, c("eple", "pære")); expect_identical(sel[class == "B"]$term, "banan")
  expect_false(any(c("frukt", "salg") %in% sel$term))                    # shared by both classes: not discriminative
})

test_that("data terms come from the train core only: dev and test documents never count (and the harness agrees)", {
  p <- fixture_project(); sp <- .fx_splits(p)
  tc <- layer_train_core(p$cfg, p$root)
  expect_true(all(tc$docs$doc_id %in% sp$train[split == "train"]$orgnr))
  expect_false(any(tc$docs$doc_id %in% c(sp$train[split == "dev"]$orgnr, sp$test$orgnr)))
  # plant a token in dev and in test records of one class (many of them), and one in its train records
  cls <- "62"; tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))
  dev_ids <- sp$train[split == "dev" & div2 == cls]$orgnr; core_ids <- sp$train[split == "train" & div2 == cls]$orgnr
  expect_gt(length(dev_ids), 2L)
  tr[orgnr %in% dev_ids, company_activity := paste(company_activity, "zzdevtoken")]
  tr[orgnr %in% core_ids, company_activity := paste(company_activity, "zztraintoken")]
  te[substr(nace_21_code, 1, 2) == cls, company_activity := paste(company_activity, "zztesttoken")]
  arrow::write_parquet(tr, file.path(p$root, "train.parquet")); arrow::write_parquet(te, file.path(p$root, "test.parquet"))
  ct <- .fx_ct(p); x <- data_terms_layer(p$cfg, ct, layer_train_core(p$cfg, p$root)$docs, layer_train_core(p$cfg, p$root)$labels)
  all_text <- paste(x$content$text, collapse = " "); all_terms <- x$terms$term
  expect_match(paste(x$content[div == cls]$text, collapse = " "), "zztraintoken")
  expect_false(grepl("zzdevtoken|zztesttoken", all_text)); expect_false(any(c("zzdevtoken", "zztesttoken") %in% all_terms))
})

test_that("the harness builds data terms from its own train core and matches the stored, inspected version", {
  p <- fixture_project()
  r <- run_benchmark(p$cfg, method_id = "M1_dt_maxcode", mode = "full", root = p$root, promote = "fixture test")
  u <- jsonlite::read_json(file.path(r$run_dir, "layers_used.json"))
  expect_equal(u$data_terms$version, 1L); expect_true(u$data_terms$seen); expect_false(isTRUE(u$data_terms$inherited))
  # a different train core (one record text changed) is a different content: refused in full mode
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); sp <- .fx_splits(p)
  tr[orgnr %in% sp$train[split == "train" & div2 == "62"]$orgnr, company_activity := paste(company_activity, "zzny")]
  arrow::write_parquet(tr, file.path(p$root, "train.parquet"))
  expect_error(run_benchmark(p$cfg, method_id = "M1_dt_maxcode", mode = "full", root = p$root, promote = "fixture test"), "HARD CHECK failed: layer 'data_terms'")
})

test_that("negative evidence: subtracted similarity, weight 0 = the positive rung, never positive text, behind the seen lock", {
  p <- fixture_project(); ct <- .fx_ct(p); L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct))
  # a negative layer that excludes, for every code of division 62, its own title: every 62 score drops (to <= 0)
  neg_txt <- ifelse(L$titles.nb$content$div == "62", L$titles.nb$content$text, "")
  L$notes_excludes <- c(.layer("notes_excludes", "notes_excludes", "nb", L$titles.nb$content[, .(code, div, text = neg_txt)], list(type = "test")), list(seen = TRUE))
  cfg <- p$cfg; cfg$.layers <- L; cfg$.valid_div <- setdiff(unique(ct$class_codes$div), "00")
  sp <- .fx_splits(p); tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet")))
  core <- tr[orgnr %in% sp$train[split == "train"]$orgnr]; docs <- core[, .(doc_id = orgnr, text = paste(company_activity, company_purpose))]
  pos <- list(rep = "max_over_codes", tok = "stem", key = "default", layers = "titles")
  fit_pred <- function(spec) { id <- paste0("tmp_rung_", digest::digest(spec)); register_layer_method(id, "tmp", spec); m <- get_method(id)
    mod <- m$fit(docs, core$nace_21_code, ct$class_text, cfg); m$predict(mod, docs, top_k = 20L)[order(doc_id, code)] }
  p0 <- fit_pred(pos); p_w0 <- fit_pred(c(pos, list(neg = list(layers = "notes_excludes", weight = 0))))
  expect_identical(p0, p_w0)                                                            # weight 0 = the positive rung
  p_w1 <- fit_pred(c(pos, list(neg = list(layers = "notes_excludes", weight = 1))))
  expect_gt(p0[code == "62", sum(score)], 0); expect_equal(p_w1[code == "62" & score > 1e-12, .N], 0L)   # 62 loses where docs match its exclusion
  keep <- intersect(p0[code != "62" & !is.na(code), paste(doc_id, code)], p_w1[!is.na(code), paste(doc_id, code)])
  expect_equal(p0[paste(doc_id, code) %in% keep]$score, p_w1[paste(doc_id, code) %in% keep]$score)      # the other classes are untouched
  L$notes_excludes$seen <- FALSE; cfg$.layers <- L
  expect_error(fit_pred(c(pos, list(neg = list(layers = "notes_excludes", weight = 1)))), "LAYER LOCK")
  L$notes_excludes$seen <- TRUE; cfg$.layers <- L
  expect_error(layer_compose(cfg, list(rep = "max_over_codes", key = "default", layers = c("titles", "notes_excludes")), L), "never positive")
  expect_error(layer_compose_neg(cfg, list(key = "default", layers = "titles", neg = list(layers = "titles.nb", weight = 1)), L), "not negative evidence")
})

test_that("human edits: provenance, positive and negative layers, a new class stays out, removal is kept", {
  p <- fixture_project(); cfg <- p$cfg
  expect_error(human_edit_add(cfg, p$root, "62", "text", "app-utvikling", "tester", ""), "reason")
  human_edit_add(cfg, p$root, "62", "synonyms", "app-utvikling; spillutvikling", "tester", "common wording in the register")
  human_edit_add(cfg, p$root, "47", "exclusion", "engroshandel", "tester", "wholesale belongs elsewhere")
  e3 <- human_edit_add(cfg, p$root, "63", "new_class", "Informasjonstjenester", "tester", "missing in the fixture", parent = NA)
  d <- human_edits(cfg, p$root); expect_equal(nrow(d), 3L); expect_true(all(c("user", "at", "reason") %in% names(d)))
  ct <- .fx_ct(p); H <- human_layers(cfg, p$root, ct)
  expect_identical(H$human$kind, "human"); expect_true(all(H$human$content[div == "62"]$text == "app-utvikling; spillutvikling"))
  expect_true(all(H$human$content[div != "62"]$text == "")); expect_false("63" %in% H$human$content$div)
  expect_true("human_excluded" %in% LAYER_NEGATIVE); expect_true(all(H$human_excluded$content[div == "47"]$text == "engroshandel"))
  human_edit_remove(cfg, p$root, e3$id, "tester"); expect_equal(nrow(human_edits(cfg, p$root)), 2L)
  expect_true(human_edits(cfg, p$root, include_removed = TRUE)[id == e3$id]$removed)
  # the human layer goes through the lock like any new layer
  w <- layers_write_project(cfg, p$root); expect_false(w$human$inspection$seen); expect_true(w$human_excluded$negative)
})

test_that("examples on the screen come from train and dev only, labelled with their set; test is never shown", {
  p <- fixture_project(); sp <- .fx_splits(p)
  te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))
  te[substr(nace_21_code, 1, 2) == "62", company_activity := "zz test only text"]; arrow::write_parquet(te, file.path(p$root, "test.parquet"))
  ex <- class_examples(p$cfg, p$root, "62", n = 1000L)
  expect_gt(nrow(ex), 0L); expect_true(all(ex$set %in% c("train", "dev"))); expect_false(any(grepl("zz test only", ex$text)))
  expect_error(class_examples(p$cfg, p$root, "62", sets = c("train", "test")), "only train and dev")
})

test_that("embeddings (fake, offline): contrastive selection, cache makes a rerun free, cost record, stored and read by the harness", {
  p <- fixture_project(); ct <- .fx_ct(p); L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct))
  tc <- layer_train_core(p$cfg, p$root); sc <- data_terms_scores(p$cfg, tc$docs, tc$labels)
  cache <- tempfile("emb"); fe <- embed_fake(64L)
  est <- embed_estimate(p$cfg, L, sc, "fake-trigram-64", cache_dir = cache); expect_equal(est$cached, 0L); expect_gt(est$calls, 0)
  x <- layers_embed_build(p$cfg, L, sc, fe, "fake-trigram-64", cache_dir = cache)
  expect_equal(x$cost$calls, est$calls); expect_true(all(x$selection$contrast > 0)); expect_equal(x$cost$cache_share, 0)
  x2 <- layers_embed_build(p$cfg, L, sc, fe, "fake-trigram-64", cache_dir = cache)
  expect_equal(x2$cost$calls, 0L); expect_equal(x2$cost$cache_share, 1); expect_identical(x2$content_sha256, x$content_sha256)
  expect_identical(embed_estimate(p$cfg, L, sc, "fake-trigram-64", cache_dir = cache)$calls, 0)
  w <- layers_write_project(p$cfg, p$root, extra = list(embeddings = x)); expect_false(w$embeddings$inspection$seen)
  expect_true(file.exists(file.path(layers_dir(p$cfg, p$root), "embeddings_v1", "vectors.parquet")))
  expect_error(run_benchmark(p$cfg, method_id = "M1_emb_maxcode", mode = "full", root = p$root, promote = "fixture test"), "LAYER LOCK")
  layer_mark_seen(p$cfg, p$root, "embeddings", 1L, by = "tester", basis = "fixture")
  r <- run_benchmark(p$cfg, method_id = "M1_emb_maxcode", mode = "full", root = p$root, promote = "fixture test")
  expect_true(jsonlite::read_json(file.path(r$run_dir, "layers_used.json"))$embeddings$seen)
})

test_that("non-classes get no concept vector: '00' is never a concept, an 'other' class, a relatedness target or a search hit", {
  p <- fixture_project(); ct <- .fx_ct(p); L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct))
  expect_true("00" %in% unlist(proj_exclude(p$cfg)))
  tid <- paste0("titles.", proj_default_variant_key(p$cfg))          # the fixture's code list has no "00"; Norway's (Klass) has
  L[[tid]]$content <- rbind(L[[tid]]$content, data.table(code = "00", div = "00", text = "Uoppgitt"), fill = TRUE)
  con <- embed_concepts(p$cfg, L); expect_false("00" %in% con$class); expect_false(any(proj_non_class(p$cfg, con$class)))
  expect_identical(.non_class(p$cfg, c("00", "01")), c(TRUE, FALSE))
  tc <- layer_train_core(p$cfg, p$root); sc <- data_terms_scores(p$cfg, tc$docs, tc$labels)
  x <- layers_embed_build(p$cfg, L, sc, embed_fake(64L), "fake-trigram-64", cache_dir = tempfile("emb"))
  expect_false("00" %in% x$vectors$class); expect_false("00" %in% x$selection$class)
  # a project without exclusions keeps every class
  cfg2 <- p$cfg; cfg2$eval$exclude_divisions <- list(); cfg2$labels$exclude_codes <- list()
  expect_true("00" %in% embed_concepts(cfg2, L)$class)
})

test_that("hierarchy weights: presets are run parameters; with two levels 1-2-3 and 2-4-8 coincide, equal differs", {
  expect_equal(hier_weights("equal", 3), c(1, 1, 1)); expect_equal(hier_weights("1-2-3", 3), c(1, 2, 3)); expect_equal(hier_weights("2-4-8", 3), c(2, 4, 8))
  expect_equal(hier_weights("custom", 2, c(0.3, 1)), c(0.3, 1)); expect_error(hier_weights("custom", 2, 1), "one value per level")
  p <- fixture_project(); ct <- .fx_ct(p); L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct))
  top <- unique(ct$class_codes[, .(code, div)])[, text := c(`01` = "Jordbruk", `10` = "Næringsmiddelindustri", `41` = "Bygging", `47` = "Detaljhandel",
                                                            `62` = "Programmering og IT", `68` = "Eiendom", `86` = "Helsetjenester", `99` = "Internasjonale organisasjoner")[div]]
  L$titles_top.nb <- c(.layer("titles_top.nb", "titles_top", "nb", top, list(type = "test")), list(seen = TRUE))
  cfg <- p$cfg; cfg$.layers <- L; cfg$.valid_div <- setdiff(unique(ct$class_codes$div), "00")
  sp <- .fx_splits(p); tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet")))
  core <- tr[orgnr %in% sp$train[split == "train"]$orgnr]; docs <- core[, .(doc_id = orgnr, text = paste(company_activity, company_purpose))]
  pr <- function(id) { m <- get_method(id); mod <- m$fit(docs, core$nace_21_code, ct$class_text, cfg); list(m = mod, p = m$predict(mod, docs, top_k = 3L)) }
  e <- pr("M1_nb_hier_equal"); a <- pr("M1_nb_hier_123"); b <- pr("M1_nb_hier_248")
  expect_equal(e$m$hier_weights, c(1, 1)); expect_equal(a$m$hier_weights, c(1, 2))
  expect_equal(a$p, b$p, tolerance = 1e-12)                            # same direction after L2 normalisation
  expect_false(isTRUE(all.equal(e$p$score, a$p$score)))
  L$titles_top.nb$seen <- FALSE; cfg$.layers <- L; expect_error(pr("M1_nb_hier_equal"), "LAYER LOCK")
})

test_that("the Classes tab: a class panel with train/dev examples and the human-edit form", {
  p <- fixture_project(); pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "tester"), {
    session$flushReact(); session$flushReact()
    expect_match(paste(output$page$html, collapse = ""), "Terms from labelled data")          # the stored data-terms layer is listed
    session$setInputs(class = list(i = 0, v = "62", n = 1)); session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "Examples from train and dev"); expect_match(h, "Save edit"); expect_false(grepl(">test<", h, fixed = TRUE))
    session$setInputs(edit_type = "synonyms", edit_text = "apputvikling", edit_reason = "register wording"); session$setInputs(edit_save = 1)
    expect_equal(nrow(human_edits(load_config(path = pth, root = p$root), p$root)), 1L)
    expect_match(paste(output$page$html, collapse = ""), "apputvikling")
  })
})

test_that("provider resolution: 'openai' never takes the openai_compat block by partial matching", {
  cfg <- list(llm = list(provider = "openai", openai_compat = list(base_url = "http://localhost:11434/v1", api_key_env = "COMPAT_KEY")))
  p <- llm_resolve(cfg); expect_identical(p$base_url, "https://api.openai.com/v1"); expect_null(p$key_env)
  cfg$llm[["openai"]] <- list(api_key_env = "OPENAI_API_KEY"); expect_identical(llm_resolve(cfg)$key_env, "OPENAI_API_KEY")
})

test_that("rungs that use label-derived layers are supervised (needs_labels); the ladder stays label-free", {
  for (id in c("M1_dt_maxcode", "M1_notes_incl_dt_maxcode", "M1_emb_maxcode")) expect_true(get_method(id)$needs_labels, info = id)
  for (id in c(names(LADDER), "M1_notes_incl_neg_maxcode", "M2a_full_neg_maxcode", "M1_nb_hier_123")) expect_false(get_method(id)$needs_labels, info = id)
})
