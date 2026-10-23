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
  expect_error(gui_run_benchmark("M1_nb", mode = "full", cfg = p$cfg, root = p$root, progress = function(m) invisible()), "is a PROMOTION")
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
  owd <- setwd(root); on.exit(setwd(owd))
  out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), c(file.path(root, "scripts", "02_harness.R"), "--method", "M1_stem_split_maxcode", "--full"),
                                  stdout = TRUE, stderr = TRUE, env = "LC_ALL=C.UTF-8"))
  expect_true(any(grepl("LOCKBOX: a full run of 'M1_stem_split_maxcode' reads the locked test set and is a PROMOTION", out)))
  expect_false(any(grepl("^run [0-9]", out)))                                           # no run was started
})
