# Task 12 part A: batches and sampling designs. The purpose fixes the mode and the use; audit batches store an inclusion
# probability for every unit (weight = n / pi, Hajek); train batches never carry weights; batches are never overwritten;
# assignment with overlap and gold items; size advice; out-of-fold scores by unit for train batches.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.frame <- function(N = 400L, seed = 3L) { set.seed(seed)
  data.table(unit_id = sprintf("u%04d", seq_len(N)), n = sample(1:5, N, TRUE), pred1 = sample(c("A", "B", "C", "D"), N, TRUE, prob = c(.6, .25, .1, .05)),
             score1 = stats::runif(N), pred2 = "Z", score2 = 0)[, score2 := score1 * stats::runif(.N)][] }
.lab_project <- function() { p <- fixture_project(); p$cfg$labels$coders <- list("coder_01", "coder_02", "coder_03"); p$cfg$.root <- p$root; p$cfg$project$name <- "fx"; p }

test_that("stratified audit, SRS within strata: pi = n_h / N_h exactly, a minimum per class, the planned size", {
  f <- .frame(); s <- design_audit_stratified(f, 60L, min_per_class = 5L, seed = 1L, pps = FALSE)
  expect_equal(nrow(s$units), 60L); expect_true(all(s$strata$alloc >= pmin(5L, s$strata$N)))
  chk <- merge(s$units[, .N, by = stratum], s$strata, by = "stratum"); expect_equal(chk$N.x, chk$alloc)
  expect_equal(s$units$pi, s$strata$alloc[match(s$units$stratum, s$strata$stratum)] / s$strata$N[match(s$units$stratum, s$strata$stratum)])
  expect_equal(sum(planned_pi(f, 60L, "stratified", 5L, pps = FALSE)), 60)
})

test_that("stratified audit, proportional to size (default): pi per stratum sums to its allocation, pi grows with the unit's records, Hajek unbiased", {
  f <- .frame(); f[1:3, n := c(400L, 150L, 90L)]                    # a few very large units, as in the register
  pp <- planned_pi(f, 60L, "stratified", 5L); st <- .stratified_alloc(f, 60L, 5L)
  expect_equal(sum(pp), 60, tolerance = 1e-8); expect_equal(as.numeric(tapply(pp, f$pred1, sum)[st$stratum]), as.numeric(st$alloc), tolerance = 1e-8)
  expect_true(all(pp[1:3] == 1)); a <- f[pred1 == "A"]; pa <- pp[f$pred1 == "A"]; expect_true(all(diff(pa[order(a$n)]) >= -1e-12))
  s <- design_audit_stratified(f, 60L, 5L, seed = 1L); expect_true(all(f$unit_id[1:3] %in% s$units$unit_id)); expect_equal(s$design$expected, 60, tolerance = 1e-8)
  y <- setNames(as.numeric(f$score1 > 0.5), f$unit_id); truth <- sum(f$n * y) / sum(f$n)
  est <- vapply(1:300, function(k) { u <- design_audit_stratified(f, 60L, 5L, seed = k)$units; sum(u$n / u$pi * y[u$unit_id]) / sum(u$n / u$pi) }, 0)
  expect_lt(abs(mean(est) - truth), 0.02)
  srs <- size_advice(planned_pi(f, 60L, "stratified", 5L, pps = FALSE), f$n, f$pred1); pps <- size_advice(pp, f$n, f$pred1)
  expect_lt(pps$design_effect, srs$design_effect)                    # size-proportional: smaller design effect with unequal unit sizes
})

test_that("threshold-weighted audit on the auto-coded part: pi proportional to records x g, highest just above t; routed units never in the frame", {
  f <- .frame(); t <- 0.3
  s <- design_audit_threshold(f, 40L, threshold = t, g_min = 0.05, seed = 2L)
  expect_true(all(s$units$score1 >= t)); expect_equal(s$design$population_units, sum(f$score1 >= t)); expect_equal(s$design$expected, 40, tolerance = 1e-6)
  pa <- s$units; expect_true(cor(pa$pi, pa$n * pmax(0.05, 1 - 0.95 * (pa$score1 - t) / (1 - t))) > 0.95)
  pp <- planned_pi(audit_population(f, t), 40L, "threshold", threshold = t); expect_equal(sum(pp), 40, tolerance = 1e-6)
  g <- audit_population(f, t)[n == 1L]; pg <- planned_pi(audit_population(f, t), 40L, "threshold", threshold = t)[audit_population(f, t)$n == 1L]
  expect_true(all(diff(pg[order(g$score1)]) <= 1e-12))                         # equal size: the probability falls with the score
  expect_error(.threshold_pi(f$score1, 40L, t, 0.05, f$n), "auto-coded part only")
})

test_that("purpose coding: the routed units (score < t), no probability sample, never weights, mode free", {
  p <- .lab_project(); cfg <- p$cfg; f <- .frame(); s <- design_coding(f, 0.3, n = 25L)
  expect_true(all(s$units$score1 < 0.3)); expect_equal(nrow(s$units), 25L); expect_true(all(is.na(s$units$pi)))
  expect_true(all(diff(s$units$n) <= 0))                                        # largest units first
  b <- batch_create(cfg, p$root, "coding", s$design, s$units, mode = "decide-first")
  expect_identical(b$manifest$mode, "decide-first"); expect_false("weight" %in% names(b$units)); expect_setequal(b$manifest$uses, c("reference-set", "training"))
  expect_equal(nrow(design_coding(f, 0.3)$units), sum(f$score1 < 0.3))
})

test_that("train designs: targeted, combinable by shares, no weights; uncertainty takes the smallest margin; exclusions respected", {
  f <- .frame(); f2 <- copy(f)[, pred1 := ifelse(seq_len(.N) %% 7 == 0, "B", pred1)]
  s <- design_train(f, 40L, list(list(kind = "uncertainty", share = .5), list(kind = "disagreement", share = .25), list(kind = "rare", share = .25)), frame2 = f2,
                    exclude = f$unit_id[1:10], seed = 1L)
  expect_equal(nrow(s$units), 40L); expect_true(all(is.na(s$units$pi))); expect_false(any(f$unit_id[1:10] %in% s$units$unit_id))
  unc <- s$units[reason == "uncertainty"]$unit_id; mg <- f[!unit_id %in% f$unit_id[1:10]][order(score1 - score2)]$unit_id[1:20]
  expect_setequal(unc, mg); expect_true(all(f[unit_id %in% s$units[reason == "disagreement"]$unit_id]$pred1 != f2[unit_id %in% s$units[reason == "disagreement"]$unit_id]$pred1))
  expect_error(design_train(f, 10L, list(list(kind = "disagreement"))), "second score source")
})

test_that("size advice: simple random sampling gives n_eff = n and the textbook half-width; a weighted design has a design effect > 1", {
  a <- size_advice(rep(100 / 1000, 1000), rep(1, 1000)); expect_equal(a$effective_n, 100); expect_equal(a$half_width, 1.96 * sqrt(0.25 / 100))
  f <- .frame(); b <- size_advice(planned_pi(f, 60L, "stratified", 5L, pps = FALSE), f$n, f$pred1, min_expected = 5)
  expect_gt(b$design_effect, 1); expect_true(all(c("cls", "expected", "half_width") %in% names(b$per_class))); expect_gt(b$worst_class_half_width, b$half_width)
  expect_true(all(is.na(b$per_class[expected < 5]$half_width))); expect_equal(b$classes_below_min, sum(b$per_class$expected < 5))
})

test_that("batches: the purpose fixes mode and weights; stored, never overwritten; status by events; assignment with overlap and gold", {
  p <- .lab_project(); cfg <- p$cfg; f <- .frame(); s <- design_audit_stratified(f, 40L, 3L, pps = FALSE)
  expect_error(batch_create(cfg, p$root, "audit", s$design, s$units, mode = "suggestions-first"), "coded blind")
  expect_error(batch_create(cfg, p$root, "audit", list(kind = "x"), s$units[, pi := NA]), "inclusion probability")
  s <- design_audit_stratified(f, 40L, 3L, pps = FALSE)
  b <- batch_create(cfg, p$root, "audit", s$design, s$units, overlap = 0.2, by = "coder_01")
  expect_identical(b$manifest$mode, "blind"); expect_true(all(b$units$weight == b$units$n / b$units$pi)); expect_identical(b$status, "open")
  a <- b$assignments; dbl <- a[is_overlap == TRUE, .(k = uniqueN(coder)), by = unit_id]
  expect_equal(nrow(dbl), round(0.2 * 40)); expect_true(all(dbl$k == 2L)); expect_setequal(unique(a$coder), c("coder_01", "coder_02", "coder_03"))
  expect_error(batch_create(cfg, p$root, "audit", s$design, s$units, gold_share = 0.05), "gold pool is empty")
  tr <- design_train(f, 20L, list(list(kind = "random")))
  bt <- batch_create(cfg, p$root, "train", tr$design, tr$units)
  expect_identical(bt$manifest$mode, "suggestions-first"); expect_false("weight" %in% names(bt$units)); expect_match(bt$manifest$inclusion, "never evaluated")
  expect_error(gold_from_audit(cfg, p$root, bt$manifest$id), "not an audit batch")
  expect_error(gold_from_audit(cfg, p$root, b$manifest$id), "FINISHED audit")
  batch_set_status(cfg, p$root, b$manifest$id, "done", "coder_01"); expect_identical(batch_read(cfg, p$root, b$manifest$id)$status, "done")
  g <- gold_from_audit(cfg, p$root, b$manifest$id); bg <- batch_create(cfg, p$root, "gold", g$design, g$units, by = "coder_01")
  expect_true(all(!is.na(bg$units$pi))); expect_identical(bg$manifest$mode, "blind")
  s3 <- design_audit_stratified(f[!unit_id %in% labelled_units(cfg, p$root)], 30L, 3L)
  b3 <- batch_create(cfg, p$root, "audit", s3$design, s3$units, gold_share = 0.1)
  expect_true(any(b3$assignments$is_gold)); expect_true(all(b3$assignments[is_gold == TRUE]$unit_id %in% gold_pool_units(cfg, p$root)))
  expect_false(any(b3$units$unit_id %in% b$units$unit_id))
  # never overwritten
  fp <- file.path(batches_dir(cfg, p$root), b$manifest$id, "units.parquet"); x <- arrow::read_parquet(fp); x$pi[1] <- 0.5; arrow::write_parquet(x, fp)
  expect_error(batch_read(cfg, p$root, b$manifest$id), "differs from its manifest")
  expect_equal(nrow(batches_list(cfg, p$root)), 4L)
  expect_error(assign_coders("u1", "coder_01", overlap = 0.5), "two coders")
})

test_that("synthetic-review: all texts of one synthetic layer version, blind, one batch per version", {
  p <- .lab_project(); cfg <- p$cfg
  ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  x <- .layer("synthetic", "synthetic", "nb", data.table(code = c("62", "62", "68"), div = c("62", "62", "68"), text = c("a", "b", "c")), list(type = "test"))
  x$review <- list(status = "pending", usable = FALSE); layers_write_project(cfg, p$root, ct = ct, extra = list(synthetic = x))
  s <- synthetic_review_selection(cfg, p$root); expect_equal(nrow(s$units), 3L); expect_true(all(c("class", "text") %in% names(s$units)))
  b <- batch_create(cfg, p$root, "synthetic-review", s$design, s$units, source = s$source); expect_identical(b$manifest$mode, "blind")
  expect_error(synthetic_review_selection(cfg, p$root), "already has a review batch")
})

test_that("cross-fitted scores: folds by unit (identical texts never straddle folds), every train-core record scored out of fold, test never read", {
  p <- .lab_project(); cfg <- p$cfg
  r <- crossfit_run(cfg, p$root, "M0b_tfidf_logreg", folds = 2L, seed = 1L)
  expect_true(r$manifest$out_of_fold); expect_false(r$manifest$test_read); expect_false(file.exists(file.path(p$root, "runs", "lockbox_access.jsonl")))
  sc <- r$scores; tc <- layer_train_core(cfg, p$root); expect_setequal(unique(sc$doc_id), tc$docs$doc_id)
  rec <- proj_read_records(cfg, file.path(p$root, "train.parquet")); mem <- as.data.table(units_build(cfg, rec)$members)
  fu <- merge(unique(sc[, .(orgnr = doc_id, fold)]), mem, by = "orgnr")[, .(k = uniqueN(fold)), by = unit_id]
  expect_true(all(fu$k == 1L))
  fr <- audit_frame(cfg, p$root, r$dir, "train"); expect_true(all(c("unit_id", "n", "pred1", "score1", "score2") %in% names(fr)))
  expect_equal(nrow(crossfit_runs(p$root)), 1L)
})

test_that("the audit frame of a run on the test split: units with the records the run predicted, no labels read", {
  p <- .lab_project(); cfg <- p$cfg
  r <- run_benchmark(cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  fr <- audit_frame(cfg, p$root, r$run_dir, "test"); pr <- arrow::read_parquet(file.path(r$run_dir, "predictions_full.parquet"))
  expect_equal(sum(fr$n), length(unique(pr$doc_id))); expect_false(any(c("code", "label", "div2") %in% names(fr)))
})

test_that("the Batches tab: the table, New batch with the four purpose cards, audit design with size advice, Create", {
  p <- .lab_project(); cfg <- p$cfg
  r <- run_benchmark(cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  pth <- intake_save_config(c(cfg, list()), "fx", root = p$root); ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(batches_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "coder_01"), {
    session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "No batches yet"); expect_match(h, "New batch")
    session$setInputs(new = 1); session$flushReact(); f <- paste(output$form$html, collapse = "")
    for (k in c("Measure quality \\(audit\\)", "Improve the model \\(train\\)", "Build a gold set", "Check synthetic texts")) expect_match(f, k)
    session$setInputs(purpose = list(p = "audit", n = 1)); session$flushReact(); f <- paste(output$form$html, collapse = "")
    expect_match(f, "stratified by predicted class"); expect_match(f, "coded blind")
    session$setInputs(design = "stratified", source = r$run_dir, size = 40, min_per_class = 2, threshold = NA, pps = TRUE, coders = c("coder_01", "coder_02"), overlap = "0.2", gold_share = "0")
    session$flushReact(); adv <- paste(output$advice$html, collapse = ""); expect_match(adv, "Size advice"); expect_match(adv, "without the minimum per class")
    expect_match(paste(output$form$html, collapse = ""), "Code routed records")
    session$setInputs(create = 1); session$flushReact()
    expect_match(paste(output$page$html, collapse = ""), "measure quality")
  })
  b <- batches_list(load_config(path = pth, root = p$root), p$root); expect_equal(nrow(b), 1L); expect_identical(b$purpose, "audit"); expect_identical(b$mode, "blind")
})
