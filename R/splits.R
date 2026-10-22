# R/splits.R -- train/dev/test splits, seen/unseen flag (D-B1), eval subsample (D-B5).
# Depends on R/project.R (proj_* accessors) for the id/label columns, the target rule and the
# primary-text column. No side effects at source time. The official train/test files are sacred;
# dev is carved from TRAIN only. The internal columns are orgnr (id), div2 (eval label), ptext
# (primary text, for the seen/unseen flag) -- a project maps its own columns onto these.

suppressMessages({library(arrow); library(data.table); library(digest); library(jsonlite)})

# read the id + eval-label + primary-text columns, mapped to internal orgnr/div2/ptext via config.
.read_split_cols <- function(path, cfg) {
  src <- c(proj_id_col(cfg), proj_label_col(cfg), proj_role_col(cfg, "primary"))
  dt  <- as.data.table(read_parquet(path, col_select = tidyselect::all_of(src)))
  setnames(dt, src, c("orgnr", ".rawlabel", "ptext"))
  dt[, div2 := proj_target(cfg, .rawlabel)]
  dt[, .rawlabel := NULL]
  dt[]
}

# ---- content hashes (D-C5) -------------------------------------------------------------------
# A split is identified by the hash of its DECODED content, never of the parquet bytes: the bytes depend on
# the arrow writer version / compression / metadata, the content does not. Canonical text form: one line per
# row, tab-separated, doubles as %.17g, NA as "NA"; sha256 of that text.
.content_hash <- function(dt) {
  cols <- lapply(dt, function(x) if (is.double(x)) sprintf("%.17g", x) else as.character(x))
  txt <- do.call(paste, c(unname(cols), sep = "\t"))
  digest::digest(paste(c(paste(names(dt), collapse = "\t"), txt), collapse = "\n"), algo = "sha256", serialize = FALSE)
}
.splits_manifest <- function(dir) {
  p <- file.path(dir, "manifest.json")
  if (!file.exists(p)) stop("SPLITS: no manifest.json in ", dir, ". The harness never creates canonical splits; ",
                            "create a versioned set explicitly (regenerate_splits() / --regenerate-splits <version>).", call. = FALSE)
  jsonlite::read_json(p, simplifyVector = FALSE)
}
.splits_manifest_add <- function(dir, key, value) {
  m <- .splits_manifest(dir); m$content_sha256[[key]] <- value
  write_json(m, file.path(dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE)
}
.read_ids <- function(dir, name) as.data.table(read_parquet(file.path(dir, paste0(name, "_ids.parquet"))))

# ---- 1. splits: dev = dev_fraction of train, stratified on 2-digit division ----
make_splits <- function(cfg,
                        train_path = file.path(cfg$.root, cfg$paths$train),
                        test_path  = file.path(cfg$.root, cfg$paths$test),
                        out_dir    = file.path(cfg$.root, "splits")) {
  dir.create(out_dir, showWarnings = FALSE, recursive = TRUE)
  seed <- cfg$run$seed; devf <- cfg$run$dev_fraction
  tr <- .read_split_cols(train_path, cfg)
  te <- .read_split_cols(test_path, cfg)

  # stratified dev sample (>=1 per division that has any rows); rest is train-core
  set.seed(seed)
  dev_idx <- tr[, .(orgnr, .rid = .I)][, {
      n <- max(1L, round(.N * devf)); .SD[sample(.N, min(n, .N))]
    }, by = tr$div2]$.rid
  tr[, split := "train"]; tr[dev_idx, split := "dev"]

  # ---- seen/unseen flag vs FULL train (D-B1) ----
  loc <- proj_text_locale(cfg)
  train_norm <- unique(proj_normalise_text(tr$ptext, loc))
  te[, seen_in_train := proj_normalise_text(ptext, loc) %in% train_norm]

  write_ids <- function(ids, name) write_parquet(data.table(orgnr = ids), file.path(out_dir, paste0(name, "_ids.parquet")))
  write_ids(tr[split == "train", orgnr], "train")
  write_ids(tr[split == "dev",   orgnr], "dev")
  write_parquet(te[, .(orgnr, div2, seen_in_train)], file.path(out_dir, "test_ids.parquet"))

  per_div <- function(dt) as.list(dt[, .N, by = div2][txt_order(div2), setNames(N, div2)])
  manifest <- list(
    created = as.character(Sys.time()), seed = seed, dev_fraction = devf,
    note = "dev is carved from train; the 'train' split is train-minus-dev (train-core). test is read-only.",
    counts = list(train = tr[split == "train", .N], dev = tr[split == "dev", .N], test = nrow(te)),
    per_division = list(train = per_div(tr[split == "train"]),
                        dev   = per_div(tr[split == "dev"]),
                        test  = per_div(te)),
    content_sha256 = list(train = .content_hash(tr[split == "train", .(orgnr)]),
                          dev   = .content_hash(tr[split == "dev",   .(orgnr)]),
                          test  = .content_hash(te[, .(orgnr, div2, seen_in_train)])),
    test_readonly = TRUE
  )
  write_json(manifest, file.path(out_dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE)

  list(train = tr, test = te, manifest = manifest, out_dir = out_dir,
       seen_share = mean(te$seen_in_train))
}

# ---- 3. evaluation subsample (D-B5) ----
# All records of divisions with < 200 test records; larger divisions capped
# proportionally so the total is ~target. weight = population_count / sampled_count,
# so sum(weights) == total test population.
make_eval_subsample <- function(cfg, test_dt, out_dir = file.path(cfg$.root, "splits")) {   # out_dir = NULL: compute only, write nothing
  seed <- cfg$run$seed; target <- cfg$run$subsample_target
  counts <- test_dt[, .(pop = .N), by = div2]
  small <- counts[pop < 200]; large <- counts[pop >= 200]
  remaining <- max(0L, target - sum(small$pop))
  large[, samp := pmin(pop, pmax(1L, as.integer(round(pop / sum(pop) * remaining))))]
  small[, samp := pop]
  alloc <- rbind(small, large)[, .(div2, pop, samp)]

  set.seed(seed)
  sub <- test_dt[alloc, on = "div2"][, {
      n <- samp[1L]; .SD[sample(.N, min(n, .N))]
    }, by = div2]
  sub[, weight := pop / samp]
  out <- sub[, .(orgnr, div2, seen_in_train, weight)]
  if (!is.null(out_dir)) {
    write_parquet(out, file.path(out_dir, "eval_subsample.parquet"))
    if (file.exists(file.path(out_dir, "manifest.json"))) .splits_manifest_add(out_dir, "eval_subsample", .content_hash(out))
  }

  list(subsample = out, n = nrow(out), sum_weights = sum(out$weight),
       smallest = alloc[order(pop)][1], largest = alloc[order(-pop)][1])
}

# ---- 4. read-only access to the canonical splits (D-C5) -----------------------------------------
# The harness READS the canonical splits and refuses on any hash deviation. Labels (div2) come from the raw
# data (the id files hold ids only); the reconstruction must reproduce the sealed train/dev/test hashes.
# Returns the same structure make_splits() returns (train/test data.tables incl. `split`, manifest).
splits_load <- function(cfg, dir = file.path(cfg$.root, "splits"),
                        train_path = file.path(cfg$.root, cfg$paths$train),
                        test_path  = file.path(cfg$.root, cfg$paths$test)) {
  m <- .splits_manifest(dir)
  if (identical(m$layout, "pooled")) return(.splits_load_pooled(cfg, dir, m, train_path, test_path))
  want <- m$content_sha256
  if (is.null(want$train) || is.null(want$dev) || is.null(want$test))
    stop("SPLITS: ", dir, "/manifest.json has no content_sha256 (unsealed). Run splits_seal() once, or create a ",
         "new version with regenerate_splits().", call. = FALSE)
  fail <- function(what, got, exp) stop(sprintf(
    "SPLITS INTEGRITY: %s differs from the sealed manifest in %s\n  expected %s\n  got      %s\nThe harness does not regenerate canonical splits. If the change is intended, create a new version: --regenerate-splits <version>.",
    what, dir, exp, got), call. = FALSE)
  tr <- .read_split_cols(train_path, cfg); te <- .read_split_cols(test_path, cfg)
  dev_ids <- .read_ids(dir, "dev")$orgnr; train_ids <- .read_ids(dir, "train")$orgnr
  tr[, split := fifelse(orgnr %in% dev_ids, "dev", "train")]
  h <- .content_hash(tr[split == "train", .(orgnr)]); if (!identical(h, want$train)) fail("train ids (re-derived from the raw data + dev ids)", h, want$train)
  h <- .content_hash(tr[split == "dev",   .(orgnr)]); if (!identical(h, want$dev))   fail("dev ids", h, want$dev)
  if (!identical(tr[split == "train", orgnr], train_ids)) fail("train_ids.parquet order/content", .content_hash(data.table(orgnr = train_ids)), want$train)
  tid <- .read_ids(dir, "test")
  h <- .content_hash(tid[, .(orgnr, div2, seen_in_train)]); if (!identical(h, want$test)) fail("test_ids.parquet (orgnr, div2, seen_in_train)", h, want$test)
  if (!identical(te$orgnr, tid$orgnr)) fail("test ids vs raw test data (order)", .content_hash(te[, .(orgnr)]), .content_hash(tid[, .(orgnr)]))
  te[, seen_in_train := tid$seen_in_train]
  list(train = tr, test = te, manifest = m, out_dir = dir, seen_share = mean(te$seen_in_train))
}

# a setup version (task 10 part D) whose records were reassigned across the two files: both files are read, every
# record gets its set from the version's id lists, and the id lists must match their sealed content hashes
.splits_load_pooled <- function(cfg, dir, m, train_path, test_path) {
  want <- m$content_sha256
  fail <- function(what, got, exp) stop(sprintf("SPLITS INTEGRITY: %s differs from the sealed manifest in %s\n  expected %s\n  got      %s",
                                                what, dir, exp, got), call. = FALSE)
  all <- rbind(.read_split_cols(train_path, cfg), .read_split_cols(test_path, cfg))
  if (anyDuplicated(all$orgnr)) stop("SPLITS: record ids are not unique across the train and test file (pooled version)", call. = FALSE)
  ids <- lapply(c(train = "train", dev = "dev"), function(n) .read_ids(dir, n)$orgnr); tid <- .read_ids(dir, "test")
  for (n in c("train", "dev")) { h <- .content_hash(data.table(orgnr = ids[[n]])); if (!identical(h, want[[n]])) fail(paste(n, "ids"), h, want[[n]]) }
  h <- .content_hash(tid[, .(orgnr, div2, seen_in_train)]); if (!identical(h, want$test)) fail("test_ids.parquet", h, want$test)
  miss <- setdiff(c(ids$train, ids$dev, tid$orgnr), all$orgnr); if (length(miss)) fail("ids not found in the data", length(miss), 0)
  tr <- all[orgnr %in% c(ids$train, ids$dev)][, split := fifelse(orgnr %in% ids$dev, "dev", "train")]
  te <- all[match(tid$orgnr, orgnr)]
  if (!identical(te$div2, tid$div2)) fail("test labels (target rule) vs test_ids.parquet", "differ", "equal")
  te[, seen_in_train := tid$seen_in_train]
  list(train = tr, test = te, manifest = m, out_dir = dir, seen_share = mean(te$seen_in_train))
}

# the evaluation subsample is recomputed in memory (same RNG use as before) and must equal the sealed file; a setup
# version with its own evaluation-sample rule (minimum per class) records it in the manifest
splits_eval_subsample <- function(cfg, sp, valid_div, dir = sp$out_dir) {
  es <- sp$manifest$eval_sample
  sub <- if (is.null(es)) make_eval_subsample(cfg, sp$test[div2 %in% valid_div], out_dir = NULL)
         else make_eval_subsample_min(cfg, sp$test[div2 %in% valid_div], es$target, es$min_per_class, sp$manifest$seed %||% cfg$run$seed)
  want <- sp$manifest$content_sha256$eval_subsample
  if (is.null(want)) stop("SPLITS: manifest in ", dir, " has no content_sha256$eval_subsample (unsealed).", call. = FALSE)
  got <- .content_hash(sub$subsample)
  if (!identical(got, want)) stop(sprintf(
    "SPLITS INTEGRITY: recomputed eval_subsample differs from the sealed manifest in %s\n  expected %s\n  got      %s",
    dir, want, got), call. = FALSE)
  f <- file.path(dir, "eval_subsample.parquet")
  if (file.exists(f) && !identical(.content_hash(as.data.table(read_parquet(f))), want))
    stop("SPLITS INTEGRITY: ", f, " does not match the sealed content hash.", call. = FALSE)
  sub
}

# one-time sealing of splits written before content hashes existed: records the CURRENT files' content hashes,
# keeps the old byte hashes under sha256_parquet_bytes_legacy. Refuses to re-seal.
splits_seal <- function(dir) {
  m <- .splits_manifest(dir)
  if (!is.null(m$content_sha256)) stop("SPLITS: already sealed: ", dir, call. = FALSE)
  m$content_sha256 <- list(
    train = .content_hash(.read_ids(dir, "train")[, .(orgnr)]),
    dev   = .content_hash(.read_ids(dir, "dev")[, .(orgnr)]),
    test  = .content_hash(.read_ids(dir, "test")[, .(orgnr, div2, seen_in_train)]))
  f <- file.path(dir, "eval_subsample.parquet")
  if (file.exists(f)) m$content_sha256$eval_subsample <- .content_hash(as.data.table(read_parquet(f))[, .(orgnr, div2, seen_in_train, weight)])
  if (!is.null(m$sha256)) { m$sha256_parquet_bytes_legacy <- m$sha256; m$sha256 <- NULL }
  m$sealed <- as.character(Sys.time())
  write_json(m, file.path(dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE)
  invisible(m$content_sha256)
}

# the ONLY way to produce new splits outside the GUI: a new versioned directory, never overwriting.
regenerate_splits <- function(cfg, version, base_dir = file.path(cfg$.root, cfg$paths$splits %||% "splits")) {
  if (!nzchar(version) || grepl("[/\\\\]", version)) stop("regenerate_splits: invalid version name '", version, "'", call. = FALSE)
  out_dir <- file.path(base_dir, "versions", version)
  if (dir.exists(out_dir)) stop("regenerate_splits: version already exists (will not overwrite): ", out_dir, call. = FALSE)
  sp <- make_splits(cfg, out_dir = out_dir)
  excl <- cfg$eval$exclude_divisions %||% character()
  valid <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$test$div2)), excl)
  sub <- make_eval_subsample(cfg, sp$test[div2 %in% valid], out_dir = out_dir)
  list(dir = out_dir, counts = sp$manifest$counts, subsample_n = sub$n)
}
