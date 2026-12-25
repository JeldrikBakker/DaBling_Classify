# helper (auto-sourced by testthat): the REAL app in a temporary copy of the workbench, for the browser tests
# (test-app-browser.R, test-app-still.R). APP_ROOT is the workbench under test.
APP_ROOT <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)                      # a helper does not see the test file's root
if (!file.exists(file.path(APP_ROOT, "renv.lock"))) APP_ROOT <- getwd()
.node_ok <- function() nzchar(Sys.which("node")) && identical(suppressWarnings(system2("node", c("-e", shQuote("require('playwright')")), stdout = FALSE, stderr = FALSE)), 0L)

# a project copy for the app: the fixture project with the workbench code next to it (the app's root is the code root)
app_tree <- function() {
  P <- fixture_project(); cfg <- P$cfg; cfg$.root <- NULL; cfg$policy <- list(information = "research")
  p <- intake_save_config(cfg, "config", root = P$root)
  list(root = P$root, cfg = load_config(path = p, root = P$root), cfg_path = p)
}
add_code <- function(r, from = APP_ROOT) {
  for (d in c("R", "inst", "prompts")) file.copy(file.path(from, d), r, recursive = TRUE)
  for (f in c("app.R", "renv.lock")) file.copy(file.path(from, f), r)
  file.copy(file.path(from, "config", "schema.yml"), file.path(r, "config"))
}
app_start <- function(r, port, env) {
  p <- processx::process$new(file.path(R.home("bin"), "Rscript"), c("-e", sprintf("shiny::runApp('.', port = %d, launch.browser = FALSE)", port)),
         wd = r, stdout = file.path(r, "app_test.log"), stderr = "2>&1", cleanup = TRUE,
         env = c("current", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep), env))
  t0 <- Sys.time(); u <- sprintf("http://127.0.0.1:%d/", port)
  repeat { ok <- suppressWarnings(tryCatch({ con <- url(u); on.exit(close(con)); length(readLines(con, n = 1L, warn = FALSE)) > 0 }, error = function(e) FALSE))
    if (ok || !p$is_alive() || difftime(Sys.time(), t0, units = "secs") > 120) break; Sys.sleep(0.5) }
  testthat::expect_true(ok, info = paste(utils::tail(readLines(file.path(r, "app_test.log"), warn = FALSE), 20), collapse = "\n"))
  p
}
browser <- function(u, ...) {
  out <- suppressWarnings(system2("node", c(file.path(APP_ROOT, "tests", "browser", "app_job.js"), u, ...), stdout = TRUE, stderr = TRUE))
  ln <- utils::tail(grep("^(OK|FAIL) ", out, value = TRUE), 1L); if (!length(ln)) ln <- paste("FAIL (no answer):", paste(utils::tail(out, 5), collapse = " | "))
  ln
}
# a free port; seeded by the process, because the fixture sets R's seed and two test files at the same time would get one port
app_port <- function() { set.seed(Sys.getpid() + as.integer(Sys.time()) %% 1e6L); httpuv::randomPort() }
