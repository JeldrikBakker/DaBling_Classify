# Task 17 part C -- the signals behind screens that hold still (R/live.R, job_poll): no signal without a change, a page is not
# built again because a job starts, ends or runs, and what the user filled in survives a redraw. The real browser is in
# test-app-still.R; here every screen module runs in testServer with a job object whose state is set by the test.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

P <- fixture_project(); P$cfg$.root <- NULL; P$cfg$policy <- list(information = "research"); P$pth <- intake_save_config(P$cfg, "config", root = P$root)
PAGE_TITLES <- c("title.data", "title.enrich", "title.label", "title.results", "title.settings")
.live_job <- function() do.call(shiny::reactiveValues, as.list(job_new()))
.live_cfg <- function() shiny::reactiveVal(load_config(path = P$pth, root = P$root))

test_that("job_poll raises job$tick only when something changed: idle never, a new stage, log line or state each once", {
  r <- tempfile("poll"); dir.create(file.path(r, "runs"), recursive = TRUE); job <- job_new(); job_queue_init(r)
  job_poll(job, r); t0 <- job$tick; for (i in 1:5) job_poll(job, r)
  expect_identical(job$tick, t0); expect_identical(job$polls, 6L)                                # polled, no signal
  jd <- file.path(r, "runs", "jobs", "x"); dir.create(jd, recursive = TRUE); job$id <- "x"; job$job_dir <- jd; job$owner <- "o"; job$status_file <- file.path(jd, "status.json"); job$state <- "finished"
  job_poll(job, r); t1 <- job$tick; expect_gt(t1, t0); job_poll(job, r); expect_identical(job$tick, t1)
  .status_write(job$status_file, list(stage = "row 1", progress = 0.5)); job_poll(job, r); job_poll(job, r); expect_identical(job$tick, t1 + 1L)
  cat("a line\n", file = file.path(jd, "log.txt")); job_poll(job, r); job_poll(job, r); expect_identical(job$tick, t1 + 2L); expect_identical(job$logs$o, "a line")
})

test_that("wb_watch: readers wake only when the value differs; it is not read while its screen is hidden; an error is raised in the reader", {
  f <- tempfile(); writeLines("a", f); reads <- 0L; wakes <- 0L; bad <- shiny::reactiveVal(FALSE)
  shiny::testServer(function(input, output, session) {
    v <- wb_watch(function() { reads <<- reads + 1L; if (bad()) stop("cannot read"); readLines(f) }, every = 1000)
    shiny::observe({ wakes <<- wakes + 1L; seen <<- tryCatch(v(), error = conditionMessage) }) }, {
      session$flushReact(); expect_identical(seen, "a"); for (i in 1:5) session$elapse(1000)
      expect_gte(reads, 5L); expect_identical(wakes, 1L)
      writeLines("b", f); session$elapse(1000); expect_identical(seen, "b"); expect_identical(wakes, 2L)
      bad(TRUE); session$flushReact(); expect_identical(seen, "cannot read") })
  expect_length(wb_stamp(f), 1L); s <- wb_stamp(f); Sys.setFileTime(f, Sys.time() + 10); expect_false(identical(wb_stamp(f), s))
})

test_that("wb_keeper: the default the first time, then what was filled in, per scope; nothing ticked stays nothing", {
  shiny::testServer(function(input, output, session) keep <- wb_keeper(input), {
    expect_identical(keep("a", "d", 1), "d"); session$setInputs(a = "mine"); expect_identical(keep("a", "d", 1), "mine"); expect_identical(keep("a", "d", 2), "d")
    g <- c("x", "y"); expect_identical(keep("g", g, group = TRUE), g); expect_identical(keep("g", g, group = TRUE), g)      # drawn twice before the browser answered
    session$setInputs(g = character()); expect_length(keep("g", g, group = TRUE), 0L) })
})

test_that("no screen builds its page again because a job runs, logs, ends or fails; the parts that follow the job do", {
  mods <- list(data = data_server, setup = setup_server, classes = classes_server, texts = texts_server, batches = batches_server, results = results_server, settings = settings_server)
  page_builds <- 0L; health_run(load_config(path = P$pth, root = P$root), P$root)
  for (m in names(mods)) { job <- .live_job(); page_builds <- 0L
    # every page starts with the title of its screen: its title is asked for once per build
    orig <- get("i18n", envir = globalenv()); assign("i18n", function(key, ...) { if (key %in% PAGE_TITLES) page_builds <<- page_builds + 1L; orig(key, ...) }, envir = globalenv())
    tryCatch(httr2::with_mocked_responses(function(req) httr2::response(status_code = 404), shiny::testServer(mods[[m]], args = list(root = P$root, job = job, active_cfg = .live_cfg(), lang = function() "en"), {
      session$flushReact(); session$flushReact(); n0 <- page_builds; expect_gt(n0, 0L, label = paste(m, "builds"))
      job$owner <- "other"; job$action <- "x"; job$state <- "running"; session$flushReact()
      for (k in 1:3) { job$tick <- job$tick + 1L; job$logs <- list(other = as.character(k)); session$flushReact() }
      for (s in c("failed", "running", "finished", "cancelled")) { job$state <- s; job$tick <- job$tick + 1L; session$flushReact(); session$elapse(6000) }
      expect_identical(page_builds, n0, info = paste(m, "page built again")) })), finally = assign("i18n", orig, envir = globalenv())) }
})

test_that("Results: the ticked formats, 'show ids' and ticked rows stay when a report job runs, fails and succeeds (F22); a change of design unticks the rows", {
  cfg <- load_config(path = P$pth, root = P$root); for (d in c("live_a", "live_b")) suppressWarnings(suppressMessages(screen4_script(cfg, P$root, d, "majority\nlogreg")))
  job <- .live_job(); html <- function(x) paste(as.character(x$html), collapse = "")
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = .live_cfg(), lang = function() "en"), {
    session$flushReact(); h0 <- html(output$page); expect_equal(lengths(regmatches(h0, gregexpr("checked=\"checked\"", h0))), 3L)     # html, pdf and docx, once
    session$setInputs(design = "live_a_v1", rep_formats = "html", show_ids = TRUE, promote_rows = 2L, promote_rows_n = 1); expect_match(html(output$promote_btn), "Promote 1 row")
    tb <- html(output$table); expect_match(tb, "value=\"2\" checked", fixed = TRUE)
    for (s in c("running", "failed", "running", "finished")) { job$owner <- "results"; job$action <- "report"; job$job_dir <- P$root; job$message <- if (s == "failed") "no such figure"; job$state <- s; job$tick <- job$tick + 1L; session$flushReact()
      expect_identical(html(output$page), h0, info = s); expect_identical(html(output$table), tb, info = s); expect_identical(input$rep_formats, "html")
      if (s == "failed") expect_match(html(output$job_outcome), "no such figure") }
    session$setInputs(design = "live_b_v1"); expect_no_match(html(output$table), "\" checked", fixed = TRUE); expect_no_match(html(output$promote_btn), "Promote 1 row")   # row 2 of the other design is not promoted by accident
    session$setInputs(reason = "x", promote_go = 1); expect_identical(job$state, "finished")
    session$setInputs(promote_rows_n = 2); expect_match(html(output$promote_btn), "Promote 1 row") })
})

test_that("a new batch, a class edit and an adjudication being filled in survive a redraw of their own output", {
  job <- .live_job(); html <- function(x) paste(as.character(x$html), collapse = "")
  shiny::testServer(classes_server, args = list(root = P$root, job = job, active_cfg = .live_cfg(), lang = function() "en", user = function() "t"), {
    session$flushReact(); session$flushReact(); session$setInputs(class = list(i = 0, v = "62", n = 1)); session$setInputs(edit_text = "half a sentence", edit_reason = "why")
    Sys.setFileTime(file.path(layers_dir(load_config(path = P$pth, root = P$root), P$root), "titles.nb_v1", "manifest.json"), Sys.time() + 20); session$elapse(6000)
    expect_match(html(output$class_panel), "half a sentence"); session$setInputs(class = list(i = 0, v = "41", n = 2)); expect_no_match(html(output$class_panel), "half a sentence")   # another class: an empty form
  })
  suppressWarnings(suppressMessages(run_benchmark(load_config(path = P$pth, root = P$root), method_id = "M1_stem_maxcode", mode = "full", root = P$root, regression = TRUE)))      # a run to draw from
  shiny::testServer(batches_server, args = list(root = P$root, job = job, active_cfg = .live_cfg(), lang = function() "en", user = function() "t"), {
    session$setInputs(new = 1); session$setInputs(purpose = list(p = "audit", n = 1)); session$setInputs(size = 77, pps = FALSE); st$tick <- st$tick + 1L; session$flushReact()
    h <- html(output$form); expect_match(h, "value=\"77\""); session$setInputs(cancel = 1); session$setInputs(new = 2); session$setInputs(purpose = list(p = "audit", n = 2)); expect_match(html(output$form), "value=\"1200\"") })
})

test_that("Settings: the stored model choice stays, and the session too, when the provider arrives before the model lists are on the page", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); cfg <- load_config(path = P$pth, root = P$root); pn <- project_name(cfg)
  for (stored in list(list(provider = "ollama", model = "mine", embedding_model = "emb"), list(provider = "ollama", model = "mine"))) {  # without the check in save_pick() the session ends
    ch <- list(); ch[[pn]] <- stored; user_setting_set("llm_choice", ch)
    httr2::with_mocked_responses(function(req) httr2::response(status_code = 404), shiny::testServer(settings_server, args = list(root = P$root, job = NULL, active_cfg = shiny::reactiveVal(cfg), lang = function() "en"), {
      session$flushReact(); expect_no_warning(session$setInputs(provider = "ollama")); expect_false(session$isClosed())
      expect_identical(user_setting_get("llm_choice", list())[[pn]][names(stored)], stored) })) }
})
