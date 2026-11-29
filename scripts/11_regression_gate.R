# scripts/11_regression_gate.R -- the standard regression gate (D-C1). Compares fresh full runs of the
# Norwegian regression methods against tests/reference/ (committed run folders, no predictions).
#
# Usage:
#   Rscript scripts/11_regression_gate.R                       # QUICK gate: M0a, M1_stem_maxcode, M2a_full_maxcode (~6 min)
#   Rscript scripts/11_regression_gate.R --gate full           # FULL gate: M0a, M0b, M3 and the whole task-05 ladder (~2 h)
#   Rscript scripts/11_regression_gate.R --gate ladder         # the eight label-free rungs of task 05 (~25 min)
#   Rscript scripts/11_regression_gate.R --methods M0a_majority,M1_stem_maxcode
#   Rscript scripts/11_regression_gate.R --runs M0b_tfidf_logreg=runs/<id>,M3_fasttext=runs/<id>   # compare existing runs (only these)
#   Rscript scripts/11_regression_gate.R --config config/esco_isco.yml --reference <dir> ...       # another project
#
# Two gates (CLAUDE.md): quick after every engine part; full at the end of every task and before promotion/delivery.
# Runs are executed with `02_harness.R --full --regression` (scope "regression": not counted in the lockbox),
# read the sealed canonical splits (hash-verified by the harness) and write nothing but their run folder.
# No LLM calls: M2a reads the cached enrichment. Exit status 1 when any check fails.
#
# D-C1 tolerances:  metrics (accuracy/top-k/F1/bootstrap/per-division/confusion/eval_docs numerics) 1e-8;
#                   predicted codes and rank orderings byte-identical;
#                   calibration / reliability / coverage curves 1e-3.
# Predictions: tests/reference holds none, so (a) the top-1 code of every evaluation document is taken from
# eval_docs.parquet (non-numeric columns must be identical), and (b) when the ORIGINAL run's
# predictions_full.parquet is still on disk (runs/<ref id>/), codes+ranks are compared on the full test set
# and scores within 1e-8 (the new scores are rounded to 12 digits, D-C2).
# Exceptions are explicit and documented (DECISIONS.md), never silent.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
root <- getwd(); while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- which(args == paste0("--", n)); if (length(i)) args[i + 1] else d }
# the label-free ladder of task 05 (all rungs referenced since task 11: the six others were added from a pre-change
# baseline on commit a08271d, DECISIONS task 11 part A)
LADDER_RUNGS <- c("M1_nb", "M1_en", "M1_nb_maxcode", "M1_stem_maxcode", "M1_notes_maxcode", "M1_notes_incl_maxcode", "M2a_kw_maxcode", "M2a_full_maxcode")
GATES <- list(quick = c("M0a_majority", "M1_stem_maxcode", "M2a_full_maxcode"),
              full  = c("M0a_majority", "M0b_tfidf_logreg", "M3_fasttext", LADDER_RUNGS),
              ladder = LADDER_RUNGS)
gate <- flag("gate", "quick"); if (!gate %in% names(GATES)) stop("--gate must be quick, full or ladder")
methods <- if (!is.null(flag("methods"))) strsplit(flag("methods"), ",")[[1]] else GATES[[gate]]
reference <- flag("reference", "tests/reference")
config <- flag("config", "config/norway_nace.yml")   # the Norwegian gate by default (task 16: it relied on an untracked config/config.yml)
text_variant <- flag("text-variant")                  # NULL: the project's text.default_variant
# task 13 part D1 (acceptance): --runner design runs every method as the DESIGN ROW of the deliverable preset that resolves
# to it (scripts/13c_design_run.R --row ... --full --regression) -- the committed figures must come out of the design path
runner <- flag("runner", "harness"); if (!runner %in% c("harness", "design")) stop("--runner must be harness or design")
design_row_of <- NULL
if (identical(runner, "design")) { suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
  pr <- design_parse(design_preset("deliverable"))$rows; design_row_of <- stats::setNames(vapply(pr, `[[`, "", "text"), vapply(pr, design_resolve_row, "")) }
given <- list(); if (!is.null(flag("runs"))) for (kv in strsplit(flag("runs"), ",")[[1]]) { p <- strsplit(kv, "=")[[1]]; given[[p[1]]] <- p[2] }
# task 16 part C: --runs without --methods compares the named runs ONLY (it used to run the rest of the gate's methods too)
if (length(given) && is.null(flag("methods")) && is.null(flag("gate"))) methods <- names(given)
TOL_METRICS <- 1e-8; TOL_CURVES <- 1e-3

# Platform-sensitive methods (reviewer decision, DECISIONS.md 2026-10-16 part E):
#   M0b_tfidf_logreg LiblineaR's iterative solver stops on a tolerance, so last-bit differences between platforms
#                    (Windows reference vs Linux) give a slightly different optimum;
#   M3_fasttext      multithreaded Hogwild SGD is not reproducible even on one machine, so the GATE trains with
#                    thread = 1 and a fixed seed (deterministic; verified by two identical runs). Benchmark runs may
#                    stay multithreaded; their run-to-run variation is reported, not gated.
# For both: AGGREGATE metrics within LOOSE_TOL_METRICS (eval_metrics.json without the per_division keys,
# eval_bootstrap.json, strata.json) and at most LOOSE_TOP1 of the top-1 codes differ. Per-class values, confusion
# counts and the calibration/coverage curves are reported as information only (they move with a handful of
# documents) - their maximum deviations are printed. All other methods stay strict (D-C1).
LOOSE <- c("M0b_tfidf_logreg", "M3_fasttext"); LOOSE_TOL_METRICS <- 1e-3; LOOSE_TOP1 <- 0.01
EXTRA_HARNESS_ARGS <- list(M3_fasttext = c("--m3-thread", "1"))

# D-C1 addition (task 16 part B, reviewer decision 3, 2026-11-29): M0b's gate holds WITHIN one platform; against a reference
# made on another software platform the difference is REPORTED, not gated (so far 96 and 122 of 10,000 top-1 codes,
# aggregate metrics up to 0.0016). The software platform = these keys of environment.json; the CPU model is reported only
# (cloud containers change CPUs between sessions). A reference without environment.json counts as the same platform.
PLATFORM_GATED <- c("M0b_tfidf_logreg")
PLATFORM_KEYS <- c("os", "platform", "r_version", "compiler.cc_version", "compiler.cflags", "compiler.cxxflags", "libc", "blas", "lapack", "lapack_version")
# notes in environment.json that are not part of the record (11d writes "recorded" for a run that predates environment.json)
ENV_NOTE_KEYS <- c("recorded")
# D-C1 (task 16 part C, reviewer decision 1): the CPU stays outside the platform but is recorded and shown; a method that
# FAILS while its CPU model differs from the reference's gets the line "CPU differs from the reference: check this first"
cpu_differs <- character()

# documented exceptions: method -> max number of evaluation-document top-1 codes allowed to differ, with the reason
EXCEPTIONS <- list()

ref_dir <- function(m) { for (d in list.dirs(reference, recursive = FALSE)) {
    s <- tryCatch(fromJSON(file.path(d, "summary.json")), error = function(e) NULL)
    if (!is.null(s) && identical(s$method, m)) return(d) }; NA_character_ }
flat <- function(f) unlist(fromJSON(f, simplifyVector = TRUE))
res <- list(); add <- function(m, check, ok, detail) res[[length(res) + 1L]] <<- data.table(method = m, check = check, ok = ok, detail = detail)

cmp_json <- function(m, new, ref, files, tol, label) for (f in files) {
  a <- file.path(ref, f); b <- file.path(new, f)
  if (!file.exists(a)) next
  if (!file.exists(b)) { add(m, f, FALSE, "missing in new run"); next }
  x <- flat(a); y <- flat(b)
  if (!identical(names(x), names(y))) { add(m, f, FALSE, sprintf("key sets differ (only ref: %s | only new: %s)",
      paste(head(setdiff(names(x), names(y)), 4), collapse = ","), paste(head(setdiff(names(y), names(x)), 4), collapse = ","))); next }
  nx <- suppressWarnings(as.numeric(x)); ny <- suppressWarnings(as.numeric(y)); isn <- !is.na(nx) | x == "NA"
  d <- abs(nx[isn] - ny[isn]); d[is.na(d)] <- 0
  txt_bad <- sum(x[!isn] != y[!isn], na.rm = TRUE)
  worst <- if (length(d)) max(d) else 0
  add(m, f, worst <= tol && txt_bad == 0L, sprintf("%s: %d numeric keys, max |diff| %.3g (tol %.0e), %d text diffs", label, sum(isn), worst, tol, txt_bad))
}
cmp_parquet <- function(m, new, ref, f, tol) {
  a <- file.path(ref, f); b <- file.path(new, f); if (!file.exists(a)) return(invisible())
  x <- as.data.table(read_parquet(a)); y <- as.data.table(read_parquet(b))
  if (nrow(x) != nrow(y) || !identical(names(x), names(y))) { add(m, f, FALSE, sprintf("shape differs: %dx%d vs %dx%d", nrow(x), ncol(x), nrow(y), ncol(y))); return(invisible()) }
  num <- names(x)[vapply(x, is.double, logical(1))]; oth <- setdiff(names(x), num)
  same <- identical(x[, ..oth], y[, ..oth])
  worst <- if (length(num)) max(vapply(num, function(c) max(abs(x[[c]] - y[[c]]), 0, na.rm = TRUE), numeric(1))) else 0
  add(m, f, same && worst <= tol, sprintf("%d rows; non-numeric columns identical=%s; max numeric |diff| %.3g (tol %.0e)", nrow(x), same, worst, tol))
}

for (m in methods) {
  ref <- ref_dir(m); if (is.na(ref)) { add(m, "reference", FALSE, paste("no reference run for", m, "in", reference)); next }
  new <- given[[m]]
  if (is.null(new)) {
    cmd <- if (identical(runner, "design")) {
      if (is.na(design_row_of[m])) { add(m, "design row", FALSE, paste("no row of the deliverable preset resolves to", m)); next }
      c("scripts/13c_design_run.R", "--row", shQuote(design_row_of[[m]]), "--full", "--regression", if (!is.null(config)) c("--config", config), EXTRA_HARNESS_ARGS[[m]])
    } else c("scripts/02_harness.R", "--method", m, if (!is.null(text_variant)) c("--text-variant", text_variant), "--full", "--regression", if (!is.null(config)) c("--config", config), EXTRA_HARNESS_ARGS[[m]])
    t0 <- proc.time()[["elapsed"]]; out <- suppressWarnings(system2(file.path(R.home("bin"), "Rscript"), cmd, stdout = TRUE, stderr = TRUE))
    st <- attr(out, "status") %||% 0L
    line <- grep("^DONE ", out, value = TRUE); new <- sub(".*-> ", "", tail(line, 1))
    add(m, "run", identical(st, 0L) && length(line) == 1L, sprintf("harness %s in %.0fs (%s)", if (length(line)) "finished" else "FAILED", proc.time()[["elapsed"]] - t0, if (length(new)) basename(new) else "-"))
    if (!length(line)) { cat(tail(out, 8), sep = "\n"); next }
  }
  # task 16 part B, decision 4: the platform of the reference against the platform of this run (information line)
  env_ref <- file.path(ref, "environment.json"); env_new <- file.path(new, "environment.json"); cross <- FALSE
  if (!file.exists(env_ref)) env_note <- "the reference has no environment record (made before task 16)" else
  if (!file.exists(env_new)) env_note <- "this run has no environment record" else {
    a <- unlist(fromJSON(env_ref)); b <- unlist(fromJSON(env_new)); k <- setdiff(union(names(a), names(b)), ENV_NOTE_KEYS); dif <- k[!mapply(identical, a[k], b[k])]
    if ("cpu_model" %in% dif) cpu_differs[m] <- sprintf("reference %s, this run %s", a[["cpu_model"]] %||% "?", b[["cpu_model"]] %||% "?")
    cross <- m %in% PLATFORM_GATED && any(dif %in% PLATFORM_KEYS)
    env_note <- if (!length(dif)) "same platform as the reference" else sprintf("differs from the reference in: %s%s", paste(dif, collapse = ", "),
      if (any(dif %in% PLATFORM_KEYS)) " (another software platform)" else " (same software platform)") }
  add(m, "environment (info)", TRUE, env_note)
  i0 <- length(res)
  stoch <- m %in% LOOSE; max_dis <- if (stoch) LOOSE_TOP1 else 0
  if (!stoch) {
    cmp_json(m, new, ref, c("eval_metrics.json", "eval_bootstrap.json", "per_division.json", "block00.json", "strata.json", "confusion_top20.json"), TOL_METRICS, "metrics")
    cmp_json(m, new, ref, c("eval_calibration.json", "reliability.json", "coverage_curve.json"), TOL_CURVES, "curve")
    for (f in c("per_division.parquet", "confusion.parquet", "eval_docs.parquet")) cmp_parquet(m, new, ref, f, TOL_METRICS)
    cmp_parquet(m, new, ref, "coverage_curve.parquet", TOL_CURVES)
  } else {
    keyed <- function(f) { x <- flat(file.path(ref, f)); y <- flat(file.path(new, f)); list(x = x, y = y) }
    num <- function(v) suppressWarnings(as.numeric(v))
    em <- keyed("eval_metrics.json"); same_keys <- identical(names(em$x), names(em$y))
    agg <- !grepl("per_division", names(em$x)) & !is.na(num(em$x)); pcl <- grepl("per_division", names(em$x)) & !is.na(num(em$x))
    d_agg <- if (same_keys) abs(num(em$x)[agg] - num(em$y)[agg]) else Inf
    add(m, "eval_metrics.json aggregate", same_keys && max(d_agg, 0) <= LOOSE_TOL_METRICS,
        sprintf("%d aggregate keys, max |diff| %.3g (tol %.0e); per-class keys (info): %d keys, max |diff| %.3g", sum(agg), max(d_agg, 0), LOOSE_TOL_METRICS, sum(pcl), if (same_keys) max(abs(num(em$x)[pcl] - num(em$y)[pcl])) else NA))
    for (f in c("eval_bootstrap.json", "strata.json")) { k <- keyed(f); d <- abs(num(k$x) - num(k$y)); d[is.na(d)] <- 0
      add(m, f, identical(names(k$x), names(k$y)) && max(d) <= LOOSE_TOL_METRICS, sprintf("%d keys, max |diff| %.3g (tol %.0e)", length(d), max(d), LOOSE_TOL_METRICS)) }
    for (f in c("eval_calibration.json", "reliability.json", "coverage_curve.json", "per_division.json", "confusion_top20.json")) { k <- keyed(f)
      d <- if (identical(names(k$x), names(k$y))) abs(num(k$x) - num(k$y)) else Inf; d[is.na(d)] <- 0
      add(m, paste0(f, " (info)"), TRUE, sprintf("max |diff| %.3g over %d keys (not gated for this method)", max(d), length(d))) }
  }
  # top-1 codes of the evaluation documents (from eval_docs)
  xd <- as.data.table(read_parquet(file.path(ref, "eval_docs.parquet"))); yd <- as.data.table(read_parquet(file.path(new, "eval_docs.parquet")))
  if ("pred1" %in% names(xd) && nrow(xd) == nrow(yd)) {
    nd <- sum((xd$pred1 != yd$pred1) %in% TRUE | xor(is.na(xd$pred1), is.na(yd$pred1)))
    allow <- if (stoch) floor(max_dis * nrow(xd)) else EXCEPTIONS[[m]]$top1_max %||% 0L
    add(m, "top-1 codes (eval docs)", nd <= allow, sprintf("%d of %d differ = %.2f%% (allowed %d%s)", nd, nrow(xd), 100 * nd / nrow(xd), allow, if (!is.null(EXCEPTIONS[[m]])) paste0(": ", EXCEPTIONS[[m]]$why) else if (stoch) ", platform/thread-sensitive method" else ""))
  }
  # full-test predictions against the original run, when still on disk
  rj <- fromJSON(file.path(ref, "summary.json")); orig <- file.path("runs", rj$id, "predictions_full.parquet")
  if (file.exists(orig) && file.exists(file.path(new, "predictions_full.parquet"))) {
    p <- as.data.table(read_parquet(orig)); q <- as.data.table(read_parquet(file.path(new, "predictions_full.parquet")))
    k <- merge(p, q, by = c("doc_id", "rank"), suffixes = c(".o", ".n"))
    t1 <- k[rank == 1L]; d1 <- t1[code.o != code.n | xor(is.na(code.o), is.na(code.n)), .N]
    dc <- k[code.o != code.n | xor(is.na(code.o), is.na(code.n)), .N]
    ok <- if (stoch) d1 <= max_dis * nrow(t1) else
      nrow(p) == nrow(q) && nrow(k) == nrow(p) && d1 <= (EXCEPTIONS[[m]]$top1_max %||% 0L) && (dc == 0L || !is.null(EXCEPTIONS[[m]]))
    add(m, "predictions_full vs original", ok, sprintf("%d/%d rows; top-1 codes differ in %d of %d docs; all ranked codes differ in %d rows; max |score diff| %.3g",
        nrow(p), nrow(q), d1, nrow(t1), dc, max(abs(k$score.o - k$score.n))))
  } else add(m, "predictions_full vs original", TRUE, "original predictions not on disk: only eval-document top-1 checked")
  # D-C1 (task 16 part B, reviewer decision 3): M0b is gated WITHIN one platform; against a reference made on another
  # software platform its checks are computed and printed but not gated (the difference is reported)
  if (cross) for (j in setdiff(seq_along(res), seq_len(i0))) {
    if (!res[[j]]$ok) res[[j]]$detail <- paste0(res[[j]]$detail, "  [outside tolerance]")
    res[[j]]$check <- paste(res[[j]]$check, "(other platform)"); res[[j]]$ok <- TRUE
    res[[j]]$detail <- paste0(res[[j]]$detail, "  -- reference made on another platform: reported, not gated (D-C1)") }
}
r <- rbindlist(res); w <- max(nchar(r$method)) 
for (i in seq_len(nrow(r))) cat(sprintf("%-4s %-*s %-30s %s\n", if (r$ok[i]) "PASS" else "FAIL", w, r$method[i], r$check[i], r$detail[i]))
xp <- sum(grepl("(other platform)", r$check, fixed = TRUE))
for (m in intersect(names(cpu_differs), unique(r$method[!r$ok])))
  cat(sprintf("\n%s: CPU differs from the reference: check this first (%s; D-C1)", m, cpu_differs[[m]]))
cat(sprintf("\nGATE %s: %d checks, %d failed%s\n", if (all(r$ok)) "PASSED" else "FAILED", nrow(r), sum(!r$ok),
            if (xp) sprintf(" (%d checks against a reference from another platform: reported, not gated -- D-C1)", xp) else ""))
quit(status = if (all(r$ok)) 0L else 1L)
