# R/sampling.R -- SAMPLING DESIGNS for label batches (task 12 part A). Everything is drawn on the UNIT table (one label
# covers all records of a unit, v2 rule 2); the inclusion probability pi_u of every drawn unit is returned and stored
# with the batch, and the evaluation weight is w_u = n_records_u / pi_u (Hajek ratio estimator; the same form the
# harness already uses for the evaluation subsample, where weight = pop / samp).
#
#   audit  -- a probability sample of the population the model is applied to (the unlabelled set, or the test split
#             when everything is labelled):
#             * stratified by PREDICTED class (the truth is unknown when drawing) with a minimum per class; allocation
#               proportional to the stratum's record mass, at least `min_per_class`, at most N_h; within a stratum
#               PROPORTIONAL TO SIZE (pi_u = min(1, c_h * n_records_u), Poisson sampling, exact pi; default) -- units
#               range from 1 to well over a thousand records, and equal-probability sampling of such units has a design
#               effect of about 7 on Norway -- or simple random sampling (pi_u = n_h / N_h, `pps = FALSE`);
#             * threshold-weighted (on the auto-coded part, scores >= the routing threshold t): pi proportional to
#               n_records x g(s), g highest just above t and falling linearly to g_min at score 1; Poisson sampling, so
#               every pi is exact and the realised size varies (it is reported, never forced).
#             When the project routes, the audit population is the auto-coded part (audit_population); the routed units
#             below t are coded by hand (purpose `coding`) and never audited.
#   train  -- targeted, no weights (never evaluated): uncertainty (smallest margin top-1 minus top-2, or closest to a
#             threshold), disagreement between two score sources, rare predicted classes, random; combinable by shares,
#             filled in that order without replacement. Scores on training units must be OUT-OF-FOLD (cross-fitted):
#             a model that scores its own training data gives no honest uncertainty. Part C adds llm_disagreement:
#             units whose top-2 predicted classes form a class pair on which the LLM rater and a blind coder disagreed.
#   gold   -- hand-picked units (no pi), or the units of a finished audit batch (pi kept).
#   synthetic-review -- all texts of one synthetic layer version (the class is given).
# Sample-size advice: the expected CI half-width on accuracy, overall (Kish effective size of the planned design) and
# per class. No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- the scoring frame: units of a population with the model's top-2 -------------------------------------------------
# pred: a run's prediction table (doc_id, code, score, rank) on records; members: (orgnr, unit_id). One prediction per
# unit (the engine predicts per distinct text); n = the unit's records in the population (the predicted records).
scores_units <- function(pred, members) {
  p <- as.data.table(pred)[rank <= 2L]; m <- as.data.table(members)[, .(doc_id = as.character(orgnr), unit_id)]
  p[, doc_id := as.character(doc_id)]
  top <- dcast(p, doc_id ~ rank, value.var = c("code", "score"))
  setnames(top, c("code_1", "score_1"), c("pred1", "score1"))
  if (!"code_2" %in% names(top)) top[, `:=`(code_2 = NA_character_, score_2 = NA_real_)]
  setnames(top, c("code_2", "score_2"), c("pred2", "score2"))
  top <- merge(top, m, by = "doc_id")
  u <- top[, .(n = .N, pred1 = pred1[1], score1 = score1[1], pred2 = pred2[1], score2 = score2[1]), by = unit_id]
  u[is.na(score1), score1 := 0][is.na(score2), score2 := 0][]
}

# ---- audit designs -----------------------------------------------------------------------------------------------------
# allocation per stratum: proportional to the stratum's record mass, at least `min_per_class` (at most N_h), largest
# remainder up to n -- shared by the draw and by the planned pi of the size advice
.stratified_alloc <- function(f, n, min_per_class) {
  st <- f[, .(N = .N, mass = sum(n)), by = .(stratum = pred1)][order(stratum, method = "radix")]
  st[, alloc := pmin(N, pmax(as.integer(min_per_class), floor(n * mass / sum(mass))))]
  while (sum(st$alloc) < min(n, sum(st$N))) { room <- st$alloc < st$N; if (!any(room)) break
    gap <- n * st$mass / sum(st$mass) - st$alloc; gap[!room] <- -Inf; k <- which.max(gap); st$alloc[k] <- st$alloc[k] + 1L }
  while (sum(st$alloc) > n) { k <- which.max(ifelse(st$alloc > pmin(st$N, min_per_class), st$alloc, -Inf)); if (!is.finite(st$alloc[k])) break; st$alloc[k] <- st$alloc[k] - 1L }
  st[]
}
# pi = min(1, c * size) with sum(pi) = m (probability proportional to size, capped; all 1 when m >= length)
.pps_pi <- function(size, m) {
  if (m >= length(size)) return(rep(1, length(size))); if (m <= 0) return(rep(0, length(size)))
  cc <- stats::uniroot(function(c) sum(pmin(1, c * size)) - m, c(1e-12, 1e12), tol = 1e-12)$root; pmin(1, cc * size)
}
# the planned pi of a stratified design over the frame (pps: proportional to the unit's records within its stratum)
.stratified_pi <- function(f, n, min_per_class, pps) {
  st <- .stratified_alloc(f, n, min_per_class); pi <- numeric(nrow(f)); h <- match(f$pred1, st$stratum)
  for (k in seq_len(nrow(st))) { i <- which(h == k); pi[i] <- if (pps) .pps_pi(f$n[i], st$alloc[k]) else rep(st$alloc[k] / st$N[k], length(i)) }
  list(pi = pi, strata = st)
}
design_audit_stratified <- function(frame, n, min_per_class = 5L, seed = 1L, pps = TRUE) {
  f <- as.data.table(frame); f[is.na(pred1), pred1 := "(none)"]
  if (n < length(unique(f$pred1)) * min(min_per_class, 1L)) stop("SAMPLING: the size is smaller than one unit per stratum", call. = FALSE)
  sp <- .stratified_pi(f, n, min_per_class, pps); set.seed(seed)
  if (pps) { take <- stats::runif(nrow(f)) < sp$pi                                  # Poisson within strata: every pi exact
    s <- f[take][, `:=`(pi = sp$pi[take], stratum = pred1)] }
  else { s <- f[sp$strata, on = c(pred1 = "stratum")][, .SD[sample(.N, alloc[1])], by = pred1]      # SRS: pi = n_h / N_h exactly
    s[, `:=`(pi = alloc / N, stratum = pred1)] }
  list(units = s[, .(unit_id, n, pi, stratum, pred1, score1)], strata = sp$strata,
       design = list(kind = "stratified", by = "predicted class", within = if (pps) "proportional to records (Poisson)" else "simple random sampling",
                     min_per_class = as.integer(min_per_class), seed = as.integer(seed), planned = as.integer(n), expected = sum(sp$pi), realised = nrow(s)))
}

# the audit population when the project routes: the AUTO-CODED part, units with a top-1 score >= the routing threshold t
# (reviewer, part A: routed records below t are coded by hand -- purpose `coding` -- and are not audited). Without a
# threshold the whole population is auto-coded.
audit_population <- function(frame, threshold = NULL) { f <- as.data.table(frame); if (is.null(threshold) || is.na(threshold)) f else f[score1 >= threshold] }

# pi for the threshold-weighted design on the auto-coded part: proportional to n_records x g(s), g highest just above t
# (1 at t) and falling linearly to g_min at score 1, capped at 1, sum(pi) = n
.threshold_pi <- function(score, n, t, g_min, size = rep(1, length(score))) {
  if (any(score < t)) stop("SAMPLING: the threshold design is drawn on the auto-coded part only (scores >= t)", call. = FALSE)
  g <- pmax(g_min, 1 - (1 - g_min) * (score - t) / max(1 - t, 1e-9)); list(pi = .pps_pi(size * g, n))
}
design_audit_threshold <- function(frame, n, threshold, g_min = 0.05, seed = 1L) {
  f <- audit_population(frame, threshold); t <- as.numeric(threshold)
  pi <- .threshold_pi(f$score1, n, t, g_min, f$n)$pi
  set.seed(seed); take <- stats::runif(nrow(f)) < pi
  s <- f[take][, `:=`(pi = pi[take], stratum = pred1)]
  list(units = s[, .(unit_id, n, pi, stratum, pred1, score1)],
       design = list(kind = "threshold", threshold = t, g_min = g_min, seed = as.integer(seed), planned = as.integer(n),
                     population = "auto-coded part (score >= threshold)", population_units = nrow(f), expected = sum(pi), realised = sum(take)))
}

# ---- coding of routed records (purpose `coding`): no probability sample, never a quality figure -----------------------
# the routed units (score < t): all of them, or the n covering the most records (largest first)
design_coding <- function(frame, threshold, n = NULL, exclude = character()) {
  f <- as.data.table(frame)[score1 < threshold & !unit_id %in% exclude][order(-n, unit_id, method = "radix")]
  if (!is.null(n)) f <- utils::head(f, n)
  list(units = f[, .(unit_id, n, pi = NA_real_, stratum = NA_character_, pred1, score1)],
       design = list(kind = "routed", threshold = as.numeric(threshold), order = "records, largest first", planned = if (is.null(n)) nrow(f) else as.integer(n), realised = nrow(f)))
}

# ---- train designs (no weights) ------------------------------------------------------------------------------------------
# components: list(list(kind = "uncertainty" | "disagreement" | "rare" | "random", share = ...), ...); frame2 (optional) =
# a second score source for disagreement; exclude = unit ids already labelled or assigned
design_train <- function(frame, n, components, frame2 = NULL, threshold = NULL, exclude = character(), rare_classes = 10L, seed = 1L, pairs = NULL) {
  f <- as.data.table(frame)[!unit_id %in% exclude]; set.seed(seed)
  if (!is.null(pairs)) { tg <- attr(pairs, "target") %||% identity; f[, `:=`(pred1_t = tg(pred1), pred2_t = tg(pred2))] }
  sh <- vapply(components, function(x) as.numeric(x$share %||% 1), 0); sh <- sh / sum(sh)
  quota <- floor(n * sh); quota[1] <- quota[1] + (n - sum(quota)); taken <- character(); parts <- list()
  for (i in seq_along(components)) { k <- components[[i]]$kind; q <- quota[i]; cand <- f[!unit_id %in% taken]
    pick <- switch(k,
      uncertainty = { u <- if (!is.null(threshold)) cand[order(abs(score1 - threshold), unit_id, method = "radix")] else cand[order(score1 - score2, unit_id, method = "radix")]; utils::head(u$unit_id, q) },
      disagreement = { if (is.null(frame2)) stop("SAMPLING: disagreement needs a second score source", call. = FALSE)
                       d <- merge(cand[, .(unit_id, a = pred1)], as.data.table(frame2)[, .(unit_id, b = pred1)], by = "unit_id")[a != b]
                       if (nrow(d) > q) d <- d[sample(.N, q)]; d$unit_id },
      rare = { cl <- cand[, .N, by = pred1][order(N, pred1, method = "radix")]; rc <- utils::head(cl$pred1, rare_classes)
               r <- cand[pred1 %in% rc]; r <- r[sample(.N)][order(match(pred1, rc))]; r[, i := seq_len(.N), by = pred1]; utils::head(r[order(i, match(pred1, rc))]$unit_id, q) },
      random = { if (nrow(cand) > q) cand[sample(.N, q)]$unit_id else cand$unit_id },
      llm_disagreement = { if (is.null(pairs) || !nrow(pairs)) stop("SAMPLING: no LLM-coder disagreements yet (run the LLM rater on an overlap batch)", call. = FALSE)
                           key <- function(a, b) ifelse(a < b, paste(a, b, sep = "|"), paste(b, a, sep = "|"))
                           pk <- unique(key(pairs$human, pairs$llm)); c2 <- cand[!is.na(pred2) & key(pred1_t, pred2_t) %in% pk]
                           utils::head(c2[order(score1 - score2, unit_id, method = "radix")]$unit_id, q) },
      stop("SAMPLING: unknown train design '", k, "'", call. = FALSE))
    taken <- c(taken, pick); parts[[i]] <- data.table(unit_id = pick, reason = rep(k, length(pick))) }
  sel <- merge(rbindlist(parts), f[, .(unit_id, n, pred1, score1)], by = "unit_id", sort = FALSE)
  list(units = sel[, .(unit_id, n, pi = NA_real_, stratum = NA_character_, pred1, score1, reason)],
       design = list(kind = "targeted", components = components, threshold = threshold, seed = as.integer(seed), planned = as.integer(n),
                     realised = nrow(sel), by_reason = as.list(table(sel$reason))))
}

# ---- sample-size advice --------------------------------------------------------------------------------------------------
# expected CI half-width (95 %) on accuracy for a planned design: pi over the population frame (Kish effective size of
# the expected sample: n_eff = (sum pi w)^2 / sum pi w^2, w = n / pi) and per class from the expected units per class
size_advice <- function(pi, n_records, classes = NULL, p = 0.5, z = 1.96, min_expected = 10) {
  ok <- pi > 0; w <- n_records[ok] / pi[ok]; e <- pi[ok]
  n_exp <- sum(e); n_eff <- sum(e * w)^2 / sum(e * w^2)
  hw <- function(m) if (m > 0) z * sqrt(p * (1 - p) / m) else NA_real_
  out <- list(expected_units = n_exp, effective_n = n_eff, design_effect = n_exp / n_eff, half_width = hw(n_eff), p = p)
  if (!is.null(classes)) { pc <- data.table(cls = classes[ok], e = e, w = w)[, .(expected = sum(e), n_eff = sum(e * w)^2 / sum(e * w^2)), by = cls]
    pc[, half_width := ifelse(expected >= min_expected, vapply(n_eff, hw, 0), NA_real_)]; out$per_class <- pc[order(-half_width, cls, method = "radix", na.last = TRUE)]
    out$worst_class_half_width <- if (any(!is.na(pc$half_width))) max(pc$half_width, na.rm = TRUE) else NA_real_
    out$classes_below_min <- sum(pc$expected < min_expected); out$min_expected <- min_expected }
  out
}
# the planned pi over the whole frame for the two audit designs (what the advice needs before drawing) -- the same
# functions the draw uses
planned_pi <- function(frame, n, design = c("stratified", "threshold"), min_per_class = 5L, threshold = NULL, g_min = 0.05, pps = TRUE) {
  design <- match.arg(design); f <- as.data.table(frame); f[is.na(pred1), pred1 := "(none)"]
  if (design == "threshold") return(.threshold_pi(f$score1, n, threshold, g_min, f$n)$pi)       # f = the auto-coded part
  .stratified_pi(f, n, min_per_class, pps)$pi
}
