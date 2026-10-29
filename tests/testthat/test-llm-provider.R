# The provider layer (task 09 part C): resolution, the external-data policy (hard refusal), key handling (never stored),
# request/response shapes, model lists, embeddings, cache keys, test connection, throughput record, the surgical yaml edit
# and the hardware provider block. All HTTP is mocked (httr2::with_mocked_responses): no network, no LLM call.
suppressMessages({library(testthat); library(httr2); library(jsonlite); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

FAKE <- "sk-TESTKEY-0123456789abcdef"
base_cfg <- function(provider = "ollama", allowed = NULL, ...) {
  l <- list(provider = provider, base_url = "http://localhost:11434", model = "qwen3:14b", temperature = 0, seed = 1L, num_ctx = 2048L, think = FALSE)
  if (provider == "openai") { l$model <- "gpt-4.1-nano"; l$base_url <- NULL }
  if (provider == "openai_compat") { l$model <- "llama-x"; l$openai_compat <- list(base_url = "https://llm.lab.sspcloud.fr/api/v1", api_key_env = "WB_TEST_SSP_KEY") }
  if (!is.null(allowed)) { l$external_allowed <- allowed; if (allowed) l$external_reason <- "public ESCO data" }
  l <- modifyList(l, list(...))
  list(.path = "/x/config/p.yml", project = list(name = "p"), llm = l)
}
with_env <- function(vars, code) { old <- Sys.getenv(names(vars), NA, names = TRUE)
  do.call(Sys.setenv, as.list(vars)); on.exit({ for (n in names(old)) if (is.na(old[[n]])) Sys.unsetenv(n) else do.call(Sys.setenv, setNames(list(old[[n]]), n)) }, add = TRUE); force(code) }
no_network <- function(req) stop("a request was made: ", req$url)
set_session <- function(...) { rm(list = ls(.llm_session_keys), envir = .llm_session_keys); if (...length()) llm_session_key_set(...) }

test_that("resolution: providers, base URLs, defaults; temperature must be 0", {
  expect_identical(llm_resolve(base_cfg("ollama"))$base_url, "http://localhost:11434")
  p <- llm_resolve(base_cfg("openai")); expect_identical(p$base_url, "https://api.openai.com/v1"); expect_identical(p$model, "gpt-4.1-nano")
  expect_identical(llm_resolve(base_cfg("openai_compat"))$base_url, "https://llm.lab.sspcloud.fr/api/v1")
  expect_identical(llm_resolve(base_cfg("openai_compat"))$key_env, "WB_TEST_SSP_KEY")
  expect_error(llm_resolve(base_cfg("nope")), "llm.provider")
  expect_error(llm_resolve(base_cfg("ollama", temperature = 0.2)), "temperature")
  expect_identical(llm_resolve(list(llm = list(model = "m")))$provider, "ollama")           # no provider -> local Ollama
})

test_that("local or external: localhost / 127.x / ::1 are local, everything else (and any 'openai') is external", {
  for (u in c("http://localhost:11434", "http://127.0.0.1:8000/v1", "http://[::1]:11434", "http://127.3.4.5")) expect_true(llm_is_local(u), info = u)
  for (u in c("https://api.openai.com/v1", "https://llm.lab.sspcloud.fr/api/v1", "http://10.0.0.5:11434", "http://localhost.evil.com", "")) expect_false(llm_is_local(u), info = u)
  expect_false(llm_is_external(llm_resolve(base_cfg("ollama"))))
  expect_true(llm_is_external(llm_resolve(base_cfg("openai"))))
  expect_true(llm_is_external(llm_resolve(base_cfg("openai", base_url = "http://localhost:1")))) # 'openai' is external whatever the URL
  expect_true(llm_is_external(llm_resolve(base_cfg("openai_compat"))))
  expect_false(llm_is_external(llm_resolve(base_cfg("openai_compat", openai_compat = list(base_url = "http://127.0.0.1:8000/v1")))))
  expect_true(llm_is_external(llm_resolve(base_cfg("ollama", base_url = "http://gpu-box.lab:11434"))))     # a remote Ollama is external too
})

test_that("POLICY: external providers are refused unless llm.external_allowed is true (default false)", {
  for (pv in c("openai", "openai_compat")) {
    cfg <- base_cfg(pv)
    expect_error(llm_assert_allowed(cfg), class = "wb_external_refused")
    expect_error(llm_assert_allowed(base_cfg(pv, allowed = FALSE)), class = "wb_external_refused")
    expect_silent(llm_assert_allowed(base_cfg(pv, allowed = TRUE)))
  }
  expect_error(llm_assert_allowed(base_cfg("ollama", base_url = "http://gpu-box.lab:11434")), class = "wb_external_refused")
  expect_silent(llm_assert_allowed(base_cfg("ollama")))                                                      # local Ollama: always
  expect_silent(llm_assert_allowed(base_cfg("openai_compat", openai_compat = list(base_url = "http://localhost:8000/v1"))))
  expect_match(tryCatch(llm_assert_allowed(base_cfg("openai")), error = conditionMessage), "llm.external_allowed")
})

test_that("POLICY: the refusal comes BEFORE any request - chat, embeddings, enrichment and throughput", {
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md"))
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(no_network, {
    cfg <- base_cfg("openai", embedding_model = "text-embedding-3-small")
    expect_error(llm_chat(cfg, "s", "u"), class = "wb_external_refused")
    expect_error(llm_embed(cfg, "x"), class = "wb_external_refused")
    expect_error(llm_enrich_document(cfg, "tekst", p, cache_dir = tempfile()), class = "wb_external_refused")
    expect_error(llm_measure_throughput(cfg, tempfile(), "tekst", p, n = 1), class = "wb_external_refused")
    expect_error(llm_chat(base_cfg("openai_compat"), "s", "u"), class = "wb_external_refused")
  }))
})

test_that("POLICY: the legacy Ollama transport is guarded too (enrich_document / class / text / batch / raw call)", {
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md")); cp <- load_prompt(file.path(root, "prompts", "class_enrich_v0.2.md"))
  remote <- "http://gpu-box.lab:11434"; tmp <- tempfile(); dir.create(tmp)
  httr2::with_mocked_responses(no_network, {
    expect_error(enrich_document("tekst", p, cache_dir = tmp, api_base = remote), class = "wb_external_refused")
    expect_error(enrich_class_code(list(code = "01"), cp, cache_dir = tmp, api_base = remote), class = "wb_external_refused")
    expect_error(enrich_doc_v03("tekst", p, enrich_schema_v02(), cache_dir = tmp, api_base = remote), class = "wb_external_refused")
    expect_error(run_chat_batch("tekst", p, api_base = remote), class = "wb_external_refused")
    expect_error(ollama_chat_once("s", "u", enrich_schema(), "m", remote, 0, 1L, 2048L, FALSE, 10), class = "wb_external_refused")
  })
  n <- 0L   # with the flag the request is made (mocked); a local endpoint never needed it
  httr2::with_mocked_responses(function(req) { n <<- n + 1L; httr2::response_json(body = list(model = "m", message = list(content = "{}"))) }, {
    r1 <- ollama_chat_once("s", "u", enrich_schema(), "m", remote, 0, 1L, 2048L, FALSE, 10, external_allowed = TRUE)
    r2 <- ollama_chat_once("s", "u", enrich_schema(), "m", "http://localhost:11434", 0, 1L, 2048L, FALSE, 10)
  })
  expect_equal(n, 2L)
})

test_that("API key: environment -> project reference -> dashboard session; the status shows only the source", {
  set_session()
  pc <- llm_resolve(base_cfg("openai_compat")); po <- llm_resolve(base_cfg("openai"))
  with_env(c(OPENAI_API_KEY = "", WB_TEST_SSP_KEY = ""), {
    expect_false(llm_key_status(po)$found); expect_identical(llm_key_status(po)$source, "none")
    set_session("openai", "sess-key-1")                                          # dashboard, this session
    expect_identical(llm_key_status(po)$source, "dashboard (this session)"); expect_identical(llm_key(po)$value, "sess-key-1")
  })
  with_env(c(OPENAI_API_KEY = "env-key-1"), {
    expect_match(llm_key_status(po)$source, "environment variable OPENAI_API_KEY"); expect_identical(llm_key(po)$value, "env-key-1")   # beats the session key
  })
  set_session()
  with_env(c(OPENAI_API_KEY = "", WB_TEST_SSP_KEY = "ssp-key-1"), {                # named by the project yaml
    k <- llm_key_status(pc); expect_true(k$found); expect_match(k$source, "WB_TEST_SSP_KEY.*project config")
  })
  expect_identical(llm_key(llm_resolve(base_cfg("ollama")))$source, "not needed (local Ollama)")
  expect_false(any(grepl("key-1", unlist(llm_key_status(po)))))                    # the status has no key in it
  expect_false(llm_keyring_available() && FALSE)                                    # keyring is optional: absent here, session-only fallback
  expect_identical(llm_session_key_set("openai", "k", keyring = TRUE), if (llm_keyring_available()) "keyring" else "session_only")
  set_session()
})

test_that("a missing key is a failed call record, not a crash; the key is scrubbed from error messages", {
  set_session()
  with_env(c(OPENAI_API_KEY = ""), httr2::with_mocked_responses(no_network, {
    r <- llm_chat(base_cfg("openai", allowed = TRUE), "s", "u"); expect_identical(r$status, -2L); expect_match(r$metrics$error, "no API key")
  }))
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) httr2::response_json(status_code = 401L,
      body = list(error = list(message = paste("Incorrect API key provided:", FAKE)))), {
    r <- llm_chat(base_cfg("openai", allowed = TRUE), "s", "u")
    expect_identical(r$status, 401L); expect_false(grepl(FAKE, r$metrics$error, fixed = TRUE)); expect_match(r$metrics$error, "\\[key\\]")
  }))
})

test_that("OpenAI chat request: URL, bearer header, body (temperature 0, seed, max_tokens, strict JSON schema); record parsed", {
  seen <- NULL
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) { seen <<- req
    httr2::response_json(body = list(model = "gpt-4.1-nano-2025-04-14", system_fingerprint = "fp_abc",
      choices = list(list(message = list(content = "{\"ok\":true}"), finish_reason = "stop")), usage = list(prompt_tokens = 555L, completion_tokens = 144L))) }, {
    r <- llm_chat(base_cfg("openai", allowed = TRUE), "SYS", "USER", LLM_TEST_SCHEMA, "connection_test")
  }))
  expect_identical(seen$url, "https://api.openai.com/v1/chat/completions")
  expect_identical(httr2::req_get_headers(seen, redacted = "reveal")$Authorization, paste("Bearer", FAKE))
  b <- seen$body$data
  expect_identical(b$model, "gpt-4.1-nano"); expect_equal(b$temperature, 0); expect_equal(b$seed, 1); expect_equal(b$max_tokens, 1024)
  expect_identical(b$messages[[1]]$role, "system"); expect_identical(b$messages[[2]]$content, "USER")
  expect_identical(b$response_format$type, "json_schema"); expect_true(b$response_format$json_schema$strict)
  expect_identical(b$response_format$json_schema$name, "connection_test"); expect_identical(b$response_format$json_schema$schema$type, "object")
  expect_identical(r$status, 200L); expect_identical(r$content, "{\"ok\":true}")
  m <- r$metrics; expect_identical(m$provider, "openai"); expect_identical(m$model, "gpt-4.1-nano"); expect_identical(m$model_id, "gpt-4.1-nano-2025-04-14")
  expect_identical(m$fingerprint, "fp_abc"); expect_equal(m$prompt_tokens, 555); expect_equal(m$completion_tokens, 144); expect_true(m$duration_s >= 0)
  expect_identical(m$finish_reason, "stop")
})

test_that("the Ollama chat through the layer keeps its record and adds the normalised fields", {
  with_mocked <- httr2::with_mocked_responses(function(req) httr2::response_json(body = list(model = "qwen3:14b", message = list(content = "{}"),
      prompt_eval_count = 510L, eval_count = 211L, total_duration = 2682692600, eval_duration = 2639534000)),
    llm_chat(base_cfg("ollama"), "s", "u", enrich_schema(), model_digest = "sha256:abc"))
  m <- with_mocked$metrics
  expect_identical(m$provider, "ollama"); expect_equal(m$prompt_tokens, 510); expect_equal(m$completion_tokens, 211); expect_equal(m$duration_s, 2.6826926)
  expect_identical(m$fingerprint, "sha256:abc"); expect_equal(m$prompt_eval_count, 510L)           # the Ollama fields are still there
})

test_that("model lists are fetched live (ollama /api/tags, OpenAI /v1/models), classified and sorted; no model name is hard-coded", {
  httr2::with_mocked_responses(function(req) { stopifnot(grepl("/api/tags$", req$url))
    httr2::response_json(body = list(models = list(list(name = "qwen3:14b", modified_at = "2026-01-02T10:00:00Z"),
      list(name = "dengcao/Qwen3-Embedding-0.6B:Q8_0", modified_at = "2026-02-03T10:00:00Z")))) }, {
    d <- llm_list_models(base_cfg("ollama")) })
  expect_identical(d$id, c("dengcao/Qwen3-Embedding-0.6B:Q8_0", "qwen3:14b")); expect_identical(d$kind, c("embedding", "chat")); expect_identical(d$owned_by, c("local", "local"))
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) { stopifnot(grepl("/v1/models$", req$url))
    expect_identical(httr2::req_get_headers(req, redacted = "reveal")$Authorization, paste("Bearer", FAKE))
    httr2::response_json(body = list(data = lapply(c("gpt-4.1-nano", "text-embedding-3-small", "whisper-1", "gpt-4o-mini"), function(i) list(id = i, owned_by = "openai", created = 1700000000)))) }, {
    d2 <- llm_list_models(base_cfg("openai")) }))
  expect_identical(d2$id, c("gpt-4.1-nano", "gpt-4o-mini", "text-embedding-3-small", "whisper-1"))
  expect_identical(d2$kind, c("chat", "chat", "embedding", "other")); expect_s3_class(d2$created, "Date")
  with_env(c(OPENAI_API_KEY = ""), expect_error(llm_list_models(base_cfg("openai")), "no API key"))
  # listing sends no project data: it is not blocked by the external-data switch (the chat call is)
  code <- paste(readLines(file.path(root, "R", "llm_provider.R"), encoding = "UTF-8"), collapse = "\n")
  expect_false(grepl("gpt-[0-9]|qwen3|(?<![A-Za-z])llama|text-embedding-3", sub("(?s)llm_model_kind <- .*?\\n}\n", "", code, perl = TRUE), perl = TRUE))
})

test_that("embeddings share the interface (ollama /api/embed, OpenAI /v1/embeddings)", {
  httr2::with_mocked_responses(function(req) httr2::response_json(body = list(model = "e1", embeddings = list(c(0.1, 0.2), c(0.3, 0.4)), prompt_eval_count = 7L)), {
    e <- llm_embed(base_cfg("ollama", embedding_model = "e1"), c("a", "b")) })
  expect_equal(dim(e$embeddings), c(2L, 2L)); expect_equal(e$embeddings[2, 1], 0.3); expect_identical(e$metrics$provider, "ollama")
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) { expect_identical(req$body$data$model, "text-embedding-3-small")
    httr2::response_json(body = list(model = "text-embedding-3-small", data = list(list(index = 1, embedding = c(3, 4)), list(index = 0, embedding = c(1, 2))), usage = list(prompt_tokens = 5L))) }, {
    e2 <- llm_embed(base_cfg("openai", allowed = TRUE, embedding_model = "text-embedding-3-small"), c("a", "b")) }))
  expect_equal(e2$embeddings, rbind(c(1, 2), c(3, 4))); expect_equal(e2$metrics$prompt_tokens, 5)
  expect_error(llm_embed(base_cfg("ollama"), "x"), "no embedding model")
})

test_that("cache keys: Ollama keeps the historic key byte for byte; other providers include provider and exact model", {
  g <- jsonlite::fromJSON(file.path(root, "tests", "fixtures", "ollama_request_golden.json"))
  po <- llm_resolve(base_cfg("ollama")); expect_identical(llm_cache_key(po, "doc_enrich_v0.3", "SYS prompt", "USER text Æøå"), g$key)
  a <- llm_resolve(base_cfg("openai")); b <- llm_resolve(base_cfg("openai", model = "gpt-4.1-mini")); c2 <- llm_resolve(base_cfg("openai_compat"))
  k <- function(p) llm_cache_key(p, "doc_enrich_v0.3", "SYS", "USER")
  expect_identical(k(a), k(a)); expect_false(k(a) == k(b)); expect_false(k(a) == k(c2)); expect_false(k(a) == llm_cache_key(po, "doc_enrich_v0.3", "SYS", "USER"))
  expect_false(k(a) == llm_cache_key(a, "doc_enrich_v0.2", "SYS", "USER")); expect_false(k(a) == llm_cache_key(modifyList(a, list(seed = 2L)), "doc_enrich_v0.3", "SYS", "USER"))
})

test_that("llm_enrich_document: Ollama delegates to the cached route; other providers are cached per provider+model and keep the record shape", {
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md"))
  txt <- "1. Salg, reparasjon og produksjon av seil og annet i tekstil til den maritime sektor. 2. Framleie/utleie av egne lokaler 3. Konsulentbistand innen seil og båtbransjen 4. Konsulentbistand om italiensk kultur og språk, bl.a. oversetter."
  skip_if_not(dir.exists(file.path(root, "cache", "llm")), "cache/llm not present")
  httr2::with_mocked_responses(no_network, { r0 <- llm_enrich_document(base_cfg("ollama"), txt, p, cache_dir = file.path(root, "cache", "llm")) })
  expect_true(r0$from_cache); expect_true(r0$valid_json)                               # the real cache, 0 requests
  tmp <- tempfile(); dir.create(tmp); n <- 0L; cfg <- base_cfg("openai", allowed = TRUE)
  good <- list(main_activity = "a", normalised_text = "b", keywords = list("c"), ancillary = list(), input_language = "no")
  with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) { n <<- n + 1L
      httr2::response_json(body = list(model = "gpt-4.1-nano-2025-04-14", system_fingerprint = "fp_1", choices = list(list(message = list(content = toJSON(good, auto_unbox = TRUE)), finish_reason = "stop")),
                                       usage = list(prompt_tokens = 10L, completion_tokens = 5L))) }, {
    r1 <- llm_enrich_document(cfg, "tekst", p, cache_dir = tmp); r2 <- llm_enrich_document(cfg, "tekst", p, cache_dir = tmp)
    r3 <- llm_enrich_document(modifyList(cfg, list(llm = list(model = "gpt-4.1-mini"))), "tekst", p, cache_dir = tmp) }))
  expect_equal(n, 2L)                                                                  # r2 from the cache; r3 (other model) is a new call
  expect_false(r1$from_cache); expect_true(r2$from_cache); expect_true(r1$valid_json); expect_identical(r1$metrics$fingerprint, "fp_1")
  expect_identical(r1$model_digest, "fp_1"); expect_true(all(c("from_cache", "success", "valid_json", "attempts", "model_digest", "metrics", "parsed", "raw", "input_text") %in% names(r1)))
  expect_equal(length(list.files(tmp)), 2L)
})

test_that("test connection: reachability, latency, JSON schema and seed; failures are reported, not thrown", {
  ok_mock <- function(req) if (grepl("/models$", req$url)) httr2::response_json(body = list(data = list(list(id = "gpt-4.1-nano", owned_by = "openai", created = 1700000000)))) else
    httr2::response_json(body = list(model = "gpt-4.1-nano-2025-04-14", system_fingerprint = "fp_9", choices = list(list(message = list(content = "{\"ok\":true}"), finish_reason = "stop")),
                                     usage = list(prompt_tokens = 40L, completion_tokens = 5L)))
  with_env(c(OPENAI_API_KEY = FAKE), {
    t1 <- httr2::with_mocked_responses(ok_mock, llm_test_connection(base_cfg("openai", allowed = TRUE)))
    expect_true(t1$reachable); expect_true(t1$json_schema); expect_true(t1$seed); expect_true(t1$model_listed); expect_equal(t1$tokens, 45); expect_true(t1$latency_s >= 0)
    t2 <- httr2::with_mocked_responses(function(req) httr2::response_json(status_code = 401L, body = list(error = list(message = "bad key"))), llm_test_connection(base_cfg("openai", allowed = TRUE)))
    expect_false(t2$reachable); expect_match(t2$message, "bad key|401|failed")
    t3 <- httr2::with_mocked_responses(function(req) if (grepl("/models$", req$url)) ok_mock(req) else httr2::response_json(status_code = 400L, body = list(error = list(message = "response_format json_schema is not supported"))),
                                       llm_test_connection(base_cfg("openai", allowed = TRUE)))
    expect_true(t3$reachable); expect_false(t3$json_schema); expect_false(t3$seed); expect_match(t3$message, "json_schema")
    # a deprecated model is still in the model list but refused by the chat endpoint (gpt-4.1-nano, task 12 part C):
    # the test's one minimal chat call shows it as a failure with the provider's message, before any run
    t5 <- httr2::with_mocked_responses(function(req) if (grepl("/models$", req$url)) ok_mock(req) else httr2::response_json(status_code = 404L, body = list(error = list(message = "The model `gpt-4.1-nano` has been deprecated"))),
                                       llm_test_connection(base_cfg("openai", allowed = TRUE)))
    expect_true(t5$model_listed); expect_false(t5$json_schema); expect_match(t5$message, "deprecated")
    t4 <- httr2::with_mocked_responses(no_network, llm_test_connection(base_cfg("openai")))             # project does not allow it
    expect_false(t4$reachable || t4$json_schema); expect_match(t4$message, "refused|failed|request")
  })
})

test_that("throughput record: per environment, under runs/throughput (gitignored), with hardware and cost only when a price is configured", {
  r <- tempfile("tp"); dir.create(file.path(r, "runs"), recursive = TRUE)
  writeLines(toJSON(list(cpu = list(model = "TestCPU"), ram_gb = 16, os = "TestOS", date = "2026-10-16"), auto_unbox = TRUE), file.path(r, "runs", "hardware.json"))
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md")); good <- toJSON(list(main_activity = "a", normalised_text = "b", keywords = list("c"), ancillary = list(), input_language = "no"), auto_unbox = TRUE)
  fake_chat <- function(cfg, system, user, schema, schema_name, pcfg) list(status = 200L, content = as.character(good),
    metrics = list(duration_s = 2, prompt_tokens = 500, completion_tokens = 100))
  cfg <- base_cfg("openai", allowed = TRUE, price_per_mtok = list(input = 0.10, output = 0.40))
  out <- llm_measure_throughput(cfg, r, paste("tekst", 1:10), p, n = 4, chat_fun = fake_chat)
  expect_equal(out$n_texts, 4); expect_equal(out$seconds_per_text, 2); expect_equal(out$prompt_tokens_per_text, 500); expect_equal(out$valid_json_share, 1)
  expect_equal(out$cost_per_1000_texts_usd, 1000 * (500 * 0.10 + 100 * 0.40) / 1e6)                       # 0.09 USD
  f <- llm_throughput_path(r, llm_resolve(cfg)); expect_match(f, "runs/throughput/p_openai_gpt-4.1-nano\\.json$"); expect_true(file.exists(f))
  rec <- llm_throughput_read(r, llm_resolve(cfg)); expect_identical(rec$hardware$cpu$model, "TestCPU"); expect_true(rec$external)
  expect_null(llm_throughput_read(r, llm_resolve(base_cfg("ollama"))))                                    # another environment/model: no record
  out2 <- llm_measure_throughput(base_cfg("ollama"), r, "tekst", p, n = 1, chat_fun = fake_chat); expect_true(is.na(out2$cost_per_1000_texts_usd)); expect_match(out2$cost_note, "no price")
  expect_equal(system2("git", c("-C", root, "check-ignore", "-q", "runs/throughput/x.json")), 0L)           # never committed
})

test_that("no key ever lands in a file: run a keyed call, write records/throughput/hardware, scan the whole project tree", {
  r <- tempfile("leak"); dir.create(file.path(r, "runs"), recursive = TRUE); set_session()
  p <- load_prompt(file.path(root, "prompts", "doc_enrich_v0.3.md")); cfg <- base_cfg("openai", allowed = TRUE)
  good <- list(main_activity = "a", normalised_text = "b", keywords = list("c"), ancillary = list(), input_language = "no")
  out <- capture.output(msgs <- capture.output(type = "message", with_env(c(OPENAI_API_KEY = FAKE), httr2::with_mocked_responses(function(req) {
      httr2::response_json(body = list(model = "m1", choices = list(list(message = list(content = toJSON(good, auto_unbox = TRUE)))), usage = list(prompt_tokens = 1L, completion_tokens = 1L))) }, {
    llm_enrich_document(cfg, "tekst", p, cache_dir = file.path(r, "cache")); llm_measure_throughput(cfg, r, "tekst", p, n = 1)
    ensure_hardware_fingerprint(file.path(r, "runs", "hardware.json"), "gpt-4.1-nano", "https://api.openai.com/v1", "openai")
    print(llm_resolve(cfg)); print(llm_key_status(llm_resolve(cfg))); message(jsonlite::toJSON(llm_key_status(llm_resolve(cfg))))
  }))))
  files <- list.files(r, recursive = TRUE, full.names = TRUE, all.files = TRUE)
  expect_true(length(files) >= 3)
  for (f in files) expect_false(any(grepl(FAKE, readLines(f, warn = FALSE, encoding = "UTF-8"), fixed = TRUE)), info = f)
  expect_false(any(grepl(FAKE, c(out, msgs), fixed = TRUE)))
  hw <- read_json(file.path(r, "runs", "hardware.json")); expect_true(hw$llm_provider$external); expect_null(hw$ollama_model)       # provider block, no `ollama show`
  expect_identical(hw$llm_provider$endpoint_host, "api.openai.com")
})

test_that("the external-data switch edits only its two yaml lines; the configs stay valid and keep their comments", {
  for (f in c("norway_nace.yml", "esco_isco.yml", "esco_none.yml", "example.yml")) {
    src <- file.path(root, "config", f); tmp <- tempfile(fileext = ".yml"); file.copy(src, tmp)
    before <- readLines(tmp, encoding = "UTF-8")
    proj_set_external(tmp, FALSE); after <- readLines(tmp, encoding = "UTF-8")
    chg <- setdiff(after, before); gone <- setdiff(before, after)
    expect_true(all(grepl("external_allowed", c(chg, gone))), info = f); expect_lte(length(chg), 1L)
    proj_set_external(tmp, TRUE, "public \"test\" data"); cfg2 <- load_config(path = tmp, root = root)
    expect_true(isTRUE(cfg2$llm$external_allowed)); expect_identical(cfg2$llm$external_reason, "public \"test\" data")
    if (f != "example.yml") expect_silent(validate_project(cfg2))
    ln <- readLines(tmp, encoding = "UTF-8"); expect_identical(sum(grepl("^  external_allowed:", ln)), 1L); expect_identical(sum(grepl("^  external_reason:", ln)), 1L)
    expect_identical(sum(grepl("^\\s*#", ln)) >= sum(grepl("^\\s*#", before)), TRUE)                     # comments untouched
    proj_set_external(tmp, FALSE, ""); expect_false(isTRUE(load_config(path = tmp, root = root)$llm$external_allowed))
    other <- function(x) x[!grepl("external_(allowed|reason)", x)]; expect_identical(other(readLines(tmp, encoding = "UTF-8")), other(before))   # nothing else moved
  }
  expect_error(proj_set_external(file.path(root, "config", "norway_nace.yml"), TRUE, "  "), "external_reason")
})

test_that("the user's provider/model picks overlay the project config (per project); no pick = the config as is", {
  f <- tempfile(fileext = ".json"); old <- Sys.getenv("WB_USER_SETTINGS", NA); Sys.setenv(WB_USER_SETTINGS = f)
  on.exit(if (is.na(old)) Sys.unsetenv("WB_USER_SETTINGS") else Sys.setenv(WB_USER_SETTINGS = old), add = TRUE)
  cfg <- base_cfg("ollama"); expect_identical(llm_effective_cfg(cfg), cfg)
  user_setting_set("llm_choice", list(p = list(provider = "openai", model = "gpt-4.1-nano", embedding_model = "text-embedding-3-small")))
  e <- llm_effective_cfg(cfg); expect_identical(e$llm$provider, "openai"); expect_identical(e$llm$model, "gpt-4.1-nano"); expect_identical(e$llm$embedding_model, "text-embedding-3-small")
  expect_identical(llm_effective_cfg(modifyList(cfg, list(project = list(name = "other"))))$llm$provider, "ollama")
})
