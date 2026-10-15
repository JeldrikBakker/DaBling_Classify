# scripts/08_learning_curve.R -- Task 07 Part B point 7: learning curve for M3 and M0b on nested,
# stratified subsets of train-core {10k, 50k, 100k, all=359,559} with the FULL-SIZE settings (no
# re-tuning -- a known simplification). Evaluate on the full valid test (weight 1 = population):
# weighted top-1/top-10/macro-F1 with bootstrap CIs, plus the seen share and seen/unseen accuracy
# per subset (seen = test activity text occurs in the training subset). Writes a results parquet/json.
# The "all" point reuses the stored M3/M0b activity_purpose runs (identical fit) to skip a 20-min refit.

suppressMessages({library(arrow); library(data.table); library(jsonlite)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/load_engine.R"); load_engine(root)   # one explicit load order
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
B <- 1000L; SEED <- 1L
STORED <- list(M3 = "runs/20260905_172209_0af0f2", M0b = "runs/20260904_171252_930039",
               M2a_full = "runs/20260905_001340_e52d37")

cfg <- load_config()
excl <- cfg$eval$exclude_divisions %||% character()
sp <- make_splits(cfg, train_path = file.path(root, cfg$paths$train),
                  test_path = file.path(root, cfg$paths$test), out_dir = file.path(root, "splits"))
tr <- as.data.table(read_parquet(file.path(root, cfg$paths$train),
        col_select = c("orgnr","company_activity","company_purpose")))
tr[, text := mapply(build_document_text, company_activity, company_purpose)]
tr[, act_norm := normalise_activity(company_activity)]
te <- as.data.table(read_parquet(file.path(root, cfg$paths$test),
        col_select = c("orgnr","company_activity","company_purpose","nace_21_code")))
te[, `:=`(text = mapply(build_document_text, company_activity, company_purpose),
          true = substr(nace_21_code,1,2), act_norm = normalise_activity(company_activity))]
valid <- setdiff(sort(unique(te$true)), excl)
test <- te[true %in% valid]

core <- merge(sp$train[split == "train" & !(div2 %in% excl)], tr, by = "orgnr")
dev  <- merge(sp$train[split == "dev"   & !(div2 %in% excl)], tr[, .(orgnr, text)], by = "orgnr")
cfg$.tuning <- list(docs = dev[, .(doc_id = orgnr, text)], labels = dev$div2)
cfg$.valid_div <- valid; cfg$.run_dir <- tempfile("lc"); dir.create(cfg$.run_dir)
cfg$m0b$cost_grid <- 30; cfg$m0b$tune_subsample_n <- 5000L        # fixed cost, no re-tuning
cat(sprintf("train-core=%d test-valid=%d divisions=%d\n", nrow(core), nrow(test), length(valid)))

# nested stratified subset ids (within-division rank by a fixed shuffle; prefixes -> nested)
set.seed(SEED); core[, u := runif(.N)]; core[, r := frank(u, ties.method = "first"), by = div2]
core[, nd := .N, by = div2]
subset_core <- function(N) if (N >= nrow(core)) core else core[r <= pmax(1L, round(nd * (N / nrow(core)))) ]

# metrics + CI on the full test from a (doc_id, code, rank) prediction table
eval_full <- function(pred, train_act) {
  p1 <- pred[rank == 1L, .(doc_id, pred1 = code)]
  tk <- pred[, .(codes = list(code)), by = doc_id]
  dd <- merge(merge(test[, .(doc_id = orgnr, true, act_norm)], p1, by = "doc_id", all.x = TRUE), tk, by = "doc_id", all.x = TRUE)
  dd[, hit1 := as.integer(!is.na(pred1) & pred1 == true)]
  dd[, hit5 := as.integer(mapply(function(t,c) t %in% head(unlist(c),5), true, codes))]
  dd[, hit10:= as.integer(mapply(function(t,c) t %in% head(unlist(c),10), true, codes))]
  dd[, weight := 1]
  dd[, seen := act_norm %in% train_act]
  bm <- bootstrap_metrics(dd, valid, B = B, seed = SEED, topk = c(1L,5L,10L))
  wa <- function(f) { s <- dd[f]; if (!nrow(s)) return(NA_real_); sum(s$weight*s$hit1)/sum(s$weight) }
  list(top1 = bm$accuracy, top10 = bm$top10, macro_f1 = bm$macro_f1,
       seen_share = mean(dd$seen), seen_acc = wa(dd$seen), unseen_acc = wa(!dd$seen))
}

rows <- list()
sizes <- c(10000L, 50000L, 100000L, nrow(core))
for (N in sizes) {
  cs <- subset_core(N); train_act <- unique(cs$act_norm); n_used <- nrow(cs)
  for (meth in c("M0b_tfidf_logreg", "M3_fasttext")) {
    lab <- if (meth == "M0b_tfidf_logreg") "M0b" else "M3"
    if (N >= nrow(core)) {                                  # reuse stored full-size run
      pred <- as.data.table(read_parquet(file.path(STORED[[lab]], "predictions_full.parquet")))
    } else {
      m <- get_method(meth)
      model <- m$fit(cs[, .(doc_id = orgnr, text)], cs$div2, NULL, cfg)
      pred <- m$predict(model, test[, .(doc_id = orgnr, text)], top_k = 10L)
    }
    r <- eval_full(pred, train_act)
    rows[[length(rows)+1]] <- data.table(method = lab, n_train = n_used,
      top1 = r$top1$estimate, top1_lo = r$top1$ci_lo, top1_hi = r$top1$ci_hi,
      top10 = r$top10$estimate, top10_lo = r$top10$ci_lo, top10_hi = r$top10$ci_hi,
      macro_f1 = r$macro_f1$estimate, seen_share = r$seen_share,
      seen_acc = r$seen_acc, unseen_acc = r$unseen_acc)
    cat(sprintf("  %-4s N=%6d  top1=%.4f top10=%.4f mF1=%.4f seen=%.3f (seen=%.3f/unseen=%.3f)\n",
                lab, n_used, r$top1$estimate, r$top10$estimate, r$macro_f1$estimate,
                r$seen_share, r$seen_acc, r$unseen_acc))
  }
}
res <- rbindlist(rows)

# M2a_full label-free reference (full-test top-1/top-10)
m2a_pred <- as.data.table(read_parquet(file.path(STORED$M2a_full, "predictions_full.parquet")))
m2a <- eval_full(m2a_pred, character())
ref <- list(top1 = m2a$top1$estimate, top10 = m2a$top10$estimate)
write_parquet(res, "data/processed/learning_curve.parquet")
write_json(list(results = res, m2a_full_reference = ref, B = B,
                note = "full-size settings on all subsets (no re-tuning, known simplification); all=train-core"),
           "runs/learning_curve.json", auto_unbox = TRUE, pretty = TRUE, null = "null")
cat(sprintf("\nM2a_full reference: top1=%.4f top10=%.4f\n", ref$top1, ref$top10))
cat("wrote data/processed/learning_curve.parquet + runs/learning_curve.json\n")
