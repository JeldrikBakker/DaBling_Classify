# Task 13 part D2: the automatic search on dev -- the space (built blocks, SEEN layers, the LLM budget), the rung schedule,
# successive halving with its log and convergence curve, the winner as a normal saved row, the preregistered space, the
# time budget, BBC-CV. Offline, on the fixture.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); CTX <- suppressWarnings(design_ctx_dev(P$cfg, P$root))

test_that("the search space: built blocks and SEEN layers only; RAG only with an LLM budget (production); register only under production", {
  sp <- design_search_space(CTX$cfg, "research", 0); expect_gt(length(sp), 8L)
  expect_true(all(vapply(sp, function(t) isTRUE(design_parse_row(t, "research")$ok), TRUE)))
  expect_false(any(grepl("RAG|register|ensemble_select|tiebreak|rerank\\(llm\\)", sp)))
  expect_true(all(c("ensemble_select", "tiebreak") %in% names(attr(sp, "excluded"))))
  expect_false(any(grepl("RAG", design_search_space(CTX$cfg, "production", 0)))); expect_true(any(grepl("^register", design_search_space(CTX$cfg, "production", 0))))
  expect_true(any(grepl("RAG", design_search_space(CTX$cfg, "production", 50))))
  # a layer that is not seen is never searched
  if (!is.null(CTX$cfg$.layers$data_terms)) { cfg <- CTX$cfg; cfg$.layers$data_terms$seen <- FALSE
    s2 <- design_search_space(cfg, "research", 0); expect_false(any(grepl("data_terms", s2))) }
  cfg <- CTX$cfg; cfg$.layers[[paste0("titles.", proj_default_variant_key(cfg))]]$seen <- FALSE
  expect_false(any(grepl("tf-idf|BM25", design_search_space(cfg, "research", 0))))           # every class-text row needs the titles
})

test_that("the rung schedule: r_min * eta^k, the last rung the whole core", {
  expect_identical(search_rungs(5000, 3, 40000), c(5000L, 15000L, 40000L)); expect_identical(search_rungs(100, 3, 100), 100L)
  expect_identical(search_rungs(10, 2, 45), c(10L, 20L, 40L, 45L))
})

test_that("successive halving: log per candidate and rung, ceil(n / eta) promoted, fidelity rising, curve, winner as a saved row, space saved first", {
  rows <- c("majority", "tf-idf", "tf-idf(max over codes)", "stemming -> tf-idf(max over codes)", "logreg", "kNN")
  out <- tempfile("srch"); s <- design_search(P$cfg, P$root, "fxsearch", rows = rows, r_min = 60L, eta = 3L, ctx = CTX, out_dir = out, constraints = list(time_budget_min = 30))
  lg <- s$log; expect_true(all(c("candidate", "text", "rung", "fidelity", "dev_n", "objective", "top1", "macro_f1", "seconds", "promoted") %in% names(lg)))
  n1 <- lg[rung == 1, .N]; expect_equal(n1, 6L); expect_equal(lg[rung == 2, .N], ceiling(6 / 3)); expect_equal(lg[rung == 1 & promoted == TRUE, .N], 2L)
  expect_true(all(diff(unique(lg$fidelity)) > 0)); expect_equal(unique(lg$dev_n), nrow(CTX$docs))
  expect_true(all(lg[rung == 2]$candidate %in% lg[rung == 1][order(-objective)][1:2]$candidate))
  expect_true(file.exists(file.path(out, "log.parquet"))); expect_true(file.exists(file.path(out, "curve.parquet"))); cv <- s$curve; expect_true(nrow(cv) == nrow(lg))
  expect_identical(s$winner$text, lg[rung == max(rung)][order(-objective, candidate)]$text[1])
  wd <- design_load(s$summary$winner$design); expect_identical(wd$rows[[1]]$text, s$winner$text); expect_true(wd$ok)
  sd <- design_load(s$summary$search_design); expect_equal(length(sd$rows), 6L)                         # the space, saved before the search ran
  expect_match(s$summary$winner$warning, "chosen from 6 candidates"); expect_identical(s$summary$parameters$eta, 3L)
  expect_true(is.na(s$summary$stopped))
})

test_that("the time budget stops the search before the next evaluation; failures are logged, never dropped", {
  out <- tempfile("srch2"); s <- design_search(P$cfg, P$root, "fxsearch2", rows = c("majority", "tf-idf", "logreg", "kNN"), r_min = 60L, eta = 2L, ctx = CTX, out_dir = out,
                                               constraints = list(time_budget_min = 1e-6))
  expect_match(s$summary$stopped, "time budget"); expect_lte(s$summary$evaluations, 1L)
  if (s$summary$evaluations == 0L) expect_null(s$winner) else expect_equal(nrow(s$winner), 1L)                  # no evaluation: no winner, said so
  s0 <- design_search(P$cfg, P$root, "fxsearch0", rows = c("majority", "tf-idf"), r_min = 60L, ctx = CTX, out_dir = tempfile("srch0"), constraints = list(time_budget_min = 0))
  expect_equal(s0$summary$evaluations, 0L); expect_null(s0$winner); expect_match(s0$summary$stopped, "time budget")
  out3 <- tempfile("srch3"); s3 <- design_search(P$cfg, P$root, "fxsearch3", rows = c("majority", "stemming -> tf-idf(max over codes) -> tiebreak"), r_min = 60L, eta = 2L, ctx = CTX, out_dir = out3)
  expect_true(any(!is.na(s3$log$error))); expect_match(s3$log[!is.na(error)]$error[1], "TIEBREAK"); expect_identical(s3$winner$text, "majority")
})

test_that("BBC-CV: below the naive best among equal candidates; close to the best one when one is clearly better", {
  set.seed(9); n <- 300L; ids <- sprintf("d%03d", 1:n); truth <- data.table(doc_id = ids, true_code = sample(c("01", "02"), n, TRUE))
  mk <- function(acc) { right <- runif(n) < acc; data.table(doc_id = ids, code = ifelse(right, truth$true_code, ifelse(truth$true_code == "01", "02", "01")), score = 1, rank = 1L) }
  eq <- stats::setNames(lapply(1:15, function(i) mk(0.7)), sprintf("c%02d", 1:15))
  b <- bbc_estimate(eq, truth, c("01", "02"), "top1", B = 300L); expect_lt(b$estimate, b$naive_best); expect_equal(b$candidates, 15L)
  one <- c(list(best = mk(0.9)), stats::setNames(lapply(1:5, function(i) mk(0.6)), sprintf("w%d", 1:5)))
  b2 <- bbc_estimate(one, truth, c("01", "02"), "top1", B = 300L); expect_lt(abs(b2$estimate - b2$naive[1]), 0.03)
  expect_identical(bbc_estimate(eq, truth, c("01", "02"), "top1", B = 50L, seed = 2)$estimate, bbc_estimate(eq, truth, c("01", "02"), "top1", B = 50L, seed = 2)$estimate)
  out <- tempfile("srch4"); s <- design_search(P$cfg, P$root, "fxsearch4", rows = c("majority", "tf-idf", "logreg"), r_min = 60L, eta = 3L, ctx = CTX, out_dir = out, bbc = TRUE, B = 100L)
  expect_false(is.null(s$bbc)); expect_match(s$bbc$method, "BBC-CV"); expect_true(s$bbc$candidates >= 2L)
})

test_that("D2b: at least min_candidates_top per rung (a single candidate is named a learning curve); a projected overrun is skipped and logged", {
  rows <- c("majority", "tf-idf", "tf-idf(max over codes)", "stemming -> tf-idf(max over codes)", "logreg", "kNN")
  s <- design_search(P$cfg, P$root, "fxs_min", rows = rows, r_min = 60L, eta = 3L, ctx = CTX, out_dir = tempfile("smin"))
  lg <- s$log; expect_equal(s$summary$parameters$min_candidates_top, 2L)
  expect_equal(lg[rung == max(rung), .N], 2L); expect_true(all(grepl("^selection among", lg$selection)))
  s1 <- design_search(P$cfg, P$root, "fxs_min1", rows = rows, r_min = 60L, eta = 3L, ctx = CTX, out_dir = tempfile("smin1"), min_candidates_top = 1L)
  expect_equal(s1$log[rung == max(rung), .N], 1L); expect_match(s1$log[rung == max(rung)]$selection[1], "learning curve \\(1 candidate\\): no selection")
  expect_match(s$summary$winner$note, "not searched: ensemble_select, tiebreak"); expect_true("ensemble_select" %in% names(s$summary$winner$excluded))
  # eta 1000: the second rung is the whole core and every projection (1000 x the first rung's seconds) exceeds a 12-second budget
  sk <- design_search(P$cfg, P$root, "fxs_skip", rows = c("logreg", "kNN", "tf-idf"), r_min = 6L, eta = 1000L, ctx = CTX, out_dir = tempfile("sskip"), constraints = list(time_budget_min = 0.2))
  r2 <- sk$log[rung == 2]; expect_gt(nrow(r2), 0L); expect_true(all(grepl("^skipped: projected over budget", r2$error))); expect_true(all(is.na(r2$objective)))
  expect_identical(sk$winner$rung, 1L)                                                           # the winner from the last evaluated rung
})
