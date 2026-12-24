options(renv.config.synchronized.check = FALSE)
# Windows: packages from a dated snapshot that has binaries of most locked versions (CRAN keeps binaries of the newest
# versions only; duckdb 1.5.6 from source fails or takes long; task 17 part A). The versions stay those of renv.lock.
# RENV_CONFIG_REPOS_OVERRIDE overrules it.
if (.Platform$OS.type == "windows" && !nzchar(Sys.getenv("RENV_CONFIG_REPOS_OVERRIDE")))
  options(renv.config.repos.override = c(CRAN = "https://packagemanager.posit.co/cran/2026-10-01"))
source("renv/activate.R")
