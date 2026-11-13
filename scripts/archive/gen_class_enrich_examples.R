# Writes docs/task05_class_enrichment_examples.md: breakage summary + 20 random code->output
# examples from data/processed/class_enrich_v0.1.parquet. Run after scripts/03_class_enrich.R.
suppressMessages({library(arrow); library(data.table)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
d <- as.data.table(read_parquet("data/processed/class_enrich_v0.1.parquet"))
m <- jsonlite::read_json("runs/class_enrich_v0.1_metrics.json", simplifyVector = TRUE)

# breakage flags (task: flag only breakage -- empty fields, too few keywords, invalid json)
d[, few_keywords := n_keywords < 10L]
d[, empty_typicals := n_typicals < 1L]
brk_invalid <- sum(!d$valid_json)
brk_few     <- sum(d$few_keywords)
brk_empty   <- sum(d$empty_typicals)

o <- c(
  "# Task 05 Part C — class-enrichment examples (class_enrich_v0.1)",
  "",
  sprintf("Model **%s** (`%s`), think off, temperature 0, seed %s, num_ctx %s. One call per unique",
          m$model, substr(m$model_digest %||% "NA", 1, 19), m$seed, m$num_ctx),
  sprintf("four-digit code. Calls made **%s** (cache hits %s), invalid JSON **%s**, notes truncated **%s**.",
          m$n_calls_made, m$n_from_cache, m$n_invalid_json, m$n_notes_truncated),
  sprintf("Tokens: prompt %s, completion %s, total %s. Wall-clock **%.1f min**.",
          format(m$prompt_tokens, big.mark = ","), format(m$completion_tokens, big.mark = ","),
          format(m$tokens_total, big.mark = ","), m$wall_minutes),
  "",
  "## Breakage scan",
  "",
  sprintf("- invalid JSON: **%d** of %d", brk_invalid, nrow(d)),
  sprintf("- fewer than 10 keywords (prompt asked 10-25): **%d**", brk_few),
  sprintf("- empty typical_descriptions: **%d**", brk_empty),
  "",
  "Language and scope were scanned manually on the sample below; only the counts above are",
  "automatic. (The LLM `excluded` field is stored in the artefact but never enters a class vector.)",
  "",
  "## Twenty random examples",
  "")
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
set.seed(1)
smp <- d[sample(.N, min(20L, .N))][order(code)]
for (i in seq_len(nrow(smp))) {
  r <- smp[i]
  o <- c(o,
    sprintf("### %s — %s%s", r$code, r$code_title,
            if (!r$valid_json) "  ⚠ INVALID JSON" else if (r$few_keywords) "  ⚠ <10 keywords" else ""),
    sprintf("- **keywords** (%d): %s", r$n_keywords, r$keywords_text),
    sprintf("- **typical_descriptions**: %s", r$typical_descriptions_text),
    sprintf("- **excluded** (stored, not used): %s", if (nzchar(r$excluded_text)) r$excluded_text else "(none)"),
    "")
}
writeLines(o, "docs/task05_class_enrichment_examples.md")
cat("wrote docs/task05_class_enrichment_examples.md |",
    sprintf("invalid=%d few_kw=%d empty_td=%d\n", brk_invalid, brk_few, brk_empty))
