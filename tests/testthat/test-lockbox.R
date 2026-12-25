# The lockbox rule (after task 11): a full run reads the locked test set. --regression is allowed only for methods with a
# reference run in tests/reference; any other full run is a promotion and needs a reason (scope "promotion", counted,
# the reason logged). Without it the harness refuses before reading anything and points to sample mode.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("reference methods come from tests/reference", {
  r <- reference_methods(); expect_true(all(c("M0a_majority", "M1_stem_maxcode", "M2a_full_maxcode", "M0b_tfidf_logreg", "M3_fasttext") %in% r))
  expect_false("M1_stem_split_maxcode" %in% r); expect_false("M2a_kw_rel_maxcode" %in% r)
})

test_that("full runs: regression only for reference methods; everything else is a promotion with a reason, or refused", {
  p <- fixture_project(); lb <- file.path(p$root, "runs", "lockbox_access.jsonl")
  n_runs <- function() length(list.dirs(file.path(p$root, "runs"), recursive = FALSE))
  before <- n_runs()
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root, regression = TRUE),
               "LOCKBOX: --regression is only for methods with a reference run")
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root), "is a PROMOTION.*sample mode")
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root), "is a PROMOTION")      # also a reference method without --regression
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, promote = "   "), "is a PROMOTION")
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE, promote = "x"), "exclude each other")
  expect_equal(n_runs(), before); expect_false(file.exists(lb))                       # refused before anything was read or written
  expect_error(run_benchmark(p$cfg, method_id = "M1_nb", mode = "full", root = p$root), "is a PROMOTION")
  # allowed: a gate regression of a reference method; a promotion with its reason; sample mode needs neither
  run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE)
  run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root, promote = "best label-free rung after task 11")
  s <- run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "sample", sample_n = 300L, root = p$root)
  ll <- lapply(readLines(lb), jsonlite::fromJSON); sc <- vapply(ll, `[[`, "", "scope")
  expect_equal(sum(sc == "regression"), 2L); expect_equal(sum(sc == "promotion"), 2L); expect_true(all(c("subsample_sample", "full_valid_sample") %in% sc))
  pr <- Filter(function(j) j$scope == "promotion", ll)
  expect_true(all(vapply(pr, function(j) identical(j$reason, "best label-free rung after task 11") && identical(j$method, "M1_stem_split_maxcode"), TRUE)))
  expect_setequal(vapply(pr, `[[`, "", "what"), c("subsample", "full_valid"))
  lbx <- rv_lockbox(p$root, "full"); expect_equal(lbx[method == "M1_stem_split_maxcode"][["test evaluations"]], 2L)   # promotions count
  expect_false("M1_stem_maxcode" %in% lbx$method)                                                                    # regressions do not
})

test_that("the CLI refuses a full run without --regression/--promote (02_harness.R)", {
  skip_if_not(file.exists(file.path(root, "config", "norway_nace.yml")))
  lb <- file.path(root, "runs", "lockbox_access.jsonl"); before <- readLines(lb, warn = FALSE)
  r <- run_rscript(c(file.path("scripts", "02_harness.R"), "--method", "M1_stem_split_maxcode", "--full"), wd = root, env = c(LC_ALL = "C.UTF-8")); out <- r$out
  expect_false(r$status == 0L)                                                          # the call itself fails ...
  expect_true(any(grepl("LOCKBOX: a full run of 'M1_stem_split_maxcode' reads the locked test set and is a PROMOTION", out)))
  expect_false(any(grepl("^run [0-9]", out)))                                           # no run was started
  expect_identical(readLines(lb, warn = FALSE), before)   # ... and the test set was not read
})

test_that("task 13 part 0c: --regression needs the reference's layer versions, per project (else refused, pointing to --promote)", {
  p <- fixture_project(); lb <- file.path(p$root, "runs", "lockbox_access.jsonl")
  mf <- file.path(p$root, "tests", "reference", REFERENCE_MANIFEST); expect_true(file.exists(mf))
  man <- jsonlite::read_json(mf); expect_true("M1_stem_maxcode" %in% names(man$projects$fx))
  # the engine manifest: every Norwegian reference method, the ESCO ladder, each entry with its reference and the rung's layers
  em <- reference_manifest(); expect_true(all(c("norway_nace", "esco_isco") %in% names(em$projects)))
  expect_setequal(names(em$projects$norway_nace), reference_methods())
  expect_equal(em$projects$esco_isco$M2a_kw_maxcode$layers$llm_keywords$version, 2L)
  expect_equal(length(em$projects$norway_nace$M0a_majority$layers), 0L)
  # a project without an entry has no reference: the method name of another project's reference is not enough
  q <- p; q$cfg$project$name <- "fx_other"
  expect_error(run_benchmark(q$cfg, method_id = "M1_stem_maxcode", mode = "full", root = q$root, regression = TRUE),
               "only for methods with a reference run in tests/reference for project 'fx_other'")
  expect_false(file.exists(lb))
  # a layer whose version or content differs from the reference: refused before the fit, the run folder marked, nothing logged
  man$projects$fx$M1_stem_maxcode$layers[[1]]$version <- 99L
  jsonlite::write_json(man, mf, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
  before <- list.dirs(file.path(p$root, "runs"), recursive = FALSE)
  expect_error(run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE),
               "needs the layer versions of the reference.*reference v99.*--promote")
  new <- setdiff(list.dirs(file.path(p$root, "runs"), recursive = FALSE), before); expect_length(new, 1L)
  expect_true(file.exists(file.path(new, "LOCKBOX_REFUSED"))); expect_false(file.exists(lb)); expect_false(file.exists(file.path(new, "summary.json")))
  # a method without layers (M0a) is unaffected; the same run as a promotion is allowed and counted
  run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE)
  run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, promote = "layers differ from the reference")
  sc <- vapply(lapply(readLines(lb), jsonlite::fromJSON), `[[`, "", "scope"); expect_equal(sum(sc == "promotion"), 2L)
  # a layer missing from, or added to, the reference is a difference too
  expect_match(tryCatch(lockbox_check_layers(p$cfg, p$root, "M1_stem_maxcode", "full", TRUE, list(), get_method("M1_stem_maxcode")$rung), error = conditionMessage),
               "missing \\(reference v")
  expect_true(lockbox_check_layers(p$cfg, p$root, "M1_stem_maxcode", "sample", TRUE, list(), get_method("M1_stem_maxcode")$rung))   # sample mode: no check
})
