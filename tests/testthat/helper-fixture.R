# helper (auto-sourced by testthat): a synthetic project on disk with SEALED splits, built from the mini-NACE fixture.
# Needs the engine loaded (make_splits, make_eval_subsample, txt_sort). Returns list(cfg, root).
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
fixture_project <- function() {
  tmp <- tempfile("ro"); dir.create(file.path(tmp, "runs"), recursive = TRUE); dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  all <- as.data.table(read_parquet(file.path(.fixture_code_root(), "tests", "fixtures", "mini_nace.parquet"))); all[, company_name := ""]
  write_parquet(all[split == "train"], file.path(tmp, "train.parquet")); write_parquet(all[split == "test"], file.path(tmp, "test.parquet"))
  cfg <- list(.root = tmp, paths = list(train = "train.parquet", test = "test.parquet", klass_notes = "", class_enrich = ""),
    run = list(seed = 1L, dev_fraction = 0.1, subsample_target = 2000L),
    eval = list(valid_divisions = NULL, exclude_divisions = "00", topk = c(1L, 5L)),
    bootstrap = list(B = 20L, seed = 1L), calibrate = list(method = "isotonic", n_bins = 5L),
    llm = list(model = "none", api_base = "http://localhost:11434", external_allowed = TRUE, external_reason = "synthetic test fixture, no real data"),
    m1 = list(max_terms = 5000L),
    data = list(id_col = "orgnr", label_col = "nace_21_code",
                text_roles = list(primary = "company_activity", secondary = "company_purpose", name = "company_name")),
    labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2), exclude_codes = list("00")),
    classification = list(source = "from_data", from_data = list(code_col = "nace_21_code",
      title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"), list(key = "en", title_col = "nace_21_name_en")))),
    language = list(code = "nb", prompt_language = "Norwegian Bokmål", stemmer = list(snowball = "norwegian"), stopwords = "no", stopwords_by_variant = list(nb = "no", en = "en")),
    text = list(variants = list(activity = list("primary"), activity_purpose = list("primary", "secondary")), default_variant = "activity_purpose"))
  sp <- make_splits(cfg, out_dir = file.path(tmp, "splits"))
  make_eval_subsample(cfg, sp$test[div2 %in% setdiff(txt_sort(unique(sp$test$div2)), "00")], out_dir = file.path(tmp, "splits"))
  # task 11: the class-text layers of the fixture, stored and marked seen (the seen lock applies to every run)
  cfg$project <- list(name = "fx")
  w <- layers_write_project(cfg, tmp)
  for (id in names(w)) if (!isTRUE(w[[id]]$negative)) layer_mark_seen(cfg, tmp, id, w[[id]]$version, by = "test fixture", basis = "fixture")
  list(cfg = cfg, root = tmp)
}

.fixture_code_root <- function() {
  r <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
  if (!file.exists(file.path(r, "renv.lock"))) r <- getwd()
  r
}
