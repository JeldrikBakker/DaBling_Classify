# Writes docs/results_task06.md -- the 2x2 design, variant table, seen/unseen, paired edges,
# interaction and the cost-benefit line. Reads the stored run artefacts + the enrichment cost.
suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root); source("R/bootstrap.R")
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
rd <- function(d, f) fromJSON(file.path(d, f))
fn <- function(x, d = 4) formatC(x, format = "f", digits = d)
md_table <- function(dt) { h <- paste0("| ", paste(names(dt), collapse = " | "), " |")
  c(h, paste0("| ", paste(rep("---", ncol(dt)), collapse = " | "), " |"),
    apply(dt, 1, function(r) paste0("| ", paste(r, collapse = " | "), " |"))) }

R <- list(
  stem = "runs/20260904_192652_6e8cb3", m2a = "runs/20260905_001340_e52d37",
  b_kw = "runs/20260905_154626_369e59", b_norm = "runs/20260905_154801_ab3432",
  b_all = "runs/20260905_154920_fb4a38", c_kw = "runs/20260905_155040_1d89c8",
  c_norm = "runs/20260905_155154_061552", c_all = "runs/20260905_155307_e59733")
W <- function(k) rd(R[[k]], "eval_metrics.json")$overall$weighted
row3 <- function(k) { m <- W(k); c(fn(m$accuracy), fn(m$topk$top10), fn(m$macro_f1)) }
ld <- function(k) setDT(read_parquet(file.path(R[[k]], "eval_docs.parquet")))
ec  <- rd("runs", "task06_text_enrich_cost.json")

## enriched-best = highest top-1 in the M2c column
c_top1 <- c(kw = W("c_kw")$accuracy, norm = W("c_norm")$accuracy, all = W("c_all")$accuracy)
best <- names(which.max(c_top1)); bcol <- paste0("c_", best); brow <- paste0("b_", best)

out <- c("# Task 06 results — text-data enrichment and the 2×2 design",
  "",
  paste0("Weighted, on the same 10,000-record evaluation subsample (division 00 excluded, 83 ",
         "divisions). No new fits: vocabularies/IDF and class vectors are those of the task-05 ",
         "rungs; only the *document* text of the subsample changes. One of 10,000 records had ",
         "invalid enrichment JSON and falls back to its raw D-B6 text."),
  "",
  sprintf("**Enriched-best text variant = `%s`** (highest top-1 in the M2c column: %s).", best, fn(max(c_top1))),
  "")

## Table 1: the 2x2 (top-1 / top-10 / macro-F1)
t1 <- data.table(
  `text \\ division` = c("raw (D-B6)", sprintf("enriched-best (%s)", best)),
  `raw stemmed (M1_stem)` = c(paste(row3("stem"), collapse = " / "), paste(row3(brow), collapse = " / ")),
  `M2a_full` = c(paste(row3("m2a"), collapse = " / "), paste(row3(bcol), collapse = " / ")))
out <- c(out, "## 1. The 2×2 (cells = top-1 / top-10 / macro-F1, weighted)", "", md_table(t1), "")

## Table 2: all three text variants x both division sides
t2 <- data.table(
  variant = c("T_kw", "T_norm", "T_all"),
  `M2b (× M1_stem): top1/top10/mF1` = c(paste(row3("b_kw"), collapse="/"), paste(row3("b_norm"), collapse="/"), paste(row3("b_all"), collapse="/")),
  `M2c (× M2a_full): top1/top10/mF1` = c(paste(row3("c_kw"), collapse="/"), paste(row3("c_norm"), collapse="/"), paste(row3("c_all"), collapse="/")))
out <- c(out, "## 2. Text variants (M2b = enriched text × raw division; M2c = × M2a_full)", "", md_table(t2), "")

## Table 3: seen/unseen (weighted accuracy) for the raw cells and the six enriched cells
su <- function(k, lab) { m <- rd(R[[k]], "eval_metrics.json")
  data.table(cell = lab, `acc all` = fn(m$overall$weighted$accuracy, 3),
             `acc seen` = fn(m$seen$weighted$accuracy, 3), `acc unseen` = fn(m$unseen$weighted$accuracy, 3)) }
t3 <- rbindlist(list(su("stem","raw × M1_stem"), su("m2a","raw × M2a_full"),
  su("b_kw","T_kw × M1_stem"), su("b_norm","T_norm × M1_stem"), su("b_all","T_all × M1_stem"),
  su("c_kw","T_kw × M2a_full"), su("c_norm","T_norm × M2a_full"), su("c_all","T_all × M2a_full")))
out <- c(out, "## 3. Seen / unseen accuracy (weighted)", "", md_table(t3), "")

## Table 4: paired edges + diagonal (accuracy & top-10)
edge <- function(a, b, lab) {
  r1 <- paired_bootstrap(ld(a), ld(b), metric = "accuracy", B = 1000, seed = 1)
  r2 <- paired_bootstrap(ld(a), ld(b), metric = "top10", B = 1000, seed = 1)
  data.table(comparison = lab,
    `Δ top-1` = sprintf("%+.4f [%+.4f,%+.4f] s=%.2f", r1$estimate, r1$ci_lo, r1$ci_hi, r1$share_same_sign),
    `Δ top-10` = sprintf("%+.4f [%+.4f,%+.4f] s=%.2f", r2$estimate, r2$ci_lo, r2$ci_hi, r2$share_same_sign)) }
t4 <- rbindlist(list(
  edge("m2a","stem","division effect (text raw)"),
  edge(bcol,brow,"division effect (text enriched)"),
  edge(brow,"stem","text effect (div raw)"),
  edge(bcol,"m2a","text effect (div M2a_full)"),
  edge(bcol,"stem","diagonal: M2c_best − M1_stem")))
out <- c(out, "## 4. Paired differences — the four edges and the diagonal (B=1000, seed 1)",
  "", "`s` = share of bootstrap resamples with the same sign.", "", md_table(t4), "")

## interaction (top-1)
a00 <- W("stem")$accuracy; a01 <- W("m2a")$accuracy; a10 <- W(brow)$accuracy; a11 <- W(bcol)$accuracy
te <- a10 - a00; de <- a01 - a00; inter <- (a11 - a00) - (te + de)
out <- c(out, "## 5. Interaction (top-1)", "",
  sprintf("Text effect (div raw) %+.4f + division effect (text raw) %+.4f = %+.4f; observed diagonal %+.4f → **interaction %+.4f** (the two effects roughly add, slight positive synergy).",
          te, de, te + de, a11 - a00, inter), "")

## cost-benefit line (point 11)
gain1 <- a11 - a01; gain10 <- W(bcol)$topk$top10 - W("m2a")$topk$top10
calls <- ec$calls_fresh
out <- c(out, "## 6. Cost–benefit of text-side enrichment", "",
  sprintf(paste0("Best enriched-text cell = **M2c_%s** (top-1 %.4f). Over the raw-text M2a_full ",
    "cell it gains **%+.4f top-1** and **%+.4f top-10**, bought with %s LLM calls on the ",
    "subsample (%.1f h). Per 1,000 calls that is **%+.5f top-1** and **%+.5f top-10**. Projected ",
    "text-side wall-clock: full valid test **%.1f h**, whole register **%.0f h**. Against the ",
    "division side (one-time 623 calls / 55.9 min for +0.038 top-1), **text-side enrichment does ",
    "not earn its cost at this text length**: a marginal top-1 gain, a top-10 loss, for ~48× the ",
    "division-side cost."),
    best, a11, gain1, gain10, format(calls, big.mark=","), ec$projection$subsample$hours,
    gain1/calls*1000, gain10/calls*1000, ec$projection$full_valid_test$hours,
    ec$projection$whole_register$hours), "")

writeLines(out, "docs/results_task06.md")
cat("wrote docs/results_task06.md | enriched-best =", best, "\n")
