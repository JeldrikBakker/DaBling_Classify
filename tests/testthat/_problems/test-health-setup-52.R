# Extracted from test-health-setup.R:52

# prequel ----------------------------------------------------------------------
suppressMessages({library(testthat); library(data.table); library(arrow)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R"))
suppressWarnings(load_engine(root))
fx <- function() { p <- fixture_project(); p$cfg$project <- list(name = "fx"); p$cfg$.path <- file.path(p$root, "fx.yml"); p }
tree_hash <- function(d) { f <- sort(list.files(d, full.names = TRUE)); f <- f[!dir.exists(f)]; digest::digest(unname(tools::md5sum(f)), algo = "sha256") }
diversify <- function(p) for (f in c("train.parquet", "test.parquet")) { d <- as.data.table(read_parquet(file.path(p$root, f)))
  k <- seq_len(nrow(d)) %% 4L != 0L; d[k, company_activity := paste(company_activity, orgnr)]; write_parquet(d, file.path(p$root, f)) }

# test -------------------------------------------------------------------------
p <- fx()
r <- setup_apply(p$cfg, p$root, c("inconsistent", "eval_sample"), list(min_per_class = 15L, eval_target = 60L))
P <- .setup_pool(p$cfg, p$root)
tr <- P[orgnr %in% c(read_parquet(file.path(r$dir, "train_ids.parquet"))$orgnr, read_parquet(file.path(r$dir, "dev_ids.parquet"))$orgnr)]
amb <- tr[blank == FALSE, uniqueN(div2), by = key][V1 > 1L, key]
te <- P[orgnr %in% read_parquet(file.path(r$dir, "test_ids.parquet"))$orgnr]
expect_false(any(te$key %in% amb))
expect_equal(r$manifest$info$inconsistent_excluded, 189 - nrow(te))
