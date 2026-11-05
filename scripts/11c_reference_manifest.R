# scripts/11c_reference_manifest.R -- writes the layer entries of the regression reference manifest
# (tests/reference/layers_manifest.json; task 13 part 0c). Re-referencing is a REVIEWER DECISION (D-C1): run this only
# with a documented cause, and put the diff it prints into docs/DECISIONS.md.
#
#   Rscript scripts/11c_reference_manifest.R --cause "<why>" --runs <run dir> [<run dir> ...] [--reference <id>] [--manifest <path>]
#
# Each run must be a FULL run; its project (config.yml), method (summary.json) and layers (layers_used.json) give one entry
# project -> method -> {reference, layers: the rung's layers with version + content hash, cause, written}. --reference names
# the reference of the entry (default: the matching tests/reference/<run> for the method, else "documented:<run id>").
# Nothing else is changed; the script never reads data.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
source(file.path("R", "load_engine.R")); suppressWarnings(load_engine("."))
cause <- opt("--cause"); if (is.null(cause) || !nzchar(trimws(cause))) stop("--cause \"<why>\" is required (D-C1: re-referencing needs a documented cause)", call. = FALSE)
i <- match("--runs", args); if (is.na(i)) stop("--runs <run dir> ... is required", call. = FALSE)
runs <- args[(i + 1L):length(args)]; runs <- runs[seq_len(min(c(which(startsWith(runs, "--")) - 1L, length(runs))))]
path <- opt("--manifest", file.path("tests", "reference", REFERENCE_MANIFEST))
man <- if (file.exists(path)) jsonlite::read_json(path) else list(note = "written by scripts/11c_reference_manifest.R only (D-C1)", projects = list())
refs <- list.files(file.path("tests", "reference"), pattern = "^summary\\.json$", recursive = TRUE, full.names = TRUE)
# a tests/reference run belongs to the project by its project name; references older than project names (task 11) by the train file
same_project <- function(f, proj, train) { c <- yaml::read_yaml(file.path(dirname(f), "config.yml"))
  if (!is.null(c$project$name)) identical(c$project$name, proj) else identical(c$paths$train, train) }
ref_of <- function(m, proj, train) { h <- refs[vapply(refs, function(f) identical(jsonlite::read_json(f)$method, m) && same_project(f, proj, train), TRUE)]
                              if (length(h)) file.path("tests", "reference", basename(dirname(h[1]))) else NULL }
for (d in runs) {
  meta <- jsonlite::read_json(file.path(d, "run_meta.json")); if (!identical(meta$mode, "full")) stop(d, ": not a full run", call. = FALSE)
  rc <- yaml::read_yaml(file.path(d, "config.yml")); proj <- rc$project$name; m <- jsonlite::read_json(file.path(d, "summary.json"))$method
  lu <- if (file.exists(file.path(d, "layers_used.json"))) jsonlite::read_json(file.path(d, "layers_used.json")) else list()
  lu <- lu[!startsWith(names(lu), ".")]
  new <- rung_layers_used(lu, get_method(m)$rung)
  old <- man$projects[[proj]][[m]]$layers %||% list()
  for (id in union(names(old), names(new))) {
    o <- if (is.null(old[[id]])) "-" else sprintf("v%s %s", old[[id]]$version, substr(old[[id]]$content_sha256, 1, 12))
    n <- if (is.null(new[[id]])) "-" else sprintf("v%s %s", new[[id]]$version, substr(new[[id]]$content_sha256, 1, 12))
    cat(sprintf("%-12s %-22s %-18s %-22s -> %s%s\n", proj, m, id, o, n, if (identical(o, n)) "" else "   CHANGED"))
  }
  man$projects[[proj]][[m]] <- list(reference = opt("--reference") %||% ref_of(m, proj, rc$paths$train) %||% paste0("documented:", basename(d)),
                                    run = basename(d), layers = new, cause = cause, written = format(Sys.time(), "%Y-%m-%d %H:%M:%S"))
}
jsonlite::write_json(man, path, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
cat("written:", path, "\n")
