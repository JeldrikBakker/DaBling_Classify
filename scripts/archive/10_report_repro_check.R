# scripts/archive/10_report_repro_check.R -- P4 reproducibility check. The performance work (P1/P2) must not
# change a single number in the benchmark report: it only moves computation into precomputed files /
# a cache. This script compares every TABLE CELL of two rendered reports and reports any difference.
# Plots (base64 <img>) and the header date are ignored -- only <table> content is compared. Base R
# only (no xml2 dependency); quarto's kable tables are simple, regular HTML.
# Usage:  Rscript scripts/archive/10_report_repro_check.R <before.html> <after.html>
args <- commandArgs(trailingOnly = TRUE)
if (length(args) < 2) stop("usage: 10_report_repro_check.R <before.html> <after.html>")
before <- args[1]; after <- args[2]
stopifnot(file.exists(before), file.exists(after))

unescape <- function(x) {
  x <- gsub("&amp;", "&", x, fixed = TRUE); x <- gsub("&lt;", "<", x, fixed = TRUE)
  x <- gsub("&gt;", ">", x, fixed = TRUE); x <- gsub("&quot;", '"', x, fixed = TRUE)
  x <- gsub("&#39;", "'", x, fixed = TRUE); x <- gsub("&minus;|−", "-", x); x
}
# Extract table cells in document order: a list, one character vector of cell texts per <table>.
table_cells <- function(path) {
  html <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"), collapse = "\n")
  tabs <- regmatches(html, gregexpr("<table[ >].*?</table>", html, ignore.case = TRUE))[[1]]
  lapply(tabs, function(tb) {
    cells <- regmatches(tb, gregexpr("<t[dh][^>]*>.*?</t[dh]>", tb, ignore.case = TRUE))[[1]]
    txt <- gsub("<[^>]+>", "", cells)                 # strip inner tags (e.g. <small>)
    trimws(gsub("\\s+", " ", unescape(txt)))
  })
}
A <- table_cells(before); B <- table_cells(after)

cat(sprintf("tables: before=%d after=%d\n", length(A), length(B)))
diffs <- 0L
if (length(A) != length(B)) { cat("DIFF: table COUNT differs\n"); diffs <- diffs + 1L }
n <- min(length(A), length(B))
for (i in seq_len(n)) {
  a <- A[[i]]; b <- B[[i]]
  if (length(a) != length(b)) {
    cat(sprintf("DIFF table %d: cell count %d vs %d\n", i, length(a), length(b))); diffs <- diffs + 1L; next }
  mism <- which(a != b)
  if (length(mism)) {
    diffs <- diffs + length(mism)
    cat(sprintf("DIFF table %d: %d cell(s) differ\n", i, length(mism)))
    for (k in head(mism, 8)) cat(sprintf("   cell %d: [%s] != [%s]\n", k, a[k], b[k]))
  }
}
cat(sprintf("\nREPRO_RESULT %s  (%d difference%s across %d compared tables)\n",
            if (diffs == 0L) "IDENTICAL" else "DIFFERENCES", diffs, if (diffs == 1L) "" else "s", n))
