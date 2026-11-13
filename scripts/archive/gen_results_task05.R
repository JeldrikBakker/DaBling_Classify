# Writes docs/results_task05.md -- all task-05 numbers in the results_task03.md layout.
# Auto-resolves the newest run per (method, text_variant) from runs/. Run after the M2a runs.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
rd <- function(d, f) fromJSON(file.path(d, f), simplifyVector = TRUE)
fnum <- function(x, d = 4) formatC(x, format = "f", digits = d)
md_table <- function(dt) {
  h <- paste0("| ", paste(names(dt), collapse = " | "), " |")
  sep <- paste0("| ", paste(rep("---", ncol(dt)), collapse = " | "), " |")
  c(h, sep, apply(dt, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |")))
}
# resolve newest run dir for a (method, variant)
alldirs <- list.dirs(file.path(root, "runs"), recursive = FALSE)
alldirs <- alldirs[file.exists(file.path(alldirs, "summary.json"))]
sm <- lapply(alldirs, rd, "summary.json")
key <- vapply(sm, function(s) paste(s$method, s$text_variant %||% "activity_purpose"), character(1))
mt  <- file.info(alldirs)$mtime
resolve <- function(method, variant = "activity_purpose") {
  k <- paste(method, variant); ix <- which(key == k)
  if (!length(ix)) return(NA_character_); alldirs[ix[which.max(mt[ix])]]
}
ld <- function(dir) setDT(read_parquet(file.path(dir, "eval_docs.parquet")))
wacc <- function(d, flt) { s <- d[flt]; if (!nrow(s)) return(NA_real_); sum(s$weight * s$hit1) / sum(s$weight) }

# ladder methods (+ M0b reference) in order
LAD <- data.table(
  method = c("M0b_tfidf_logreg","M1_nb","M1_nb_maxcode","M1_stem_maxcode",
             "M1_notes_maxcode","M1_notes_incl_maxcode","M2a_kw_maxcode","M2a_full_maxcode"),
  label  = c("M0b logreg","M1_nb","M1_nb_maxcode","M1_stem_maxcode",
             "M1_notes_maxcode","M1_notes_incl_maxcode","M2a_kw_maxcode","M2a_full_maxcode"))
LAD[, dir := vapply(method, resolve, character(1))]
LAD <- LAD[!is.na(dir)]

llmc <- if (file.exists("runs/class_enrich_v0.1_metrics.json"))
  fromJSON("runs/class_enrich_v0.1_metrics.json") else NULL

out <- c("# Task 05 results (division-side enrichment ladder)",
  "",
  paste0("Full official test split, division **00 excluded**, **83 valid divisions**, weighted ",
         "to the population (sum 99,874). Codes are the register's 623 four-digit NACE groups ",
         "(D-B12). LLM enrichment is a one-time division-side cost. Generated from run artefacts."),
  "")

## 1. per-run headline + cost
t1 <- data.table()
for (i in seq_len(nrow(LAD))) {
  m <- rd(LAD$dir[i], "eval_metrics.json"); c_ <- rd(LAD$dir[i], "eval_cost.json")
  pf <- setDT(read_parquet(file.path(LAD$dir[i], "predictions_full.parquet")))
  is_m2a <- grepl("^M2a", LAD$method[i])
  t1 <- rbind(t1, data.table(
    Method = LAD$label[i], `w-acc` = fnum(m$overall$weighted$accuracy),
    `macro-F1` = fnum(m$overall$weighted$macro_f1),
    `top-5` = fnum(m$overall$weighted$topk$top5), `top-10` = fnum(m$overall$weighted$topk$top10),
    `pred s/1k` = fnum(c_$seconds_per_1000_docs, 3), `fit s` = fnum(c_$fit_seconds %||% NA_real_, 1),
    `LLM calls/tok/min` = if (is_m2a && !is.null(llmc))
      sprintf("%d / %s / %.1f", llmc$n_codes, format(llmc$tokens_total, big.mark=","), llmc$wall_minutes) else "0"))
}
out <- c(out, "## 1. Per-run headline metrics and cost", "",
  "`pred s/1k` = predict-stage seconds per 1,000 documents; `LLM calls/tok/min` = one-time enrichment.",
  "", md_table(t1), "")

## 2. seen/unseen
t2 <- data.table()
for (i in seq_len(nrow(LAD))) {
  d <- ld(LAD$dir[i])
  t2 <- rbind(t2, data.table(Method = LAD$label[i],
    `acc (all)` = fnum(wacc(d, rep(TRUE, nrow(d)))),
    `acc seen` = fnum(wacc(d, d$seen_in_train == TRUE)),
    `acc unseen` = fnum(wacc(d, d$seen_in_train == FALSE))))
}
out <- c(out, "## 2. Seen / unseen accuracy (weighted)", "", md_table(t2), "")

## detailed-block methods: best lexical (stem) vs best overall (M2a_full) + M0b reference
lex <- LAD[method == "M1_stem_maxcode"]           # best label-free lexical rung
best <- LAD[method == "M2a_full_maxcode"]         # best cosine rung overall
## 3. calibration + coverage (M0b, M1_stem, M2a_full)
sel <- rbind(LAD[method == "M0b_tfidf_logreg"], lex, best)
cr <- data.table()
for (i in seq_len(nrow(sel))) {
  cj <- rd(sel$dir[i], "eval_calibration.json")
  cr <- rbind(cr, data.table(Method = sel$label[i],
    `ECE before` = fnum(cj$before$ece), `ECE after` = fnum(cj$after$ece),
    `Brier before` = fnum(cj$before$brier), `Brier after` = fnum(cj$after$brier),
    `cov@>=95%` = fnum(cj$coverage_at_95, 3), `cov@>=90%` = fnum(cj$coverage_at_90, 3)))
}
out <- c(out, "## 3. Calibration and coverage", "",
  "M0b (supervised), M1_stem_maxcode (best lexical) and M2a_full_maxcode (best cosine).",
  "", md_table(cr), "")

## 4. confused pairs (best cosine + M2a_full)
conf_block <- function(dir) {
  d <- ld(dir); cp <- d[!is.na(pred1) & pred1 != true, .(w = round(sum(weight), 1)), by = .(true, pred1)][order(-w)][1:10]
  cp[, `true->pred` := paste0(true, " -> ", pred1)]
  md_table(cp[, .(`true->pred`, weight = formatC(w, format = "f", digits = 1))])
}
out <- c(out, "## 4. Ten most confused division pairs (weighted, true -> predicted)", "",
  "### M1_stem_maxcode (best lexical)", "", conf_block(lex$dir), "",
  "### M2a_full_maxcode (best cosine)", "", conf_block(best$dir), "")

## 5. length quartiles (best cosine + M2a_full)
tst <- setDT(read_parquet("test_norwaydata_2026-01-13.parquet",
        col_select = c("orgnr", "company_activity", "company_purpose")))
source("R/doc_text.R")
tst[, text := build_document_text_vec(company_activity, company_purpose)]
tst[, ntok := lengths(strsplit(trimws(text), "\\s+"))][trimws(text) == "", ntok := 0L]
qtab <- function(dir) {
  d <- ld(dir)[, .(orgnr = doc_id, hit1, weight)]
  m <- merge(d, tst[, .(orgnr, ntok)], by = "orgnr")
  qs <- quantile(m$ntok, c(.25, .5, .75), names = FALSE)
  m[, q := cut(ntok, c(-Inf, qs, Inf), labels = c("Q1 (short)","Q2","Q3","Q4 (long)"))]
  m[, .(acc = fnum(sum(weight * hit1) / sum(weight)), n = .N), by = q][order(q)]
}
qa <- merge(qtab(lex$dir)[, .(q, `M1_stem` = acc, n)],
            qtab(best$dir)[, .(q, `M2a_full` = acc)], by = "q")
setnames(qa, "q", "Length quartile")
out <- c(out, "## 5. Accuracy by document-length quartile (weighted)", "", md_table(qa), "")

## 6. 00-block (best cosine + M2a_full + M0b)
excl_block <- function(method, lab) {
  dir <- resolve(method); f <- file.path(dir, "predictions_excluded.parquet")
  if (is.na(dir) || !file.exists(f)) return(c(paste0("**", lab, "**: n/a"), ""))
  e <- setDT(read_parquet(f)); tt <- e[!is.na(code), .N, by = code][order(-N)][1:5]
  tt[, share := fnum(N / nrow(e), 3)]
  c(paste0("**", lab, "** (", nrow(e), " records; ", sum(is.na(e$code)), " -> NA):"), "",
    md_table(tt[, .(`predicted div` = code, N, share)]), "")
}
out <- c(out, "## 6. Predicted-division distribution for the 00 records (top-5)", "")
out <- c(out, excl_block("M0b_tfidf_logreg","M0b logreg"),
         excl_block("M1_stem_maxcode","M1_stem_maxcode"),
         excl_block("M2a_full_maxcode","M2a_full_maxcode"))

writeLines(out, "docs/results_task05.md")
cat("wrote docs/results_task05.md\n")
