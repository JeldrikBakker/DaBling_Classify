# R/calibrate.R -- calibration of top-1 scores (task 02 part B).
# Fit on DEV ONLY: isotonic regression of "top-1 correct" on the top-1 score
# (Platt/logistic fallback for tiny dev). Apply to test. Report reliability, ECE, Brier
# before and after. fit_calibration() refuses any split other than "dev".

suppressMessages(library(data.table))

# scores: numeric top-1 scores on dev; correct: 0/1 top-1 correctness on dev.
fit_calibration <- function(scores, correct, split, method = "isotonic", min_n = 50L) {
  if (!identical(split, "dev")) {
    stop("fit_calibration: calibration may only be fit on dev (got split='", split, "')")
  }
  scores <- as.numeric(scores); correct <- as.numeric(correct)
  use_platt <- method == "platt" || length(correct) < min_n
  if (length(unique(scores)) < 2L) {
    # degenerate (e.g. constant baseline score): calibrated = base rate
    p <- mean(correct)
    return(structure(list(kind = "constant", value = p), class = "calibrator"))
  }
  if (use_platt) {
    fit <- suppressWarnings(glm(correct ~ scores, family = binomial()))
    return(structure(list(kind = "platt", fit = fit), class = "calibrator"))
  }
  ir <- stats::isoreg(scores, correct)
  ox <- ir$x[ir$ord]; oy <- ir$yf                  # monotone step function on sorted x
  structure(list(kind = "isotonic", x = ox, y = oy), class = "calibrator")
}

apply_calibration <- function(cal, scores) {
  scores <- as.numeric(scores)
  if (cal$kind == "constant") return(rep(cal$value, length(scores)))
  if (cal$kind == "platt") {
    return(as.numeric(predict(cal$fit, newdata = data.frame(scores = scores), type = "response")))
  }
  # isotonic: interpolate the fitted step function, clamp to observed range
  pmin(1, pmax(0, stats::approx(cal$x, cal$y, xout = scores, rule = 2, ties = "ordered")$y))
}

# Reliability table (n_bins), ECE and Brier (weighted). prob in [0,1], correct 0/1.
reliability <- function(prob, correct, weight = NULL, n_bins = 10L) {
  w <- if (is.null(weight)) rep(1, length(prob)) else weight
  br <- weighted.mean((prob - correct)^2, w)
  bins <- cut(prob, breaks = seq(0, 1, length.out = n_bins + 1L),
              include.lowest = TRUE)
  dt <- data.table(prob, correct, w, bin = bins)
  tab <- dt[, .(n = .N, w = sum(w),
                mean_pred = weighted.mean(prob, w),
                obs = weighted.mean(correct, w)), by = bin][order(bin)]
  W <- sum(w)
  ece <- sum(tab$w / W * abs(tab$obs - tab$mean_pred))
  list(table = tab, ece = ece, brier = br)
}

# Full before/after report given dev (fit) and test (evaluate) tables.
# each: data.table(score, correct, weight). Returns calibrator + before/after reliability.
calibration_report <- function(dev, test, method = "isotonic", n_bins = 10L) {
  cal <- fit_calibration(dev$score, dev$correct, split = "dev", method = method)
  test_cal <- apply_calibration(cal, test$score)
  list(
    calibrator = cal,
    before = reliability(test$score, test$correct, test$weight, n_bins),
    after  = reliability(test_cal,   test$correct, test$weight, n_bins),
    calibrated_score = test_cal
  )
}
