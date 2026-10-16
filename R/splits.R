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

  write_ids <- function(ids, name) {
    p <- file.path(out_dir, paste0(name, "_ids.parquet"))
    write_parquet(data.table(orgnr = ids), p); p
  }
  p_train <- write_ids(tr[split == "train", orgnr], "train")
  p_dev   <- write_ids(tr[split == "dev",   orgnr], "dev")
  p_test  <- write_ids(te$orgnr, "test")

  sha <- function(p) digest::digest(file = p, algo = "sha256")
  per_div <- function(dt) as.list(dt[, .N, by = div2][txt_order(div2), setNames(N, div2)])
  manifest <- list(
    created = as.character(Sys.time()), seed = seed, dev_fraction = devf,
    note = "dev is carved from train; the 'train' split is train-minus-dev (train-core). test is read-only.",
    counts = list(train = tr[split == "train", .N], dev = tr[split == "dev", .N], test = nrow(te)),
    per_division = list(train = per_div(tr[split == "train"]),
                        dev   = per_div(tr[split == "dev"]),
                        test  = per_div(te)),
    sha256 = list(train = sha(p_train), dev = sha(p_dev), test = sha(p_test)),
    test_readonly = TRUE
  )
  write_json(manifest, file.path(out_dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE)

  # ---- 2. seen/unseen flag vs FULL train (D-B1) ----
  loc <- proj_text_locale(cfg)
  train_norm <- unique(proj_normalise_text(tr$ptext, loc))
  te[, seen_in_train := proj_normalise_text(ptext, loc) %in% train_norm]
  write_parquet(te[, .(orgnr, div2, seen_in_train)], file.path(out_dir, "test_ids.parquet"))

  list(train = tr, test = te, manifest = manifest, out_dir = out_dir,
       seen_share = mean(te$seen_in_train))
}

# ---- 3. evaluation subsample (D-B5) ----
# All records of divisions with < 200 test records; larger divisions capped
# proportionally so the total is ~target. weight = population_count / sampled_count,
# so sum(weights) == total test population.
make_eval_subsample <- function(cfg, test_dt, out_dir = file.path(cfg$.root, "splits")) {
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
  write_parquet(out, file.path(out_dir, "eval_subsample.parquet"))

  list(subsample = out, n = nrow(out), sum_weights = sum(out$weight),
       smallest = alloc[order(pop)][1], largest = alloc[order(-pop)][1])
}
