# Task 17 part D -- the LLM rater's job uses exactly the provider, model and number of calls of the estimate the user
# confirmed, whatever Settings and the project config say. Real background jobs from the Batches screen, two fake LLM
# servers on this machine (helper-llm.R), no key of a real provider.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
withr::local_envvar(OPENAI_API_KEY = "", WB_FAKE_KEY = "dummy", .local_envir = teardown_env())
OLL <- fake_llm(env = teardown_env()); CMP <- fake_llm(env = teardown_env())

.rp <- function(provider, model, max_calls = 50L, external = FALSE) {
  P <- fixture_project(); r <- P$root; cfg <- P$cfg; cfg$labels$coders <- list("coder_01", "coder_02"); cfg$labels$llm_rater_max_calls <- max_calls
  cfg$llm <- list(provider = provider, model = model, base_url = OLL$url, num_ctx = 16384L, openai_compat = list(base_url = paste0(CMP$url, "/v1"), api_key_env = "WB_FAKE_KEY"), external_allowed = external, external_reason = if (external) "test" else "")
  x <- run_benchmark(cfg, method_id = "M1_stem_maxcode", mode = "full", root = r, regression = TRUE); cfg$.root <- NULL; c1 <- load_config(path = intake_save_config(cfg, "fx", root = r), root = r)
  b <- batch_from_spec(c1, r, list(purpose = "audit", design = "stratified", source = x$run_dir, size = 12L, min_per_class = 1L, coders = c("coder_01", "coder_02"), overlap = 1, by = "coder_01", seed = 5L))
  list(root = r, cfg = c1, b = b, units = uniqueN(b$assignments[is_overlap == TRUE & is_gold == FALSE]$unit_id))
}
# estimate on the screen, then something changes, then Run; returns the shown text, the job and the requests per server
.rate <- function(p, choice, before_run = function() NULL) {
  withr::local_envvar(WB_USER_SETTINGS = file.path(p$root, "us.json")); if (!is.null(choice)) user_setting_set("llm_choice", list(fx = choice)); n <- c(nrow(OLL$requests()), nrow(CMP$requests()))
  job <- do.call(shiny::reactiveValues, as.list(job_new())); shown <- ""
  shiny::testServer(batches_server, args = list(root = p$root, job = job, active_cfg = shiny::reactiveVal(p$cfg), lang = function() "en"), {
    session$flushReact(); session$setInputs(llm_estimate = 1); shown <<- as.character(output$quality$html); before_run(); session$setInputs(llm_run = 1)
    t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 120) { job_poll(job, p$root); Sys.sleep(0.2) }; if (!is.null(job$id)) job_poll(job, p$root) })
  f <- file.path(p$root, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1]))
  raters <- list.files(file.path(labels_dir(p$cfg, p$root), "raters"), full.names = TRUE)
  list(shown = shown, state = shiny::isolate(job$state), log = paste(shiny::isolate(job$logs[["batches"]]), collapse = "\n"), oll = OLL$requests()[seq_len(.N) > n[1]], cmp = CMP$requests()[seq_len(.N) > n[2]],
       cost = if (length(raters)) jsonlite::read_json(raters[length(raters)]))
}

test_that("project config = Ollama, Settings = an OpenAI-type server: the job asks the server and model of the estimate", {
  p <- .rp("ollama", "cfg-model"); x <- .rate(p, list(provider = "openai_compat", model = "settings-model"))
  expect_match(x$shown, "settings-model \\(openai_compat\\)"); expect_identical(x$state, "finished", info = x$log)
  expect_identical(nrow(x$oll), 0L); expect_identical(unique(x$cmp$model), "settings-model"); expect_identical(nrow(x$cmp), p$units); expect_identical(c(x$cost$provider, x$cost$model), c("openai_compat", "settings-model"))
})
test_that("the other way round: project config = the OpenAI-type server, Settings = Ollama", {
  p <- .rp("openai_compat", "cfg-model"); x <- .rate(p, list(provider = "ollama", model = "settings-model"))
  expect_match(x$shown, "settings-model \\(ollama\\)"); expect_identical(x$state, "finished", info = x$log); expect_identical(nrow(x$cmp), 0L); expect_identical(unique(x$oll$model), "settings-model"); expect_identical(nrow(x$oll), p$units)
})
test_that("Settings and the maximum in the config change between the estimate and Run: the job does what was shown, not more calls than shown", {
  p <- .rp("ollama", "cfg-model", max_calls = 3L)
  x <- .rate(p, list(provider = "ollama", model = "shown-model"), before_run = function() { user_setting_set("llm_choice", list(fx = list(provider = "openai_compat", model = "later")))
    c2 <- p$cfg; c2$labels$llm_rater_max_calls <- 50L; intake_save_config(c2, "fx", root = p$root) })
  expect_match(x$shown, "At most 3 new calls"); expect_identical(nrow(x$cmp), 0L); expect_identical(unique(x$oll$model), "shown-model"); expect_identical(nrow(x$oll), 3L); expect_equal(x$cost$max_calls, 3L)
})
test_that("the external-provider check applies to the confirmed choice, in both directions; the job checks it too", {
  p <- .rp("ollama", "cfg-model"); x <- .rate(p, list(provider = "openai", model = "gpt-4o-mini"))              # Settings external, config local: refused, no job, no call
  expect_false(file.exists(file.path(p$root, "runs", "jobs")) && length(list.files(file.path(p$root, "runs", "jobs"), "^[0-9]"))); expect_identical(nrow(x$oll) + nrow(x$cmp), 0L); expect_null(x$cost)
  p2 <- .rp("openai", "gpt-4o-mini"); x <- .rate(p2, list(provider = "ollama", model = "local-model"))            # config external, Settings local: allowed, and local
  expect_identical(x$state, "finished", info = x$log); expect_identical(nrow(x$oll), p2$units); expect_identical(x$cost$provider, "ollama")
  far <- list(provider = "openai", model = "gpt-4o-mini", base_url = LLM_OPENAI_BASE); wd <- getwd(); withr::defer(setwd(wd))
  expect_error(llm_rater_job(p$root, p$cfg$.path, p$b$manifest$id, 5L, far, engine_root = root), "External LLM provider refused")
})
