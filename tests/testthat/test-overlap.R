# Task 11 part C: the overlap matrix and its resolutions (keep / drop / down-weight / llm_assign), stored per layer
# version, never overwritten, applied at composition, recorded per run; the resolved rungs reduce to the unresolved one
# when the resolution changes nothing.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

# the fixture with a stored, seen keyword layer whose words overlap between classes
.fx_kw <- function() {
  p <- fixture_project(); ct <- build_class_text(p$cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  cc <- unique(ct$class_codes[, .(code, div)])
  kw <- c(`01` = "korn; drift av gård", `10` = "fisk; drift av fabrikk", `41` = "bygg; boliger", `47` = "butikk; salg; drift",
          `62` = "programvare; utvikling", `68` = "eiendom; utleie; salg", `86` = "lege; helse", `99` = "")
  x <- .layer("llm_keywords", "llm_keywords", "nb", cc[, .(code, div, text = kw[div])], list(type = "test keywords"))
  w <- layers_write_project(p$cfg, p$root, ct = ct, extra = list(llm_keywords = x))
  layer_mark_seen(p$cfg, p$root, "llm_keywords", w$llm_keywords$version, by = "tester", basis = "fixture")
  c(p, list(ct = ct, version = w$llm_keywords$version))
}

test_that("the overlap matrix counts classes per word, for a layer and for a combination", {
  p <- .fx_kw(); L <- layers_attach(p$cfg, p$root, c(layers_build(p$cfg, p$root, p$ct), list(llm_keywords = layer_load_stored(p$cfg, p$root, "llm_keywords"))))
  ov <- overlap_matrix(p$cfg, L$llm_keywords)
  expect_equal(ov[term == "drift"]$n_classes, 3L); expect_identical(ov[term == "drift"]$classes, "01,10,47")
  expect_equal(ov[term == "salg"]$n_classes, 2L); expect_equal(ov[term == "korn"]$n_classes, 1L); expect_false("av" %in% ov$term)
  ovc <- overlap_matrix(p$cfg, list(L$titles.nb, L$llm_keywords)); expect_true(all(c("titles.nb", "llm_keywords") %in% unlist(strsplit(ovc$layers, "+", fixed = TRUE))))
  expect_gte(nrow(ovc), nrow(ov))
})

test_that("resolutions: validated, stored with the layer version, never overwritten, hash-checked", {
  p <- .fx_kw(); ov <- overlap_matrix(p$cfg, layer_load_stored(p$cfg, p$root, "llm_keywords"))
  r <- resolution_save(p$cfg, p$root, "llm_keywords", p$version, "drop_shared", resolution_rule(ov, "drop_shared"), "drop_shared", "tester")
  expect_setequal(r$table$term, c("drift", "salg")); expect_equal(r$counts$drop, 2L)
  expect_error(resolution_save(p$cfg, p$root, "llm_keywords", p$version, "drop_shared", r$table), "never overwritten")
  expect_error(resolution_save(p$cfg, p$root, "llm_keywords", p$version, "bad", data.table(term = "x", action = "downweight", factor = 2)), "factor")
  expect_error(resolution_save(p$cfg, p$root, "llm_keywords", p$version, "bad2", data.table(term = "x", action = "llm_assign", factor = NA, class = NA)), "needs the class")
  d <- resolution_rule(ov, "downweight_shared"); expect_equal(d[term == "drift"]$factor, 1 / 3)
  expect_identical(resolutions_list(p$cfg, p$root, "llm_keywords", p$version), "drop_shared")
  f <- file.path(layers_dir(p$cfg, p$root), sprintf("llm_keywords_v%s", p$version), "resolutions", "drop_shared.json")
  j <- jsonlite::read_json(f); j$table[[1]]$term <- "korn"; jsonlite::write_json(j, f, auto_unbox = TRUE, null = "null")
  expect_error(resolution_load(p$cfg, p$root, "llm_keywords", p$version, "drop_shared"), "hash")
})

test_that("drop removes the word from this layer only, llm_assign keeps it in its class; tidy separators", {
  ct <- data.table(code = c("a1", "b1", "c1"), div = c("A", "B", "C"), text = c("drift av gård; korn", "Drift; fisk", "salg; drift"))
  out <- .resolution_apply_text(ct, data.table(term = "drift", action = "drop", factor = NA_real_, class = NA_character_))
  expect_identical(out$text, c("av gård; korn", "fisk", "salg"))
  out2 <- .resolution_apply_text(ct, data.table(term = "drift", action = "llm_assign", factor = NA_real_, class = "B"))
  expect_identical(out2$text, c("av gård; korn", "Drift; fisk", "salg"))
  expect_identical(.resolution_apply_text(ct, data.table(term = "driftig", action = "drop", factor = NA_real_, class = NA_character_))$text, ct$text)
})

test_that("resolved rungs: down-weight 1 = unresolved; drop/down-weight change scores; the run records the resolution", {
  p <- .fx_kw(); ov <- overlap_matrix(p$cfg, layer_load_stored(p$cfg, p$root, "llm_keywords"))
  resolution_save(p$cfg, p$root, "llm_keywords", p$version, "drop_shared", resolution_rule(ov, "drop_shared"))
  resolution_save(p$cfg, p$root, "llm_keywords", p$version, "downweight_shared", resolution_rule(ov, "downweight_shared"))
  resolution_save(p$cfg, p$root, "llm_keywords", p$version, "one", resolution_rule(ov, "downweight_shared", factor = 1))
  cfg <- p$cfg; cfg$.layers <- layers_attach(cfg, p$root, c(layers_build(cfg, p$root, p$ct), list(llm_keywords = layer_load_stored(cfg, p$root, "llm_keywords"))))
  cfg$.valid_div <- setdiff(unique(p$ct$class_codes$div), "00"); cfg$.root <- p$root
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); docs <- tr[, .(doc_id = orgnr, text = paste(company_activity, company_purpose))]
  run <- function(spec) { id <- paste0("tmp_", digest::digest(spec)); register_layer_method(id, "tmp", spec); m <- get_method(id)
    m$predict(m$fit(docs, tr$nace_21_code, p$ct$class_text, cfg), docs, top_k = 20L)[order(doc_id, code)] }
  base <- list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords"))
  p0 <- run(base); p1 <- run(c(base, list(resolve = list(llm_keywords = "one"))))
  expect_equal(p0, p1, tolerance = 1e-12)
  expect_false(isTRUE(all.equal(p0$score, run(c(base, list(resolve = list(llm_keywords = "drop_shared"))))$score)))
  expect_false(isTRUE(all.equal(p0$score, run(c(base, list(resolve = list(llm_keywords = "downweight_shared"))))$score)))
  expect_error(run(c(base, list(resolve = list(llm_keywords = "nope")))), "no resolution 'nope'")
  expect_error(run(c(base, list(resolve = list(notes_includes = "drop_shared")))), "not part of this rung")
  r <- run_benchmark(p$cfg, method_id = "M2a_kw_drop_maxcode", mode = "full", root = p$root, promote = "fixture test")
  u <- jsonlite::read_json(file.path(r$run_dir, "layers_used.json"))
  expect_identical(u$.rung$resolve$llm_keywords$name, "drop_shared"); expect_equal(nchar(u$.rung$resolve$llm_keywords$sha256), 64L)
})

test_that("the Classes tab: the overlap panel under an opened layer, and a per-word resolution saved from it", {
  p <- .fx_kw(); pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "tester"), {
    session$flushReact(); session$flushReact()
    session$setInputs(open = list(i = "llm_keywords", n = 1)); session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "Overlap between classes"); expect_match(h, "Stored resolutions: none"); expect_match(h, ">drift<")
    session$setInputs(res_1 = "drop", res_2 = "downweight", res_factor = 0.5, res_name = "manual_1"); session$setInputs(res_save = 1)
    cf <- load_config(path = pth, root = p$root); expect_identical(resolutions_list(cf, p$root, "llm_keywords", p$version), "manual_1")
    r <- resolution_load(cf, p$root, "llm_keywords", p$version, "manual_1"); expect_setequal(r$table$action, c("drop", "downweight"))
    expect_equal(r$table[action == "downweight"]$factor, 0.5); expect_identical(r$by, "tester")
  })
})
