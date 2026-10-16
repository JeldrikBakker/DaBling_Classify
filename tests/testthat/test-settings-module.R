# The Settings screen (task 09 part C): builds, shows only the key's source, saves the external flag into a copy of
# the project yaml, persists the model pick as a user setting, and never touches the network beyond mocked model lists.
suppressMessages({library(testthat); library(shiny)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

mock_models <- function(req) {
  if (grepl("/api/tags", req$url)) httr2::response_json(body = list(models = list(list(name = "qwen3:14b"), list(name = "nomic-embed-text"))))
  else httr2::response(status_code = 404)
}
tmp_cfg <- function() {
  d <- withr::local_tempdir(.local_envir = parent.frame()); f <- file.path(d, "p.yml")
  file.copy(file.path(root, "config", "norway_nace.yml"), f); f
}

test_that("settings_ui builds and the server renders without a project", {
  expect_match(paste(as.character(settings_ui("s")), collapse = ""), "screen_settings")
  testServer(settings_server, args = list(root = root, job = NULL, active_cfg = reactiveVal(NULL), lang = function() "en"), {
    session$flushReact(); expect_match(paste(output$page$html, collapse = ""), "Settings")
  })
})

test_that("the page shows the key source, never a key value", {
  withr::local_envvar(OPENAI_API_KEY = "sk-test-SECRET-123")
  f <- tmp_cfg(); cfg <- load_config(path = f, root = root)
  httr2::with_mocked_responses(mock_models, testServer(settings_server,
    args = list(root = root, job = NULL, active_cfg = reactiveVal(cfg), lang = function() "en"), {
      session$setInputs(provider = "openai"); session$flushReact()
      h <- paste(output$page$html, collapse = "")
      expect_match(h, "OPENAI_API_KEY"); expect_false(grepl("SECRET", h))
    }))
})

test_that("saving the external flag edits the project yaml and requires a reason", {
  f <- tmp_cfg(); ar <- reactiveVal(load_config(path = f, root = root))
  httr2::with_mocked_responses(mock_models, testServer(settings_server,
    args = list(root = root, job = NULL, active_cfg = ar, lang = function() "en"), {
      session$setInputs(external = FALSE, ext_reason = ""); session$setInputs(ext_save = 1)
      expect_false(proj_external_allowed(ar()))
      session$setInputs(external = TRUE, ext_reason = "public open data"); session$setInputs(ext_save = 2)
      expect_true(proj_external_allowed(ar()))
      expect_true(proj_external_allowed(load_config(path = f, root = root)))
    }))
})

test_that("the model pick is stored per project as a user setting", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json"))
  f <- tmp_cfg(); cfg <- load_config(path = f, root = root)
  httr2::with_mocked_responses(mock_models, testServer(settings_server,
    args = list(root = root, job = NULL, active_cfg = reactiveVal(cfg), lang = function() "en"), {
      session$setInputs(provider = "ollama", chat_model = "x", emb_model = "nomic-embed-text"); session$flushReact()   # initial values are not a pick
      session$setInputs(chat_model = "qwen3:14b"); session$flushReact()
      got <- user_setting_get("llm_choice", list())[[project_name(cfg)]]
      expect_identical(got$model, "qwen3:14b")
    }))
})

test_that("the workers exist and the app wires the module", {
  expect_true(is.function(.mod_settings_test_bg)); expect_true(is.function(.mod_settings_throughput_bg))
  src <- paste(readLines(file.path(root, "app.R"), warn = FALSE), collapse = "\n")
  expect_match(src, "settings_server\\(\"settings\""); expect_false(grepl("settings.placeholder", src))
})

test_that("loading a project in the Legacy Project module updates the app-wide active config (status card, Settings)", {
  ac <- reactiveVal(NULL); job <- do.call(reactiveValues, as.list(job_new()))
  testServer(project_server, args = list(root = root, job = job, active_cfg = ac), {
    session$setInputs(config = "norway_nace.yml"); session$flushReact()
    expect_false(is.null(ac())); expect_identical(project_name(ac()), "norway_nace")
  })
})
