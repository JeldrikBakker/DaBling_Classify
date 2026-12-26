# Task 17 part F -- choosing a project (R/projects.R): the files that come with the workbench are never written, an existing
# config/config.yml is kept and open first, every project keeps its own setup, runs, labels and model choice, a job belongs
# to the project it was started for, and missing input files are named. The real app is in test-app-projects.R.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

# one folder with the user's own config.yml (project "mine"), a read-only project "ship" and one whose data are not there
.two <- function(own = TRUE) { P <- fixture_project(); r <- P$root; dir.create(file.path(r, "config"), showWarnings = FALSE)
  put <- function(name, file, f = identity, head = "# written by hand") { c <- P$cfg; c$.root <- NULL; c$policy <- list(information = "research"); c$project$name <- name
    c$paths$splits <- file.path("splits", name); c <- f(c); writeLines(c(head, yaml::as.yaml(c)), file.path(r, "config", file), useBytes = TRUE) }
  if (own) put("mine", "config.yml"); put("ship", "ship.yml")
  put("gone", "gone.yml", function(c) { c$files <- NULL; c$paths$train <- "elsewhere/train_x.parquet"; c$paths$test <- "test_x.parquet"; c })
  file.copy(file.path(root, "config", c("schema.yml", "example.yml")), file.path(r, "config")); list(root = r, cfg = P$cfg) }
.cfgdir <- function(r) file.path(r, "config")
.sha <- function(r, f) vapply(file.path(.cfgdir(r), f), function(p) digest::digest(file = p, algo = "sha256"), "", USE.NAMES = FALSE)
.live_job <- function() do.call(shiny::reactiveValues, as.list(job_new()))
.html <- function(x) paste(as.character(x$html), collapse = "")
.lock <- function(c, r) { p <- project_save(setup_lock(c, r), r); load_config(path = p, root = r) }

test_that("no file of config/ that is in git counts as the app's own", {
  skip_if(!dir.exists(file.path(root, ".git")) || !nzchar(Sys.which("git")), "not a git checkout")
  f <- processx::run("git", c("-C", root, "ls-files", "config"))$stdout; f <- grep("\\.yml$", strsplit(f, "\r?\n")[[1]], value = TRUE); expect_gte(length(f), 5L)
  for (x in f) expect_false(project_file_own(file.path(root, x)), info = x)
  ig <- processx::run("git", c("-C", root, "check-ignore", "config/ship.local.yml", "config/ship.local.backup_20260101_000000.yml", "config/config.yml"), error_on_status = FALSE)$stdout
  expect_length(strsplit(trimws(ig), "\r?\n")[[1]], 3L)                                       # working copies and backups never reach git
})

test_that("an existing config/config.yml is the open project; opening, locking, unlocking, switching and the external switch leave every read-only file byte-identical", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; ro <- c("ship.yml", "gone.yml", "schema.yml", "example.yml"); h <- .sha(r, ro)
  expect_identical(project_current_file(r), "config.yml"); a <- .lock(project_start(r), r); expect_identical(basename(a$.path), "config.yml"); mine <- .sha(r, "config.yml")
  l <- project_list(r); expect_identical(vapply(l, function(x) x$file, ""), c("gone.yml", "config.yml", "ship.yml")); expect_true(l[[2]]$locked)
  p <- project_open(r, "ship.yml"); expect_identical(basename(p), "ship.local.yml"); expect_identical(.sha(r, "ship.local.yml"), h[1])            # a copy, byte for byte
  expect_identical(.sha(r, "config.yml"), mine)
  b <- project_start(r); expect_identical(project_name(b), "ship"); b <- .lock(b, r); expect_identical(basename(b$.path), "ship.local.yml"); expect_false(identical(.sha(r, "ship.local.yml"), h[1]))
  b <- load_config(path = project_save(setup_unlock(b), r), root = r); b <- .lock(b, r); proj_set_external(b$.path, TRUE, "test"); expect_true(proj_external_allowed(project_start(r)))
  project_open(r, "config.yml"); expect_true(isTRUE(project_start(r)$setup$locked)); expect_identical(.sha(r, "config.yml"), mine)                # back: its own locked setup
  expect_error(project_open(r, "ship.yaml")); expect_error(project_open(r, "schema.yml")); expect_error(project_open(r, "../x.yml"))
  s <- .sha(r, "ship.local.yml"); project_open(r, "ship.yml"); expect_identical(.sha(r, "ship.local.yml"), s); expect_true(isTRUE(project_start(r)$setup$locked))      # the copy is used again, not made anew
  expect_identical(.sha(r, ro), h); expect_identical(vapply(project_list(r), function(x) x$file, ""), c("gone.yml", "config.yml", "ship.local.yml"))
})

test_that("project_save never writes into a file that is not the app's own, nor over another project's file", {
  r <- .two()$root; h <- .sha(r, c("ship.yml", "config.yml")); c <- load_config(path = file.path(r, "config", "ship.yml"), root = r)
  expect_identical(basename(project_save(c, r)), "ship.local.yml"); expect_identical(basename(project_save(c, r)), "ship_2.local.yml")
  c$.path <- NULL; expect_identical(basename(project_save(c, r)), "ship_3.local.yml")                                                             # a new project with a name in use
  c$project$name <- "fresh"; p <- project_save(c, r); expect_identical(basename(p), "fresh.yml"); expect_true(project_file_own(p))                 # the app's own file: saved in place from now on
  expect_identical(project_save(load_config(path = p, root = r), r), p); expect_identical(.sha(r, c("ship.yml", "config.yml")), h)
})

test_that("start: the remembered project, else config.yml, else none; per folder; a file that cannot be read is named, not opened", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two(own = FALSE)$root; expect_null(project_start(r)); expect_null(project_current_file(r))
  project_open(r, "ship.yml"); r2 <- .two()$root; expect_identical(project_current_file(r), "ship.local.yml"); expect_identical(project_current_file(r2), "config.yml")
  unlink(file.path(r, "config", "ship.local.yml")); expect_null(project_start(r))                                                                  # the copy was removed by hand
  writeLines(c("project: [", "  x: {"), file.path(r2, "config", "broken.yml")); writeLines("a: b", file.path(r2, "config", "config.yml"))
  l <- project_list(r2); bad <- vapply(l, function(x) !is.na(x$error), NA); expect_setequal(vapply(l, function(x) x$file, "")[bad], c("broken.yml", "config.yml"))
  expect_null(project_start(r2)); expect_error(project_open(r2, "broken.yml")); expect_identical(readLines(file.path(r2, "config", "config.yml")), "a: b")
})

test_that("a config.yml made from a read-only project is that project's working copy: one entry, so no second set of splits", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; file.copy(file.path(r, "config", "ship.yml"), file.path(r, "config", "config.yml"), overwrite = TRUE)
  expect_identical(vapply(project_list(r), function(x) x$file, ""), c("gone.yml", "config.yml"))
})

test_that("a changed source is reported; a fresh copy keeps the old one under a backup name that is not listed", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; project_open(r, "ship.yml"); .lock(project_start(r), r); it <- function() Filter(function(x) x$file == "ship.local.yml", project_list(r))[[1]]
  expect_false(it()$changed); f <- file.path(r, "config", "ship.yml"); ln <- readLines(f, encoding = "UTF-8"); con <- file(f, "wb"); writeLines(enc2utf8(ln), con, sep = "\r\n", useBytes = TRUE); close(con)
  expect_false(it()$changed)                                                                                                                       # other line ends only
  cat("# new\n", file = f, append = TRUE); expect_true(it()$changed); old <- .sha(r, "ship.local.yml"); b <- project_refresh(r, "ship.local.yml")
  expect_identical(.sha(r, b), old); expect_identical(.sha(r, "ship.local.yml"), .sha(r, "ship.yml")); expect_false(it()$changed); expect_false(b %in% project_files(r))
  expect_error(project_refresh(r, "config.yml"))                                                                                                  # the user's own file has no source: never replaced
})

test_that("missing input files are named with the folder they belong in; the Data screen shows them and does not fail", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; project_open(r, "gone.yml"); c <- project_start(r); m <- project_missing_files(c, r)
  expect_true(all(c("train_x.parquet", "test_x.parquet") %in% m$file)); expect_identical(m$folder[m$file == "train_x.parquet"], normalizePath(file.path(r, "elsewhere"), mustWork = FALSE))
  expect_identical(nrow(project_missing_files(load_config(path = file.path(r, "config", "config.yml"), root = r), r)), 0L)
  shiny::testServer(data_server, args = list(root = r, job = .live_job(), active_cfg = shiny::reactiveVal(c), lang = function() "en"), {
    session$flushReact(); h <- .html(output$missing); expect_match(h, "train_x.parquet"); expect_match(h, normalizePath(file.path(r, "elsewhere"), mustWork = FALSE), fixed = TRUE)
    expect_match(.html(output$projects), "open now"); expect_match(.html(output$page), "title|Data") })
})

test_that("Data screen: the list, Open (reload), and what happens to a running job", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; n <- 0L; job <- .live_job()
  shiny::testServer(data_server, args = list(root = r, job = job, active_cfg = shiny::reactiveVal(project_start(r)), lang = function() "en", reload = function() n <<- n + 1L), {
    session$flushReact(); h <- .html(output$projects); expect_match(h, "config/config.yml"); expect_match(h, "data-file=\"config.yml\" data-current=\"yes\""); expect_match(h, "config/ship.yml"); expect_no_match(h, "these jobs continue")
    jd <- file.path(r, "runs", "jobs", "j"); dir.create(jd, recursive = TRUE); writeLines(as.character(Sys.getpid()), file.path(jd, "pid"))
    job$id <- "j"; job$root <- r; job$job_dir <- jd; job$action <- "Long job"; job$project <- "mine"; job$config <- "config.yml"; job$state <- "running"; job$tick <- 1L; session$flushReact()
    expect_match(.html(output$projects), "Long job \\(mine\\).*these jobs continue for the project they were started for")
    session$setInputs(project_open = list(f = "ship.yml", n = 1)); expect_identical(n, 1L); expect_identical(project_current_file(r), "ship.local.yml") })
})

test_that("a job notes its project; screens of another project ignore its end; the bar says whose it is", {
  r <- .two()$root; id <- job_enqueue(r, "A job", function() 1, args = list(root = r, cfg_path = file.path(r, "config", "config.yml")), queue = TRUE); job_enqueue(r, "No project", function() 1)
  q <- job_queue(r); expect_identical(q$project, c("mine", "")); expect_identical(q$config, c("config.yml", "")); j <- job_new(); .job_bind(j, r, id); expect_identical(j$project, "mine")
  a <- load_config(path = file.path(r, "config", "config.yml"), root = r); b <- load_config(path = file.path(r, "config", "ship.yml"), root = r)
  expect_true(job_is_for(j, a)); expect_false(job_is_for(j, b)); expect_true(job_is_for(job_new(), b))
  js <- job_status(j, r); bar <- function(cf) as.character(wb_job_bar_ui(js, "en", config = cf)); expect_match(bar("ship.local.yml"), "A job (project mine)", fixed = TRUE); expect_no_match(bar("config.yml"), "(project", fixed = TRUE)
  # a setup job of project "mine" ends while "ship" is open: nothing of "ship" changes
  job <- .live_job(); act <- shiny::reactiveVal(b); h <- .sha(r, c("config.yml", "ship.yml"))
  shiny::testServer(setup_server, args = list(root = r, job = job, active_cfg = act, lang = function() "en"), {
    session$flushReact(); job$owner <- "setup"; job$config <- "config.yml"; job$job_dir <- "x"; job$result <- "v2"; job$state <- "finished"; job$tick <- 1L; session$flushReact()
    expect_null(act()$setup$splits_version) })
  expect_identical(.sha(r, c("config.yml", "ship.yml")), h); expect_false(file.exists(file.path(r, "config", "ship.local.yml")))
  shiny::testServer(results_server, args = list(root = r, job = job, active_cfg = act, lang = function() "en"), {
    session$flushReact(); job$owner <- "results"; job$message <- "secret of mine"; job$state <- "failed"; job$job_dir <- r; job$tick <- 2L; session$flushReact(); expect_no_match(.html(output$job_outcome), "secret of mine")
    act(a); session$flushReact(); expect_match(.html(output$job_outcome), "secret of mine") })
})

test_that("Settings: each project keeps its own provider and model, also when the provider cannot be reached", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json"), OPENAI_API_KEY = NA); r <- .two()$root
  ch <- list(mine = list(provider = "ollama", model = "m1", embedding_model = "e1"), ship = list(provider = "openai_compat", model = "m2")); user_setting_set("llm_choice", ch)
  for (f in c("config.yml", "ship.yml", "config.yml")) { act <- shiny::reactiveVal(load_config(path = project_open(r, f), root = r)); w <- ch[[project_name(shiny::isolate(act()))]]
    httr2::with_mocked_responses(function(req) httr2::response(status_code = 404), shiny::testServer(settings_server, args = list(root = r, job = NULL, active_cfg = act, lang = function() "en"), {
      session$flushReact(); expect_match(.html(output$page), sprintf("value=\"%s\" selected", w$provider)); session$setInputs(provider = w$provider)
      session$setInputs(chat_model = "(none)"); session$setInputs(emb_model = "(none)"); session$flushReact(); expect_identical(user_setting_get("llm_choice", list()), ch); expect_identical(llm_effective_cfg(act())$llm$model, w$model) })) }
})

test_that("Settings: the external-data switch goes to a working copy for a read-only file in config/, and stays in a file elsewhere", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; f <- file.path(r, "config", "ship.yml"); h <- .sha(r, "ship.yml"); e <- tempfile(fileext = ".yml"); file.copy(f, e)
  for (p in c(f, e)) { n <- list.files(.cfgdir(r)); shiny::testServer(settings_server, args = list(root = r, job = NULL, active_cfg = shiny::reactiveVal(load_config(path = p, root = r)), lang = function() "en"), {
      session$flushReact(); session$setInputs(external = TRUE, ext_reason = "a reason of this test", ext_save = 1) })
    expect_identical(setdiff(list.files(.cfgdir(r)), n), if (p == f) "ship.local.yml" else character()) }
  expect_identical(.sha(r, "ship.yml"), h); expect_match(paste(readLines(e), collapse = "\n"), "a reason of this test"); expect_match(paste(readLines(file.path(r, "config", "ship.local.yml")), collapse = "\n"), "a reason of this test")
})

test_that("scripts are unchanged: load_config() ignores the choice made in the app", {
  withr::local_envvar(WB_USER_SETTINGS = tempfile(fileext = ".json")); r <- .two()$root; project_open(r, "ship.yml")
  expect_identical(basename(load_config(root = r)$.path), "config.yml"); expect_identical(basename(load_config(path = file.path(r, "config", "ship.yml"), root = r)$.path), "ship.yml")
  unlink(file.path(r, "config", "config.yml")); expect_identical(basename(load_config(root = r)$.path), "example.yml")
})
