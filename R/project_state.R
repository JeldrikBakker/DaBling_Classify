# R/project_state.R -- what the shell shows about the active project: the status card (sets, unique texts,
# test texts seen in train, open flags, test-set uses) and the per-step status of the stepper. Read-only: it
# never writes splits/ or data/processed/ (D-C5). Cheap enough to compute when a project is loaded.
# Until task 10 part D builds the health check, "open flags" is 0; "unique texts" comes from the unit-table
# manifest (part B). No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

.ps_cache <- new.env(parent = emptyenv())

# the header name: project.name when the config gives one, else the config file's name
project_name <- function(cfg) {
  nm <- cfg$project$name
  if (is.character(nm) && length(nm) == 1L && nzchar(trimws(nm))) return(trimws(nm))
  p <- cfg$.path %||% ""
  if (nzchar(p)) sub("\\.local$", "", tools::file_path_sans_ext(basename(p))) else NA_character_     # a working copy has its source's name
}

.ps_splits_dir <- function(cfg, root) file.path(root, cfg$paths$splits %||% "splits")

# number of times the locked test set has been used for a REAL evaluation: distinct runs with a test read that
# is not a regression-gate run and not a sample-mode run (a run logs two scope lines, so count run ids).
LOCKBOX_NOT_COUNTED <- c("regression", "export-validation")
lockbox_uses <- function(root) {
  f <- file.path(root, "runs", "lockbox_access.jsonl")
  if (!file.exists(f)) return(0L)
  ll <- readLines(f, warn = FALSE); ll <- ll[nzchar(ll)]
  recs <- lapply(ll, function(x) tryCatch(jsonlite::fromJSON(x), error = function(e) NULL))
  recs <- Filter(Negate(is.null), recs)
  if (!length(recs)) return(0L)
  # not counted: gate runs, sample runs, and export validations (task 14b, reviewer: predictions compared with stored ones,
  # no metric -- logged and visible, not a measurement; computing a metric would make it a promotion)
  keep <- vapply(recs, function(j) { sc <- j$scope %||% ""; !sc %in% LOCKBOX_NOT_COUNTED && !grepl("_sample$", sc) }, logical(1))
  length(unique(vapply(recs[keep], function(j) j$run_id %||% NA_character_, character(1))))
}

# unique texts of the train file, read from the unit-table manifest (task 10 part B): never computed on the fly.
# Blank texts (D-D1) are not texts: left out of both the unique count and the total and reported apart. The manifest
# counts only when it was built for the CURRENT file content and mapping (sha256 cached per file size + mtime);
# otherwise the card says "not yet computed" and offers the button that builds it (units_write_project, as a job).
.ps_file_sha <- function(p) {
  fi <- file.info(p); key <- paste("sha", p, fi$size, as.numeric(fi$mtime))
  if (is.null(.ps_cache[[key]])) .ps_cache[[key]] <- digest::digest(file = p, algo = "sha256")
  .ps_cache[[key]]
}
project_unique_texts <- function(cfg, root) {
  none <- list(unique = NA_integer_, total = NA_integer_, blank = NA_integer_, computed = FALSE, overlap = NA_real_)
  man <- tryCatch(units_manifest(cfg, root), error = function(e) NULL); s <- man$sets$train
  p <- tryCatch(proj_path(root, cfg$paths$train), error = function(e) NA_character_)
  if (is.null(s) || is.na(p) || !file.exists(p)) return(none)
  if (!identical(s$file_sha256, .ps_file_sha(p)) || !identical(man$mapping_sha256, .units_mapping_hash(cfg)))
    return(utils::modifyList(none, list(stale = TRUE)))
  list(unique = as.integer(s$unique_texts), total = as.integer(s$nonblank_records), blank = as.integer(s$blank_records),
       computed = TRUE, overlap = man$overlap_test_in_train$share %||% NA_real_)
}

project_status <- function(cfg, root) {
  if (is.null(cfg)) return(list(loaded = FALSE))
  sd <- .ps_splits_dir(cfg, root)
  man <- tryCatch(jsonlite::read_json(file.path(sd, "manifest.json"), simplifyVector = FALSE), error = function(e) NULL)
  counts <- man$counts
  sealed <- !is.null(man$content_sha256$train) && !is.null(man$content_sha256$test)
  u <- project_unique_texts(cfg, root)
  overlap <- if (!is.na(u$overlap)) u$overlap else
    tryCatch({ tid <- pq_read(file.path(sd, "test_ids.parquet"), col_select = "seen_in_train")
               mean(tid$seen_in_train) }, error = function(e) NA_real_)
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
       unique = u$unique, total = u$total, blank = u$blank, units_computed = isTRUE(u$computed), units_stale = isTRUE(u$stale),
       overlap = overlap, flags = tryCatch(health_open_flags(health_read(cfg, root)), error = function(e) NA_integer_),
       lockbox = lockbox_uses(root), steps = st)
}
