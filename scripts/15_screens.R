# scripts/15_screens.R -- task 15 part A: a project through the five screens by script (R/screens_cli.R), with no code
# change per project. Runs in a TEMPORARY COPY of the project (its config, its data files; no splits, layers, labels,
# designs or runs), so the real project's labels, designs and lockbox log are untouched; the copy is deleted at the end
# (--keep keeps it). Token budget 0: no LLM step is run.
#
#   Rscript scripts/15_screens.R --config config/esco_isco.yml [--through 5] [--sample 10000] [--keep] [--population]
#
# --population (task 15 part A2): after screen 5, the unlabelled population path in the copy (R/screens_cli.R,
# screens_population_e2e: score -> audit -> coding -> pools -> two rounds); a project without a population file gets the
# test file without labels as the copy's population (a pipeline test, never a quality figure).
#
# Screen 3 needs a score source for the audit batch: a --regression run of M2a_full_maxcode in the copy (a method with a
# reference run; scope "regression", not counted). Its labels come from a SCRIPT CODER ("script_e2e", added to the copy's
# coders only): the label is copied from the data's truth -- a PIPELINE TEST, never a quality figure (reviewer, task 15
# plan, answer 3). Screen 5 promotes the first row in the copy and exports it for production (the copy's lockbox log; not
# the real one: task 14b validated the real ESCO export).
# A project that cannot go on (e.g. esco_none.yml: no classification) stops at that screen with the engine's reason;
# the exit status is then 3 and the last line says "STOPPED at screen <n>: <reason>".
suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
cfg_file <- flag("config"); if (is.null(cfg_file)) stop("--config is required", call. = FALSE)
through <- as.integer(flag("through", "5")); sample_n <- as.integer(flag("sample", "10000")); keep <- "--keep" %in% args
res <- screens_e2e(cfg_file, getwd(), through = through, sample_n = sample_n, keep = keep, log = function(...) cat(sprintf(...), "\n", sep = ""), population = "--population" %in% args)
if (!is.null(res$stopped)) { cat(sprintf("STOPPED at screen %d: %s\n", res$stopped$screen, res$stopped$reason)); quit(save = "no", status = 3L) }
cat(sprintf("DONE: screens 1-%d%s\n", through, if (keep) paste(" | copy kept:", res$root) else " | copy deleted"))
