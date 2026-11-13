# R/labelling.R -- LABEL BATCHES (task 12 part A). v2 rule 3: every batch has a PURPOSE, and the purpose fixes how it is
# drawn, which coding mode applies and what its labels may be used for.
#
#   purpose           design                         mode                   use of the labels
#   audit             probability sample, pi stored  blind (forced)         quality and threshold; the gold pool; never training
#   train             targeted                       any of the three       training and the reference set; never a quality figure
#   coding            the routed units (score < t),  any of the three       the reference set and the train pool; never a quality
#                     no probability sample                                 figure (manual coding of what the model routes)
#   gold              hand-picked or a finished      blind (forced)         reference for coders and the anchoring effect
#                     audit (pi kept)
#   synthetic-review  all texts of a synthetic       blind (forced; the     accept / reject / edit; only accepted texts go to train
#                     layer version                  class is given)
# ("eval" of the spec is folded into audit: drawn from the population, or the test split when everything is labelled.
# When the project routes, the audit population is the AUTO-CODED part, units with score >= t; routed units are coded
# by hand in `coding` batches.)
#
# A batch is stored under labels/<project>/batches/<id>/ (tracked: provenance, not regenerable): manifest.json,
# units.parquet (unit, pi, stratum, n records, ...), assignments.parquet (unit x coder, overlap / gold flags, queue
# order) and events.jsonl (created, status changes, appended). Never overwritten. Coders are pseudonymous ids from the
# project setting labels.coders; real names live only in a local user setting (the repository is shared in WP10).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# a coding batch on a fully labelled population (the test split is the population): the labels cannot enter a pool
# without evaluation leakage -- accepted with this notice (reviewer, task 12 part C); with a population run as the source
# (task 15 part A2) the coding batch is drawn from the routed part of the unlabelled population and its labels enter the pools
CODING_NO_POPULATION <- "no unlabelled population; coding labels are not added to pools"
LABEL_PURPOSES <- c("audit", "train", "coding", "gold", "synthetic-review")
LABEL_MODES    <- c("blind", "decide-first", "suggestions-first")
LABEL_BLIND_PURPOSES <- c("audit", "gold", "synthetic-review")
LABEL_USES <- list(audit = c("quality", "threshold", "gold-pool"), train = c("training", "reference-set"), coding = c("reference-set", "training"),
                   gold = c("coder-check", "anchoring", "gold-pool"), `synthetic-review` = c("accept-reject", "training-if-accepted"))

labels_dir <- function(cfg, root = cfg$.root) file.path(root, cfg$paths$labels %||% file.path("labels", project_name(cfg) %||% "project"))
batches_dir <- function(cfg, root = cfg$.root) file.path(labels_dir(cfg, root), "batches")
label_coders <- function(cfg) as.character(unlist(cfg$labels$coders %||% list()))
codebook_version <- function(cfg, root = cfg$.root) {
  if (!is.null(cfg$labels$codebook_version)) return(as.character(cfg$labels$codebook_version))
  sk <- tryCatch(skeleton_build(cfg, root)$codes, error = function(e) NULL)
  if (is.null(sk)) "unversioned" else paste0("skeleton:", substr(digest::digest(sk[, .(code, parent, level)], algo = "sha256"), 1, 10))
}
# the display name of a pseudonymous coder id: a local user setting (never in the repository); the id otherwise
coder_display <- function(id) { nm <- tryCatch(user_setting_get("coder_names", list()), error = function(e) list()); v <- nm[[id]]; if (is.null(v) || !nzchar(v)) id else paste0(v, " (", id, ")") }

# ---- assignment: coders, overlap, gold items mixed in, a queue per coder -------------------------------------------------
assign_coders <- function(unit_ids, coders, overlap = 0, gold_units = character(), gold_share = 0, seed = 1L) {
  if (!length(coders)) stop("BATCH: no coders (project setting labels.coders)", call. = FALSE)
  if (overlap > 0 && length(coders) < 2L) stop("BATCH: an overlap needs at least two coders", call. = FALSE)
  if (overlap < 0 || overlap > 1 || gold_share < 0 || gold_share >= 1) stop("BATCH: overlap in [0, 1], gold share in [0, 1)", call. = FALSE)
  set.seed(seed); u <- unit_ids[sample.int(length(unit_ids))]; k <- length(coders)
  first <- coders[(seq_along(u) - 1L) %% k + 1L]
  dbl <- if (overlap > 0) sample(u, round(overlap * length(u))) else character()
  a <- data.table(unit_id = u, coder = first, is_overlap = u %in% dbl, is_gold = FALSE)
  if (length(dbl)) { i <- match(dbl, u); second <- coders[(match(first[i], coders) %% k) + 1L]
    a <- rbind(a, data.table(unit_id = dbl, coder = second, is_overlap = TRUE, is_gold = FALSE)) }
  if (gold_share > 0) {
    gpool <- setdiff(gold_units, unit_ids); if (!length(gpool)) stop("BATCH: gold items requested but the gold pool is empty", call. = FALSE)
    g <- rbindlist(lapply(coders, function(cd) { m <- ceiling(gold_share / (1 - gold_share) * a[coder == cd, .N])
      data.table(unit_id = sample(gpool, min(m, length(gpool))), coder = cd, is_overlap = FALSE, is_gold = TRUE) }))
    a <- rbind(a, g) }
  a[, queue_pos := sample.int(.N), by = coder][order(coder, queue_pos)][]
}

# ---- create / read -------------------------------------------------------------------------------------------------------
# sel: the drawn units (unit_id, n, pi, stratum, ...; a synthetic-review batch also carries text and class)
batch_create <- function(cfg, root, purpose, design, sel, coders = label_coders(cfg), overlap = 0, gold_share = 0, mode = NULL,
                         by = "user", source = list(), round = NA_integer_, note = "", seed = 1L) {
  purpose <- match.arg(purpose, LABEL_PURPOSES); sel <- as.data.table(sel)
  mode <- mode %||% if (purpose %in% LABEL_BLIND_PURPOSES) "blind" else "suggestions-first"
  mode <- match.arg(mode, LABEL_MODES)
  if (purpose %in% LABEL_BLIND_PURPOSES && mode != "blind") stop(sprintf("BATCH: a %s batch is coded blind (mode '%s' refused)", purpose, mode), call. = FALSE)
  has_pi <- "pi" %in% names(sel) && all(!is.na(sel$pi))
  if (purpose == "audit" && !has_pi) stop("BATCH: an audit batch needs an inclusion probability for every unit", call. = FALSE)
  if (purpose == "audit" && any(sel$pi <= 0 | sel$pi > 1)) stop("BATCH: inclusion probabilities lie in (0, 1]", call. = FALSE)
  if (purpose %in% c("train", "coding")) sel[, pi := NA_real_]                    # targeted / routed: never weights
  if (anyDuplicated(sel$unit_id)) stop("BATCH: a unit occurs twice in the selection", call. = FALSE)
  if (!nrow(sel)) stop("BATCH: the selection is empty", call. = FALSE)
  gold_units <- if (gold_share > 0) gold_pool_units(cfg, root) else character()
  asg <- assign_coders(sel$unit_id, coders, overlap, gold_units, gold_share, seed)
  id <- sprintf("%s_%s_%s", purpose, format(Sys.time(), "%Y%m%d_%H%M%S"), substr(digest::digest(list(sel$unit_id, Sys.time(), stats::runif(1))), 1, 6))
  d <- file.path(batches_dir(cfg, root), id); if (dir.exists(d)) stop("BATCH: ", id, " exists", call. = FALSE)
  dir.create(d, recursive = TRUE)
  if (has_pi) sel[, weight := n / pi]
  arrow::write_parquet(sel, file.path(d, "units.parquet")); arrow::write_parquet(asg, file.path(d, "assignments.parquet"))
  m <- list(id = id, project = project_name(cfg) %||% NA_character_, purpose = purpose, uses = LABEL_USES[[purpose]],
            design = design, source = source, mode = mode, round = round,
            size = list(units = nrow(sel), records = sum(sel$n %||% 0), planned = design$planned %||% NA_integer_,
                        assignments = nrow(asg), gold_items = sum(asg$is_gold), overlap_units = sum(asg$is_overlap & !duplicated(asg$unit_id))),
            inclusion = if (has_pi) "stored: weight = n_records / pi (Hajek)" else "none (never evaluated)",
            coders = as.list(coders), overlap = overlap, gold_share = gold_share, codebook_version = codebook_version(cfg, root),
            created_by = by, created_at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), note = note, seed = as.integer(seed),
            sha256 = list(units = digest::digest(file = file.path(d, "units.parquet"), algo = "sha256"),
                          assignments = digest::digest(file = file.path(d, "assignments.parquet"), algo = "sha256")))
  jsonlite::write_json(m, file.path(d, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  batch_event(cfg, root, id, "created", by, list(status = "open"))
  invisible(batch_read(cfg, root, id))
}
batch_event <- function(cfg, root, id, event, by, data = list()) {
  f <- file.path(batches_dir(cfg, root), id, "events.jsonl"); con <- file(f, open = "a", encoding = "UTF-8"); on.exit(close(con))
  writeLines(jsonlite::toJSON(c(list(event = event, by = by, at = format(Sys.time(), "%Y-%m-%d %H:%M:%S")), data), auto_unbox = TRUE, null = "null"), con)
}
batch_status <- function(cfg, root, id) {
  f <- file.path(batches_dir(cfg, root), id, "events.jsonl"); if (!file.exists(f)) return(NA_character_)
  ev <- lapply(readLines(f, warn = FALSE), jsonlite::fromJSON); st <- Filter(Negate(is.null), lapply(ev, `[[`, "status"))
  if (length(st)) st[[length(st)]] else NA_character_
}
BATCH_STATUS <- c("open", "done", "adjudicated", "locked")
batch_set_status <- function(cfg, root, id, status, by) {
  status <- match.arg(status, BATCH_STATUS); batch_event(cfg, root, id, "status", by, list(status = status)); invisible(status)
}
batch_read <- function(cfg, root, id) {
  d <- file.path(batches_dir(cfg, root), id); if (!dir.exists(d)) stop("BATCH: no batch ", id, call. = FALSE)
  m <- jsonlite::read_json(file.path(d, "manifest.json"), simplifyVector = TRUE)
  for (k in c("units", "assignments")) if (!identical(digest::digest(file = file.path(d, paste0(k, ".parquet")), algo = "sha256"), m$sha256[[k]]))
    stop("BATCH: ", id, "/", k, ".parquet differs from its manifest (batches are never overwritten)", call. = FALSE)
  list(manifest = m, units = as.data.table(arrow::read_parquet(file.path(d, "units.parquet"))),
       assignments = as.data.table(arrow::read_parquet(file.path(d, "assignments.parquet"))), status = batch_status(cfg, root, id))
}
batches_list <- function(cfg, root) {
  d <- list.dirs(batches_dir(cfg, root), recursive = FALSE); if (!length(d)) return(data.table())
  rbindlist(lapply(d, function(x) { m <- tryCatch(jsonlite::read_json(file.path(x, "manifest.json")), error = function(e) NULL); if (is.null(m)) return(NULL)
    data.table(id = m$id, purpose = m$purpose, design = m$design$kind %||% "", round = m$round %||% NA_integer_, units = m$size$units, records = m$size$records,
               coders = length(m$coders), overlap = m$overlap, gold_share = m$gold_share, mode = m$mode, created_at = m$created_at,
               status = batch_status(cfg, root, m$id)) }), fill = TRUE)[order(-xtfrm(created_at))][]
}
# the gold pool's units: audit and gold batches (labels arrive in part B; in part A the pool is the drawn units)
gold_pool_units <- function(cfg, root) {
  b <- batches_list(cfg, root); if (!nrow(b)) return(character())
  unique(unlist(lapply(b[purpose %in% c("audit", "gold") & status %in% c("done", "adjudicated", "locked")]$id, function(i) batch_read(cfg, root, i)$units$unit_id)))
}
# units already in any batch (a fresh audit and a train batch never repeat them)
labelled_units <- function(cfg, root, purposes = LABEL_PURPOSES) {
  b <- batches_list(cfg, root); if (!nrow(b)) return(character())
  unique(unlist(lapply(b[purpose %in% purposes]$id, function(i) batch_read(cfg, root, i)$units$unit_id)))
}

# ---- gold and synthetic-review selections ---------------------------------------------------------------------------------
gold_from_audit <- function(cfg, root, audit_id) {
  b <- batch_read(cfg, root, audit_id)
  if (!identical(b$manifest$purpose, "audit")) stop("BATCH: ", audit_id, " is not an audit batch", call. = FALSE)
  if (!b$status %in% c("done", "adjudicated", "locked")) stop("BATCH: a gold set comes from a FINISHED audit (", audit_id, " is ", b$status, ")", call. = FALSE)
  list(units = b$units[, intersect(c("unit_id", "n", "pi", "stratum", "pred1", "score1"), names(b$units)), with = FALSE],
       design = list(kind = "from_audit", audit = audit_id, planned = nrow(b$units)))
}
gold_from_ids <- function(frame, ids) {
  f <- as.data.table(frame)[unit_id %in% ids]; miss <- setdiff(ids, f$unit_id)
  if (length(miss)) stop("BATCH: unknown unit(s): ", paste(utils::head(miss, 5), collapse = ", "), call. = FALSE)
  list(units = f[, .(unit_id, n, pi = NA_real_, stratum = NA_character_)], design = list(kind = "hand_picked", planned = length(ids)))
}
synthetic_review_selection <- function(cfg, root, layer_id = "synthetic", version = NULL) {
  x <- layer_load_stored(cfg, root, layer_id, version); if (is.null(x)) stop("BATCH: no stored synthetic layer '", layer_id, "'", call. = FALSE)
  vs <- layer_versions(cfg, root, layer_id); v <- version %||% vs[[length(vs)]]$version
  if (length(Filter(function(b) identical(b$layer, sprintf("%s_v%s", layer_id, v)), lapply(batches_dir_manifests(cfg, root), `[[`, "source")))) stop("BATCH: layer ", layer_id, "_v", v, " already has a review batch", call. = FALSE)
  u <- x$content[, .(unit_id = sprintf("syn:%s_v%s:%04d", layer_id, v, seq_len(.N)), n = 1L, pi = NA_real_, stratum = NA_character_, class = div, text)]
  list(units = u, design = list(kind = "all_texts", layer = sprintf("%s_v%s", layer_id, v), planned = nrow(u)), source = list(layer = sprintf("%s_v%s", layer_id, v)))
}
batches_dir_manifests <- function(cfg, root) lapply(list.dirs(batches_dir(cfg, root), recursive = FALSE), function(x) tryCatch(jsonlite::read_json(file.path(x, "manifest.json")), error = function(e) list()))

# ---- the population frame for an audit, from a run's predictions -----------------------------------------------------------
# role "test": the test file's units (the population when everything is labelled); "train": the train file's units
# (for train batches, with OUT-OF-FOLD scores: a cross-fit run); "unlabelled": the units of a population run (R/population.R). Reads predictions and the unit membership, no labels.
audit_frame <- function(cfg, root, run_dir, role = c("test", "train", "unlabelled"), file = NULL) {
  role <- match.arg(role); if (role == "unlabelled") return(population_frame(cfg, root, run_dir))       # task 15 part A2: a population run
  f <- file %||% if (file.exists(file.path(run_dir, "predictions_full.parquet"))) "predictions_full.parquet" else "scores.parquet"
  pred <- arrow::read_parquet(file.path(run_dir, f))
  ud <- units_project_dir(cfg, root); mf <- file.path(ud, sprintf("members_%s.parquet", role))
  members <- if (file.exists(mf)) arrow::read_parquet(mf) else { rec <- proj_read_records(cfg, proj_path(root, cfg$paths[[role]]), label = FALSE); units_build(cfg, rec, label_col = NULL)$members }
  scores_units(pred, members)
}

# ---- runs of this project that can serve as a score source ---------------------------------------------------------------
# audit: full runs of the project with predictions on the test split; train: cross-fit runs (out-of-fold on train)
label_score_sources <- function(cfg, root) {
  pj <- project_name(cfg); d <- list.dirs(file.path(root, "runs"), recursive = FALSE)
  d <- d[grepl("/[0-9]{8}_[0-9]{6}_", d) & file.exists(file.path(d, "predictions_full.parquet")) & file.exists(file.path(d, "summary.json"))]
  full <- rbindlist(lapply(d, function(x) { s <- tryCatch(jsonlite::read_json(file.path(x, "summary.json")), error = function(e) NULL)
    c <- tryCatch(yaml::read_yaml(file.path(x, "config.yml")), error = function(e) NULL)
    if (is.null(s) || !identical(s$mode, "full")) return(NULL)
    p <- c$project$name %||% NA_character_; if (!is.na(p) && !identical(p, pj)) return(NULL)
    if (is.na(p) && !identical(c$paths$train, cfg$paths$train)) return(NULL)
    data.table(kind = "test", dir = x, id = basename(x), method = s$method) }), fill = TRUE)
  cf <- crossfit_runs(root, pj); if (nrow(cf)) cf <- cf[, .(kind = "train", dir, id, method)]
  pop <- tryCatch(population_runs(cfg, root), error = function(e) data.table()); if (nrow(pop)) pop <- pop[, .(kind, dir, id, method)]   # task 15 part A2
  rbind(full, cf, pop, fill = TRUE)
}

# ---- one entry point for the GUI job, scripts and tests: a batch from a specification ------------------------------------
# spec: purpose, design ("stratified" | "threshold" | "targeted" | "from_audit" | "hand_picked" | "all_texts"), source
# (run dir), size, min_per_class, threshold, g_min, components, source2, audit_id, ids, layer, version, coders, overlap,
# gold_share, mode, round, seed, by
# task 14 part B (reviewer decision 2): the audit from screen 5's routing slider is a SECOND-PHASE sample. Frame = the
# promoted row's EVALUATION SUBSAMPLE (a probability sample of the test population with known weights) restricted to the
# auto-coded part (calibrated score >= t), per text unit; a unit's n = the sum of the subsample weights of its frame records
# (1 / pi_subsample each), so batch_create's weight n / pi = sum(1 / pi_subsample) / pi_audit: the inclusion probability of
# a record is pi_audit x pi_subsample. Stratified by predicted class, PPS on n (Poisson). In production the frame is the
# unlabelled population (the ordinary audit path).
audit_second_phase <- function(cfg, root, run_dir, threshold, size, min_per_class = 5L, seed = 1L, env = NULL) {
  if (!file.exists(file.path(run_dir, "eval_calibrated.parquet"))) stop("BATCH: the run has no stored calibrated scores (eval_calibrated.parquet); a second-phase audit needs a promotion made since task 14 part A", call. = FALSE)
  ev <- results_test_eval(run_dir)[!is.na(p) & !is.na(pred1) & p >= threshold]
  if (!nrow(ev)) stop(sprintf("BATCH: no evaluation record reaches the threshold %s", format(threshold)), call. = FALSE)
  mf <- file.path(units_project_dir(cfg, root), "members_test.parquet")
  m <- if (file.exists(mf)) as.data.table(arrow::read_parquet(mf)) else { rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test), label = FALSE); as.data.table(units_build(cfg, rec, label_col = NULL)$members) }
  ev[, unit_id := m$unit_id[match(doc_id, as.character(m$orgnr))]]
  if (anyNA(ev$unit_id)) stop("BATCH: evaluation records without a text unit (the unit table does not match the run)", call. = FALSE)
  fr <- ev[, .(n = sum(weight), records = .N, pred1 = pred1[which.max(p)], score1 = max(p)), by = unit_id]
  fr <- fr[!unit_id %in% labelled_units(cfg, root, c("audit", "gold"))]                                    # every audit is fresh
  x <- design_audit_stratified(fr, size, min_per_class, seed, pps = TRUE)
  x$units <- merge(x$units, fr[, .(unit_id, records_in_subsample = records)], by = "unit_id")
  x$design$second_phase <- list(first_phase = "evaluation subsample of the promoted run (known weights)", frame = sprintf("calibrated score >= %s", format(threshold)),
                                n = "sum of the subsample weights of the unit's frame records (1 / pi_subsample)", weight = "n / pi_audit = sum(1 / pi_subsample) / pi_audit",
                                inclusion = "pi_audit x pi_subsample per record", production = "in production the frame is the unlabelled population")
  x$source <- list(run = basename(run_dir), role = "test (evaluation subsample)", population = sprintf("calibrated score >= %s (auto-coded part; second phase)", format(threshold)))
  x
}
batch_from_spec <- function(cfg, root, spec) {
  s <- function(k, d = NULL) spec[[k]] %||% d
  purpose <- s("purpose"); seed <- as.integer(s("seed", 1L)); src <- list()
  sel <- switch(purpose,
    audit = if (!is.null(s("source")) && is_population_run(s("source"))) population_batch_selection(cfg, root, spec, "audit")             # task 15 part A2: first phase
            else if (identical(s("frame"), "subsample")) audit_second_phase(cfg, root, s("source"), as.numeric(s("threshold")), as.integer(s("size")), as.integer(s("min_per_class", 5L)), seed) else {
              fr <- audit_frame(cfg, root, s("source"), "test"); fr <- fr[!unit_id %in% labelled_units(cfg, root, c("audit", "gold"))]   # every audit is fresh
              fr <- audit_population(fr, s("threshold"))                                                      # the auto-coded part when the project routes
              src <- list(run = basename(s("source")), role = "test", population = if (is.null(s("threshold"))) "all" else sprintf("score >= %s", s("threshold")))
              if (identical(s("design"), "threshold")) design_audit_threshold(fr, as.integer(s("size")), as.numeric(s("threshold")), as.numeric(s("g_min", 0.05)), seed)
              else design_audit_stratified(fr, as.integer(s("size")), as.integer(s("min_per_class", 5L)), seed, pps = !isFALSE(s("pps", TRUE))) },
    train = { fr <- audit_frame(cfg, root, s("source"), "train"); fr2 <- if (!is.null(s("source2"))) audit_frame(cfg, root, s("source2"), "train") else NULL
              src <- list(run = basename(s("source")), role = "train (out-of-fold)", run2 = if (!is.null(s("source2"))) basename(s("source2")))
              pairs <- if (any(vapply(s("components"), function(x) identical(x$kind, "llm_disagreement"), TRUE))) { p <- llm_disagreement_pairs(cfg, root, s("llm_batches"))
                if (!is.null(p) && nrow(p)) attr(p, "target") <- function(x) proj_target(cfg, x); p } else NULL
              if (!is.null(pairs)) src$llm_pairs <- nrow(pairs)
              design_train(fr, as.integer(s("size")), s("components"), fr2, s("threshold"), exclude = labelled_units(cfg, root), seed = seed, pairs = pairs) },
    coding = if (!is.null(s("source")) && is_population_run(s("source"))) population_batch_selection(cfg, root, spec, "coding") else { fr <- audit_frame(cfg, root, s("source"), "test"); src <- list(run = basename(s("source")), role = "test", population = sprintf("score < %s (routed)", s("threshold")))
               if (proj_labelled(cfg)) { src$pools <- "none"; src$notice <- CODING_NO_POPULATION; message("BATCH: ", CODING_NO_POPULATION) }  # reviewer, part C
               design_coding(fr, as.numeric(s("threshold")), if (is.null(s("size"))) NULL else as.integer(s("size")), exclude = labelled_units(cfg, root)) },
    gold = if (!is.null(s("audit_id"))) gold_from_audit(cfg, root, s("audit_id")) else gold_from_ids(audit_frame(cfg, root, s("source"), "test"), s("ids")),
    `synthetic-review` = { x <- synthetic_review_selection(cfg, root, s("layer", "synthetic"), s("version")); src <- x$source; x },
    stop("BATCH: unknown purpose '", purpose, "'", call. = FALSE))
  if (!is.null(sel$source)) src <- sel$source                                                                   # the second-phase audit names its own source
  batch_create(cfg, root, purpose, sel$design, sel$units, coders = unlist(s("coders", label_coders(cfg))), overlap = as.numeric(s("overlap", 0)),
               gold_share = as.numeric(s("gold_share", 0)), mode = s("mode"), by = s("by", "user"), source = src, round = s("round", NA_integer_), seed = seed)
}
batch_job <- function(root, cfg_path, spec, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root); job_progress(stage = "drawing")
  b <- batch_from_spec(cfg, root, spec); m <- b$manifest
  cat(sprintf("batch %s: %s, %d units (%d records), %d assignments\n", m$id, m$purpose, m$size$units, m$size$records, m$size$assignments)); invisible(TRUE)
}

