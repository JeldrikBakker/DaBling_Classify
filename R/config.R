# R/config.R -- project root discovery and config loading (no side effects at source).

# Walk up from `start` until the directory containing renv.lock (the project root).
project_root <- function(start = getwd()) {
  root <- normalizePath(start, winslash = "/", mustWork = FALSE)
  while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) {
    root <- dirname(root)
  }
  root
}

# Load YAML config. Prefers config/config.yml (gitignored, may hold overrides);
# falls back to the committed config/example.yml. Secrets never live in these files.
load_config <- function(path = NULL, root = project_root()) {
  if (is.null(path) || !nzchar(path)) {
    cand <- file.path(root, "config", c("config.yml", "example.yml"))
    path <- cand[file.exists(cand)][1]
    if (is.na(path)) stop("No config found (config/config.yml or config/example.yml).")
  }
  # a readable error instead of yaml's "Permission denied" when a directory or a missing file is passed
  if (!file.exists(path)) stop("config file not found: ", path)
  if (dir.exists(path)) stop("config path is a directory, not a file: ", path)
  cfg <- yaml::read_yaml(path)
  cfg$.path <- path
  cfg$.root <- root
  cfg
}
