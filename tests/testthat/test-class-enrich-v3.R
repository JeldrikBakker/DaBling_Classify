# task 13 part 0: class enrichment v0.3 through the provider layer (offline: a fake chat function, no network)
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

.ce_fake <- function(pcfg, mode = "ok", fp = "fp_test") {
  n <- 0L
  f <- function(s, u, sc) { n <<- n + 1L
    nb <- unlist(sc$properties$excluded$items$properties$code$enum)
    code <- sub("^Code: (\\S+).*", "\\1", strsplit(u, "\n")[[1]][1])
    ex <- switch(mode, ok = list(list(text = paste("work of", nb[1]), code = nb[1])), none = list(), outside = list(list(text = "something", code = "XXXX")))
    if (mode == "http") return(llm_record(pcfg, 404L, "", error = "The model has been deprecated"))
    body <- list(keywords = c(paste("kw", code), "second term"), typical_descriptions = c("We grow things in the field.", "We run a small farm.", "We sell what we grow."), excluded = ex)
    llm_record(pcfg, 200L, as.character(jsonlite::toJSON(body, auto_unbox = TRUE)), model_id = "fake-model", fingerprint = fp, prompt_tokens = 100L, completion_tokens = 40L, duration_s = 0.01) }
  list(chat = f, n = function() n)
}
.ce_setup <- function() {
  p <- fixture_project(); cfg <- p$cfg; cfg$classification$name <- "TESTCLASS"; cfg$classification$domain <- "units"
  cfg$language <- modifyList(cfg$language %||% list(), list(code = "en", prompt_language = "English"))
  cfg$llm <- modifyList(cfg$llm, list(provider = "openai", model = "fake-model", seed = 1L, price_per_mtok = list(input = 0.15, output = 0.6)))
  list(p = p, cfg = cfg, pcfg = llm_resolve(cfg))
}

test_that("v0.3 plan: one prompt per code, neighbours from the class (or the parent prefix), no placeholder left, 0 calls", {
  s <- .ce_setup(); uc <- class_enrich_v3_inputs(s$cfg, s$p$root)
  expect_false(any(proj_non_class(s$cfg, uc$code)))
  nb <- class_enrich_v3_neighbours(uc)
  for (i in seq_len(nrow(uc))) { expect_false(uc$code[i] %in% nb[[i]]$code); expect_lte(nrow(nb[[i]]), CLASS_ENRICH_V3_NEIGHBOURS$max) }
  # a class with fewer than 3 other codes takes the parent prefix's codes
  x <- data.table(code = c("1111", "1112", "1211", "1311", "1312", "1313", "1314"), div = c("11", "11", "12", "13", "13", "13", "13"), code_title = letters[1:7])
  n2 <- class_enrich_v3_neighbours(x)
  expect_setequal(n2[[1]]$code, c("1112", "1211", "1311", "1312", "1313", "1314"))      # 1 sibling < 3: prefix "1"
  expect_setequal(n2[[4]]$code, c("1312", "1313", "1314"))                               # 3 siblings: the class only
  pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, uc, cache_dir = tempfile("ce"))
  expect_equal(nrow(pl), nrow(uc)); expect_false(any(pl$cached))
  expect_false(any(grepl("\\{[a-z_]+\\}", c(pl$system[1], pl$user))))
  expect_true(grepl("English", pl$system[1], fixed = TRUE)); expect_true(grepl("TESTCLASS", pl$system[1], fixed = TRUE))
  expect_true(all(grepl("Neighbouring codes:\n- ", pl$user, fixed = TRUE)))
  e <- class_enrich_v3_estimate(pl, s$pcfg); expect_equal(e$calls, nrow(pl)); expect_gt(e$tokens_in, 0); expect_gt(e$cost_usd, 0)
})

test_that("v0.3 run: valid answers stored, a cached rerun makes 0 calls and gives the same table; fingerprints and tokens per call", {
  s <- .ce_setup(); cd <- tempfile("ce"); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd); fk <- .ce_fake(s$pcfg)
  r <- class_enrich_v3_run(s$cfg, s$p$root, pl, max_calls = 100L, s$pcfg, chat = fk$chat, cache_dir = cd)
  expect_equal(fk$n(), nrow(pl)); expect_equal(r$cost$calls, nrow(pl)); expect_equal(r$cost$failures, 0L)
  expect_equal(r$cost$prompt_tokens, 100 * nrow(pl)); expect_equal(r$cost$completion_tokens, 40 * nrow(pl))
  expect_equal(r$cost$fingerprints$distinct, 1L); expect_equal(r$cost$fingerprints$answers, nrow(pl))
  expect_true(all(r$result$valid_json)); expect_true(all(r$result$n_excluded >= 1L)); expect_true(all(nzchar(r$result$excluded_codes_text)))
  expect_true(all(r$result$excluded_codes_text %in% unlist(pl$neighbours)))
  fk2 <- .ce_fake(s$pcfg); r2 <- class_enrich_v3_run(s$cfg, s$p$root, class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd), 100L, s$pcfg, chat = fk2$chat, cache_dir = cd)
  expect_equal(fk2$n(), 0L); expect_equal(r2$cost$calls, 0L); expect_equal(r2$cost$cache_share, 1)
  cols <- c("code", "keywords_text", "typical_descriptions_text", "excluded_text", "excluded_codes_text", "n_keywords", "n_excluded")
  expect_identical(r2$result[, ..cols], r$result[, ..cols])
  expect_equal(r2$cost$fingerprints$distinct, 1L)                                    # cached answers keep their fingerprint
  expect_true(all(c("lang_typical", "lang_keywords", "lang_ok") %in% names(r$result)))
})

test_that("v0.3 run: no exclusion or a code outside the neighbours is INVALID (counted, empty texts, not cached); budget; fail fast on HTTP", {
  s <- .ce_setup()
  for (m in c("none", "outside")) { cd <- tempfile("ce"); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd)
    r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 100L, s$pcfg, chat = .ce_fake(s$pcfg, m)$chat, cache_dir = cd)
    expect_equal(r$cost$failures, nrow(pl)); expect_true(all(r$result$status == "invalid")); expect_true(all(r$result$keywords_text == ""))
    expect_equal(length(list.files(cd)), 0L); expect_true(all(grepl(if (m == "none") "no exclusion" else "outside", r$invalid$invalid))) }
  cd <- tempfile("ce"); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd)
  r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 2L, s$pcfg, chat = .ce_fake(s$pcfg)$chat, cache_dir = cd)
  expect_equal(r$cost$calls, 2L); expect_equal(r$cost$not_called_budget, nrow(pl) - 2L)
  lf <- tempfile(fileext = ".jsonl"); r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 100L, s$pcfg, chat = .ce_fake(s$pcfg, "none")$chat, cache_dir = tempfile("ce"), log_file = lf)
  lg <- lapply(readLines(lf), jsonlite::fromJSON); expect_length(lg, nrow(pl))                 # every fresh call logged, the invalid ones too
  expect_true(all(vapply(lg, function(x) identical(x$invalid, "no exclusion") && identical(x$fingerprint, "fp_test"), TRUE)))
  fk <- .ce_fake(s$pcfg, "http"); r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 100L, s$pcfg, chat = fk$chat, cache_dir = tempfile("ce"))
  expect_equal(fk$n(), 1L); expect_match(r$cost$aborted, "HTTP 404"); expect_equal(r$cost$not_called_aborted, nrow(pl) - 1L)
})

test_that("v0.3: refused for a project that does not allow an external provider (before any request)", {
  s <- .ce_setup(); cfg <- s$cfg; cfg$llm$external_allowed <- FALSE; pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = tempfile("ce")); fk <- .ce_fake(s$pcfg)
  expect_error(class_enrich_v3_run(cfg, s$p$root, pl, 10L, llm_resolve(cfg), chat = fk$chat, cache_dir = tempfile("ce")), "External LLM provider refused")
  expect_equal(fk$n(), 0L)
})

test_that("v0.3 output becomes the llm layers (keywords, typical, neighbour map) with the enrichment's model and prompt as source", {
  s <- .ce_setup(); cd <- tempfile("ce"); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd)
  r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 100L, s$pcfg, chat = .ce_fake(s$pcfg)$chat, cache_dir = cd)
  f <- file.path(s$p$root, "class_enrich_v0.3.parquet"); arrow::write_parquet(r$result, f)
  cfg <- s$cfg; cfg$paths$class_enrich <- "class_enrich_v0.3.parquet"; cfg$classification$enrich_model <- "openai:fake-model"; cfg$classification$enrich_prompt <- CLASS_ENRICH_V3
  L <- layers_build(cfg, s$p$root, build_class_text(cfg, train_path = file.path(s$p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet")))
  expect_true(all(c("llm_keywords", "llm_typical", "llm_neighbours") %in% names(L)))
  expect_false("llm_excluded" %in% names(L))                                   # part 0b: the exclusion texts are not used
  expect_identical(L$llm_keywords$source$model, "openai:fake-model"); expect_identical(L$llm_keywords$source$prompt, "class_enrich_v0.3")
  k <- L$llm_keywords$content[code %in% r$result$code]; expect_true(all(grepl("^kw ", k$text)))
  nm <- L$llm_neighbours; expect_identical(nm$kind, "neighbour_map"); expect_false(anyDuplicated(nm$content$code) > 0L)
  expect_identical(nm$content$text[match(r$result$code, nm$content$code)], r$result$excluded_codes_text)   # codes only, no text
  # never class text; the map is read only through the seen lock
  cfg$.layers <- L; L$titles.en$seen <- TRUE
  expect_error(layer_compose(cfg, list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_neighbours")), layers = c(L, list(titles.en = within(L[[1]], seen <- TRUE)))), "LAYER")
  expect_error(layer_neighbour_map(cfg, L), "LAYER LOCK")
  L$llm_neighbours$seen <- TRUE; pr <- layer_neighbour_map(cfg, L)
  expect_true(all(c("code", "neighbour", "class", "neighbour_class") %in% names(pr))); expect_false(any(pr$code == pr$neighbour))
  expect_true(all(pr$neighbour %in% nm$content$code)); expect_gt(nrow(pr), 0L)
  ins <- layer_inspect(cfg, nm, L); expect_equal(ins$checks$unknown_codes, 0L); expect_equal(ins$checks$self_references, 0L)
  expect_true(all(c("pairs", "symmetric_share", "same_class_share", "neighbours_per_code") %in% names(ins$checks))); expect_equal(nrow(ins$examples), min(20L, nrow(nm$content)))
})

test_that("v0.4 (defined, not run): no number in the keyword instruction; exclusions are codes only, zero or more, restricted to the neighbours", {
  s <- .ce_setup(); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = tempfile("ce"), prompt = CLASS_ENRICH_V4)
  expect_identical(attr(pl, "prompt_id"), "class_enrich_v0.4")
  kw_line <- grep('"keywords":', strsplit(pl$system[1], "\n")[[1]], value = TRUE, fixed = TRUE)
  expect_length(kw_line, 1L); expect_false(grepl("[0-9]", kw_line)); expect_true(grepl("run out", kw_line, fixed = TRUE))
  pl3 <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = tempfile("ce")); expect_false(any(pl$ckey %in% pl3$ckey))   # its own cache keys
  sc <- class_enrich_v3_schema(c("a", "b"), CLASS_ENRICH_V4); expect_identical(sc$properties$excluded$items$type, "string")
  ok <- list(keywords = list("x"), typical_descriptions = list("y"))
  expect_true(is.na(.class_enrich_v3_valid(c(ok, list(excluded = list())), c("a", "b"), CLASS_ENRICH_V4)))          # empty allowed
  expect_true(is.na(.class_enrich_v3_valid(c(ok, list(excluded = list("a"))), c("a", "b"), CLASS_ENRICH_V4)))
  expect_match(.class_enrich_v3_valid(c(ok, list(excluded = list("z"))), c("a", "b"), CLASS_ENRICH_V4), "outside")
  expect_identical(.class_enrich_v3_valid(c(ok, list(excluded = list())), c("a", "b")), "no exclusion")                # v0.3 unchanged
  n <- 0L; fk <- function(sy, u, scm) { n <<- n + 1L; nb <- unlist(scm$properties$excluded$items$enum)
    llm_record(s$pcfg, 200L, as.character(jsonlite::toJSON(list(keywords = c("k1", "k2"), typical_descriptions = c("a.", "b.", "c."), excluded = if (n %% 2L) list() else list(nb[1])), auto_unbox = TRUE)),
               model_id = "fake-model", fingerprint = "fp", prompt_tokens = 10L, completion_tokens = 5L, duration_s = 0) }
  cd <- tempfile("ce"); pl <- class_enrich_v3_plan(s$cfg, s$p$root, s$pcfg, cache_dir = cd, prompt = CLASS_ENRICH_V4)
  r <- class_enrich_v3_run(s$cfg, s$p$root, pl, 100L, s$pcfg, chat = fk, cache_dir = cd)
  expect_equal(r$cost$failures, 0L); expect_identical(r$cost$prompt, "class_enrich_v0.4"); expect_true(all(r$result$excluded_text == ""))
  expect_true(all(r$result$excluded_codes_text[r$result$n_excluded > 0L] %in% unlist(pl$neighbours)))
})
