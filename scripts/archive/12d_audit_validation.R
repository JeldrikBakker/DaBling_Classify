#!/usr/bin/env Rscript
# scripts/archive/12d_audit_validation.R -- ACCEPTANCE TEST of the audit estimator (task 12 part D). An audit of n units is drawn
# from the TEST split (the population when everything is labelled) for a run, "coded" with the register labels of the
# test split, and the weighted estimate (the same estimator evaluate_on_audit uses) is compared with the exact accuracy
# of that population. Reading the test labels is a look at the locked test set: logged in runs/lockbox_access.jsonl
# with scope "audit-validation" and the reason, COUNTED (reviewer, task 12). Nothing is written to labels/: the
# register is not a coder, so no batch or label is created.
#   Rscript scripts/archive/12d_audit_validation.R --config config/norway_nace.yml --run runs/<M3 run> --reason "<why>"
#     [--size 1200] [--min-per-class 5] [--seed 1] [--draws 200] [--threshold 0.8] [--boot-B 500]
#   --root <dir>: the project's data root (default: the working directory; the code root is the script's parent)
#   --sample <units>: the population restricted to a random subset of units (development speed; scope "audit-validation_sample")
# Output: runs/audit_validation/<timestamp>/result.json (the single audit, the repeated-draw coverage of the 95 %
# interval, bias and the ratio of the mean estimated SE to the empirical SD).
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
code <- { f <- sub("^--file=", "", grep("^--file=", commandArgs(FALSE), value = TRUE)); if (length(f)) normalizePath(file.path(dirname(f), "..", "..")) else normalizePath(".") }
root <- normalizePath(opt("--root", "."), mustWork = TRUE)                     # the project's data root (default: here)
source(file.path(code, "R", "load_engine.R")); suppressWarnings(load_engine(code))
cfg <- load_config(path = opt("--config", "config/norway_nace.yml"), root = root)
run_dir <- normalizePath(opt("--run") %||% stop("--run <run dir> is required", call. = FALSE)); reason <- opt("--reason")
if (is.null(reason) || !nzchar(trimws(reason))) stop("LOCKBOX: the audit validation reads the locked test labels: pass --reason \"<why>\" (scope audit-validation, counted)", call. = FALSE)
Bb <- as.integer(opt("--boot-B", 500L)); n <- as.integer(opt("--size", 1200L)); mpc <- as.integer(opt("--min-per-class", 5L)); seed <- as.integer(opt("--seed", 1L)); B <- as.integer(opt("--draws", 200L))
thr <- if (is.null(opt("--threshold"))) NULL else as.numeric(opt("--threshold")); smp <- if (is.null(opt("--sample"))) NULL else as.integer(opt("--sample"))
method <- jsonlite::read_json(file.path(run_dir, "summary.json"))$method; t0 <- Sys.time()

fr <- audit_frame(cfg, root, run_dir, "test")[, pred1 := proj_target(cfg, pred1)][]
if (!is.null(smp)) { set.seed(seed); fr <- fr[sort(sample(.N, min(.N, smp)))] }
# --- the look at the locked test set (logged BEFORE the labels are read) ---
log_test_access(list(id = basename(run_dir), root = root), method, if (is.null(smp)) "audit-validation" else "audit-validation_sample", reason = reason)
rec <- proj_read_records(cfg, proj_path(root, cfg$paths$test))
mf <- file.path(units_project_dir(cfg, root), "members_test.parquet")
mem <- if (file.exists(mf)) as.data.table(arrow::read_parquet(mf)) else as.data.table(units_build(cfg, rec, label_col = NULL)$members)
lab <- merge(as.data.table(rec)[, .(orgnr = as.character(orgnr), true = proj_target(cfg, get(proj_label_col(cfg))))], mem[, .(orgnr = as.character(orgnr), unit_id)], by = "orgnr")
valid <- run_valid_classes(cfg, root, run_dir)
truth <- lab[unit_id %in% fr$unit_id, .(records = .N), by = .(unit_id, true)]            # a unit's records may carry different labels
pop <- merge(truth, fr[, .(unit_id, pred1, score1)], by = "unit_id")
exact <- function(t) { p <- pop[true %in% valid]; if (!is.null(t)) p <- p[score1 >= t]; sum(p$records * (!is.na(p$pred1) & p$pred1 == p$true)) / sum(p$records) }   # no prediction = an error

# task 13 part 0: every draw gets BOTH intervals -- the analytic one (linearised Hajek) and the Rao-Wu bootstrap within the
# design strata (B replicates, its own seed per draw) -- so the two are compared on the same draws (paired)
one <- function(s, t) { f <- audit_population(fr, t); d <- design_audit_stratified(f, n, mpc, s, pps = TRUE)$units
  rows <- merge(d[, .(unit_id, pi, stratum)], pop, by = "unit_id"); audit_estimate(rows, valid, NULL, interval = "both", B = Bb, boot_seed = 1000000L + s) }
cover <- function(lo, hi, ref) mean(lo <= ref & ref <= hi, na.rm = TRUE)
res <- list()
for (t in list(NULL, thr)) { if (is.null(t) && length(res)) next
  key <- if (is.null(t)) "all" else sprintf("score>=%s", t); ref <- exact(t); e <- one(seed, t)
  sims <- rbindlist(lapply(seq_len(B), function(b) { x <- one(seed + b, t)
    data.table(est = x$accuracy, lo = x$analytic$lo, hi = x$analytic$hi, se = x$analytic$se, blo = x$bootstrap$lo, bhi = x$bootstrap$hi, bse = x$bootstrap$se,
               merged = x$bootstrap$merged, units = x$units) }))
  mc <- function(p) sqrt(p * (1 - p) / B)                                                     # Monte Carlo SE of a coverage
  ca <- cover(sims$lo, sims$hi, ref); cb <- cover(sims$blo, sims$bhi, ref)
  res[[key]] <- list(population = key, reference_exact = ref, population_units = nrow(audit_population(fr, t)), population_records = sum(audit_population(fr, t)$n),
    audit = list(seed = seed, units = e$units, records = e$records, accuracy = e$accuracy, lo = e$lo, hi = e$hi, se = e$se, shared_accuracy = e$shared_accuracy,
                 contains_reference = e$lo <= ref && ref <= e$hi),
    repeated = list(draws = B, coverage_95 = ca, bias = mean(sims$est) - ref, sd_est = stats::sd(sims$est), mean_se = mean(sims$se),
                    se_ratio = mean(sims$se) / stats::sd(sims$est), mean_units = mean(sims$units),
                    analytic = list(coverage_95 = ca, mc_se = mc(ca), mean_se = mean(sims$se), se_ratio = mean(sims$se) / stats::sd(sims$est),
                                    mean_width = mean(sims$hi - sims$lo), miss_low = mean(sims$hi < ref), miss_high = mean(sims$lo > ref)),
                    bootstrap = list(B = Bb, coverage_95 = cb, mc_se = mc(cb), mean_se = mean(sims$bse, na.rm = TRUE), se_ratio = mean(sims$bse, na.rm = TRUE) / stats::sd(sims$est),
                                     mean_width = mean(sims$bhi - sims$blo, na.rm = TRUE), miss_low = mean(sims$bhi < ref, na.rm = TRUE), miss_high = mean(sims$blo > ref, na.rm = TRUE),
                                     failed = sum(is.na(sims$blo)), mean_merged_strata = mean(sims$merged)),
                    both_cover = mean(sims$lo <= ref & ref <= sims$hi & sims$blo <= ref & ref <= sims$bhi, na.rm = TRUE)))
  # the decision rule (reviewer 2026-11-05): analytic coverage below 0.95 - 2 MCSE and a higher bootstrap coverage ->
  # the bootstrap becomes the default; otherwise the analytic interval stays
  res[[key]]$under_covers <- ca < 0.95 - 2 * mc(0.95); res[[key]]$bootstrap_better <- isTRUE(cb > ca)
  cat(sprintf("[%s] reference (exact, %d records) %.4f | audit seed %d: %.4f [%.4f, %.4f] on %d units -> %s | %d draws: coverage %.3f, bias %+.4f, mean SE / SD %.2f\n",
              key, res[[key]]$population_records, ref, seed, e$accuracy, e$lo, e$hi, e$units, if (res[[key]]$audit$contains_reference) "CONTAINS the reference" else "MISSES the reference",
              B, res[[key]]$repeated$coverage_95, res[[key]]$repeated$bias, res[[key]]$repeated$se_ratio))
  r <- res[[key]]$repeated
  cat(sprintf("[%s]   analytic : coverage %.3f (MCSE %.3f), mean width %.4f, SE/SD %.2f, misses low/high %.3f/%.3f\n", key, r$analytic$coverage_95, r$analytic$mc_se, r$analytic$mean_width, r$analytic$se_ratio, r$analytic$miss_low, r$analytic$miss_high))
  cat(sprintf("[%s]   bootstrap: coverage %.3f (MCSE %.3f), mean width %.4f, SE/SD %.2f, misses low/high %.3f/%.3f (B = %d, failed %d, merged strata per draw %.1f)\n", key, r$bootstrap$coverage_95, r$bootstrap$mc_se, r$bootstrap$mean_width, r$bootstrap$se_ratio, r$bootstrap$miss_low, r$bootstrap$miss_high, Bb, r$bootstrap$failed, r$bootstrap$mean_merged_strata)) }
dec <- vapply(res, function(x) isTRUE(x$under_covers) && isTRUE(x$bootstrap_better), TRUE)
decision <- list(rule = "bootstrap the default if the analytic coverage < 0.95 - 2 MCSE(0.95) and the bootstrap's is higher, on either population",
                 threshold = 0.95 - 2 * sqrt(0.95 * 0.05 / B), per_population = as.list(dec), default = if (any(dec)) "bootstrap" else "analytic")
cat(sprintf("DECISION: %s (threshold %.4f; %s)\n", decision$default, decision$threshold, paste(sprintf("%s: %s", names(dec), ifelse(dec, "bootstrap", "analytic")), collapse = ", ")))
hs <- jsonlite::read_json(file.path(run_dir, "eval_bootstrap.json"))$accuracy
cat(sprintf("harness (eval subsample) accuracy of the run: %.4f [%.4f, %.4f]\n", hs$estimate, hs$ci_lo, hs$ci_hi))
out <- file.path(root, "runs", "audit_validation", format(Sys.time(), "%Y%m%d_%H%M%S")); dir.create(out, recursive = TRUE)
jsonlite::write_json(list(run = basename(run_dir), method = method, size = n, min_per_class = mpc, design = "stratified by predicted class, PPS within strata (Poisson)",
                          estimator = "Hajek ratio, weight = records / pi; linearised Poisson variance; metrics via compute_metrics", valid_classes = length(valid),
                          bootstrap = sprintf("Rao-Wu rescaled bootstrap within the design strata, m_h = n_h - 1, B = %d, percentile interval; certainty units fixed; strata with one unit merged with the adjacent one", Bb),
                          decision = decision,
                          sample = smp, results = res, harness = hs, reason = reason, seconds = round(as.numeric(difftime(Sys.time(), t0, units = "secs")), 1)),
                     file.path(out, "result.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA)
cat("written:", out, "\n")
