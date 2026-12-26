# Task 14 part C: the OpenML-style export (validates against docs/openml_export_schema.json; the check finds violations),
# the research bundle (reproduces a row's metrics in a clean session, never overwrites), the multi-project block (scaled
# performance, ranks, Friedman, Nemenyi CD; few projects said so), the design report (renders from the script's function,
# its figures equal the screen's; "validated" only for promoted rows).
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project()
DF <- design_save(design_new(P$cfg, P$root, "exp", "majority\nlogreg\nlogreg + fastText -> stack"), P$cfg, P$root)
RUN <- suppressWarnings(suppressMessages(design_run(P$cfg, P$root, DF, sample_n = NULL)))

test_that("the OpenML-style export validates; the schema check finds missing fields, bad patterns and enums", {
  sch <- openml_schema(root); f <- openml_export_row(P$cfg, P$root, RUN$dir, 2L, "dev", tempfile("om"))
  x <- jsonlite::read_json(f); expect_length(json_schema_check(x, sch), 0L)
  expect_identical(x$task$evaluation$split, "dev"); expect_identical(x$flow$resolves_to, "M0b_tfidf_logreg"); expect_match(x$run$predictions$sha256, "^[0-9a-f]{64}$")
  expect_equal(x$run$evaluations$top1$estimate, jsonlite::read_json(file.path(RUN$dir, "row02", "result.json"))$metrics$accuracy)
  expect_true("LiblineaR" %in% vapply(x$flow$blocks[[1]]$packages, `[[`, "", "name"))
  y <- x; y$run$predictions$sha256 <- "nothex"; expect_match(json_schema_check(y, sch), "does not match", all = FALSE)
  y <- x; y$task$evaluation$split <- "train"; expect_match(json_schema_check(y, sch), "is not one of", all = FALSE)
  y <- x; y$flow$design <- NULL; expect_match(json_schema_check(y, sch), "missing design", all = FALSE)
  expect_error(openml_export_row(P$cfg, P$root, RUN$dir, 2L, "test", tempfile()), "no test figures without a promotion")
  pr <- design_promote_row(P$cfg, P$root, DF, 3L, "export test"); ft <- openml_export_row(P$cfg, P$root, RUN$dir, 3L, "test", tempfile("om"))
  z <- jsonlite::read_json(ft); expect_length(json_schema_check(z, sch), 0L); expect_identical(z$run$lockbox$scope, "promotion"); expect_true(is.null(z$flow$resolves_to))
})

test_that("the research bundle reproduces a row's metrics in a clean session (base R only) and is never overwritten", {
  out <- file.path(tempfile("bundles"), "b1"); b <- research_bundle(P$cfg, P$root, RUN$dir, out_dir = out)
  expect_true(all(file.exists(file.path(b, c("README.md", "reproduce_metrics.R", "MANIFEST.json", "rows/row02/eval_docs.csv", "rows/row02/result.json")))))
  expect_true(length(list.files(file.path(b, "promotions"))) >= 1L)                               # the promoted row's run files
  m <- jsonlite::read_json(file.path(b, "MANIFEST.json")); f1 <- m$files[[1]]; expect_identical(digest::digest(file = file.path(b, f1$file), algo = "sha256"), f1$sha256)
  rs <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", "reproduce_metrics.R", "rows/row02"), stdout = TRUE, stderr = TRUE, env = character())
  owd <- setwd(b); on.exit(setwd(owd)); rs <- system2(file.path(R.home("bin"), "Rscript"), c("--vanilla", "reproduce_metrics.R", "rows/row02"), stdout = TRUE, stderr = TRUE); setwd(owd)
  d <- as.numeric(sub("^max abs diff ", "", grep("^max abs diff", rs, value = TRUE))); expect_length(d, 1L); expect_true(d < 1e-12, info = paste(rs, collapse = "\n"))
  expect_error(research_bundle(P$cfg, P$root, RUN$dir, out_dir = out), "never overwritten")
})

test_that("the multi-project block: scaled performance, ranks, Friedman, the Nemenyi CD, few projects said so", {
  Q <- fixture_project(); Q$cfg$project$name <- "second_fixture"; Q$cfg$project$evidence <- "smoke test"
  rows <- "majority\nlogreg\nfastText"                                           # no class layers: the copied fixture has none under its new name
  for (x in list(P, Q)) { f <- design_save(design_new(x$cfg, x$root, "mp", rows), x$cfg, x$root); suppressWarnings(suppressMessages(design_run(x$cfg, x$root, f, sample_n = NULL))) }
  # one root holds both projects' runs in the app; here they live in two fixture roots -> copy the second project's runs over
  file.copy(file.path(Q$root, "runs", "design", "second_fixture"), file.path(P$root, "runs", "design"), recursive = TRUE)
  dir.create(file.path(P$root, "experiments", "second_fixture"), recursive = TRUE, showWarnings = FALSE); file.copy(list.files(file.path(Q$root, "experiments", "second_fixture"), full.names = TRUE), file.path(P$root, "experiments", "second_fixture"))
  mp <- results_multiproject(list(P$cfg, Q$cfg), P$root, "mp")
  expect_equal(mp$N, 2L); expect_equal(mp$k, 3L); expect_equal(mp$cd, 2.343 * sqrt(3 * 4 / (6 * 2)))               # q_0.05(k = 3) sqrt(k (k + 1) / (6 N))
  expect_match(mp$warning, "little power"); expect_setequal(mp$projects$evidence, c("benchmark", "smoke test"))
  per <- mp$per; for (pj in unique(per$project)) { x <- per[project == pj]
    expect_equal(x[canonical == design_parse_row("majority")$canonical]$scaled, 0); expect_equal(max(x$scaled), 1)
    expect_equal(sum(x$rank), 6); expect_true(all(x$rank >= 1 & x$rank <= 3)) }      # average ranks (ties allowed: fixture v2, task 15 part A)
  expect_equal(mp$average$mean_rank, sort(mp$average$mean_rank))
  expect_null(results_multiproject(list(P$cfg), P$root, "mp"))                                                  # one project: no block
})

test_that("the design report renders (HTML) from the script's function; its figures equal the screen's; 'validated' only for promoted rows", {
  skip_if(!nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  fj <- tempfile(fileext = ".json"); out <- tempfile("rep")
  f <- render_design_report(P$cfg, P$root, RUN$dir, formats = "html", out_dir = out, figures_out = fj)
  expect_true(file.exists(f)); h <- paste(readLines(f, warn = FALSE), collapse = "\n")
  rep <- as.data.table(jsonlite::read_json(fj, simplifyVector = TRUE)); gui <- results_table(P$cfg, P$root, RUN$dir, compute = FALSE)
  for (k in c("top1", "top1_lo", "top1_hi", "top10", "coverage95", "macro_f1", "test_top1")) expect_equal(rep[[k]], gui[[k]], tolerance = 1e-12, info = k)
  expect_match(h, "validated: 1 promoted row"); expect_match(h, "validated (promoted", fixed = TRUE); expect_match(h, "Error framework"); expect_match(h, "Sign-off")
  expect_false(grepl('href="[^"]*\\.(pdf|docx)"', h))                    # HTML only: no "Other formats" links to files that were not made
})

test_that("the HTML's 'Other formats' links point at the PDF and Word files next to it (task 15 part B)", {
  skip_if(!nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  out <- tempfile("rep"); f <- render_design_report(P$cfg, P$root, RUN$dir, formats = c("html", "pdf", "docx"), out_dir = out)
  h <- paste(readLines(f[1], warn = FALSE), collapse = "\n")
  hrefs <- sub('^href="(.*)"$', "\\1", regmatches(h, gregexpr('href="[^"]*\\.(pdf|docx)"', h))[[1]])
  expect_setequal(hrefs, basename(f[2:3])); expect_true(all(file.exists(file.path(out, hrefs))))
})

test_that("the screen: Make report and Export run as the one background job and list their output", {
  skip_if(!nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  wait <- function() { t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 300) { job_poll(job, P$root); Sys.sleep(0.5) }; job_poll(job, P$root) }
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "exp_v1", rep_formats = "html", rep_go = 1); expect_identical(job$owner, "results"); wait()
    expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$results, 10), collapse = "\n"))
    session$setInputs(exp_openml = 1); wait(); expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$results, 10), collapse = "\n"))
    session$flushReact(); h <- paste(as.character(output$outputs$html), collapse = ""); expect_match(h, "\\.html"); expect_match(h, "openml")
  })
})

# ---- task 17 part B: a failing report says why, and one failing format does not take the others with it --------------------------
test_that("quarto_error_text: Quarto's own error, without its colours, its progress lines and its stack trace", {
  out <- c("\033[32mpandoc \033[39m", "  to: html", "", "\033[91mERROR: Refusing to remove directory", "C:/Users/me/AppData/Local/Temp/report1/x_files", "that isn't a subdirectory of", "C:\\Users\\ME~1\\AppData\\Local\\Temp\\report1\033[39m", "", "Stack trace:", "    at safeRemoveDirSync")
  expect_identical(quarto_error_text(paste(out, collapse = "\r\n")), paste(out[4:7], collapse = "\n") |> gsub(pattern = "\033\\[[0-9]*m", replacement = ""))
  expect_match(quarto_error_text("processing file: x\nQuitting from lines 3-4 [t]\nError in `f()`:\n! no such figure\nBacktrace:\n 1. f()"), "^Quitting from lines 3-4.*no such figure$")
  expect_identical(quarto_error_text("just this\n"), "just this")
})

test_that("one failing format does not discard the others: they are delivered, the failed one is named with Quarto's message, its full output is in the log", {
  skip_if(!nzchar(Sys.which("quarto")), "Quarto CLI not installed")
  real <- quarto::quarto_render; rs <- file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"); boom <- tempfile(fileext = ".R")
  writeLines(c("cat('typst output line\\n')", "message('ERROR: the typst step broke\\nStack trace:\\n    at nowhere')", "quit(status = 3)"), boom)
  testthat::local_mocked_bindings(quarto_render = function(..., output_format) if (output_format == "typst") get("quarto_run", asNamespace("quarto"))(c("--vanilla", boom), quarto_bin = rs, echo = TRUE)
                                                                               else real(..., output_format = output_format), .package = "quarto")
  out <- tempfile("rep"); fj <- tempfile(fileext = ".json"); e <- NULL
  log <- capture.output(e <- tryCatch(render_design_report(P$cfg, P$root, RUN$dir, formats = c("html", "pdf", "docx"), out_dir = out, figures_out = fj), error = identity))
  expect_s3_class(e, "wb_report_failed"); expect_identical(tools::file_ext(e$files), c("html", "docx")); expect_true(all(file.exists(e$files))); expect_true(file.exists(fj))
  expect_match(conditionMessage(e), "pdf failed; made: html, docx", fixed = TRUE); expect_match(conditionMessage(e), "pdf: ERROR: the typst step broke", fixed = TRUE); expect_no_match(conditionMessage(e), "Stack trace")
  expect_true(any(grepl("typst output line", log))); expect_true(any(grepl("at nowhere", log)))                      # the whole output, for the log
  h <- paste(readLines(e$files[1], warn = FALSE), collapse = "\n")                                              # HTML last: it links to Word only
  expect_match(h, 'href="[^"]*\\.docx"'); expect_no_match(h, 'href="[^"]*\\.pdf"')
})

test_that("the screen shows why its job failed, and where the whole log is", {
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  shiny::testServer(results_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(design = "exp_v1"); session$flushReact(); expect_null(output$job_outcome)
    job_run(job, P$root, action = "Report: exp_v1", owner = "results", fn = function() stop("REPORT: html failed\nhtml: ERROR: Refusing to remove directory", call. = FALSE))
    t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 60) { job_poll(job, P$root); Sys.sleep(0.2) }; job_poll(job, P$root); session$flushReact()
    expect_identical(job$state, "failed"); h <- paste(as.character(output$job_outcome$html), collapse = "")
    expect_match(h, "Failed [0-9: -]+: Report: exp_v1"); expect_match(h, "ERROR: Refusing to remove directory"); expect_match(h, "runs/jobs/[^/]+/log\\.txt") })
})
