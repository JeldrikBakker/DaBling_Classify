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
  expect_identical(b$version, RAG_PROMPT)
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
