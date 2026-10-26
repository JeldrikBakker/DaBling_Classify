# Task 12 part B: the coding card and label provenance. Every field filled for every label; blind batches contain no
# suggestion in the HTML; decide-first records the own choice before the suggestions; suggestions-first marks prior
# knowledge; append-only (a second label by the same coder is refused); coders only see their own labels; "later"
# returns the unit to the end of the queue; pools; search without LLM calls; the reference set holds train units only.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.coding_project <- function() {
  p <- fixture_project(); p$cfg$labels$coders <- list("coder_01", "coder_02"); p$cfg$.root <- p$root; p$cfg$project$name <- "fx"
  r <- run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  p$pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root); p$cfg <- load_config(path = p$pth, root = p$root); p$cfg$.root <- p$root; p$run <- r$run_dir; p
}
.mk_batch <- function(p, purpose, mode = NULL, overlap = 0, size = 12L, design = "stratified") {
  spec <- list(purpose = purpose, source = p$run, size = size, min_per_class = 1L, coders = c("coder_01", "coder_02"), overlap = overlap, mode = mode, by = "coder_01", seed = 3L)
  if (purpose == "coding") spec$threshold <- 0.99
  if (purpose == "audit") spec$design <- design
  batch_from_spec(p$cfg, p$root, spec)
}

test_that("labels: every provenance field is filled; append-only; assignment and mode rules; coders see only their own labels", {
  p <- .coding_project(); b <- .mk_batch(p, "audit", overlap = 0.5); cfg <- p$cfg
  a <- b$assignments; u1 <- a[coder == "coder_01" & is_overlap == TRUE]$unit_id[1]; u_only2 <- a[coder == "coder_02" & is_overlap == FALSE]$unit_id[1]
  l1 <- label_write(cfg, p$root, b, u1, "coder_01", "coded", label = "62.01", via = "search_lexical", duration_s = 4.2)
  l2 <- label_write(cfg, p$root, b, u1, "coder_02", "ambiguous", comment = "two activities")
  free1 <- setdiff(a[coder == "coder_01"]$unit_id, u1)
  l3 <- label_write(cfg, p$root, b, free1[1], "coder_01", "cannot_code")
  all <- labels_read(cfg, p$root)
  expect_identical(names(all), LABEL_FIELDS); expect_false(anyNA(all)); expect_true(all(nzchar(as.character(unlist(all[, .(label_id, batch_id, purpose, mode, coder, at, codebook_version, status, via, suggestions_shown)])))))
  expect_identical(l1$label_target, "62"); expect_identical(l1$mode, "blind"); expect_identical(l1$suggestions_shown, "none"); expect_true(l1$is_overlap)
  expect_error(label_write(cfg, p$root, b, u1, "coder_01", "coded", label = "62.02"), "append-only")
  expect_error(label_write(cfg, p$root, b, u_only2, "coder_01", "coded", label = "62.01"), "not assigned")
  expect_error(label_write(cfg, p$root, b, free1[2], "coder_01", "coded", label = "62.01", suggestions_shown = "62:1:0.9"), "never shows suggestions")
  expect_error(label_write(cfg, p$root, b, free1[2], "coder_01", "coded"), "needs a label")
  expect_error(label_write(cfg, p$root, b, free1[2], "coder_01", "accepted"), "synthetic-review")
  expect_true(all(labels_read(cfg, p$root, coder = "coder_01")$coder == "coder_01")); expect_equal(nrow(labels_read(cfg, p$root, coder = "coder_02")), 1L)
  expect_equal(length(list.files(labels_store_dir(cfg, p$root), recursive = TRUE)), 3L)       # one small file per label
})

test_that("queues: progress per coder; 'later' moves a unit to the end; pools", {
  p <- .coding_project(); b <- .mk_batch(p, "audit"); cfg <- p$cfg
  q <- coder_queue(cfg, p$root, b, "coder_01"); first <- q$todo$unit_id[1]; n0 <- nrow(q$todo)
  label_later(cfg, p$root, b$manifest$id, first, "coder_01"); q2 <- coder_queue(cfg, p$root, b, "coder_01")
  expect_identical(utils::tail(q2$todo$unit_id, 1), first); expect_equal(nrow(q2$todo), n0)
  label_write(cfg, p$root, b, q2$todo$unit_id[1], "coder_01", "coded", label = "62.01"); expect_equal(coder_queue(cfg, p$root, b, "coder_01")$done, 1L)
  bt <- .mk_batch(p, "coding", mode = "suggestions-first", size = 5L); u <- bt$assignments$unit_id[1]; cd <- bt$assignments$coder[1]
  label_write(cfg, p$root, bt, u, cd, "coded", label = "47.11", via = "suggestion", suggestions_shown = c("47.11:1:0.8"), chosen_rank = 1L)
  expect_equal(nrow(gold_pool(cfg, p$root)), 1L); expect_true(labels_read(cfg, p$root, batch = bt$manifest$id)$prior_knowledge)
  # part C: both batches were drawn from the TEST split (the fixture's population), so neither label may enter the train pool
  expect_warning(tp0 <- train_pool(cfg, p$root), "test-split units left out"); expect_equal(nrow(tp0), 0L); expect_equal(attr(tp0, "test_split_excluded"), 1L)
  tp <- withCallingHandlers(train_pool(cfg, p$root, reuse_audit = TRUE), warning = function(w) { expect_match(conditionMessage(w), "can no longer serve|test-split units"); invokeRestart("muffleWarning") })
  expect_equal(nrow(tp), 0L); expect_equal(attr(tp, "test_split_excluded"), 2L)
})

test_that("the card: blind has NO suggestion block in the HTML; decide-first records the own choice first; suggestions-first shows them", {
  p <- .coding_project(); ac <- shiny::reactiveVal(p$cfg)
  ba <- .mk_batch(p, "audit"); bd <- .mk_batch(p, "coding", mode = "decide-first", size = 4L)
  shiny::testServer(coding_server, args = list(root = p$root, active_cfg = ac, lang = function() "en", user = function() "nobody"), {
    session$setInputs(coder = "coder_01"); session$setInputs(batch = ba$manifest$id); session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "mode: blind"); expect_match(h, "suggestions are not shown"); expect_false(grepl("wb-sugg", h, fixed = TRUE)); expect_false(grepl(">Suggestions<", h, fixed = TRUE))
    expect_match(h, "covers"); expect_match(h, "Find a class")
    u <- st$unit; session$setInputs(choose = list(c = "62.01", v = "drilldown", r = -1, n = 1)); session$setInputs(save = 1)
    l <- labels_read(p$cfg, p$root, batch = ba$manifest$id); expect_equal(nrow(l), 1L); expect_identical(l$unit_id, u); expect_identical(l$via, "drilldown"); expect_identical(l$suggestions_shown, "none")
    cd <- bd$assignments$coder[1]; session$setInputs(coder = cd); session$setInputs(batch = bd$manifest$id); session$flushReact()
    expect_false(grepl("wb-sugg", paste(output$page$html, collapse = ""), fixed = TRUE))           # decide-first: not before the own choice
    session$setInputs(choose = list(c = "41.10", v = "search_lexical", r = -1, n = 2)); session$setInputs(save = 2); session$flushReact()
    expect_true(grepl("wb-sugg", paste(output$page$html, collapse = ""), fixed = TRUE)); expect_equal(nrow(labels_read(p$cfg, p$root, batch = bd$manifest$id)), 0L)
    session$setInputs(choose = list(c = "47.11", v = "suggestion", r = 1, n = 3)); session$setInputs(save = 3)
    l2 <- labels_read(p$cfg, p$root, batch = bd$manifest$id); expect_identical(l2$first_choice, "41.10"); expect_identical(l2$label, "47.11")
    expect_true(l2$changed_after_suggestion); expect_false(identical(l2$suggestions_shown, "none")); expect_false(l2$prior_knowledge)
  })
})

test_that("search without calls: lexical class search; the reference set holds train units only (a test-only text is never found)", {
  p <- .coding_project(); cfg <- p$cfg
  ix <- class_search_index(cfg, p$root); h <- class_search_lexical(ix, "it tjenester"); expect_true("62" %in% h$div)
  expect_equal(nrow(class_search_lexical(ix, "zzz")), 0L)
  te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet"))); te[1, company_activity := "zzunik testtekst sykkelreparasjon"]; arrow::write_parquet(te, file.path(p$root, "test.parquet"))
  rx <- reference_index(cfg, p$root); expect_identical(rx$set, "train"); expect_equal(nrow(reference_search(rx, "zzunik sykkelreparasjon")), 0L)
  expect_gt(nrow(reference_search(rx, "programvare")), 0L)
  sem <- class_search_semantic(cfg, p$root, "programvare"); expect_equal(nrow(sem$hits), 0L); expect_match(sem$note, "no embedding model")
})

test_that("synthetic review: accept / reject / edit with the given class", {
  p <- .coding_project(); cfg <- p$cfg
  ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  x <- .layer("synthetic", "synthetic", "nb", data.table(code = c("62", "68"), div = c("62", "68"), text = c("Apputvikling for bedrifter", "Utleie av leiligheter")), list(type = "test"))
  layers_write_project(cfg, p$root, ct = ct, extra = list(synthetic = x))
  b <- batch_from_spec(cfg, p$root, list(purpose = "synthetic-review", coders = "coder_01", by = "coder_01"))
  u <- b$units$unit_id
  label_write(cfg, p$root, b, u[1], "coder_01", "accepted"); label_write(cfg, p$root, b, u[2], "coder_01", "edited", edited_text = "Utleie av egne leiligheter")
  l <- labels_read(cfg, p$root, batch = b$manifest$id); expect_setequal(l$status, c("accepted", "edited")); expect_identical(l[status == "edited"]$label_target, "68")
  expect_equal(nrow(train_pool(cfg, p$root)), 2L); expect_false(anyNA(l))
  expect_error(label_write(cfg, p$root, b, u[1], "coder_01", "coded", label = "62"), "append-only|synthetic-review")
})
