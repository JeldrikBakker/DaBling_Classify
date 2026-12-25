# R/projects.R -- choosing a project (task 17 part F). A project is a file in config/. The app writes only to files of its
# own: config/config.yml, working copies (config/<name>.local.yml) and files it wrote itself (their first line says so).
# Every other file, so every file that is in git, is read only: opening it makes a working copy, byte for byte, and the app
# works on that copy. The choice is a user setting, one per project folder. Scripts do not use any of this: load_config()
# and --config are unchanged. No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

PROJECT_FILES_NOT <- c("schema.yml", "example.yml")          # the field meanings and the template of the scripts: no projects
.PROJECT_BACKUP <- "\\.backup_[0-9_]+\\.yml$"

.project_path <- function(root, file) file.path(root, "config", file)
.project_same <- function(a, b) identical(normalizePath(a, "/", mustWork = FALSE), normalizePath(b, "/", mustWork = FALSE))
# is this a file the app may write? (asked for files in config/)
project_file_own <- function(path) {
  b <- basename(path); if (b %in% PROJECT_FILES_NOT) return(FALSE)
  if (identical(b, "config.yml") || grepl("\\.local\\.yml$", b)) return(TRUE)
  file.exists(path) && isTRUE(grepl(CONFIG_APP_HEADER, readLines(path, 1L, encoding = "UTF-8", warn = FALSE)[1], fixed = TRUE))
}
# the read-only files: those in the config/ of this root that are not the app's own
project_file_read_only <- function(path, root) .project_same(dirname(path), file.path(root, "config")) && !project_file_own(path)
project_files <- function(root) { f <- list.files(file.path(root, "config"), pattern = "\\.yml$"); f[!f %in% PROJECT_FILES_NOT & !grepl(.PROJECT_BACKUP, f)] }

# save the project the app works on; never into a file that is not the app's own, nor into another project's file
project_save <- function(cfg, root = cfg$.root) {
  p <- cfg$.path %||% ""; name <- gsub("[^A-Za-z0-9_.-]", "_", .data_config_name(cfg)); f <- .project_path(root, paste0(name, ".yml"))
  if (nzchar(p) && .project_same(p, f) && project_file_own(f)) return(intake_save_config(cfg, name, root = root))
  if (!nzchar(p) && !file.exists(f)) return(intake_save_config(cfg, name, root = root))
  base <- sub("\\.local$", "", name); k <- 1L
  repeat { n <- paste0(base, if (k > 1L) paste0("_", k), ".local"); if (!file.exists(.project_path(root, paste0(n, ".yml")))) break; k <- k + 1L }
  intake_save_config(cfg, n, root = root)
}

# ---- the remembered choice: user setting "projects" -> <project folder> -> current, origin (working copy -> sha of its source) ----
.project_key <- function(root) normalizePath(root, "/", mustWork = FALSE)
.project_setting <- function(root) user_setting_get("projects", list())[[.project_key(root)]] %||% list()
.project_setting_set <- function(root, x) { a <- user_setting_get("projects", list()); a[[.project_key(root)]] <- x; user_setting_set("projects", a) }
# the text of a file, without its line ends: git may write CRLF on Windows
.project_sha <- function(path) digest::digest(paste(readLines(path, encoding = "UTF-8", warn = FALSE), collapse = "\n"), algo = "sha256", serialize = FALSE)

# the file the app starts with: the remembered one, else config/config.yml, else none (the list is shown)
project_current_file <- function(root) {
  f <- .project_setting(root)$current
  if (is.character(f) && length(f) == 1L && f %in% project_files(root) && project_file_own(.project_path(root, f))) return(f)
  if (file.exists(.project_path(root, "config.yml"))) "config.yml" else NULL
}
project_start <- function(root) { f <- project_current_file(root); if (is.null(f)) return(NULL)
  tryCatch({ c <- load_config(path = .project_path(root, f), root = root); if (is.list(c$data)) c else NULL }, error = function(e) NULL) }

# the list: one row per project; a file with a working copy (its .local file, or an own file of the same project, such as an
# existing config.yml) is not listed apart. file: what is opened; source: the read-only file it was copied from;
# changed: the source has changed since; error: why the file cannot be opened.
project_list <- function(root) {
  fl <- project_files(root); info <- lapply(fl, function(f) { p <- .project_path(root, f)
    c <- tryCatch({ x <- load_config(path = p, root = root); validate_project(x); x }, error = function(e) conditionMessage(e))
    ok <- is.list(c); list(file = f, own = project_file_own(p), name = if (ok) project_name(c) else tools::file_path_sans_ext(f), locked = ok && isTRUE(c$setup$locked),
                           error = if (ok) NA_character_ else c) })
  own <- Filter(function(x) x$own, info); src <- Filter(function(x) !x$own, info); org <- .project_setting(root)$origin %||% list()
  for (i in seq_along(own)) { x <- own[[i]]; s <- paste0(sub("\\.local\\.yml$", "", x$file), ".yml")
    own[[i]]$source <- if (grepl("\\.local\\.yml$", x$file) && any(vapply(src, function(y) y$file == s, NA))) s else NA_character_
    sha <- org[[x$file]]; own[[i]]$changed <- !is.na(own[[i]]$source) && !is.null(sha) && !identical(sha, .project_sha(.project_path(root, s))) }
  taken <- function(y) any(vapply(own, function(x) identical(x$source, y$file) || (is.na(x$error) && identical(x$name, y$name)), NA))
  src <- lapply(Filter(function(y) !taken(y), src), function(y) c(y, list(source = NA_character_, changed = FALSE)))
  r <- c(own, src); r[order(vapply(r, function(x) tolower(x$name), ""), vapply(r, function(x) x$file, ""), method = "radix")]
}

# open a project: returns the file the app works on (a new working copy for a read-only file) and remembers it
project_open <- function(root, file) {
  if (!file %in% project_files(root)) stop(i18n("projects.gone", file), call. = FALSE)
  p <- .project_path(root, file); validate_project(load_config(path = p, root = root)); s <- .project_setting(root)
  if (!project_file_own(p)) { to <- paste0(tools::file_path_sans_ext(file), ".local.yml"); t <- .project_path(root, to)
    if (!file.exists(t)) { .project_copy(p, t); s$origin[[to]] <- .project_sha(p) }
    file <- to }
  s$current <- file; .project_setting_set(root, s); .project_path(root, file)
}
.project_copy <- function(from, to) { if (!file.copy(from, to, overwrite = FALSE)) stop(i18n("projects.copy_failed", basename(to)), call. = FALSE); Sys.chmod(to, "0644"); invisible(to) }
# a fresh working copy of a source that has changed; the old copy stays in config/ under a backup name. Returns that name.
project_refresh <- function(root, file) {
  x <- Filter(function(x) identical(x$file, file), project_list(root)); if (!length(x) || is.na(x[[1]]$source)) stop(i18n("projects.gone", file), call. = FALSE)
  src <- .project_path(root, x[[1]]$source); p <- .project_path(root, file); validate_project(load_config(path = src, root = root))
  old <- sub("\\.yml$", format(Sys.time(), ".backup_%Y%m%d_%H%M%S.yml"), file); .project_copy(p, .project_path(root, old))
  if (!file.copy(src, p, overwrite = TRUE)) stop(i18n("projects.copy_failed", file), call. = FALSE)
  Sys.chmod(p, "0644"); s <- .project_setting(root); s$origin[[file]] <- .project_sha(src); .project_setting_set(root, s); old
}

# ---- input files the project names that are not on this machine: data.frame(file, folder) ----
project_missing_files <- function(cfg, root = cfg$.root) {
  one <- function(x) { x <- if (is.list(x)) x$path else x; if (is.character(x)) x else character() }; cl <- cfg$classification
  f <- unique(c(unlist(lapply(intake_files(cfg), function(f) if (identical(f$kind, "sql")) NULL else one(f))), one(cl$notes), one(cl$file), one(cl$enrich), one(cl$from_data$title_snapshot)))
  f <- f[nzchar(f)]; p <- vapply(f, function(x) proj_path(root, x), ""); k <- !file.exists(p)
  data.frame(file = basename(p[k]), folder = normalizePath(dirname(p[k]), mustWork = FALSE), row.names = NULL, stringsAsFactors = FALSE)
}

# ---- the block on the Data screen ----
# jobs: names of the jobs that run or wait with their project; current: the file that is open
project_list_ui <- function(lst, current, jobs, ns, l) {
  t <- function(k, ...) i18n(paste0("projects.", k), ..., lang = l)
  js <- function(id, f) sprintf("Shiny.setInputValue(%s, {f: %s, n: Math.random()}, {priority: 'event'})", jsonlite::toJSON(ns(id), auto_unbox = TRUE), jsonlite::toJSON(f, auto_unbox = TRUE))
  shiny::tagList(shiny::h2(t("title"), wb_help("projects.help", l)),
    if (!length(lst)) shiny::p(class = "muted", t("none")) else shiny::tags$table(class = "wb-table", id = ns("projects_table"),
      shiny::tags$tr(lapply(c("th_name", "th_file", "th_setup"), function(k) shiny::tags$th(t(k))), shiny::tags$th()),
      lapply(lst, function(x) { cur <- identical(x$file, current)
        shiny::tags$tr(`data-file` = x$file, `data-current` = if (cur) "yes",
          shiny::tags$td(if (cur) shiny::tags$b(x$name) else x$name),
          shiny::tags$td(paste0("config/", x$file), shiny::tags$div(class = "small muted", if (!is.na(x$source)) t("copy_of", paste0("config/", x$source)) else if (!x$own) t("read_only")),
            if (!is.na(x$error)) shiny::tags$div(class = "small flag", t("bad", x$error)),
            if (isTRUE(x$changed)) shiny::tags$div(class = "small flag", t("changed", paste0("config/", x$source)), " ",
              shiny::tags$button(class = "ghost", onclick = js("project_refresh", x$file), t("refresh")))),
          shiny::tags$td(if (is.na(x$error)) t(if (x$locked) "locked" else "unlocked")),
          shiny::tags$td(if (cur) t("current") else if (is.na(x$error)) shiny::tags$button(class = "btn btn-default wb-project-open", onclick = js("project_open", x$file), t("open")))) })),
    if (length(jobs)) shiny::p(class = "small flag", id = ns("projects_jobs"), t("jobs_stay", paste(jobs, collapse = ", "))))
}
