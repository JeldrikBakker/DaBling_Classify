# Task 13 part D3: user-added methods (plugins) in methods/ -- the R and the Python template validate on the fixture, are
# registered (method + design building block) and run through the harness and in designs; invalid plugins show their
# reason and are not registered; without Python a Python plugin is "not available"; the validation is cached by hash;
# "Add method" copies and validates, never overwriting.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); CTX <- suppressWarnings(design_ctx_dev(P$cfg, P$root))
tmp_methods <- function(files = character()) { d <- tempfile("methods"); dir.create(d); for (f in files) file.copy(file.path(root, "methods", f), d); d }

test_that("the R template validates on the fixture, is registered as a method and a building block, and runs through the harness and in a design", {
  st <- plugins_load(root, tmp_methods("TEMPLATE_method.R")); expect_identical(st$state, "valid"); expect_identical(st$method, "plugin_template_nb_r")
  m <- get_method("plugin_template_nb_r"); expect_identical(m$plugin$lang, "R"); expect_true("data.table" %in% m$declares$packages)
  expect_true("plugin_template_nb_r" %in% available_methods()$id)                                     # the picker
  expect_identical(DESIGN_BLOCKS$template_nb_r$method, "plugin_template_nb_r"); expect_true(design_parse_row("template_nb_r")$ok)
  x <- design_exec_row(design_parse_row("template_nb_r + logreg -> vote"), CTX); expect_setequal(unique(x$pred$doc_id), CTX$docs$doc_id)
  r <- run_benchmark(P$cfg, method_id = "plugin_template_nb_r", mode = "full", root = P$root, promote = "test: a plugin through the harness")
  expect_true(file.exists(file.path(r$run_dir, "eval_metrics.json")))
})

test_that("the Python template validates through reticulate (or is 'not available' without Python, never an error)", {
  st <- plugins_load(root, tmp_methods("TEMPLATE_method.py"))
  if (grepl("^not available", st$state)) { expect_match(st$state, "not available: "); skip("no Python for the plugin test") }
  expect_identical(st$state, "valid"); expect_identical(get_method("plugin_template_nb_py")$plugin$lang, "Python")
  x <- design_exec_row(design_parse_row("template_nb_py"), CTX); expect_setequal(unique(x$pred$doc_id), CTX$docs$doc_id)
  validate_contract(x$pred, unique(CTX$core$label))
  expect_equal(st$fixture_top1, plugins_load(root, tmp_methods("TEMPLATE_method.R"))$fixture_top1)        # same algorithm, same fixture answer
  # without Python: "not available"
  real <- .plugin_python; assign(".plugin_python", function(root) list(ok = FALSE, reason = "no Python (test)"), envir = globalenv()); on.exit(assign(".plugin_python", real, envir = globalenv()))
  st2 <- plugins_load(root, tmp_methods("TEMPLATE_method.py")); expect_identical(st2$state, "not available: no Python (test)")
})

test_that("invalid plugins show their reason and are not registered", {
  d <- tempfile("bad"); dir.create(d); tpl <- readLines(file.path(root, "methods", "TEMPLATE_method.R"))
  writeLines(sub('id = "template_nb_r"', 'id = "bad_fields"', grep("needs_labels = TRUE,", tpl, value = TRUE, invert = TRUE)), file.path(d, "a_missing_field.R"))
  writeLines(sub('id = "template_nb_r"', 'id = "bad_rank"', sub("rank = seq_along\\(o\\)", "rank = rev(seq_along(o))", tpl)), file.path(d, "b_contract.R"))
  writeLines(sub('id = "template_nb_r"', 'id = "bad_pkg"', sub('packages = c\\("data.table"\\)', 'packages = c("data.table", "nonexistentpkg123")', tpl)), file.path(d, "c_package.R"))
  writeLines(sub('id = "template_nb_r"', 'id = "9 bad id"', tpl), file.path(d, "d_id.R")); writeLines("x <- 1", file.path(d, "e_noplugin.R"))
  st <- plugins_load(root, d)[order(file)]
  expect_match(st[file == "a_missing_field.R"]$state, "invalid: missing field\\(s\\): needs_labels")
  expect_match(st[file == "b_contract.R"]$state, "invalid: contract: rank/score violation")
  expect_match(st[file == "c_package.R"]$state, "invalid: declared R package\\(s\\) not installed: nonexistentpkg123")
  expect_match(st[file == "d_id.R"]$state, "invalid: id must be letters"); expect_match(st[file == "e_noplugin.R"]$state, "invalid: the file does not define `plugin")
  expect_false(any(c("plugin_bad_rank", "plugin_bad_pkg") %in% ls(method_registry)))
})

test_that("validation is cached by the file's hash; a changed file is validated again; Add method never overwrites", {
  d <- tmp_methods("TEMPLATE_method.R"); plugins_load(root, d); c1 <- jsonlite::read_json(file.path(d, ".validation.json"))
  expect_identical(c1$TEMPLATE_method.R$state, "valid"); expect_match(c1$TEMPLATE_method.R$sha256, "^[0-9a-f]{64}$")
  x <- readLines(file.path(d, "TEMPLATE_method.R")); writeLines(sub("rank = seq_along\\(o\\)", "rank = rev(seq_along(o))", x), file.path(d, "TEMPLATE_method.R"))
  expect_match(plugins_load(root, d)$state, "invalid: contract")
  d2 <- tempfile("m2"); dir.create(d2); src <- file.path(root, "methods", "TEMPLATE_method.R")
  a <- plugin_add(src, root, d2); expect_identical(a$state, "valid"); expect_true(file.exists(file.path(d2, "TEMPLATE_method.R")))
  expect_error(plugin_add(src, root, d2), "never overwritten"); expect_error(plugin_add(tempfile(fileext = ".txt"), root, d2), "an .R or a .py file")
})

test_that("the templates handle a class whose training texts have no words (found on ESCO, invisible on the fixture)", {
  plugins_load(root, tmp_methods("TEMPLATE_method.R")); m <- get_method("plugin_template_nb_r")
  tr <- data.table(doc_id = sprintf("t%d", 1:6), text = c("bakeri brød", "bakeri kaker", "frisør hår", "frisør klipp", "", "  "))
  mod <- m$fit(tr, c("10", "10", "96", "96", "63", "63"), NULL, list())
  p <- m$predict(mod, data.table(doc_id = c("a", "b"), text = c("bakeri brød", "frisør hår")), 3L)
  expect_identical(p[rank == 1]$code, c("10", "96")); validate_contract(p, c("10", "96", "63"))
})

test_that("validation edge cases: a class without words must not win; a text without known words must be answered", {
  st <- plugins_load(root, tmp_methods(c("TEMPLATE_method.R", "TEMPLATE_method.py")))
  expect_true(all(st$state %in% "valid" | grepl("^not available", st$state)))                     # both templates pass
  d <- tempfile("edge"); dir.create(d); tpl <- readLines(file.path(root, "methods", "TEMPLATE_method.R"))
  bug <- sub('n <- model\\$tot\\$n\\[match\\(k, model\\$tot\\$code\\)\\]; if \\(is.na\\(n\\)\\) n <- 0', 'n <- model$tot[code == k]$n', tpl)   # the ESCO bug, reintroduced
  expect_false(identical(bug, tpl)); writeLines(sub('id = "template_nb_r"', 'id = "buggy_nb"', bug), file.path(d, "buggy.R"))
  noans <- sub('data.table::data.table\\(doc_id = docs\\$doc_id\\[i\\]', 'if (!length(words)) return(NULL); data.table::data.table(doc_id = docs$doc_id[i]', tpl)
  writeLines(sub('id = "template_nb_r"', 'id = "skips_empty"', noans), file.path(d, "skips.R"))
  s2 <- plugins_load(root, d)[order(file)]
  expect_match(s2[file == "buggy.R"]$state, "invalid: edge case: a class without words wins")
  expect_match(s2[file == "skips.R"]$state, "invalid: edge case: a text without known words was not answered")
})

test_that("a cached validation of an older version of the checks is re-checked", {
  d <- tmp_methods("TEMPLATE_method.R"); plugins_load(root, d); cf <- file.path(d, ".validation.json"); c1 <- jsonlite::read_json(cf)
  expect_equal(c1$TEMPLATE_method.R$checks, PLUGIN_VALIDATION_VERSION)
  c1$TEMPLATE_method.R$checks <- 1L; c1$TEMPLATE_method.R$fixture_top1 <- -1; jsonlite::write_json(c1, cf, auto_unbox = TRUE)
  expect_true(plugins_load(root, d)$fixture_top1 >= 0)                                            # validated again, not read from the old cache
})
