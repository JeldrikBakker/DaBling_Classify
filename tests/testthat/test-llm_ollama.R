# Offline unit tests for R/llm_ollama.R (no network).
# Run with: Rscript -e 'testthat::test_dir("tests/testthat")'

root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "llm_ollama.R"))

test_that("normalize_api_base strips trailing slashes and trims (from dabling contract)", {
  expect_equal(normalize_api_base("http://localhost:11434/"), "http://localhost:11434")
  expect_equal(normalize_api_base("http://localhost:11434///"), "http://localhost:11434")
  expect_equal(normalize_api_base("  http://localhost:11434/  "), "http://localhost:11434")
  expect_error(normalize_api_base(""), "leeg")
  expect_error(normalize_api_base(NULL), "leeg")
})

test_that("ollama_chat_url targets the native /api/chat endpoint", {
  expect_equal(ollama_chat_url("http://localhost:11434/"), "http://localhost:11434/api/chat")
})

test_that("parse_json_lenient handles fenced and embedded JSON", {
  expect_equal(parse_json_lenient('{"a":1}')$a, 1)
  expect_equal(parse_json_lenient("```json\n{\"a\":2}\n```")$a, 2)
  expect_equal(parse_json_lenient("noise {\"a\":3} tail")$a, 3)
  expect_null(parse_json_lenient("not json at all"))
})

test_that("is_valid_enrichment enforces the field contract", {
  ok <- list(normalised_text = "x", keywords = c("a","b"), input_language = "no")
  expect_true(is_valid_enrichment(ok))
  expect_false(is_valid_enrichment(list(normalised_text = "", keywords = "a", input_language = "no")))
  expect_false(is_valid_enrichment(list(normalised_text = "x", keywords = list(), input_language = "no")))
  expect_false(is_valid_enrichment(list(normalised_text = "x", keywords = "a")))
})

test_that("cache_key is deterministic and parameter-sensitive", {
  k1 <- cache_key("v0.1","qwen3:14b",0,1L,8192L,FALSE,"sys","usr")
  k2 <- cache_key("v0.1","qwen3:14b",0,1L,8192L,FALSE,"sys","usr")
  k3 <- cache_key("v0.1","qwen3:14b",0,2L,8192L,FALSE,"sys","usr")  # different seed
  expect_identical(k1, k2)
  expect_false(identical(k1, k3))
})

test_that("cache put/get round-trips a record", {
  d <- file.path(tempdir(), paste0("llmcache_", as.integer(runif(1,1,1e6))))
  key <- "abc123"
  obj <- list(success = TRUE, parsed = list(normalised_text = "x", keywords = c("a"), input_language = "no"))
  cache_put(d, key, obj)
  got <- cache_get(d, key)
  expect_equal(got$parsed$normalised_text, "x")
  expect_null(cache_get(d, "missing"))
})

test_that("guard_context passes for normal inputs and errors when over num_ctx", {
  expect_silent(guard_context(strrep("a ", 200), strrep("b ", 200), num_ctx = 2048L))
  expect_error(guard_context(strrep("a ", 3000), strrep("b ", 3000), num_ctx = 2048L),
               "Context guard")
})

test_that("load_prompt splits system/user and render_user substitutes {text}", {
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.1.md"))
  expect_true(grepl("normalisation assistant", p$system))
  expect_true(grepl("Norwegian Bokm", p$system))
  expect_false(grepl("\\{language\\}", p$system))   # already resolved
  expect_equal(render_user("Business description:\n{text}", "ABC"), "Business description:\nABC")
})
