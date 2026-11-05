# Task 12 part C: quality of the labels. kappa / alpha against hand-computed values (and Krippendorff's published
# example); agreement, disagreements and VERSIONED adjudication; final labels; the LLM rater offline (a fake chat:
# 0 calls) -- overlap units only, never in a pool, budget cap, invalid answers counted and not written, reruns free,
# compared with blind labels only; the LLM-coder disagreement design; the reference set as a stored artefact that the
# card only reads, growing with validated labels and never with a label of a test-split unit (research and production);
# non-classes never offered; texts joined without "..".
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.q_project <- function(coders = c("coder_01", "coder_02", "coder_03")) {
  p <- fixture_project(); p$cfg$labels$coders <- as.list(coders); p$cfg$.root <- p$root; p$cfg$project$name <- "fx"
  r <- run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  p$pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root); p$cfg <- load_config(path = p$pth, root = p$root); p$cfg$.root <- p$root; p$run <- r$run_dir; p
}
.audit <- function(p, overlap = 1, size = 12L, coders = c("coder_01", "coder_02"), mode = NULL, purpose = "audit")
  batch_from_spec(p$cfg, p$root, list(purpose = purpose, design = "stratified", source = p$run, size = size, min_per_class = 1L, coders = coders, overlap = overlap,
                                      by = "coder_01", seed = 5L, mode = mode, threshold = if (purpose == "coding") 0.99))

test_that("kappa and alpha: hand-computed values and Krippendorff's published nominal example", {
  expect_equal(kappa_cohen(c("a", "a", "b", "c"), c("a", "b", "b", "c")), (0.75 - 5 / 16) / (1 - 5 / 16))
  expect_equal(kappa_cohen(c("a", "b"), c("a", "b")), 1); expect_true(is.na(kappa_cohen(c("a", "a"), c("a", "a"))))
  expect_equal(alpha_krippendorff(c(1, 1, 2, 2, 3, 3, 4, 4), c("a", "a", "a", "b", "b", "b", "c", "c")), 2 / 3)
  A <- c(1, 2, 3, 3, 2, 1, 4, 1, 2, NA, NA, NA); B <- c(1, 2, 3, 3, 2, 2, 4, 1, 2, 5, NA, 3); C <- c(NA, 3, 3, 3, 2, 3, 4, 2, 2, 5, 1, NA); D <- c(1, 2, 3, 3, 2, 4, 4, 1, 2, 5, 1, NA)
  expect_equal(round(alpha_krippendorff(rep(1:12, 4), c(A, B, C, D)), 3), 0.743)        # Krippendorff (2011), nominal
  expect_true(is.na(alpha_krippendorff(c(1, 2), c("a", "b"))))                          # no pairable unit
})

test_that("agreement, disagreements, versioned adjudication, final labels, coders over time, ambiguity", {
  p <- .q_project(); cfg <- p$cfg; b <- .audit(p); u <- unique(b$assignments$unit_id)[1:4]
  for (k in 1:4) label_write(cfg, p$root, b, u[k], "coder_01", "coded", label = c("62.01", "47.11", "41.10", "62.02")[k])
  label_write(cfg, p$root, b, u[1], "coder_02", "coded", label = "62.09"); label_write(cfg, p$root, b, u[2], "coder_02", "coded", label = "68.20")
  label_write(cfg, p$root, b, u[3], "coder_02", "cannot_code"); label_write(cfg, p$root, b, u[4], "coder_02", "ambiguous", label = "62.01")
  a <- batch_agreement(cfg, p$root, b$manifest$id)                                      # outcomes: 62/62, 47/68, 41/<cannot>, 62/62
  expect_equal(a$units, 4L); expect_equal(a$all_agree, 0.5)
  expect_equal(a$pairs$kappa, kappa_cohen(c("62", "47", "41", "62"), c("62", "68", "<cannot_code>", "62")))
  expect_equal(a$alpha, alpha_krippendorff(rep(u, 2), c("62", "47", "41", "62", "62", "68", "<cannot_code>", "62")))
  d <- disagreements(cfg, p$root, b$manifest$id); expect_setequal(d$unit_id, u[2:3])
  expect_error(adjudicate(cfg, p$root, b$manifest$id, u[1], "62.01", by = "coder_03"), "no disagreement")
  expect_error(adjudicate(cfg, p$root, b$manifest$id, u[2], "47.11", by = "coder_01", method = "third_coder"), "third coder")
  adjudicate(cfg, p$root, b$manifest$id, u[2], "47.11", by = "coder_03", method = "third_coder")
  adjudicate(cfg, p$root, b$manifest$id, u[2], "68.20", by = "reviewer", method = "decision", comment = "rental, not retail")
  v <- adjudications_read(cfg, p$root, b$manifest$id, all_versions = TRUE); expect_equal(v[unit_id == u[2]]$version, 1:2)   # versions kept
  f <- final_labels(cfg, p$root, b$manifest$id)
  expect_identical(f[unit_id == u[2]]$final, "68"); expect_identical(f[unit_id == u[2]]$basis, "adjudicated")
  expect_identical(f[unit_id == u[1]]$basis, "agreed"); expect_identical(f[unit_id == u[3]]$basis, "disputed"); expect_true(is.na(f[unit_id == u[3]]$final))
  cq <- coder_quality(cfg, p$root); expect_setequal(cq$coder, c("coder_01", "coder_02")); expect_equal(cq[coder == "coder_02"]$overlap_agree, 0.5)
  am <- ambiguity_by_class(cfg, p$root); expect_true(nrow(am$labels) > 0L); expect_true(all(c("class", "mixed_units", "entropy") %in% names(am$register)))
  expect_false("00" %in% am$register$class)
})

test_that("the LLM rater offline: overlap units only, budget, invalid answers counted, never in a pool, rerun free, blind labels only", {
  p <- .q_project(); cfg <- p$cfg; b <- .audit(p, overlap = 0.5); ov <- unique(b$assignments[is_overlap == TRUE]$unit_id)
  pc <- llm_resolve(cfg); pc$model <- "fake-1"; cd <- tempfile("cache")
  for (x in ov) for (cdr in b$assignments[unit_id == x]$coder) label_write(cfg, p$root, b, x, cdr, "coded", label = "62.01")
  plan <- llm_rater_plan(cfg, p$root, b, pc, cache_dir = cd); expect_setequal(plan$unit_id, ov)
  expect_true(all(grepl("Candidate classes", plan$user))); expect_false(any(grepl("- 00:", plan$user, fixed = TRUE)))          # non-class never a candidate
  e <- llm_rater_estimate(cfg, plan, max_calls = 2L, pc); expect_equal(e$calls, 2L); expect_equal(e$over_budget, length(ov) - 2L); expect_gt(e$tokens, 0)
  n <- 0L; fake <- function(s, u, sc) { n <<- n + 1L; cands <- unlist(sc$properties$code$enum)
    list(status = 200L, content = if (n == 1L) "{not json" else jsonlite::toJSON(list(code = if ("62" %in% cands) "62" else cands[1], reason = "software"), auto_unbox = TRUE),
         metrics = list(prompt_tokens = 300L, completion_tokens = 20L, duration_s = 0.1, model_id = "fake-1")) }
  r <- llm_rater_run(cfg, p$root, b, max_calls = 3L, pcfg = pc, chat = fake, plan = plan, cache_dir = cd)
  expect_equal(r$cost$calls, 3L); expect_equal(r$cost$invalid, 1L); expect_equal(r$cost$labels_written, 2L); expect_equal(r$cost$not_rated_budget, length(ov) - 3L)
  expect_equal(nrow(r$invalid), 1L); expect_equal(r$cost$prompt_tokens, 900)
  expect_equal(nrow(r$cost$per_call), 3L); expect_equal(r$cost$fingerprints$distinct, 0L); expect_equal(r$cost$fingerprints$without, 3L)
  l <- labels_read(cfg, p$root, batch = b$manifest$id, coder = "llm:fake-1"); expect_equal(nrow(l), 2L); expect_true(all(l$via == "llm")); expect_false(anyNA(l))
  expect_false(any(startsWith(gold_pool(cfg, p$root)$coder, "llm:"))); expect_false(any(startsWith(coder_outcomes(cfg, p$root)$coder, "llm:")))
  expect_error(label_write(cfg, p$root, b, setdiff(b$assignments$unit_id, ov)[1], "llm:fake-1", "coded", label = "62.01"), "overlap units only")
  n0 <- n; r2 <- llm_rater_run(cfg, p$root, b, max_calls = 50L, pcfg = pc, chat = fake, cache_dir = cd)     # the rest; rated units skipped
  expect_equal(r2$cost$labels_written + r2$cost$invalid, length(ov) - 2L)
  rep <- llm_rater_report(cfg, p$root, b$manifest$id); expect_true(nrow(rep$coders) >= 1L); expect_true(all(rep$coders$agree >= 0))
  # a rerun from the cache makes 0 calls (fresh batch store, same prompts)
  file.remove(list.files(file.path(labels_store_dir(cfg, p$root), b$manifest$id), pattern = "llm-fake", full.names = TRUE)); n1 <- n
  r3 <- llm_rater_run(cfg, p$root, b, max_calls = 50L, pcfg = pc, chat = fake, cache_dir = cd); expect_equal(n - n1, r3$cost$calls); expect_gte(r3$cost$cache_hits, 2L)
  # suggestions-first labels are not independent: no LLM-coder comparison
  bs <- .audit(p, overlap = 1, size = 4L, purpose = "coding", mode = "suggestions-first"); x <- bs$assignments$unit_id[1]
  for (cdr in bs$assignments[unit_id == x]$coder) label_write(cfg, p$root, bs, x, cdr, "coded", label = "62.01", suggestions_shown = "62:1:0.9")
  llm_rater_run(cfg, p$root, bs, max_calls = 5L, pcfg = pc, chat = fake, cache_dir = cd)
  expect_equal(nrow(llm_rater_report(cfg, p$root, bs$manifest$id)$coders), 0L)
})

test_that("LLM-coder disagreements are a train design: units whose top-2 form a disagreed class pair", {
  f <- data.table(unit_id = sprintf("u%02d", 1:6), n = 1L, pred1 = c("62", "68", "47", "62", "01", "41"), score1 = c(.5, .6, .9, .55, .8, .7), pred2 = c("47", "47", "62", "68", "02", "43"), score2 = c(.4, .3, .05, .5, .1, .2))
  pr <- data.table(human = c("47", "62"), llm = c("62", "68")); attr(pr, "target") <- identity
  s <- design_train(f, 5L, list(list(kind = "llm_disagreement", share = 1)), pairs = pr)
  expect_setequal(s$units$unit_id, c("u01", "u03", "u04")); expect_identical(s$units$unit_id[1], "u04")        # smallest margin first
  expect_error(design_train(f, 2L, list(list(kind = "llm_disagreement", share = 1)), pairs = data.table()), "no LLM-coder disagreements")
})

test_that("the reference index: a stored artefact the card reads (never builds), stale when the train units change", {
  p <- .q_project(); cfg <- p$cfg
  expect_identical(reference_index_load(cfg, p$root)$status, "not_built")
  m <- reference_index_build(cfg, p$root); expect_true(all(c("files", "packages") %in% names(m$declares))); expect_gt(m$units, 0L)
  r <- reference_index_load(cfg, p$root); expect_identical(r$status, "ok"); expect_gt(nrow(reference_search(r$ix, "programvare")), 0L)
  ac <- shiny::reactiveVal(cfg); b <- .audit(p, overlap = 0)
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); tr[1, company_activity := "endret tekst"]; arrow::write_parquet(tr, file.path(p$root, "train.parquet"))
  expect_identical(reference_index_load(cfg, p$root)$status, "stale")
  shiny::testServer(coding_server, args = list(root = p$root, active_cfg = ac, lang = function() "en", user = function() "nobody"), {
    session$setInputs(coder = "coder_01"); session$setInputs(batch = b$manifest$id); session$setInputs(q = "it tjenester"); session$flushReact()
    h <- paste(output$page$html, collapse = ""); expect_match(h, "out of date"); expect_match(h, "Class descriptions \\(lexical\\)") })
  expect_identical(reference_index_load(cfg, p$root)$status, "stale")                      # the card did not rebuild it
})

test_that("the reference set grows with validated labels of train units; a label of a test-split unit never enters it (research and production)", {
  for (pol in c("research", "production")) {
    p <- .q_project(); cfg <- p$cfg; cfg$policy$information <- pol
    cf <- crossfit_run(cfg, p$root, "M0b_tfidf_logreg", folds = 2L, seed = 1L)
    bt <- batch_from_spec(cfg, p$root, list(purpose = "train", source = cf$dir, size = 6L, components = list(list(kind = "random", share = 1)), coders = "coder_01", by = "coder_01"))
    ba <- .audit(p, overlap = 0); ut <- bt$assignments$unit_id[1]; ua <- ba$assignments$unit_id[1]
    label_write(cfg, p$root, bt, ut, "coder_01", "coded", label = "62.01")
    label_write(cfg, p$root, ba, ua, ba$assignments[unit_id == ua]$coder[1], "coded", label = "62.01")
    v <- reference_validated(cfg, p$root); expect_identical(v$unit_id, ut); expect_equal(attr(v, "test_split_excluded"), 1L)
    expect_false(ua %in% v$unit_id)
    tp <- suppressWarnings(train_pool(cfg, p$root, reuse_audit = TRUE)); expect_false(ua %in% tp$unit_id)
    reference_index_build(cfg, p$root); ix <- reference_index_load(cfg, p$root)$ix
    q <- unit_texts(cfg, p$root, bt)[unit_id == ut]$text; h <- reference_search(ix, q, 10L, validated = v)
    expect_true("label" %in% h$source)
    qa <- unit_texts(cfg, p$root, ba)[unit_id == ua]$text; ha <- reference_search(ix, qa, 50L, validated = v)
    expect_false(any(ha$source == "label" & ha$text == qa))
  }
})

test_that("non-classes are never offered; role texts are joined without '..'", {
  p <- .q_project(); cfg <- p$cfg; ix <- class_search_index(cfg, p$root)
  expect_false(any(ix$codes$div == "00" | ix$codes$code == "00"))
  expect_identical(.join_texts(list(c("Utleie av maskiner.", "A", NA, "Same"), c("Utleie av maskiner.", "B.", "C", "Same"))), c("Utleie av maskiner.", "A. B.", "C", "Same"))
  expect_identical(.join_texts(list("Formål: drift", "utleie")), "Formål: drift. utleie")
})

test_that("the Batches tab: agreement column, the quality panel, the LLM estimate (0 calls), adjudication", {
  p <- .q_project(); cfg <- p$cfg; b <- .audit(p, overlap = 1, size = 6L); u <- unique(b$assignments$unit_id)[1:2]
  label_write(cfg, p$root, b, u[1], "coder_01", "coded", label = "62.01"); label_write(cfg, p$root, b, u[1], "coder_02", "coded", label = "47.11")
  label_write(cfg, p$root, b, u[2], "coder_01", "coded", label = "62.01"); label_write(cfg, p$root, b, u[2], "coder_02", "coded", label = "62.01")
  ac <- shiny::reactiveVal(cfg)
  shiny::testServer(batches_server, args = list(root = p$root, active_cfg = ac, lang = function() "en", user = function() "reviewer"), {
    session$flushReact(); h <- paste(output$page$html, collapse = ""); expect_match(h, "α ")
    q <- paste(output$quality$html, collapse = ""); expect_match(q, "Krippendorff"); expect_match(q, "Disagreements: 1 \\(0 adjudicated\\)"); expect_match(q, "Reference index not built")
    session$setInputs(llm_estimate = 1); q <- paste(output$quality$html, collapse = ""); expect_match(q, "Estimate: ")
    session$setInputs(adj_unit = u[1], adj_label = "62.01", adj_method = "decision", adj_comment = "", adjudicate = 1)
    expect_match(paste(output$quality$html, collapse = ""), "1 adjudicated")
  })
  expect_equal(nrow(adjudications_read(cfg, p$root)), 1L)
})

test_that("RAG rule: a retrieved example is never identical to the text being coded; coding batches on a labelled population say so", {
  p <- .q_project(); cfg <- p$cfg
  ex <- data.table(text = c("Utleie av fast eiendom.", "utleie  av FAST eiendom", "Utleie av fast eiendom. Formaal: utleie", "Kjop og salg av eiendom."), code = "68")
  # part D: containment in either direction drops the example too (the wider rule)
  expect_identical(rag_drop_identical(cfg, ex, "Utleie av fast eiendom")$text, "Kjop og salg av eiendom.")
  expect_identical(rag_drop_identical(cfg, data.table(text = c("eiendom", "Legetjenester. Formaal: Legetjenester.", "Tannlege"), code = "x"), "Legetjenester.")$text, c("eiendom", "Tannlege"))
  expect_message(bc <- .audit(p, overlap = 0, size = 4L, purpose = "coding"), "no unlabelled population")
  expect_identical(bc$manifest$source$pools, "none")
  b <- .audit(p, overlap = 1, size = 40L); pc <- llm_resolve(cfg); pc$model <- "fake-1"
  plan <- llm_rater_plan(cfg, p$root, b, pc, cache_dir = tempfile("cache"))
  own <- vapply(seq_len(nrow(plan)), function(i) { ex <- regmatches(plan$user[i], gregexpr('- "[^"]*" ->', plan$user[i]))[[1]]; ex <- tolower(gsub('^- "|[.]?" ->$', "", ex)); t <- tolower(sub("[.]$", "", plan$text[i]))
    any(grepl(t, ex, fixed = TRUE) | vapply(ex, function(e) grepl(e, t, fixed = TRUE), TRUE)) }, TRUE)
  expect_false(any(own)); expect_true(any(grepl("-> ", plan$user, fixed = TRUE)))             # examples remain, only identical ones go
})

test_that("the LLM rater stops at the first HTTP error (fail fast) and records why", {
  p <- .q_project(); cfg <- p$cfg; b <- .audit(p, overlap = 1, size = 10L); pc <- llm_resolve(cfg); pc$model <- "gone-1"; n <- 0L
  err <- function(s, u, sc) { n <<- n + 1L; list(status = 404L, content = "", metrics = list(error = "The model has been deprecated", prompt_tokens = NA, completion_tokens = NA, duration_s = 0.1)) }
  r <- llm_rater_run(cfg, p$root, b, max_calls = 50L, pcfg = pc, chat = err, cache_dir = tempfile("cache"))
  expect_equal(n, 1L); expect_equal(r$cost$calls, 1L); expect_equal(r$cost$invalid, 1L); expect_match(r$cost$aborted, "HTTP 404: The model has been deprecated")
  expect_equal(r$cost$not_rated_aborted, length(unique(b$assignments[is_overlap == TRUE]$unit_id)) - 1L); expect_equal(r$cost$labels_written, 0L)
})

test_that("fingerprints: stored per call, counted per run; the rater report lists its runs", {
  p <- .q_project(); cfg <- p$cfg; b <- .audit(p, overlap = 1, size = 6L); pc <- llm_resolve(cfg); pc$model <- "fp-1"; n <- 0L
  fk <- function(s, u, sc) { n <<- n + 1L; list(status = 200L, content = jsonlite::toJSON(list(code = unlist(sc$properties$code$enum)[1], reason = "r"), auto_unbox = TRUE),
                                               metrics = list(prompt_tokens = 10L, completion_tokens = 2L, duration_s = 0.1, model_id = "fp-1-2026", fingerprint = c("fp_a", "fp_b")[(n %% 2L) + 1L])) }
  cd <- tempfile("cache"); r <- llm_rater_run(cfg, p$root, b, 50L, pcfg = pc, chat = fk, cache_dir = cd)
  expect_equal(r$cost$fingerprints$distinct, min(2L, n)); expect_setequal(unlist(r$cost$fingerprints$ids), unique(c("fp_a", "fp_b")[(seq_len(n) %% 2L) + 1L]))
  rec <- jsonlite::read_json(list.files(cd, full.names = TRUE)[1]); expect_true(rec$fingerprint %in% c("fp_a", "fp_b"))                  # per call, in the cache
  runs <- llm_rater_report(cfg, p$root, b$manifest$id)$runs; expect_equal(nrow(runs), 1L); expect_equal(runs$fingerprints, min(2L, n))
  expect_identical(fingerprint_summary(c("a", NA, "a", "b", ""))[c("distinct", "answers", "without")], list(distinct = 2L, answers = 5L, without = 2L))
})

test_that("rater candidates are recall first: the full list for <= 20 classes; else the source run's top-10 plus the example classes", {
  desc <- data.table(class = sprintf("%02d", 1:8)); cfg <- .q_project()$cfg
  expect_identical(.rater_candidates(cfg, NULL, NULL, desc, "anything")$cands, desc$class)                       # <= RATER_FULL_LIST_MAX
  expect_identical(.rater_candidates(cfg, NULL, NULL, desc, "anything")$source, "full list")
  big <- data.table(class = sprintf("%02d", 1:30)); tk <- sprintf("%02d", c(30:21, 1, 2))
  cd <- .rater_candidates(cfg, NULL, NULL, big, "anything", topk = tk)
  expect_setequal(cd$cands, sprintf("%02d", 21:30)); expect_identical(cd$source, "source run top-k")            # k = 10, deduplicated
  expect_identical(.rater_candidates(cfg, NULL, NULL, big, "x", topk = c("99", "01"))$source, "full list (fewer than 3 found)")
})

test_that("rater_source_topk: the batch's source run ranking per unit, target classes, non-classes dropped", {
  p <- .q_project(); b <- .audit(p, overlap = 1); u <- unique(b$assignments$unit_id)
  tk <- rater_source_topk(p$cfg, p$root, b, u, k = 3L)
  expect_true(all(names(tk) %in% u)); expect_true(all(lengths(tk) >= 1L & lengths(tk) <= 3L)); expect_false(any(proj_non_class(p$cfg, unlist(tk))))
  expect_false(anyNA(unlist(tk)))                                                    # unscored documents (code NA) give no ranking
  expect_identical(vapply(tk, `[`, "", 1), stats::setNames(proj_target(p$cfg, b$units$pred1[match(names(tk), b$units$unit_id)]), names(tk)))   # top-1 = the batch's pred1
  b0 <- b; b0$manifest$source$run <- NULL; expect_null(rater_source_topk(p$cfg, p$root, b0, u))
})

