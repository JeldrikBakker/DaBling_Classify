# Task 17 part E: how a job ended stays visible near its button (item 11), primary buttons (12), classes without a title (13),
# the Setup fields and the locked mark (14), legends outside the plot (15), progress, time left and names on Design (16), and
# the texts that say what a figure rests on (17). Offline, the fixture, no LLM call.
suppressMessages({library(testthat); library(data.table); library(shiny)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); P$cfg$policy <- list(information = "research"); P$cfg <- load_config(path = intake_save_config(P$cfg, "fx", root = P$root), root = P$root)
html <- function(x) paste(as.character(if (is.list(x) && !is.null(x$html)) x$html else x), collapse = "")
rjob <- function() do.call(shiny::reactiveValues, as.list(job_new()))
wait <- function(job, r, secs = 60) { t0 <- Sys.time(); while (identical(job$state, "running") && difftime(Sys.time(), t0, units = "secs") < secs) { job_poll(job, r); Sys.sleep(0.2) }; job$state }

# a function of the engine replaced for the rest of a test
swap <- function(name, f, env = parent.frame()) { e <- environment(design_run); old <- get(name, envir = e); assign(name, f, envir = e); withr::defer(assign(name, old, envir = e), envir = env) }

test_that("how a job ended stays: over the next job of another button, over a restart, per project, until its own button is used again", {
  r <- tempfile("oc"); dir.create(file.path(r, "runs"), recursive = TRUE); job <- job_new(); fx <- list(.path = "config/fx.yml"); ship <- list(.path = "config/ship.yml")
  job_run(job, r, "report A", function() stop("no such figure"), owner = "results"); expect_identical(wait(job, r), "failed")
  job_run(job, r, "layers", function() "ok", owner = "layers"); expect_identical(wait(job, r), "finished")
  o <- job_outcome(job, "results", fx); expect_identical(o$state, "failed"); expect_match(o$message, "no such figure"); expect_identical(o$action, "report A")   # the bar shows the layers job now
  expect_identical(job_outcome(job, c("texts", "layers"), fx)$state, "finished"); expect_null(job_outcome(job, "texts", fx))
  b <- job_new(); job_ended_init(b, r); o2 <- job_outcome(b, "results", fx); expect_identical(o2[c("state", "action", "message")], o[c("state", "action", "message")])   # a new app
  expect_true(nzchar(o2$at)); expect_identical(basename(o2$job_dir), basename(o$job_dir))
  job$ended <- list(x = list(state = "failed", action = "of ship", owner = "results", config = "ship.yml", at = "2026-01-01 00:00:00"))
  expect_null(job_outcome(job, "results", fx)); expect_identical(job_outcome(job, "results", ship)$action, "of ship")
  job_run(job, r, "report B", function() Sys.sleep(20), owner = "results"); expect_null(job_outcome(job, "results", fx))                    # its button is used again
  job_cancel(job, r); expect_identical(job_outcome(job, "results", fx)$state, "cancelled")
})

test_that("a failure names the reason and the log, in the job bar too; a finished job links to its files under reports/out only", {
  h <- html(wb_job_outcome_ui(list(state = "failed", action = "Report", message = "REPORT: pdf failed", at = "2026-12-26 10:00:00", job_dir = file.path(P$root, "runs", "jobs", "x")), P$root, "en"))
  for (t in c('role="alert"', "Failed 2026-12-26 10:00: Report", "REPORT: pdf failed", "runs/jobs/x/log.txt")) expect_match(h, t, fixed = TRUE)
  expect_match(html(wb_job_outcome_ui(list(state = "failed", action = "x", message = NULL, job_dir = P$root), P$root, "nl")), "Geen reden|Er is geen reden")
  js <- list(state = "failed", busy = FALSE, action = "Report", message = "REPORT: pdf failed\nmore"); b <- html(wb_job_bar_ui(js, "en"))
  expect_match(b, "REPORT: pdf failed", fixed = TRUE); expect_no_match(b, "more")
  d <- file.path(P$root, "reports", "out"); dir.create(d, recursive = TRUE, showWarnings = FALSE); f <- file.path(d, "a b.html"); writeLines("x", f); g <- file.path(P$root, "secret.txt"); writeLines("x", g)
  expect_match(html(wb_out_link(P$root, f)), 'href="wb_out/a%20b.html"', fixed = TRUE)
  expect_no_match(html(wb_out_link(P$root, g)), "href"); expect_no_match(html(wb_out_link(P$root, file.path(d, "..", "..", "secret.txt"))), "href"); expect_null(wb_out_link(P$root, file.path(d, "gone.html")))
  jd <- file.path(P$root, "runs", "jobs", "y"); dir.create(jd, recursive = TRUE); saveRDS(f, file.path(jd, "result.rds"))
  h <- html(wb_job_outcome_ui(list(state = "finished", action = "Report", job_dir = jd, at = ""), P$root, "en", wb_job_files(P$root)(list(job_dir = jd), "en")))
  expect_match(h, "Finished: Report", fixed = TRUE); expect_match(h, 'href="wb_out/', fixed = TRUE)
})

test_that("every screen with a job button shows how that job ended", {
  src <- function(f) paste(readLines(file.path(root, "R", f), warn = FALSE), collapse = "\n")
  for (f in c("mod_data.R", "mod_setup.R", "mod_texts.R", "mod_classes.R", "mod_batches.R", "mod_design.R", "mod_results.R")) { s <- src(f)
    own <- unique(regmatches(s, gregexpr('owner = "[a-z_]+", fn = ', s))[[1]]); own <- sub('.*"([a-z_]+)".*', "\\1", own); expect_true(length(own) > 0, info = f)
    for (o in own) expect_true(grepl(sprintf('wb_job_outcome\\(job, [^,]*(, "[a-z_]+"\\))?.*"%s"', o), s) , info = paste(f, o))
    out <- unique(sub("output\\$([a-z_]+) <- wb_job_outcome.*", "\\1", regmatches(s, gregexpr("output\\$[a-z_]+ <- wb_job_outcome", s))[[1]]))
    for (o in out) expect_true(grepl(sprintf('uiOutput(ns("%s"))', o), s, fixed = TRUE), info = paste(f, o)) }
})

test_that("primary buttons on the screens have the padding and the corners of those in the navigation bar", {
  css <- paste(readLines(file.path(root, "inst", "www", "workbench.css"), warn = FALSE), collapse = "\n")
  rule <- function(sel) { x <- regmatches(css, regexpr(paste0("\n", gsub(".", "\\.", sel, fixed = TRUE), "\\{[^}]*\\}"), css)); sort(strsplit(sub("\\}.*", "", sub(".*\\{", "", x)), ";")[[1]]) }
  a <- rule(".wb-nav .primary"); b <- rule(".wb-screen .primary.action-button"); expect_true(all(a %in% b))
})

test_that("a class without a title of its own shows the titles of a few of its codes, the largest first; a class with a title does not", {
  skel <- list(codes = data.table(code = c("1", "11", "12", "13", "14", "15", "2", "21"), title_x = c(NA, "Alpha", "Beta", "Gamma", "Delta", NA, "Own title", "Sub"), parent = c(NA, "1", "1", "1", "1", "1", NA, "2")))
  cfg <- list(labels = list(target_rule = list(kind = "prefix", n = 1L))); counts <- data.table(code = c("11", "12", "13", "14", "15", "21"), role = "train", n = c(1, 9, 5, 7, 20, 3))
  swap("proj_target", function(cfg, x) substr(x, 1, 1))
  t <- classification_class_table(cfg, skel, counts)
  expect_identical(t[code == "1"]$examples[[1]], c("Beta", "Delta", "Gamma")); expect_identical(t[code == "2"]$examples[[1]], character())
  h <- html(shiny::tags$td(.data_no_title(5, t[code == "1"]$examples[[1]], "en"))); expect_match(h, "Beta .+ Delta .+ Gamma"); expect_match(h, "5 codes"); expect_match(h, "\u2026")
  expect_match(html(shiny::tags$td(.data_no_title(24, character(), "en"))), "24 codes")
})

test_that("Setup: the two sample fields share one aligned grid, and the tab itself says that the setup is locked", {
  l <- function(locked) html(wb_subtabs_ui("data", "setup", "en", .setup_mark(list(setup = list(locked = locked)), "en")))
  expect_match(l(TRUE), "Setup.*<span class=\"wb-pill wb-lock\">locked</span>"); expect_no_match(l(FALSE), "wb-lock"); expect_no_match(l(NULL), "wb-lock")
  cfg <- P$cfg; suppressWarnings(suppressMessages(health_run(cfg, P$root))); ac <- shiny::reactiveVal(cfg)
  shiny::testServer(setup_server, args = list(root = P$root, job = NULL, active_cfg = ac, lang = function() "en"), { session$flushReact(); h <- html(output$fixes)
    g <- regmatches(h, regexpr('(?s)<div class="wb-fields">.*?</div>\\s*</div>\\s*</td>', h, perl = TRUE)); expect_match(g, "-es_min"); expect_match(g, "-es_target")
    expect_match(h, "min. per class"); expect_no_match(h, "width: ?(90|110)px") })
})

test_that("the legend stands below the plot area and inside the figure, for few, many and very long rows, alone and side by side", {
  ev <- data.table(doc_id = 1:40, true_rank = rep(c(1, 2, 3, NA), 10), hit1 = rep(c(TRUE, FALSE), 20), p = seq(0.01, 0.99, length.out = 40), weight = 1, true = "a", pred1 = "a")
  rows <- list(one = "1. tf-idf", six = paste0(1:6, ". ", c("majority", "tf-idf", "stemming -> tf-idf(max over codes)", "BM25", "kNN", "fastText")),
               long = paste0(1:3, ". ", strrep("logreg + fastText + BM25 -> ensemble_select -> ", 3)))
  f <- tempfile(fileext = ".png"); for (size in list(c(520, 320), c(1056, 460))) for (n in names(rows)) { cv <- stats::setNames(rep(list(ev), length(rows[[n]])), rows[[n]])
    grDevices::png(f, size[1], size[2]); if (size[1] > 1000) graphics::par(mfrow = c(1, 2)); g <- list(attr(results_plot_topk(cv, "en"), "legend"), attr(results_plot_coverage(cv, "en"), "legend")); grDevices::dev.off()
    for (x in g) { expect_lt(x$top, x$plot_bottom); expect_gte(x$bottom, 0); expect_lte(x$right, 1.02) } }
})

test_that("a run says how long it still takes only when every row to come was timed before, and gives the running row its measured time", {
  f <- design_save(design_new(P$cfg, P$root, "eta", "majority\ntf-idf"), P$cfg, P$root); got <- list(); jp <- list()
  swap("job_progress", function(stage = NULL, progress = NULL, note = NULL, even = FALSE, eta_s = NULL, item = NULL) { jp[[length(jp) + 1L]] <<- list(stage = stage, eta = eta_s, item = item); invisible(TRUE) })
  run <- function() { got <<- list(); jp <<- list(); suppressWarnings(suppressMessages(design_run(P$cfg, P$root, f, sample_n = 50L, progress = function(stage, p, el, eta) got[[length(got) + 1L]] <<- eta))) }
  run(); rows <- Filter(function(x) !is.null(x$item), jp); expect_length(rows, 2L)
  expect_true(all(is.na(vapply(rows, function(x) x$eta, 0)))); expect_true(is.na(rows[[2]]$item$estimate_s))                                         # the first run: nothing measured, so nothing is said
  expect_no_match(rows[[2]]$stage, "ETA")
  ix <- design_time_index(P$cfg, P$root); want <- design_measured_seconds(P$cfg, P$root, lapply(c("majority", "tf-idf"), design_parse_row, "research"), 42); expect_false(anyNA(want))
  Sys.sleep(1.1); run(); rows <- Filter(function(x) !is.null(x$item), jp); expect_equal(rows[[1]]$eta, sum(want), tolerance = 0.5); expect_true(rows[[2]]$item$estimate_s >= 0); expect_identical(rows[[2]]$item$n, 2L)
  expect_true(is.na(design_measured_seconds(P$cfg, P$root, list(design_parse_row("fastText", "research")), 42)))
})

test_that("Design: the running row stands out, fills only with a measured time, and the name field is the last thing before Run", {
  ac <- shiny::reactiveVal(P$cfg); job <- rjob(); d <- file.path(P$root, "runs", "design", "fx", "x", "1"); dir.create(d, recursive = TRUE); jd <- file.path(P$root, "runs", "jobs", "z"); dir.create(jd, recursive = TRUE)
  jsonlite::write_json(list(rows = data.frame(row = 1:2, text = c("majority", "tf-idf"), state = c("done", "running"))), file.path(d, "status.json"))
  item <- function(est) .status_write(file.path(jd, "status.json"), list(action = "d", owner = "design", stage = "row 2/2: tf-idf", progress = 0.5, run_dir = d, item = list(n = 2L, estimate_s = est, t0 = as.numeric(Sys.time()) - 30)))
  swap("job_busy", function(job) identical(job$state, "running"))
  shiny::testServer(design_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(dsl = "majority\ntf-idf", name = "n", objective = "top1", sample = 10000, llm_calls = 0, llm_tokens = 0); session$elapse(500)
    expect_no_match(html(output$cost), "10,000"); expect_match(html(output$cost), sprintf("(%d records)", as.integer(design_dev_available(P$cfg, P$root))), fixed = TRUE)   # F15
    item(120); job$id <- "z"; job$job_dir <- jd; job$status_file <- file.path(jd, "status.json"); job$owner <- "design"; job$state <- "running"; session$flushReact(); st$run_dir <- d; session$flushReact(); session$elapse(1100)
    h <- html(output$parsed); expect_match(h, "prow st-running"); expect_match(h, "animation-duration:120.0s;animation-delay:-3", fixed = TRUE); expect_match(h, "an earlier run took")
    expect_identical(lengths(regmatches(h, gregexpr('class="fill"', h))), 1L)
    item(NA); session$elapse(1100); session$flushReact(); h <- html(output$parsed); expect_match(h, "prow st-running"); expect_no_match(h, 'class="fill"')                # no measurement: no filling
    st$run_owner <- "design"; session$elapse(1100); expect_match(html(output$cost), "no time left shown")
  })
  u <- html(design_ui("design")); p <- function(x) regexpr(x, u, fixed = TRUE)[1]
  expect_true(p("design-llm_tokens") < p("wb-design-name")); expect_true(p("wb-design-name") < p('id="design-name"') && p('id="design-name"') < p('id="design-run"')); expect_match(u, "Name of this design")
})

test_that("texts: no example of a duplicate that occurs once; the routing error says on how many records; how to read a paired difference", {
  f <- function(n) html(wb_health_flag_ui(list(level = "green", key = "health.duplicates", params = list("0%", "3D animator", n, 2269)), "en"))
  expect_no_match(f(1L), "3D animator"); expect_match(f(1L), "No duplicate texts"); expect_match(f(1L), "2,269"); expect_match(f(3L), "3D animator")
  ev <- data.table(doc_id = 1:10, p = c(rep(0.95, 4), rep(0.2, 6)), weight = 2, pred1 = "a", true = "a", hit1 = c(TRUE, TRUE, TRUE, FALSE, rep(TRUE, 6)))
  x <- results_routing(ev, 0.9); expect_identical(x$auto_n, 4L); expect_equal(x$auto_records, 8)                                        # records looked at, not their weight
  for (l in c("en", "nl", "de")) { expect_match(i18n("results.rt_err", "25%", 4, lang = l), "25% *,? .*4"); expect_match(i18n("results.paired_read", lang = l), "A.*B.*0") }
  s <- paste(readLines(file.path(root, "R", "mod_results.R"), warn = FALSE), collapse = "\n"); expect_match(s, "results.paired_line[^\n]*\n[^\n]*results.paired_read")
})

test_that("a computed paired difference stays on the screen when a job ends", {
  suppressWarnings(suppressMessages(screen4_script(P$cfg, P$root, "pair", "majority\nlogreg"))); job <- rjob()
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = shiny::reactiveVal(P$cfg), lang = function() "en"), {
    session$setInputs(design = "pair_v1"); session$flushReact(); h0 <- html(output$paired); expect_match(h0, "paired_out")
    n <- 0L; o <- shiny::observe({ pair_rows(); n <<- n + 1L }); session$flushReact(); expect_identical(n, 1L)
    for (s in c("running", "finished")) { job$owner <- "results"; job$state <- s; job$tick <- job$tick + 1L; session$elapse(5000); session$flushReact() }
    expect_identical(n, 1L); expect_identical(html(output$paired), h0) })
  s <- paste(readLines(file.path(root, "R", "mod_results.R"), warn = FALSE), collapse = "\n"); expect_match(s, "output$paired <- shiny::renderUI({ t <- pair_rows()", fixed = TRUE)   # drawn from the rows alone
})
