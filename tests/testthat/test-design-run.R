# Task 13 part D1: running a saved design on dev -- run folders per row, status, failures imputed with the majority row,
# per-stage calibration, per-class routing thresholds, prior_adjust, fastText thread = 1, the previous step stored for RAG
# rows, and a resolved design row through the harness core (the acceptance path). Offline, on the fixture.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); CTX <- suppressWarnings(design_ctx_dev(P$cfg, P$root))

test_that("a saved design runs row by row: folders, status, a failing row imputed with the majority row and listed by type", {
  d <- design_new(P$cfg, P$root, "d1", "majority\nlogreg\nstemming -> tf-idf(max over codes) -> tiebreak\nstemming -> tf-idf(max over codes)")
  expect_true(d$ok); expect_error(design_run(P$cfg, P$root, d, ctx = CTX), "only after it is saved")
  f <- design_save(d, P$cfg, P$root); out <- tempfile("drun")
  r <- design_run(P$cfg, P$root, f, ctx = CTX, out_dir = out)
  st <- jsonlite::read_json(file.path(out, "status.json"), simplifyVector = TRUE)$rows
  expect_identical(st$state, c("done", "done", "failed", "done")); expect_identical(st$type[3], "TIEBREAK")       # the fixture has no neighbour map
  expect_true(file.exists(file.path(out, "row03", "FAILED"))); expect_true(all(file.exists(file.path(out, sprintf("row%02d", c(1, 2, 4)), "predictions.parquet"))))
  tab <- r$table; expect_true(tab[row == 3]$imputed); expect_equal(tab[row == 3]$top1, tab[row == 1]$top1)           # the majority row's figure
  sm <- jsonlite::read_json(file.path(out, "summary.json"), simplifyVector = TRUE); expect_equal(sm$failures_by_type$N, 1L)
  res <- jsonlite::read_json(file.path(out, "row04", "result.json")); expect_false(is.null(res$routing$per_class_thresholds$coverage)); expect_match(res$coverage$method, "per stage")
  expect_identical(r$status[state == "done"]$row, c(1L, 2L, 4L))
})

test_that("per-stage calibration: each stage of a cascade calibrated on its own records; one stage = the usual curve", {
  x <- design_exec_row(design_parse_row("register -> logreg", "production"), CTX); tb <- build_eval_table(x$pred, CTX$truth, CTX$meta, c(1L, 5L))
  sc <- design_stage_coverage(tb, x$owner, CTX$cfg, CTX$docs); expect_true(all(sc$per_stage$sid %in% x$owner$sid)); expect_equal(sum(sc$per_stage$records), nrow(tb))
  expect_true(all(sc$calibrated$p >= 0 & sc$calibrated$p <= 1)); expect_true(sc$coverage95 >= 0 && sc$coverage95 <= 1)
  # synthetic: two stages on different score scales -- one calibration over both collapses, per-stage does not
  n <- 400L; set.seed(3); d <- data.table(doc_id = sprintf("d%03d", 1:n), sid = rep(1:2, each = n / 2))
  d[, score1 := ifelse(sid == 1L, runif(.N, 0.9, 1), runif(.N, 0, 0.2))]; d[, hit1 := runif(.N) < ifelse(sid == 1L, 0.5 + 4.9 * (score1 - 0.9), 0.3 + 3.5 * score1)][, weight := 1]
  docs <- data.table(doc_id = d$doc_id, text = paste("t", 1:n)); own <- d[, .(doc_id, sid)]
  per <- design_stage_coverage(d, own, CTX$cfg, docs)$coverage95; one <- design_stage_coverage(d, own[, .(doc_id, sid = 1L)], CTX$cfg, docs)$coverage95
  expect_gte(per, one)
})

test_that("per-class routing thresholds: below 50 dev records the global threshold; recorded per class; shrinkage optional", {
  set.seed(5); n <- 600L; d <- data.table(doc_id = sprintf("r%03d", 1:n), pred1 = sample(c("A", "B", "C"), n, TRUE, prob = c(0.6, 0.35, 0.05)), weight = 1)
  d[, p := runif(.N)][, hit1 := runif(.N) < ifelse(pred1 == "A", 0.97, 0.2 + 0.8 * p^3)]                       # A: almost always right; B: only at high scores
  docs <- data.table(doc_id = d$doc_id, text = paste("x", 1:n)); tb <- d[, .(doc_id, pred1, hit1, weight, score1 = p)]
  rt <- design_routing(tb, d[, .(doc_id, p)], CTX$cfg, docs, target = 0.9)
  th <- rt$thresholds; expect_identical(th[class == "C"]$source, "global (n < 50)"); expect_equal(th[class == "C"]$threshold, rt$global)
  expect_identical(th[class == "A"]$source, "class"); expect_lt(th[class == "A"]$threshold, th[class == "B"]$threshold)       # the easier class codes more
  expect_true(rt$per_class_thresholds$coverage >= 0); expect_match(rt$evaluated, "cross-fitted")
  sh <- design_routing(tb, d[, .(doc_id, p)], CTX$cfg, docs, target = 0.9, shrink = TRUE)$thresholds
  expect_true(all(sh$source == "shrunk to global")); a <- th[class == "A"]; expect_equal(sh[class == "A"]$threshold, (a$n * a$t_class + 50 * a$t_global) / (a$n + 50))
  expect_equal(.thr_at(c(0.9, 0.8, 0.7), c(TRUE, TRUE, FALSE), rep(1, 3), 0.95), 0.8); expect_identical(.thr_at(0.5, FALSE, 1, 0.9), Inf)
})

test_that("prior_adjust: alpha 0 is the identity; scores move towards the train shares; alpha tuned on dev, cross-fitted; shares reported", {
  r0 <- design_exec_row(design_parse_row("stemming -> tf-idf(max over codes) -> prior_adjust(alpha = 0)"), CTX)
  base <- design_exec_row(design_parse_row("stemming -> tf-idf(max over codes)"), CTX)
  expect_equal(r0$pred[order(doc_id, rank)], base$pred[order(doc_id, rank)], ignore_attr = TRUE)
  t <- design_exec_row(design_parse_row("stemming -> tf-idf(max over codes) -> prior_adjust"), CTX); pa <- t$notes$prior_adjust
  expect_true(pa$alpha %in% DESIGN_PRIOR_GRID); expect_length(pa$alpha_per_fold, 2L); expect_equal(nrow(pa$sweep), length(DESIGN_PRIOR_GRID)); expect_match(pa$tuned, "tuned on dev on top1")
  expect_equal(sum(unlist(pa$shares_before)), 1); expect_equal(sum(unlist(pa$shares_after)), 1); expect_false(is.na(pa$tv_before))
  # a strongly over-predicted class loses share with alpha > 0
  cur <- data.table(doc_id = rep(c("a", "b", "c", "d"), each = 2), code = rep(c("01", "02"), 4), score = rep(c(0.6, 0.4), 4), rank = rep(1:2, 4))
  ctx <- CTX; ctx$core <- data.table(doc_id = 1:10, text = "", label = c(rep("01", 5), rep("02", 5)))
  adj <- design_prior_adjust(cur, ctx, c("a", "b", "c", "d"), alpha = 1)$pred; expect_identical(unique(adj[rank == 1]$code), "02")
  expect_error(design_exec_row(design_parse_row("stemming -> tf-idf(max over codes) -> prior_adjust"), CTX, objective = "coverage95"), "not on coverage95")
  expect_true(any(grepl("corrects the scores of the step before it", design_parse_row("prior_adjust")$errors)))
  d <- design_declare(design_parse_row("logreg -> prior_adjust"), objective = "macro_f1")$steps[block == "prior_adjust"]
  expect_identical(d$tunes_on_dev, "macro_f1"); expect_match(d$fit_on, "dev")
})

test_that("part D rules: design runs fit fastText with thread = 1; a RAG row stores the previous step and a rerun of the folder reads it", {
  d <- design_new(P$cfg, P$root, "d1b", "fastText"); f <- design_save(d, P$cfg, P$root); out <- tempfile("drun2")
  ctx <- suppressWarnings(design_ctx_dev(P$cfg, P$root)); r <- design_run(P$cfg, P$root, f, ctx = ctx, out_dir = out)
  expect_identical(r$status$state, "done")
  expect_equal(jsonlite::read_json(file.path(out, "summary.json"))$fasttext_thread, 1L)
  # the rule inside design_run: the context's fastText thread is 1 whatever the project says
  ctx2 <- CTX; ctx2$cfg$m3 <- list(thread = 8L); out2 <- tempfile("drun3"); dd <- design_save(design_new(P$cfg, P$root, "d1c", "majority"), P$cfg, P$root)
  r2 <- design_run(P$cfg, P$root, dd, ctx = ctx2, out_dir = out2); expect_identical(r2$status$state, "done")
  expect_equal(jsonlite::read_json(file.path(out2, "summary.json"))$fasttext_thread, 1L)
  env <- new.env(); env$n <- 0L
  chat <- function(s, u, sc) { env$n <- env$n + 1L; code <- unlist(sc$properties$code$enum)[1]; tk <- c('{"code":"', code, '","confidence":80,"reason":"r"}')
    list(status = 200L, content = paste(tk, collapse = ""), logprobs = lapply(tk, function(t) list(token = t, logprob = 0, top = list())), metrics = list(model_id = "f", fingerprint = "fp", prompt_tokens = 1, completion_tokens = 1, duration_s = 0)) }
  ctx3 <- CTX; ctx3$chat <- chat; ctx3$llm_cache_dir <- tempfile("c"); ctx3$pcfg <- list(provider = "fake", model = "f", temperature = 0, seed = 1L, max_tokens = 200L, logprobs = TRUE)
  ctx3$llm_guard <- design_llm_guard(design_constraints(list(llm_calls = 100, llm_tokens = 1e6))); ctx3$row_dir <- tempfile("row"); dir.create(ctx3$row_dir); ctx3$cfg$policy$information <- "production"
  row <- design_parse_row("stemming -> tf-idf(max over codes) -> RAG (top 5)", "production")
  a <- design_exec_row(row, ctx3); pf <- file.path(ctx3$row_dir, "previous_step_s04.parquet"); expect_true(file.exists(pf)); expect_false(a$notes$previous_step$reused)
  # a different first step in a rerun of the same folder: the stored previous step is read, so the prompts are the same (cache: 0 new calls)
  n1 <- env$n; ctx3$cfg$m1$max_terms <- 3L
  b <- design_exec_row(row, ctx3); expect_true(b$notes$previous_step$reused); expect_equal(env$n, n1)
})

test_that("the acceptance path: a resolved design row through the harness core gives the same figures as the method itself", {
  owd <- setwd(root); on.exit(setwd(owd))
  a <- run_benchmark(P$cfg, method_id = "M1_stem_maxcode", mode = "full", root = P$root, regression = TRUE)
  r <- design_parse_row("stemming -> tf-idf(max over codes)"); m <- design_resolve_row(r, P$cfg); expect_identical(m, "M1_stem_maxcode")
  b <- run_benchmark(P$cfg, method_id = m, mode = "full", root = P$root, regression = TRUE)
  ea <- jsonlite::read_json(file.path(a$run_dir, "eval_metrics.json")); eb <- jsonlite::read_json(file.path(b$run_dir, "eval_metrics.json")); expect_identical(ea$overall, eb$overall)
  expect_true(all(c("--row", "--full", "--regression") %in% strsplit(paste(readLines(file.path(root, "scripts", "13c_design_run.R")), collapse = " "), "[ \"(),]+")[[1]]))
  g <- readLines(file.path(root, "scripts", "11_regression_gate.R")); expect_true(any(grepl("--runner design", g, fixed = TRUE)) || any(grepl('runner", "harness"', g, fixed = TRUE)))
})

test_that("prior_adjust renormalises per record (one probability scale whatever alpha)", {
  cur <- data.table(doc_id = rep(c("a", "b"), each = 2), code = rep(c("01", "02"), 2), score = c(0.6, 0.3, 0.5, 0.2), rank = rep(1:2, 2))
  ctx <- CTX; ctx$core <- data.table(doc_id = 1:10, text = "", label = c(rep("01", 3), rep("02", 7)))
  for (a in c(0.5, 1.5)) { adj <- design_prior_adjust(cur, ctx, c("a", "b"), alpha = a)$pred; expect_equal(adj[, sum(score), by = doc_id]$V1, c(1, 1)) }
})

test_that("part D1 rule: a run keeps its fastText model only with --keep-model or for a promotion (hash and settings recorded)", {
  # a regular design run: no .bin left in the row folder nor in the session's temp folder; the record is there
  d <- design_save(design_new(P$cfg, P$root, "d1keep", "fastText"), P$cfg, P$root); out <- tempfile("drk")
  unlink(file.path(tempdir(), "ft_model.bin"))
  r <- design_run(P$cfg, P$root, d, ctx = CTX, out_dir = out); expect_identical(r$status$state, "done")
  expect_length(list.files(out, pattern = "\\.bin$", recursive = TRUE), 0L); expect_false(file.exists(file.path(tempdir(), "ft_model.bin")))
  rec <- jsonlite::read_json(file.path(out, "row01", "ft_model_record.json")); expect_false(rec$kept); expect_match(rec$sha256, "^[0-9a-f]{64}$")
  expect_equal(rec$params$thread, 1L)
  # a regular harness run: deleted, recorded; --keep-model (cfg$.keep_model) or a promotion: kept
  a <- run_benchmark(P$cfg, method_id = "M3_fasttext", mode = "full", root = P$root, regression = TRUE)
  expect_false(file.exists(file.path(a$run_dir, "ft_model.bin"))); expect_false(file.exists(file.path(a$run_dir, "ft_model.vec")))
  expect_false(jsonlite::read_json(file.path(a$run_dir, "ft_model_record.json"))$kept)
  cfg <- P$cfg; cfg$.keep_model <- TRUE; b <- run_benchmark(cfg, method_id = "M3_fasttext", mode = "full", root = P$root, regression = TRUE)
  expect_true(file.exists(file.path(b$run_dir, "ft_model.bin"))); expect_true(jsonlite::read_json(file.path(b$run_dir, "ft_model_record.json"))$kept)
  c <- run_benchmark(P$cfg, method_id = "M3_fasttext", mode = "full", root = P$root, promote = "test: a promotion keeps the model")
  expect_true(file.exists(file.path(c$run_dir, "ft_model.bin")))
})
