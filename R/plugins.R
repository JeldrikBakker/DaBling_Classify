# R/plugins.R -- user-added methods (task 13 part D3; v2 rule 8): methods/<name>.R and methods/<name>.py.
#
#   R plugin       a file that defines `plugin <- list(id, label, needs_labels, declares, fit, predict)`
#                  (methods/TEMPLATE_method.R)
#   Python plugin  a module with ID, LABEL, NEEDS_LABELS, DECLARES = {"packages": [...]}, fit(texts, labels, cfg) and
#                  predict(model, texts, top_k) returning {"doc", "code", "score", "rank"} lists
#                  (methods/TEMPLATE_method.py); called through reticulate with the project's Python (.venv made with
#                  `uv venv`, else python3); without reticulate or Python the plugin is "not available", not an error.
#   validation     on load: the fields, the declared packages (R: installed; Python: importable), then a FIT on the
#                  synthetic fixture's train core and a PREDICT on its dev records, the output checked with the shared
#                  contract (validate_contract: columns, ranks, scores, codes in the class universe, every document
#                  answered). Valid -> registered as method "plugin_<id>" with its declares, and as a design building
#                  block "<id>" (kind method; learns on train when it needs labels). Invalid -> "invalid: <reason>",
#                  not registered. Results cached by the file's sha256 (methods/.validation.json, not tracked), so a
#                  plugin is re-validated only when it changes.
#   plugin_add()   copies a file into methods/ (never over an existing one) and validates it ("Add method").
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

PLUGIN_DIR <- "methods"
PLUGIN_VALIDATION_VERSION <- 2L          # bumped when the checks change (2: the two edge cases); a cached "valid" of an older version is re-checked
PLUGIN_FIELDS <- c("id", "label", "needs_labels", "declares", "fit", "predict")
.plugin_state <- new.env(parent = emptyenv())

# The Python of the plugins: the project's .venv (Scripts/python.exe on Windows, bin/python elsewhere), else one on the
# PATH. Windows puts "app execution aliases" in the PATH (...\Microsoft\WindowsApps\python3.exe): without a Python from
# the Store they are a stub that only points to the Store, so one in WindowsApps counts only if it answers --version.
.plugin_python_path <- function(root, which = Sys.which, version = .plugin_python_version, win = identical(.Platform$OS.type, "windows")) {
  v <- file.path(root, ".venv", c("Scripts/python.exe", "bin/python")); v <- v[file.exists(v)]; if (length(v)) return(v[1])
  for (n in c("python3", if (win) "python")) { p <- unname(which(n)); if (!nzchar(p)) next
    if (grepl("[\\\\/]WindowsApps[\\\\/]", p, ignore.case = TRUE)) { if (grepl("^Python [0-9]", version(p))) return(p) } else if (file.exists(p)) return(p) }
  NA_character_
}
.plugin_python_version <- function(p) { o <- tryCatch(suppressWarnings(system2(p, "--version", stdout = TRUE, stderr = TRUE)), error = function(e) character()); if (length(o)) o[1] else "" }

.plugin_python <- function(root) {
  if (!requireNamespace("reticulate", quietly = TRUE)) return(list(ok = FALSE, reason = "the R package reticulate is not installed"))
  py <- .plugin_python_path(root)
  if (is.na(py)) return(list(ok = FALSE, reason = "no Python found (make one with `uv venv .venv` in the project folder)"))
  ok <- tryCatch({ reticulate::use_python(py, required = TRUE); reticulate::py_available(initialize = TRUE) }, error = function(e) FALSE)
  if (!isTRUE(ok)) return(list(ok = FALSE, reason = sprintf("Python at %s could not be started through reticulate", py)))
  list(ok = TRUE, python = py, version = tryCatch(as.character(reticulate::py_config()$version), error = function(e) NA_character_))
}

# a plugin file -> list(id, label, needs_labels, declares, fit, predict, lang) or an error
.plugin_read <- function(file, root) {
  if (grepl("\\.R$", file)) { e <- new.env(parent = globalenv()); sys.source(file, envir = e)
    p <- e$plugin; if (!is.list(p)) stop("the file does not define `plugin <- list(...)`", call. = FALSE)
    miss <- setdiff(PLUGIN_FIELDS, names(p)); if (length(miss)) stop("missing field(s): ", paste(miss, collapse = ", "), call. = FALSE)
    if (!is.function(p$fit) || !is.function(p$predict)) stop("fit and predict must be functions", call. = FALSE)
    p$lang <- "R"; return(p) }
  py <- .plugin_python(root); if (!py$ok) return(structure(list(reason = py$reason), class = "plugin_unavailable"))
  mod <- reticulate::import_from_path(sub("\\.py$", "", basename(file)), path = dirname(file), convert = FALSE)
  get <- function(n) if (reticulate::py_has_attr(mod, n)) reticulate::py_to_r(reticulate::py_get_attr(mod, n)) else NULL
  for (n in c("ID", "LABEL", "NEEDS_LABELS", "DECLARES", "fit", "predict")) if (!reticulate::py_has_attr(mod, n)) stop("missing attribute ", n, call. = FALSE)
  dec <- get("DECLARES"); pk <- unlist(dec$packages %||% list())
  list(id = get("ID"), label = get("LABEL"), needs_labels = isTRUE(get("NEEDS_LABELS")), lang = "Python", python = py$python,
       declares = list(files = c("plugins.R", "contract.R"), packages = c("reticulate", "data.table"), python_packages = pk),
       fit = function(train_docs, train_labels, class_text, cfg) list(py = mod$fit(as.list(train_docs$text), as.list(as.character(train_labels)),
                                                                                  reticulate::r_to_py(list(language = cfg$language$code %||% NA_character_)))),
       predict = function(model, docs, top_k = 10L) { r <- reticulate::py_to_r(mod$predict(model$py, as.list(docs$text), as.integer(top_k)))
         data.table(doc_id = docs$doc_id[as.integer(unlist(r$doc)) + 1L], code = vapply(r$code, function(x) if (is.null(x)) NA_character_ else as.character(x), ""),
                    score = as.numeric(unlist(r$score)), rank = as.integer(unlist(r$rank))) })
}

# the declared packages must be present (R) / importable (Python)
.plugin_check_declares <- function(p) {
  d <- p$declares; if (!is.list(d) || is.null(d$packages)) stop("declares must be list(files = ..., packages = ...)", call. = FALSE)
  miss <- d$packages[!vapply(d$packages, requireNamespace, TRUE, quietly = TRUE)]; if (length(miss)) stop("declared R package(s) not installed: ", paste(miss, collapse = ", "), call. = FALSE)
  if (length(d$python_packages)) { m <- d$python_packages[!vapply(d$python_packages, reticulate::py_module_available, TRUE)]
    if (length(m)) stop("declared Python package(s) not importable: ", paste(m, collapse = ", "), call. = FALSE) }
  if (!grepl("^[A-Za-z][A-Za-z0-9_]*$", p$id %||% "")) stop("id must be letters, digits and '_' (starting with a letter)", call. = FALSE)
  invisible(TRUE)
}

# fit on the fixture's train core, predict its dev records, check the contract (the same check as the harness)
.plugin_fixture <- function() {
  if (!is.null(.plugin_state$fixture)) return(.plugin_state$fixture)
  src <- file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "tests", "testthat", "helper-fixture.R")
  e <- new.env(parent = globalenv()); sys.source(src, envir = e); assign(".fixture_code_root", function() get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), envir = e)
  p <- e$fixture_project(); ctx <- suppressWarnings(design_ctx_dev(p$cfg, p$root)); .plugin_state$fixture <- ctx; ctx
}
.plugin_validate <- function(p) {
  ctx <- .plugin_fixture()
  m <- p$fit(ctx$core[, .(doc_id, text)], ctx$core$label, ctx$ct$class_text, ctx$cfg)
  pr <- p$predict(m, ctx$docs, 5L)
  if (!is.data.table(pr)) pr <- as.data.table(pr)
  validate_contract(pr, valid_codes = unique(ctx$core$label))
  miss <- setdiff(ctx$docs$doc_id, pr$doc_id); if (length(miss)) stop(sprintf("predict answered %d of %d fixture records", nrow(ctx$docs) - length(miss), nrow(ctx$docs)), call. = FALSE)
  t1 <- pr[rank == 1L]; y <- ctx$truth$true_code[match(t1$doc_id, ctx$truth$doc_id)]
  # edge cases (reviewer, task 13 D3/D4): (a) a class whose training texts have no words must not take the records --
  # it has no evidence (the R template's bug on ESCO let it win every record); at most 5 % of the fixture's dev records;
  # (b) texts without any known word (an empty text, unseen words) are answered within the contract, without an error
  zz <- "ZZ_EMPTY"; core2 <- rbind(ctx$core[, .(doc_id, text, label)], data.table(doc_id = c("zz1", "zz2"), text = c("", "   "), label = zz))
  m2 <- p$fit(core2[, .(doc_id, text)], core2$label, ctx$ct$class_text, ctx$cfg); p2 <- as.data.table(p$predict(m2, ctx$docs, 5L))
  validate_contract(p2, valid_codes = unique(core2$label))
  share <- mean(p2[rank == 1L]$code %in% zz)
  if (share > 0.05) stop(sprintf("edge case: a class without words wins %.0f %% of the fixture records (at most 5 %%: it has no evidence)", 100 * share), call. = FALSE)
  odd <- data.table(doc_id = c("odd_empty", "odd_unknown"), text = c("", "qqzxv wvvkkp xxyqz"))
  p3 <- tryCatch(as.data.table(p$predict(m, odd, 5L)), error = function(e) stop("edge case: a text without known words: ", conditionMessage(e), call. = FALSE))
  validate_contract(p3, valid_codes = unique(ctx$core$label))
  if (length(setdiff(odd$doc_id, p3$doc_id))) stop("edge case: a text without known words was not answered (give a row, code NA when there is no prediction)", call. = FALSE)
  list(fixture_top1 = mean(!is.na(t1$code) & t1$code == y), fixture_records = nrow(ctx$docs), edge_empty_class_share = share)
}

.plugin_register <- function(p, file) {
  mid <- paste0("plugin_", p$id)
  register_method(mid, p$label, p$fit, p$predict, needs_labels = isTRUE(p$needs_labels), needs_llm = FALSE, declares = p$declares)
  m <- get_method(mid); m$plugin <- list(file = basename(file), path = normalizePath(file), lang = p$lang); assign(mid, m, envir = method_registry)   # path: the production export copies it (task 14b)
  blk <- .blk("method", c(p$id), learns = if (isTRUE(p$needs_labels)) "train" else FALSE, declares = list(files = c(basename(file), p$declares$files), packages = p$declares$packages),
              method = mid, part = "plugin", note = sprintf("user-added method (%s, %s)", basename(file), p$lang))
  DESIGN_BLOCKS[[p$id]] <<- blk
  invisible(mid)
}

# the plugin loader's own declaration (v2 rule 8): a production export of a plugin row carries it (task 14b)
PLUGIN_LOADER_DECLARES <- list(files = c("design.R", "plugins.R"), packages = c("data.table", "digest", "jsonlite"))   # design.R: .blk() and DESIGN_BLOCKS
plugins_load <- function(root = get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), dir = file.path(root, PLUGIN_DIR), validate = TRUE, quiet = TRUE) {
  files <- list.files(dir, pattern = "\\.(R|py)$", full.names = TRUE); if (!length(files)) { .plugin_state$status <- data.table(); return(invisible(data.table())) }
  cf <- file.path(dir, ".validation.json"); cache <- if (file.exists(cf)) tryCatch(jsonlite::read_json(cf), error = function(e) list()) else list()
  st <- rbindlist(lapply(files, function(f) {
    h <- digest::digest(file = f, algo = "sha256"); lang <- if (grepl("\\.py$", f)) "Python" else "R"
    p <- tryCatch(.plugin_read(f, root), error = function(e) e)
    if (inherits(p, "plugin_unavailable")) return(data.table(file = basename(f), lang = lang, id = NA_character_, method = NA_character_, state = paste("not available:", p$reason), fixture_top1 = NA_real_))
    if (inherits(p, "error")) return(data.table(file = basename(f), lang = lang, id = NA_character_, method = NA_character_, state = paste("invalid:", conditionMessage(p)), fixture_top1 = NA_real_))
    ok <- tryCatch({ .plugin_check_declares(p); TRUE }, error = function(e) e)
    if (inherits(ok, "error")) return(data.table(file = basename(f), lang = lang, id = p$id, method = NA_character_, state = paste("invalid:", conditionMessage(ok)), fixture_top1 = NA_real_))
    c0 <- cache[[basename(f)]]
    v <- if (!is.null(c0) && identical(c0$sha256, h) && identical(c0$state, "valid") && identical(as.integer(c0$checks %||% 1L), PLUGIN_VALIDATION_VERSION)) list(fixture_top1 = c0$fixture_top1) else if (validate) tryCatch(.plugin_validate(p), error = function(e) e) else list(fixture_top1 = NA_real_)
    if (inherits(v, "error")) return(data.table(file = basename(f), lang = lang, id = p$id, method = NA_character_, state = paste("invalid:", conditionMessage(v)), fixture_top1 = NA_real_))
    mid <- .plugin_register(p, f); cache[[basename(f)]] <<- list(sha256 = h, state = "valid", checks = PLUGIN_VALIDATION_VERSION, fixture_top1 = v$fixture_top1)
    data.table(file = basename(f), lang = lang, id = p$id, method = mid, state = "valid", fixture_top1 = as.numeric(v$fixture_top1 %||% NA)) }), fill = TRUE)
  tryCatch(jsonlite::write_json(cache, cf, auto_unbox = TRUE, pretty = TRUE, digits = NA), error = function(e) NULL)
  .plugin_state$status <- st; if (!quiet) print(st)
  invisible(st)
}

# "Add method": copy a plugin file into methods/ (never over an existing one) and validate it
plugin_add <- function(path, root = get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), dir = file.path(root, PLUGIN_DIR)) {
  if (!grepl("\\.(R|py)$", path)) stop("PLUGIN: a method file is an .R or a .py file", call. = FALSE)
  dest <- file.path(dir, basename(path)); if (file.exists(dest)) stop("PLUGIN: methods/", basename(path), " exists; a method file is never overwritten (rename it)", call. = FALSE)
  dir.create(dir, showWarnings = FALSE); file.copy(path, dest)
  st <- plugins_load(root, dir); st[file == basename(path)]
}
