# Task 16 part B, reviewer decision 4: every run folder records its platform (environment.json: CPU, OS, R, compiler
# and flags, libc, BLAS / LAPACK) and every regression reference keeps it, so that a floating-point shift between
# platforms (M0b: 96 and 122 of 10,000 top-1 codes so far) can be traced. Decision 2: the former Windows reference of
# M0b is kept for comparison under tests/reference_windows, outside the gate.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("the environment record names CPU, OS, R, compiler, libc and BLAS / LAPACK", {
  fp <- environment_fingerprint()
  for (k in c("cpu_model", "os", "platform", "r_version", "blas", "lapack")) expect_true(is.character(fp[[k]]) && nzchar(fp[[k]]) && !is.na(fp[[k]]), info = k)
  expect_identical(fp$r_version, as.character(getRversion()))
  expect_false(is.na(fp$compiler$cc)); expect_false(is.na(fp$compiler$cflags))
  if (identical(.Platform$OS.type, "unix") && grepl("linux", R.version$os)) expect_match(fp$libc, "^glibc ")
  expect_identical(environment_fingerprint(), fp)                                     # computed once per session
})

test_that("where sessionInfo() names no BLAS / LAPACK file (Windows), the DLL in R's own bin folder is recorded", {
  b <- withr::local_tempdir(); file.create(file.path(b, "Rblas.dll"))
  expect_identical(.la_file("", "Rblas", win = TRUE, bin = b), file.path(b, "Rblas.dll")); expect_identical(.la_file(NULL, "Rblas", win = TRUE, bin = b), file.path(b, "Rblas.dll"))
  expect_identical(.la_file("", "Rlapack", win = TRUE, bin = b), NA_character_); expect_identical(.la_file("/x/libblas.so", "Rblas"), "/x/libblas.so")
})

test_that("every run folder gets environment.json", {
  p <- fixture_project()
  s <- suppressWarnings(suppressMessages(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "sample", sample_n = 300L, root = p$root)))
  d <- Sys.glob(file.path(p$root, "runs", "*", "summary.json")); expect_length(d, 1L)
  e <- jsonlite::read_json(file.path(dirname(d), "environment.json"))
  expect_identical(e$cpu_model, environment_fingerprint()$cpu_model); expect_identical(e$blas, environment_fingerprint()$blas)
})

test_that("references: one per method and project under tests/reference; the M0b reference keeps its environment; the Windows one is outside the gate", {
  refs <- list.dirs(file.path(root, "tests", "reference"), recursive = FALSE)
  key <- vapply(refs, function(d) { s <- jsonlite::read_json(file.path(d, "summary.json")); c <- yaml::read_yaml(file.path(d, "config.yml"))
    paste(c$project$name %||% c$paths$train, s$method) }, "")
  expect_false(any(duplicated(key)))
  m0b <- refs[grepl(" M0b_tfidf_logreg$", key) & grepl("norway|train_norwaydata", key)]; expect_length(m0b, 1L)
  e <- jsonlite::read_json(file.path(m0b, "environment.json")); expect_false(is.null(e$libc)); expect_false(is.null(e$compiler$cc_version))
  man <- jsonlite::read_json(file.path(root, "tests", "reference", "layers_manifest.json"))
  expect_identical(man$projects$norway_nace$M0b_tfidf_logreg$reference, file.path("tests", "reference", basename(m0b)))
  win <- file.path(root, "tests", "reference_windows", "M0b")
  expect_true(file.exists(file.path(win, "ARCHIVED.txt"))); expect_identical(jsonlite::read_json(file.path(win, "summary.json"))$method, "M0b_tfidf_logreg")
  expect_match(readLines(file.path(win, "session_info.txt"))[1], "R version 4\\.5\\.3")                      # the Windows reference, unchanged
  expect_true("M0b_tfidf_logreg" %in% reference_methods())                                                     # still a reference method (the new one)
})

test_that("11d_make_reference.R refuses without a cause and without --archive for a method that has a reference", {
  rs <- file.path(R.home("bin"), "Rscript"); run <- file.path(root, "tests", "reference", basename(Sys.glob(file.path(root, "tests", "reference", "2026*"))[1]))
  n0 <- length(list.dirs(file.path(root, "tests", "reference"), recursive = FALSE))
  call11d <- function(...) withr::with_dir(root, suppressWarnings(system2(rs, c(file.path("scripts", "11d_make_reference.R"), ...), stdout = TRUE, stderr = TRUE)))
  o <- call11d("--run", run); expect_true(any(grepl("--cause", o, fixed = TRUE)), info = paste(o, collapse = "\n"))
  o <- call11d("--run", run, "--cause", "test"); expect_true(any(grepl("already has a reference", o, fixed = TRUE)), info = paste(o, collapse = "\n"))
  expect_length(list.dirs(file.path(root, "tests", "reference"), recursive = FALSE), n0)                       # nothing copied or moved
})
