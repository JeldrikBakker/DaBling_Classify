# R/coverage.R -- routing / selective-prediction coverage (task 02 part B).
# Order documents by calibrated top-1 score (descending) and trace cumulative (weighted)
# accuracy against coverage. Report the coverage reachable at >= target accuracy.

suppressMessages(library(data.table))

# score, correct (0/1), weight. Returns the full curve + coverage at >=95% and >=90%.
coverage_curve <- function(score, correct, weight = NULL) {
  w <- if (is.null(weight)) rep(1, length(score)) else weight
  d <- data.table(score, correct = as.numeric(correct), w)[order(-score)]
  d[, cum_w := cumsum(w)]
  d[, cum_correct := cumsum(w * correct)]
  d[, coverage := cum_w / sum(w)]
  d[, accuracy := cum_correct / cum_w]
  curve <- d[, .(coverage, accuracy, threshold = score)]
  # highest coverage whose cumulative accuracy is still >= target
  cov_at <- function(target) {
    ok <- curve[accuracy >= target]
    if (nrow(ok)) max(ok$coverage) else 0
  }
  list(curve = curve, coverage_at_95 = cov_at(0.95), coverage_at_90 = cov_at(0.90))
}
