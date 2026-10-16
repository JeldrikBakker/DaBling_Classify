# R/project_state.R -- what the shell shows about the active project: the status card (sets, unique texts,
# test texts seen in train, open flags, test-set uses) and the per-step status of the stepper. Read-only: it
# never writes splits/ or data/processed/ (D-C5). Cheap enough to compute when a project is loaded.
# Until task 10 builds the health check, "open flags" is 0 and "unique texts" is a direct count of the
# normalised primary text of the train file. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.ps_cache <- new.env(parent = emptyenv())

# the header name: project.name when the config gives one, else the config file's name
project_name <- function(cfg) {
  nm <- cfg$project$name
  if (is.character(nm) && length(nm) == 1L && nzchar(trimws(nm))) return(trimws(nm))
  p <- cfg$.path %||% ""
  if (nzchar(p)) tools::file_path_sans_ext(basename(p)) else NA_character_
}

.ps_splits_dir <- function(cfg, root) file.path(root, cfg$paths$splits %||% "splits")

# number of times the locked test set has been used for a REAL evaluation: distinct runs with a test read that
# is not a regression-gate run and not a sample-mode run (a run logs two scope lines, so count run ids).
lockbox_uses <- function(root) {
  f <- file.path(root, "runs", "lockbox_access.jsonl")
  if (!file.exists(f)) return(0L)
  ll <- readLines(f, warn = FALSE); ll <- ll[nzchar(ll)]
  recs <- lapply(ll, function(x) tryCatch(jsonlite::fromJSON(x), error = function(e) NULL))
  recs <- Filter(Negate(is.null), recs)
  if (!length(recs)) return(0L)
  keep <- vapply(recs, function(j) { sc <- j$scope %||% ""; !identical(sc, "regression") && !grepl("_sample$", sc) }, logical(1))
  length(unique(vapply(recs[keep], function(j) j$run_id %||% NA_character_, character(1))))
}

# distinct normalised primary texts of the train file (train + dev material), cached per file state.
# Blank texts (NA, empty or white space only - the profile's own definition) are NOT texts: they are left out of
# both the unique count and the total and reported apart, so the card and the task-01 profile agree on the denominator.
project_unique_texts <- function(cfg, root) {
  p <- tryCatch(proj_path(root, cfg$paths$train), error = function(e) NA_character_)
  if (is.na(p) || !file.exists(p)) return(list(unique = NA_integer_, total = NA_integer_, blank = NA_integer_))
  key <- paste(p, file.info(p)$size, as.numeric(file.info(p)$mtime))
  if (!is.null(.ps_cache[[key]])) return(.ps_cache[[key]])
  res <- tryCatch({
    col <- proj_role_col(cfg, "primary")
    x <- arrow::read_parquet(p, col_select = tidyselect::all_of(col))[[1]]
    blank <- is.na(x) | !nzchar(trimws(x))
    list(unique = length(unique(proj_normalise_text(x[!blank], proj_text_locale(cfg)))), total = sum(!blank), blank = sum(blank))
  }, error = function(e) list(unique = NA_integer_, total = NA_integer_, blank = NA_integer_))
  .ps_cache[[key]] <- res; res
}

project_status <- function(cfg, root) {
  if (is.null(cfg)) return(list(loaded = FALSE))
  sd <- .ps_splits_dir(cfg, root)
  man <- tryCatch(jsonlite::read_json(file.path(sd, "manifest.json"), simplifyVector = FALSE), error = function(e) NULL)
  counts <- man$counts
  sealed <- !is.null(man$content_sha256$train) && !is.null(man$content_sha256$test)
  overlap <- tryCatch({ tid <- arrow::read_parquet(file.path(sd, "test_ids.parquet"), col_select = "seen_in_train")
                        mean(tid$seen_in_train) }, error = function(e) NA_real_)
  u <- project_unique_texts(cfg, root)
  enrich_f <- cfg$paths$class_enrich %||% ""
  has_enrich <- nzchar(enrich_f) && file.exists(proj_path(root, enrich_f))
  rd <- list.dirs(file.path(root, "runs"), recursive = FALSE)
  rd <- rd[grepl("/[0-9]{8}_[0-9]{6}_", rd)]
  has_results <- any(file.exists(file.path(rd, "summary.json")))
  st <- list(
    data    = if (sealed) "done" else "todo",
    enrich  = if (!sealed) "blocked" else if (has_enrich) "done" else "todo",
    label   = if (!sealed) "blocked" else "todo",
    design  = if (!sealed) "blocked" else "todo",
    results = if (!sealed) "blocked" else if (has_results) "done" else "todo")
  list(loaded = TRUE, name = project_name(cfg), splits_sealed = sealed,
       sets = list(train = if (!is.null(counts)) counts$train + counts$dev else NA_integer_,
                   dev = counts$dev %||% NA_integer_, test = counts$test %||% NA_integer_),
       unique = u$unique, total = u$total, blank = u$blank, overlap = overlap, flags = 0L,
       lockbox = lockbox_uses(root), steps = st)
}
