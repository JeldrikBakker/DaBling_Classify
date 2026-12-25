# Task 17 part D, item 10 -- class enrichment from the Enrich screen: estimate, trial and full run as real background jobs
# against a fake LLM server on this machine (helper-llm.R); no key, no real call. File, prompt, model and cost record change
# together, only in the project's own copy; a run that is not complete stores no layer; nothing existing is overwritten.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
withr::local_envvar(OPENAI_API_KEY = "", .local_envir = teardown_env())

ENGINE <- root                                    # inside testServer `root` is the module's own
LLM_IDS <- c("llm_keywords", "llm_typical", "llm_neighbours")
# project "fx" as a read-only file and the app's working copy of it, with an earlier enrichment file and its layers (seen)
.ea <- function(url = "http://127.0.0.1:9") {
  P <- fixture_project(); r <- P$root; cfg <- P$cfg; cfg$.root <- NULL; cfg$classification$name <- "TESTCLASS"; cfg$classification$domain <- "units"
  cfg$llm <- list(provider = "ollama", model = "cfg-model", base_url = url, num_ctx = 2048L, external_allowed = FALSE, external_reason = "")
  uc <- class_enrich_v3_inputs(c(cfg, list(.root = r)), r); old <- "data/processed/class_enrich_v0.1.parquet"
  arrow::write_parquet(uc[, .(code, keywords_text = paste("old", code), typical_descriptions_text = "Old text.", excluded_text = "other")], file.path(r, old))
  cfg$paths$class_enrich <- old; cfg$classification$enrich <- old; cfg$classification$enrich_prompt <- "class_enrich_v0.1"; cfg$classification$enrich_model <- "ollama:old"; cfg$classification$enrich_cost <- list(calls = 1L, tokens = 2L)
  f <- file.path(r, "config", "fx.yml"); dir.create(dirname(f), showWarnings = FALSE); writeLines(c("# written by hand", yaml::as.yaml(cfg)), f, useBytes = TRUE)
  own <- file.path(r, "config", "fx.local.yml"); file.copy(f, own); c0 <- load_config(path = own, root = r)
  w <- layers_write_project(c0, r, only = LAYER_FROM_ENRICHMENT, data_terms = FALSE); for (i in names(w)) layer_mark_seen(c0, r, i, w[[i]]$version, by = "tester")
  list(root = r, cfg = c0, path = own, tracked = f, old = file.path(r, old), n = nrow(uc), choice = list(provider = "ollama", model = "test:1b", base_url = url))
}
.wait <- function(job, r, secs = 300) { t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < secs) { job_poll(job, r); Sys.sleep(0.2) }; job_poll(job, r); job$state }
.stop_jobs <- function(r) withr::defer({ for (d in list.dirs(file.path(r, "runs", "jobs"), recursive = FALSE)) { pp <- .job_pid_read(d); if (!is.na(pp$pid)) .job_kill_tree(pp$pid) }
  f <- file.path(r, "runs", "jobs", "supervisor.lock", "pid"); if (file.exists(f)) .job_kill_tree(as.integer(readLines(f)[1])) }, envir = parent.frame())
.run <- function(p, max_calls, trial_n = 0L, prompt = CLASS_ENRICH_V3, env = character(), choice = p$choice, wait = TRUE) {
  job <- job_new(); job_run(job, p$root, "enrich", class_enrich_job, env = env,
    args = list(root = p$root, cfg_path = p$path, choice = choice, prompt = prompt, max_calls = max_calls, trial_n = trial_n, engine_root = root))
  if (wait) .wait(job, p$root); job }
.log <- function(job) paste(job$logs[["enrich"]], collapse = "\n")
# everything that must stay: both configs, the old file, every stored layer file
.keep <- function(p, cfg = TRUE) { f <- c(p$tracked, if (cfg) p$path, p$old, list.files(layers_dir(p$cfg, p$root), recursive = TRUE, full.names = TRUE)); stats::setNames(vapply(f, function(x) digest::digest(file = x, algo = "sha256"), ""), f) }
.same <- function(h) expect_identical(vapply(names(h), function(x) digest::digest(file = x, algo = "sha256"), ""), h)

test_that("estimate: codes, cached answers, calls, tokens and cost of trial and full run, 0 calls; the trial codes are spread over the classes, always the same", {
  p <- .ea(); uc <- class_enrich_v3_inputs(p$cfg, p$root); set.seed(7); a <- runif(1); set.seed(7)
  e <- class_enrich_app_estimate(p$cfg, p$root, p$choice, CLASS_ENRICH_V3)                       # nothing listens at this address
  expect_identical(runif(1), a)                                                                    # R's own random numbers are left alone
  expect_identical(c(e$full$codes, e$full$calls, e$full$cached), c(p$n, p$n, 0L)); expect_identical(e$trial$calls, min(10L, p$n)); expect_gt(e$full$tokens_in, 0); expect_equal(e$full$cost_usd, 0)
  x <- class_enrich_prepare(class_enrich_cfg(p$cfg, p$choice), p$root, CLASS_ENRICH_V4); tr <- class_enrich_trial_codes(x$plan)
  expect_identical(tr, class_enrich_trial_codes(x$plan)); expect_identical(uniqueN(uc[code %in% tr]$div), min(10L, uniqueN(uc$div)))
  expect_identical(attr(.ce_subset(x$plan, tr), "prompt_id"), CLASS_ENRICH_V4)                    # else its answers are checked as v0.3
  # a price is only shown for the model it belongs to
  cfg <- p$cfg; cfg$llm$price_per_mtok <- list(input = 1, output = 1); cfg$llm$openai_compat <- list(base_url = "http://127.0.0.1:9/v1")
  expect_true(is.na(class_enrich_app_estimate(cfg, p$root, list(provider = "openai_compat", model = "x", base_url = "http://127.0.0.1:9/v1"), CLASS_ENRICH_V3)$full$cost_usd))
  expect_null(llm_apply_pick(cfg, list(model = "another"))$llm$price_per_mtok); expect_identical(llm_apply_pick(cfg, list(model = "cfg-model"))$llm$price_per_mtok, cfg$llm$price_per_mtok)
})

test_that("Ollama's context window grows until the longest prompt and the answer fit, the same for trial and full run; the other providers' cache keys do not change", {
  p <- .ea(); long <- data.table(system = "s", user = c("short", strrep("x ", 2900L)))
  expect_identical(class_enrich_num_ctx(long, 2048L), 4096L); expect_identical(class_enrich_num_ctx(long[1], 2048L), 2048L)
  expect_error(guard_context("s", strrep("x ", 2900L), 2048L), "Context guard"); expect_silent(guard_context("s", strrep("x ", 2900L), 4096L))
  cfg <- p$cfg; cfg$llm$num_ctx <- 512L; x <- class_enrich_prepare(class_enrich_cfg(cfg, p$choice), p$root, CLASS_ENRICH_V3); expect_gt(x$pcfg$num_ctx, 512L)
  expect_identical(x$plan$ckey, class_enrich_v3_plan(x$cfg, p$root, x$pcfg)$ckey)
  oa <- cfg; oa$llm$external_allowed <- TRUE; ch <- list(provider = "openai", model = "gpt-4o-mini", base_url = LLM_OPENAI_BASE); y <- class_enrich_cfg(oa, ch); expect_identical(class_enrich_prepare(y, p$root, CLASS_ENRICH_V3)$plan$ckey, class_enrich_v3_plan(y, p$root)$ckey)
  expect_equal(llm_resolve(y)$price_in, 0.15)
})

test_that("trial, then full run (background jobs): the trial makes no layer and its answers are used again; new file, new unseen layers, own config only; back to the old file = the old versions", {
  s <- fake_llm(); p <- .ea(s$url); .stop_jobs(p$root); h <- .keep(p); ls0 <- list.files(p$root, "parquet$", recursive = TRUE)
  j <- .run(p, 10L, trial_n = 10L); expect_identical(j$state, "finished", info = .log(j)); nt <- min(10L, p$n); .same(h)
  expect_identical(nrow(s$requests()), nt); expect_true(all(s$requests()$model == "test:1b")); expect_identical(setdiff(grep("^data", list.files(p$root, "parquet$", recursive = TRUE), value = TRUE), ls0), character())
  t <- class_enrich_last(p$cfg, p$root); expect_identical(t$kind, "trial"); expect_identical(t$valid, nt); expect_true(all(nzchar(t$result$code_title))); expect_identical(t$result$keywords_text, paste0("word ", t$result$code, "; second term"))
  e <- class_enrich_app_estimate(p$cfg, p$root, p$choice, CLASS_ENRICH_V3); expect_identical(c(e$full$cached, e$full$calls), c(nt, p$n - nt)); expect_identical(e$trial$calls, 0L)
  j <- .run(p, e$full$calls); expect_identical(j$state, "finished", info = .log(j)); r <- j$result; expect_true(r$complete)
  expect_identical(nrow(s$requests()), p$n); expect_false(anyDuplicated(s$requests()$code) > 0L)          # no code was asked twice
  .same(h[names(h) != p$path])                                                                            # read-only config, old file, old layers
  c1 <- load_config(path = p$path, root = p$root); expect_identical(basename(r$config_path), "fx.local.yml")
  expect_match(r$file, "^data/processed/fx/class_enrich_v0.3_[0-9]{8}_[0-9]{6}\\.parquet$"); expect_identical(c(c1$paths$class_enrich, c1$classification$enrich), rep(r$file, 2L))
  expect_identical(c(c1$classification$enrich_prompt, c1$classification$enrich_model), c(CLASS_ENRICH_V3, "ollama:test:1b")); expect_equal(c1$classification$enrich_cost$calls, p$n - nt); expect_equal(c1$classification$enrich_cost$tokens, 140 * p$n)
  L <- layers_load_project(c1, p$root); expect_identical(vapply(LLM_IDS, function(i) as.integer(L[[i]]$version), 0L), stats::setNames(c(2L, 2L, 1L), LLM_IDS)); expect_false(any(vapply(LLM_IDS, function(i) isTRUE(L[[i]]$seen), NA)))
  expect_error(layer_compose(c1, list(rep = "max_over_codes", key = "default", layers = c("titles", "llm_keywords")), L), "LAYER LOCK")
  # back to the old file: Apply layers finds its versions again, seen, and writes nothing
  c0 <- p$cfg; n0 <- length(list.dirs(layers_dir(c0, p$root))); w <- layers_write_project(c0, p$root); expect_identical(as.integer(w$llm_keywords$version), 1L); expect_identical(length(list.dirs(layers_dir(c0, p$root))), n0)
  L0 <- layers_load_project(c0, p$root); expect_identical(as.integer(L0$llm_keywords$version), 1L); expect_true(L0$llm_keywords$seen); expect_match(L0$llm_keywords$content$text[1], "^old ")
  # once more with everything in the cache: 0 calls, a file and versions of its own
  j <- .run(p, 0L); expect_identical(nrow(s$requests()), p$n); expect_true(j$result$file != r$file); expect_true(file.exists(file.path(p$root, r$file))); expect_equal(unlist(j$result$layers)[["llm_keywords"]], 3L)
})

test_that("hard maximum, a failing server and invalid answers: not started, or stopped without a layer, and continued from the cache", {
  s <- fake_llm(); p <- .ea(s$url); .stop_jobs(p$root); h <- .keep(p)
  j <- .run(p, p$n - 1L); expect_identical(j$state, "failed"); expect_match(.log(j), sprintf("%d calls are needed and the maximum is %d: not started, 0 calls made", p$n, p$n - 1L)); expect_identical(nrow(s$requests()), 0L)
  s$mode("http_after:4"); j <- .run(p, p$n); expect_identical(j$state, "finished"); expect_false(j$result$complete); expect_null(j$result$file); expect_match(.log(j), "no layer stored"); .same(h)
  expect_match(j$result$aborted, "the fake server fails"); expect_identical(nrow(s$requests()), 5L)
  bad <- setdiff(class_enrich_v3_inputs(p$cfg, p$root)$code, s$requests()$code)[2]; s$mode(paste0("invalid:", bad)); e <- class_enrich_app_estimate(p$cfg, p$root, p$choice, CLASS_ENRICH_V3); expect_identical(e$full$calls, p$n - 4L)
  j <- .run(p, e$full$calls); expect_true(j$result$complete, info = .log(j)); expect_identical(vapply(j$result$invalid, `[[`, "", "code"), bad); expect_identical(nrow(s$requests()), 5L + p$n - 4L)
  x <- as.data.table(pq_read(file.path(p$root, j$result$file))); expect_identical(x[keywords_text == ""]$code, bad)
  expect_identical(class_enrich_app_estimate(p$cfg, p$root, p$choice, CLASS_ENRICH_V3)$full$calls, 1L)      # asking the invalid one again is a new call
})

test_that("killed after two codes and resumed: no code is asked twice, the maximum holds over both parts", {
  s <- fake_llm(); p <- .ea(s$url); .stop_jobs(p$root); s$mode(paste0("invalid:", class_enrich_v3_inputs(p$cfg, p$root)$code[1]))
  # held after two answers and killed from outside: the kill hook (WB_TEST_KILL_AT) does nothing on Windows (part E+G)
  hold <- file.path(p$root, "HOLD"); writeLines("x", hold); j <- .run(p, p$n, env = c(WB_TEST_HOLD_AT = "enrich_call", WB_TEST_HOLD_FILE = hold), wait = FALSE)
  t0 <- Sys.time(); while (!grepl("test hold point: enrich_call", .log(j)) && difftime(Sys.time(), t0, units = "secs") < 120) { job_poll(j, p$root); Sys.sleep(0.2) }
  .job_kill_tree(.job_pid_read(j$job_dir)$pid); unlink(hold); expect_identical(.wait(j, p$root), "interrupted", info = .log(j)); expect_identical(nrow(s$requests()), 2L)
  job_resume(j, p$root, job_interrupted(p$root)[[1]]$id); expect_identical(.wait(j, p$root), "finished", info = .log(j))
  expect_identical(nrow(s$requests()), p$n); expect_false(anyDuplicated(s$requests()$code) > 0L); expect_true(j$result$complete); expect_equal(j$result$cost$calls, p$n); expect_length(j$result$invalid, 1L)
  expect_length(Sys.glob(file.path(p$root, "runs", "class_enrich", "*")), 1L)
})

test_that("a refused provider, or no key: stopped before any call, in the estimate and in the job", {
  s <- fake_llm(); p <- .ea(s$url); .stop_jobs(p$root); h <- .keep(p); far <- list(provider = "openai", model = "gpt-4o-mini", base_url = LLM_OPENAI_BASE)
  expect_error(class_enrich_app_estimate(p$cfg, p$root, far, CLASS_ENRICH_V3), "External LLM provider refused")
  j <- .run(p, 100L, choice = far); expect_identical(j$state, "failed"); expect_match(.log(j), "External LLM provider refused"); .same(h)
  # a local OpenAI-type server without a key
  cfg <- p$cfg; cfg$llm$openai_compat <- list(base_url = paste0(s$url, "/v1"), api_key_env = "WB_NO_SUCH_KEY"); project_save(cfg, p$root); near <- list(provider = "openai_compat", model = "m", base_url = paste0(s$url, "/v1"))
  j <- .run(p, 100L, trial_n = 10L, choice = near); expect_match(.log(j), "no API key found.*0 calls made"); expect_identical(nrow(s$requests()), 0L)
  # the confirmed address holds, also when the project names another one now; a fixed one that was changed stops the job
  expect_identical(llm_resolve(llm_confirmed_cfg(p$cfg, near))$base_url, near$base_url); cfg$llm$openai <- list(base_url = "http://127.0.0.1:1"); expect_error(llm_confirmed_cfg(cfg, far), "make the estimate again")
  withr::local_envvar(WB_KEY_2 = "dummy"); q <- .ea(s$url); .stop_jobs(q$root); cfg <- q$cfg; cfg$llm$openai_compat <- list(base_url = "http://127.0.0.1:1/v1", api_key_env = "WB_KEY_2"); project_save(cfg, q$root); j <- .run(q, 100L, trial_n = 3L, choice = near, prompt = CLASS_ENRICH_V4); expect_identical(j$state, "finished", info = .log(j)); expect_identical(j$result$valid, 3L); expect_identical(unique(s$requests()$path), "/v1/chat/completions")
})

test_that("the project is switched while the job runs: the result goes to the project it was started for, and nothing to the open one", {
  s <- fake_llm(); p <- .ea(s$url); .stop_jobs(p$root); r <- p$root; hold <- file.path(r, "HOLD"); writeLines("x", hold)
  o <- p$cfg; o$project$name <- "ship"; o$.path <- NULL; op <- intake_save_config(o, "ship", root = r); ship <- load_config(path = op, root = r); h <- .keep(p); ho <- digest::digest(file = op)
  job <- do.call(shiny::reactiveValues, as.list(job_new())); act <- shiny::reactiveVal(p$cfg)
  shiny::testServer(classes_server, args = list(root = r, job = job, active_cfg = act, lang = function() "en"), {
    session$flushReact(); job_run(job, r, "enrich", class_enrich_job, owner = "enrich", env = c(WB_TEST_HOLD_AT = "enrich_job", WB_TEST_HOLD_FILE = hold),
      args = list(root = r, cfg_path = p$path, choice = p$choice, prompt = CLASS_ENRICH_V3, max_calls = p$n, engine_root = ENGINE))
    t0 <- Sys.time(); while (!length(list.files(file.path(r, "data", "processed", "fx"), "^class_enrich_v0.3_")) && difftime(Sys.time(), t0, units = "secs") < 120) Sys.sleep(0.2)
    act(ship); session$flushReact(); expect_identical(load_config(path = p$path, root = r)$paths$class_enrich, "data/processed/class_enrich_v0.1.parquet")
    unlink(hold); t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 120) { job_poll(job, r); Sys.sleep(0.2) }; job_poll(job, r)
    session$flushReact(); expect_identical(job$state, "finished", info = .log(job)); expect_identical(basename(act()$.path), "ship.yml"); expect_identical(screen_html(output, "llm_last"), "")                                   # the open project had no run
    act(load_config(path = p$path, root = r)); session$flushReact(); expect_match(screen_html(output, "llm_last"), "Last full run .*Stored in data/processed/fx/class_enrich_v0.3_.*llm_keywords v2"); st$tick <- st$tick + 1L; session$flushReact()
    expect_match(screen_html(output, "layers"), "class_enrich_v0.3_[0-9_]+\\.parquet · v2") })
  expect_identical(digest::digest(file = op), ho); expect_false(dir.exists(layers_dir(ship, r))); expect_match(load_config(path = p$path, root = r)$paths$class_enrich, "^data/processed/fx/class_enrich_v0.3_"); .same(h[names(h) != p$path])
})

test_that("the screen: provider and model start from Settings; estimate, trial, confirmation with the maximum; the job gets exactly what was shown", {
  p <- .ea(); r <- p$root; withr::local_envvar(WB_USER_SETTINGS = file.path(r, "us.json")); user_setting_set("llm_choice", list(fx = list(provider = "ollama", model = "settings-model")))
  got <- list(); real <- job_run; assign("job_run", function(job, root, action, fn, args, owner, env = character()) got[[length(got) + 1L]] <<- c(args, owner = owner), envir = globalenv()); withr::defer(assign("job_run", real, envir = globalenv()))
  shiny::testServer(classes_server, args = list(root = r, job = do.call(shiny::reactiveValues, as.list(job_new())), active_cfg = shiny::reactiveVal(p$cfg), lang = function() "en"), {
    for (i in 1:3) session$flushReact(); h <- screen_html(output, "page"); expect_match(h, "Enrich the classes with an LLM"); expect_match(h, "value=\"settings-model\""); expect_match(h, "class_enrich_v0.4")
    session$setInputs(llm_provider = "ollama", llm_model = " ", llm_prompt = CLASS_ENRICH_V4); session$setInputs(llm_estimate = 1); expect_null(output$llm_est$html)
    session$setInputs(llm_model = "settings-model"); session$setInputs(llm_estimate = 2); h <- screen_html(output, "llm_est"); expect_match(h, sprintf("Full run: %d codes, 0 answers in the cache, %d new calls", p$n, p$n)); expect_match(h, "Trial on 10 codes|Trial on [0-9]+ codes")
    session$setInputs(llm_prompt = CLASS_ENRICH_V3); expect_null(output$llm_est$html)                       # another choice: the estimate is gone
    session$setInputs(llm_estimate = 3); session$setInputs(llm_full = 1, llm_max = p$n - 1L); session$setInputs(llm_go = 1); expect_length(got, 0L)      # below the estimate: not started
    session$setInputs(llm_max = p$n + 5L); user_setting_set("llm_choice", list(fx = list(provider = "ollama", model = "changed-later"))); session$setInputs(llm_go = 2); expect_length(got, 1L)
    session$setInputs(llm_estimate = 4); session$setInputs(llm_trial = 1) })
  a <- got[[1]]; expect_identical(a$choice, list(provider = "ollama", model = "settings-model", base_url = "http://127.0.0.1:9")); expect_identical(c(a$prompt, a$owner), c(CLASS_ENRICH_V3, "enrich")); expect_equal(c(a$max_calls, a$trial_n), c(p$n + 5, 0))
  expect_equal(got[[2]]$trial_n, min(10L, p$n)); expect_equal(got[[2]]$max_calls, min(10L, p$n))
})

test_that("scripts 03 and 13a refuse to replace an existing file, before any call; with --overwrite they do", {
  s <- fake_llm(); p <- .ea(s$url); r <- p$root; add_code(r); dir.create(file.path(r, "scripts")); file.copy(file.path(root, "scripts", c("03_class_enrich.R", "13a_class_enrich_v03.R")), file.path(r, "scripts"))
  E <- c(OPENAI_API_KEY = "", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)); h <- digest::digest(file = p$old)
  a <- function(...) run_rscript(c("--vanilla", ...), wd = r, env = E)
  x <- a("scripts/03_class_enrich.R", "--config", "config/fx.yml", "--limit", "2"); expect_false(x$status == 0L); expect_match(paste(x$out, collapse = " "), "already: not started, 0 calls made"); expect_identical(digest::digest(file = p$old), h)
  f <- file.path(r, "data", "processed", "fx", "class_enrich_v0.3.parquet"); file.copy(p$old, f); run13 <- c("scripts/13a_class_enrich_v03.R", "--config", "config/fx.yml", "--provider", "ollama", "--model", "m", "--run", "--max-calls", "100")
  x <- a(run13); expect_false(x$status == 0L); expect_match(paste(x$out, collapse = " "), "already: not started, 0 calls made"); expect_identical(digest::digest(file = f), h); expect_identical(nrow(s$requests()[code != "-"]), 0L)
  x <- a(run13, "--overwrite"); expect_identical(x$status, 0L, info = paste(x$out, collapse = "\n")); expect_false(digest::digest(file = f) == h); expect_identical(nrow(s$requests()), p$n)
})
