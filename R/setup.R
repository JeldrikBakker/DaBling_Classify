# R/setup.R -- screen 1B "Setup" (task 10 part D): fixes that write NEW split versions, the evaluation rules, the
# lock, and the reproduction check of the canonical splits (task item 18).
#
# Every fix writes a new version under <splits>/versions/<name>/ (never overwriting; the canonical sealed set stays
# version 1) with train/dev/test id lists, the evaluation subsample, a sealed manifest (content hashes, the fixes and
# their parameters, seed) and a diff against its base (counts per set and per class). A version that reassigns
# records across the original files has layout "pooled"; splits_load() reads it from both files (R/splits.R).
# Fixes: groupwise (identical normalised texts stay in one set), temporal (train before a cutoff, test from it),
# inconsistent (texts with more than one label in train are excluded from test), eval_sample (stratified evaluation
# sample with a minimum per class, weights back to the population), reference_exclude (reference records whose
# text occurs in test are excluded from the reference set). Deduplication with weights is not a fix: it is the
# engine's unit of work (part B) and shown as applied. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

SETUP_FIXES <- c("groupwise", "temporal", "inconsistent", "eval_sample", "reference_exclude")

.setup_splits_base <- function(cfg, root) file.path(root, cfg$paths$splits %||% "splits")

# the records of both files with what the fixes need: id, eval label, primary text key, blank, time
.setup_pool <- function(cfg, root) {
  loc <- proj_text_locale(cfg); tcol <- cfg$data$time_col
  rd <- function(role) { p <- proj_path(root, cfg$paths[[role]]); d <- .read_split_cols(p, cfg)
    if (!is.null(tcol)) d[, time := as.character(pq_read(p, col_select = tidyselect::all_of(tcol))[[1]])]
    d[, file := role][] }
  P <- rbind(rd("train"), rd("test"), fill = TRUE)
  if (anyDuplicated(P$orgnr)) stop("SETUP: record ids are not unique across the train and test file; a pooled re-split needs unique ids", call. = FALSE)
  P[, blank := is.na(ptext) | !nzchar(trimws(ptext))]
  P[, nk := proj_normalise_text(ptext, loc)]                # the D-B1 key (seen flag), blank -> ""
  P[, key := nk]; P[blank == TRUE, key := paste0("\x01", orgnr)]   # grouping: blank texts are not one text, each record is its own group
  P[]
}

# group-wise re-split: every normalised text (group) goes to one set; within each stratum (the group's majority
# label) groups are shuffled with the seed and taken into test until the stratum's test share is reached, then dev
.setup_groupwise <- function(P, test_share, dev_fraction, seed) {
  g <- P[, .N, by = .(key, div2)][order(key, -N, div2, method = "radix")][, .(lab = div2[1], n = sum(N)), by = key]
  set.seed(seed); g[, r := runif(.N)]
  # a group is taken while the running total stays nearest the target (its midpoint below the target), so one big
  # group never sweeps a whole stratum into test or dev
  take <- function(d, share) { d <- d[order(r)]; tot <- sum(d$n); cum <- cumsum(d$n) - d$n; d$key[cum + d$n / 2 < share * tot] }
  test_keys <- g[, .(k = list(take(.SD, test_share))), by = lab]$k |> unlist()
  rest <- g[!key %in% test_keys]; rest[, r := runif(.N)]
  dev_keys <- rest[, .(k = list(take(.SD, dev_fraction))), by = lab]$k |> unlist()
  P[, split := fifelse(key %in% test_keys, "test", fifelse(key %in% dev_keys, "dev", "train"))]
  n <- table(factor(P$split, levels = c("train", "dev", "test")))
  if (any(n == 0L)) stop(sprintf("SETUP: a group-wise split leaves %s empty (too few distinct texts per class: train %d, dev %d, test %d)",
                                 paste(names(n)[n == 0L], collapse = " and "), n[["train"]], n[["dev"]], n[["test"]]), call. = FALSE)
  P[]
}

# temporal split: test = records at or after the cutoff (default: the time quantile that keeps the original test
# share); records without a time stay in train (counted); dev is carved from train, stratified, like make_splits
.setup_temporal <- function(P, test_share, dev_fraction, seed, cutoff = NULL) {
  if (!"time" %in% names(P)) stop("SETUP: a temporal split needs a time column (data.time_col)", call. = FALSE)
  tt <- suppressWarnings(as.Date(substr(P$time, 1, 10)))
  if (is.null(cutoff)) cutoff <- as.character(stats::quantile(tt, 1 - test_share, type = 1, na.rm = TRUE))
  P[, split := fifelse(!is.na(tt) & tt >= as.Date(cutoff), "test", "train")]
  set.seed(seed)
  tr <- which(P$split == "train")
  dev <- unlist(lapply(split(tr, P$div2[tr]), function(ix) ix[sample.int(length(ix), min(length(ix), max(1L, round(length(ix) * dev_fraction))))]))
  P[dev, split := "dev"]
  attr(P, "cutoff") <- cutoff; attr(P, "no_time") <- sum(is.na(tt)); P
}

# stratified evaluation sample with a minimum per class: each class gets max(min, its proportional share) records
# (all of them when it has fewer); weight = population / sample, so the weights sum to the population
make_eval_subsample_min <- function(cfg, test_dt, target, min_per_class, seed = cfg$run$seed) {
  counts <- test_dt[, .(pop = .N), by = div2][txt_order(div2)]
  counts[, samp := pmin(pop, pmax(as.integer(min_per_class), as.integer(round(pop / sum(pop) * target))))]
  set.seed(seed)
  sub <- test_dt[counts, on = "div2"][, { n <- samp[1L]; .SD[sample(.N, min(n, .N))] }, by = div2]
  sub[, weight := pop / samp]
  out <- sub[, .(orgnr, div2, seen_in_train, weight)]
  list(subsample = out, n = nrow(out), sum_weights = sum(out$weight))
}

# per-set counts and per-class counts of a split assignment
.setup_counts <- function(train, test) list(train = sum(train$split == "train"), dev = sum(train$split == "dev"), test = nrow(test))
.setup_per_class <- function(train, test) {
  a <- train[, .(train = sum(split == "train"), dev = sum(split == "dev")), by = .(class = div2)]
  b <- test[, .(test = .N), by = .(class = div2)]
  m <- merge(a, b, by = "class", all = TRUE); for (c in c("train", "dev", "test")) set(m, which(is.na(m[[c]])), c, 0L); m[txt_order(class)]
}

# apply the selected fixes on top of a base version (default: the canonical sealed splits) and write a new version.
# fixes: character vector of SETUP_FIXES; params: list(cutoff, eval_target, min_per_class, seed)
setup_apply <- function(cfg, root = cfg$.root, fixes, params = list(), base_version = NULL, name = NULL,
                        progress = function(msg) invisible()) {
  fixes <- intersect(SETUP_FIXES, fixes)
  if (!length(fixes)) stop("SETUP: no fix selected", call. = FALSE)
  if (all(c("groupwise", "temporal") %in% fixes)) stop("SETUP: choose either the group-wise or the temporal re-split, not both", call. = FALSE)
  base_dir <- .setup_splits_base(cfg, root)
  # task 15 part A (found by the screen-1 parity test): on a new project version 1 does not exist yet; it is created here by
  # the same default path as Next (setup_lock), so "Apply selected fixes" works before the first lock
  if (is.null(base_version) && !file.exists(file.path(base_dir, "manifest.json"))) { progress("creating version 1 (the default path)"); make_project_splits(cfg, root, out_dir = base_dir) }
  if (!is.null(base_version) && !identical(base_version, "v1")) base_dir <- file.path(base_dir, "versions", base_version)
  progress("reading the base version")
  sp <- splits_load(cfg, dir = base_dir, train_path = proj_path(root, cfg$paths$train), test_path = proj_path(root, cfg$paths$test))
  seed <- as.integer(params$seed %||% cfg$run$seed); devf <- cfg$run$dev_fraction
  P <- .setup_pool(cfg, root)
  # the base assignment
  P[, split := NA_character_]
  P[sp$train, on = "orgnr", split := i.split]; P[orgnr %in% sp$test$orgnr, split := "test"]
  test_share <- mean(P$split == "test", na.rm = TRUE); info <- list()
  if ("groupwise" %in% fixes) { progress("group-wise re-split"); P <- .setup_groupwise(P, test_share, devf, seed) }
  if ("temporal" %in% fixes) { progress("temporal split"); P <- .setup_temporal(P, test_share, devf, seed, params$cutoff)
    info$cutoff <- attr(P, "cutoff"); info$records_without_time <- attr(P, "no_time") }
  pooled <- any(c("groupwise", "temporal") %in% fixes) || isTRUE(sp$manifest$layout == "pooled")
  train <- P[split %in% c("train", "dev")]; test <- P[split == "test"]
  if ("inconsistent" %in% fixes) {                         # texts with more than one label in train (incl. dev): not in test
    amb <- train[blank == FALSE, uniqueN(div2), by = key][V1 > 1L, key]
    info$inconsistent_excluded <- sum(test$key %in% amb); test <- test[!key %in% amb]; pooled <- TRUE
  }
  # D-B1 semantics, exactly as for version 1: the normalised primary text of a test record occurs in train (incl. dev)
  test[, seen_in_train := nk %in% train$nk]
  excl <- proj_exclude(cfg); valid <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(test$div2)), excl)
  if ("eval_sample" %in% fixes) {
    es <- list(target = as.integer(params$eval_target %||% cfg$run$subsample_target), min_per_class = as.integer(params$min_per_class %||% 200L))
    sub <- make_eval_subsample_min(cfg, test[div2 %in% valid], es$target, es$min_per_class, seed)
  } else { es <- NULL; sub <- make_eval_subsample(cfg, test[div2 %in% valid], out_dir = NULL) }
  if ("reference_exclude" %in% fixes) {
    ref <- Filter(function(f) identical(f$role, "reference"), intake_files(cfg))
    if (!length(ref)) stop("SETUP: no reference file to exclude records from", call. = FALSE)
    rr <- units_build(cfg, proj_read_records(cfg, proj_path(root, ref[[1]]$path)))
    ids <- rr$members[unit_id %in% rr$units[text_key %in% test$key, unit_id], orgnr]
    info$reference_excluded <- length(ids)
  }
  # ---- write the version (never overwriting) ----
  vdir <- file.path(.setup_splits_base(cfg, root), "versions")
  k <- length(list.dirs(vdir, recursive = FALSE)) + 2L
  name <- name %||% sprintf("v%d_%s", k, paste(fixes, collapse = "-"))
  out <- file.path(vdir, name); if (dir.exists(out)) stop("SETUP: version already exists (never overwritten): ", out, call. = FALSE)
  dir.create(out, recursive = TRUE); progress("writing the version")
  ord <- function(d) d[order(match(file, c("train", "test")), match(orgnr, P$orgnr))]
  tr_ids <- ord(train[split == "train"])[, .(orgnr)]; dv_ids <- ord(train[split == "dev"])[, .(orgnr)]
  te_ids <- ord(test)[, .(orgnr, div2, seen_in_train)]
  arrow::write_parquet(tr_ids, file.path(out, "train_ids.parquet")); arrow::write_parquet(dv_ids, file.path(out, "dev_ids.parquet"))
  arrow::write_parquet(te_ids, file.path(out, "test_ids.parquet")); arrow::write_parquet(sub$subsample, file.path(out, "eval_subsample.parquet"))
  if (!is.null(info$reference_excluded)) arrow::write_parquet(data.table(orgnr = ids), file.path(out, "reference_exclude_ids.parquet"))
  per_div <- function(d) as.list(d[, .N, by = div2][txt_order(div2), setNames(N, div2)])
  man <- list(created = as.character(Sys.time()), version = name, base = base_version %||% "v1 (canonical)", layout = if (pooled) "pooled" else "files",
              setup_fixes = as.list(fixes), params = params, info = info, seed = seed, dev_fraction = devf,
              eval_sample = es, counts = list(train = nrow(tr_ids), dev = nrow(dv_ids), test = nrow(te_ids)),
              per_division = list(train = per_div(train[split == "train"]), dev = per_div(train[split == "dev"]), test = per_div(test)),
              content_sha256 = list(train = .content_hash(tr_ids), dev = .content_hash(dv_ids), test = .content_hash(te_ids),
                                    eval_subsample = .content_hash(sub$subsample)),
              test_readonly = TRUE, sealed = as.character(Sys.time()))
  jsonlite::write_json(man, file.path(out, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
  # ---- the diff against the base ----
  base_pc <- .setup_per_class(sp$train, sp$test); new_pc <- .setup_per_class(train, test)
  pc <- merge(base_pc, new_pc, by = "class", all = TRUE, suffixes = c("_base", "_new"))
  for (c in grep("_(base|new)$", names(pc), value = TRUE)) set(pc, which(is.na(pc[[c]])), c, 0L)
  diff <- list(version = name, base = man$base, sets = list(base = .setup_counts(sp$train, sp$test), new = man$counts),
               classes_changed = sum(pc$train_base != pc$train_new | pc$dev_base != pc$dev_new | pc$test_base != pc$test_new),
               eval_sample = list(base = nrow(splits_eval_subsample_base(cfg, sp, valid, base_dir)), new = sub$n), info = info)
  arrow::write_parquet(pc, file.path(out, "diff_per_class.parquet"))
  jsonlite::write_json(diff, file.path(out, "diff.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
  list(dir = out, name = name, manifest = man, diff = diff, per_class = pc)
}
splits_eval_subsample_base <- function(cfg, sp, valid, dir) tryCatch(as.data.table(pq_read(file.path(dir, "eval_subsample.parquet"))), error = function(e) data.table())

# the versions a project has: the canonical set (v1) and every setup version
setup_versions <- function(cfg, root = cfg$.root) {
  base <- .setup_splits_base(cfg, root); vd <- list.dirs(file.path(base, "versions"), recursive = FALSE)
  rows <- lapply(vd, function(d) { m <- tryCatch(jsonlite::read_json(file.path(d, "manifest.json")), error = function(e) NULL)
    if (is.null(m)) return(NULL)
    data.table(version = basename(d), fixes = paste(unlist(m$setup_fixes), collapse = ", "), created = m$created %||% "",
               train = m$counts$train %||% NA, dev = m$counts$dev %||% NA, test = m$counts$test %||% NA) })
  m1 <- tryCatch(jsonlite::read_json(file.path(base, "manifest.json")), error = function(e) NULL)
  rbind(if (!is.null(m1)) data.table(version = "v1", fixes = "", created = m1$created %||% "", train = m1$counts$train, dev = m1$counts$dev, test = m1$counts$test),
        rbindlist(rows), fill = TRUE)
}

# ---- evaluation rules ----------------------------------------------------------------------------------------------
# the half-width of a 95 % interval for an accuracy near 50 % (the worst case) for an evaluation sample of n records
setup_sample_advice <- function(n) 100 * 1.96 * sqrt(0.25 / max(1, n))

# the evaluation rules live in the config: eval.target_level / eval.levels_used / eval.exclude_divisions,
# bootstrap.B, calibrate.method, reference_use, policy.information. Settings that change the splits or the evaluation
# sample (target level, sample size, minimum per class) take effect through a new version (Apply), never on version 1.
setup_set_rules <- function(cfg, rules) {
  if (!is.null(rules$levels_used)) cfg$eval$levels_used <- match.arg(rules$levels_used, c("target_only", "target_and_below", "all"))
  if (!is.null(rules$exclude)) cfg$eval$exclude_divisions <- as.list(rules$exclude)
  if (!is.null(rules$bootstrap_B)) cfg$bootstrap$B <- as.integer(rules$bootstrap_B)
  if (!is.null(rules$calibration)) cfg$calibrate$method <- match.arg(rules$calibration, c("isotonic", "platt"))
  if (!is.null(rules$reference_use)) cfg$reference_use <- rules$reference_use[c("lookup", "example_pool", "extra_train")]
  if (!is.null(rules$policy)) cfg$policy$information <- match.arg(rules$policy, c("research", "production"))
  if (!is.null(rules$eval_target) || !is.null(rules$min_per_class))
    cfg$setup$eval_sample <- list(target = as.integer(rules$eval_target %||% cfg$setup$eval_sample$target %||% cfg$run$subsample_target),
                                  min_per_class = as.integer(rules$min_per_class %||% cfg$setup$eval_sample$min_per_class %||% 200L))
  cfg
}

# ---- lock --------------------------------------------------------------------------------------------------------
# Next on Setup: when the project has no canonical splits yet they are created (the default path, item 18) and sealed;
# the chosen version is recorded with the test set's content hash. Version 1 refuses when the config no longer
# reproduces it (e.g. another target level): choose or create a version first.
setup_lock <- function(cfg, root = cfg$.root, version = cfg$setup$splits_version %||% "v1") {
  base <- .setup_splits_base(cfg, root)
  if (!file.exists(file.path(base, "manifest.json"))) make_project_splits(cfg, root, out_dir = base)
  dir <- if (identical(version, "v1")) base else file.path(base, "versions", version)
  sp <- splits_load(cfg, dir = dir, train_path = proj_path(root, cfg$paths$train), test_path = proj_path(root, cfg$paths$test))
  # the evaluation sample must be reproducible under the current rules (e.g. a changed target level breaks it)
  valid <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), proj_exclude(cfg))
  splits_eval_subsample(cfg, sp, valid, dir)
  cfg$setup$locked <- TRUE; cfg$setup$splits_version <- version; cfg$setup$locked_at <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")
  cfg$setup$test_records <- nrow(sp$test); cfg$setup$test_sha256 <- sp$manifest$content_sha256$test
  cfg
}
setup_unlock <- function(cfg) { cfg$setup$locked <- FALSE; cfg }

# ---- task item 18: the new path reproduces the canonical sealed splits -------------------------------------------
# The default path of screen 1 (intake: the files with their roles + setup without fixes) writes into a scratch folder;
# its content hashes must equal the sealed manifest's (train, dev, test, eval_subsample).
setup_reproduce_canonical <- function(cfg, root = cfg$.root) {
  tmp <- tempfile("splits_repro"); dir.create(tmp)
  stopifnot(identical(vapply(intake_files(cfg), function(f) f$path %||% "", "")[vapply(intake_files(cfg), function(f) f$role, "") %in% c("train", "test")],
                      unname(unlist(cfg$paths[c("train", "test")]))))
  make_project_splits(cfg, root, out_dir = tmp)
  got <- jsonlite::read_json(file.path(tmp, "manifest.json"))$content_sha256
  want <- jsonlite::read_json(file.path(.setup_splits_base(cfg, root), "manifest.json"))$content_sha256
  keys <- c("train", "dev", "test", "eval_subsample")
  data.table(part = keys, sealed = vapply(keys, function(k) want[[k]] %||% NA_character_, ""), reproduced = vapply(keys, function(k) got[[k]] %||% NA_character_, ""))[
    , identical := sealed == reproduced][]
}

# the background job for Apply selected fixes
setup_apply_job <- function(root, cfg_path, fixes, params, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root)
  r <- setup_apply(cfg, root, fixes, params, base_version = if (identical(cfg$setup$splits_version %||% "v1", "v1")) NULL else cfg$setup$splits_version,
                   progress = function(m) job_progress(stage = m))
  cat(sprintf("version %s: train %d, dev %d, test %d\n", r$name, r$manifest$counts$train, r$manifest$counts$dev, r$manifest$counts$test))
  job_test_hold_point("setup_job")
  # the job sets the new version in the config of ITS project (task 17 part F): another project may be open when it ends
  cfg <- load_config(path = cfg_path, root = root); cfg$setup$splits_version <- r$name; project_save(cfg, root)
  r$name
}
