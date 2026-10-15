# F4: the report views must be robust to incomplete / ABORTED run folders. A run folder with no
# eval_metrics.json (crashed mid-run) or an ABORTED marker (killed by the GUI) must be skipped with
# a visible "run <id>: incomplete (aborted)" note instead of erroring or spinning forever. Each rv_
# function is exercised here against an empty run-map so a bad folder can never hang a results panel.
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)

# A minimal but complete synthetic run folder (the raw artefacts run_benchmark writes), so the P1
# view builders and the P2 paired cache can be exercised offline. Returns the run dir.
mk_run <- function(runs_root, id, seed = 1L) {
  suppressMessages({library(arrow); library(data.table)})
  d <- file.path(runs_root, id); dir.create(d, recursive = TRUE, showWarnings = FALSE)
  set.seed(seed)
  divs <- c("01", "02", "03"); n <- 60L
  true <- sample(divs, n, replace = TRUE)
  pred1 <- ifelse(runif(n) < 0.7, true, sample(divs, n, replace = TRUE))
  dd <- data.table(doc_id = seq_len(n), true = true, pred1 = pred1, weight = runif(n, 1, 3),
                   hit1 = as.integer(true == pred1))
  dd[, hit5 := pmax(hit1, as.integer(runif(n) < 0.9))][, hit10 := pmax(hit5, 1L)]
  dd[, score1 := runif(n)]
  write_parquet(dd, file.path(d, "eval_docs.parquet"))
  write_parquet(dd[, .(w = sum(weight)), by = .(true, pred1)], file.path(d, "confusion.parquet"))
  pd <- dd[, .(precision = runif(1), recall = runif(1), f1 = runif(1), support = sum(weight)), by = .(division = true)]
  write_parquet(pd, file.path(d, "per_division.parquet"))
  write_parquet(data.table(coverage = seq(0, 1, length.out = 5000), accuracy = seq(1, 0.5, length.out = 5000)),
                file.path(d, "coverage_curve.parquet"))
  write_parquet(data.table(doc_id = 1:3, code = c("00", "00", "05")), file.path(d, "predictions_excluded.parquet"))
  mets <- list(overall = list(valid_divisions = divs,
                 weighted = list(accuracy = 0.6, macro_f1 = 0.4, weighted_f1 = 0.5, topk = list(top5 = 0.8, top10 = 0.9))),
               seen = list(weighted = list(accuracy = 0.65, macro_f1 = 0.45)),
               unseen = list(weighted = list(accuracy = 0.55, macro_f1 = 0.35)))
  jsonlite::write_json(mets, file.path(d, "eval_metrics.json"), auto_unbox = TRUE, null = "null")
  cal <- list(before = list(table = list(mean_pred = c(0.2, 0.8), obs = c(0.25, 0.75)), ece = 0.1),
              after  = list(table = list(mean_pred = c(0.2, 0.8), obs = c(0.21, 0.79)), ece = 0.03))
  jsonlite::write_json(cal, file.path(d, "eval_calibration.json"), auto_unbox = TRUE, null = "null")
  jsonlite::write_json(list(method = "M0a_majority", mode = "full", text_variant = "activity_purpose"),
                       file.path(d, "summary.json"), auto_unbox = TRUE, null = "null")
  d
}

# two flavours of a bad run folder: one empty (crashed), one explicitly ABORTED.
mk_bad <- function() {
  d <- file.path(tempfile("runs_"), "20260101_000000_M0a_majority")
  dir.create(d, recursive = TRUE)
  ab <- file.path(dirname(d), "20260101_000001_M0b_tfidf_logreg")
  dir.create(ab)
  writeLines("aborted by GUI at test", file.path(ab, "ABORTED"))
  list(empty = d, aborted = ab)
}

test_that("table views skip incomplete/ABORTED folders with a visible note, no error", {
  skip_if_not_installed("data.table")
  b <- mk_bad()
  for (fn in list(rv_comparison, rv_strata)) {
    out <- fn(c(b$empty, b$aborted))
    expect_s3_class(out, "data.table")
    expect_equal(nrow(out), 2L)                       # one note row per bad folder, none dropped
    expect_true(all(grepl("incomplete \\(aborted\\)", out[[1]])))
  }
})

test_that("single-run table views return the note row instead of hanging or erroring", {
  b <- mk_bad()
  for (d in c(b$empty, b$aborted)) {
    for (fn in list(rv_per_division, rv_confusion)) {
      out <- fn(d)
      expect_s3_class(out, "data.table")
      expect_match(as.character(out$note), "incomplete \\(aborted\\)")
    }
    # block00 also guards on .run_ok before it ever tries to read the parquet
    expect_match(as.character(rv_block00(d)$note), "incomplete \\(aborted\\)")
  }
})

test_that("plot views draw a note instead of erroring on a bad folder", {
  b <- mk_bad()
  png(tempfile(fileext = ".png"))
  on.exit(dev.off(), add = TRUE)
  for (d in c(b$empty, b$aborted))
    for (fn in list(rv_coverage_plot, rv_reliability_plot))
      expect_error(fn(d), NA)                          # NA = expect no error
})

test_that("paired view reports the incomplete run instead of trying to bootstrap it", {
  b <- mk_bad()
  out <- rv_paired(b$empty, b$aborted)
  expect_s3_class(out, "data.table")
  expect_match(as.character(out$note), "incomplete")
})

test_that("F6: methods carry human-readable labels; display is 'name (id)'; identity stays id", {
  m <- available_methods()
  want <- c(M0a_majority = "Majority class baseline",
            M0b_tfidf_logreg = "Logistic regression on TF-IDF",
            M3_fasttext = "fastText, supervised",
            M1_nb = "Title similarity (TF-IDF cosine)",
            M1_nb_maxcode = "Title similarity, per code",
            M1_stem_maxcode = "+ stemming",
            M1_notes_incl_maxcode = "+ official notes (includes only)",
            M1_notes_maxcode = "+ official notes (includes and excludes)",
            M2a_kw_maxcode = "+ LLM keywords",
            M2a_full_maxcode = "+ LLM keywords, notes and examples",
            M1_en = "Title similarity, English titles")
  for (id in names(want)) {
    expect_true(id %in% m$id)                                   # run folders/tests still key on id
    expect_equal(as.character(m$label[match(id, m$id)]), want[[id]])
    expect_equal(.method_label(id), want[[id]])
  }
  expect_equal(.method_label("not_a_method"), "not_a_method")   # unknown id falls back to the id
  # .rlabel shows the human name with the id in parentheses (the report/GUI display form)
  d <- file.path(tempfile("run_"), "20260101_000000_M0a_majority"); dir.create(d, recursive = TRUE)
  writeLines(jsonlite::toJSON(list(method = "M0a_majority"), auto_unbox = TRUE), file.path(d, "summary.json"))
  expect_equal(.rlabel(d), "Majority class baseline (M0a_majority)")
})

test_that(".run_ok is FALSE for empty and ABORTED, TRUE only with metrics and no ABORTED marker", {
  b <- mk_bad()
  expect_false(.run_ok(b$empty))
  expect_false(.run_ok(b$aborted))
  ok <- file.path(tempfile("runok_"), "20260101_000002_M3_fasttext")
  dir.create(ok, recursive = TRUE)
  writeLines("{}", file.path(ok, "eval_metrics.json"))
  expect_true(.run_ok(ok))
  writeLines("aborted", file.path(ok, "ABORTED"))      # an ABORTED marker overrides present metrics
  expect_false(.run_ok(ok))
})

test_that("P1: build_run_views writes the six view artefacts and rv_ functions read them", {
  suppressMessages({library(arrow); library(data.table)})
  rr <- tempfile("runs_"); dir.create(rr)
  d <- mk_run(rr, "20260101_010101_M0a_majority")
  written <- build_run_views(d)
  expect_setequal(written, c("strata.json", "per_division.json", "confusion_top20.json",
                             "coverage_curve.json", "reliability.json", "block00.json"))
  for (f in written) expect_true(file.exists(file.path(d, f)))
  # rv_ functions now return real content (not the incomplete note)
  expect_false("note" %in% names(rv_strata(d)))
  expect_equal(round(rv_strata(d)$`seen acc`, 3), 0.65)
  expect_true(nrow(rv_per_division(d)) >= 1 && "division" %in% names(rv_per_division(d)))
  expect_true("true" %in% names(rv_confusion(d)))
  b <- rv_block00(d); expect_true(is.data.table(b) && "code" %in% names(b))
  # coverage curve was downsampled to <= 2000 points at build time
  cv <- .read_or_build(d, "coverage_curve"); expect_lte(length(cv$coverage), 2000L)
})

test_that("P1: an old run with no view JSON gets it built on first read, then reused", {
  rr <- tempfile("runs_"); dir.create(rr)
  d <- mk_run(rr, "20260101_020202_M0a_majority")
  jf <- file.path(d, "confusion_top20.json")
  expect_false(file.exists(jf))
  w1 <- rv_confusion(d)                          # first read builds + writes the JSON
  expect_true(file.exists(jf))
  expect_true("true" %in% names(w1))
  # remove the raw source; the second read must still work, proving it comes from the JSON, not a
  # recompute. (gc() first so arrow releases any memory-map before we unlink on Windows.)
  gc(); ok <- suppressWarnings(file.remove(file.path(d, "confusion.parquet")))
  skip_if_not(ok, "could not release the parquet mmap on this platform")
  w2 <- rv_confusion(d)
  expect_equal(as.data.frame(w1), as.data.frame(w2))
})

test_that("P1: build_run_views is a no-op on a run without the raw eval artefacts", {
  rr <- tempfile("runs_"); dir.create(rr)
  d <- file.path(rr, "20260101_030303_enrichrun"); dir.create(d)
  expect_length(build_run_views(d), 0L)
})

test_that("P2: cached_paired_bootstrap caches and returns the same numbers as a live bootstrap", {
  suppressMessages({library(arrow); library(data.table)})
  root <- tempfile("proj_"); dir.create(file.path(root, "runs"), recursive = TRUE)
  dA <- mk_run(file.path(root, "runs"), "20260101_040404_M3_fasttext", seed = 2L)
  dB <- mk_run(file.path(root, "runs"), "20260101_050505_M0b_tfidf_logreg", seed = 3L)
  live <- paired_bootstrap(as.data.table(read_parquet(file.path(dA, "eval_docs.parquet"))),
                           as.data.table(read_parquet(file.path(dB, "eval_docs.parquet"))),
                           metric = "accuracy", valid_divisions = c("01","02","03"), B = 200L, seed = 1L)
  r1 <- cached_paired_bootstrap(dA, dB, metric = "accuracy", valid_divisions = c("01","02","03"),
                                B = 200L, seed = 1L, root = root)
  expect_equal(r1$estimate, live$estimate)
  expect_equal(r1$ci_lo, live$ci_lo); expect_equal(r1$ci_hi, live$ci_hi)
  # a cache file now exists; a second call returns identical values (from cache)
  expect_gt(length(list.files(file.path(root, "runs", "paired_cache"), pattern = "\\.json$")), 0L)
  r2 <- cached_paired_bootstrap(dA, dB, metric = "accuracy", valid_divisions = c("01","02","03"),
                                B = 200L, seed = 1L, root = root)
  expect_equal(r2$estimate, r1$estimate)
})

test_that("P2/report: report_pairs() and resolve helpers are consistent", {
  expect_length(report_pairs(), 32L)
  expect_true(all(vapply(report_pairs(), length, integer(1)) == 5L))
  rr <- file.path(tempfile("proj_"), "runs"); dir.create(rr, recursive = TRUE)
  mk_run(rr, "20260101_060606_M0a_majority")
  root <- dirname(rr)
  rd <- resolve_report_runs(root)
  expect_length(rd, 1L)
  idx <- report_run_index(rd)
  expect_equal(idx$find("M0a_majority"), 1L)
  expect_true(is.na(idx$find("nope")))
})
