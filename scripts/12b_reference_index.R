#!/usr/bin/env Rscript
# scripts/12b_reference_index.R -- build the reference index of a project (task 12 part C): the labelled TRAIN-split
# units as a stored preprocessing artefact (data/processed/<project>/prep/reference_index.rds + .json with declares and
# the hash of the train units). The coding card reads it and never builds it; a changed unit table makes it stale.
#   Rscript scripts/12b_reference_index.R --config config/norway_nace.yml
#   Rscript scripts/12b_reference_index.R --config ... --sample 10000   (a speed check on the first n train units, in
#                                                                       memory only: a sample index is never stored)
# No LLM call; test labels never enter it.
args <- commandArgs(trailingOnly = TRUE)
opt <- function(k, d = NULL) { i <- match(k, args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- normalizePath(".", mustWork = TRUE)
source(file.path(root, "R", "load_engine.R")); suppressWarnings(load_engine(root))
cfg <- load_config(path = opt("--config", "config/norway_nace.yml"), root = root)
if (!is.null(opt("--sample"))) {
  n <- as.integer(opt("--sample")); t0 <- Sys.time(); inp <- .reference_inputs(cfg, root); inp$units <- utils::head(inp$units, n)
  ix <- reference_index(cfg, root, inp); cat(sprintf("sample reference index (not stored): %d units, %d terms, %.1f s\n", nrow(ix$units), ncol(ix$M), as.numeric(difftime(Sys.time(), t0, units = "secs"))))
  quit(save = "no")
}
m <- reference_index_build(cfg, root)
cat(sprintf("reference index (%s): %d train units, %d terms, %.1f s, from %s\nhash %s\n", project_name(cfg), m$units, m$vocabulary, m$seconds, m$from, m$hash))
