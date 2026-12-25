# helper (auto-sourced by testthat): a synthetic project on disk with SEALED splits, built from the mini-NACE fixture.
# Needs the engine loaded (make_splits, make_eval_subsample, txt_sort). Returns list(cfg, root).
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
fixture_project <- function() {
  tmp <- tempfile("ro"); dir.create(file.path(tmp, "runs"), recursive = TRUE); dir.create(file.path(tmp, "data", "processed"), recursive = TRUE)
  all <- as.data.table(pq_read(file.path(.fixture_code_root(), "tests", "fixtures", "mini_nace.parquet"))); all[, company_name := ""]
  write_parquet(all[split == "train"], file.path(tmp, "train.parquet")); write_parquet(all[split == "test"], file.path(tmp, "test.parquet"))
  cfg <- fixture_cfg(tmp)
  sp <- make_splits(cfg, out_dir = file.path(tmp, "splits"))
  make_eval_subsample(cfg, sp$test[div2 %in% setdiff(txt_sort(unique(sp$test$div2)), "00")], out_dir = file.path(tmp, "splits"))
  # task 11: the class-text layers of the fixture, stored and marked seen (the seen lock applies to every run)
  cfg$project <- list(name = "fx")
  w <- layers_write_project(cfg, tmp)
  for (id in names(w)) if (!isTRUE(w[[id]]$negative)) layer_mark_seen(cfg, tmp, id, w[[id]]$version, by = "test fixture", basis = "fixture")
  # task 13 part 0c: the fixture's own regression reference manifest -- the methods of the engine's manifest on the fixture's
  # stored layers (a project without an entry has no reference, so --regression would be refused)
  fixture_reference_manifest(cfg, tmp, w)
  list(cfg = cfg, root = tmp)
}

# the fixture's project config (no files written): shared by fixture_project() and the parity copies (helper-parity.R)
fixture_cfg <- function(tmp) {
  list(.root = tmp, paths = list(train = "train.parquet", test = "test.parquet", klass_notes = "", class_enrich = ""),
    run = list(seed = 1L, dev_fraction = 0.1, subsample_target = 2000L),
    eval = list(valid_divisions = NULL, exclude_divisions = "00", topk = c(1L, 5L)),
    bootstrap = list(B = 20L, seed = 1L), calibrate = list(method = "isotonic", n_bins = 5L),
    llm = list(model = "none", api_base = "http://localhost:11434", external_allowed = TRUE, external_reason = "synthetic test fixture, no real data"),
    m1 = list(max_terms = 5000L),
    data = list(id_col = "orgnr", label_col = "nace_21_code",
                text_roles = list(primary = "company_activity", secondary = "company_purpose", name = "company_name")),
    labels = list(labelled = TRUE, target_rule = list(kind = "truncate", n_chars = 2), exclude_codes = list("00")),
    classification = list(source = "from_data", from_data = list(code_col = "nace_21_code",
      title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"), list(key = "en", title_col = "nace_21_name_en")))),
    language = list(code = "nb", prompt_language = "Norwegian Bokmål", stemmer = list(snowball = "norwegian"), stopwords = "no", stopwords_by_variant = list(nb = "no", en = "en")),
    text = list(variants = list(activity = list("primary"), activity_purpose = list("primary", "secondary")), default_variant = "activity_purpose"))
}

fixture_reference_manifest <- function(cfg, root, stored, methods = NULL) {
  ms <- methods %||% unique(unlist(lapply(reference_manifest()$projects, names)))
  ent <- stats::setNames(lapply(ms, function(m) list(reference = "fixture", layers = rung_layers_used(stored, get_method(m)$rung))), ms)
  dir.create(file.path(root, "tests", "reference"), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(list(projects = stats::setNames(list(ent), cfg$project$name)), file.path(root, "tests", "reference", REFERENCE_MANIFEST),
                       auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
}

.fixture_code_root <- function() {
  r <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
  if (!file.exists(file.path(r, "renv.lock"))) r <- getwd()
  r
}

# Rscript in a process of its own with extra environment variables (task 17 part B). Not system2(env =): on Windows system2
# puts "NAME=value" on the command line, where Rscript takes it for the script's file name and never runs the script.
run_rscript <- function(args, wd = NULL, env = character(), stderr = TRUE) {
  r <- processx::run(file.path(R.home("bin"), if (.Platform$OS.type == "windows") "Rscript.exe" else "Rscript"), args, wd = wd, env = c("current", env),
                     error_on_status = FALSE, stderr_to_stdout = stderr)
  list(status = r$status, out = strsplit(r$stdout, "\r?\n")[[1]])
}

# the html of a screen: its page and the outputs in it (the parts that follow a job, a file or a choice are outputs of their
# own since task 17 part C); an output that shows nothing counts as empty
screen_html <- function(output, ids) paste(unlist(lapply(ids, function(i) as.character(tryCatch(output[[i]]$html, error = function(e) "")))), collapse = "")
SCREEN_PARTS <- list(data = c("page", "cls", "health"), setup = c("page", "fixes", "apply_btn", "diff_line", "advice", "lockbox_line"),
  classes = c("page", "classes", "class_panel", "layers", "inspection"), texts = c("page", "compound", "preview_table", "agnostic", "layers", "inspection"),
  batches = c("page", "batches"), coding = c("page", "login", "card", "sugg", "hits", "drill", "chosen"),
  settings = c("page", "keystatus", "keymsg", "testresult", "policy", "models", "throughputrec"))
