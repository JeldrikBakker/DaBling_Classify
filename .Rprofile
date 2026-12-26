options(renv.config.synchronized.check = FALSE)
# Windows: packages from a dated snapshot that has binaries of most locked versions (CRAN keeps binaries of the newest
# versions only; duckdb 1.5.6 from source fails or takes long; task 17 part A). The versions stay those of renv.lock.
# RENV_CONFIG_REPOS_OVERRIDE overrules it.
if (.Platform$OS.type == "windows" && !nzchar(Sys.getenv("RENV_CONFIG_REPOS_OVERRIDE")))
  options(renv.config.repos.override = c(CRAN = "https://packagemanager.posit.co/cran/2026-10-01"))
# Windows: no renv sandbox (task 17 part E+G). At the start of every R process renv makes a lock folder in the user folder and
# removes it again; on Windows that fails while another program has the file in it open. The lock then belongs to a process that
# lives on (the app), and every process started after it waits without end: a background job "runs" and never does anything.
# The packages are still those of the project library. RENV_CONFIG_SANDBOX_ENABLED overrules it.
if (.Platform$OS.type == "windows" && !nzchar(Sys.getenv("RENV_CONFIG_SANDBOX_ENABLED"))) options(renv.config.sandbox.enabled = FALSE)
source("renv/activate.R")
