# R/agreement.R -- QUALITY of the labels (task 12 part C): agreement, adjudication, final labels, ambiguity, anchoring.
#
# The outcome a coder gives for a unit is compared at the TARGET level: a coded unit -> its target-level label; an
# "ambiguous" unit -> the target-level label when the coder gave one (their best guess), otherwise "<ambiguous>"; a
# "cannot code" unit -> "<cannot_code>". Only HUMAN labels count as coders here; an LLM rater (coder "llm:<model>",
# R/llm_rater.R) is reported next to them, never inside the coder-coder figures. Gold items mixed into a batch are
# checks of the coder, not new labels of the unit: they enter the gold-item score, never the batch's agreement or final
# labels.
#   * Cohen's kappa for a pair of coders on the units both coded; Krippendorff's alpha (nominal) for any number of coders
#     with missing values (units with a single value are not pairable and do not count);
#   * per coder over time (batch by batch): agreement with the other coder on overlap units, gold-item score, time per
#     label, share "cannot code" / "ambiguous";
#   * adjudication of a disagreement by a third coder or a decision, VERSIONED: every adjudication is a new file
#     labels/<project>/adjudications/<batch>/<unit>_v<k>.json; the latest version is in force, earlier ones are kept;
#   * final labels per batch and unit: adjudicated > agreed (all coders the same) > single (one coder); otherwise
#     "disputed" (no final label until adjudicated);
#   * ambiguity per class: share ambiguous / cannot code in the workbench labels (by the unit's predicted class) and the
#     label-distribution entropy of the unit table (train register labels: units whose records disagree);
#   * anchoring effect: agreement with the gold reference of labels coded blind versus with suggestions visible,
#     reported only when both exist.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

is_llm_rater <- function(coder) startsWith(as.character(coder), "llm:")
.outcome <- function(status, label_target) {
  g <- !is.na(label_target) & label_target != NA_TEXT & nzchar(label_target)
  ifelse(status == "cannot_code", "<cannot_code>", ifelse(status == "ambiguous" & !g, "<ambiguous>", label_target))
}
.is_code <- function(x) !is.na(x) & !startsWith(x, "<") & x != NA_TEXT

# ---- the two coefficients -------------------------------------------------------------------------------------------------
kappa_cohen <- function(a, b) {
  ok <- !is.na(a) & !is.na(b); a <- a[ok]; b <- b[ok]; n <- length(a); if (!n) return(NA_real_)
  lev <- sort(unique(c(a, b))); t <- table(factor(a, lev), factor(b, lev))
  po <- sum(diag(t)) / n; pe <- sum(rowSums(t) * colSums(t)) / n^2
  if (isTRUE(all.equal(pe, 1))) NA_real_ else (po - pe) / (1 - pe)
}
# nominal alpha from (unit, value) pairs; alpha = 1 - (n - 1) * D_o / (n^2 - sum n_c^2), D_o = sum_u (m_u^2 - sum_c n_uc^2) / (m_u - 1)
alpha_krippendorff <- function(unit, value) {
  d <- data.table(unit = as.character(unit), value = as.character(value))[!is.na(value)]
  d[, m := .N, by = unit]; d <- d[m >= 2L]; if (!nrow(d)) return(NA_real_)
  cu <- d[, .(nuc = .N), by = .(unit, value, m)]
  Do <- cu[, .(x = (m[1]^2 - sum(nuc^2)) / (m[1] - 1)), by = unit][, sum(x)]
  nc <- d[, .N, by = value]$N; n <- sum(nc); De <- n^2 - sum(nc^2)
  if (De == 0) NA_real_ else 1 - (n - 1) * Do / De
}

# ---- the human labels of batches, as outcomes ------------------------------------------------------------------------------
coder_outcomes <- function(cfg, root, batch = NULL, gold_items = FALSE) {
  l <- labels_read(cfg, root, batch = batch)
  if (!nrow(l)) return(cbind(l, data.table(outcome = character())))
  l <- l[!is_llm_rater(coder) & status %in% c("coded", "ambiguous", "cannot_code")]
  l <- if (gold_items) l[is_gold_item == TRUE] else l[is_gold_item == FALSE]
  l[, outcome := .outcome(status, label_target)][]
}

batch_agreement <- function(cfg, root, batch_id) {
  o <- coder_outcomes(cfg, root, batch_id); o <- o[, if (uniqueN(coder) >= 2L) .SD, by = unit_id]
  if (!nrow(o)) return(list(batch = batch_id, units = 0L, alpha = NA_real_, all_agree = NA_real_, pairs = data.table()))
  co <- sort(unique(o$coder)); pr <- if (length(co) >= 2L) utils::combn(co, 2L, simplify = FALSE) else list()
  pairs <- rbindlist(lapply(pr, function(p) { w <- dcast(o[coder %in% p], unit_id ~ coder, value.var = "outcome", fun.aggregate = function(x) x[1])
    w <- w[!is.na(get(p[1])) & !is.na(get(p[2]))]; if (!nrow(w)) return(NULL)
    data.table(coder_a = p[1], coder_b = p[2], units = nrow(w), agree = mean(w[[p[1]]] == w[[p[2]]]), kappa = kappa_cohen(w[[p[1]]], w[[p[2]]])) }))
  list(batch = batch_id, units = uniqueN(o$unit_id), alpha = alpha_krippendorff(o$unit_id, o$outcome),
       all_agree = o[, .(a = uniqueN(outcome) == 1L), by = unit_id][, mean(a)], pairs = pairs, mode = o$mode[1])
}

# ---- adjudication (versioned) ----------------------------------------------------------------------------------------------
adjudications_dir <- function(cfg, root) file.path(labels_dir(cfg, root), "adjudications")
.file_safe <- function(x) gsub("[^A-Za-z0-9_.-]", "-", x)
adjudications_read <- function(cfg, root, batch = NULL, all_versions = FALSE) {
  d <- adjudications_dir(cfg, root); if (!is.null(batch)) d <- file.path(d, batch)
  f <- if (dir.exists(d)) list.files(d, pattern = "\\.json$", recursive = TRUE, full.names = TRUE) else character()
  if (!length(f)) return(data.table(batch_id = character(), unit_id = character(), version = integer(), outcome = character(), label = character(),
                                    method = character(), by = character(), at = character(), comment = character()))
  x <- rbindlist(lapply(f, function(z) as.data.table(jsonlite::read_json(z, simplifyVector = TRUE))), fill = TRUE)[order(batch_id, unit_id, version)]
  if (all_versions) x[] else x[, .SD[.N], by = .(batch_id, unit_id)][]
}
# the units of a batch on which the human coders disagree (with the adjudication in force, if any)
disagreements <- function(cfg, root, batch_id) {
  o <- coder_outcomes(cfg, root, batch_id); if (!nrow(o)) return(data.table())
  d <- o[, if (uniqueN(coder) >= 2L && uniqueN(outcome) > 1L) .(labels = paste(sprintf("%s: %s", coder, outcome), collapse = "; "), coders = paste(sort(unique(coder)), collapse = ",")), by = unit_id]
  if (!nrow(d)) return(d)
  a <- adjudications_read(cfg, root, batch_id); d[, adjudicated := a$outcome[match(unit_id, a$unit_id)]][, version := a$version[match(unit_id, a$unit_id)]][]
}
ADJUDICATION_METHODS <- c("third_coder", "decision")
adjudicate <- function(cfg, root, batch_id, unit_id, label, by, method = ADJUDICATION_METHODS, comment = "") {
  method <- match.arg(method); uid <- unit_id; d <- disagreements(cfg, root, batch_id)
  if (!nrow(d) || !uid %in% d$unit_id) stop(sprintf("ADJUDICATION: %s has no disagreement in %s", unit_id, batch_id), call. = FALSE)
  if (identical(method, "third_coder") && by %in% strsplit(d$coders[d$unit_id == uid], ",")[[1]])
    stop("ADJUDICATION: a third coder is not one of the coders who labelled the unit", call. = FALSE)
  out <- if (label %in% c("<cannot_code>", "<ambiguous>")) label else proj_target(cfg, label)
  prev <- adjudications_read(cfg, root, batch_id, all_versions = TRUE); v <- sum(prev$unit_id == uid) + 1L
  rec <- list(batch_id = batch_id, unit_id = uid, version = v, outcome = out, label = label, method = method, by = by,
              at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), comment = comment, coders = d$labels[d$unit_id == uid])
  dd <- file.path(adjudications_dir(cfg, root), batch_id); dir.create(dd, recursive = TRUE, showWarnings = FALSE)
  f <- file.path(dd, sprintf("%s_v%d.json", .file_safe(uid), v)); if (file.exists(f)) stop("ADJUDICATION: ", f, " exists", call. = FALSE)
  jsonlite::write_json(rec, f, auto_unbox = TRUE, pretty = TRUE); invisible(rec)
}

# ---- final labels per batch and unit --------------------------------------------------------------------------------------
final_labels <- function(cfg, root, batch = NULL) {
  o <- coder_outcomes(cfg, root, batch); if (!nrow(o)) return(data.table())
  f <- o[, .(purpose = purpose[1], mode = mode[1], round = round[1], set = set[1], n_records = n_records[1], n_coders = uniqueN(coder),
             outcome1 = outcome[1], agree = uniqueN(outcome) == 1L), by = .(batch_id, unit_id)]
  a <- adjudications_read(cfg, root, batch); f[, adj := a$outcome[match(paste(batch_id, unit_id), paste(a$batch_id, a$unit_id))]]
  f[, basis := fifelse(!is.na(adj), "adjudicated", fifelse(agree, fifelse(n_coders == 1L, "single", "agreed"), "disputed"))]
  f[, final := fifelse(basis == "adjudicated", adj, fifelse(basis == "disputed", NA_character_, outcome1))]
  f[, c("adj", "outcome1", "agree") := NULL][]
}
# the gold reference: final labels (codes) of audit and gold batches
gold_reference <- function(cfg, root) { f <- final_labels(cfg, root); if (!nrow(f)) return(f); f[purpose %in% c("audit", "gold") & .is_code(final)][, .SD[1], by = unit_id] }

# ---- per coder over time -------------------------------------------------------------------------------------------------
coder_quality <- function(cfg, root) {
  l <- labels_read(cfg, root); l <- l[!is_llm_rater(coder) & status %in% c("coded", "ambiguous", "cannot_code")]
  if (!nrow(l)) return(data.table())
  l[, outcome := .outcome(status, label_target)]
  ov <- l[is_gold_item == FALSE, if (uniqueN(coder) >= 2L) .SD, by = .(batch_id, unit_id)]
  ag <- if (nrow(ov)) ov[, { r <- .SD; r[, .(coder, agree = vapply(seq_len(.N), function(i) mean(outcome[i] == outcome[-i]), 0))] }, by = .(batch_id, unit_id)] else data.table(batch_id = character(), unit_id = character(), coder = character(), agree = numeric())
  g <- gold_reference(cfg, root); gi <- l[is_gold_item == TRUE][, ref := g$final[match(unit_id, g$unit_id)]]
  b <- batches_list(cfg, root)
  out <- l[is_gold_item == FALSE, .(labels = .N, sec_per_label = mean(duration_s), cannot_code = mean(status == "cannot_code"), ambiguous = mean(status == "ambiguous")), by = .(coder, batch_id)]
  out <- merge(out, ag[, .(overlap_units = .N, overlap_agree = mean(agree)), by = .(coder, batch_id)], by = c("coder", "batch_id"), all.x = TRUE)
  out <- merge(out, gi[!is.na(ref), .(gold_items = .N, gold_correct = mean(outcome == ref)), by = .(coder, batch_id)], by = c("coder", "batch_id"), all = TRUE)
  out[, created_at := b$created_at[match(batch_id, b$id)]][order(coder, created_at, batch_id)][]
}

# ---- ambiguity per class ------------------------------------------------------------------------------------------------------
ambiguity_by_class <- function(cfg, root) {
  o <- coder_outcomes(cfg, root)
  wb <- if (nrow(o)) { cls <- rbindlist(lapply(unique(o$batch_id), function(i) { u <- tryCatch(batch_read(cfg, root, i)$units, error = function(e) NULL)
      if (is.null(u) || !"pred1" %in% names(u)) NULL else u[, .(batch_id = i, unit_id, pred = proj_target(cfg, pred1))] }))
    if (nrow(cls)) o <- merge(o, cls, by = c("batch_id", "unit_id"), all.x = TRUE) else o[, pred := NA_character_]
    o[, class := fifelse(is.na(pred), fifelse(.is_code(label_target), label_target, NA_character_), pred)]
    o[!is.na(class), .(labels = .N, ambiguous = mean(status == "ambiguous"), cannot_code = mean(status == "cannot_code")), by = class][order(-ambiguous, -cannot_code, class)] } else data.table()
  lf <- file.path(units_project_dir(cfg, root), "labels_train.parquet")
  lt <- if (file.exists(lf)) as.data.table(arrow::read_parquet(lf)) else tryCatch(as.data.table(units_build(cfg, proj_read_records(cfg, proj_path(root, cfg$paths$train)))$labels), error = function(e) NULL)
  reg <- if (!is.null(lt) && nrow(lt)) { lt[, tgt := proj_target(cfg, code)]; t <- lt[, .(n = sum(n)), by = .(unit_id, tgt)]
      e <- t[, .(records = sum(n), major = tgt[which.max(n)], k = .N, H = { p <- n / sum(n); -sum(p * log2(p)) }), by = unit_id]
      e[!major %in% proj_exclude(cfg), .(units = .N, records = sum(records), mixed_units = mean(k > 1L), entropy = sum(H * records) / sum(records)), by = .(class = major)][order(-entropy, class)] } else data.table()
  list(labels = wb, register = reg)
}

# ---- anchoring effect --------------------------------------------------------------------------------------------------------
# labels on units with a gold reference, coded in a batch OTHER than the one the reference comes from, by visibility of
# suggestions: blind batches versus decide-first / suggestions-first (the final label after seeing them)
anchoring_effect <- function(cfg, root) {
  g <- gold_reference(cfg, root); if (!nrow(g)) return(list(table = data.table(), note = "no gold reference yet"))
  o <- coder_outcomes(cfg, root); o <- rbind(o, coder_outcomes(cfg, root, gold_items = TRUE))
  o <- o[unit_id %in% g$unit_id][, ref_batch := g$batch_id[match(unit_id, g$unit_id)]][batch_id != ref_batch]
  if (!nrow(o)) return(list(table = data.table(), note = "no label on a gold unit outside its own batch yet"))
  o[, ref := g$final[match(unit_id, g$unit_id)]][, visibility := fifelse(mode == "blind", "blind", "suggestions visible")]
  t <- o[, .(labels = .N, agree_with_gold = mean(outcome == ref)), by = visibility]
  list(table = t, note = if (uniqueN(t$visibility) < 2L) "reported when both blind and non-blind labels on gold units exist" else "")
}
