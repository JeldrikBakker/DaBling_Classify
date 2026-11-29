# scripts/11d_make_reference.R -- make a full run a regression reference in tests/reference (task 16 part B, reviewer
# decisions 1-4). Re-referencing is a REVIEWER DECISION (D-C1): run this only with the decision, a documented cause, and
# the diff in docs/DECISIONS.md; afterwards scripts/11c_reference_manifest.R writes the manifest entry.
#
#   Rscript scripts/11d_make_reference.R --run runs/<id> --cause "<why>" [--archive tests/reference_windows/<name>] [--record-env-now]
#
# Copies the files the gate reads (no predictions) and the run's record files, INCLUDING environment.json (CPU, OS, R,
# compiler and flags, libc, BLAS / LAPACK; decision 4: every reference keeps its platform). A run made before task 16 has
# no environment.json: --record-env-now records the current machine instead, and only when the run's session_info.txt
# shows the same R version and OS (the run was made here). An existing reference of the same method and project is refused
# unless --archive names where it goes (kept for comparison, outside tests/reference, never gated). Never reads data.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
source(file.path("R", "load_engine.R")); suppressWarnings(load_engine("."))
run <- opt("--run"); cause <- opt("--cause"); archive <- opt("--archive")
if (is.null(run) || !dir.exists(run)) stop("--run <run dir> is required", call. = FALSE)
if (is.null(cause) || !nzchar(trimws(cause))) stop("--cause \"<why>\" is required (D-C1)", call. = FALSE)
meta <- jsonlite::read_json(file.path(run, "run_meta.json")); sm <- jsonlite::read_json(file.path(run, "summary.json"))
if (!identical(meta$mode, "full")) stop(run, ": not a full run", call. = FALSE)
rc <- yaml::read_yaml(file.path(run, "config.yml"))
# a reference belongs to the run's project by its project name; references older than project names (task 11) by the
# train file (as scripts/11c_reference_manifest.R)
same_project <- function(d) { c <- yaml::read_yaml(file.path(d, "config.yml"))
  if (!is.null(c$project$name)) identical(c$project$name, rc$project$name) else identical(c$paths$train, rc$paths$train) }
proj <- function(d) yaml::read_yaml(file.path(d, "config.yml"))$project$name %||% "(no project name)"
REF_FILES <- c("summary.json", "config.yml", "run_meta.json", "session_info.txt", "hardware.json", "environment.json", "model_tuning.json",
               "eval_metrics.json", "eval_bootstrap.json", "eval_calibration.json", "eval_cost.json", "per_division.json", "per_division.parquet",
               "block00.json", "strata.json", "confusion_top20.json", "confusion.parquet", "reliability.json", "coverage_curve.json",
               "coverage_curve.parquet", "eval_docs.parquet")
ref_root <- file.path("tests", "reference")
old <- Filter(function(d) { s <- tryCatch(jsonlite::read_json(file.path(d, "summary.json")), error = function(e) NULL)
  !is.null(s) && identical(s$method, sm$method) && same_project(d) }, list.dirs(ref_root, recursive = FALSE))
if (length(old) && is.null(archive)) stop(sm$method, " already has a reference (", paste(old, collapse = ", "), "): name --archive <dir>", call. = FALSE)
env_src <- file.path(run, "environment.json"); env_now <- NULL
if (!file.exists(env_src)) {
  if (!"--record-env-now" %in% args) stop(run, " has no environment.json (made before task 16): --record-env-now records this machine", call. = FALSE)
  si <- readLines(file.path(run, "session_info.txt")); fp <- environment_fingerprint()
  same <- any(grepl(paste0("R version ", fp$r_version, " "), si, fixed = TRUE)) && any(grepl(fp$os, si, fixed = TRUE))
  if (!same) stop("the run's session_info.txt shows another R version or OS than this machine: its environment cannot be recorded here", call. = FALSE)
  env_now <- c(fp, list(recorded = "at referencing time on the machine that made the run (the run predates environment.json)"))
}
dest <- file.path(ref_root, basename(run)); if (dir.exists(dest)) stop(dest, " exists", call. = FALSE)
for (d in old) { dir.create(dirname(archive), showWarnings = FALSE, recursive = TRUE)
  if (dir.exists(archive)) stop(archive, " exists", call. = FALSE)
  if (!file.rename(d, archive)) stop("could not move ", d, " to ", archive, call. = FALSE)
  writeLines(c(sprintf("Former regression reference of %s (%s), run %s; replaced by %s on %s.", sm$method, proj(run), basename(d), basename(run), format(Sys.Date())),
               paste("Cause:", cause), "Kept for comparison only: not under tests/reference, so the gate and lockbox_check never use it."),
             file.path(archive, "ARCHIVED.txt"))
  cat("archived", d, "->", archive, "\n") }
dir.create(dest, recursive = TRUE)
for (f in REF_FILES) { src <- file.path(run, f)
  if (identical(f, "environment.json") && !is.null(env_now)) { jsonlite::write_json(env_now, file.path(dest, f), auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null"); next }
  if (file.exists(src)) file.copy(src, file.path(dest, f)) else cat("  (not in the run:", f, ")\n") }
cat(sprintf("reference %s: %s %s, %d files; cause: %s\nnext: Rscript scripts/11c_reference_manifest.R --cause \"...\" --runs %s\n",
            dest, proj(run), sm$method, length(list.files(dest)), cause, run))
