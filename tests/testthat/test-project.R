# Tests for the project abstraction (task 08): validate_project() accepts a well-formed project and
# rejects the common mistakes, including the YAML boolean trap where an unquoted `no` language code
# parses as FALSE.
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "project.R"))

good <- function() list(
  data = list(id_col = "id", label_col = "code", text_roles = list(primary = "t", secondary = "d")),
  labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2), exclude_codes = list("00")),
  classification = list(source = "from_data",
    from_data = list(code_col = "code", title_variants = list(list(key = "a", title_col = "ta")))),
  language = list(code = "nb", stemmer = list(snowball = "norwegian"), stopwords = "no"),
  text = list(variants = list(v = list("primary", "secondary")), default_variant = "v"),
  run = list(seed = 1, dev_fraction = 0.1, subsample_target = 100),
  eval = list(topk = list(1, 5, 10)),
  paths = list(train = "train.parquet", test = "test.parquet"))

test_that("a well-formed project validates", {
  expect_silent(validate_project(good()))
  expect_identical(validate_project(good()), good())      # returns the cfg invisibly
})

test_that("a language code parsed as boolean (unquoted `no`) is rejected with a helpful message", {
  cfg <- good(); cfg$language$code <- FALSE                # what yaml gives for an unquoted `no`
  expect_error(validate_project(cfg), "language.code must be a quoted string")
})

test_that("stopwords parsed as boolean (unquoted `no`) is rejected", {
  cfg <- good(); cfg$language$stopwords <- FALSE
  expect_error(validate_project(cfg), "language.stopwords must be a quoted string")
  cfg2 <- good(); cfg2$language$stopwords_by_variant <- list(a = FALSE)
  expect_error(validate_project(cfg2), "stopwords_by_variant")
})

test_that("missing required sections are reported", {
  cfg <- good(); cfg$data <- NULL
  expect_error(validate_project(cfg), "data")
  cfg <- good(); cfg$labels$target_rule <- NULL
  expect_error(validate_project(cfg), "target_rule")
  cfg <- good(); cfg$text$default_variant <- "nope"
  expect_error(validate_project(cfg), "default_variant")
  cfg <- good(); cfg$classification$source <- "made_up"
  expect_error(validate_project(cfg), "classification.source")
})

test_that("the committed config/norway_nace.yml conforms to the schema", {
  skip_if_not(file.exists(file.path(root, "config", "norway_nace.yml")))
  cfg <- yaml::read_yaml(file.path(root, "config", "norway_nace.yml"))
  cfg$.root <- root
  expect_silent(validate_project(cfg))
})
