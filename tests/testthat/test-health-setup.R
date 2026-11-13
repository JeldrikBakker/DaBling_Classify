# Task 10 part D: the data health check (flags with consequences, stored per data version), the Setup fixes (each
# writes a new, sealed split version with a diff; version 1 never changes), runs on such a version, the lock, the
# information-policy rule, and task item 18: the default path of screen 1 reproduces the canonical sealed splits.
suppressMessages({library(testthat); library(data.table); library(arrow)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

fx <- function() { p <- fixture_project(); p$cfg$project <- list(name = "fx"); p$cfg$.path <- file.path(p$root, "fx.yml"); p }
tree_hash <- function(d) { f <- sort(list.files(d, full.names = TRUE)); f <- f[!dir.exists(f)]; digest::digest(unname(tools::md5sum(f)), algo = "sha256") }
# the fixture repeats a few texts many times; give most records their own text so groups are small, as in real data
diversify <- function(p) for (f in c("train.parquet", "test.parquet")) { d <- as.data.table(read_parquet(file.path(p$root, f)))
  k <- seq_len(nrow(d)) %% 4L != 0L; d[k, company_activity := paste(company_activity, orgnr)]; write_parquet(d, file.path(p$root, f)) }

test_that("the health check writes flags with consequences, belongs to its data, and feeds the open-flag count", {
  p <- fx(); h <- health_run(p$cfg, p$root)
  ids <- vapply(h$flags, function(f) f$id, ""); lv <- vapply(h$flags, function(f) f$level, "")
  expect_true(all(c("empty", "duplicates", "overlap", "inconsistent", "language") %in% ids))
  expect_true(all(lv %in% c("red", "amber", "green", "grey")))
  expect_true(all(vapply(h$flags, function(f) startsWith(f$key, "health."), TRUE)))
  en <- names(i18n_table("en", root)); expect_true(all(c(paste0(unlist(lapply(h$flags, `[[`, "key"))), paste0(unlist(lapply(h$flags, `[[`, "key")), "_why")) %in% en))
  expect_false(is.null(health_read(p$cfg, p$root)))
  expect_equal(project_status(p$cfg, p$root)$flags, sum(lv %in% c("red", "amber")))
  c2 <- p$cfg; c2$data$text_roles$secondary <- NULL; expect_null(health_read(c2, p$root))         # another mapping: not this result
})

test_that("group-wise re-split: no normalised text in two sets; a new sealed version; version 1 untouched; a run works on it", {
  q <- fx(); for (f in c("train.parquet", "test.parquet")) { d <- as.data.table(read_parquet(file.path(q$root, f))); d[, company_activity := div2]; write_parquet(d, file.path(q$root, f)) }
  expect_error(setup_apply(q$cfg, q$root, "groupwise"), "too few distinct texts")       # fixture v2 has enough distinct texts: collapse them to force the refusal
  p <- fx(); n_test <- nrow(read_parquet(file.path(p$root, "test.parquet"))); diversify(p); v1 <- tree_hash(file.path(p$root, "splits"))
  r <- setup_apply(p$cfg, p$root, "groupwise")
  expect_identical(tree_hash(file.path(p$root, "splits")), v1)
  m <- r$manifest; expect_identical(m$layout, "pooled"); expect_equal(m$counts$train + m$counts$dev + m$counts$test, 601)
  P <- .setup_pool(p$cfg, p$root)
  tr <- c(read_parquet(file.path(r$dir, "train_ids.parquet"))$orgnr, read_parquet(file.path(r$dir, "dev_ids.parquet"))$orgnr)
  te <- read_parquet(file.path(r$dir, "test_ids.parquet"))$orgnr
  expect_length(intersect(P[orgnr %in% tr & blank == FALSE, key], P[orgnr %in% te & blank == FALSE, key]), 0L)
  expect_true(file.exists(file.path(r$dir, "diff.json"))); expect_equal(r$diff$sets$base$test, n_test)
  expect_error(setup_apply(p$cfg, p$root, "groupwise", name = r$name), "never overwritten")
  run <- run_benchmark(p$cfg, method_id = "M1_stem_maxcode", mode = "full", root = p$root, regression = TRUE, splits_version = r$name)
  expect_true(file.exists(file.path(run$run_dir, "summary.json")))
  sp <- splits_load(p$cfg, dir = r$dir, train_path = file.path(p$root, "train.parquet"), test_path = file.path(p$root, "test.parquet"))
  expect_equal(nrow(sp$test), m$counts$test)
  f <- file.path(r$dir, "dev_ids.parquet"); d <- as.data.table(read_parquet(f)); write_parquet(d[-1], f)
  expect_error(splits_load(p$cfg, dir = r$dir, train_path = file.path(p$root, "train.parquet"), test_path = file.path(p$root, "test.parquet")), "SPLITS INTEGRITY")
})

test_that("inconsistent texts leave test; the evaluation sample keeps a minimum per class with weights to the population", {
  p <- fx(); n_test <- nrow(read_parquet(file.path(p$root, "test.parquet"))); r <- setup_apply(p$cfg, p$root, c("inconsistent", "eval_sample"), list(min_per_class = 15L, eval_target = 60L))
  P <- .setup_pool(p$cfg, p$root); tr <- P[orgnr %in% c(read_parquet(file.path(r$dir, "train_ids.parquet"))$orgnr, read_parquet(file.path(r$dir, "dev_ids.parquet"))$orgnr)]
  amb <- tr[blank == FALSE, uniqueN(div2), by = key][V1 > 1L, key]
  te <- P[orgnr %in% read_parquet(file.path(r$dir, "test_ids.parquet"))$orgnr]
  expect_false(any(te$key %in% amb)); expect_equal(r$manifest$info$inconsistent_excluded, n_test - nrow(te)); expect_gt(r$manifest$info$inconsistent_excluded, 0)
  sub <- as.data.table(read_parquet(file.path(r$dir, "eval_subsample.parquet")))
  pop <- te[!div2 %in% "00", .N, by = div2]; got <- sub[, .N, by = div2]
  chk <- merge(pop, got, by = "div2", suffixes = c("_pop", "_sub")); expect_true(all(chk$N_sub >= pmin(chk$N_pop, 15L)))
  expect_equal(sum(sub$weight), sum(pop$N))
  run <- run_benchmark(p$cfg, method_id = "M0a_majority", mode = "full", root = p$root, regression = TRUE, splits_version = r$name)
  expect_true(file.exists(file.path(run$run_dir, "summary.json")))
})

test_that("temporal split needs a time column; with one, test is the recent part; reference overlap is excluded", {
  p <- fx(); expect_error(setup_apply(p$cfg, p$root, "temporal"), "time column")
  for (f in c("train.parquet", "test.parquet")) { d <- as.data.table(read_parquet(file.path(p$root, f)))
    set.seed(nchar(f)); d[, reg := format(as.Date("2015-01-01") + sample.int(3650, .N, replace = TRUE))]; write_parquet(d, file.path(p$root, f)) }
  cfg <- p$cfg; cfg$data$time_col <- "reg"
  expect_error(setup_apply(cfg, p$root, c("temporal", "groupwise")), "either")
  r <- setup_apply(cfg, p$root, "temporal", list(cutoff = "2022-01-01"))
  P <- .setup_pool(cfg, p$root); te <- P[orgnr %in% read_parquet(file.path(r$dir, "test_ids.parquet"))$orgnr]
  expect_true(all(as.Date(te$time) >= as.Date("2022-01-01"))); expect_identical(r$manifest$info$cutoff, "2022-01-01")
  ref <- as.data.table(read_parquet(file.path(p$root, "test.parquet")))[1:30][, orgnr := paste0("R", orgnr)]
  write_parquet(ref, file.path(p$root, "ref.parquet"))
  cfg2 <- p$cfg; cfg2$files <- c(intake_files(cfg2), list(list(path = "ref.parquet", role = "reference", period = "2019", code_version = "x")))
  r2 <- setup_apply(cfg2, p$root, "reference_exclude")
  expect_gt(r2$manifest$info$reference_excluded, 0); expect_true(file.exists(file.path(r2$dir, "reference_exclude_ids.parquet")))
})

test_that("lock: a fresh project gets its canonical splits; the lock records the version and the test hash; policy rule", {
  p <- fx(); unlink(file.path(p$root, "splits"), recursive = TRUE)
  c2 <- setup_lock(p$cfg, p$root)
  expect_true(c2$setup$locked); expect_identical(c2$setup$splits_version, "v1"); expect_equal(nchar(c2$setup$test_sha256), 64L)
  expect_true(file.exists(file.path(p$root, "splits", "manifest.json"))); expect_silent(validate_project(c2))
  c3 <- p$cfg; c3$labels$target_rule <- list(kind = "as_is")                     # another target level: version 1 no longer matches
  expect_error(setup_lock(c3, p$root), "SPLITS INTEGRITY")
  c4 <- p$cfg; c4$policy <- list(information = "research"); c4$text$variants$with_name <- list("primary", "name"); c4$text$default_variant <- "with_name"
  expect_error(validate_project(c4), "research"); c4$policy$information <- "production"; expect_silent(validate_project(c4))
})

test_that("task item 18: the default path of screen 1 reproduces the canonical sealed splits (fixture, Norway, ESCO)", {
  p <- fx(); expect_true(all(setup_reproduce_canonical(p$cfg, p$root)$identical))
  for (cf in c("norway_nace", "esco_isco")) {
    cfg <- load_config(path = file.path(root, "config", paste0(cf, ".yml")), root = root)
    if (!file.exists(proj_path(root, cfg$paths$train)) || !file.exists(file.path(root, cfg$paths$splits %||% "splits", "manifest.json"))) next
    r <- setup_reproduce_canonical(cfg, root)
    expect_true(all(r$identical), info = paste(cf, paste(r$part[!r$identical], collapse = ", ")))
  }
})

test_that("the Setup screen proposes the fixes of the health result and Next locks the setup", {
  p <- fx(); health_run(p$cfg, p$root); cfg <- p$cfg; cfg$files <- NULL
  pth <- intake_save_config(c(cfg, list()), "fx", root = p$root); ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  nx <- shiny::reactiveVal(NULL); went <- NULL
  shiny::testServer(setup_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en",
                                              next_trigger = nx, goto = function(s) went <<- s), {
    session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "Fix what the health check found"); expect_match(h, "Re-split group-wise"); expect_match(h, "applied")
    expect_match(h, "Locked test set"); expect_match(h, "Information policy")
    nx(1); session$flushReact()
    expect_true(isTRUE(load_config(path = pth, root = p$root)$setup$locked)); expect_identical(went, "enrich")
  })
})

test_that("showing the Setup screen with its defaults never writes the project config", {
  p <- fx(); health_run(p$cfg, p$root); cfg <- p$cfg; cfg$files <- NULL
  pth <- intake_save_config(c(cfg, list()), "fx", root = p$root); h0 <- tools::md5sum(pth); ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(setup_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en"), {
    session$flushReact()
    session$setInputs(levels_used = "target_only", exclude = "00", boot_B = p$cfg$bootstrap$B, calib = "isotonic", ru_lookup = FALSE, ru_pool = FALSE,
                      ru_extra = FALSE, policy = "research", es_min = 200L, es_target = p$cfg$run$subsample_target, version = "v1", target_level = "division")
    session$flushReact()
    expect_identical(unname(tools::md5sum(pth)), unname(h0))
  })
})
