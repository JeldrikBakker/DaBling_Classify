# helper (auto-sourced by testthat): the GUI = script parity umbrella of task 15 part A. Two identical project copies
# (A for the GUI path, B for the script path); after each screen the whole project tree of A is compared with B's,
# byte for byte, after stripping ONE explicit list of volatile fields (reviewer, task 15 plan, answer 2; the same list is
# in docs/DECISIONS.md). Nothing else is normalised.
suppressMessages({library(data.table); library(jsonlite)})

PARITY_VOLATILE <- list(
  # JSON / YAML keys (at any depth) whose values are clock times, durations, process ids or machine state
  keys = c("time", "timestamp", "created", "created_at", "started", "finished", "ended", "saved", "saved_at", "locked_at", "at", "when", "date",
           "elapsed", "elapsed_s", "seconds", "wall_s", "cpu_s", "user_s", "system_s", "duration", "duration_s", "stage_times", "timings",
           "pid", "job_dir", "hardware", "session", "texts_per_second", "sha256_zip",
           "sealed", "seen_at", "fit_s", "predict_s", "last_seconds", "total_seconds", "wall_seconds", "wall_by_stage",
           "fit_seconds", "predict_seconds", "seconds_per_1000_docs", "method_timings"),
  # hashes OF files that contain a volatile field (a splits manifest holds its seal time; a design file holds that
  # manifest's hash; a rendered report holds its render time): the values are mapped A <-> B from the two copies' own
  # aligned files (.par_hash_pairs) to one placeholder, not stripped; also the sha256 of a splits manifest / a report file itself
  derived_hashes = c("manifest_sha256", "splits_sha256", "design_sha256"),
  # the per-file hashes and sizes in an export's MANIFEST.json: each file itself is compared
  manifest_lists = "MANIFEST\\.json$",
  # parquet columns with the same meaning
  columns = c("time", "timestamp", "created", "at", "duration_s", "seconds", "elapsed"),
  # inside strings: a clock time (README, notes) -> <TIME>; in strings and relative paths: a time-stamped id -> <ID>;
  # the copy's own project root -> <ROOT>
  time_pattern = "[0-9]{4}-[0-9]{2}-[0-9]{2}[ T][0-9]{2}:[0-9]{2}(:[0-9]{2}(\\.[0-9]+)?)?",
  id_pattern = "[0-9]{8}_[0-9]{6}(_[0-9a-f]{6})?|[0-9]{14}\\.[0-9]{3}_[0-9a-f]{8}",   # run / job / batch / promotion ids; label file names
  # whole files that are machine or clock state by nature (not results): R session info, hardware fingerprint, zips (their
  # entries carry file times; the zipped folder itself is compared), job status folders (GUI path only), pid files
  files = c("session_info\\.txt$", "hardware\\.json$", "\\.zip$", "(^|/)runs/jobs(/|$)", "\\.pid$", "(^|/)timings\\.json$",
            "(^|/)ft_train_log\\.txt$",    # task 16 part B: fastText's training progress log (words/sec/thread: machine speed, not a result)
            "(^|/)environment\\.json$"),   # task 16 part B, decision 4: the run's platform record (CPU, OS, compiler, libc, BLAS)
  # rendered reports: only the embedded figures are compared (the HTML carries the render time and the copy's paths)
  report = "^reports/out/.*\\.html$"
)

parity_project <- function(name = "fx") {
  tmp <- tempfile("par"); dir.create(file.path(tmp, "runs"), recursive = TRUE); dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  all <- as.data.table(arrow::read_parquet(file.path(.fixture_code_root(), "tests", "fixtures", "mini_nace.parquet"))); all[, company_name := ""]
  arrow::write_parquet(all[split == "train"], file.path(tmp, "train.parquet")); arrow::write_parquet(all[split == "test"], file.path(tmp, "test.parquet"))
  cfg <- fixture_cfg(tmp); cfg$.root <- NULL; cfg$project <- list(name = name); cfg$labels$coders <- list("coder_01", "coder_02")
  p <- intake_save_config(cfg, name, root = tmp); list(root = tmp, cfg_path = p, cfg = load_config(path = p, root = tmp))
}

.PAR <- new.env()   # the derived-hash map of the comparison in progress: value -> placeholder (both copies' values map to the same one)
.par_norm_str <- function(x, root) { x <- gsub(root, "<ROOT>", x, fixed = TRUE); x <- gsub(normalizePath(root), "<ROOT>", x, fixed = TRUE)
  mp <- .PAR$map %||% character(); for (h in names(mp)) { x <- gsub(h, mp[[h]], x, fixed = TRUE); x <- gsub(substr(h, 1, 12), paste0(mp[[h]], "~12"), x, fixed = TRUE) }
  x <- gsub(PARITY_VOLATILE$time_pattern, "<TIME>", x); gsub(PARITY_VOLATILE$id_pattern, "<ID>", x) }
.par_strip <- function(x, root, manifest = FALSE) {
  if (is.list(x)) { if (!is.null(names(x))) x <- x[!names(x) %in% c(PARITY_VOLATILE$keys, if (manifest) c("sha256", "bytes"))]; return(lapply(x, .par_strip, root = root, manifest = manifest)) }
  if (is.character(x)) .par_norm_str(x, root) else x
}
# the derived hashes of one aligned file pair: the values under PARITY_VOLATILE$derived_hashes, a design file's own
# content_sha256 (experiments/), and the sha256 of a splits manifest file or a rendered report itself
.par_hash_pairs <- function(fa, fb, rel) {
  ext <- tolower(tools::file_ext(fa)); out <- character()
  if (grepl("(^|/)splits/.*manifest\\.json$", rel) || grepl(PARITY_VOLATILE$report, rel)) out <- c(out, stats::setNames(digest::digest(file = fb, algo = "sha256"), digest::digest(file = fa, algo = "sha256")))
  if (!ext %in% c("json", "yml", "yaml")) return(out)
  rd <- function(f) if (ext == "json") jsonlite::read_json(f) else yaml::read_yaml(f)
  walk <- function(a, b, acc) { if (is.list(a) && is.list(b) && !is.null(names(a))) for (k in intersect(names(a), names(b))) {
      if (k %in% PARITY_VOLATILE$derived_hashes && is.character(a[[k]]) && is.character(b[[k]]) && length(a[[k]]) == 1L) acc <- c(acc, stats::setNames(b[[k]], a[[k]]))
      else acc <- walk(a[[k]], b[[k]], acc) } else if (is.list(a) && is.list(b)) for (i in seq_len(min(length(a), length(b)))) acc <- walk(a[[i]], b[[i]], acc)
    acc }
  a <- tryCatch(rd(fa), error = function(e) NULL); b <- tryCatch(rd(fb), error = function(e) NULL); if (is.null(a) || is.null(b)) return(out)
  out <- walk(a, b, out)
  if (grepl("^experiments/", rel) && is.character(a$content_sha256) && is.character(b$content_sha256)) out <- c(out, stats::setNames(b$content_sha256, a$content_sha256))
  out
}
.par_content <- function(f, rel, root) {
  ext <- tolower(tools::file_ext(f))
  if (grepl(PARITY_VOLATILE$report, rel)) { h <- paste(readLines(f, warn = FALSE), collapse = "\n")
    return(list(kind = "report figures", v = regmatches(h, gregexpr("data:image/png;base64,[A-Za-z0-9+/=]+", h))[[1]])) }
  if (ext == "json") return(list(kind = "json", v = .par_strip(jsonlite::read_json(f), root, manifest = grepl(PARITY_VOLATILE$manifest_lists, rel))))
  if (ext == "jsonl") return(list(kind = "jsonl", v = lapply(readLines(f, warn = FALSE), function(l) .par_strip(jsonlite::parse_json(l), root))))
  if (ext %in% c("yml", "yaml")) return(list(kind = "yaml", v = .par_strip(yaml::read_yaml(f), root)))
  raw <- readBin(f, "raw", file.info(f)$size)
  if (ext == "rds") return(list(kind = "rds (read)", v = .par_strip(.par_rds(readRDS(f)), root)))
  if (ext == "parquet") { d <- as.data.table(arrow::read_parquet(f)); vc <- intersect(names(d), PARITY_VOLATILE$columns)
    if (!length(vc)) return(list(kind = "bytes", v = digest::digest(raw, algo = "sha256", serialize = FALSE)))
    d[, (vc) := NULL]; for (k in names(d)) if (is.character(d[[k]])) set(d, j = k, value = .par_norm_str(d[[k]], root))
    return(list(kind = "parquet without volatile columns", v = d)) }
  if (ext %in% c("md", "txt", "r", "csv", "tsv", "log", "qmd", "html", "lock", "") && !any(raw == as.raw(0)))   # text: the copy's root is the only difference allowed
    return(list(kind = "text", v = .par_norm_str(rawToChar(raw), root)))
  list(kind = "bytes", v = digest::digest(raw, algo = "sha256", serialize = FALSE))
}
# an R object for comparison: environments and functions (fitted R6 models, closures) as their contents, recursively
.par_rds <- function(x, depth = 0L) {
  if (depth > 8L) return("<deep>")
  if (is.environment(x)) return(.par_rds(as.list(x, all.names = TRUE, sorted = TRUE), depth + 1L))
  if (is.function(x) || inherits(x, "formula")) return(paste(deparse(x), collapse = "\n"))     # a formula / closure: its text (its environment is the session's)
  if (is.list(x)) { a <- attributes(x); y <- lapply(x, .par_rds, depth = depth + 1L); attributes(y) <- a[setdiff(names(a), c("class", ".Environment"))]; return(y) }
  x
}
# the project tree of a copy: relative paths with time-stamped ids replaced, volatile files left out
parity_tree <- function(root, sub = ".") {
  f <- list.files(file.path(root, sub), recursive = TRUE, all.files = TRUE, no.. = TRUE); f <- if (sub == ".") f else file.path(sub, f)
  f <- f[!grepl(paste(PARITY_VOLATILE$files, collapse = "|"), f)]
  data.table(rel = f, pkey = gsub(PARITY_VOLATILE$id_pattern, "<ID>", f))[order(pkey, rel)]
}
# compare A (GUI) and B (script): a table of every file with its kind and whether it is equal; extra / missing files count as different
parity_compare <- function(rootA, rootB, sub = ".") {
  a <- parity_tree(rootA, sub); b <- parity_tree(rootB, sub)
  a[, k := seq_len(.N), by = pkey]; b[, k := seq_len(.N), by = pkey]
  m <- merge(a, b, by = c("pkey", "k"), all = TRUE, suffixes = c("_a", "_b"))
  pr <- unlist(lapply(which(!is.na(m$rel_a) & !is.na(m$rel_b)), function(i) .par_hash_pairs(file.path(rootA, m$rel_a[i]), file.path(rootB, m$rel_b[i]), m$rel_a[i])))
  pr <- pr[!duplicated(names(pr)) & names(pr) != pr]; .PAR$map <- c(stats::setNames(sprintf("<DH%d>", seq_along(pr)), names(pr)), stats::setNames(sprintf("<DH%d>", seq_along(pr)), unname(pr)))
  .PAR$pairs <- pr
  m[, c("kind", "same") := { r <- mapply(function(ra, rb) {
      if (is.na(ra) || is.na(rb)) return(list("missing on one side", FALSE))
      ca <- .par_content(file.path(rootA, ra), ra, rootA); cb <- .par_content(file.path(rootB, rb), rb, rootB)
      list(ca$kind, identical(ca$v, cb$v)) }, rel_a, rel_b, SIMPLIFY = FALSE)
    list(vapply(r, `[[`, "", 1L), vapply(r, `[[`, TRUE, 2L)) }]
  m[]
}
# the first differing leaves of two parsed contents (for the failure message only)
.par_leaves <- function(a, b, path = "", out = character()) {
  if (length(out) >= 4L) return(out)
  if (is.list(a) && is.list(b)) { ks <- union(names(a) %||% seq_along(a), names(b) %||% seq_along(b))
    for (k in ks) out <- .par_leaves(if (is.numeric(k)) a[[k]] else a[[k]], if (is.numeric(k)) b[[k]] else b[[k]], paste0(path, "/", k), out); return(out) }
  if (!identical(a, b)) out <- c(out, sprintf("%s: %s | %s", path, substr(paste(utils::capture.output(dput(a)), collapse = ""), 1, 120), substr(paste(utils::capture.output(dput(b)), collapse = ""), 1, 120)))
  out
}
parity_detail <- function(rootA, rootB, m) {
  vapply(seq_len(nrow(m)), function(i) { ra <- m$rel_a[i]; rb <- m$rel_b[i]; if (is.na(ra) || is.na(rb)) return(sprintf("%s: %s", m$pkey[i], m$kind[i]))
    ca <- .par_content(file.path(rootA, ra), ra, rootA); cb <- .par_content(file.path(rootB, rb), rb, rootB)
    d <- if (is.list(ca$v) && is.list(cb$v)) .par_leaves(ca$v, cb$v) else if (is.character(ca$v) && is.character(cb$v) && length(ca$v) == 1L) { x <- strsplit(ca$v, "\n")[[1]]; y <- strsplit(cb$v, "\n")[[1]]; j <- which(x[seq_len(min(length(x), length(y)))] != y[seq_len(min(length(x), length(y)))])[1]; if (is.na(j)) "lengths differ" else sprintf("line %d: %s | %s", j, substr(x[j], 1, 150), substr(y[j], 1, 150)) } else "content differs"
    sprintf("%s (%s): %s", m$pkey[i], m$kind[i], paste(d, collapse = " ;; ")) }, "")
}
parity_expect <- function(rootA, rootB, screen, sub = ".") {
  m <- parity_compare(rootA, rootB, sub); bad <- m[same == FALSE]
  testthat::expect_true(nrow(m) > 0L, info = screen)
  testthat::expect_equal(nrow(bad), 0L, info = paste0(screen, ":\n", paste(parity_detail(rootA, rootB, bad), collapse = "\n")))
  invisible(m)
}
parity_wait <- function(job, root, owner, secs = 600) {
  t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < secs) { job_poll(job, root); Sys.sleep(0.3) }; job_poll(job, root)
  testthat::expect_identical(job$state, "finished", info = paste(utils::tail(job$logs[[owner]], 15), collapse = "\n"))
}
