# R/units.R -- the unique-text table: the engine's unit of work (task 10 part B; v2 rule 2; D-D1..D-D5).
#
# Two keys (D-D2, reviewer decision):
#   unit      = one unique combination of the RAW mapped text roles (primary, secondary, aux): the exact model
#               input of every text variant built from them. Record weights, record ids, label distributions and
#               predictions attach to it. The name / identifier role is NOT part of the key: it is an identifier
#               (with it, 440,746 Norwegian records give 440,548 units) and it is used only under the production
#               policy; a variant that includes it builds its text per record and still predicts per distinct text.
#   text_key  = the D-C3 normalised primary text: counting ("unique texts"), overlap, train_count / seen,
#               the frequency view, the ambiguity measure and labelling group on it.
# Per file (train file = train + dev material; test file) a build gives
#   units    (unit_id, the raw role columns, text_key, blank, n)        one row per unit
#   members  (orgnr, unit_id)                                            record -> unit, in file order
#   labels   (unit_id, code, n)                                          raw-code distribution per unit
# Blank primary texts (D-D1) are units like any other but flagged `blank`; they are not counted as unique texts.
# The harness builds these in memory (D-C5: it writes neither splits/ nor data/processed/); the data step
# (units_write_project, scripts/01b_units.R, the status-card button) writes the versioned artefact
# data/processed/<project>/units/ with a manifest. When an artefact exists for the same file content, the harness
# compares it with its own build: any difference is a fatal HARD CHECK (D-D5).
# Prediction happens per distinct document text (predict_units): every registered method predicts each
# document independently, so predicting the unique texts and expanding to records equals predicting records.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

UNITS_VERSION <- "units-v1 (D-D2: unit = raw text-role tuple; text_key = D-C3 normalised primary)"

# the text-role columns of a project, in a fixed order (primary, secondary, name, aux...); key = TRUE leaves out
# the name / identifier role (the unit key, D-D2)
units_role_cols <- function(cfg, key = FALSE) {
  tr <- cfg$data$text_roles
  r <- list(primary = tr$primary, secondary = tr$secondary, name = if (key) NULL else tr$name)
  aux <- unlist(tr$aux); if (length(aux)) r <- c(r, setNames(as.list(aux), paste0("aux", seq_along(aux))))
  Filter(Negate(is.null), r)
}

# read the id, label and text-role columns of a file; a project without an id column gets generated ids
# "<file name>:<row>" (data.id_generated; stable for a given file). Only these columns are read.
proj_read_records <- function(cfg, path, label = TRUE) {
  roles <- units_role_cols(cfg); idc <- proj_id_col(cfg)
  lab <- if (label && proj_labelled(cfg)) proj_label_col(cfg) else NULL
  cols <- unique(c(idc, lab, unlist(roles, use.names = FALSE)))
  d <- as.data.table(arrow::read_parquet(path, col_select = tidyselect::all_of(cols)))
  if (is.null(idc)) d[, orgnr := paste0(tools::file_path_sans_ext(basename(path)), ":", .I)]
  else setnames(d, idc, "orgnr")
  d
}

.units_null <- "\x01NA\x01"                                   # NA is not the empty string inside a unit key
.units_hash <- function(x) as.character(openssl::sha1(x))

# build the unit table of one file from its records (orgnr + raw role columns [+ raw label column])
units_build <- function(cfg, recs, label_col = if (proj_labelled(cfg)) proj_label_col(cfg) else NULL) {
  roles <- units_role_cols(cfg, key = TRUE); rc <- unlist(roles, use.names = FALSE)
  key_parts <- lapply(rc, function(c) { v <- as.character(recs[[c]]); v[is.na(v)] <- .units_null; v })
  tuple <- do.call(paste, c(key_parts, sep = "\x1f"))
  uniq <- unique(tuple); first <- match(uniq, tuple)
  uid <- .units_hash(uniq)
  m <- match(tuple, uniq)
  units <- recs[first, c(rc), with = FALSE]
  setnames(units, rc, names(roles))
  units[, unit_id := uid]
  p <- units$primary
  units[, blank := is.na(p) | !nzchar(trimws(p))]
  units[, text_key := proj_normalise_text(p, proj_text_locale(cfg))]
  units[, n := tabulate(m, nbins = length(uniq))]
  setcolorder(units, c("unit_id", names(roles), "text_key", "blank", "n"))
  members <- data.table(orgnr = recs$orgnr, unit_id = uid[m])
  labels <- if (!is.null(label_col) && label_col %in% names(recs)) {
    data.table(unit_id = uid[m], code = as.character(recs[[label_col]]))[, .(n = .N), by = .(unit_id, code)]
  } else data.table(unit_id = character(), code = character(), n = integer())
  list(units = units[], members = members, labels = labels)
}

# the document text of every unit for a text variant (the exact model input)
units_doc_text <- function(cfg, units, variant = cfg$text$default_variant) {
  proj_doc_text(cfg, as.list(units[, names(units_role_cols(cfg, key = TRUE)), with = FALSE]), variant)
}

# records -> their document text, through the units (identical to building it per record: same function of
# the same role values). A variant that uses a role outside the unit key (name) is built per record from `recs`.
# Returns (orgnr, text) in file order.
units_record_text <- function(cfg, b, variant = cfg$text$default_variant, recs = NULL) {
  vr <- as.character(unlist(cfg$text$variants[[variant]]))
  if (!all(vr %in% names(units_role_cols(cfg, key = TRUE)))) {
    if (is.null(recs)) stop("variant '", variant, "' uses a role outside the unit key; the records are needed", call. = FALSE)
    rc <- units_role_cols(cfg)
    return(data.table(orgnr = recs$orgnr, text = proj_doc_text(cfg, lapply(rc, function(c) recs[[c]]), variant)))
  }
  dt <- units_doc_text(cfg, b$units, variant)
  data.table(orgnr = b$members$orgnr, text = dt[match(b$members$unit_id, b$units$unit_id)])
}

# for every unit of `target`: the number of records in `train` with the same text_key (the continuous version of
# seen/unseen; seen = train_count > 0). Same matching as the sealed D-B1 flag, including the empty key.
units_train_count <- function(target_units, train_units) {
  tc <- train_units[, .(n = sum(n)), by = text_key]
  out <- tc$n[match(target_units$text_key, tc$text_key)]; out[is.na(out)] <- 0L
  as.integer(out)
}

# the frequency view: unique normalised texts sorted by weight (boilerplate first), with the label distribution
# entropy (bits) at the evaluation level -- the ambiguity measure -- and the most frequent label.
units_frequency <- function(cfg, b, level = c("target", "raw")) {
  level <- match.arg(level)
  u <- b$units[blank == FALSE, .(unit_id, text_key, primary, n)]
  key <- u[, .(weight = sum(n), n_units = .N, example = primary[which.max(n)]), by = text_key]
  if (nrow(b$labels)) {
    lb <- merge(b$labels, u[, .(unit_id, text_key)], by = "unit_id")
    lb[, lab := if (level == "target") proj_target(cfg, code) else code]
    d <- lb[!is.na(lab), .(n = sum(n)), by = .(text_key, lab)]
    ent <- d[, { p <- n / sum(n); .(n_labels = .N, entropy_bits = -sum(p * log2(p)), top_label = lab[which.max(n)], top_share = max(n) / sum(n)) }, by = text_key]
    key <- merge(key, ent, by = "text_key", all.x = TRUE)
  }
  key[order(-weight, text_key, method = "radix")][]
}

# ---- content hashes, manifest, artefact -----------------------------------------------------------------------
units_content_hash <- function(b) {
  u <- b$units[, .(unit_id, n)]; m <- b$members; l <- b$labels[order(unit_id, code, method = "radix")]
  list(units = .content_hash(u), members = .content_hash(m), labels = .content_hash(l))
}
units_project_dir <- function(cfg, root = cfg$.root) {
  key <- cfg$project$name %||% tools::file_path_sans_ext(basename(cfg$.path %||% "project"))
  file.path(root, cfg$paths$processed %||% "data/processed", key, "units")
}
.units_mapping_hash <- function(cfg) digest::digest(list(units_role_cols(cfg, key = TRUE), proj_id_col(cfg), proj_label_col(cfg),
                                                         cfg$language$code, UNITS_VERSION), algo = "sha256")

# build + write the artefact for the train and test file of a project (the data step). Returns the manifest.
units_write_project <- function(cfg, root = cfg$.root, progress = function(msg) invisible()) {
  out_dir <- units_project_dir(cfg, root); dir.create(out_dir, recursive = TRUE, showWarnings = FALSE)
  sets <- list(); built <- list()
  for (role in c("train", "test")) {
    p <- cfg$paths[[role]]; if (is.null(p)) next
    full <- proj_path(root, p); progress(sprintf("units: %s", role))
    b <- units_build(cfg, proj_read_records(cfg, full)); built[[role]] <- b
    for (part in c("units", "members", "labels")) arrow::write_parquet(b[[part]], file.path(out_dir, sprintf("%s_%s.parquet", part, role)))
    sets[[role]] <- list(file = p, file_sha256 = digest::digest(file = full, algo = "sha256"),
      records = nrow(b$members), units = nrow(b$units), blank_records = sum(b$units[blank == TRUE, n]),
      nonblank_records = sum(b$units[blank == FALSE, n]), unique_texts = uniqueN(b$units[blank == FALSE, text_key]),
      content_sha256 = units_content_hash(b))
  }
  ov <- NULL
  if (!is.null(built$train) && !is.null(built$test)) {
    tc <- units_train_count(built$test$units, built$train$units); w <- built$test$units$n
    ov <- list(test_records_seen = sum(w[tc > 0]), test_records = sum(w), share = sum(w[tc > 0]) / sum(w))
  }
  man <- list(version = UNITS_VERSION, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"),
              mapping_sha256 = .units_mapping_hash(cfg), sets = sets, overlap_test_in_train = ov)
  jsonlite::write_json(man, file.path(out_dir, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
  if (!is.null(built$train)) units_class_counts_write(cfg, root, man)
  man
}

# ---- per-class counts of the train units (task 15 part B, precompute) -------------------------------------------------
# The Classes screen shows records and unique texts per class; on Norway that read and joined 700k rows on every first
# opening (> 3 s). The table is written with the units (and backfilled by scripts/09_perf_precompute.R) under a key of
# the units' content hashes and the target rule; a missing or stale file means the same table computed live.
UNITS_CLASS_COUNTS_VERSION <- "class-counts-v1"
.units_class_counts_key <- function(cfg, root, man) {
  tr <- cfg$labels$target_rule %||% list(kind = "as_is"); h <- man$sets$train$content_sha256
  mf <- if (identical(tr$kind, "map")) digest::digest(file = file.path(root, tr$map_file), algo = "sha256") else NA_character_
  digest::digest(list(UNITS_CLASS_COUNTS_VERSION, as.character(h$units), as.character(h$labels), tr, mf), algo = "sha256")
}
units_class_counts_compute <- function(cfg, root) {
  d <- units_project_dir(cfg, root)
  op <- options(arrow.use_altrep = FALSE); on.exit(options(op), add = TRUE)       # every value is used: read eagerly (3-4x faster)
  lb <- setDT(arrow::read_parquet(file.path(d, "labels_train.parquet"), col_select = c("unit_id", "code", "n")))
  u <- setDT(arrow::read_parquet(file.path(d, "units_train.parquet"), col_select = c("unit_id", "text_key", "blank")))
  m <- chmatch(lb$unit_id, u$unit_id); lb <- lb[!is.na(m)]; m <- m[!is.na(m)]      # a match instead of a merge: no copies
  lb[, `:=`(class = proj_target(cfg, code, root), text_key = u$text_key[m], blank = u$blank[m])]
  lb[, .(records = as.integer(sum(n)), unique = as.integer(uniqueN(text_key[!blank]))), by = class][order(class, method = "radix")]
}
units_class_counts_write <- function(cfg, root, man = units_manifest(cfg, root)) {
  d <- units_project_dir(cfg, root); if (is.null(man$sets$train) || !file.exists(file.path(d, "labels_train.parquet"))) return(invisible(NULL))
  x <- units_class_counts_compute(cfg, root)
  jsonlite::write_json(list(key = .units_class_counts_key(cfg, root, man), version = UNITS_CLASS_COUNTS_VERSION, rows = x),
                       file.path(d, "class_counts_train.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
  invisible(x)
}
# NULL when the project has no stored units with labels
units_class_counts <- function(cfg, root, man = units_manifest(cfg, root)) {
  d <- units_project_dir(cfg, root); if (is.null(man) || !file.exists(file.path(d, "labels_train.parquet"))) return(NULL)
  f <- file.path(d, "class_counts_train.json")
  if (file.exists(f)) { j <- tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) NULL)
    if (!is.null(j) && identical(j$key, .units_class_counts_key(cfg, root, man)) && length(j$rows))
      return(data.table(class = as.character(j$rows$class), records = as.integer(j$rows$records), unique = as.integer(j$rows$unique))) }
  units_class_counts_compute(cfg, root)
}
units_manifest <- function(cfg, root = cfg$.root) {
  f <- file.path(units_project_dir(cfg, root), "manifest.json")
  if (!file.exists(f)) NULL else tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) NULL)
}

# D-D5: the artefact (if present, for this file content and mapping) must equal the harness's own build. Fatal.
units_verify <- function(cfg, root, role, b, file_path) {
  man <- units_manifest(cfg, root); s <- man$sets[[role]]
  if (is.null(s)) return(invisible("absent"))
  if (!identical(s$file_sha256, digest::digest(file = file_path, algo = "sha256")) || !identical(man$mapping_sha256, .units_mapping_hash(cfg)))
    return(invisible("stale"))                      # built for another file version or mapping: not this data, not used
  got <- units_content_hash(b)
  for (k in names(got)) if (!identical(got[[k]], s$content_sha256[[k]]))
    stop(sprintf("HARD CHECK failed: the stored unit table (%s, %s) differs from the harness's own build. Rebuild it (scripts/01b_units.R) and find out why before running.", role, k), call. = FALSE)
  invisible("verified")
}

# ---- prediction on units -------------------------------------------------------------------------------------
# docs: (doc_id, text) records. Predict each distinct text once, canonicalise, and expand back to the records in
# their input order (each record gets its text's ranked rows). Equal to canonicalise(method$predict(records))
# because every registered method predicts each document independently (tested for all methods).
predict_units <- function(method, model, docs, top_k = 10L) {
  if (!nrow(docs)) { out <- data.table(doc_id = docs$doc_id, code = character(), score = numeric(), rank = integer()); attr(out, "n_units") <- 0L; return(out) }
  u <- unique(docs$text); ui <- match(docs$text, u)
  ud <- data.table(doc_id = sprintf("u%09d", seq_along(u)), text = u)
  pu <- canonicalise_predictions(method$predict(model, ud, top_k = top_k))
  rows <- split(seq_len(nrow(pu)), factor(pu$doc_id, levels = ud$doc_id))
  idx <- rows[ui]
  out <- pu[unlist(idx, use.names = FALSE)]
  out[, doc_id := rep(docs$doc_id, lengths(idx))]
  attr(out, "n_units") <- length(u)
  out[]
}

# the evaluation table on units: one row per (document text, true label, seen) with weight = sum of the records'
# weights and n_sample = number of evaluation records. Built from the unit predictions and the record truth.
build_eval_table_units <- function(pred_rec, docs, truth, meta, topk = c(1L, 5L, 10L)) {
  ev <- merge(merge(truth, meta, by = "doc_id"), docs[, .(doc_id, text)], by = "doc_id")
  grp <- ev[, .(weight = sum(weight), n_sample = .N, rep_doc = doc_id[1]), by = .(text, true_code, seen_in_train)]
  grp[, eu := sprintf("e%09d", .I)]
  # one prediction per text: take the rows of the group's representative record (identical for all records of the text)
  p <- pred_rec[grp[, .(doc_id = rep_doc, eu)], on = "doc_id", allow.cartesian = TRUE]
  p[, doc_id := eu][, eu := NULL]
  dd <- build_eval_table(p, grp[, .(doc_id = eu, true_code)], grp[, .(doc_id = eu, weight, seen_in_train)], topk)
  dd <- merge(dd, grp[, .(doc_id = eu, n_sample, text)], by = "doc_id")
  dd[]
}

# difference between two metric lists of the same structure: max absolute and max relative difference
# (|a - b| / max(1, |b|)) and the key where the relative difference is largest. NA when the structures differ.
metrics_diff <- function(a, b) {
  fa <- unlist(a); fb <- unlist(b)
  if (!identical(names(fa), names(fb))) return(list(abs = NA_real_, rel = NA_real_, key = "structure differs"))
  na <- suppressWarnings(as.numeric(fa)); nb <- suppressWarnings(as.numeric(fb))
  num <- !is.na(na) & !is.na(nb)
  if (!identical(fa[!num], fb[!num])) return(list(abs = NA_real_, rel = NA_real_, key = "text values differ"))
  if (!any(num)) return(list(abs = 0, rel = 0, key = ""))
  d <- abs(na[num] - nb[num]); r <- d / pmax(1, abs(nb[num]))
  list(abs = max(d), rel = max(r), key = names(fa)[num][which.max(r)])
}
