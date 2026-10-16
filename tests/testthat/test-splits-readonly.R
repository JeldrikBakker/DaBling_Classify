# D-C5: the harness reads sealed canonical splits (hash-verified), never writes splits/ or data/processed/,
# regenerates only into a NEW version, and gate runs do not count in the lockbox. Synthetic fixture, offline.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

fixture_project <- function() {
  tmp <- tempfile("ro"); dir.create(file.path(tmp, "runs"), recursive = TRUE); dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet"))); all[, company_name := ""]
  write_parquet(all[split == "train"], file.path(tmp, "train.parquet")); write_parquet(all[split == "test"], file.path(tmp, "test.parquet"))
  cfg <- list(.root = tmp, paths = list(train = "train.parquet", test = "test.parquet", klass_notes = "", class_enrich = ""),
    run = list(seed = 1L, dev_fraction = 0.1, subsample_target = 2000L),
    eval = list(valid_divisions = NULL, exclude_divisions = "00", topk = c(1L, 5L)),
    bootstrap = list(B = 20L, seed = 1L), calibrate = list(method = "isotonic", n_bins = 5L),
    llm = list(model = "none", api_base = "http://localhost:11434"), m1 = list(max_terms = 5000L),
    data = list(id_col = "orgnr", label_col = "nace_21_code",
                text_roles = list(primary = "company_activity", secondary = "company_purpose", name = "company_name")),
    labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2), exclude_codes = list("00")),
    classification = list(source = "from_data", from_data = list(code_col = "nace_21_code",
      title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"), list(key = "en", title_col = "nace_21_name_en")))),
    language = list(code = "nb", stemmer = list(snowball = "norwegian"), stopwords = "no", stopwords_by_variant = list(nb = "no", en = "en")),
    text = list(variants = list(activity = list("primary"), activity_purpose = list("primary", "secondary")), default_variant = "activity_purpose"))
  sp <- make_splits(cfg, out_dir = file.path(tmp, "splits"))
  make_eval_subsample(cfg, sp$test[div2 %in% setdiff(txt_sort(unique(sp$test$div2)), "00")], out_dir = file.path(tmp, "splits"))
  list(cfg = cfg, root = tmp)
}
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
  r <- run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root)
  expect_identical(c(tree_hash(file.path(p$root, "splits")), tree_hash(file.path(p$root, "data"))), before)
  expect_true(file.exists(file.path(r$run_dir, "class_text.parquet")))
})

test_that("a full run on altered splits stops with an integrity error", {
  p <- fixture_project(); f <- file.path(p$root, "splits", "train_ids.parquet")
  d <- as.data.table(read_parquet(f)); write_parquet(d[-(1:2)], f)
  expect_error(run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root), "SPLITS INTEGRITY")
})

test_that("regenerate_splits writes a NEW sealed version and refuses to overwrite", {
  p <- fixture_project(); before <- tree_hash(file.path(p$root, "splits", "manifest.json") |> dirname())
  cfg <- p$cfg; cfg$run$seed <- 7L
  r <- regenerate_splits(cfg, "seed7_test", base_dir = file.path(p$root, "splits"))
  expect_true(dir.exists(r$dir)); expect_match(r$dir, "versions/seed7_test$")
  expect_silent(splits_load(cfg, dir = r$dir))
  expect_error(regenerate_splits(cfg, "seed7_test", base_dir = file.path(p$root, "splits")), "already exists")
  run <- run_benchmark(cfg, method_id = "M0a_majority", mode = "full", root = p$root, splits_version = "seed7_test")
  expect_true(file.exists(file.path(run$run_dir, "eval_metrics.json")))
})

test_that("gate runs are logged as scope 'regression' and do not count in the lockbox", {
  p <- fixture_project()
  run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root)                       # counts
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
