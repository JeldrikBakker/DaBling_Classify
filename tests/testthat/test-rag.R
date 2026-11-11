# Task 13 part C1: the RAG building block, offline (a fake provider; 0 calls). Prompt classify_rag_v1.1, rendering B,
# examples from the train core only, containment rule, logprob confidence, failures counted (never filled), the LLM
# budget, the cache (a rerun is free), the fallback figure, the research-policy refusal.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project(); CTX <- suppressWarnings(design_ctx_dev(P$cfg, P$root)); CTX$cfg$policy$information <- "production"
toks_of <- function(code) c('{"', 'code', '":"', code, '","', 'reason', '":"', 'r', '"}')
fake <- function(pick = function(c) c[1], p = 0.7, env = new.env()) { env$n <- 0L
  f <- function(s, u, sc) { env$n <- env$n + 1L; cands <- unlist(sc$properties$code$enum); code <- pick(cands)
    if (identical(code, "HTTP")) return(list(status = 500L, content = "", metrics = list(error = "server error")))
    if (identical(code, "BAD")) return(list(status = 200L, content = '{"code":"zz"}', metrics = list(model_id = "fake", fingerprint = "fp_a")))
    tk <- toks_of(code)
    list(status = 200L, content = paste(tk, collapse = ""), logprobs = lapply(tk, function(t) list(token = t, logprob = if (identical(t, code)) log(p) else 0)),
         metrics = list(model_id = "fake-model", fingerprint = "fp_a", prompt_tokens = 300, completion_tokens = 20, duration_s = 0.01)) }
  attr(f, "env") <- env; f }
with_llm <- function(ctx, chat, calls = 1000, tokens = 1e7) { ctx$chat <- chat; ctx$llm_cache_dir <- tempfile("llmcache"); ctx$pcfg <- list(provider = "fake", model = "fake-model", temperature = 0, seed = 1L, max_tokens = 200L, logprobs = TRUE, price_in = NA, price_out = NA)
  ctx$llm_guard <- design_llm_guard(design_constraints(list(llm_calls = calls, llm_tokens = tokens))); ctx }

test_that("the token probability of the code value from the logprobs", {
  tk <- toks_of("47"); lp <- lapply(tk, function(t) list(token = t, logprob = if (t == "47") log(0.8) else log(0.99)))
  expect_equal(rag_logprob_conf(paste(tk, collapse = ""), lp), 0.8)
  tk2 <- c('{"code":"', '4', '7', '","reason":"x"}'); lp2 <- lapply(tk2, function(t) list(token = t, logprob = switch(t, "4" = log(0.9), "7" = log(0.5), log(1))))
  expect_equal(rag_logprob_conf(paste(tk2, collapse = ""), lp2), 0.9 * 0.5 * 1)                              # every token overlapping the code (incl. the one with the quote)
  expect_true(is.na(rag_logprob_conf('{"code":"47"}', NULL))); expect_true(is.na(rag_logprob_conf('{"code":"47"}', lp)))   # missing / not covering the content
})

test_that("cache keys: unchanged without logprobs; a logprob call has its own key", {
  pc <- list(provider = "openai", model = "m", temperature = 0, seed = 1L, max_tokens = 200L)
  old <- digest::digest(paste("provider", "openai", "m", "v", 0, 1L, 200L, "s", "u", sep = "\x1f"), algo = "sha1", serialize = FALSE)
  expect_identical(llm_cache_key(pc, "v", "s", "u"), old); expect_false(identical(llm_cache_key(modifyList(pc, list(logprobs = TRUE)), "v", "s", "u"), old))
})

test_that("rendering B: the class's own top-level title, includes cut at 240; the prompt instructions equal v1.0", {
  L <- CTX$cfg$.layers; d <- rag_descriptions(CTX$cfg, L); full <- synth_class_descriptions(CTX$cfg, L)
  if (!is.null(L$titles_top.nb)) { expect_identical(attr(d, "title_source"), "top-level title"); top <- unique(L$titles_top.nb$content, by = "div"); expect_identical(d$title, top$text[match(d$class, top$div)]) }
  L2 <- L; L2$titles_top.nb <- NULL; d2 <- rag_descriptions(CTX$cfg, L2); expect_identical(attr(d2, "title_source"), "class title, cut at 240"); expect_true(all(nchar(d2$title) <= 240))
  a <- load_prompt(.prompt_path("classify_rag_v1.0")); b <- load_prompt(.prompt_path("classify_rag_v1.1")); expect_identical(a$system, b$system); expect_identical(a$user, b$user)
  expect_identical(b$version, "classify_rag_v1.1")                                                         # C3: the block now uses v1.2 (tested below)
})

test_that("the reference set of a design context is the TRAIN CORE only (no dev record, no dev label), and the containment rule holds", {
  ix <- rag_reference_index(CTX); expect_true(all(ix$doc_ids %in% CTX$core$doc_id)); expect_false(any(ix$doc_ids %in% CTX$docs$doc_id))
  ctx <- CTX; ctx$rag_cache <- new.env(); ctx$docs <- rbind(ctx$docs, data.table(doc_id = "DEVONLY", text = "Helt unik tekst om kvanteoptikk og laserkjøling"))
  expect_false(any(grepl("kvanteoptikk", rag_reference_index(ctx)$units$text)))
  ctx2 <- with_llm(CTX, fake()); pl <- rag_plan(ctx2, CTX$docs, NULL, ctx2$pcfg, cache_dir = ctx2$llm_cache_dir)
  loc <- proj_text_locale(CTX$cfg)
  for (i in seq_len(nrow(pl))) { q <- proj_normalise_text(CTX$docs$text[i], loc); ex <- proj_normalise_text(pl$example_texts[[i]], loc)
    expect_false(any(vapply(ex, function(e) grepl(q, e, fixed = TRUE) || grepl(e, q, fixed = TRUE), TRUE))) }
  expect_true(all(pl$n_examples <= RAG_EXAMPLES)); expect_true(all(lengths(pl$cands) == 8L))                    # <= 20 classes: the full list
})

test_that("RAG in a row: shortlist, logprob scores, failures counted and never filled, the fallback figure, the budget, a free rerun", {
  ctx <- with_llm(CTX, fake()); r <- design_parse_row("stemming -> tf-idf(max over codes) -> RAG (top 5)", "production"); x <- design_exec_row(r, ctx)
  cst <- x$notes$rag$cost; n1 <- attr(ctx$chat, "env")$n
  expect_equal(cst$calls + cst$cache_hits, nrow(CTX$docs)); expect_equal(cst$calls, n1); expect_equal(cst$fingerprints$distinct, 1L)
  expect_true(all(x$pred[rank == 1L & !is.na(code)]$score == 0.7)); expect_equal(x$notes$rag$candidate_recall, 1)
  expect_identical(x$stages[block == "rag"]$share, 1); expect_identical(x$stages[block == "cosine"]$share, 0)  # the cosine supplies candidates only
  x2 <- design_exec_row(r, ctx); expect_equal(attr(ctx$chat, "env")$n, n1); expect_equal(x2$notes$rag$cost$calls, 0L)   # rerun: from the cache
  # "none", invalid answers and HTTP errors: no prediction in the headline, the previous step's prediction in the fallback
  i <- 0L; pick <- function(c) { i <<- i + 1L; if (i %% 3L == 0L) "none" else if (i %% 3L == 1L) "BAD" else c[1] }
  ctx3 <- with_llm(CTX, fake(pick)); y <- design_exec_row(r, ctx3); oc <- y$notes$rag$outcomes
  expect_true(all(c("none", "invalid", "coded") %in% names(oc)))
  bad <- y$notes$rag$per_call[outcome != "coded"]$doc_id; expect_true(all(is.na(y$pred[doc_id %in% bad]$code)))
  prev <- design_exec_row(design_parse_row("stemming -> tf-idf(max over codes)"), ctx3)$pred
  expect_equal(y$pred_fallback[doc_id %in% bad][order(doc_id, rank)], prev[doc_id %in% bad][order(doc_id, rank)], ignore_attr = TRUE)
  # an HTTP error stops further calls (fail fast); the rest is "not called (aborted)"
  ctx4 <- with_llm(CTX, fake(function(c) "HTTP")); z <- design_exec_row(r, ctx4); expect_equal(attr(ctx4$chat, "env")$n, 1L)
  expect_true("not called (aborted)" %in% names(z$notes$rag$outcomes)); expect_match(z$notes$rag$cost$aborted, "HTTP 500")
  # the budget: at most 5 calls; the rest is "not called (budget)"
  ctx5 <- with_llm(CTX, fake(), calls = 5); w <- design_exec_row(r, ctx5); expect_equal(attr(ctx5$chat, "env")$n, 5L)
  expect_true(z$notes$rag$cost$calls <= 1L); expect_gt(w$notes$rag$outcomes[["not called (budget)"]], 0L)
  ctx6 <- with_llm(CTX, fake(), calls = 0); expect_equal({ design_exec_row(r, ctx6); attr(ctx6$chat, "env")$n }, 0L)  # estimate only
})

test_that("RAG in a cascade: only the routed documents reach the LLM; per stage the documents it decides", {
  ctx <- with_llm(CTX, fake()); r <- design_parse_row("stemming -> tf-idf(max over codes) -> RAG (< 0.5)", "production"); x <- design_exec_row(r, ctx)
  first <- design_exec_row(design_parse_row("stemming -> tf-idf(max over codes)"), ctx)$pred; t1 <- first[rank == 1L]
  route <- t1[is.na(code) | score < 0.5]$doc_id
  expect_equal(nrow(x$notes$rag$per_call), length(route)); expect_equal(x$stages[block == "rag"]$docs, length(route))
  expect_equal(x$stages[block == "cosine"]$docs + x$stages[block == "rag"]$docs, nrow(CTX$docs))
  expect_equal(x$pred[!doc_id %in% route], first[!doc_id %in% route], ignore_attr = TRUE)
})

test_that("policy and declarations: RAG is production-only, declared with its LLM calls and files", {
  expect_match(design_parse_row("cosine -> RAG (top 10)", "research")$errors, "RAG uses the labelled reference set as its example pool")
  d <- design_declare(design_parse_row("cosine -> RAG (top 10)", "production"))$steps[block == "rag"]
  expect_true(d$available); expect_identical(d$llm_calls_per_record, "1"); expect_match(d$files, "rag.R"); expect_identical(d$fit_on, "-")
  expect_match(design_new(P$cfg, P$root, "r", "cosine -> RAG (top 10)", policy = "production")$errors, "LLM budget is 0 calls")
  expect_error(design_exec_row(design_parse_row("logreg + fastText -> rerank(llm)", "production"), with_llm(CTX, fake())), "part C")   # rerank(llm) stays out of part C
})

test_that("the same RAG row runs on ESCO without a code change (fake provider, 20 dev records)", {
  skip_if_not(file.exists(file.path(root, "config", "esco_isco.yml")))
  cfg <- suppressWarnings(load_config(path = file.path(root, "config", "esco_isco.yml"), root = root))
  ctx <- with_llm(suppressWarnings(design_ctx_dev(cfg, root, sample_n = 20L)), fake()); ctx$cfg$policy$information <- "production"
  x <- design_exec_row(design_parse_row("logreg -> RAG (top 10)", "production"), ctx)
  expect_equal(nrow(x$notes$rag$per_call), 20L); expect_true(x$notes$rag$candidate_recall >= 0); expect_false(any(x$notes$rag$per_call$doc_id %in% ctx$core$doc_id))
})

test_that("C3: the margin from the top logprobs at the first token with a competing candidate; the self-reported confidence; schema v1.2", {
  lpt <- function(tok, p, top = list()) list(token = tok, logprob = log(p), top = lapply(names(top), function(t) list(token = t, logprob = log(top[[t]]))))
  ans <- function(code) sprintf('{"code":"%s","confidence":90,"reason":"r"}', code)
  # one code token, a competing candidate among the alternatives
  lp <- list(lpt('{"code":"', 1), lpt("47", 0.7, list("47" = 0.7, "46" = 0.2, "x" = 0.05)), lpt('","confidence":90,"reason":"r"}', 1))
  m <- rag_margin(ans("47"), lp, c("46", "47", "56"), "47"); expect_equal(m$margin, 0.5); expect_equal(m$p_second, 0.2); expect_identical(m$basis, "first token with a competing candidate")
  # two code tokens: the first ("4") has no competitor that continues to another candidate, the second does ("6" -> 46)
  lp2 <- list(lpt('{"code":"', 1), lpt("4", 0.9, list("4" = 0.9, "9" = 0.05)), lpt("7", 0.6, list("7" = 0.6, "6" = 0.3)), lpt('","confidence":90,"reason":"r"}', 1))
  m2 <- rag_margin(ans("47"), lp2, c("46", "47"), "47"); expect_equal(m2$margin, 0.3); expect_equal(m2$p_second, 0.3)
  # a token that carries the opening quote: alternatives must carry the same prefix
  lp3 <- list(lpt('{"code', 1), lpt('":"47', 0.8, list('":"47' = 0.8, '":"none' = 0.15)), lpt('","confidence":90,"reason":"r"}', 1))
  m3 <- rag_margin(ans("47"), lp3, c("46", "47"), "47"); expect_equal(m3$margin, 0.65)                     # "none" is a competitor too
  # no competitor among the alternatives: an upper bound, labelled
  lp4 <- list(lpt('{"code":"', 1), lpt("47", 0.97, list("47" = 0.97, "x" = 0.01)), lpt('","confidence":90,"reason":"r"}', 1))
  m4 <- rag_margin(ans("47"), lp4, c("46", "47"), "47"); expect_equal(m4$margin, 0.97); expect_identical(m4$basis, "no competitor among the top alternatives")
  expect_identical(rag_margin(ans("47"), NULL, "47", "47")$basis, "no logprobs"); expect_identical(rag_margin("{}", lp4, "47", "47")$basis, "logprobs do not cover the answer")
  expect_equal(.rag_self(90), 0.9); expect_true(is.na(.rag_self(150))); expect_true(is.na(.rag_self("x"))); expect_true(is.na(.rag_self(NULL)))
  sc <- rag_schema(c("01", "02")); expect_setequal(unlist(sc$required), c("code", "confidence", "reason")); expect_identical(sc$properties$confidence$type, "integer")
  expect_identical(RAG_PROMPT, "classify_rag_v1.2"); expect_match(load_prompt(.prompt_path(RAG_PROMPT))$system, '"confidence" \\(an integer from 0 to 100')
  expect_identical(load_prompt(.prompt_path("classify_rag_v1.0"))$system, load_prompt(.prompt_path("classify_rag_v1.1"))$system)   # the rater's v1.0 untouched
  # in a row: all three scores per call; the chosen signal (--rag-score) becomes the contract score
  ctx <- with_llm(CTX, function(s, u, sc) { code <- unlist(sc$properties$code$enum)[1]
    tk <- c('{"code":"', code, '","confidence":', '80', ',"reason":"r"}'); top2 <- unlist(sc$properties$code$enum)[2]
    list(status = 200L, content = paste(tk, collapse = ""), logprobs = lapply(tk, function(t) list(token = t, logprob = if (t == code) log(0.6) else 0,
         top = if (t == code) list(list(token = code, logprob = log(0.6)), list(token = top2, logprob = log(0.3))) else list())),
         metrics = list(model_id = "fake", fingerprint = "fp", prompt_tokens = 10, completion_tokens = 5, duration_s = 0)) })
  r <- design_parse_row("stemming -> tf-idf(max over codes) -> RAG (top 5)", "production")
  x <- design_exec_row(r, ctx); pc <- x$notes$rag$per_call[outcome == "coded"]
  expect_equal(unique(round(pc$conf, 6)), 0.6); expect_equal(unique(round(pc$margin, 6)), 0.3); expect_equal(unique(pc$self_conf), 0.8); expect_true(all(c("true_code", "correct") %in% names(pc)))
  ctx$rag_score <- "self"; expect_equal(unique(design_exec_row(r, ctx)$pred[rank == 1L & !is.na(code)]$score), 0.8)
  ctx$rag_score <- "margin"; expect_equal(unique(round(design_exec_row(r, ctx)$pred[rank == 1L & !is.na(code)]$score, 6)), 0.3)
})

test_that("C3b: the budget counts the API's tokens of the calls made + the estimate of the next; the margin is the default signal", {
  g <- design_llm_guard(design_constraints(list(llm_calls = 10, llm_tokens = 1000)))
  g$add(1, 600); g$settle(600, 200); expect_equal(g$used()[["tokens"]], 200)            # the estimate replaced by the API count
  g$add(1, 600); expect_equal(g$used()[["tokens"]], 800); g$settle(600, NA); expect_equal(g$used()[["tokens"]], 800)   # no API count: the estimate stays
  expect_error(g$add(1, 300), "LLM BUDGET")
  ctx <- with_llm(CTX, fake(), calls = 100, tokens = 5000)                                   # estimates ~400/call would stop after ~12; the API's 320 each allows more
  r <- design_parse_row("stemming -> tf-idf(max over codes) -> RAG (top 5)", "production"); x <- design_exec_row(r, ctx)
  expect_equal(ctx$llm_guard$used()[["tokens"]], 320 * x$notes$rag$cost$calls); expect_identical(x$notes$rag$score, "margin"); expect_identical(RAG_DEFAULT_SCORE, "margin")
  expect_true("candidates" %in% names(x$notes$rag$per_call))
})

test_that("C3c: all or nothing -- a RAG step that needs more fresh calls than the budget leaves makes no call", {
  ctx <- with_llm(CTX, fake(), calls = 5); ctx$llm_budget_calls <- 5; ctx$rag_all_or_nothing <- TRUE
  expect_error(design_exec_row(design_parse_row("stemming -> tf-idf(max over codes) -> RAG (top 5)", "production"), ctx), "all or nothing")
  expect_equal(attr(ctx$chat, "env")$n, 0L)
})
