# Task 11 part A: the layer framework. The task-05 ladder composed from layers equals the historical class-text
# builders (fixture, Norway, ESCO); layers are versioned and never overwritten; the seen lock; negative evidence is
# never positive text; the harness refuses a layer that differs from every stored version; the Classes tab.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

legacy_tables <- function(cfg, root, ct) { key <- proj_default_variant_key(cfg); out <- list()
  out$M1_nb <- ct$class_text[, c("code", "n_codes", paste0("text_", key)), with = FALSE]
  k2 <- proj_class_variant_keys(cfg)[2]; if (!is.na(k2)) out$M1_en <- ct$class_text[, c("code", "n_codes", paste0("text_", k2)), with = FALSE]
  cc <- ct$class_codes[, c("code", "div", paste0("text_", key)), with = FALSE]; out$M1_nb_maxcode <- cc; out$M1_stem_maxcode <- cc
  kp <- proj_path(root, cfg$paths$klass_notes %||% "")
  if (nzchar(cfg$paths$klass_notes %||% "") && file.exists(kp)) { cn <- build_class_codes_notes(ct$class_codes, kp, key)
    out$M1_notes_maxcode <- class_text_from_notes(cn, "notes_full", key); out$M1_notes_incl_maxcode <- class_text_from_notes(cn, "notes_incl", key)
  } else cn <- codes_notes_from_titles(ct$class_codes, key)
  ep <- proj_path(root, cfg$paths$class_enrich %||% "")
  if (nzchar(cfg$paths$class_enrich %||% "") && file.exists(ep)) { e <- pq_read(ep)
    out$M2a_kw_maxcode <- build_m2a_class_text(cn, e, "kw", key); out$M2a_full_maxcode <- build_m2a_class_text(cn, e, "full", key) }
  out }
compose_vs_legacy <- function(cfg, root) {
  ct <- build_class_text(cfg, train_path = proj_path(root, cfg$paths$train), out_path = tempfile(fileext = ".parquet"))
  L <- lapply(layers_build(cfg, root, ct), function(x) { x$seen <- TRUE; x }); lg <- legacy_tables(cfg, root, ct)
  vapply(names(lg), function(r) identical(as.data.frame(layer_compose(cfg, LADDER[[r]], L)), as.data.frame(lg[[r]])), TRUE)
}

test_that("the task-05 ladder composed from layers equals the historical class texts (fixture, Norway, ESCO)", {
  p <- fixture_project(); r <- compose_vs_legacy(p$cfg, p$root); expect_true(all(r), info = paste(names(r)[!r], collapse = ","))
  expect_true(all(c("M1_nb", "M1_stem_maxcode") %in% names(r)))
  for (cf in c("norway_nace", "esco_isco")) { cfg <- load_config(path = file.path(root, "config", paste0(cf, ".yml")), root = root)
    if (!file.exists(proj_path(root, cfg$paths$train))) next
    r <- compose_vs_legacy(cfg, root); expect_true(all(r), info = paste(cf, paste(names(r)[!r], collapse = ",")))
    if (cf == "norway_nace") expect_length(r, 8L) }
})

test_that("the seen lock: an unseen layer cannot be composed; negative evidence is never positive text", {
  p <- fixture_project(); ct <- build_class_text(p$cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  L <- layers_attach(p$cfg, p$root, layers_build(p$cfg, p$root, ct))
  expect_true(L$titles.nb$seen); expect_silent(layer_compose(p$cfg, LADDER$M1_stem_maxcode, L))
  L$titles.nb$seen <- FALSE; expect_error(layer_compose(p$cfg, LADDER$M1_stem_maxcode, L), "LAYER LOCK")
  L$titles.nb$seen <- TRUE
  neg <- list(kind = "notes_excludes", key = "nb", seen = TRUE, content = data.table(code = ct$class_codes$code, div = ct$class_codes$div, text = "excluded"))
  L$notes_excludes <- neg
  expect_error(layer_compose(p$cfg, list(rep = "max_over_codes", key = "default", layers = c("titles", "notes_excludes")), L), "never positive")
  expect_true(all(c("notes_excludes", "llm_excluded") %in% LAYER_NEGATIVE)); expect_identical(LAYER_LEGACY, "notes_full_legacy")
})

test_that("layers are versioned and never overwritten; a run refuses a layer that differs from every stored version", {
  p <- fixture_project(); d <- layers_dir(p$cfg, p$root)
  v1 <- jsonlite::read_json(file.path(d, "titles.nb_v1", "manifest.json"))
  expect_true(v1$inspection$seen); expect_identical(v1$inspection$seen_by, "test fixture"); expect_length(v1$inspection$examples, min(20L, v1$n_codes))
  expect_false(is.null(v1$inspection$checks$shared_terms))
  w <- layers_write_project(p$cfg, p$root); expect_equal(w$titles.nb$version, 1L)          # same content: no new version
  for (f in c("train.parquet", "test.parquet")) { x <- pq_read(file.path(p$root, f)); x$nace_21_name_nb <- paste(x$nace_21_name_nb, "endret")
    arrow::write_parquet(x, file.path(p$root, f)) }
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE), "HARD CHECK failed: layer 'titles.nb'")
  w2 <- layers_write_project(p$cfg, p$root); expect_equal(w2$titles.nb$version, 2L); expect_false(w2$titles.nb$inspection$seen)
  expect_true(file.exists(file.path(d, "titles.nb_v1", "content.parquet")))                  # v1 kept
  expect_identical(jsonlite::read_json(file.path(d, "titles.nb_v1", "manifest.json"))$content_sha256, v1$content_sha256)
  # task 13 part 0c: on a layer version other than the reference's, a full run is no regression but a promotion
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE), "LOCKBOX: --regression needs the layer versions.*titles.nb: v2, reference v1")
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, promote = "fixture: titles changed"), "LAYER LOCK")
  layer_mark_seen(p$cfg, p$root, "titles.nb", 2L, by = "tester", basis = "looked at 20 examples")
  r <- run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, promote = "fixture: titles changed")
  u <- jsonlite::read_json(file.path(r$run_dir, "layers_used.json")); expect_equal(u$titles.nb$version, 2L); expect_true(u$titles.nb$seen)
})

test_that("the stored Norwegian layers: manifests tracked with provenance, the ladder's layers seen, negative layers not", {
  d <- file.path(root, "data", "processed", "norway_nace", "layers"); skip_if_not(dir.exists(d), "Norwegian layers not stored")
  m <- lapply(list.files(d, pattern = "manifest.json", recursive = TRUE, full.names = TRUE), jsonlite::read_json)
  ids <- vapply(m, function(x) sprintf("%s_v%s", x$id, x$version), ""); seen <- setNames(vapply(m, function(x) isTRUE(x$inspection$seen), TRUE), ids)
  expect_true(all(seen[c("titles.nb_v1", "titles.en_v1", "notes_full_legacy_v1", "notes_includes_v1", "llm_keywords_v1", "llm_typical_v1")]))
  # part B review (2026-10-24): the new layers seen, except the superseded versions
  expect_true(all(seen[c("data_terms_v1", "titles_top.nb_v2", "notes_excludes_v2", "llm_excluded_v1", "embeddings_v1")]))
  expect_false(any(seen[c("notes_excludes_v1", "titles_top.nb_v1")]))
  ids <- vapply(m, `[[`, "", "id")
  kw <- m[[which(ids == "llm_keywords")]]; expect_equal(kw$cost$calls, 623L); expect_match(kw$inspection$seen_basis, "task05_class_enrichment_examples")
  expect_true(isTRUE(m[[which(ids == "notes_full_legacy")]]$legacy))
})

test_that("the Classes tab: class table, layer table, inspection; a layer is marked seen only after its inspection was opened", {
  p <- fixture_project(); cfg <- p$cfg; pth <- intake_save_config(c(cfg, list()), "fx", root = p$root)
  w <- layers_write_project(cfg, p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "tester"), {
    session$flushReact(); expect_match(screen_html(output, SCREEN_PARTS$classes), "Building class texts")   # progress first, no silence
    session$flushReact(); h <- screen_html(output, SCREEN_PARTS$classes)
    expect_match(h, "Layers of class descriptions"); expect_match(h, "Titles"); expect_match(h, "Apply layers")
    session$setInputs(open = list(i = "titles.nb", n = 1)); session$flushReact()
    expect_match(screen_html(output, SCREEN_PARTS$classes), "Inspection")
  })
  none <- p$cfg; none$classification <- list(source = "none")
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = shiny::reactiveVal(none), lang = function() "en"), {
    session$flushReact(); expect_match(screen_html(output, SCREEN_PARTS$classes), "No classification in this project")
  })
})

test_that("the stored ESCO llm layers v0.2 are discarded after review: unseen, and they cannot be marked seen (M2a blocked)", {
  d <- file.path(root, "data", "processed", "esco_isco", "layers"); skip_if_not(dir.exists(d), "ESCO layers not stored")
  for (id in c("llm_keywords", "llm_typical")) { m <- jsonlite::read_json(file.path(d, paste0(id, "_v1"), "manifest.json"))
    expect_false(isTRUE(m$inspection$seen)); expect_true(isTRUE(m$inspection$discarded)); expect_match(m$inspection$review, "discarded after review") }
  p <- fixture_project(); f <- file.path(layers_dir(p$cfg, p$root), "titles.nb_v1", "manifest.json")
  m <- jsonlite::read_json(f, simplifyVector = FALSE); m$inspection$discarded <- TRUE; jsonlite::write_json(m, f, auto_unbox = TRUE, null = "null")
  expect_error(layer_mark_seen(p$cfg, p$root, "titles.nb", 1L, by = "tester"), "discarded after review")
})

test_that("the Classes tab only reads stored layers (no build at display time: part D)", {
  p <- fixture_project(); pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  orig <- get("layers_build", envir = globalenv()); on.exit(assign("layers_build", orig, envir = globalenv()))
  assign("layers_build", function(...) stop("the tab must not build layers"), envir = globalenv())
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "tester"), {
    session$flushReact(); session$flushReact(); h <- screen_html(output, SCREEN_PARTS$classes)
    expect_match(h, "Layers of class descriptions"); expect_false(grepl("must not build", h))
  })
  e <- tempfile("empty"); dir.create(file.path(e, "data", "processed"), recursive = TRUE); cfg0 <- p$cfg; cfg0$.root <- e
  expect_length(layers_load_project(cfg0, e), 0L)
})

# ---- task 17 part D, item 8: a fresh clone holds the manifests of the stored layers, not their content ----
.bare <- function() { p <- fixture_project(); d <- layers_dir(p$cfg, p$root); f <- list.files(d, "\\.parquet$", recursive = TRUE, full.names = TRUE); sha <- vapply(f, function(x) digest::digest(file = x), ""); unlink(f); c(p, list(d = d, files = sha)) }
.mani <- function(d) { f <- list.files(d, "manifest.json", recursive = TRUE, full.names = TRUE); vapply(f, function(x) digest::digest(file = x), "") }
test_that("Apply layers writes missing content back under the same version: the manifests, versions and seen flags do not change", {
  p <- .bare(); m <- .mani(p$d); expect_length(layers_load_project(p$cfg, p$root), 0L); u <- layers_unbuilt(p$cfg, p$root); expect_true(nrow(u) > 1L && all(u$by_apply))
  w <- layers_write_project(p$cfg, p$root); expect_true(all(vapply(w, function(x) as.integer(x$version) == 1L, NA))); expect_identical(.mani(p$d), m)
  expect_identical(vapply(names(p$files), function(x) digest::digest(file = x), ""), p$files); expect_identical(nrow(layers_unbuilt(p$cfg, p$root)), 0L)      # the same files, byte for byte
  L <- layers_load_project(p$cfg, p$root); expect_true(isTRUE(L$titles.nb$seen)); expect_s3_class(class_search_index(p$cfg, p$root)$codes, "data.table")
})
test_that("without the content a caller stops and says what to do; nothing is left out in silence", {
  p <- .bare(); say <- "is registered but its content is not on this machine; build it first"
  expect_error(class_search_index(p$cfg, p$root), say); expect_error(proj_valid_classes(p$cfg, p$root), say)
  cfg <- p$cfg; cfg$enrich$embeddings$model_id <- "m"; expect_match(class_search_semantic(cfg, p$root, "x")$note, say)
  expect_error(layers_load_project(p$cfg, p$root, need = "titles.nb"), say); expect_length(layers_load_project(p$cfg, p$root, need = "notes_includes"), 0L)      # a layer the project does not have is no error
})
test_that("the Enrich screen names registered layers without content and Apply layers brings them back", {
  p <- .bare(); act <- shiny::reactiveVal(p$cfg)
  shiny::testServer(classes_server, args = list(root = p$root, job = NULL, active_cfg = act, lang = function() "en"), {
    for (i in 1:3) session$flushReact(); h <- as.character(output$page$html); expect_match(h, "layers are registered, but their content has not been built on this machine"); expect_no_match(h, "No stored layers yet"); expect_match(h, "Apply layers")
    layers_write_project(p$cfg, p$root); unlink(file.path(p$d, "titles.en_v1", "content.parquet")); st$tick <- st$tick + 1L; for (i in 1:3) session$flushReact()
    h <- as.character(output$page$html); expect_match(h, "without content on this machine: titles.en"); expect_match(as.character(output$layers$html), "titles|Titles") })
})
