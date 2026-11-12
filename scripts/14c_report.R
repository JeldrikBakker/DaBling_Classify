# scripts/14c_report.R -- the design report (task 14 part C; spec 5D): HTML, PDF (through Typst) and Word, from a design run.
#   Rscript scripts/14c_report.R --config config/norway_nace.yml --design <name>_v<n> [--run <run folder>] [--rows 1,3] [--formats html,pdf,docx]
# Without --run the design's latest run is used. Output: reports/out/<project>_<design>_<run>.<ext>. Every figure comes from
# R/results.R and R/aggregate.R (the screen's functions); only promoted rows carry the stamp "validated". 0 LLM calls.
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
run <- flag("run") %||% { ds <- results_designs(cfg, root); k <- flag("design") %||% stop("--design <name>_v<n> or --run is required", call. = FALSE)
  x <- ds[design_key == k]; if (!nrow(x)) stop("no run of design ", k, call. = FALSE); x$latest_run }
rows <- if (!is.null(flag("rows"))) as.integer(strsplit(flag("rows"), ",")[[1]]) else NULL
f <- render_design_report(cfg, root, run, rows, formats = strsplit(flag("formats", "html,pdf,docx"), ",")[[1]], quiet = !"--verbose" %in% args)
cat("report:", f, sep = "\n")
