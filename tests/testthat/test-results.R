# Task 14 part A: screen 5 -- the table as designed, promotion to the locked test set, drill-down, paired comparison,
# experiment log. Promotion acceptance: a registered row and a composed row are promoted through the harness (scope
# "promotion" with the reason, counted); an earlier promotion of the same row is shown and not counted again; LLM rows
# and promotions without a reason are refused before anything is read; no test figure exists without a promotion; a
# composed row's dev-fitted parts are applied to test unchanged (nothing is fitted on test).
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project()
ROWS <- "majority\nlogreg\nlogreg + fastText -> stack\nlogreg + fastText -> ensemble_select\nfastText -> prior_adjust"
DF <- design_save(design_new(P$cfg, P$root, "res", ROWS), P$cfg, P$root)
RUN <- suppressWarnings(suppressMessages(design_run(P$cfg, P$root, DF, sample_n = NULL)))
lb_lines <- function() { f <- file.path(P$root, "runs", "lockbox_access.jsonl"); if (file.exists(f)) length(readLines(f)) else 0L }

test_that("a design run writes the evaluation table per row; ensemble_select rows run (they failed in every design run before)", {
  expect_true(all(RUN$status$state == "done"))
  ev <- results_row_eval(RUN$dir, 2L); expect_true(all(c("doc_id", "true", "pred1", "hit1", "hit10", "weight", "p", "true_rank") %in% names(ev)))
  sm <- jsonlite::read_json(file.path(RUN$dir, "summary.json"), simplifyVector = TRUE); expect_true(length(sm$valid) > 0); expect_equal(sm$n_dev, nrow(ev))
})

test_that("the table reproduces the run's own figures; CIs bracket them; no test figure without a promotion", {
  tb <- results_table(P$cfg, P$root, RUN$dir, B = 200)
  expect_identical(tb$row, 1:5); expect_identical(tb$text, strsplit(ROWS, "\n")[[1]])
  for (i in 1:5) { rj <- jsonlite::read_json(file.path(RUN$dir, sprintf("row%02d", i), "result.json"), simplifyVector = TRUE)
    expect_equal(tb$top1[i], rj$metrics$accuracy); expect_equal(tb$macro_f1[i], rj$metrics$macro_f1); expect_equal(tb$coverage95[i], rj$metrics$coverage95)
    ci <- results_ci(results_row_eval(RUN$dir, i), jsonlite::read_json(file.path(RUN$dir, "summary.json"), simplifyVector = TRUE)$valid, B = 200)
    expect_equal(ci$top1[["est"]], rj$metrics$accuracy); expect_equal(ci$macro_f1[["est"]], rj$metrics$macro_f1); expect_equal(ci$coverage95[["est"]], rj$metrics$coverage95)
    expect_true(tb$top1_lo[i] <= tb$top1[i] + 1e-12 && tb$top1[i] <= tb$top1_hi[i] + 1e-12) }
  expect_true(all(is.na(tb$test_top1))); expect_true(all(tb$split == "dev")); expect_true(all(tb$policy == "research"))
  expect_identical(tb$id[1:2], c("M0a_majority", "M0b_tfidf_logreg"))
})

test_that("promotion: a registered and a composed row through the harness, logged as promotions with the reason and counted once", {
  n0 <- lockbox_uses(P$root)
  a <- design_promote_row(P$cfg, P$root, DF, 2L, "acceptance test: registered row")
  b <- design_promote_row(P$cfg, P$root, DF, 3L, "acceptance test: composed row")
  expect_false(a$reused); expect_false(b$reused); expect_identical(a$method, "M0b_tfidf_logreg"); expect_match(b$method, "^designrow_")
  expect_equal(lockbox_uses(P$root), n0 + 2L)
  lg <- lapply(readLines(file.path(P$root, "runs", "lockbox_access.jsonl")), jsonlite::fromJSON); lg <- Filter(function(j) j$run_id %in% c(a$run_id, b$run_id), lg)
  expect_true(all(vapply(lg, `[[`, "", "scope") == "promotion")); expect_setequal(unique(vapply(lg, `[[`, "", "reason")), c("acceptance test: registered row", "acceptance test: composed row"))
  for (r in list(a, b)) { p <- jsonlite::read_json(file.path(r$run_dir, "promotion.json"))
    expect_identical(p$splits_sha256, design_splits_sha(P$cfg, P$root)); expect_identical(p$design, "res"); expect_true(file.exists(file.path(r$run_dir, "eval_calibrated.parquet"))) }
  expect_identical(jsonlite::read_json(file.path(b$run_dir, "promotion.json"))$canonical, design_parse_row("logreg + fastText -> stack")$canonical)
  # the same row again (also from another design with the same canonical row): shown with date and reason, not counted
  n1 <- lockbox_uses(P$root); l1 <- lb_lines()
  again <- design_promote_row(P$cfg, P$root, DF, 3L, "again"); expect_true(again$reused); expect_identical(again$reason, "acceptance test: composed row")
  f2 <- design_save(design_new(P$cfg, P$root, "other", "logreg + fastText -> stack"), P$cfg, P$root)
  expect_true(design_promote_row(P$cfg, P$root, f2, 1L, "x")$reused); expect_equal(lockbox_uses(P$root), n1); expect_equal(lb_lines(), l1)
  # the table: promoted rows dev -> test with the test figures of the promotion run
  tb <- results_table(P$cfg, P$root, RUN$dir, B = 200)
  em <- jsonlite::read_json(file.path(b$run_dir, "eval_metrics.json"), simplifyVector = TRUE)
  expect_identical(tb$split[2:3], c("dev → test", "dev → test")); expect_equal(tb$test_top1[3], em$overall$weighted$accuracy)
  expect_false(is.na(tb$test_coverage95_lo[3])); expect_true(is.na(tb$test_top1[1]))
  expect_true(all(c("promotion", "design run", "design saved") %in% results_log(P$cfg, P$root)$kind))
})

test_that("a composed row's dev-fitted parts are applied to test unchanged; its dev predictions are the cross-fitted ones", {
  r <- design_parse_row("logreg + fastText -> stack"); h <- new.env(); id <- design_row_method(r, "top1", "research", P$root, h)
  ctx <- suppressWarnings(design_ctx_dev(P$cfg, P$root)); ctx$cfg$m3$thread <- 1L; ctx$cfg$.run_dir <- tempfile("dv"); dir.create(ctx$cfg$.run_dir)   # deterministic fastText, own model path
  cfg <- ctx$cfg; cfg$.tuning <- list(docs = ctx$docs, labels = ctx$truth$true_code); cfg$.run_dir <- tempfile("wrap"); dir.create(cfg$.run_dir)
  m <- get_method(id)$fit(ctx$core[, .(doc_id, text)], ctx$core$label, ctx$ct$class_text, cfg)
  expect_false(is.null(m$fitted$comb[["2"]]))                                                   # the stack model fitted on all of dev
  dv <- design_exec_row(r, ctx); setkey(dv$pred, doc_id, rank)
  p_dev <- get_method(id)$predict(m, data.table(doc_id = paste0("u", seq_len(nrow(ctx$docs))), text = ctx$docs$text), 10L)
  expect_equal(p_dev[rank == 1L]$code, dv$pred[rank == 1L][match(ctx$docs$doc_id, doc_id)]$code)  # = the dev run's (cross-fitted) predictions
  new <- data.table(doc_id = c("n1", "n2"), text = c("bakeri og konditori", "frisørsalong"))
  calls <- 0L; real <- comb_learned; assign("comb_learned", function(...) { a <- list(...); if (is.null(a$fit)) calls <<- calls + 1L; real(...) }, envir = globalenv())
  on.exit(assign("comb_learned", real, envir = globalenv()))
  p_new <- get_method(id)$predict(m, new, 10L); expect_equal(calls, 0L)                          # applied: no fit on the scored documents
  expect_setequal(unique(p_new$doc_id), new$doc_id); validate_contract(p_new, unique(ctx$core$label))
})

test_that("LLM rows and promotions without a reason are refused before anything is read; dev rows only through promotion", {
  f <- design_save(design_new(P$cfg, P$root, "ragrow", "logreg -> RAG (top 10)", policy = "production", constraints = list(llm_calls = 10, llm_tokens = 10000)), P$cfg, P$root)
  l0 <- lb_lines()
  expect_error(design_promote_row(P$cfg, P$root, f, 1L, "x"), "refused before anything was read")
  expect_error(design_promote_row(P$cfg, P$root, DF, 4L, ""), "a reason is required"); expect_error(design_promote_row(P$cfg, P$root, DF, 4L, NULL), "a reason is required")
  expect_equal(lb_lines(), l0)
})

test_that("paired comparison on the same records; refused on different records", {
  x <- results_paired(results_row_eval(RUN$dir, 2L), results_row_eval(RUN$dir, 1L), "accuracy", B = 100)
  expect_true(x$estimate > 0); expect_true(x$ci_lo <= x$estimate && x$estimate <= x$ci_hi); expect_true(x$share_same_sign >= 0 && x$share_same_sign <= 1)
  ev <- results_row_eval(RUN$dir, 1L); expect_error(results_paired(ev, ev[-1]), "not measured on the same records")
  # the vectorised bootstrap: the harness's point estimate (fast_weighted_metrics) and an interval like paired_bootstrap's
  a <- results_row_eval(RUN$dir, 3L); b <- results_row_eval(RUN$dir, 1L); v <- jsonlite::read_json(file.path(RUN$dir, "summary.json"), simplifyVector = TRUE)$valid
  for (m in c("accuracy", "macro_f1")) { f <- results_paired(a, b, m, v, B = 400); h <- paired_bootstrap(a, b, m, v, B = 400)
    expect_equal(f$estimate, h$estimate); expect_equal(f$ci_lo, h$ci_lo, tolerance = 0.05); expect_equal(f$ci_hi, h$ci_hi, tolerance = 0.05) }
})

test_that("the drill-down: seen/unseen, per class, confusions, reliability, coverage and top-k curves", {
  d <- results_detail(results_row_eval(RUN$dir, 3L))
  expect_equal(sum(d$per_class$true_share), 1); expect_true(all(c("precision", "recall", "f1") %in% names(d$per_class)))
  expect_true(d$reliability$ece >= 0); expect_true(d$reliability$brier >= 0); expect_equal(nrow(d$topk), 10L); expect_true(all(diff(d$topk$accuracy) >= 0))
  expect_true(is.data.table(d$coverage$curve))
})

test_that("the Results screen: the table with CIs, Promote n rows, the confirmation states the counter and needs a reason, the job promotes", {
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "res_v1", show_ids = TRUE); h <- paste(as.character(output$table$html), collapse = "")
    expect_match(h, "Auto-coded at 95%", fixed = TRUE); expect_match(h, "class=\"small muted ci\""); expect_match(h, "M0a_majority"); expect_match(h, "dev → test", fixed = TRUE)
    expect_match(h, "class=\"wb-promote\" value=\"4\""); expect_false(grepl("class=\"wb-promote\" value=\"3\"", h))   # row 3 is promoted already
    session$setInputs(promote_rows = c(4L, 5L)); expect_match(paste(as.character(output$promote_btn$html), collapse = ""), "Promote 2 rows to the test set")
    session$setInputs(reason = "", promote_go = 1); expect_identical(job$state, "idle")                                    # no reason: nothing runs
    session$setInputs(reason = "GUI acceptance", promote_go = 2); expect_identical(job$owner, "results")
    t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 300) { job_poll(job, P$root); Sys.sleep(0.5) }
    job_poll(job, P$root); expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$results, 10), collapse = "\n"))
    tb <- results_table(P$cfg, P$root, RUN$dir, B = 100); expect_identical(tb$split[4:5], c("dev → test", "dev → test"))
    session$setInputs(detail_row = 3L, detail_split = "test"); expect_match(paste(as.character(output$detail_body$html), collapse = ""), "Per class")
    session$setInputs(pa = 2L, pb = 1L, pm = "accuracy", pgo = 1); expect_match(paste(as.character(output$paired_out$html), collapse = ""), "same sign in")
  })
})

test_that("part B -- routing: coverage, expected and measured error, manual records; per-class thresholds of a dev row", {
  ev <- results_row_eval(RUN$dir, 3L); x <- results_routing(ev, 0.5)
  d <- ev[!is.na(p)]; a <- !is.na(d$pred1) & d$p >= 0.5
  expect_equal(x$coverage, sum(d$weight[a]) / sum(d$weight)); expect_equal(x$manual_records, sum(d$weight[!a])); expect_equal(x$population, sum(d$weight))
  expect_equal(x$expected_error, 1 - sum(d$weight[a] * d$p[a]) / sum(d$weight[a])); expect_equal(x$measured_error, 1 - sum(d$weight[a] * d$hit1[a]) / sum(d$weight[a]))
  expect_true(results_routing(ev, 0.99)$coverage <= x$coverage)                                  # a higher threshold codes less
  th <- data.table(class = unique(d$pred1), threshold = 2); expect_equal(results_routing(ev, 0.5, th)$coverage, 0)   # per-class thresholds win over t
})

test_that("part B -- the audit batch from the slider is a second-phase sample of the evaluation subsample, weights pi_audit x pi_subsample", {
  pr <- design_promotions(P$cfg, P$root); dir <- pr$run_dir[pr$canonical == design_parse_row("logreg + fastText -> stack")$canonical][1]
  ev <- results_test_eval(dir); t <- stats::quantile(ev$p, 0.3, na.rm = TRUE)
  b <- batch_from_spec(P$cfg, P$root, list(purpose = "audit", frame = "subsample", source = dir, threshold = t, size = 20L, min_per_class = 1L, seed = 1L, coders = "c1"))
  m <- b$manifest; u <- as.data.table(arrow::read_parquet(file.path(batches_dir(P$cfg, P$root), m$id, "units.parquet")))
  expect_identical(m$purpose, "audit"); expect_match(m$source$population, "second phase"); expect_false(is.null(m$design$second_phase))
  expect_true(all(u$pi > 0 & u$pi <= 1)); expect_true(all(u$score1 >= t))
  # n = the sum of the subsample weights of the unit's frame records; weight = n / pi_audit
  mem <- as.data.table(units_build(P$cfg, proj_read_records(P$cfg, proj_path(P$root, P$cfg$paths$test), label = FALSE), label_col = NULL)$members)
  ev[, unit_id := mem$unit_id[match(doc_id, as.character(mem$orgnr))]]; exp_n <- ev[!is.na(p) & !is.na(pred1) & p >= t, .(n = sum(weight)), by = unit_id]
  expect_equal(u$n, exp_n$n[match(u$unit_id, exp_n$unit_id)]); expect_equal(u$weight, u$n / u$pi)
  expect_error(batch_from_spec(P$cfg, P$root, list(purpose = "audit", frame = "subsample", source = dir, threshold = 2, size = 5L, coders = "c1")), "no evaluation record reaches")
})

test_that("part B -- the screen: routing panel, the aggregate block on request, the two curves", {
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "res_v1", rt_row = 2L, rt_t = 0.6); h <- paste(as.character(output$routing_out$html), collapse = "")
    expect_match(h, "coded automatically"); expect_match(h, "expected error in the auto part"); expect_match(h, "Create audit batch for this threshold")   # row 2 is promoted
    session$setInputs(rt_row = 1L); expect_match(paste(as.character(output$routing_out$html), collapse = ""), "only for promoted rows")
    session$setInputs(ag_row = 1L, ag_go = 1); a <- paste(as.character(output$aggregate_out$html), collapse = "")
    expect_match(a, "Largest misclassification bias"); expect_match(a, "dev halves")
    session$setInputs(ag_row = 3L, ag_go = 2); expect_match(paste(as.character(output$aggregate_out$html), collapse = ""), "applied to the test subsample")
    session$setInputs(cv_rows = c(1L, 2L, 3L)); expect_false(is.null(output$plot_topk)); expect_false(is.null(output$plot_covacc))
  })
})
