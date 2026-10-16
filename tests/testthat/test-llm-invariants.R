# Guard written BEFORE the provider layer (task 09 part C) touched anything: what must not change for the existing
# Ollama route. (1) the cache key function (golden value); (2) the request body/url/timeout bytes (golden file);
# (3) the real cache: all but one of the 10 000 cached text-enrichment calls are found under the key computed from
# prompt + config + text, i.e. a rerun is free and M2a needs 0 fresh calls; (4) a cache hit makes no HTTP request.
# If the provider layer changes any of these, this test fails - it guards the change instead of confirming it.
suppressMessages({library(testthat); library(httr2); library(jsonlite); library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
golden <- fromJSON(file.path(root, "tests", "fixtures", "ollama_request_golden.json"))
sys_g <- "SYS prompt"; user_g <- "USER text Æøå"

test_that("cache_key is unchanged (golden sha1 of the \\x1f-joined fields)", {
  expect_identical(cache_key("doc_enrich_v0.3", "qwen3:14b", 0, 1L, 2048L, FALSE, sys_g, user_g), golden$key)
  expect_identical(cache_key("doc_enrich_v0.3", "qwen3:14b", 0, 1L, 2048L, FALSE, sys_g, user_g),
                   digest::digest(paste("doc_enrich_v0.3", "qwen3:14b", 0, 1L, 2048L, FALSE, sys_g, user_g, sep = "\x1f"), algo = "sha1", serialize = FALSE))
  # every parameter is part of the key
  k0 <- golden$key
  expect_false(identical(cache_key("doc_enrich_v0.2", "qwen3:14b", 0, 1L, 2048L, FALSE, sys_g, user_g), k0))
  expect_false(identical(cache_key("doc_enrich_v0.3", "qwen3:8b", 0, 1L, 2048L, FALSE, sys_g, user_g), k0))
  expect_false(identical(cache_key("doc_enrich_v0.3", "qwen3:14b", 0, 2L, 2048L, FALSE, sys_g, user_g), k0))
})

test_that("the Ollama /api/chat request is byte-identical (url, JSON body incl. schema and options, timeout)", {
  req <- build_chat_request(sys_g, user_g, enrich_schema_v02(), "qwen3:14b", "http://localhost:11434/", 0, 1L, 2048L, FALSE, 120)
  expect_identical(req$url, golden$url)
  expect_identical(as.character(toJSON(req$body$data, auto_unbox = TRUE, digits = NA)), golden$body)
  expect_equal(req$options$timeout_ms, golden$timeout)
})

test_that("the response parser keeps its record shape (status, content, Ollama metrics)", {
  resp <- httr2::response_json(body = list(model = "qwen3:14b", message = list(content = "{\"a\":1}"), prompt_eval_count = 510L,
                                           eval_count = 211L, total_duration = 2682692600, eval_duration = 2639534000))
  r <- parse_chat_resp(resp, "qwen3:14b")
  expect_identical(names(r), c("status", "content", "metrics"))
  expect_identical(names(r$metrics), c("http_status", "model", "prompt_eval_count", "eval_count", "total_duration", "eval_duration"))
  expect_equal(r$metrics$prompt_eval_count, 510L); expect_identical(r$content, "{\"a\":1}")
})

test_that("the real cache serves the text enrichment: 9 999 of the 10 000 subsample documents are found (a rerun is free)", {
  skip_if_not(dir.exists(file.path(root, "cache", "llm")) && length(list.files(file.path(root, "cache", "llm"))) > 1000, "cache/llm not present")
  cfg <- yaml::yaml.load(paste(readLines(file.path(root, "config", "norway_nace.yml"), encoding = "UTF-8", warn = FALSE), collapse = "\n"))
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md")); L <- cfg$llm
  d <- as.data.table(read_parquet(file.path(root, "data", "processed", "doc_enrich_v0.3_subsample.parquet")))
  keys <- vapply(d$doc_text, function(t) cache_key(p$version, L$model, L$temperature, L$seed, L$num_ctx, isTRUE(L$think), p$system,
                                                   render_user(p$user, t)), "")
  have <- file.exists(file.path(root, "cache", "llm", paste0(keys, ".json")))
  expect_identical(p$version, "doc_enrich_v0.3")
  expect_equal(sum(have), 9999L)                       # the one miss is the record that was never cached (failed call), recorded at the time
  expect_equal(uniqueN(keys), 9379L)
})

test_that("a cache hit makes no HTTP request; a miss goes to the transport (mocked, never the network)", {
  skip_if_not(dir.exists(file.path(root, "cache", "llm")), "cache/llm not present")
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md"))
  txt <- "1. Salg, reparasjon og produksjon av seil og annet i tekstil til den maritime sektor. 2. Framleie/utleie av egne lokaler 3. Konsulentbistand innen seil og båtbransjen 4. Konsulentbistand om italiensk kultur og språk, bl.a. oversetter."
  calls <- 0L
  httr2::with_mocked_responses(function(req) { calls <<- calls + 1L; stop("network must not be touched on a cache hit") }, {
    rec <- enrich_document(txt, p, cache_dir = file.path(root, "cache", "llm"), model = "qwen3:14b", api_base = "http://localhost:11434",
                           temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE)
  })
  expect_true(isTRUE(rec$from_cache)); expect_equal(calls, 0L); expect_true(rec$valid_json)
  # a miss (fresh cache dir) does call the transport once
  tmp <- tempfile("cache"); dir.create(tmp); n <- 0L
  httr2::with_mocked_responses(function(req) { n <<- n + 1L
      httr2::response_json(body = list(model = "qwen3:14b", message = list(content = jsonlite::toJSON(list(main_activity = "a", normalised_text = "b", keywords = list("c"),
        ancillary = list(), input_language = "no"), auto_unbox = TRUE)), prompt_eval_count = 1L, eval_count = 1L)) }, {
    rec2 <- enrich_document(txt, p, cache_dir = tmp, model = "qwen3:14b", api_base = "http://localhost:11434", temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE)
  })
  expect_equal(n, 1L); expect_false(isTRUE(rec2$from_cache))
  expect_equal(length(list.files(tmp)), if (isTRUE(rec2$success)) 1L else 0L)
})
