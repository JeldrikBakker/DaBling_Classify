# Reproducibility proof (task 04 point 14): a benchmark run via the CLI core (run_benchmark, what
# scripts/02_harness.R calls) and via gui_run_benchmark() must produce IDENTICAL eval_metrics.json
# (same seed, same config). Both call the shared run_benchmark(), so this guards the GUI wiring.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)   # one explicit load order

metrics_equal <- function(dirA, dirB) {
  a <- fromJSON(file.path(dirA, "eval_metrics.json"))
  b <- fromJSON(file.path(dirB, "eval_metrics.json"))
  isTRUE(all.equal(a, b))
}

test_that("CLI-core and GUI runs are identical on the synthetic fixture (M0a, M1_nb)", {
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, company_name := ""]
  tmp <- tempfile("gparity"); dir.create(file.path(tmp, "runs"), recursive = TRUE)
  dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  write_parquet(all[split == "train"], file.path(tmp, "train.parquet"))
  write_parquet(all[split == "test"],  file.path(tmp, "test.parquet"))
  cfg <- list(.root = tmp,
    paths = list(train = "train.parquet", test = "test.parquet", klass_notes = "", class_enrich = ""),
    run = list(seed = 1L, dev_fraction = 0.1, subsample_target = 2000L),
    eval = list(valid_divisions = NULL, exclude_divisions = "00", topk = c(1L, 5L)),
    bootstrap = list(B = 50L, seed = 1L), calibrate = list(method = "isotonic", n_bins = 5L),
    llm = list(model = "none", api_base = "http://localhost:11434"),
    m1 = list(max_terms = 5000L),
    data = list(id_col = "orgnr", label_col = "nace_21_code",
                text_roles = list(primary = "company_activity", secondary = "company_purpose", name = "company_name")),
    labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2), exclude_codes = list("00")),
    classification = list(source = "from_data",
      from_data = list(code_col = "nace_21_code",
        title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"),
                              list(key = "en", title_col = "nace_21_name_en")))),
    language = list(code = "nb", stemmer = list(snowball = "norwegian"), stopwords = "no",
                    stopwords_by_variant = list(nb = "no", en = "en")),
    text = list(variants = list(activity = list("primary"), activity_purpose = list("primary", "secondary"),
                                activity_purpose_name = list("primary", "secondary", "name")),
                default_variant = "activity_purpose"))
  # D-C5: full mode READS sealed splits -> create them explicitly first (what the GUI "make splits" does)
  sp0 <- make_splits(cfg, out_dir = file.path(tmp, "splits"))
  make_eval_subsample(cfg, sp0$test[div2 %in% setdiff(txt_sort(unique(sp0$test$div2)), "00")], out_dir = file.path(tmp, "splits"))
  # task 11: the class-text layers, stored and marked seen (the seen lock applies to every run)
  w <- layers_write_project(c(cfg, list(.root = tmp)), tmp)
  for (id in names(w)) if (!isTRUE(w[[id]]$negative)) layer_mark_seen(c(cfg, list(.root = tmp)), tmp, id, w[[id]]$version, by = "test fixture", basis = "fixture")
  for (meth in c("M0a_majority", "M1_nb")) {
    a <- run_benchmark(cfg, method_id = meth, mode = "full", root = tmp, promote = "parity test")
    b <- gui_run_benchmark(meth, mode = "full", cfg = cfg, root = tmp, progress = function(m) invisible(), promote = "parity test")
    expect_true(metrics_equal(a$run_dir, b$run_dir), info = paste("fixture parity:", meth))
  }
})

test_that("CLI-core and GUI runs are identical on the real data in sample mode (M0a, M0b, M1_nb)", {
  skip_if_not(file.exists(file.path(root, "train_norwaydata_2026-01-13.parquet")),
              "real data not present (CI); fixture parity covers the wiring")
  cfg <- load_config(path = file.path(root, "config", "norway_nace.yml"), root = root)  # the Norwegian project
  for (meth in c("M0a_majority", "M0b_tfidf_logreg", "M1_nb")) {
    a <- run_benchmark(cfg, method_id = meth, mode = "sample", sample_n = 3000L, root = root)
    b <- gui_run_benchmark(meth, mode = "sample", sample_n = 3000L, cfg = cfg, root = root,
                           progress = function(m) invisible())
    expect_true(metrics_equal(a$run_dir, b$run_dir), info = paste("real-data parity:", meth))
  }
})

# task 08 point 10(a): the same parity on the SECOND (non-NACE) project, proving the GUI wiring is
# project-agnostic. Skips when the (gitignored) ESCO data is absent.
test_that("CLI-core and GUI runs are identical on the second dataset (ESCO/ISCO) in sample mode", {
  cfgp <- file.path(root, "config", "esco_isco.yml")
  skip_if_not(file.exists(cfgp), "esco_isco.yml absent")
  cfg <- load_config(path = cfgp, root = root)
  skip_if_not(file.exists(proj_path(root, cfg$paths$train)), "ESCO data not present (gitignored / CI)")
  for (meth in c("M0a_majority", "M0b_tfidf_logreg", "M1_nb")) {
    a <- run_benchmark(cfg, method_id = meth, mode = "sample", sample_n = 1500L, root = root)
    b <- gui_run_benchmark(meth, mode = "sample", sample_n = 1500L, cfg = cfg, root = root,
                           progress = function(m) invisible())
    expect_true(metrics_equal(a$run_dir, b$run_dir), info = paste("ESCO parity:", meth))
  }
})
