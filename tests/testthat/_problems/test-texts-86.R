# Extracted from test-texts.R:86

# prequel ----------------------------------------------------------------------
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R"))
suppressWarnings(load_engine(root))

# test -------------------------------------------------------------------------
p <- fixture_project()
cfg <- p$cfg
cfg$llm$provider <- "openai"
cfg$llm$model <- "gpt-4.1-nano"
ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
L <- layers_attach(cfg, p$root, layers_build(cfg, p$root, ct))
desc <- synth_class_descriptions(cfg, L)
tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet")))
te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))
te[1, company_activity := "Helt unik testtekst om sykkelreparasjon"]
arrow::write_parquet(te, file.path(p$root, "test.parquet"))
calls <- 0L
fake <- function(s, u) { calls <<- calls + 1L; expect_false(grepl("zz", u)); ttl <- regmatches(u, regexpr("Activity: [^\n]*", u))
    list(content = jsonlite::toJSON(list(examples = c(paste("Syntetisk eksempel om", ttl), tr$company_activity[1], "helt unik testtekst om sykkelreparasjon"))),
         metrics = list(prompt_tokens = 100, completion_tokens = 50, duration_s = 0.1)) }
est <- synth_estimate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache"))
expect_equal(est$calls, nrow(desc))
expect_gt(est$tokens_est, 0)
g <- synth_generate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache"), chat = fake)
expect_equal(calls, nrow(desc))
expect_equal(g$cost$calls, nrow(desc))
expect_equal(g$cost$tokens, 150 * nrow(desc))
g2 <- synth_generate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache"), chat = fake)
expect_equal(g2$cost$calls, 0L)
expect_equal(calls, nrow(desc))
dd <- synth_dedup(cfg, p$root, g$examples)
expect_equal(dd$counts$leakage_train, nrow(desc))
expect_equal(dd$counts$leakage_test, 2L * nrow(desc))
