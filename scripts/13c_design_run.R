# scripts/13c_design_run.R -- run a DESIGN (task 13 part D1).
#
# On dev (the default; v2 rule 5: explore on dev):
#   Rscript scripts/13c_design_run.R --config config/norway_nace.yml --design experiments/<project>/<name>_v<n>.yml [--sample 10000] [--rows 1,3]
#   Rscript scripts/13c_design_run.R --config ... --preset deliverable [--name nor_deliverable] [--objective top1] [--policy research]
#        (a preset is saved as a design first -- a design runs only after it is saved -- then run)
#   LLM rows: --llm-calls N --llm-tokens T (the design's constraints, saved with it), --provider openai --model gpt-4o-mini --top-logprobs 5
# One design row on the LOCKED TEST SET, through the harness core (the acceptance path of the regression gate):
#   Rscript scripts/13c_design_run.R --config ... --row "<design row>" --full --regression     (a gate regression)
#   Rscript scripts/13c_design_run.R --config ... --row "<design row>" --full --promote "<reason>" (a promotion, counted)
#   The row must resolve to a registered method (a baseline or a ladder rung); a composed row reaches the test set only
#   through a promotion of a design run (part D / screen 5), not here. fastText is fitted with thread = 1 (part D rule).
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
invisible(plugins_load(getwd()))      # part D3: user-added methods in methods/ (validated on the fixture, cached by file hash)
cfg$m3 <- modifyList(cfg$m3 %||% list(), list(thread = as.integer(flag("m3-thread", "1"))))
if ("--keep-model" %in% args) cfg$.keep_model <- TRUE      # part D1 rule: otherwise the fastText model is deleted after the predictions

if (!is.null(flag("row"))) {                                                   # one resolved row on the test set (gate / promotion)
  if (!"--full" %in% args) stop("--row runs a design row on the locked test set: add --full with --regression or --promote \"<reason>\"; explore on dev with --design", call. = FALSE)
  r <- design_parse_row(flag("row"), flag("policy", cfg$policy$information %||% "research"))
  if (!r$ok) stop("DESIGN: ", paste(r$errors, collapse = "; "), call. = FALSE)
  m <- design_resolve_row(r, cfg)
  if (is.na(m)) stop(sprintf("DESIGN: '%s' does not resolve to a registered method; a composed row reaches the test set only through the promotion of a design run", r$text), call. = FALSE)
  cat(sprintf("design row '%s' = %s (canonical: %s)\n", r$text, m, r$canonical))
  run_benchmark(cfg, method_id = m, mode = "full", root = root, regression = "--regression" %in% args, promote = flag("promote"))
  quit(status = 0)
}

objective <- flag("objective", "top1"); policy <- flag("policy", cfg$policy$information %||% "research")
if (!is.null(flag("provider"))) cfg$llm <- modifyList(cfg$llm %||% list(), list(provider = flag("provider"), model = flag("model", "gpt-4o-mini"), max_tokens = 200L, seed = 1L,
                                                                               logprobs = TRUE, top_logprobs = as.integer(flag("top-logprobs", "5"))))
path <- flag("design")
if (is.null(path)) {
  pr <- flag("preset") %||% stop("--design <file> or --preset <name> is required", call. = FALSE)
  d <- design_new(cfg, root, flag("name", paste0(pr, "_preset")), design_preset(pr, root, cfg), objective = objective, policy = policy,
                  constraints = list(llm_calls = as.numeric(flag("llm-calls", "0")), llm_tokens = as.numeric(flag("llm-tokens", "0"))))
  if (!d$ok) stop("DESIGN: ", paste(d$errors, collapse = "\n"), call. = FALSE)
  for (a in d$ablation) cat("ablation warning:", a$message, "\n")
  path <- design_save(d, cfg, root); cat("design saved before the run:", path, "\n")
}
rows <- if (!is.null(flag("rows"))) as.integer(strsplit(flag("rows"), ",")[[1]]) else NULL
sn <- flag("sample", "10000"); sample_n <- if (identical(sn, "full")) NULL else as.integer(sn)
res <- design_run(cfg, root, path, sample_n = sample_n, rows = rows,
                  progress = function(stage, frac, el, eta) cat(sprintf("[%3.0f%%] %s  (elapsed %.0fs%s)\n", 100 * frac, stage, el, if (is.na(eta)) "" else sprintf(", ETA %.0fs", eta))))
cat("\n| row | design row | top-1 | macro-F1 | top-5 | coverage@95 (per stage) | auto share (per-class thresholds) | imputed |\n|---|---|---|---|---|---|---|---|\n")
for (k in seq_len(nrow(res$table))) with(res$table[k], cat(sprintf("| %d | `%s` | %.4f | %.4f | %.4f | %.4f | %s | %s |\n", row, text, top1, macro_f1, top5, coverage95,
                                                                 if (is.na(routing_coverage)) "" else sprintf("%.4f", routing_coverage), if (imputed) "yes (failed)" else "")))
if (nrow(res$failures)) { cat("\nfailures by type:\n"); print(res$failures) }
cat("run:", res$dir, "\n")
