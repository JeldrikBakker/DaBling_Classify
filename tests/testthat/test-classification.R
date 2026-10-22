# Task 10 part C: the classification skeleton (from data, file, Klass snapshot, none), label validation against it,
# the sample-classes table, and the extra description sources (notes, keywords, documents split per code) with their
# coverage. Offline: the Klass source reads a stored snapshot; nothing is fetched.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))

fx <- function() { p <- fixture_project(); p$cfg$project <- list(name = "fx"); p$cfg$classification$level_names <- list("division", "group"); p }

test_that("from the data: two levels (target + fine code) with titles; labels validate; not-a-class marked", {
  p <- fx(); sk <- skeleton_build(p$cfg, p$root)
  expect_identical(sk$levels$name, c("division", "group"))
  tr <- arrow::read_parquet(file.path(p$root, "train.parquet"))
  expect_equal(sk$levels$n[2], length(unique(tr$nace_21_code)))
  expect_true(all(sk$codes[level == 2, parent] %in% sk$codes[level == 1, code]))
  expect_false(anyNA(sk$codes[level == 2, title_nb]))
  cn <- classification_label_counts(p$cfg, p$root)
  expect_equal(cn[, sum(n)], nrow(tr) + nrow(arrow::read_parquet(file.path(p$root, "test.parquet"))))
  v <- classification_validate(p$cfg, sk, cn)
  expect_true(v$checked); expect_equal(nrow(v$unknown), 0L); expect_false(v$level_mix)
  tb <- classification_class_table(p$cfg, sk, cn)
  expect_false(is.unsorted(-tb$records)); expect_true(all(tb$n_codes >= 1L))
})

test_that("from a file (code, title, parent): levels follow the parent chain; unknown labels and missing titles are reported", {
  p <- fx(); f <- file.path(p$root, "classes.csv")
  utils::write.csv(data.frame(code = c("A", "01", "01.1", "01.2", "02"), title = c("Primary", "Crops", "Cereals", "", "Forestry"),
                              parent = c("", "A", "01", "01", "A")), f, row.names = FALSE)
  cfg <- p$cfg; cfg$classification <- list(source = "file", file = list(path = "classes.csv", code_col = "code", parent_col = "parent",
                                                                            title_variants = list(list(key = "nb", title_col = "title"))))
  expect_silent(validate_project(cfg))
  sk <- skeleton_build(cfg, p$root); expect_identical(sk$levels$n, c(1L, 2L, 2L)); expect_identical(sk$levels$name, paste("level", 1:3))
  counts <- data.table(code = c("01.1", "01.2", "99.9", "00"), n = c(10, 5, 3, 2), role = "train")
  v <- classification_validate(cfg, sk, counts)
  expect_identical(v$unknown$code, "99.9"); expect_identical(v$no_title, "01.2"); expect_identical(v$not_a_class$code, "00")
})

test_that("from the Klass API: the stored snapshot gives the five NACE levels; without a snapshot it says so; RAMON is a stub", {
  snap <- file.path(root, "data", "raw", "klass", "sn2025_v3218_nb.json"); skip_if_not(file.exists(snap), "Klass snapshot not present")
  p <- fx(); cfg <- p$cfg
  cfg$classification <- list(source = "api", api = list(provider = "klass", snapshot = snap), level_names = list("section", "division", "group", "class", "subclass"))
  sk <- skeleton_build(cfg, p$root); expect_identical(sk$levels$n, c(22L, 87L, 287L, 651L, 738L))
  expect_identical(sk$codes[code == "01.1", parent], "01")
  cfg$classification$api$snapshot <- "nowhere.json"; expect_error(skeleton_build(cfg, p$root), "no Klass snapshot")
  cfg$classification$api$provider <- "ramon"; expect_error(skeleton_build(cfg, p$root), "not implemented")
  cfg$classification <- list(source = "none"); expect_equal(nrow(skeleton_build(cfg, p$root)$codes), 0L)
})

test_that("description sources: notes (includes/excludes), keywords, documents (txt, docx) split per code, coverage recorded", {
  p <- fx(); sk <- skeleton_build(p$cfg, p$root); codes <- sk$codes[level == 2, code][1:3]; d <- p$root
  utils::write.csv(data.frame(code = codes, includes = c("a", "b", "c"), excludes = c("not x", "", "not z")), file.path(d, "notes.csv"), row.names = FALSE)
  n <- description_parse(file.path(d, "notes.csv"), "notes", sk)
  expect_identical(sort(unique(n$part)), c("excludes", "includes")); expect_equal(nrow(n[part == "excludes"]), 2L)
  utils::write.csv(data.frame(code = codes[c(1, 1, 2)], keyword = c("k1", "k2", "k3")), file.path(d, "kw.csv"), row.names = FALSE)
  k <- description_parse(file.path(d, "kw.csv"), "keywords", sk); expect_equal(nrow(k), 3L)
  doc <- c("Introduction to the handbook.", "", paste(codes[1], "First class heading"), "It covers apples.", "", "Not this class: see", codes[2], "",
           paste(codes[2], "Second class"), "Pears.", "")
  writeLines(doc, file.path(d, "hb.txt"))
  dd <- description_parse(file.path(d, "hb.txt"), "document", sk)
  expect_identical(dd$code, codes[1:2]); expect_match(dd$text[1], "apples"); expect_match(dd$text[1], "see")   # a mention is not a heading
  expect_false(grepl("Introduction", paste(dd$text, collapse = " ")))
  # a minimal docx (zip with word/document.xml)
  x <- file.path(tempfile("docx")); dir.create(file.path(x, "word"), recursive = TRUE)
  writeLines(sprintf('<w:document><w:body><w:p><w:r><w:t>%s Heading</w:t></w:r></w:p><w:p><w:r><w:t>Body text</w:t></w:r></w:p></w:body></w:document>', codes[3]),
             file.path(x, "word", "document.xml"))
  old <- setwd(x); utils::zip(file.path(d, "hb.docx"), "word/document.xml", flags = "-q"); setwd(old)
  dx <- description_parse(file.path(d, "hb.docx"), "document", sk); expect_identical(dx$code, codes[3]); expect_match(dx$text, "Body text")
  cfg <- description_add(p$cfg, "hb.txt", "document", p$root, sk)
  e <- cfg$classification$descriptions[[1]]
  expect_equal(nchar(e$sha256), 64L); expect_equal(e$coverage$covered, 2L); expect_equal(e$coverage$total, nrow(sk$codes))
  expect_true(file.exists(file.path(p$root, e$passages))); expect_silent(validate_project(c(cfg, list())))
  expect_null(description_remove(cfg, 1)$classification$descriptions)
  if (!requireNamespace("pdftools", quietly = TRUE)) { writeLines("x", file.path(d, "a.pdf"))
    expect_error(description_parse(file.path(d, "a.pdf"), "document", sk), "pdftools") }
})

test_that("the Klass notes as a description source cover the register's codes (Norwegian data)", {
  snap <- file.path(root, "data", "raw", "klass", "sn2025_v3218_nb.json")
  cfg <- load_config(path = file.path(root, "config", "norway_nace.yml"), root = root)
  skip_if_not(file.exists(snap) && file.exists(proj_path(root, cfg$paths$train)), "Norwegian data or Klass snapshot not present")
  sk <- skeleton_build(cfg, root); expect_identical(sk$levels$n, c(87L, 623L))
  cv <- description_coverage(description_parse(snap, "notes", sk), sk)
  expect_equal(cv$by_level[name == "group", covered], 622L)        # one register code has no notes in SN2025
  v <- classification_validate(cfg, sk, classification_label_counts(cfg, root)); expect_identical(v$not_a_class$code, "00.00")
})

test_that("the Data screen shows the classification block and saves a source change", {
  p <- fx(); cfg <- p$cfg; cfg$files <- NULL; pth <- intake_save_config(c(cfg, list()), "fx", root = p$root)
  ac <- shiny::reactiveVal(load_config(path = pth, root = p$root))
  shiny::testServer(data_server, args = list(root = p$root, job = NULL, active_cfg = ac, lang = function() "en"), {
    session$flushReact(); h <- paste(output$page$html, collapse = "")
    expect_match(h, "Classification"); expect_match(h, "Levels found: division"); expect_match(h, "Extra descriptions of the classes")
    expect_match(h, "show all")
    session$setInputs(cls_source = list(i = 0, v = "none", n = 1)); session$flushReact()
    expect_identical(load_config(path = pth, root = p$root)$classification$source, "none")
  })
})

test_that("a Klass snapshot as optional title source fills only the titles the data lacks", {
  snap <- file.path(root, "data", "raw", "klass", "sn2025_v3218_nb.json"); skip_if_not(file.exists(snap), "Klass snapshot not present")
  p <- fx(); cfg <- p$cfg; sk0 <- skeleton_build(cfg, p$root)
  cfg$classification$from_data$title_snapshot <- list(path = snap, key = "nb"); sk <- skeleton_build(cfg, p$root)
  expect_identical(sk$codes[level == 2, title_nb], sk0$codes[level == 2, title_nb])          # titles from the data untouched
  expect_true(all(sk$codes[level == 1 & code %in% c("01", "47"), title_source] == "klass snapshot"))
  expect_false(anyNA(sk$codes[level == 1 & code != "00", title_nb]))
  expect_true(all(sk$codes[level == 2, title_source] == "data"))
})
