# R/contract.R -- the uniform output contract every method must satisfy.
# A prediction table has columns doc_id, code, score, rank:
#  - rank is 1..k per document (contiguous, starting at 1),
#  - score is non-increasing within a document,
#  - code is a valid division (from the class universe) or NA for "no prediction".
# validate_contract() stops with a clear message on any violation; every predict()
# result is passed through it.

suppressMessages(library(data.table))

validate_contract <- function(pred, valid_codes = NULL) {
  req <- c("doc_id", "code", "score", "rank")
  if (!is.data.table(pred)) stop("contract: prediction must be a data.table")
  miss <- setdiff(req, names(pred))
  if (length(miss)) stop("contract: missing columns: ", paste(miss, collapse = ", "))
  if (nrow(pred) == 0L) stop("contract: prediction is empty")
  if (!is.numeric(pred$score)) stop("contract: 'score' must be numeric")
  if (!is.numeric(pred$rank)) stop("contract: 'rank' must be numeric/integer")
  if (anyNA(pred$doc_id)) stop("contract: 'doc_id' has NA")
  if (anyNA(pred$rank)) stop("contract: 'rank' has NA")

  # per-document checks
  bad <- pred[, {
    r <- rank[order(rank)]
    s <- score[order(rank)]
    ok_rank  <- identical(as.integer(r), seq_len(.N))            # 1..k contiguous
    ok_score <- all(diff(s) <= 1e-9)                             # non-increasing
    .(ok = ok_rank && ok_score)
  }, by = doc_id][ok == FALSE]
  if (nrow(bad)) {
    stop("contract: rank/score violation for ", nrow(bad),
         " document(s), e.g. doc_id=", bad$doc_id[1],
         " (rank must be 1..k contiguous and score non-increasing within a document)")
  }

  if (!is.null(valid_codes)) {
    offending <- pred[!is.na(code) & !(code %in% valid_codes)]
    if (nrow(offending)) {
      stop("contract: ", nrow(offending), " row(s) have a code outside the class universe, e.g. '",
           offending$code[1], "'")
    }
  }
  invisible(TRUE)
}

# ---- D-C2: noise-robust scores and a fixed tie-break -------------------------------------------
# Scores differ in the last bits between BLAS builds / thread counts / OSes (~1e-16 relative). Everything
# downstream (top-k choice, ranks, calibration bins, coverage thresholds) must not see that noise, so
# scores are rounded to SCORE_DIGITS significant digits once, right after predict(), and documents'
# rows are re-ranked with the fixed rule  score desc, then code asc (radix, NA last).
# Row order across documents (first appearance) and column order are kept. Idempotent.
SCORE_DIGITS <- 12L

canonicalise_scores <- function(x, digits = SCORE_DIGITS) signif(x, digits)

canonicalise_predictions <- function(pred, digits = SCORE_DIGITS) {
  d <- data.table::copy(pred)
  cols <- names(pred)
  d[, .di := match(doc_id, unique(doc_id))]
  d[, score := canonicalise_scores(score, digits)]
  d <- d[order(.di, -score, code, method = "radix", na.last = TRUE)]
  d[, rank := seq_len(.N), by = .di]
  d[, .di := NULL]
  data.table::setcolorder(d, cols)
  d[]
}
