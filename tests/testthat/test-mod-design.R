# Task 13 part D4: the Design tab (R/mod_design.R). The text field parses live into chips (learns on train = orange edge,
# LLM = teal edge), errors are explained, a preset fills the field and an edit makes it "My design (unsaved)", "Save as
# preset" writes a versioned preset file, the builder inserts like design_builder_insert() and every builder token parses
# like typed text, the cost box shows only MEASURED times ("not measured" otherwise), Run saves the design BEFORE the job
# and runs it on dev as the one background job, the lockbox counter is shown, every UI string is an i18n key.
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
P <- fixture_project()
html <- function(x) paste(as.character(x$html %||% x), collapse = "")

test_that("the page has the mockup's parts and every builder button inserts a token that parses like typed text", {
  h <- as.character(design_ui("design"))
  for (k in c("design.h_design", "design.preset", "design.save_preset", "design.builder_hint", "design.h_search", "design.search", "design.h_will_run", "design.run"))
    expect_true(grepl(i18n(k, lang = "en"), h, fixed = TRUE), info = k)
  expect_match(h, "wbDesignAdd(&#39;design-dsl&#39;, &quot;-&gt;&quot;)", fixed = TRUE); expect_match(h, "id=\"design-dsl\"", fixed = TRUE)
  expect_match(paste(vapply(wb_head()$children, as.character, ""), collapse = ""), "workbench/design.js", fixed = TRUE)
  expect_identical(DESIGN_BUILDER_UI$token[DESIGN_BUILDER_UI$label == "reranker"], "rerank(llm)")
  expect_true(all(DESIGN_BUILDER_UI$token %in% DESIGN_BUILDER))          # the mockup's buttons are grammar tokens
  # the builder's insertion (the JS follows design_builder_insert): a row built by clicking parses like the typed row
  t <- ""; for (tok in c("stemming", "->", "tf-idf(max over codes)")) t <- design_builder_insert(t, tok)$text
  expect_identical(design_parse_row(t)$canonical, design_parse_row("stemming -> tf-idf(max over codes)")$canonical)
  x <- design_builder_insert("logreg\nfastText", "+", cursor = 6L); expect_identical(x$text, "logreg +\nfastText"); expect_identical(x$cursor, 8L)
  js <- readLines(file.path(root, "inst", "www", "design.js")); expect_true(any(grepl("/[\\n ]$/", js, fixed = TRUE)))   # the same spacing rule
})

test_that("live parsing: chips per row with the train / LLM edges, explained errors, the resolved method and 'not measured'", {
  ac <- shiny::reactiveVal(P$cfg)
  shiny::testServer(design_server, args = list(root = P$root, active_cfg = ac, lang = function() "en"), {
    session$setInputs(dsl = "majority\nlogreg\nlogreg + fastText -> vote\nfoo -> logreg", objective = "top1", sample = 1000, name = "t1", llm_calls = 0, llm_tokens = 0)
    session$elapse(500); h <- html(output$parsed)
    expect_match(h, "class=\"chip learn\"[^>]*>logreg"); expect_match(h, "class=\"plus\""); expect_match(h, "class=\"arrow\"")
    expect_match(h, "= M0a_majority"); expect_match(h, "composed pipeline"); expect_match(h, "not measured")
    expect_match(h, "unknown building block 'foo'", fixed = TRUE); expect_match(h, "4 rows")
    session$setInputs(dsl = "logreg -> RAG (top 10)"); session$elapse(500); h <- html(output$parsed)
    expect_match(h, "information policy &#39;research&#39;|information policy 'research'")    # the policy explains why RAG is refused
    c <- html(output$cost); expect_match(c, "estimated on dev")
    expect_match(html(output$lockbox), "Test set used: [0-9]+")
  })
})

test_that("the cost box uses measured times only: a measured row is shown, an unmeasured one is not counted", {
  d <- file.path(P$root, "runs", "dev", "20990101_000000_aaaaaa"); dir.create(d, recursive = TRUE)
  yaml::write_yaml(list(project = list(name = P$cfg$project$name %||% "project")), file.path(d, "config.yml")); writeLines(c("logreg"), file.path(d, "rows.txt"))
  jsonlite::write_json(list(row01 = list(list(stage = 1, block = "logreg", method = "M0b_tfidf_logreg", role = "first", docs = 1000, fit_s = 30, predict_s = 2))), file.path(d, "stages.json"), auto_unbox = TRUE)
  ix <- design_time_index(P$cfg, P$root); expect_equal(nrow(ix), 1L)
  k <- design_cost(design_parse("logreg\nfastText\nlogreg + logreg -> vote")$rows, 2000, ix, P$cfg)
  expect_equal(k$seconds[1], 30 + 2 * 2); expect_identical(k$source[1], "row")            # fit + predict scaled to 2,000 records
  expect_true(is.na(k$seconds[2])); expect_identical(k$source[2], "not measured")          # never filled in
  expect_true(is.na(k$seconds[3]))                                                         # 'vote' was never measured
  unlink(d, recursive = TRUE)
})

test_that("presets fill the field, an edit makes it 'My design (unsaved)', Save as preset writes a versioned file", {
  ac <- shiny::reactiveVal(P$cfg)
  shiny::testServer(design_server, args = list(root = P$root, active_cfg = ac, lang = function() "en"), {
    session$setInputs(preset = "ladder", dsl = design_preset("ladder"), name = "mypre", objective = "top1", sample = 1000, llm_calls = 0, llm_tokens = 0)
    session$elapse(500)
    session$setInputs(dsl = "majority\nlogreg"); session$elapse(500)               # an edit
    session$setInputs(save_preset = 1)
    f <- list.files(file.path(design_dir(P$cfg, P$root), "presets"), pattern = "^mypre_v1\\.yml$", full.names = TRUE); expect_length(f, 1L)
    expect_identical(design_preset("mypre", P$root, P$cfg), "majority\nlogreg")
    expect_true("mypre" %in% design_preset_choices(P$cfg, P$root, "en"))
  })
})

test_that("Run saves the design before the job, then runs it on dev as the one background job", {
  ac <- shiny::reactiveVal(P$cfg); job <- do.call(shiny::reactiveValues, as.list(job_new()))
  shiny::testServer(design_server, args = list(root = P$root, job = job, active_cfg = ac, lang = function() "en"), {
    session$setInputs(dsl = "majority\nlogreg", name = "guirun", objective = "top1", sample = 50, llm_calls = 0, llm_tokens = 0)
    session$elapse(500); session$setInputs(run = 1)
    f <- list.files(design_dir(P$cfg, P$root), pattern = "^guirun_v1\\.yml$", full.names = TRUE); expect_length(f, 1L)   # saved first
    expect_identical(design_load(f)$text, "majority\nlogreg")
    expect_identical(job$owner, "design"); expect_true(job_busy(job))
    t0 <- Sys.time(); while (job_busy(job) && difftime(Sys.time(), t0, units = "secs") < 240) { job_poll(job, P$root); Sys.sleep(0.5) }
    job_poll(job, P$root); expect_identical(job$state, "finished", info = paste(utils::tail(job$logs$design, 15), collapse = "\n"))
    s <- Sys.glob(file.path(P$root, "runs", "design", "*", "guirun_v1", "*", "summary.json")); expect_length(s, 1L)
    expect_equal(length(jsonlite::read_json(s)$table), 2L)
    session$elapse(1500); expect_match(html(output$cost), "Done")
    # an invalid design is neither saved nor run
    session$setInputs(dsl = "foo", name = "guibad", run = 2)
    expect_length(list.files(design_dir(P$cfg, P$root), pattern = "^guibad"), 0L)
  })
})

test_that("every design.* key exists in en, nl and de with the same placeholders", {
  rd <- function(l) jsonlite::read_json(file.path(root, "inst", "i18n", paste0(l, ".json")))$design
  en <- rd("en"); for (l in c("nl", "de")) { x <- rd(l); expect_setequal(names(x), names(en))
    for (k in names(en)) expect_identical(regmatches(x[[k]], gregexpr("%s", x[[k]], fixed = TRUE))[[1]], regmatches(en[[k]], gregexpr("%s", en[[k]], fixed = TRUE))[[1]], info = paste(l, k)) }
})
