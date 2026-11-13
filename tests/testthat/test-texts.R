# Task 11 part D: cleaning steps (registered, declared), the compound splitter learned from train only, the stem+split
# rung; text enrichment layers (ancillary never in text; the classification-agnostic prompt check); synthetic examples
# (offline fake LLM: de-duplicated against train AND test, leakage dropped and counted, unusable until review).
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

test_that("cleaning steps are registered with declares; unavailable steps refuse; preview before/after", {
  p <- fixture_project()
  expect_true(all(c("lowercase", "stem", "lemmatise", "compound_split", "ngram") %in% names(PREP_STEPS)))
  for (s in names(PREP_STEPS)) expect_true(length(PREP_STEPS[[s]]$declares$files) > 0L, info = s)
  if (!requireNamespace("udpipe", quietly = TRUE)) expect_error(prep_apply(p$cfg, "lemmatise", "x"), "not available")
  expect_error(prep_apply(p$cfg, "compound_split", "x"), "fitted on train")
  m <- compound_fit(p$cfg, c(rep("bygg og virksomhet", 10), rep("kaffe og bar", 10), "byggevirksomhet"), min_freq = 5L)
  pv <- prep_preview(p$cfg, c("lowercase", "compound_split", "stem"), c("Byggevirksomhet AS", "Kaffebar"), m)
  expect_identical(nrow(pv), 2L); expect_match(pv$after[1], "bygg virksom"); expect_match(pv$after[2], "kaff bar")
  expect_match(prep_apply(p$cfg, c("lowercase", "ngram"), "drift av kaffebar"), "drift_av")
})

test_that("the compound splitter: known parts with linking letters, the word's own frequency must be beaten", {
  p <- fixture_project()
  m <- compound_fit(p$cfg, c(rep("bygning arbeid eiendom forvaltning kaffe bar", 10), rep("regnskapsføring", 50), rep("regnskap føring", 5)), min_freq = 5L)
  expect_identical(compound_split_word(m, "bygningsarbeid"), c("bygning", "arbeid"))        # linking "s"
  expect_identical(compound_split_word(m, "eiendomsforvaltning"), c("eiendom", "forvaltning"))
  expect_identical(compound_split_word(m, "kaffebar"), c("kaffe", "bar"))
  expect_identical(compound_split_word(m, "regnskapsføring"), "regnskapsføring")            # its own frequency (50) beats the parts (5)
  expect_identical(compound_split_word(m, "xyzqwerty"), "xyzqwerty")
  cv <- compound_coverage(p$cfg, m, c("bygningsarbeid og kaffebar", "ukjentord"))
  expect_equal(cv$types_split, 2 / 4); expect_true(is.numeric(cv$unknown_types_split))
})

test_that("the stem+split rung learns its splitter from the train core only (dev/test words never enter)", {
  p <- fixture_project(); sp <- splits_load(p$cfg, dir = file.path(p$root, "splits"), train_path = file.path(p$root, "train.parquet"), test_path = file.path(p$root, "test.parquet"))
  r <- run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root, promote = "fixture test")   # the harness passes its train core
  expect_true(file.exists(file.path(r$run_dir, "eval_metrics.json")))
  # plant words in dev and test records: the train core (what the rung's fit receives) never contains them
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))
  tr[orgnr %in% sp$train[split == "dev"]$orgnr, company_activity := paste(company_activity, rep("zzdevord", 6))]
  te[, company_activity := paste(company_activity, "zztestord zztestord zztestord zztestord zztestord")]
  arrow::write_parquet(tr, file.path(p$root, "train.parquet")); arrow::write_parquet(te, file.path(p$root, "test.parquet"))
  tc <- layer_train_core(p$cfg, p$root); m <- compound_fit(p$cfg, tc$docs$text, min_freq = 1L)
  expect_false(any(grepl("^zz", names(m$freq))))
  expect_true(get_method("M1_stem_split_maxcode")$selectable)
})

test_that("text layers: ancillary never in a text; fallbacks to the raw text are counted", {
  enr <- data.table(orgnr = c("1", "2", "3"), main_activity = c("bilverksted", "frisør", NA), keywords_text = c("reparasjon av biler", "hårklipp", NA),
                    normalised_text = c("Virksomheten reparerer biler.", "Frisørsalong.", NA), ancillary_text = c("eie aksjer i andre selskaper", "investere i fast eiendom", ""),
                    valid_json = c(TRUE, TRUE, FALSE))
  raw <- data.table(orgnr = c("1", "2", "3"), text = c("Bilverksted. Eie aksjer i andre selskaper.", "Frisør. Investere i fast eiendom.", "Rå tekst"))
  for (v in c("kw", "norm", "all")) { t <- enriched_doc_text(enr, v, raw)
    expect_false(any(grepl("aksjer|investere", t$text)), info = v); expect_identical(t[orgnr == "3"]$text, "Rå tekst") }
  p <- fixture_project(); arrow::write_parquet(enr, file.path(p$root, "enr.parquet")); cfg <- p$cfg; cfg$paths$text_enrich <- "enr.parquet"
  T <- text_layers_build(cfg, p$root, raw); expect_setequal(names(T), c("T_kw", "T_norm", "T_all"))
  ins <- text_layer_inspect(cfg, T$T_all, enr, raw); expect_equal(ins$checks$ancillary_in_text, 0L); expect_equal(ins$checks$fallback_raw, 1L)
  expect_true(all(ins$examples$set == "test (evaluation subsample)"))
})

test_that("the classification-agnostic prompt check passes the stored enrichment prompt and refuses a classifying one", {
  p <- fixture_project(); cfg <- p$cfg; cfg$classification$name <- "Standard for næringsgruppering"
  ok <- prompt_check_agnostic(cfg, prompt_read(root, "doc_enrich_v0.3")); expect_true(ok$ok, info = paste(ok$reasons, collapse = "; "))
  expect_false(prompt_check_agnostic(cfg, "Normalise the text and give its NACE code.")$ok)
  expect_false(prompt_check_agnostic(cfg, "Use the Standard for næringsgruppering.")$ok)
  expect_false(prompt_check_agnostic(cfg, "Pick one of 62.01, 62.02 or 68.20.")$ok)
  tl <- c("Utvikling av programvare", "Konsulentvirksomhet tilknyttet informasjonsteknologi", "Utleie av egen eller leid fast eiendom")
  expect_false(prompt_check_agnostic(cfg, paste("Choose between:", paste(tl, collapse = "; ")), titles = tl)$ok)
})

test_that("synthetic examples (fake LLM, offline): one call per class, cached; leakage against train AND test dropped and counted; unusable until review", {
  p <- fixture_project(); cfg <- p$cfg; cfg$llm$provider <- "openai"; cfg$llm$model <- "gpt-4.1-nano"
  ct <- build_class_text(cfg, train_path = file.path(p$root, "train.parquet"), out_path = tempfile(fileext = ".parquet"))
  L <- layers_attach(cfg, p$root, layers_build(cfg, p$root, ct)); desc <- synth_class_descriptions(cfg, L)
  tr <- as.data.table(arrow::read_parquet(file.path(p$root, "train.parquet"))); te <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))
  te[1, company_activity := "Helt unik testtekst om sykkelreparasjon"]; arrow::write_parquet(te, file.path(p$root, "test.parquet"))
  calls <- 0L
  fake <- function(s, u) { calls <<- calls + 1L; expect_false(grepl("zz", u)); ttl <- regmatches(u, regexpr("Activity: [^\n]*", u))
    list(content = jsonlite::toJSON(list(examples = c(paste("Syntetisk eksempel om", ttl), tr$company_activity[1], "helt unik testtekst om sykkelreparasjon"))),
         metrics = list(prompt_tokens = 100, completion_tokens = 50, duration_s = 0.1)) }
  est <- synth_estimate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache")); expect_equal(est$calls, nrow(desc)); expect_gt(est$tokens_est, 0)
  g <- synth_generate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache"), chat = fake)
  expect_equal(calls, nrow(desc)); expect_equal(g$cost$calls, nrow(desc)); expect_equal(g$cost$tokens, 150 * nrow(desc))
  g2 <- synth_generate(cfg, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache"), chat = fake); expect_equal(g2$cost$calls, 0L); expect_equal(calls, nrow(desc))
  dd <- synth_dedup(cfg, p$root, g$examples)
  expect_equal(dd$counts$leakage_train, nrow(desc))                    # the train text, per class
  te2 <- as.data.table(arrow::read_parquet(file.path(p$root, "test.parquet")))                 # fixture v2: a train text is not always in test
  expect_equal(dd$counts$leakage_test, (1L + { nk <- function(x) proj_normalise_text(x, proj_text_locale(cfg)); nk(tr$company_activity[1]) %in% nk(c(te2$company_activity, te2$company_purpose)) }) * nrow(desc))   # the test-only text (+ the train text if test has it)
  expect_equal(dd$counts$kept, nrow(desc)); expect_false(any(grepl("sykkelreparasjon", dd$kept$text)))
  x <- synth_layer(cfg, g, dd); expect_false(x$review$usable)
  w <- layers_write_project(cfg, p$root, ct = ct, extra = list(synthetic = x)); expect_identical(w$synthetic$review$status, "pending")
  L2 <- L; L2$synthetic <- c(x, list(seen = TRUE))
  expect_error(layer_compose(cfg, list(rep = "max_over_codes", key = "default", layers = c("titles", "synthetic")), L2), "unusable until coder review")
  cfg2 <- cfg; cfg2$llm$external_allowed <- FALSE
  expect_error(synth_generate(cfg2, p$root, desc, n = 3L, cache_dir = file.path(p$root, "cache2"), chat = fake), "External LLM provider refused")
})

test_that("the Texts tab: cleaning steps, preview, the agnostic check, text layers and their inspection", {
  p <- fixture_project(); pth <- intake_save_config(c(p$cfg, list()), "fx", root = p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(texts_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en", user = function() "tester"), {
    session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "Cleaning"); expect_match(h, "Split compounds"); expect_match(h, "Classification-agnostic \\(checked\\)")
    expect_match(h, "No new LLM calls in this task")
    session$setInputs(preview = 1); session$flushReact(); expect_match(paste(output$page$html, collapse = ""), "<th>After</th>")
  })
})

test_that("the default text variant comes from the project config (no dataset literal); doc_enrich_v0.4 is agnostic and drops ancillary from the normalised text", {
  expect_identical(proj_default_text_variant(load_config(path = file.path(root, "config", "norway_nace.yml"), root = root)), "activity_purpose")
  expect_identical(proj_default_text_variant(load_config(path = file.path(root, "config", "esco_isco.yml"), root = root)), "primary_secondary")
  expect_identical(proj_default_text_variant(list(text = list(variants = list(a = list("primary"), b = list("primary", "secondary"))))), "a")
  expect_error(proj_default_text_variant(list(text = list())), "no text variant")
  h <- readLines(file.path(root, "scripts", "02_harness.R")); expect_false(any(grepl('getflag\\("text-variant", "activity_purpose"\\)', h)))
  p <- fixture_project(); v4 <- prompt_read(root, "doc_enrich_v0.4"); expect_true(prompt_check_agnostic(p$cfg, v4)$ok)
  expect_match(v4, "do not repeat those here", fixed = TRUE)
})

test_that("split vocabulary: the vectorised tokenizer equals the per-document version; the stored table is used only for the same model and gives the same result", {
  p <- fixture_project(); cfg <- p$cfg; cfg$.root <- p$root
  tc <- layer_train_core(cfg, p$root); m <- compound_fit(cfg, tc$docs$text, min_freq = 1L)
  loc <- proj_text_locale(cfg); tk <- txt_tokenizer(loc); s <- proj_stemmer(cfg)
  old <- function(x) lapply(tk(txt_lower(x, loc)), function(w) { p2 <- compound_split_tokens(m, w); SnowballC::wordStem(p2, language = s) })
  x <- c(tc$docs$text[1:50], "", "Utviklingav programvareutvikling 2024", NA_character_)
  expect_identical(.stem_split_tok(cfg, m)(x[!is.na(x)]), old(x[!is.na(x)]))
  # Apply cleaning stores model + split vocabulary; the rung's model uses it when the hash matches
  r <- prep_apply_project(cfg, p$root, c("lowercase", "compound_split", "stem"))
  expect_true(file.exists(file.path(prep_dir(cfg, p$root), "split_vocab.parquet"))); expect_gt(r$split_vocab$words, 0L)
  expect_identical(r$split_vocab$model_hash, r$compound$model_hash); expect_true(all(c("preprocess.R") %in% r$split_vocab$declares$files))
  a <- compound_model_for(cfg, p$root, tc$docs$text); expect_identical(a$split_table, "stored")
  b <- compound_model_for(cfg, p$root, tc$docs$text[-1]); expect_match(b$split_table, "stored model differs")
  w <- unique(unlist(tk(txt_lower(tc$docs$text, loc)))); w <- w[grepl("^\\p{L}+$", w, perl = TRUE)]
  fresh <- compound_fit(cfg, tc$docs$text); expect_identical(unname(compound_split_vec(fresh, w)), unname(a$cache[w]))
  r1 <- run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root, promote = "fixture test")
  unlink(file.path(prep_dir(cfg, p$root), "split_vocab.parquet"))
  r2 <- run_benchmark(p$cfg, method_id = "M1_stem_split_maxcode", mode = "full", root = p$root, promote = "fixture test")
  expect_identical(arrow::read_parquet(file.path(r1$run_dir, "predictions_full.parquet")), arrow::read_parquet(file.path(r2$run_dir, "predictions_full.parquet")))
})
