# R/sources.R -- the out-of-core source layer for screen 1 (task 10 part A).
#
# A SOURCE is one input of a project: a file (csv/txt, xlsx, parquet, rds, RData) or a SQL connection (a table
# or a query). Every source is opened as a handle on a DBI connection plus a FROM-clause (`rel`); all intake
# operations (columns, a ten-row preview, counts, group-by counts, the labelled share) are SQL run where the
# data lives: DuckDB over the file for csv/txt/parquet, the database itself for SQL. Nothing reads the full
# table into R. Two kinds cannot be read lazily and say so (`in_memory`):
#   xlsx       read by readxl (bounded by Excel itself, max ~1M rows) and registered in DuckDB;
#   rds/RData  R serialisations must be loaded whole: that happens ONCE in a separate R process (callr), which
#              writes a parquet copy under data/processed/_sources/; the app process only ever sees the parquet.
# Only mapped columns are ever fetched in full (src_read_cols). Credentials for SQL come from environment
# variables named in the spec (user_env / password_env), never from the config. No side effects at source time.

SRC_KINDS <- c("csv", "txt", "xlsx", "parquet", "rds", "rdata", "sql")
SRC_ROLES <- c("train", "dev", "test", "reference", "unlabelled", "to_split")
SRC_ENCODINGS <- c("utf-8", "latin-1", "utf-16")          # what DuckDB's csv reader decodes natively

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

src_kind_from_path <- function(path) {
  e <- txt_lower(tools::file_ext(path %||% ""))
  switch(e, csv = "csv", tsv = "txt", txt = "txt", tab = "txt", xlsx = "xlsx", xls = "xlsx",
         parquet = "parquet", parq = "parquet", pq = "parquet", rds = "rds", rdata = "rdata", rda = "rdata",
         stop("unsupported file type '.", e, "' (csv, txt, xlsx, parquet, rds, RData, or a SQL connection)", call. = FALSE))
}

.sq <- function(x) paste0("'", gsub("'", "''", x, fixed = TRUE), "'")      # SQL string literal

# ---- csv/txt: delimiter, header and encoding detection (adjustable afterwards) ----------------------------------
src_detect_text <- function(path) {
  raw <- readBin(path, "raw", n = 65536L)
  enc <- tryCatch(stringi::stri_enc_detect(raw)[[1]]$Encoding[1], error = function(e) NA_character_)
  enc <- txt_lower(enc %||% "utf-8")
  enc <- if (grepl("utf-16", enc)) "utf-16" else if (enc %in% c("iso-8859-1", "iso-8859-15", "windows-1252", "latin1")) "latin-1" else "utf-8"
  txt <- stringi::stri_encode(raw, from = switch(enc, "latin-1" = "latin1", "utf-16" = "UTF-16", "UTF-8"), to = "UTF-8")
  lines <- utils::head(strsplit(txt, "\r?\n")[[1]], 21L); lines <- lines[nzchar(lines)]
  if (length(lines) > 1L) lines <- lines[-length(lines)]               # the last line may be cut at 64 KB
  cand <- c(",", ";", "\t", "|")
  score <- vapply(cand, function(d) { n <- lengths(regmatches(lines, gregexpr(d, lines, fixed = TRUE)))
    if (!length(n) || n[1] == 0L) 0 else sum(n == n[1]) * n[1] }, numeric(1))
  delim <- if (all(score == 0)) "," else cand[which.max(score)]
  # header: a first row whose fields are all non-numeric while some later field is numeric
  fld <- function(l) strsplit(l, delim, fixed = TRUE)[[1]]
  num <- function(x) grepl("^\\s*-?[0-9]+([.,][0-9]+)?\\s*$", x)
  header <- if (length(lines) >= 2L) !any(num(fld(lines[1]))) else TRUE
  list(delim = delim, header = header, encoding = enc)
}

# names of the data frames inside an RData file (loaded in a separate process; the app never loads it)
src_rdata_objects <- function(path) callr::r(function(p) { e <- new.env(); load(p, envir = e)
  nm <- ls(e); nm[vapply(nm, function(n) is.data.frame(get(n, e)), logical(1))] }, args = list(p = path))

# rds / RData -> one parquet copy, written by a child process, keyed by the file content hash (+ object)
.src_rds_to_parquet <- function(path, kind, object = NULL, root) {
  h <- digest::digest(file = path, algo = "sha256")
  out <- file.path(root, "data", "processed", "_sources", paste0(substr(h, 1, 16), if (!is.null(object)) paste0("_", object), ".parquet"))
  if (!file.exists(out)) {
    dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
    callr::r(function(p, kind, object, out) {
      x <- if (kind == "rds") readRDS(p) else { e <- new.env(); load(p, envir = e)
        if (is.null(object)) { nm <- ls(e); nm <- nm[vapply(nm, function(n) is.data.frame(get(n, e)), logical(1))]
          if (length(nm) != 1L) stop("RData holds ", length(nm), " data frames; choose one (options.object)"); object <- nm }
        get(object, e) }
      if (!is.data.frame(x)) stop("the object is not a data frame")
      arrow::write_parquet(as.data.frame(x), out); invisible(out)
    }, args = list(p = path, kind = kind, object = object, out = out))
  }
  out
}

# ---- open / close ---------------------------------------------------------------------------------------------
# spec: list(path, kind, options = list(delim, header, encoding, sheet, object),
#            sql = list(driver = duckdb|sqlite|odbc, dbdir, dsn, table, query, user_env, password_env))
# con: an existing DBI connection for kind = sql (tests, or a connection the GUI already holds)
src_open <- function(spec, root = getwd(), con = NULL, memory_limit = "1GB") {
  kind <- spec$kind %||% src_kind_from_path(spec$path)
  if (!kind %in% SRC_KINDS) stop("unknown source kind: ", kind, call. = FALSE)
  h <- new.env(parent = emptyenv()); h$kind <- kind; h$spec <- spec; h$in_memory <- FALSE; h$own_con <- TRUE
  if (kind == "sql") {
    s <- spec$sql %||% list()
    if (!is.null(con)) { h$con <- con; h$own_con <- FALSE }
    else h$con <- switch(s$driver %||% "duckdb",
      duckdb = DBI::dbConnect(duckdb::duckdb(dbdir = proj_path(root, s$dbdir), read_only = TRUE, shared_home = FALSE)),
      sqlite = { if (!requireNamespace("RSQLite", quietly = TRUE)) stop("driver 'sqlite' needs the RSQLite package", call. = FALSE)
                 DBI::dbConnect(RSQLite::SQLite(), proj_path(root, s$dbdir)) },
      odbc = { if (!requireNamespace("odbc", quietly = TRUE)) stop("driver 'odbc' needs the odbc package", call. = FALSE)
               args <- list(odbc::odbc(), dsn = s$dsn)
               if (nzchar(s$user_env %||% "")) args$uid <- Sys.getenv(s$user_env)
               if (nzchar(s$password_env %||% "")) args$pwd <- Sys.getenv(s$password_env)
               do.call(DBI::dbConnect, args) },
      stop("unknown SQL driver: ", s$driver, call. = FALSE))
    h$rel <- if (nzchar(s$table %||% "")) as.character(DBI::dbQuoteIdentifier(h$con, s$table))
             else if (nzchar(s$query %||% "")) paste0("(", s$query, ") AS src")
             else stop("a SQL source needs a table or a query", call. = FALSE)
    return(h)
  }
  path <- proj_path(root, spec$path)
  if (!file.exists(path)) stop("file not found: ", path, call. = FALSE)
  h$con <- DBI::dbConnect(duckdb::duckdb(shared_home = FALSE))
  DBI::dbExecute(h$con, sprintf("SET memory_limit=%s", .sq(memory_limit)))      # beyond this DuckDB spills to disk
  DBI::dbExecute(h$con, sprintf("SET temp_directory=%s", .sq(normalizePath(tempdir(), winslash = "/"))))
  o <- spec$options %||% list()
  if (kind %in% c("csv", "txt")) {
    det <- src_detect_text(path); o <- utils::modifyList(det, o[!vapply(o, is.null, logical(1))])
    if (!o$encoding %in% SRC_ENCODINGS) stop("encoding '", o$encoding, "' is not supported (", paste(SRC_ENCODINGS, collapse = ", "), ")", call. = FALSE)
    na <- o$na %||% c("", "NA")                                # empty and the literal NA (R's write.csv) are missing
    h$rel <- sprintf("read_csv(%s, delim=%s, header=%s, encoding=%s, all_varchar=true, nullstr=[%s])", .sq(normalizePath(path, winslash = "/")),
                     .sq(o$delim), if (isTRUE(o$header)) "true" else "false", .sq(o$encoding), paste(.sq(na), collapse = ", "))
    h$options <- o
  } else if (kind == "parquet") {
    h$rel <- sprintf("read_parquet(%s)", .sq(normalizePath(path, winslash = "/")))
  } else if (kind == "xlsx") {
    df <- readxl::read_excel(path, sheet = o$sheet %||% 1L, col_types = "text")
    duckdb::duckdb_register(h$con, "xlsx_src", as.data.frame(df)); rm(df)
    h$rel <- "xlsx_src"; h$in_memory <- TRUE
  } else {                                                     # rds / rdata: parquet copy made by a child process
    pq <- .src_rds_to_parquet(path, kind, o$object, root)
    h$rel <- sprintf("read_parquet(%s)", .sq(normalizePath(pq, winslash = "/"))); h$converted <- pq
  }
  h
}
src_close <- function(h) { if (isTRUE(h$own_con) && !is.null(h$con)) try(DBI::dbDisconnect(h$con, shutdown = TRUE), silent = TRUE); invisible(TRUE) }
src_with <- function(spec, fn, root = getwd(), con = NULL) { h <- src_open(spec, root, con); on.exit(src_close(h)); fn(h) }

# ---- queries (all run inside DuckDB / the database) -----------------------------------------------------------
.q <- function(h, sql) data.table::as.data.table(DBI::dbGetQuery(h$con, sql))
.qi <- function(h, cols) as.character(DBI::dbQuoteIdentifier(h$con, cols))
src_columns <- function(h) names(.q(h, sprintf("SELECT * FROM %s LIMIT 0", h$rel)))
src_preview <- function(h, n = 10L, cols = NULL) {
  sel <- if (is.null(cols)) "*" else paste(.qi(h, cols), collapse = ", ")
  .q(h, sprintf("SELECT %s FROM %s LIMIT %d", sel, h$rel, as.integer(n)))
}
src_count <- function(h) as.numeric(.q(h, sprintf("SELECT COUNT(*) AS n FROM %s", h$rel))$n)
# records with a usable label (not NULL, not blank) -- the "partially labelled" figure
src_labelled_count <- function(h, label_col) {
  c <- .qi(h, label_col)
  as.numeric(.q(h, sprintf("SELECT SUM(CASE WHEN %s IS NOT NULL AND TRIM(CAST(%s AS VARCHAR)) <> '' THEN 1 ELSE 0 END) AS n FROM %s", c, c, h$rel))$n %||% 0)
}
src_group_count <- function(h, cols, limit = NULL) {
  q <- paste(.qi(h, cols), collapse = ", ")
  .q(h, sprintf("SELECT %s, COUNT(*) AS n FROM %s GROUP BY %s ORDER BY n DESC%s", q, h$rel, q,
                if (is.null(limit)) "" else sprintf(" LIMIT %d", as.integer(limit))))
}
src_distinct_count <- function(h, col) as.numeric(.q(h, sprintf("SELECT COUNT(DISTINCT %s) AS n FROM %s", .qi(h, col), h$rel))$n)
# the ONLY full read: just the mapped columns (the unit builder, part B, reduces them to unique texts)
src_read_cols <- function(h, cols) .q(h, sprintf("SELECT %s FROM %s", paste(.qi(h, cols), collapse = ", "), h$rel))

# ---- per-file record: path, sha256, modified, size, rows ------------------------------------------------------
src_file_info <- function(spec, root = getwd(), h = NULL) {
  kind <- spec$kind %||% src_kind_from_path(spec$path)
  rows <- if (!is.null(h)) src_count(h) else src_with(spec, src_count, root)
  if (kind == "sql") {                                          # a database has no file hash: the definition + row count
    s <- spec$sql
    return(list(sha256 = digest::digest(paste(s$driver, s$dbdir %||% s$dsn, s$table %||% "", s$query %||% "", sep = "\x1f"), algo = "sha256", serialize = FALSE),
                hash_of = "source definition (table/query); a database has no file content hash",
                modified = NA_character_, size_bytes = NA_real_, rows = rows))
  }
  p <- proj_path(root, spec$path); fi <- file.info(p)
  list(sha256 = digest::digest(file = p, algo = "sha256"), hash_of = "file content",
       modified = format(fi$mtime, "%Y-%m-%d %H:%M:%S"), size_bytes = as.numeric(fi$size), rows = rows)
}

# ---- peak memory of a child process (for the out-of-core test) -------------------------------------------------
# Linux: VmHWM; Windows: peak working set. NA where the platform reports no peak (macOS).
src_peak_rss_mb <- function() {
  if (file.exists("/proc/self/status")) {
    l <- grep("^VmHWM:", readLines("/proc/self/status"), value = TRUE)
    return(as.numeric(gsub("[^0-9]", "", l)) / 1024)
  }
  m <- tryCatch(ps::ps_memory_info(), error = function(e) NULL)
  if (!is.null(m) && "peak_wset" %in% names(m)) return(as.numeric(m[["peak_wset"]]) / 2^20)
  NA_real_
}
