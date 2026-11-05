# Task 12 part D: the iteration loop. The audit estimator (Hajek ratio, weight = records / pi) equals the harness's
# shared weighted accuracy and a hand-computed value, with the linearised variance; it is unbiased with ~95 % coverage
# over repeated PPS draws; evaluate_on_audit uses audit batches only and never reads the locked test labels; rounds are
# append-only and enforce a fresh, complete audit; the threshold check and the stop rule; the iteration panel.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.r_project <- function() {
  p <- fixture_project(); p$cfg$labels$coders <- list("coder_01", "coder_02", "coder_03"); p$cfg$.root <- p$root; p$cfg$project$name <- "fx"
  r <- run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  p$pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root); p$cfg <- load_config(path = p$pth, root = p$root); p$cfg$.root <- p$root; p$run <- r$run_dir; p
}
.code_all <- function(p, b, correct = TRUE) {                     # every assignment coded: the run's top-1 (correct) or a fixed wrong class
  fr <- audit_frame(p$cfg, p$root, p$run, "test")
  for (k in seq_len(nrow(b$assignments))) { a <- b$assignments[k]; pc <- proj_target(p$cfg, fr$pred1[match(a$unit_id, fr$unit_id)])
    lab <- if (isTRUE(correct)) pc else if (is.function(correct)) correct(a$unit_id, pc) else "99"
    if (is.na(lab)) lab <- "99"                                     # a unit without a prediction: any class is an error
    label_write(p$cfg, p$root, b, a$unit_id, a$coder, "coded", label = lab) }
}

test_that("the estimator: the harness's shared weighted accuracy, a hand-computed Hajek value and its linearised variance", {
  rows <- data.table(unit_id = c("a", "b", "c", "c"), pi = c(0.5, 1, 0.25, 0.25), records = c(2L, 1L, 3L, 1L), true = c("01", "02", "01", "02"),
                     pred1 = c("01", "01", "01", "01"), score1 = c(0.9, 0.5, 0.7, 0.7))
  e <- audit_estimate(rows, c("01", "02"))
  y <- c(a = 2, b = 0, c = 3); x <- c(a = 2, b = 1, c = 4); p <- c(a = 0.5, b = 1, c = 0.25)
  R <- sum(y / p) / sum(x / p); V <- sum((1 - p) * ((y - R * x) / p)^2) / sum(x / p)^2
  expect_equal(e$accuracy, R); expect_equal(e$shared_accuracy, R); expect_equal(e$se, sqrt(V)); expect_equal(e$lo, R - 1.96 * sqrt(V))
  d <- audit_estimate(rows, c("01", "02"), threshold = 0.6); expect_equal(d$accuracy, (2 / 0.5 + 3 / 0.25) / (2 / 0.5 + 4 / 0.25))       # the domain score >= 0.6
  expect_true(is.na(audit_estimate(rows, "99")$accuracy))
})

test_that("unbiased with ~95 % coverage over repeated stratified PPS draws on a synthetic population", {
  set.seed(7); N <- 3000L
  f <- data.table(unit_id = sprintf("u%04d", seq_len(N)), n = pmax(1L, as.integer(round(stats::rlnorm(N, 0, 1.1)))), pred1 = sample(sprintf("%02d", 1:12), N, TRUE, prob = 12:1), score1 = stats::runif(N))
  f[, correct := stats::runif(.N) < plogis(-0.5 + 3 * score1 + 0.3 * log(n))]
  rows_all <- f[, .(unit_id, records = n, true = fifelse(correct, pred1, "zz"), pred1, score1)]; valid <- c(sprintf("%02d", 1:12), "zz")
  ref <- sum(f$n * f$correct) / sum(f$n)
  sims <- rbindlist(lapply(1:150, function(s) { d <- design_audit_stratified(f, 300L, 5L, s, pps = TRUE)$units
    e <- audit_estimate(merge(d[, .(unit_id, pi)], rows_all, by = "unit_id"), valid); data.table(est = e$accuracy, lo = e$lo, hi = e$hi, se = e$se) }))
  expect_lt(abs(mean(sims$est) - ref), 3 * stats::sd(sims$est) / sqrt(nrow(sims)) + 0.002)
  cov <- mean(sims$lo <= ref & ref <= sims$hi); expect_gt(cov, 0.88); expect_lt(cov, 0.995)
  expect_gt(mean(sims$se) / stats::sd(sims$est), 0.8); expect_lt(mean(sims$se) / stats::sd(sims$est), 1.25)
})

test_that("task 13 part 0: the Rao-Wu bootstrap within strata -- weights, certainty units, merged strata, reproducible", {
  # hand check: two strata of 2 units, one certainty unit; every replicate is a ratio of the rescaled weights
  u <- data.table(unit_id = c("a", "b", "c", "d", "e"), y = c(1, 0, 2, 3, 1), x = c(1, 1, 2, 4, 1), pi = c(0.5, 0.5, 0.25, 0.25, 1), stratum = c("01", "01", "02", "02", "03"))
  b <- audit_bootstrap_ci(u, B = 200L, seed = 3L)
  expect_equal(b$strata, 2L); expect_equal(b$merged, 0L); expect_length(b$replicates, 200L)
  expect_identical(audit_bootstrap_ci(u, B = 200L, seed = 3L)$replicates, b$replicates)              # reproducible from its seed
  # m_h = 1 of n_h = 2: one unit doubled, the other 0 -> replicate value from the enumerated set of 4 combinations
  d <- 1 / u$pi; vals <- c(); for (i in c(1, 2)) for (j in c(3, 4)) { w <- c(0, 0, 0, 0, d[5]); w[i] <- 2 * d[i]; w[j] <- 2 * d[j]; vals <- c(vals, sum(w * u$y) / sum(w * u$x)) }
  expect_true(all(round(b$replicates, 12) %in% round(vals, 12)))
  expect_lte(b$lo, b$hi)
  # a stratum with a single non-certainty unit is merged with the adjacent stratum in the sorted order
  u2 <- rbind(u, data.table(unit_id = "f", y = 1, x = 1, pi = 0.2, stratum = "04"))
  b2 <- audit_bootstrap_ci(u2, B = 50L, seed = 1L); expect_equal(b2$merged, 1L); expect_equal(b2$strata, 2L)
  expect_true(is.na(audit_bootstrap_ci(u[c(1, 5)], B = 10L)$lo))                                     # nothing to resample: NA, not a number
  # audit_estimate: the default interval is unchanged (analytic); "both" returns both, "bootstrap" chooses it
  rows <- data.table(unit_id = c("a", "b", "c", "d"), pi = c(0.5, 0.5, 0.25, 0.25), records = c(2L, 1L, 3L, 1L), true = "01", pred1 = c("01", "02", "01", "01"),
                     score1 = 0.9, stratum = c("s1", "s1", "s2", "s2"))
  a <- audit_estimate(rows, c("01", "02")); expect_identical(a$interval, "analytic"); expect_null(a$bootstrap)
  x <- audit_estimate(rows, c("01", "02"), interval = "both", B = 100L); expect_equal(x$lo, a$lo); expect_false(is.null(x$bootstrap$lo))
  y <- audit_estimate(rows, c("01", "02"), interval = "bootstrap", B = 100L); expect_equal(y$lo, x$bootstrap$lo); expect_equal(y$accuracy, a$accuracy)
})

test_that("task 13 part 0: the bootstrap covers ~95 % over repeated stratified PPS draws (same draws as the analytic interval)", {
  set.seed(7); N <- 3000L
  f <- data.table(unit_id = sprintf("u%04d", seq_len(N)), n = pmax(1L, as.integer(round(stats::rlnorm(N, 0, 1.1)))), pred1 = sample(sprintf("%02d", 1:12), N, TRUE, prob = 12:1), score1 = stats::runif(N))
  f[, correct := stats::runif(.N) < plogis(-0.5 + 3 * score1 + 0.3 * log(n))]
  rows_all <- f[, .(unit_id, records = n, true = fifelse(correct, pred1, "zz"), pred1, score1)]; valid <- c(sprintf("%02d", 1:12), "zz")
  ref <- sum(f$n * f$correct) / sum(f$n)
  sims <- rbindlist(lapply(1:100, function(s) { d <- design_audit_stratified(f, 300L, 5L, s, pps = TRUE)$units
    e <- audit_estimate(merge(d[, .(unit_id, pi, stratum)], rows_all, by = "unit_id"), valid, interval = "both", B = 200L, boot_seed = s)
    data.table(lo = e$bootstrap$lo, hi = e$bootstrap$hi, se = e$bootstrap$se, est = e$accuracy) }))
  cov <- mean(sims$lo <= ref & ref <= sims$hi); expect_gt(cov, 0.86); expect_lt(cov, 1)
  expect_gt(mean(sims$se) / stats::sd(sims$est), 0.8); expect_lt(mean(sims$se) / stats::sd(sims$est), 1.35)
})

test_that("evaluate_on_audit: audit batches only, human final labels, the locked test labels are never read", {
  p <- .r_project(); cfg <- p$cfg
  b <- batch_from_spec(cfg, p$root, list(purpose = "audit", design = "stratified", source = p$run, size = 12L, min_per_class = 1L, coders = c("coder_01", "coder_02"), overlap = 0.5, by = "t", seed = 2L))
  .code_all(p, b, correct = function(u, pc) if (match(u, unique(b$assignments$unit_id)) %% 3L == 0L) "99" else pc)
  e <- evaluate_on_audit(cfg, p$root, p$run, b$manifest$id)
  fr <- audit_frame(cfg, p$root, p$run, "test"); u <- merge(b$units[, .(unit_id, pi, n)], fr[, .(unit_id, pred1)], by = "unit_id")
  ok <- !(match(u$unit_id, unique(b$assignments$unit_id)) %% 3L == 0L) & !is.na(u$pred1)
  expect_equal(e$accuracy, sum(u$n[ok] / u$pi[ok]) / sum(u$n / u$pi)); expect_equal(e$disputed, 0L)
  expect_false(file.exists(file.path(p$root, "runs", "lockbox_access.jsonl")) && any(grepl("audit", readLines(file.path(p$root, "runs", "lockbox_access.jsonl")))))
  bt <- batch_from_spec(cfg, p$root, list(purpose = "coding", source = p$run, threshold = 0.99, size = 3L, coders = "coder_01", by = "t"))
  expect_error(evaluate_on_audit(cfg, p$root, p$run, bt$manifest$id), "never enter a quality figure")
})

test_that("rounds: append-only, a fresh complete audit, the threshold check, locked audits, no test labels", {
  p <- .r_project(); cfg <- p$cfg
  mk <- function(seed) batch_from_spec(cfg, p$root, list(purpose = "audit", design = "stratified", source = p$run, size = 8L, min_per_class = 1L, coders = "coder_01", by = "t", seed = seed))
  b1 <- mk(1L); expect_error(round_add(cfg, p$root, p$run, b1$manifest$id), "not complete")
  .code_all(p, b1); r1 <- round_add(cfg, p$root, p$run, b1$manifest$id, by = "reviewer")
  expect_equal(r1$round, 1L); expect_false(r1$test_labels_read); expect_equal(r1$quality$accuracy, evaluate_on_audit(cfg, p$root, p$run, b1$manifest$id)$accuracy)   # unpredicted units (abstentions) are errors
  fr0 <- audit_frame(cfg, p$root, p$run, "test"); u1 <- merge(b1$units[, .(unit_id, pi, n)], fr0[, .(unit_id, pred1)], by = "unit_id")
  expect_equal(r1$quality$accuracy, sum((u1$n / u1$pi)[!is.na(u1$pred1)]) / sum(u1$n / u1$pi)); expect_identical(batch_status(cfg, p$root, b1$manifest$id), "locked")
  expect_error(round_add(cfg, p$root, p$run, b1$manifest$id), "FRESH")
  b2 <- mk(2L); expect_length(intersect(b2$units$unit_id, b1$units$unit_id), 0L); .code_all(p, b2)
  before <- jsonlite::read_json(rounds_path(cfg, p$root))[[1]]
  r2 <- round_add(cfg, p$root, p$run, b2$manifest$id); expect_equal(r2$round, 2L)
  expect_identical(jsonlite::read_json(rounds_path(cfg, p$root))[[1]], before)                       # round 1 unchanged
  expect_true(r2$previous_check$state %in% c("confirmed", "consistent", "rejected"))
  # an audit that reuses a unit of an earlier round is refused
  fr <- audit_frame(cfg, p$root, p$run, "test"); sel <- fr[unit_id %in% c(b1$units$unit_id[1], setdiff(fr$unit_id, c(b1$units$unit_id, b2$units$unit_id))[1:2])][, pi := 0.5]
  b3 <- batch_create(cfg, p$root, "audit", list(kind = "hand", planned = 3L), sel[, .(unit_id, n, pi, stratum = NA_character_, pred1, score1)], coders = "coder_01"); .code_all(p, b3)
  expect_error(round_add(cfg, p$root, p$run, b3$manifest$id), "shares units")
  expect_false(file.exists(file.path(p$root, "runs", "lockbox_access.jsonl")) && any(grepl("audit", readLines(file.path(p$root, "runs", "lockbox_access.jsonl")))))
  t <- rounds_table(cfg, p$root); expect_equal(nrow(t), 2L); expect_true(all(diff(t$labels_spent) > 0))
})

test_that("the stop rule: budget, target, no gain, continue", {
  p <- .r_project(); cfg <- p$cfg; pth <- rounds_path(cfg, p$root); dir.create(dirname(pth), recursive = TRUE, showWarnings = FALSE)
  w <- function(r) jsonlite::write_json(r, pth, auto_unbox = TRUE, digits = NA, null = "null", na = "null")
  rr <- function(k, acc, lo, hi, cov, chk = NULL) list(round = k, at = "t", run = list(id = "r", method = "m"), audit = list(id = paste0("a", k)), threshold_used = 0.8,
                                                      quality = list(accuracy = acc, lo = lo, hi = hi), coverage = cov, threshold_chosen = 0.8, previous_check = if (!is.null(chk)) list(state = chk), labels_spent = 100 * k)
  expect_identical(rounds_status(cfg, p$root)$state, "continue")
  w(list(rr(1, 0.90, 0.87, 0.93, 0.4))); expect_identical(rounds_status(cfg, p$root)$state, "continue")
  w(list(rr(1, 0.90, 0.87, 0.93, 0.4), rr(2, 0.91, 0.88, 0.94, 0.4, "consistent"))); expect_identical(rounds_status(cfg, p$root)$state, "stop: no gain")
  w(list(rr(1, 0.90, 0.87, 0.93, 0.4), rr(2, 0.97, 0.955, 0.985, 0.45, "consistent"))); expect_identical(rounds_status(cfg, p$root)$state, "stop: target")
  w(list(rr(1, 0.90, 0.87, 0.93, 0.4), rr(2, 0.97, 0.955, 0.985, 0.45, "rejected"))); expect_false(identical(rounds_status(cfg, p$root)$state, "stop: target"))
  cfg$labels$rounds <- list(budget = 0L); expect_identical(rounds_status(cfg, p$root)$state, "stop: budget")
})

test_that("the iteration panel: the latest round in two lines, the round table, Close a round", {
  p <- .r_project(); cfg <- p$cfg
  b <- batch_from_spec(cfg, p$root, list(purpose = "audit", design = "stratified", source = p$run, size = 8L, min_per_class = 1L, coders = "coder_01", by = "t", seed = 4L)); .code_all(p, b)
  ac <- shiny::reactiveVal(cfg)
  shiny::testServer(batches_server, args = list(root = p$root, active_cfg = ac, lang = function() "en", user = function() "reviewer"), {
    session$flushReact(); h <- paste(output$iteration$html, collapse = ""); expect_match(h, "No round closed yet"); expect_match(h, "Close a round")
    session$setInputs(it_audit = b$manifest$id, it_run = p$run, it_add = 1)
    h <- paste(output$iteration$html, collapse = ""); expect_match(h, "Round 1"); expect_match(h, "accuracy in the auto-coded part [0-9.]+% \\["); expect_match(h, "Labels spent: ")
  })
  expect_equal(nrow(rounds_table(cfg, p$root)), 1L)
})

test_that("the lockbox log carries the reason of an audit validation and counts it", {
  tmp <- tempfile("lb"); dir.create(file.path(tmp, "runs"), recursive = TRUE)
  log_test_access(list(id = "r1", root = tmp), "M3_fasttext", "audit-validation", reason = "acceptance test task 12")
  j <- jsonlite::fromJSON(readLines(file.path(tmp, "runs", "lockbox_access.jsonl"))); expect_identical(j$scope, "audit-validation"); expect_identical(j$reason, "acceptance test task 12")
  expect_equal(rv_lockbox(tmp)$`test evaluations`, 1L)
})
