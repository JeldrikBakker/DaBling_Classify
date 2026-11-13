# Extracted from test-export.R:49

# prequel ----------------------------------------------------------------------
suppressMessages({library(testthat); library(data.table)})
root <- normalizePath(file.path(getwd(), "..", ".."), mustWork = FALSE)
if (!file.exists(file.path(root, "renv.lock"))) root <- getwd()
source(file.path(root, "R", "load_engine.R"))
suppressWarnings(load_engine(root))
P <- fixture_project()
DF <- design_save(design_new(P$cfg, P$root, "exp", "majority\nlogreg\nlogreg + fastText -> stack"), P$cfg, P$root)
RUN <- suppressWarnings(suppressMessages(design_run(P$cfg, P$root, DF, sample_n = NULL)))

# test -------------------------------------------------------------------------
Q <- fixture_project()
Q$cfg$project$name <- "second_fixture"
Q$cfg$project$evidence <- "smoke test"
rows <- "majority\nlogreg\nfastText"
for (x in list(P, Q)) { f <- design_save(design_new(x$cfg, x$root, "mp", rows), x$cfg, x$root); suppressWarnings(suppressMessages(design_run(x$cfg, x$root, f, sample_n = NULL))) }
file.copy(file.path(Q$root, "runs", "design", "second_fixture"), file.path(P$root, "runs", "design"), recursive = TRUE)
dir.create(file.path(P$root, "experiments", "second_fixture"), recursive = TRUE, showWarnings = FALSE)
file.copy(list.files(file.path(Q$root, "experiments", "second_fixture"), full.names = TRUE), file.path(P$root, "experiments", "second_fixture"))
mp <- results_multiproject(list(P$cfg, Q$cfg), P$root, "mp")
expect_equal(mp$N, 2L)
expect_equal(mp$k, 3L)
expect_equal(mp$cd, 2.343 * sqrt(3 * 4 / (6 * 2)))
expect_match(mp$warning, "little power")
expect_setequal(mp$projects$evidence, c("benchmark", "smoke test"))
per <- mp$per
for (pj in unique(per$project)) { x <- per[project == pj]
    expect_equal(x[canonical == design_parse_row("majority")$canonical]$scaled, 0); expect_equal(max(x$scaled), 1); expect_equal(sort(x$rank), c(1, 2, 3)) }
