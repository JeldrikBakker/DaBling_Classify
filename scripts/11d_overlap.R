# scripts/11d_overlap.R -- the overlap matrix of a layer and the pre-declared resolutions (task 11 part C). No LLM calls.
#
#   Rscript scripts/11d_overlap.R --config config/norway_nace.yml --layer llm_keywords [--save drop_shared,downweight_shared] [--by name]
#
# Prints the matrix summary (shared words, top terms); with --save stores the named rules as resolutions of the layer's
# latest seen version (drop_shared: every word in >= 2 classes dropped from this layer; downweight_shared: factor 1/n_classes).

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root); id <- flag("layer", "llm_keywords")
vs <- Filter(function(m) isTRUE(m$inspection$seen), layer_versions(cfg, root, id))
if (!length(vs)) stop("no seen version of layer '", id, "'")
v <- vs[[length(vs)]]$version; x <- layer_load_stored(cfg, root, id, v)
ov <- overlap_matrix(cfg, x)
cat(sprintf("%s v%s: %d words, %d shared by >= 2 classes; words in >= 5 / >= 10 classes: %d / %d\n", id, v, nrow(ov), ov[n_classes >= 2, .N], ov[n_classes >= 5, .N], ov[n_classes >= 10, .N]))
print(head(ov[, .(term, n_classes, classes = substr(classes, 1, 60))], 15))
for (nm in strsplit(flag("save", ""), ",")[[1]]) {
  r <- resolution_save(cfg, root, id, v, nm, resolution_rule(ov, nm), rule = paste(nm, "(pre-declared, task 11 part C)"), by = flag("by", "task 11 part C"))
  cat(sprintf("saved %s v%s/%s: %s\n", id, v, nm, paste(names(r$counts), unlist(r$counts), collapse = ", ")))
}
