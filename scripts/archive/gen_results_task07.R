# Writes docs/results_task07.md -- the complete main table, the fastText ablation, the learning
# curve, and the Intermediate-Report blocks NL-1 (results) and NL-2 (cost). Reads run artefacts.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
rd <- function(d, f) fromJSON(file.path(d, f))
fn <- function(x, d = 4) { if (is.null(x) || length(x) != 1L || is.na(x)) return("-"); formatC(x, format = "f", digits = d) }
md <- function(dt) { c(paste0("| ", paste(names(dt), collapse = " | "), " |"),
  paste0("| ", paste(rep("---", ncol(dt)), collapse = " | "), " |"),
  apply(dt, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |"))) }

# resolve newest run by (method, text_variant, predict_text)
dirs <- list.dirs(file.path(root, "runs"), recursive = FALSE)
dirs <- dirs[file.exists(file.path(dirs, "summary.json"))]
sm <- lapply(dirs, rd, "summary.json"); mt <- file.info(dirs)$mtime
resolve <- function(method, variant = "activity_purpose", pt = NA) {
  ix <- which(vapply(sm, function(s) identical(s$method, method) &&
    identical(s$text_variant %||% "activity_purpose", variant) &&
    identical(as.character(s$predict_text %||% NA), as.character(pt)), logical(1)))
  if (!length(ix)) return(NA_character_); dirs[ix[which.max(mt[ix])]] }
W <- function(dir) rd(dir, "eval_metrics.json")$overall$weighted
SU <- function(dir) rd(dir, "eval_metrics.json")

# main-table rows: id, label, dir
M <- list(
  c("M0a_majority","M0a majority", resolve("M0a_majority")),
  c("M0b_tfidf_logreg","M0b logreg (supervised)", resolve("M0b_tfidf_logreg")),
  c("M1_nb","M1_nb cosine", resolve("M1_nb")),
  c("M1_nb_maxcode","M1_nb_maxcode", resolve("M1_nb_maxcode")),
  c("M1_stem_maxcode","M1_stem_maxcode", resolve("M1_stem_maxcode")),
  c("M1_notes_maxcode","M1_notes_maxcode", resolve("M1_notes_maxcode")),
  c("M1_notes_incl_maxcode","M1_notes_incl_maxcode", resolve("M1_notes_incl_maxcode")),
  c("M2a_kw_maxcode","M2a_kw_maxcode", resolve("M2a_kw_maxcode")),
  c("M2a_full_maxcode","M2a_full_maxcode", resolve("M2a_full_maxcode")),
  c("M2c_kw","M2c_kw (enriched text × M2a_full)", resolve("M2a_full_maxcode","activity_purpose","enriched_kw")),
  c("M3_fasttext","M3 fastText (supervised)", resolve("M3_fasttext")))
M <- Filter(function(x) !is.na(x[3]), M)

llm_class <- rd(file.path(root,"runs"), "class_enrich_v0.1_metrics.json")
out <- c("# Task 07 results — complete main table, fastText, learning curve",
  "",
  "Full valid test, weighted, division 00 excluded, 83 divisions. Cosine (M1*) and M2a/M2c are",
  "label-free; M0b and M3 are supervised. Generated from run artefacts.", "")

## NL-1: results
t1 <- rbindlist(lapply(M, function(m) { w <- W(m[3]); s <- SU(m[3])
  data.table(method = m[2], `top-1` = fn(w$accuracy), `top-5` = fn(w$topk$top5),
    `top-10` = fn(w$topk$top10), `macro-F1` = fn(w$macro_f1),
    `seen` = fn(s$seen$weighted$accuracy,3), `unseen` = fn(s$unseen$weighted$accuracy,3)) }))
out <- c(out, "## NL-1 — accuracy results (main table)", "", md(t1), "")

## NL-2: cost
t2 <- rbindlist(lapply(M, function(m) { co <- rd(m[3], "eval_cost.json")
  mtf <- if (file.exists(file.path(m[3],"model_tuning.json"))) rd(m[3],"model_tuning.json") else list()
  is_m2a <- grepl("^M2a|M2c", m[1]) || grepl("M2c", m[2])
  llm <- if (is_m2a) sprintf("%s calls / %s tok", format(llm_class$n_codes,big.mark=","), format(llm_class$tokens_total,big.mark=",")) else "-"
  model <- if (!is.null(mtf$model_size_mb)) sprintf("%.0f MB", mtf$model_size_mb) else "-"
  data.table(method = m[2], `fit s` = fn(co$fit_seconds %||% NA,1),
    `predict s/1k` = fn(co$seconds_per_1000_docs,3), `model on disk` = model, `LLM (one-time)` = llm) }))
out <- c(out, "## NL-2 — cost (fit time, predict speed, model size, one-time LLM)", "",
  "The division-side LLM enrichment (M2a/M2c) is a one-time 623-call cost shared across those rows.",
  "", md(t2), "")

## fastText ablation
avr <- function(method, v) { d <- resolve(method, v); if (is.na(d)) return("-"); fn(W(d)$accuracy) }
t3 <- data.table(method = c("M0b logreg","M1_nb_maxcode","M3 fastText"),
  activity = c(avr("M0b_tfidf_logreg","activity"), avr("M1_nb_maxcode","activity"), avr("M3_fasttext","activity")),
  `activity+purpose` = c(avr("M0b_tfidf_logreg","activity_purpose"), avr("M1_nb_maxcode","activity_purpose"), avr("M3_fasttext","activity_purpose")),
  `+name` = c(avr("M0b_tfidf_logreg","activity_purpose_name"), avr("M1_nb_maxcode","activity_purpose_name"), avr("M3_fasttext","activity_purpose_name")))
m3mf <- function(v) { d <- resolve("M3_fasttext", v); if (is.na(d)) return("-"); fn(W(d)$macro_f1) }
out <- c(out, "## Text-field ablation (top-1, weighted)", "", md(t3), "",
  sprintf("M3 fastText **macro-F1** by field: activity %s, activity+purpose %s, +name %s (purpose slightly lowers macro-F1; name raises it).",
          m3mf("activity"), m3mf("activity_purpose"), m3mf("activity_purpose_name")), "")

## learning curve
lc <- as.data.table(read_parquet("data/processed/learning_curve.parquet"))
ref <- rd(file.path(root,"runs"), "learning_curve.json")$m2a_full_reference
t4 <- lc[order(method, n_train), .(method, `n train` = format(n_train, big.mark=","),
  `top-1` = sprintf("%.4f [%.4f,%.4f]", top1, top1_lo, top1_hi),
  `top-10` = sprintf("%.4f [%.4f,%.4f]", top10, top10_lo, top10_hi),
  `macro-F1` = fn(macro_f1), `seen share` = fn(seen_share,3),
  `seen/unseen` = sprintf("%.3f / %.3f", seen_acc, unseen_acc))]
out <- c(out, "## Learning curve (weighted, 83 divisions, B=1000)", "",
  sprintf("Nested stratified subsets; full-size settings, no re-tuning. M2a_full_maxcode (label-free) reference: top-1 %.4f, top-10 %.4f. Figure: `reports/figures/learning_curve.png`.", ref$top1, ref$top10),
  "", md(t4), "",
  sprintf("**Break-even:** both M3 and M0b already exceed the M2a_full reference (top-1 %.3f, top-10 %.3f) at the smallest tested size (10,000 labelled records), so the label-free method is overtaken with **fewer than 10,000 labels**; the exact crossing is below the tested range (4-point curve).", ref$top1, ref$top10))

writeLines(out, "docs/results_task07.md")
cat("wrote docs/results_task07.md\n")
