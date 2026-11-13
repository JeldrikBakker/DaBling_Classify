# helper (auto-sourced by testthat): the GUI = script parity umbrella of task 15 part A. Two identical project copies
# (A for the GUI path, B for the script path); after each screen the whole project tree of A is compared with B's,
# byte for byte, after stripping ONE explicit list of volatile fields (reviewer, task 15 plan, answer 2; the same list is
# in docs/DECISIONS.md). Nothing else is normalised.
suppressMessages({library(data.table); library(jsonlite)})

PARITY_VOLATILE <- list(
  # JSON / YAML keys (at any depth) whose values are clock times, durations, process ids or machine state
  keys = c("time", "timestamp", "created", "created_at", "started", "finished", "ended", "saved", "saved_at", "locked_at", "at", "when", "date",
           "elapsed", "elapsed_s", "seconds", "wall_s", "cpu_s", "user_s", "system_s", "duration", "duration_s", "stage_times", "timings",
           "pid", "job_dir", "hardware", "session", "texts_per_second", "sha256_zip"),
  # parquet columns with the same meaning
  columns = c("time", "timestamp", "created", "at", "duration_s", "seconds", "elapsed"),
  # inside strings and relative paths: a time-stamped id (run, job, batch, promotion) and the project root of the copy
  id_pattern = "[0-9]{8}_[0-9]{6}(_[0-9a-f]{6})?",
  # whole files that are machine or clock state by nature (not results): R session info, hardware fingerprint, zips (their
  # entries carry file times; the zipped folder itself is compared), job status folders (GUI path only), pid files
  files = c("session_info\\.txt$", "hardware\\.json$", "\\.zip$", "(^|/)runs/jobs(/|$)", "\\.pid$", "(^|/)timings\\.json$"),
  # rendered reports: only the embedded figures are compared (the HTML carries the render time and the copy's paths)
  report = "^reports/out/[^/]*\\.html$"
)

parity_project <- function(name = "fx") {
  tmp <- tempfile("par"); dir.create(file.path(tmp, "runs"), recursive = TRUE); dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  all <- as.data.table(arrow::read_parquet(file.path(.fixture_code_root(), "tests", "fixtures", "mini_nace.parquet"))); all[, company_name := ""]
  arrow::write_parquet(all[split == "train"], file.path(tmp, "train.parquet")); arrow::write_parquet(all[split == "test"], file.path(tmp, "test.parquet"))
  cfg <- fixture_cfg(tmp); cfg$.root <- NULL; cfg$project <- list(name = name); cfg$labels$coders <- list("coder_01", "coder_02")
  p <- intake_save_config(cfg, name, root = tmp); list(root = tmp, cfg_path = p, cfg = load_config(path = p, root = tmp))
}

.par_norm_str <- function(x, root) { x <- gsub(root, "<ROOT>", x, fixed = TRUE); x <- gsub(normalizePath(root), "<ROOT>", x, fixed = TRUE); gsub(PARITY_VOLATILE$id_pattern, "<ID>", x) }
.par_strip <- function(x, root) {
  if (is.list(x)) { if (!is.null(names(x))) x <- x[!names(x) %in% PARITY_VOLATILE$keys]; return(lapply(x, .par_strip, root = root)) }
  if (is.character(x)) .par_norm_str(x, root) else x
}
.par_content <- function(f, rel, root) {
  ext <- tolower(tools::file_ext(f))
  if (grepl(PARITY_VOLATILE$report, rel)) { h <- paste(readLines(f, warn = FALSE), collapse = "\n")
    return(list(kind = "report figures", v = regmatches(h, gregexpr("data:image/png;base64,[A-Za-z0-9+/=]+", h))[[1]])) }
  if (ext == "json") return(list(kind = "json", v = .par_strip(jsonlite::read_json(f), root)))
  if (ext == "jsonl") return(list(kind = "jsonl", v = lapply(readLines(f, warn = FALSE), function(l) .par_strip(jsonlite::parse_json(l), root))))
  if (ext %in% c("yml", "yaml")) return(list(kind = "yaml", v = .par_strip(yaml::read_yaml(f), root)))
  raw <- readBin(f, "raw", file.info(f)$size)
  if (ext == "parquet") { d <- as.data.table(arrow::read_parquet(f)); vc <- intersect(names(d), PARITY_VOLATILE$columns)
    if (!length(vc)) return(list(kind = "bytes", v = digest::digest(raw, algo = "sha256", serialize = FALSE)))
    d[, (vc) := NULL]; for (k in names(d)) if (is.character(d[[k]])) set(d, j = k, value = .par_norm_str(d[[k]], root))
    return(list(kind = "parquet without volatile columns", v = d)) }
  if (ext %in% c("md", "txt", "r", "csv", "tsv", "log", "qmd", "html", "lock", "") && !any(raw == as.raw(0)))   # text: the copy's root is the only difference allowed
    return(list(kind = "text", v = .par_norm_str(rawToChar(raw), root)))
  list(kind = "bytes", v = digest::digest(raw, algo = "sha256", serialize = FALSE))
}
# the project tree of a copy: relative paths with time-stamped ids replaced, volatile files left out
parity_tree <- function(root, sub = ".") {
  f <- list.files(file.path(root, sub), recursive = TRUE, all.files = TRUE, no.. = TRUE); f <- if (sub == ".") f else file.path(sub, f)
  f <- f[!grepl(paste(PARITY_VOLATILE$files, collapse = "|"), f)]
  data.table(rel = f, key = gsub(PARITY_VOLATILE$id_pattern, "<ID>", f))[order(key, rel)]
}
# compare A (GUI) and B (script): a table of every file with its kind and whether it is equal; extra / missing files count as different
parity_compare <- function(rootA, rootB, sub = ".") {
  a <- parity_tree(rootA, sub); b <- parity_tree(rootB, sub)
  a[, k := seq_len(.N), by = key]; b[, k := seq_len(.N), by = key]
  m <- merge(a, b, by = c("key", "k"), all = TRUE, suffixes = c("_a", "_b"))
  m[, c("kind", "same") := { r <- mapply(function(ra, rb) {
      if (is.na(ra) || is.na(rb)) return(list("missing on one side", FALSE))
      ca <- .par_content(file.path(rootA, ra), ra, rootA); cb <- .par_content(file.path(rootB, rb), rb, rootB)
      list(ca$kind, identical(ca$v, cb$v)) }, rel_a, rel_b, SIMPLIFY = FALSE)
    list(vapply(r, `[[`, "", 1L), vapply(r, `[[`, TRUE, 2L)) }]
  m[]
}
parity_expect <- function(rootA, rootB, screen, sub = ".") {
  m <- parity_compare(rootA, rootB, sub); bad <- m[same == FALSE]
  testthat::expect_true(nrow(m) > 0L, info = screen)
  testthat::expect_equal(nrow(bad), 0L, info = paste0(screen, ": ", paste(sprintf("%s (%s)", bad$key, bad$kind), collapse = "; ")))
  invisible(m)
}
parity_wait <- function(job, root, owner, secs = 600) {
  t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < secs) { job_poll(job, root); Sys.sleep(0.3) }; job_poll(job, root)
  testthat::expect_identical(job$state, "finished", info = paste(utils::tail(job$logs[[owner]], 15), collapse = "\n"))
}
