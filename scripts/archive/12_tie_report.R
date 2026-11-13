# scripts/archive/12_tie_report.R -- D-C2 impact report: what does rounding scores to SCORE_DIGITS significant
# digits (and the code-ascending tie-break) change in a run's predictions_full.parquet?
# Usage: Rscript scripts/archive/12_tie_report.R <run_dir> [<run_dir> ...]     (reads RAW predictions; no writes)
suppressMessages({library(arrow); library(data.table)})
source("R/text_locale.R"); source("R/contract.R")
for (d in commandArgs(trailingOnly = TRUE)) {
  s <- jsonlite::fromJSON(file.path(d, "summary.json"))
  p <- as.data.table(read_parquet(file.path(d, "predictions_full.parquet")))
  setkey(p, doc_id, rank)                                   # raw order, per document
  p[, nxt_s := shift(score, -1L), by = doc_id]; p[, nxt_c := shift(code, -1L), by = doc_id]
  adj <- p[!is.na(nxt_s)]
  raw_tie   <- adj[score == nxt_s]
  new_tie   <- adj[score != nxt_s & canonicalise_scores(score) == canonicalise_scores(nxt_s)]
  # a rounding tie changes the ranking only when the code-ascending tie-break disagrees with the raw order
  flips     <- new_tie[!is.na(code) & !is.na(nxt_c) & code > nxt_c]
  q <- canonicalise_predictions(p[, .(doc_id, code, score, rank)])
  t1_raw <- p[rank == 1L, .(doc_id, c0 = code)]; t1_new <- q[rank == 1L, .(doc_id, c1 = code)]
  m <- merge(t1_raw, t1_new, by = "doc_id")
  cat(sprintf("%-18s docs=%d entries=%d | adjacent pairs=%d | exact ties(raw)=%d | NEW ties from rounding=%d (pairs whose order flips=%d, docs=%d) | top-1 changed=%d | max |score change|=%.3g\n",
              s$method, uniqueN(p$doc_id), nrow(p), nrow(adj), nrow(raw_tie), nrow(new_tie), nrow(flips),
              uniqueN(flips$doc_id), m[c0 != c1 | xor(is.na(c0), is.na(c1)), .N],
              max(abs(p$score - canonicalise_scores(p$score)))))
}
