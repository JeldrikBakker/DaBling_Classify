# Task 08 point 10(b): every committed config/*.yml must validate against the schema, and (where its
# data is present) build document text and class text without error. Data files are gitignored, so the
# build parts skip when the data is absent (CI); validation always runs.
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); load_engine(root)

cfgs <- list.files(file.path(root, "config"), pattern = "\\.ya?ml$", full.names = TRUE)
cfgs <- cfgs[basename(cfgs) != "schema.yml"]                 # schema.yml documents fields, not a project
proj_cfgs <- Filter(function(p) !identical(basename(p), "example.yml"), cfgs)  # example.yml is a stub

test_that("there is at least the reference project and one other config to check", {
  expect_true(length(proj_cfgs) >= 2L)
  expect_true(any(basename(proj_cfgs) == "norway_nace.yml"))
})

for (p in proj_cfgs) {
  nm <- basename(p)
  test_that(sprintf("%s validates against the project schema", nm), {
    cfg <- load_config(path = p, root = root)
    expect_silent(validate_project(cfg))
  })

  test_that(sprintf("%s builds document text (default variant) and, with data, class text", nm), {
    cfg <- load_config(path = p, root = root)
    # document text works on synthetic role values (no data file needed)
    roles <- Filter(Negate(is.null), setNames(lapply(c("primary","secondary","name"),
               function(r) proj_role_col(cfg, r)), c("primary","secondary","name")))
    vals <- lapply(roles, function(x) c("alpha beta", "GAMMA", NA))
    txt <- proj_doc_text(cfg, vals, cfg$text$default_variant)
    expect_length(txt, 3L); expect_type(txt, "character")

    # class text needs the training file; skip when the (gitignored) data is absent
    train <- proj_path(root, cfg$paths$train %||% cfg$paths$data %||% "")
    skip_if_not(nzchar(train) && file.exists(train), "project data absent (gitignored / CI)")
    if (proj_classification_source(cfg) == "none") {
      expect_true(TRUE)                                       # no class texts for source=none
    } else {
      ct <- build_class_text(cfg, train_path = train, out_path = tempfile(fileext = ".parquet"))
      expect_true(nrow(ct$class_text) >= 1L)
      key <- proj_default_variant_key(cfg)
      expect_true(paste0("text_", key) %in% names(ct$class_text))
      expect_true(paste0("text_", key) %in% names(ct$class_codes))
    }
  })
}
