# Offline test for M1 (TF-IDF cosine): proves the two CLAUDE.md fixes --
# deterministic scores, and a vocabulary fitted without any evaluation documents.
suppressMessages({library(arrow); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
for (f in c("text_locale", "project", "doc_text", "contract", "registry", "layers", "method_tfidf_cosine"))
  source(file.path(root, "R", paste0(f, ".R")))

setup_m1 <- function() {
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, div2 := substr(nace_21_code, 1, 2)]
  all[, text := build_document_text_vec(company_activity, company_purpose)]
  ct <- unique(all[, .(code = div2, text_nb = nace_21_name_nb,
                       text_en = fifelse(is.na(nace_21_name_en), "", nace_21_name_en))])
  ct <- ct[, .(text_nb = paste(unique(text_nb), collapse = "; "),
               text_en = paste(unique(text_en), collapse = "; ")), by = code]
  # the class-text variant keys / stemmer / stopwords the cosine methods now read from config
  cfg <- list(.valid_div = ct$code, m1 = list(max_terms = 5000),
    classification = list(source = "from_data", from_data = list(code_col = "nace_21_code",
      title_variants = list(list(key = "nb", title_col = "nace_21_name_nb"),
                            list(key = "en", title_col = "nace_21_name_en")))),
    language = list(code = "nb", stemmer = list(snowball = "norwegian"), stopwords = "no",
                    stopwords_by_variant = list(nb = "no", en = "en")))
  # task 11: the rungs compose their class texts from (seen) layers; the fixture's code titles as a titles layer per key
  cc <- unique(all[, .(code = nace_21_code, div = substr(nace_21_code, 1, 2), text_nb = nace_21_name_nb,
                       text_en = fifelse(is.na(nace_21_name_en), "", nace_21_name_en))])
  cfg$.layers <- lapply(setNames(c("nb", "en"), paste0("titles.", c("nb", "en"))), function(k)
    list(kind = "titles", key = k, seen = TRUE, content = data.table(code = cc$code, div = cc$div, text = cc[[paste0("text_", k)]])))
  list(train = all[split == "train"], test = all[split == "test"], ct = ct, cfg = cfg)
}

test_that("M1 scores are deterministic and the contract holds", {
  e <- setup_m1()
  m <- get_method("M1_nb")
  model <- m$fit(e$train[, .(doc_id = orgnr, text)], NULL, e$ct, e$cfg)
  docs <- e$test[, .(doc_id = orgnr, text)]
  p1 <- m$predict(model, docs, top_k = 5L)
  p2 <- m$predict(model, docs, top_k = 5L)
  expect_equal(p1, p2)                                  # identical scores on re-scoring
  expect_true(validate_contract(p1, valid_codes = model$class_codes))
})

test_that("vocabulary is fitted without evaluation documents", {
  e <- setup_m1()
  m <- get_method("M1_nb")
  model <- m$fit(e$train[, .(doc_id = orgnr, text)], NULL, e$ct, e$cfg)
  v0 <- model$vocab_size
  # scoring dev/test documents must not change the (stored) vocabulary
  invisible(m$predict(model, e$test[, .(doc_id = orgnr, text)], top_k = 5L))
  expect_equal(model$vocab_size, v0)
  # a document whose only token never appeared in train or class text is out-of-vocabulary
  # -> zero cosine -> NA prediction (proving unseen eval tokens are not in the vocabulary).
  # Scored alongside a normal doc so the DTM keeps both rows.
  batch <- data.table(doc_id = c("REAL", "ZZZ"),
                      text = c(e$ct$text_nb[1], "zqxwvleakagetoken"))  # a class title is in-vocab
  pr <- m$predict(model, batch, top_k = 5L)
  expect_true(is.na(pr[doc_id == "ZZZ", code][1]))     # OOV doc -> no prediction
  expect_false(is.na(pr[doc_id == "REAL", code][1]))   # in-vocab doc -> a prediction
})

test_that("M1_nb_maxcode scores divisions via max over 5-digit code titles", {
  e <- setup_m1()
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, div := substr(nace_21_code, 1, 2)]
  cc <- unique(all[, .(code = nace_21_code, div,
                       text_nb = nace_21_name_nb,
                       text_en = fifelse(is.na(nace_21_name_en), "", nace_21_name_en))])
  cfg <- e$cfg; cfg$.class_codes <- cc
  m <- get_method("M1_nb_maxcode")
  model <- m$fit(e$train[, .(doc_id = orgnr, text)], NULL, e$ct, cfg)
  docs <- e$test[, .(doc_id = orgnr, text)]
  p1 <- m$predict(model, docs, top_k = 5L)
  p2 <- m$predict(model, docs, top_k = 5L)
  expect_equal(p1, p2)                                        # deterministic
  expect_true(validate_contract(p1, valid_codes = e$cfg$.valid_div))
  # predicted codes are 2-digit divisions drawn only from the valid set
  expect_true(all(na.omit(p1$code) %in% e$cfg$.valid_div))
})

test_that("M1_stem_maxcode lower-cases + stems, matching case/number variants", {
  e <- setup_m1()
  all <- as.data.table(read_parquet(file.path(root, "tests", "fixtures", "mini_nace.parquet")))
  all[, div := substr(nace_21_code, 1, 2)]
  cc <- unique(all[, .(code = nace_21_code, div,
                       text_nb = nace_21_name_nb,
                       text_en = fifelse(is.na(nace_21_name_en), "", nace_21_name_en))])
  cfg <- e$cfg; cfg$.class_codes <- cc
  m <- get_method("M1_stem_maxcode")
  model <- m$fit(e$train[, .(doc_id = orgnr, text)], NULL, e$ct, cfg)
  docs <- e$test[, .(doc_id = orgnr, text)]
  expect_equal(m$predict(model, docs, top_k = 5L), m$predict(model, docs, top_k = 5L))  # deterministic
  # an UPPER-CASE query word that appears lower-case in a code title still matches, which the
  # case-sensitive M1_nb_maxcode would miss -- this is exactly the "Holdingselskap." fix.
  ttl <- cc$text_nb[!is.na(cc$text_nb) & nzchar(cc$text_nb)][1]
  w1  <- unlist(strsplit(ttl, "\\s+"))[1]
  q   <- data.table(doc_id = "Q", text = toupper(w1))               # upper-case single title word
  expect_true(!is.na(m$predict(model, q, top_k = 3L)[rank == 1L, code]))       # stem finds it
})
