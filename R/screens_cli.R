# R/screens_cli.R -- task 15 part A: the five screens by script. Each function calls the SAME engine entry points with
# the SAME arguments as the screen's button (the job function's body, or the module's synchronous call), in the order a
# user goes through the screen with its defaults. scripts/15_screens.R is the command line; tests/testthat/
# test-gui-parity.R (the umbrella) drives each screen's GUI path on one copy of a project and this path on another and
# compares the artefacts byte for byte (after stripping the documented volatile fields). No side effects at source time.
#
# The steps:
#   screen 1  health check -> (optional) setup fixes -> Next (lock): sealed splits, the locked config
#   screen 2  Apply layers -> mark every positive layer seen (the inspector's "Mark as seen")
#   screen 3  New batch (a specification, as the batch form builds it) -> one label on the batch's first card
#   screen 4  Run a design on dev (saved first, then design_run)
#   screen 5  the report (figures), the research bundle; with `promote`: promote a row and Export for production
# Every function returns the paths it wrote, so the parity test and the end-to-end script know what to compare / show.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a


.scr_save <- function(cfg, root) { validate_project(cfg); p <- intake_save_config(cfg, .data_config_name(cfg), root = root); load_config(path = p, root = root) }

# screen 1: health_job's call, setup_apply_job's call (with the module's default params), then setup_server's Next
screen1_script <- function(cfg, root, fixes = character(), params = NULL) {
  health_run(cfg, root)
  if (length(fixes)) {
    params <- params %||% list(min_per_class = 200L, eval_target = cfg$run$subsample_target, cutoff = NULL)
    # the screen saves the evaluation-sample rule as its two inputs change (setup_server's rule observer)
    es <- cfg$setup$eval_sample
    if (!identical(as.integer(params$min_per_class), as.integer(es$min_per_class %||% 200L)) || !identical(as.integer(params$eval_target), as.integer(es$target %||% cfg$run$subsample_target)))
      cfg <- .scr_save(setup_set_rules(cfg, list(min_per_class = params$min_per_class, eval_target = params$eval_target)), root)
    r <- setup_apply(cfg, root, fixes, params, base_version = if (identical(cfg$setup$splits_version %||% "v1", "v1")) NULL else cfg$setup$splits_version)
    cfg$setup$splits_version <- r$name; cfg <- .scr_save(cfg, root)
  }
  cfg <- .scr_save(setup_lock(cfg, root), root)
  list(cfg = cfg, splits = .setup_splits_base(cfg, root))
}

# screen 2: layers_job's call, then "Mark as seen" on each positive layer's latest version with the stored content
screen2_script <- function(cfg, root, by) {
  w <- layers_write_project(cfg, root)
  for (id in names(w)) if (!isTRUE(w[[id]]$negative)) layer_mark_seen(cfg, root, id, w[[id]]$version, by = by)
  list(layers = names(w))
}

# screen 3: batch_job's call with the form's specification, then the coding card's Save on the first unit of `coder`
screen3_script <- function(cfg, root, spec, coder, label, via = "drilldown", comment = "") {
  b <- batch_read(cfg, root, batch_from_spec(cfg, root, spec)$manifest$id)
  u <- coder_queue(cfg, root, b, coder)$todo$unit_id[1]
  label_write(cfg, root, b, u, coder, "coded", label = label, label_secondary = NA_TEXT, comment = comment, via = via, suggestions_shown = character(),
              suggestion_source = NA_TEXT, chosen_rank = -1L, first_choice = NA_TEXT, duration_s = 0, edited_text = NA_TEXT)
  list(batch = b$manifest$id, unit = u)
}

# screen 4: Run (design_new with the form's defaults, design_save, design_run_job's call)
screen4_script <- function(cfg, root, name, text, sample_n = 10000L, objective = "top1") {
  d <- design_new(cfg, root, name, text, objective = objective, policy = cfg$policy$information %||% "research", constraints = list(llm_calls = 0, llm_tokens = 0))
  if (!isTRUE(d$ok)) stop(paste(c("SCREENS: the design is not valid", d$errors), collapse = "\n"), call. = FALSE)
  f <- design_save(d, cfg, root)
  r <- design_run(cfg, root, f, sample_n = if (is.na(sample_n %||% NA)) NULL else as.integer(sample_n))
  list(design = f, run_dir = r$dir)
}

# screen 5: report_job's call (html), export_job's bundle; with `promote` (a row number and a reason): results_promote_job's
# call, then export_production_job's call on the promoted run
screen5_script <- function(cfg, root, design_path, run_dir, formats = "html", promote = NULL) {
  rep <- render_design_report(cfg, root, run_dir, NULL, formats)
  bun <- research_bundle(cfg, root, run_dir, report_files = rep)
  prod <- NULL
  if (!is.null(promote)) {
    pr <- design_promote_row(cfg, root, design_path, as.integer(promote$row), promote$reason); prom <- pr$run_dir
    prod <- export_production(cfg, root, pr$run_dir); owd <- setwd(dirname(prod)); on.exit(setwd(owd)); utils::zip(paste0(prod, ".zip"), basename(prod), flags = "-qr9X")
  }
  list(report = rep, bundle = bun, production = prod, promotion_run = if (!is.null(promote)) prom else NULL)
}

# ---- a project end to end in a temporary copy (scripts/15_screens.R) ----------------------------------------------------------
# The copy holds the project's config (coders + "script_e2e") and its INPUT files (the intake files, the class-enrichment
# and Klass-notes inputs); nothing derived (splits, layers, units, labels, designs, runs). Each screen runs in tryCatch: the
# first engine refusal stops the walk and is returned with its screen and message.
SCREENS_SCRIPT_CODER <- "script_e2e"
SCREENS_SCRIPT_NOTE  <- "pipeline test: label copied from the data's truth by the script coder; never a quality figure"
screens_copy_project <- function(cfg_file, root, to = tempfile("e2e")) {
  cfg <- load_config(path = cfg_file, root = root); dir.create(file.path(to, "config"), recursive = TRUE)
  ins <- unique(c(vapply(intake_files(cfg), function(f) f$path %||% "", ""), unlist(cfg$paths[c("train", "test", "class_enrich", "klass_notes")])))
  ins <- ins[nzchar(ins)]; ins <- ins[vapply(ins, function(f) file.exists(proj_path(root, f)), TRUE)]
  for (f in ins) { d <- file.path(to, f); dir.create(dirname(d), recursive = TRUE, showWarnings = FALSE); file.copy(proj_path(root, f), d) }
  y <- yaml::read_yaml(cfg_file); y$labels$coders <- unique(c(unlist(y$labels$coders), SCREENS_SCRIPT_CODER)); y$setup <- NULL
  p <- file.path(to, "config", basename(cfg_file)); yaml::write_yaml(y, p)
  list(root = to, cfg_path = p, files = ins)
}
screens_e2e <- function(cfg_file, root, through = 5L, sample_n = 10000L, keep = FALSE, log = function(...) invisible(), population = FALSE) {
  cp <- screens_copy_project(cfg_file, root); r <- cp$root
  if (!keep) on.exit(unlink(r, recursive = TRUE, force = TRUE), add = TRUE)      # force: a saved design is read-only, and Windows does not delete such a file without it
  out <- list(root = r, files = cp$files, stopped = NULL); log("copy: %s (%d input files)", r, length(cp$files))
  step <- function(n, expr) { if (!is.null(out$stopped) || n > through) return(invisible(NULL))
    v <- tryCatch(expr, error = function(e) { out$stopped <<- list(screen = n, reason = conditionMessage(e)); NULL }); v }
  cfg <- load_config(path = cp$cfg_path, root = r)
  s1 <- step(1L, { x <- screen1_script(cfg, r); cfg <- x$cfg
    real <- file.path(.setup_splits_base(load_config(path = cfg_file, root = root), root), "manifest.json")
    same <- if (file.exists(real)) identical(jsonlite::read_json(file.path(x$splits, "manifest.json"))$content_sha256, jsonlite::read_json(real)$content_sha256) else NA
    log("screen 1: sealed splits %s (content hashes equal to the real project's sealed splits: %s)", x$splits, same); x$same_as_real <- same; x })
  s2 <- step(2L, { x <- screen2_script(cfg, r, SCREENS_SCRIPT_CODER); log("screen 2: layers %s", paste(x$layers, collapse = ", ")); x })
  s3 <- step(3L, { src <- run_benchmark(cfg, method_id = "M0b_tfidf_logreg", mode = "full", root = r, regression = TRUE)$run_dir
    spec <- list(purpose = "audit", design = "stratified", source = src, size = 40L, min_per_class = 1L, pps = TRUE, coders = SCREENS_SCRIPT_CODER, overlap = 0, gold_share = 0, by = SCREENS_SCRIPT_CODER)
    b <- batch_read(cfg, r, batch_from_spec(cfg, r, spec)$manifest$id); truth <- screens_unit_truth(cfg, r, b)
    for (u in coder_queue(cfg, r, b, SCREENS_SCRIPT_CODER)$todo$unit_id)
      label_write(cfg, r, b, u, SCREENS_SCRIPT_CODER, "coded", label = truth[[u]], comment = SCREENS_SCRIPT_NOTE, via = "drilldown", suggestions_shown = character(), duration_s = 0)
    n <- nrow(labels_read(cfg, r, batch = b$manifest$id)); log("screen 3: audit batch %s (%d units) from %s; %d labels by the script coder (%s)", b$manifest$id, nrow(b$units), basename(src), n, SCREENS_SCRIPT_NOTE)
    list(batch = b$manifest$id, labels = n, source = src) })
  s4 <- step(4L, { x <- screen4_script(cfg, r, "e2e", "majority\nlogreg", sample_n = sample_n); log("screen 4: design run on dev %s", x$run_dir); x })
  s5 <- step(5L, { x <- screen5_script(cfg, r, s4$design, s4$run_dir, promote = list(row = 2L, reason = "task 15 end-to-end test in a temporary copy"))
    log("screen 5: report %s | bundle %s | production export %s", paste(basename(x$report), collapse = ", "), basename(x$bundle), basename(x$production)); x })
  # task 15 part A2 (population = TRUE): the unlabelled population path in the copy, after screen 5's promotion
  s6 <- if (isTRUE(population) && through >= 5L && is.null(out$stopped)) tryCatch(screens_population_e2e(cfg, r, s5$promotion_run, log), error = function(e) { out$stopped <<- list(screen = 6L, reason = conditionMessage(e)); NULL })
  out$screens <- list(s1, s2, s3, s4, s5); out$population <- s6; out
}

# the population path in a temporary copy (task 15 part A2, acceptance on ESCO): the copy's population file, when the project
# has none, is the TEST file's records with the label columns removed (ids prefixed "pop_") -- a pipeline test in the copy
# only: the promotion already read those texts, the script coder copies the truth, and nothing here is a quality figure.
# Steps: score the population with the promoted row -> first-phase audit of the auto-coded part -> coding batch of the routed
# part -> both coded by the script coder -> coding labels in the reference set and the train pool -> round 1 -> a fresh
# audit -> round 2 (the previous threshold checked).
SCREENS_POPULATION_NOTE <- "pipeline test: the copy's population is the test file without labels; labels by the script coder; never a quality figure"
screens_population_e2e <- function(cfg, root, promotion_run, log = function(...) invisible()) {
  if (is.null(proj_population_path(cfg))) {
    rec <- as.data.table(pq_read(proj_path(root, cfg$paths$test))); keep <- setdiff(names(rec), c(cfg$data$label_col, unlist(lapply(proj_class_variants(cfg), `[[`, "title_col"))))
    po <- rec[, ..keep]; po[[cfg$data$id_col]] <- paste0("pop_", po[[cfg$data$id_col]]); arrow::write_parquet(po, file.path(root, "population_e2e.parquet"))
    cfg <- intake_add_file(cfg, list(path = "population_e2e.parquet", role = "unlabelled"), root = root); cfg <- .scr_save(cfg, root) }
  s <- population_score(cfg, root, promotion_run, by = SCREENS_SCRIPT_CODER); fr <- population_frame(cfg, root, s$dir)
  truth <- .scr_population_truth(cfg, root, s$dir)
  code <- function(b) { for (u in coder_queue(cfg, root, b, SCREENS_SCRIPT_CODER)$todo$unit_id)
    label_write(cfg, root, b, u, SCREENS_SCRIPT_CODER, "coded", label = truth[[u]] %||% b$units$pred1[b$units$unit_id == u], comment = SCREENS_POPULATION_NOTE, via = "drilldown", duration_s = 0); b }
  spec <- function(purpose, ...) c(list(purpose = purpose, source = s$dir, coders = SCREENS_SCRIPT_CODER, by = SCREENS_SCRIPT_CODER), list(...))
  a1 <- code(batch_read(cfg, root, batch_from_spec(cfg, root, spec("audit", size = 30L))$manifest$id))
  cb <- if (any(fr$route == "manual")) code(batch_read(cfg, root, batch_from_spec(cfg, root, spec("coding", size = 30L, mode = "blind"))$manifest$id)) else NULL
  r1 <- round_add(cfg, root, s$dir, a1$manifest$id, by = SCREENS_SCRIPT_CODER)
  a2 <- code(batch_read(cfg, root, batch_from_spec(cfg, root, spec("audit", size = 30L, seed = 2L))$manifest$id))
  r2 <- round_add(cfg, root, s$dir, a2$manifest$id, by = SCREENS_SCRIPT_CODER)
  tp <- suppressWarnings(train_pool(cfg, root)); rv <- reference_validated(cfg, root)
  x <- list(run = s$dir, records = s$info$file$records, auto_share = s$info$routed$auto_share, audit1 = nrow(a1$units), coding = if (is.null(cb)) 0L else nrow(cb$units),
            coding_in_train_pool = if (is.null(cb)) NA else all(cb$units$unit_id %in% tp$unit_id), coding_in_reference = if (is.null(cb)) NA else all(cb$units$unit_id %in% rv$unit_id),
            audit_in_train_pool = any(a1$units$unit_id %in% tp$unit_id), rounds = rounds_table(cfg, root), audit2_fresh = !length(intersect(a1$units$unit_id, a2$units$unit_id)),
            previous_check = r2$previous_check$state %||% NA_character_)
  log("population: %d records scored, %.1f%% auto; audit %d units, coding %d units; rounds %d (previous check: %s) -- %s", x$records, 100 * x$auto_share, x$audit1, x$coding, nrow(x$rounds), x$previous_check, SCREENS_POPULATION_NOTE)
  x
}
.scr_population_truth <- function(cfg, root, pop_dir) {
  m <- as.data.table(pq_read(file.path(pop_dir, "members.parquet"))); rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test))
  m[, code := as.character(rec[[cfg$data$label_col]])[match(sub("^pop_", "", as.character(orgnr)), as.character(rec$orgnr))]]
  t <- m[!is.na(code), .N, by = .(unit_id, code)][order(unit_id, -N, code)][, .SD[1], by = unit_id]; stats::setNames(as.list(t$code), t$unit_id)
}
# the truth of a batch's units (most frequent label of the unit's records, ties by code), for the script coder only
screens_unit_truth <- function(cfg, root, b) {
  rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test)); m <- as.data.table(pq_read(file.path(units_project_dir(cfg, root), "members_test.parquet")))
  d <- data.table(id = as.character(rec$orgnr), code = as.character(rec[[cfg$data$label_col]]))     # proj_read_records names the id column orgnr
  d[, unit_id := m$unit_id[match(id, as.character(m$orgnr))]]
  t <- d[unit_id %in% b$units$unit_id, .N, by = .(unit_id, code)][order(unit_id, -N, code)][, .SD[1], by = unit_id]
  stats::setNames(as.list(t$code), t$unit_id)
}
