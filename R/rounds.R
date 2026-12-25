# R/rounds.R -- THE ITERATION LOOP (task 12 part D): audit estimates, rounds, the rules, the stop rule.
#
# Estimator. The sampling unit is the unit (one label covers all its records). With w_u = records / pi_u the point
# metrics are the harness's own weighted metrics (compute_metrics on one row per unit -- or per unit and label when the
# truth of a unit's records differs -- with weight = records / pi and n_sample = records): the Hajek ratio estimator
# of the record-level accuracy. Metrics code is shared, not re-implemented. The 95 % interval comes from the
# linearised variance of the ratio under Poisson sampling (the designs of R/sampling.R draw Poisson within strata):
#   R = sum(y/pi) / sum(x/pi),  V(R) = sum((1 - pi) * ((y - R x) / pi)^2) / sum(x/pi)^2,
# y_u = the unit's correctly coded records, x_u = its records with a valid class. A threshold t' inside the audit
# population is a domain (units with score >= t'): y = x = 0 outside it, the same formulas.
#
# evaluate_on_audit(): a run evaluated on an AUDIT batch with the human final labels (agreed / adjudicated / single;
# disputed units are counted and left out; "cannot code" / "ambiguous" without a code are not a class and are reported
# as a share, like the harness leaves "00" out). It never reads the locked test labels: no lockbox line, tested.
#
# Rounds (labels/<project>/rounds.json, tracked, append-only): per round the run, the audit batch, the quality in the
# auto-coded part at the threshold used (with CI), the coverage there, the threshold chosen on THIS audit (the
# smallest score whose estimate reaches the target), and the check of the previous round's threshold on this fresh
# audit: "confirmed" (the CI lies above the target), "consistent" (the CI contains it) or "rejected" (the CI lies
# below it). Rules enforced (each tested): only audit batches give a quality figure (train / coding / hand-picked
# gold labels never do); every round needs a FRESH, complete audit (never used before, no unit of an earlier round's
# audit); the locked test labels are never read (selection, threshold choice and quality come from audits only).
# The learning curve is quality per round against human labels spent; the stop rule (rounds_status):
#   stop: budget  -- labels spent >= labels.rounds.budget;
#   stop: target  -- the lower CI bound at the threshold used reaches the target and the previous threshold is not rejected;
#   stop: no gain -- the last two rounds' estimates differ by less than the latest half-width and coverage did not grow;
#   continue      -- otherwise.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

ROUNDS_DEFAULTS <- list(target_accuracy = 0.95, budget = NA_integer_, z = 1.96, interval = "analytic", boot_B = 500L)
rounds_opts <- function(cfg) modifyList(ROUNDS_DEFAULTS, cfg$labels$rounds %||% list())

# ---- the estimator ------------------------------------------------------------------------------------------------------
# rows: one per unit (or unit x truth); columns unit_id, pi, records, true, pred1, score1 (+ hit<k> optional);
# valid: the valid classes. Returns point metrics (shared code), the CI on accuracy and the domain at threshold t.
# interval (task 13 part 0): "analytic" = the linearised Poisson variance of the Hajek ratio (lo/hi = R -/+ z se);
# "bootstrap" = the Rao-Wu rescaled bootstrap within strata (audit_bootstrap_ci), percentile interval; both are returned
# under $analytic / $bootstrap when the bootstrap is computed, lo/hi/se are those of the chosen one.
audit_estimate <- function(rows, valid, threshold = NULL, z = 1.96, topk = c(1L, 5L), interval = c("analytic", "bootstrap", "both"),
                           B = ROUNDS_DEFAULTS$boot_B, boot_seed = 1L) {
  interval <- match.arg(interval)
  d <- as.data.table(copy(rows)); if (!is.null(threshold)) d <- d[score1 >= threshold]
  if (!"stratum" %in% names(d)) d[, stratum := pred1]
  d[is.na(stratum), stratum := "(none)"]
  if (!"hit1" %in% names(d)) d[, hit1 := !is.na(pred1) & pred1 == true]
  for (k in topk) if (!paste0("hit", k) %in% names(d)) d[, (paste0("hit", k)) := hit1]
  d[, `:=`(weight = records / pi, n_sample = records, doc_id = paste(unit_id, true), seen_in_train = NA)]
  dv <- d[true %in% valid]
  if (!nrow(dv)) return(list(accuracy = NA_real_, se = NA_real_, lo = NA_real_, hi = NA_real_, units = 0L, records = 0L, metrics = NULL, threshold = threshold))
  m <- compute_metrics(dv, valid, topk)$weighted
  u <- dv[, .(y = sum(records * hit1), x = sum(records), pi = pi[1], stratum = stratum[1]), by = unit_id]
  Xh <- sum(u$x / u$pi); R <- sum(u$y / u$pi) / Xh; V <- sum((1 - u$pi) * ((u$y - R * u$x) / u$pi)^2) / Xh^2; se <- sqrt(V)
  an <- list(se = se, lo = R - z * se, hi = R + z * se)
  bs <- if (interval != "analytic") audit_bootstrap_ci(u, B = B, seed = boot_seed, level = 2 * stats::pnorm(z) - 1) else NULL
  ch <- if (identical(interval, "bootstrap")) bs else an
  list(accuracy = R, se = ch$se, lo = ch$lo, hi = ch$hi, interval = if (identical(interval, "bootstrap")) "bootstrap" else "analytic",
       analytic = an, bootstrap = bs, units = nrow(u), records = sum(u$x), population_records = Xh,
       shared_accuracy = m$accuracy, metrics = m, threshold = threshold)
}

# Rao-Wu rescaled bootstrap within strata (task 13 part 0, reviewer 2026-11-05): per stratum h with n_h drawn units
# that are not certainty units (pi < 1), m_h = n_h - 1 units are drawn with replacement, B times; the replicate weight is
# d_i * n_h / (n_h - 1) * r_i (d_i = 1 / pi_i, r_i = times drawn), certainty units (pi = 1) keep their weight. A stratum with a single
# non-certainty unit cannot be resampled: it is merged with the NEAREST stratum = the adjacent one in the sorted stratum
# order (the next, the previous for the last), repeated until every stratum has >= 2. Percentile interval of the B
# replicate Hajek ratios sum(d* y) / sum(d* x); se = their SD. u: one row per unit with y, x, pi, stratum.
audit_bootstrap_ci <- function(u, B = 500L, seed = 1L, level = 0.95) {
  u <- as.data.table(u); w <- 1 / u$pi; cert <- u$pi >= 1 - 1e-12
  st <- as.character(u$stratum); merged <- 0L
  repeat { tab <- table(st[!cert]); one <- names(tab)[tab == 1L]; if (!length(one) || length(tab) < 2L) break
    lv <- txt_sort(names(tab)); k <- match(one[1], lv); to <- if (k < length(lv)) lv[k + 1L] else lv[k - 1L]
    st[st == one[1]] <- to; merged <- merged + 1L }
  nc <- which(!cert); if (length(nc) < 2L || any(table(st[nc]) < 2L))
    return(list(se = NA_real_, lo = NA_real_, hi = NA_real_, B = as.integer(B), strata = length(unique(st[nc])), merged = merged))
  rw <- matrix(w, nrow(u), B)                                       # certainty units: fixed weight in every replicate
  set.seed(seed)
  for (h in txt_sort(unique(st[nc]))) { i <- nc[st[nc] == h]; n <- length(i); m <- n - 1L
    idx <- matrix(sample.int(n, m * B, replace = TRUE), m) + rep((seq_len(B) - 1L) * n, each = m)
    r <- matrix(tabulate(idx, n * B), n); rw[i, ] <- w[i] * (n / m) * r }
  rep_R <- colSums(rw * u$y) / colSums(rw * u$x)                    # the replicate Hajek ratios
  q <- stats::quantile(rep_R, c((1 - level) / 2, 1 - (1 - level) / 2), names = FALSE, type = 7)
  list(se = stats::sd(rep_R), lo = q[1], hi = q[2], B = as.integer(B), strata = length(unique(st[nc])), merged = merged, replicates = rep_R)
}

# ---- a run on an audit batch (human final labels) ------------------------------------------------------------------------
evaluate_on_audit <- function(cfg, root, run_dir, batch_id, threshold = NULL) {
  b <- batch_read(cfg, root, batch_id)
  if (!identical(b$manifest$purpose, "audit"))
    stop(sprintf("AUDIT: a quality figure comes from an audit batch only (%s is '%s': its labels never enter a quality figure)", batch_id, b$manifest$purpose), call. = FALSE)
  f <- final_labels(cfg, root, batch_id); if (!nrow(f)) stop("AUDIT: ", batch_id, " has no labels yet", call. = FALSE)
  pop <- is_population_run(run_dir)                                                                   # task 15 part A2: a population run (calibrated score)
  fr <- if (pop) audit_frame(cfg, root, run_dir, "unlabelled")[, .(unit_id, pred1 = proj_target(cfg, pred1), score1 = p)] else audit_frame(cfg, root, run_dir, "test")[, .(unit_id, pred1 = proj_target(cfg, pred1), score1)]
  bu <- b$units[, intersect(c("unit_id", "pi", "n", "stratum"), names(b$units)), with = FALSE]; setnames(bu, "n", "records")
  u <- merge(bu, f[, .(unit_id, final, basis)], by = "unit_id", all.x = TRUE)
  u <- merge(u, fr, by = "unit_id", all.x = TRUE)
  valid <- run_valid_classes(cfg, root, run_dir)
  rows <- u[!is.na(final) & .is_code(final), intersect(c("unit_id", "pi", "records", "final", "pred1", "score1", "stratum"), names(u)), with = FALSE]
  setnames(rows, "final", "true")
  o <- rounds_opts(cfg); est <- audit_estimate(rows, valid, threshold, o$z, interval = o$interval, B = o$boot_B)
  est$batch <- batch_id; est$run <- basename(run_dir)
  est$units_drawn <- nrow(u); est$unlabelled <- sum(is.na(u$basis)); est$disputed <- sum(u$basis %in% "disputed")
  nc <- u[!is.na(final) & !.is_code(final)]; est$not_a_class_share <- if (nrow(u[!is.na(final)])) sum(nc$records / nc$pi) / sum(u[!is.na(final)]$records / u[!is.na(final)]$pi) else NA_real_
  est$rows <- rows; est
}
# the valid classes of a run as the harness scored them (eval_metrics.json), else the project's
run_valid_classes <- function(cfg, root, run_dir) {
  f <- file.path(run_dir, "eval_metrics.json")
  v <- if (file.exists(f)) tryCatch(as.character(unlist(jsonlite::read_json(f)$overall$valid_divisions)), error = function(e) NULL) else NULL
  if (length(v)) v else setdiff(proj_valid_classes(cfg, root), proj_exclude(cfg))
}
proj_valid_classes <- function(cfg, root) {
  v <- cfg$eval$valid_divisions; if (!is.null(v)) return(as.character(unlist(v)))
  key <- proj_default_variant_key(cfg); layers_need(cfg, root, paste0("titles.", key))      # the classes of the stored titles, not a guess from the skeleton
  L <- tryCatch(layers_load_project(cfg, root), error = function(e) NULL)
  if (!is.null(L[[paste0("titles.", key)]])) return(txt_sort(unique(L[[paste0("titles.", key)]]$content$div)))
  sk <- skeleton_build(cfg, root)$codes; txt_sort(unique(proj_target(cfg, sk$code)))
}
# the estimate along candidate thresholds (audit scores at or above the floor) and the threshold chosen for a target
audit_threshold_curve <- function(rows, valid, floor = 0, z = 1.96) {
  ts <- sort(unique(c(floor, rows$score1[rows$score1 >= floor])))
  rbindlist(lapply(ts, function(t) { e <- audit_estimate(rows, valid, t, z); data.table(threshold = t, accuracy = e$accuracy, lo = e$lo, hi = e$hi, units = e$units) }))
}
choose_threshold <- function(curve, target) { ok <- curve[!is.na(accuracy) & accuracy >= target]; if (nrow(ok)) min(ok$threshold) else NA_real_ }
coverage_at <- function(frame, t) { f <- as.data.table(frame); if (is.na(t)) return(NA_real_); sum(f$n[f$score1 >= t]) / sum(f$n) }
.check_state <- function(e, target) if (is.null(e) || is.na(e$accuracy)) NA_character_ else if (e$lo >= target) "confirmed" else if (e$hi < target) "rejected" else "consistent"

# ---- rounds -------------------------------------------------------------------------------------------------------------
rounds_path <- function(cfg, root) file.path(labels_dir(cfg, root), "rounds.json")
rounds_read <- function(cfg, root) { p <- rounds_path(cfg, root); if (!file.exists(p)) list() else jsonlite::read_json(p, simplifyVector = FALSE) }
rounds_table <- function(cfg, root) {
  r <- rounds_read(cfg, root); if (!length(r)) return(data.table())
  rbindlist(lapply(r, function(x) data.table(round = x$round, at = x$at, run = x$run$id, method = x$run$method, audit = x$audit$id, threshold_used = x$threshold_used %||% NA_real_,
    accuracy = x$quality$accuracy %||% NA_real_, lo = x$quality$lo %||% NA_real_, hi = x$quality$hi %||% NA_real_, coverage = x$coverage %||% NA_real_,
    threshold_chosen = x$threshold_chosen %||% NA_real_, previous_check = x$previous_check$state %||% NA_character_, labels_spent = x$labels_spent)), fill = TRUE)
}
.human_labels_spent <- function(cfg, root) { l <- labels_read(cfg, root); sum(!startsWith(l$coder, "llm:")) }

round_add <- function(cfg, root, run_dir, audit_id, threshold_used = NULL, by = "user") {
  o <- rounds_opts(cfg); prev <- rounds_read(cfg, root); b <- batch_read(cfg, root, audit_id)
  if (!identical(b$manifest$purpose, "audit")) stop("ROUND: a round is measured on an audit batch (", audit_id, " is '", b$manifest$purpose, "')", call. = FALSE)
  pop <- is_population_run(run_dir)                                                                   # task 15 part A2: thresholds per class from the population run
  if (pop && !identical(b$manifest$source$run, basename(run_dir))) stop("ROUND: the audit was drawn from population run ", b$manifest$source$run %||% "(none)", ", not from ", basename(run_dir), call. = FALSE)
  if (audit_id %in% vapply(prev, function(x) x$audit$id, "")) stop("ROUND: every round draws a FRESH audit (", audit_id, " was used in an earlier round)", call. = FALSE)
  old_units <- unique(unlist(lapply(prev, function(x) batch_read(cfg, root, x$audit$id)$units$unit_id)))
  if (length(intersect(old_units, b$units$unit_id))) stop("ROUND: the audit shares units with an earlier round's audit (not fresh)", call. = FALSE)
  l <- labels_read(cfg, root, batch = audit_id); l <- l[!startsWith(coder, "llm:")]
  open <- b$assignments[is_gold == FALSE][!paste(unit_id, coder) %in% paste(l$unit_id, l$coder)]
  if (nrow(open)) stop(sprintf("ROUND: the audit is not complete (%d assignment(s) open)", nrow(open)), call. = FALSE)
  t_used <- if (pop) NA_real_ else threshold_used %||% { p <- b$manifest$source$population %||% "all"; if (grepl("^score >= ", p)) as.numeric(sub("^score >= ", "", p)) else NA_real_ }
  e <- evaluate_on_audit(cfg, root, run_dir, audit_id, if (is.na(t_used)) NULL else t_used)
  valid <- run_valid_classes(cfg, root, run_dir)
  curve <- audit_threshold_curve(e$rows, valid, if (is.na(t_used)) 0 else t_used, o$z); t_ch <- choose_threshold(curve, o$target_accuracy)
  fr <- if (pop) audit_frame(cfg, root, run_dir, "unlabelled")[, score1 := p] else audit_frame(cfg, root, run_dir, "test")
  pt <- if (length(prev)) prev[[length(prev)]]$threshold_chosen else NULL
  pe <- if (!is.null(pt) && !is.na(as.numeric(pt))) { if (!is.na(t_used) && as.numeric(pt) < t_used) list(state = "not measurable", note = "the previous threshold lies below this audit's population")
        else { x <- audit_estimate(e$rows, valid, as.numeric(pt), o$z); list(state = .check_state(x, o$target_accuracy), threshold = as.numeric(pt), accuracy = x$accuracy, lo = x$lo, hi = x$hi) } } else NULL
  rec <- list(round = length(prev) + 1L, at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), by = by,
              run = list(id = basename(run_dir), method = jsonlite::read_json(file.path(run_dir, "summary.json"))$method %||% NA_character_),
              audit = list(id = audit_id, units = e$units_drawn, labelled = e$units_drawn - e$unlabelled, disputed = e$disputed, population = b$manifest$source$population %||% "all"),
              threshold_used = t_used, target = o$target_accuracy,
              thresholds = if (pop) { pj <- jsonlite::read_json(file.path(run_dir, "population.json")); c(pj$thresholds, list(source = "the population run's routing (calibrated score >= class threshold)", source_kind = pj$source$kind, source_run = pj$source$run)) },
              quality = list(accuracy = e$accuracy, se = e$se, lo = e$lo, hi = e$hi, units = e$units, records = e$records, shared_accuracy = e$shared_accuracy,
                             not_a_class_share = e$not_a_class_share, estimator = "Hajek ratio, weight = records / pi; linearised Poisson variance"),
              coverage = if (pop) sum(fr$n[fr$route == "auto"]) / sum(fr$n) else coverage_at(fr, if (is.na(t_used)) 0 else t_used), threshold_chosen = t_ch, coverage_chosen = coverage_at(fr, t_ch),
              previous_check = pe, labels_spent = .human_labels_spent(cfg, root), test_labels_read = FALSE)
  out <- c(prev, list(rec)); dir.create(dirname(rounds_path(cfg, root)), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(out, rounds_path(cfg, root), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null", na = "null")
  batch_set_status(cfg, root, audit_id, "locked", by)                                  # an audit that gave a figure is locked
  invisible(rec)
}

rounds_status <- function(cfg, root) {
  o <- rounds_opts(cfg); t <- rounds_table(cfg, root); spent <- .human_labels_spent(cfg, root)
  budget <- suppressWarnings(as.integer(o$budget))
  base <- list(rounds = nrow(t), labels_spent = spent, budget = budget, target = o$target_accuracy)
  if (!is.na(budget) && spent >= budget) return(c(base, list(state = "stop: budget")))
  if (!nrow(t)) return(c(base, list(state = "continue")))
  last <- t[.N]
  if (!is.na(last$lo) && last$lo >= o$target_accuracy && !identical(last$previous_check, "rejected")) return(c(base, list(state = "stop: target")))
  if (nrow(t) >= 2L) { p <- t[.N - 1L]
    if (!is.na(last$accuracy) && !is.na(p$accuracy) && abs(last$accuracy - p$accuracy) < (last$hi - last$lo) / 2 && !(last$coverage > p$coverage)) return(c(base, list(state = "stop: no gain"))) }
  c(base, list(state = "continue"))
}
