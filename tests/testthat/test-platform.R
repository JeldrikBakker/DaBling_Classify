# Task 17 part A -- what the first Windows test found: the lockfile, the machine's CPU and RAM, the plugins' Python, paths
# relative to the project root. The Windows branches are tested here with their inputs replaced; the real thing runs in
# .github/workflows/windows.yml. Offline.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("renv.lock: png in the repository's spelling; no package tied to a repository of one platform", {
  p <- jsonlite::read_json(file.path(root, "renv.lock"))$Packages
  expect_identical(p$png$Version, "0.1-9")
  rep <- vapply(p, function(x) x$Repository %||% "", "")
  expect_identical(names(rep)[grepl("__linux__", rep, fixed = TRUE)], character())
})

test_that("machine_info: one function for environment.json and the hardware block; no /proc read and no warning where there is none", {
  m <- expect_silent(machine_info())
  expect_identical(environment_fingerprint()[c("cpu_model", "ram_gb")], list(cpu_model = m$cpu, ram_gb = m$ram_gb))
  h <- expect_silent(design_hardware()); expect_identical(h[c("cpu", "ram_gb")], m)
  # Linux: the text of /proc, as before
  ci <- tempfile(); mi <- tempfile(); writeLines(c("processor\t: 0", "model name\t: Test CPU @ 2.10GHz", "processor\t: 1", "model name\t: Test CPU @ 2.10GHz"), ci); writeLines("MemTotal:       16384000 kB", mi)
  expect_identical(machine_info(win = FALSE, ci, mi), list(cpu = "Test CPU @ 2.10GHz", ram_gb = 15.6))
  # Windows: PowerShell is asked; the files of /proc are not
  asked <- character(); ask <- function(cmd, args) { asked <<- c(asked, cmd); if (grepl("TotalPhysicalMemory", args[3])) "68643450880" else "AMD Ryzen 9" }
  expect_silent(w <- machine_info(win = TRUE, "/no/cpuinfo", "/no/meminfo", ask)); expect_identical(w, list(cpu = "AMD Ryzen 9", ram_gb = 63.9)); expect_identical(unique(asked), "powershell")
  # nothing answers: NA, no warning
  none <- function(cmd, args) NA_character_
  expect_silent(n <- machine_info(win = FALSE, "/no/cpuinfo", "/no/meminfo", none)); expect_true(is.na(n$cpu) && is.na(n$ram_gb))
})

test_that("the plugins' Python: .venv on both platforms; the Microsoft Store stub is no Python", {
  r <- tempfile("proj"); none <- function(n) c(x = "")
  mk <- function(...) { f <- file.path(r, ".venv", ...); dir.create(dirname(f), recursive = TRUE); file.create(f); f }
  expect_true(is.na(.plugin_python_path(r, none)))
  b <- mk("bin", "python"); expect_identical(.plugin_python_path(r, none), b); unlink(file.path(r, ".venv"), recursive = TRUE)
  s <- mk("Scripts", "python.exe"); expect_identical(.plugin_python_path(r, none), s); unlink(file.path(r, ".venv"), recursive = TRUE)
  stub <- function(n) c(x = paste0("C:\\Users\\Someone\\AppData\\Local\\Microsoft\\WindowsApps\\", n, ".exe"))
  expect_true(is.na(.plugin_python_path(r, stub, function(p) "Python was not found; run without arguments to install from the Microsoft Store", win = TRUE)))
  expect_match(.plugin_python_path(r, stub, function(p) "Python 3.12.4", win = TRUE), "python3.exe", fixed = TRUE)          # a real Python from the Store
  real <- tempfile(); file.create(real)                                                        # python3 is the stub, python a real one
  expect_identical(.plugin_python_path(r, function(n) if (n == "python3") stub(n) else c(x = real), function(p) "", win = TRUE), real)
  if (requireNamespace("reticulate", quietly = TRUE)) {
    keep <- .plugin_python_path; assign(".plugin_python_path", function(root) NA_character_, envir = globalenv()); on.exit(assign(".plugin_python_path", keep, envir = globalenv()))
    expect_silent(x <- .plugin_python(r)); expect_false(x$ok); expect_match(x$reason, "no Python found") }
})

test_that("proj_rel: relative to the root on both platforms, never a regular expression", {
  expect_identical(proj_rel("/a/b.c+(1)", c("/a/b.c+(1)/runs/x", "/a/bXc/runs/x"), win = FALSE), c("runs/x", "/a/bXc/runs/x"))
  expect_identical(proj_rel("C:\\Users\\Some.One\\proj", c("C:\\Users\\Some.One\\proj\\data\\e.json", "C:/Users/Some.One/proj/data/e.json", "c:/users/some.one/PROJ/data/E.json", "D:\\x\\e.json"), win = TRUE),
                   c("data/e.json", "data/e.json", "data/E.json", "D:\\x\\e.json"))
  p <- fixture_project(); expect_identical(proj_rel(p$root, human_edits_path(p$cfg, p$root)), "data/processed/fx/layers/human_edits.json")
})

test_that("no regular expression is built from a folder path in R/, scripts/, reports/ and app.R", {
  f <- c(list.files(file.path(root, c("R", "scripts", "reports")), pattern = "\\.(R|qmd)$", full.names = TRUE), file.path(root, "app.R"))
  bad <- unlist(lapply(f, function(x) { l <- readLines(x, warn = FALSE); k <- grepl("(sub|gsub|grepl|grep|regexpr|strsplit)\\((paste0|sprintf|file\\.path)\\([^)]*(root|getwd|normalizePath|tempdir|dirname)\\b", l) & !grepl("fixed = TRUE", l, fixed = TRUE)
    if (any(k)) sprintf("%s:%d", basename(x), which(k)) }))
  expect_identical(bad, NULL)
})

test_that("parquet files are read without mapping them into memory: Windows cannot overwrite a mapped file (error 1224)", {
  f <- tempfile(fileext = ".parquet"); d <- data.frame(id = as.character(1:50000), x = runif(50000)); arrow::write_parquet(d, f)
  x <- pq_read(f); expect_equal(as.data.frame(x), d); expect_identical(names(pq_read(f, col_select = "x")), "x")
  arrow::write_parquet(d[1:10, ], f); expect_identical(nrow(pq_read(f)), 10L)            # on Windows this is where a mapped file fails
  expect_identical(x$id[50000], "50000"); expect_true(file.remove(f))
  src <- c(list.files(file.path(root, "R"), pattern = "\\.R$", full.names = TRUE), file.path(root, "app.R"))   # one way to read, everywhere in the engine
  hit <- unlist(lapply(src, function(p) grep("(^|[^\"])\\bread_parquet\\(", sub("#.*$", "", readLines(p, warn = FALSE)), value = TRUE)))
  expect_length(grep("mmap = FALSE", hit, fixed = TRUE, invert = TRUE, value = TRUE), 0L)
})

test_that("17_suite.R started outside UTF-8 says so and runs the tests in UTF-8 (task 17 part C)", {
  skip_on_os("windows")                                          # R on Windows is always in UTF-8 here (R >= 4.2)
  r <- run_rscript(c(file.path("scripts", "17_suite.R"), "--only", "text-locale", "--jobs", "1", "--timeout", "3", "--out", tempfile("suite")), wd = root, env = c(LC_ALL = "C"))
  expect_true(any(grepl("the locale 'C' is not UTF-8; the tests run in .*UTF-?8", r$out, ignore.case = TRUE)), info = paste(r$out, collapse = "\n")); expect_identical(r$status, 0L)
  expect_true(any(grepl("^SUITE: 1 files, .* 0 failed, 0 errors", r$out)))
})

test_that("on Windows a lock that renv leaves behind does not stop a background job: .Rprofile turns the sandbox off there", {
  run <- function(os, env = "") { e <- new.env(); e$.Platform <- list(OS.type = os); e$source <- function(...) NULL; o <- NULL; e$options <- function(...) { o <<- c(o, list(...)); invisible(NULL) }
    e$Sys.getenv <- function(x, ...) if (identical(x, "RENV_CONFIG_SANDBOX_ENABLED")) env else Sys.getenv(x, ...)
    for (x in parse(file.path(root, ".Rprofile"))) eval(x, e); o }
  expect_false(run("windows")$renv.config.sandbox.enabled); expect_null(run("windows", "TRUE")$renv.config.sandbox.enabled); expect_null(run("unix")$renv.config.sandbox.enabled)
  # the real thing: the lock of a process that lives on (this one). With the sandbox on, renv waits without end
  sb <- tempfile("sb"); withr::local_envvar(RENV_PATHS_SANDBOX = sb, RENV_CONFIG_AUTOLOADER_ENABLED = NA, RENV_CONFIG_SANDBOX_ENABLED = if (.Platform$OS.type == "windows") NA else "FALSE")
  lock <- paste0(getFromNamespace("renv_paths_sandbox", "renv")(), ".lock"); dir.create(lock, recursive = TRUE); on.exit(unlink(lock, recursive = TRUE), add = TRUE)
  writeLines(c(sprintf("Host: %s", Sys.info()[["nodename"]]), sprintf("Pid: %i", Sys.getpid())), file.path(lock, "owner"))
  p <- withr::with_dir(root, callr::r_bg(function() "renv" %in% loadedNamespaces())); p$wait(60000); expect_false(p$is_alive()); if (p$is_alive()) p$kill() else expect_true(p$get_result())   # renv did start
})
