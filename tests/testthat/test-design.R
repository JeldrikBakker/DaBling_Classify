# Task 13 part A: the design grammar -- parser, canonical rows, explanations, builder, presets, declarations, objective
# metric, constraints, ablation warning and the write-once design file. Offline, no data beyond the fixture.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("the rows of the spec and the mockup parse; the canonical form is unique and round-trips", {
  rows <- c("majority", "register", "tf-idf", "stemming -> tf-idf", "stemming -> layers[titles+notes+llm] -> tf-idf(max over codes)", "fastText", "logreg",
            "cosine(top 10) -> RAG", "register -> logreg -> RAG (< 0.8)", "logreg + fastText + BM25 -> reranker(llm)", "cosine -> RAG(top 10)",
            "logreg + fastText -> stack", "logreg + fastText + kNN -> ensemble_select", "logreg + BM25 -> RRF", "logreg + fastText -> vote")
  p <- design_parse(rows, policy = "production"); expect_true(p$ok); expect_equal(p$n, length(rows))
  for (r in p$rows) { q <- design_parse_row(r$canonical, "production"); expect_true(q$ok); expect_identical(q$canonical, r$canonical); expect_identical(q$stages, r$stages) }
  # equivalent spellings -> one object
  same <- function(a, b) expect_identical(design_parse_row(a, "production")$stages, design_parse_row(b, "production")$stages)
  same("tf-idf(max over codes)", "tf-idf -> cosine(max over codes)"); same("cosine(max over codes)", "tf-idf(max over codes)")
  same("cosine(top 10) -> RAG", "cosine -> RAG(top 10)"); same("cosine (top 10) -> RAG", "tf-idf -> cosine -> RAG (top 10)")
  same("  Stemming  ->   TF-IDF ", "stemming -> tf-idf"); same("logreg + fastText -> reranker(llm)", "logreg + fasttext -> rerank(llm)")
  # register -> B: the cascade on (not found), implicit; written back without it
  r <- design_parse_row("register -> logreg", "production"); expect_identical(r$stages[[2]]$branches[[1]]$cond, list(type = "not_found", implicit = TRUE))
  expect_identical(r$canonical, "register -> logreg"); same("register -> logreg", "register -> logreg (not found)")
  # comments and empty lines are no rows
  expect_equal(design_parse("# baselines\nmajority\n\n  \nlogreg")$n, 2L)
})

test_that("invalid rows are explained, never refused without a reason", {
  bad <- list("logreg + fastText" = "needs a combiner next", "rerank(llm)" = "needs parallel inputs", "logreg -> fastText" = "is a cascade: 'fasttext' needs a condition",
              "RAG (< 0.8)" = "needs a score of a previous step", "layers[titles] -> logreg" = "feed a class-text scorer", "stemmin -> tf-idf" = "unknown building block 'stemmin' \\(did you mean stemming",
              "logreg -> stemming -> tf-idf" = "comes after a method", "stemming" = "has no method", "logreg -> RAG (< 1.5)" = "between 0 and 1",
              "logreg -> RAG (not found)" = "\\(not found\\) follows a register lookup", "logreg + fastText -> rerank" = "rerank needs its reranker",
              "tf-idf(two vectors)" = "takes \\(max over codes\\) or \\(one vector\\)", "layers -> tf-idf" = "layers needs a list", "logreg[titles]" = "only layers\\[...\\] takes a layer list",
              "stemming -> split compounds -> tf-idf" = "split compounds comes before stemming", "logreg -> -> fastText" = "empty step", "logreg + -> vote" = "empty branch",
              "tf-idf(max over codes" = "unbalanced", "logreg + stemming -> vote" = "'\\+' combines methods only", "logreg (< 0.5) + fastText -> vote" = "single step")
  for (t in names(bad)) { r <- design_parse_row(t, "production"); expect_false(r$ok, info = t); expect_true(any(grepl(bad[[t]], r$errors)), info = paste(t, "->", paste(r$errors, collapse = " | "))) }
  # information policy research: the reference list is a baseline only
  expect_true(design_parse_row("register", "research")$ok)
  expect_match(design_parse_row("register -> logreg", "research")$errors, "information policy 'research'")
  expect_true(design_parse_row("register -> logreg", "production")$ok)
  expect_match(design_parse(c("logreg", "logreg"))$rows[[2]]$warnings, "the same pipeline as row 1")
})

test_that("the builder (click-to-insert) and the text field give the same object", {
  typed <- "stemming -> layers[titles+notes] -> tf-idf(max over codes)"
  b <- list(text = "", cursor = 0L); for (tk in c("stemming", "->", "layers[titles+notes]", "->", "cosine(max over codes)")) b <- design_builder_insert(b$text, tk, b$cursor)
  expect_identical(b$text, "stemming -> layers[titles+notes] -> cosine(max over codes)")
  expect_identical(design_parse_row(b$text)$stages, design_parse_row(typed)$stages)
  # inserting in the middle at the cursor, and on a new line
  x <- design_builder_insert("logreg + fastText", "+ BM25", nchar("logreg + fastText")); x <- design_builder_insert(x$text, "-> rerank(llm)", x$cursor)
  expect_identical(design_parse_row(x$text, "production")$stages, design_parse_row("logreg + fastText + BM25 -> reranker(llm)", "production")$stages)
  y <- design_builder_insert("majority\n", "logreg"); expect_identical(y$text, "majority\nlogreg")
  expect_true(all(vapply(DESIGN_BUILDER, function(t) t %in% c("->", "+", "(< 0.8)", "(top 10)", "(not found)") || !is.na(design_block_id(sub("[\\[(].*$", "", t))), TRUE)))
})

test_that("presets: the Norwegian deliverable resolves to the rows of the full gate, in the gate's order", {
  gate <- c("M0a_majority", "M0b_tfidf_logreg", "M3_fasttext", "M1_nb", "M1_en", "M1_nb_maxcode", "M1_stem_maxcode", "M1_notes_maxcode", "M1_notes_incl_maxcode", "M2a_kw_maxcode", "M2a_full_maxcode")
  p <- design_parse(design_preset("deliverable")); expect_true(p$ok)
  expect_identical(vapply(p$rows, design_resolve_row, ""), gate)
  expect_identical(vapply(design_parse(design_preset("ladder"))$rows, design_resolve_row, ""), gate[-(1:3)])
  b <- design_parse(design_preset("baselines")); expect_true(b$ok); expect_true(is.na(design_resolve_row(b$rows[[2]])))   # register: part B
  expect_identical(design_resolve_row(design_parse_row("split compounds -> stemming -> tf-idf(max over codes)")), "M1_stem_split_maxcode")
  expect_true(is.na(design_resolve_row(design_parse_row("stemming -> layers[titles+embeddings+notes] -> tf-idf"))))     # composable, no registered rung
  expect_error(design_preset("nope"), "unknown preset")
})

test_that("declarations per step: learns, fit split, tuning metric, LLM calls, availability, files and packages", {
  expect_true(all(vapply(DESIGN_BLOCKS, function(b) length(b$declares$files) > 0L && length(b$declares$packages) > 0L, TRUE)))     # v2 rule 8
  expect_true(all(vapply(DESIGN_BLOCKS, `[[`, "", "kind") %in% DESIGN_KINDS))
  d <- design_declare(design_parse_row("register -> logreg -> RAG (< 0.8)", "production"))$steps
  expect_identical(d$block, c("register", "logreg", "rag")); expect_identical(d$fit_on, c("train", "train", "-")); expect_identical(d$tunes_on_dev, c(NA, "top1", NA))
  expect_match(d$llm_calls_per_record[3], "^<= 1 \\(only the records below 0.8"); expect_identical(d$available, c(TRUE, TRUE, TRUE)); expect_identical(d$built_in[3], "yes")                 # part C: RAG built
  expect_identical(d$condition, c("", "not found (implicit)", "< 0.8"))
  s <- design_declare(design_parse_row("logreg + fastText -> stack"), objective = "macro_f1")
  expect_match(s$steps[block == "stack"]$fit_on, "^dev"); expect_true(is.na(s$steps[block == "stack"]$tunes_on_dev))   # part B: stack has no tuning step
  expect_identical(s$steps[block == "logreg"]$tunes_on_dev, "macro_f1")                                                   # part B: the objective by default
  expect_match(s$errors, "'fasttext' cannot tune on it \\(declared: it tunes on top1")
  expect_match(design_declare(design_parse_row("logreg + kNN -> ensemble_select"))$steps[block == "ensemble_select"]$fit_on, "out-of-fold")
  r <- design_declare(design_parse_row("logreg + fastText -> rerank(llm)"))$steps; expect_identical(r[block == "rerank"]$fit_on, "-"); expect_identical(r[block == "rerank"]$llm_max, 1)
  m <- design_declare(design_parse_row("stemming -> tf-idf(max over codes)"))
  expect_identical(m$resolves_to, "M1_stem_maxcode"); expect_true(m$runnable); expect_true(all(c("SnowballC", "text2vec") %in% m$packages))
  expect_true(design_declare(design_parse_row("cosine -> RAG(top 10)", "production"))$runnable)                      # part C
  expect_false(design_declare(design_parse_row("logreg + fastText -> rerank(llm)", "production"))$runnable)            # rerank(llm): not in part C
})

test_that("one objective metric per design: a tuning step on another metric is an error (AMLB)", {
  p <- fixture_project()
  expect_true(design_new(p$cfg, p$root, "obj", "logreg\nmajority", objective = "top1")$ok)
  # part B (reviewer 2026-11-05): a tuning step takes the objective; refused only where a block cannot tune on it
  expect_true(design_new(p$cfg, p$root, "obj", "logreg\nmajority", objective = "macro_f1")$ok)
  d <- design_new(p$cfg, p$root, "obj", "fastText\nmajority", objective = "macro_f1"); expect_false(d$ok)
  expect_match(d$errors, "row 1 \\(fastText\\): objective 'macro_f1': 'fasttext' cannot tune on it")
  expect_match(design_new(p$cfg, p$root, "obj", "logreg(tune = top1)", objective = "macro_f1")$errors, "is set to tune on top1")
  expect_match(design_new(p$cfg, p$root, "obj", "logreg", objective = "coverage95")$errors, "'logreg' cannot tune on it")
  expect_true(design_new(p$cfg, p$root, "obj", "majority\ntf-idf", objective = "coverage95")$ok)          # no tuning step
  expect_error(design_new(p$cfg, p$root, "obj", "majority", objective = "accuracy"), "objective metric is one of")
})

test_that("constraints: recorded, validated; an LLM row needs a budget; the guard stops a run at the budget", {
  p <- fixture_project()
  expect_error(design_constraints(list(gpus = 1)), "unknown constraint"); expect_error(design_constraints(list(llm_calls = -1)), "one number >= 0")
  cn <- design_constraints(list(time_budget_min = 60)); expect_equal(cn$llm_calls, 0L); expect_true(cn$cores >= 1L)
  d <- design_new(p$cfg, p$root, "llm", "cosine -> RAG(top 10)", policy = "production"); expect_false(d$ok); expect_match(d$errors, "LLM budget is 0 calls")
  d2 <- design_new(p$cfg, p$root, "llm", "cosine -> RAG(top 10)", policy = "production", constraints = list(llm_calls = 100, llm_tokens = 50000)); expect_true(d2$ok)
  expect_equal(d2$constraints$llm_calls, 100); expect_equal(d2$rows[[1]]$llm_calls_per_record_max, 1)
  g <- design_llm_guard(d2$constraints); for (i in 1:100) g$add(1, 400); expect_equal(g$used()[["calls"]], 100)
  expect_error(g$add(1, 0), "LLM BUDGET: the design allows 100 calls"); expect_error(design_llm_guard(cn)$add(1), "LLM BUDGET")
})

test_that("ablation warning: adjacent rows that differ in more than one block, with valid intermediate rows", {
  a <- design_ablation(design_parse(c("tf-idf", "stemming -> layers[titles+notes] -> tf-idf(max over codes)")))
  expect_length(a, 1L); expect_equal(a[[1]]$differ, 3L); expect_match(a[[1]]$message, "rows 1 and 2 differ in 3 building blocks")
  expect_true(length(a[[1]]$intermediate) >= 1L); expect_true(all(vapply(a[[1]]$intermediate, function(t) design_parse_row(t)$ok, TRUE)))
  expect_true("stemming -> tf-idf -> cosine" %in% a[[1]]$intermediate || "layers[titles+notes] -> tf-idf -> cosine" %in% a[[1]]$intermediate)
  # one block apart (the ladder steps): no warning; nothing shared: no warning
  expect_length(design_ablation(list(rows = design_parse(design_preset("ladder"))$rows[4:8])), 0L)
  expect_length(design_ablation(design_parse(c("majority", "logreg"))), 0L)
})

test_that("design files: written before the run, versioned, never overwritten, hash-checked; invalid designs are not saved", {
  p <- fixture_project(); txt <- design_preset("deliverable")
  d <- design_new(p$cfg, p$root, "nor_deliv", txt); expect_true(d$ok)
  expect_identical(d$project, "fx"); expect_identical(d$policy, "research"); expect_identical(d$splits$version, "canonical"); expect_false(is.na(d$splits$manifest_sha256))
  expect_true(all(c("titles", "notes_includes", "llm_keywords", "llm_typical", "notes_full_legacy") %in% names(d$layers)))
  expect_true(isTRUE(d$layers$titles$titles.nb$seen)); expect_equal(d$layers$titles$titles.nb$version, 1L)
  f1 <- design_save(d, p$cfg, p$root); expect_match(basename(f1), "^nor_deliv_v1\\.yml$"); expect_true(file.exists(f1))
  expect_identical(design_save(d, p$cfg, p$root), f1)                                                                 # unchanged: the same version
  b <- design_load(f1); expect_equal(length(b$rows), 11L); expect_identical(b$rows[[3]]$resolves_to, "M3_fasttext"); expect_identical(b$objective, "top1")
  d2 <- design_new(p$cfg, p$root, "nor_deliv", paste(txt, "logreg + fastText -> vote", sep = "\n")); expect_true(d2$ok)
  f2 <- design_save(d2, p$cfg, p$root); expect_match(basename(f2), "_v2\\.yml$"); expect_identical(design_load(f1)$content_sha256, b$content_sha256)   # v1 untouched
  expect_true(d2$rows[[12]]$runnable); expect_true(is.na(d2$rows[[12]]$resolves_to))                                  # vote: built in part B, a composed row
  Sys.chmod(f1, "0644"); x <- readLines(f1); x[grep("^objective:", x)] <- "objective: macro_f1"; writeLines(x, f1)
  expect_error(design_load(f1), "differs from its content hash")
  bad <- design_new(p$cfg, p$root, "bad", "logreg + fastText"); expect_false(bad$ok); expect_error(design_save(bad, p$cfg, p$root), "not saved")
  expect_false(file.exists(file.path(design_dir(p$cfg, p$root), "bad_v1.yml")))
  pr <- design_save(design_new(p$cfg, p$root, "mine", "majority\nlogreg"), p$cfg, p$root, preset = TRUE)
  expect_match(pr, "presets/mine_v1\\.yml$"); expect_identical(design_preset("mine", p$root, p$cfg), "majority\nlogreg")
  expect_error(design_new(p$cfg, p$root, "a b", "majority"), "letters, digits")
})

test_that("the same design runs on the ESCO project without a code change (v2 rule 1)", {
  skip_if_not(file.exists(file.path(root, "config", "esco_isco.yml")))
  cfg <- suppressWarnings(load_config(path = file.path(root, "config", "esco_isco.yml"), root = root))
  d <- design_new(cfg, root, "esco_deliv", design_preset("deliverable")); expect_true(d$ok); expect_identical(d$project, "esco_isco")
  expect_identical(vapply(d$rows, `[[`, "", "resolves_to")[c(1:3, 10:11)], c("M0a_majority", "M0b_tfidf_logreg", "M3_fasttext", "M2a_kw_maxcode", "M2a_full_maxcode"))
  expect_equal(d$layers$llm_keywords$llm_keywords$version, 2L); expect_true(isTRUE(d$layers$llm_keywords$llm_keywords$seen))
  expect_false(dir.exists(file.path(root, "experiments", "esco_isco")) && length(list.files(file.path(root, "experiments", "esco_isco"), "^esco_deliv")))   # not saved by the test
})
