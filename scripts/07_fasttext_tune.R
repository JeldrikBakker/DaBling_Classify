# scripts/07_fasttext_tune.R -- Task 07 point 3: choose fastText settings on DEV only via a small
# grid (autotune is not usable in the CRAN wrapper). Grid: epoch {5,15,25} x wordNgrams {1,2} x
# (minn,maxn) {(0,0),(3,6)}, dim=100, lr=0.5, bucket=2e6, loss=softmax. D-B6 text (activity+purpose),
# lower-cased, division labels, 00 excluded. Fits on train-core, evaluates top-1 accuracy on dev.
# Writes data/processed/fasttext_tuning.json (grid + chosen) and a tuning log. Usage: Rscript scripts/07_fasttext_tune.R

suppressMessages({library(arrow); library(data.table); library(jsonlite); library(fastText)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/load_engine.R"); load_engine(root)   # one explicit load order
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

cfg <- load_config()
excl <- cfg$eval$exclude_divisions %||% character()
sp <- make_splits(cfg, train_path = file.path(root, cfg$paths$train),
                  test_path = file.path(root, cfg$paths$test), out_dir = file.path(root, "splits"))
tr <- as.data.table(read_parquet(file.path(root, cfg$paths$train),
        col_select = c("orgnr", "company_activity", "company_purpose")))
tr[, text := mapply(build_document_text, company_activity, company_purpose)]
core <- merge(sp$train[split == "train" & !(div2 %in% excl)], tr[, .(orgnr, text)], by = "orgnr")
dev  <- merge(sp$train[split == "dev"   & !(div2 %in% excl)], tr[, .(orgnr, text)], by = "orgnr")
cat(sprintf("train-core=%d dev=%d | divisions=%d\n", nrow(core), nrow(dev), uniqueN(core$div2)))

wd <- file.path(root, "runs", "fasttext_tune"); dir.create(wd, showWarnings = FALSE, recursive = TRUE)
train_file <- file.path(wd, "train.txt")
.ft_write_train(core[, .(text)], core$div2, train_file)
dev_docs <- dev[, .(doc_id = orgnr, text)]; dev_true <- dev$div2

grid <- CJ(epoch = c(5L, 15L, 25L), wordNgrams = c(1L, 2L), ng = c("00", "36"))[
  , .(epoch, wordNgrams,
      minn = fifelse(ng == "36", 3L, 0L), maxn = fifelse(ng == "36", 6L, 0L))]
FIX <- list(dim = 100L, lr = 0.5, bucket = 2000000L, loss = "softmax", thread = 8L)

res <- vector("list", nrow(grid))
for (i in seq_len(nrow(grid))) {
  p <- c(as.list(grid[i]), FIX)
  fs <- .ft_fit_one(train_file, file.path(wd, "gmodel"), p, log_file = file.path(wd, "glog.txt"))
  pred <- .ft_predict_file(paste0(file.path(wd, "gmodel"), ".bin"), dev_docs, 1L, wd)
  acc <- mean(pred[rank == 1L][match(dev_docs$doc_id, doc_id), code] == dev_true, na.rm = TRUE)
  sz <- file.size(paste0(file.path(wd, "gmodel"), ".bin"))
  res[[i]] <- data.table(epoch = p$epoch, wordNgrams = p$wordNgrams, minn = p$minn, maxn = p$maxn,
                         dev_accuracy = round(acc, 4), fit_s = round(fs, 1), model_mb = round(sz / 1e6, 0))
  cat(sprintf("  [%2d/%d] epoch=%d wng=%d minn/maxn=%d/%d -> dev_acc=%.4f (fit %.0fs, %.0f MB)\n",
              i, nrow(grid), p$epoch, p$wordNgrams, p$minn, p$maxn, acc, fs, sz / 1e6))
}
tab <- rbindlist(res)[order(-dev_accuracy)]
bestrow <- tab[1]
best <- list(dim = 100L, epoch = bestrow$epoch, lr = 0.5, wordNgrams = bestrow$wordNgrams,
             minn = bestrow$minn, maxn = bestrow$maxn, bucket = 2000000L, loss = "softmax")
out <- list(route = "CRAN fastText 1.0.8 (bundled facebook binary)", tuned_on = "dev",
            fixed = FIX, grid = tab, best = best, best_dev_accuracy = bestrow$dev_accuracy,
            n_train_core = nrow(core), n_dev = nrow(dev))
dir.create(file.path(root, "data/processed"), showWarnings = FALSE, recursive = TRUE)
write_json(out, file.path(root, "data/processed/fasttext_tuning.json"), auto_unbox = TRUE, pretty = TRUE, null = "null")
cat("\nbest:\n"); print(bestrow)
cat(sprintf("wrote data/processed/fasttext_tuning.json (best dev_acc=%.4f)\n", bestrow$dev_accuracy))
