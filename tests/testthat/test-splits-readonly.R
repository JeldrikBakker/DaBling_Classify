# D-C5: the harness reads sealed canonical splits (hash-verified), never writes splits/ or data/processed/,
# regenerates only into a NEW version, and gate runs do not count in the lockbox. Synthetic fixture, offline.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

tree_hash <- function(d) { f <- sort(list.files(d, recursive = TRUE, full.names = TRUE)); if (!length(f)) return("<empty>")
  digest::digest(unname(tools::md5sum(f)), algo = "sha256") }

test_that("splits_load verifies the sealed content hashes and reproduces make_splits", {
  p <- fixture_project(); sp <- splits_load(p$cfg, dir = file.path(p$root, "splits"))
  expect_equal(sp$manifest$counts$test, nrow(sp$test)); expect_true(all(c("train", "dev") %in% sp$train$split))
  expect_true(!is.null(sp$manifest$content_sha256$eval_subsample))
})

test_that("a tampered id file is refused", {
  p <- fixture_project(); f <- file.path(p$root, "splits", "dev_ids.parquet")
  d <- as.data.table(read_parquet(f)); write_parquet(d[-1], f)
  expect_error(splits_load(p$cfg, dir = file.path(p$root, "splits")), "SPLITS INTEGRITY")
  p2 <- fixture_project(); f2 <- file.path(p2$root, "splits", "test_ids.parquet")
  d2 <- as.data.table(read_parquet(f2)); d2[1, seen_in_train := !seen_in_train]; write_parquet(d2, f2)
  expect_error(splits_load(p2$cfg, dir = file.path(p2$root, "splits")), "SPLITS INTEGRITY")
})

test_that("an unsealed or missing manifest is refused, never silently regenerated", {
  p <- fixture_project(); m <- jsonlite::read_json(file.path(p$root, "splits", "manifest.json"))
  m$content_sha256 <- NULL; write_json(m, file.path(p$root, "splits", "manifest.json"), auto_unbox = TRUE)
  expect_error(splits_load(p$cfg, dir = file.path(p$root, "splits")), "unsealed")
  expect_error(splits_load(p$cfg, dir = file.path(p$root, "nowhere")), "never creates canonical splits")
  expect_silent(splits_seal(file.path(p$root, "splits")))               # sealing the current files works once
  expect_error(splits_seal(file.path(p$root, "splits")), "already sealed")
})

test_that("a full run neither writes splits/ nor data/processed/, and the run folder gets the class text", {
  p <- fixture_project(); before <- c(tree_hash(file.path(p$root, "splits")), tree_hash(file.path(p$root, "data")))
  r <- run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, promote = "fixture test")
  expect_identical(c(tree_hash(file.path(p$root, "splits")), tree_hash(file.path(p$root, "data"))), before)
  expect_true(file.exists(file.path(r$run_dir, "class_text.parquet")))
})

test_that("a full run on altered splits stops with an integrity error", {
  p <- fixture_project(); f <- file.path(p$root, "splits", "train_ids.parquet")
  d <- as.data.table(read_parquet(f)); write_parquet(d[-(1:2)], f)
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, promote = "fixture test"), "SPLITS INTEGRITY")
})

test_that("regenerate_splits writes a NEW sealed version and refuses to overwrite", {
  p <- fixture_project(); before <- tree_hash(file.path(p$root, "splits", "manifest.json") |> dirname())
  cfg <- p$cfg; cfg$run$seed <- 7L
  r <- regenerate_splits(cfg, "seed7_test", base_dir = file.path(p$root, "splits"))
  expect_true(dir.exists(r$dir)); expect_match(r$dir, "versions/seed7_test$")
  expect_silent(splits_load(cfg, dir = r$dir))
  expect_error(regenerate_splits(cfg, "seed7_test", base_dir = file.path(p$root, "splits")), "already exists")
  run <- run_benchmark(cfg, method_id = "M0a_majority", mode = "full", root = p$root, splits_version = "seed7_test", promote = "fixture test")
  expect_true(file.exists(file.path(run$run_dir, "eval_metrics.json")))
})

test_that("gate runs are logged as scope 'regression' and do not count in the lockbox", {
  p <- fixture_project()
  run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, promote = "fixture test")   # counts (a promotion)
  run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE)    # does not
  ll <- lapply(readLines(file.path(p$root, "runs", "lockbox_access.jsonl")), fromJSON)
  expect_equal(sum(vapply(ll, function(j) j$scope == "regression", logical(1))), 2L)
  expect_equal(rv_lockbox(p$root, "all")[["test evaluations"]], 2L)      # 2 scopes of the one counted run
})

test_that("load_config reads non-ASCII YAML under the bare C locale", {
  skip_on_os("windows")
  cmd <- sprintf("source('%s/R/config.R'); source('%s/R/project.R'); cat(identical(load_config(path='%s/config/norway_nace.yml', root='%s')$language$prompt_language, 'Norwegian Bokm\\u00e5l'))",
                 root, root, root, root)
  out <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", "-e", shQuote(cmd)), env = "LC_ALL=C", stdout = TRUE, stderr = FALSE)
  expect_identical(paste(out, collapse = ""), "TRUE")
})

test_that("a failed HARD CHECK stops the run (also in sample mode) and leaves an ABORTED marker", {
  orig <- get_method("M0a_majority"); on.exit(register_method("M0a_majority", orig$label, orig$fit, orig$predict, TRUE, FALSE), add = TRUE)
  bad <- function(model, docs, top_k = 1L) { ids <- if (is.data.table(docs)) docs$doc_id else docs
    data.table(doc_id = ids, code = rep(c(model$majority, names(model$freq)[2]), length.out = length(ids)), score = 1, rank = 1L) }   # two divisions: not a majority baseline
  register_method("M0a_majority", orig$label, orig$fit, bad, TRUE, FALSE)
  p <- fixture_project()
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "sample", sample_n = 300L, root = p$root, regression = TRUE), "HARD CHECK failed")
  rd <- list.dirs(file.path(p$root, "runs"), recursive = FALSE); rd <- rd[file.exists(file.path(rd, "ABORTED"))]
  expect_gte(length(rd), 1L)
})
