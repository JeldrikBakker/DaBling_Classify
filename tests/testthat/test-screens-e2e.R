# Task 15 part A, item 3: ESCO end to end by script (R/screens_cli.R::screens_e2e, what scripts/15_screens.R runs), in a
# temporary copy that is deleted afterwards; no code change per project. esco_isco goes through all five screens;
# esco_none stops at screen 2 with the engine's reason. The real project is untouched: its lockbox counter, its labels and
# its designs. The script coder's labels (copied from the truth) exist only in the copy: a pipeline test, never a quality figure.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
esco <- function(f) { p <- file.path(root, "config", f); if (!file.exists(p)) return(NULL); cfg <- load_config(path = p, root = root)
  if (!file.exists(proj_path(root, cfg$paths$train))) NULL else p }
untouched <- function() list(lockbox = lockbox_uses(root), files = sort(c(list.files(file.path(root, "labels"), recursive = TRUE), list.files(file.path(root, "experiments"), recursive = TRUE))))

test_that("esco_isco: screens 1-5 by script in a temporary copy; the copy is deleted; the real project is untouched", {
  p <- esco("esco_isco.yml"); skip_if(is.null(p), "ESCO data not present (gitignored / CI)"); skip_if_not(nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  u0 <- untouched(); lines <- character()
  r <- suppressWarnings(suppressMessages(screens_e2e(p, root, through = 5L, sample_n = 10000L, log = function(...) lines <<- c(lines, sprintf(...)))))
  expect_null(r$stopped); expect_false(dir.exists(r$root))                                         # all five screens; the copy is gone
  s <- r$screens; expect_true(isTRUE(s[[1]]$same_as_real))                                           # screen 1 reproduces the real sealed splits
  expect_true(length(s[[2]]$layers) > 0L); expect_true(s[[3]]$labels > 0L)
  expect_match(paste(lines, collapse = "\n"), "never a quality figure")
  expect_true(all(c("report", "bundle", "production") %in% names(s[[5]])))
  expect_identical(untouched(), u0)                                                                  # lockbox counter, labels, designs of the real project
})

test_that("esco_none: stops at screen 2 with the reason (no classification); the copy is deleted", {
  p <- esco("esco_none.yml"); skip_if(is.null(p), "ESCO data not present (gitignored / CI)")
  u0 <- untouched(); r <- suppressWarnings(suppressMessages(screens_e2e(p, root, through = 5L)))
  expect_identical(r$stopped$screen, 2L); expect_match(r$stopped$reason, "no classification"); expect_false(dir.exists(r$root))
  expect_true(isTRUE(r$screens[[1]]$same_as_real)); expect_identical(untouched(), u0)
})

test_that("the copy holds only the project's inputs and a coder list with the script coder (the real config is not changed)", {
  p <- esco("esco_isco.yml"); skip_if(is.null(p), "ESCO data not present (gitignored / CI)")
  h0 <- tools::md5sum(p); cp <- screens_copy_project(p, root); on.exit(unlink(cp$root, recursive = TRUE))
  f <- list.files(cp$root, recursive = TRUE); expect_false(any(grepl("^(splits|runs|labels|experiments|cache)/", f)))
  expect_true(SCREENS_SCRIPT_CODER %in% unlist(yaml::read_yaml(cp$cfg_path)$labels$coders)); expect_identical(tools::md5sum(p), h0)
})

test_that("task 15 part A2 -- esco_isco: the unlabelled population path in the copy (score -> audit -> coding -> pools -> two rounds)", {
  p <- esco("esco_isco.yml"); skip_if(is.null(p), "ESCO data not present (gitignored / CI)"); skip_if_not(nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  u0 <- untouched(); r <- suppressWarnings(suppressMessages(screens_e2e(p, root, through = 5L, population = TRUE)))
  expect_null(r$stopped); x <- r$population; expect_false(dir.exists(r$root))
  expect_gt(x$records, 0L); expect_true(x$auto_share > 0 && x$auto_share < 1); expect_gt(x$audit1, 0L); expect_gt(x$coding, 0L)
  expect_true(isTRUE(x$coding_in_train_pool)); expect_true(isTRUE(x$coding_in_reference)); expect_false(x$audit_in_train_pool)
  expect_equal(nrow(x$rounds), 2L); expect_true(x$audit2_fresh); expect_false(is.na(x$previous_check))
  expect_identical(untouched(), u0)                                                                  # the real project is untouched
})
