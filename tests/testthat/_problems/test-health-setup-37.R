# Extracted from test-health-setup.R:37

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
expect_error(setup_apply(p$cfg, p$root, "groupwise"), "too few distinct texts")
diversify(p)
v1 <- tree_hash(file.path(p$root, "splits"))
r <- setup_apply(p$cfg, p$root, "groupwise")
expect_identical(tree_hash(file.path(p$root, "splits")), v1)
m <- r$manifest
expect_identical(m$layout, "pooled")
expect_equal(m$counts$train + m$counts$dev + m$counts$test, 601)
P <- .setup_pool(p$cfg, p$root)
tr <- c(read_parquet(file.path(r$dir, "train_ids.parquet"))$orgnr, read_parquet(file.path(r$dir, "dev_ids.parquet"))$orgnr)
te <- read_parquet(file.path(r$dir, "test_ids.parquet"))$orgnr
expect_length(intersect(P[orgnr %in% tr & blank == FALSE, key], P[orgnr %in% te & blank == FALSE, key]), 0L)
expect_true(file.exists(file.path(r$dir, "diff.json")))
expect_equal(r$diff$sets$base$test, 189)
