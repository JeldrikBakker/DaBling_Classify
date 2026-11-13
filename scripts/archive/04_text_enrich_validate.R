# scripts/archive/04_text_enrich_validate.R -- Task 06 Part A: validate doc_enrich_v0.3 on 500 random
# evaluation-subsample records before spending the full budget. Sequential, cached, D-B6 text,
# qwen3:14b (think off, temp 0, seed 1, num_ctx 2048). Reports throughput, tokens, invalid JSON,
# and the pre-registered automated checks; writes 20 examples + the fallback probes to
# docs/task06_enrichment_examples.md. No judgement -- flags breakage only.
# Usage: Rscript scripts/archive/04_text_enrich_validate.R [--n 500]

suppressMessages({library(arrow); library(data.table); library(jsonlite); library(stopwords)})
root <- getwd()
while (!file.exists(file.path(root, "renv.lock")) && dirname(root) != root) root <- dirname(root)
setwd(root)
source("R/config.R"); source("R/project.R"); source("R/doc_text.R"); source("R/llm_ollama.R")
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
args <- commandArgs(trailingOnly = TRUE)
N <- as.integer({i <- which(args == "--n"); if (length(i)) args[i + 1] else 500L})

cfg    <- load_config()
prompt <- load_prompt("prompts/doc_enrich_v0.3.md")
schema <- enrich_schema_v02()
MODEL  <- cfg$llm$model %||% "qwen3:14b"; BASE <- cfg$llm$api_base %||% "http://localhost:11434"
NUMCTX <- as.integer(cfg$llm$num_ctx %||% 2048L); SEED <- as.integer(cfg$run$seed %||% 1L)
CACHE  <- "cache/llm"; md <- ollama_model_digest(MODEL, BASE)

# ---- 500 random subsample records (fixed seed), D-B6 text ----
sub <- as.data.table(read_parquet("splits/eval_subsample.parquet"))
te  <- as.data.table(read_parquet("test_norwaydata_2026-01-13.parquet",
        col_select = c("orgnr", "company_activity", "company_purpose", "language", "nace_21_code")))
d <- merge(sub, te, by = "orgnr", all.x = TRUE)
d[, doc_text := mapply(build_document_text, company_activity, company_purpose)]
d <- d[nzchar(trimws(doc_text))]                       # enrich only records with actual text
set.seed(SEED); smp <- d[sample(.N, min(N, .N))]
cat(sprintf("subsample with non-empty D-B6 text: %d of %d | sampling %d | model=%s\n",
            nrow(d), nrow(sub), nrow(smp), MODEL))

# ---- cached v0.3 (v02 schema) enrichment ----
is_valid_v02 <- function(p) is.list(p) &&
  all(c("main_activity","normalised_text","keywords","ancillary","input_language") %in% names(p))
enrich_v03 <- function(text) {
  sys_p <- prompt$system; user_p <- render_user(prompt$user, text)
  key <- cache_key(prompt$version, MODEL, 0, SEED, NUMCTX, FALSE, sys_p, user_p)
  hit <- cache_get(CACHE, key); if (!is.null(hit)) { hit$from_cache <- TRUE; return(hit) }
  parsed <- NULL; last <- NULL
  for (attempt in 1:2) {
    last <- tryCatch(ollama_chat_once(sys_p, user_p, schema, MODEL, BASE, 0, SEED, NUMCTX, FALSE, 120, proj_external_allowed(cfg)),
                     error = function(e) list(status = -1L, content = "",
                       metrics = list(http_status = -1L, prompt_eval_count = NA, eval_count = NA)))
    parsed <- parse_json_lenient(last$content); if (is_valid_v02(parsed)) break
  }
  valid <- is_valid_v02(parsed)
  rec <- list(from_cache = FALSE, success = isTRUE(last$status == 200L) && valid, valid_json = valid,
              parsed = if (valid) parsed else NULL, metrics = last$metrics, raw = last$content)
  if (valid) cache_put(CACHE, key, rec)
  rec
}
nz <- function(v) { v <- suppressWarnings(as.integer(v)); if (length(v) != 1L || is.na(v)) 0L else v }

recs <- vector("list", nrow(smp)); walls <- numeric(nrow(smp))
tok_p <- 0L; tok_e <- 0L; n_cache <- 0L; n_invalid <- 0L
t0all <- proc.time()[["elapsed"]]
for (i in seq_len(nrow(smp))) {
  t0 <- proc.time()[["elapsed"]]
  r <- enrich_v03(smp$doc_text[i]); walls[i] <- proc.time()[["elapsed"]] - t0
  if (isTRUE(r$from_cache)) n_cache <- n_cache + 1L
  if (!isTRUE(r$valid_json)) n_invalid <- n_invalid + 1L
  m <- r$metrics %||% list(); tok_p <- tok_p + nz(m$prompt_eval_count); tok_e <- tok_e + nz(m$eval_count)
  recs[[i]] <- r
  if (i %% 50L == 0L || i == nrow(smp))
    cat(sprintf("  [%d/%d] cache=%d invalid=%d elapsed=%.0fs\n", i, nrow(smp), n_cache, n_invalid,
                proc.time()[["elapsed"]] - t0all))
}
wall <- proc.time()[["elapsed"]] - t0all

# ---- pull fields (valid records only for the content checks) ----
g <- function(f) lapply(recs, function(r) if (isTRUE(r$valid_json)) r$parsed[[f]] else NULL)
main <- vapply(g("main_activity"), function(x) as.character(x %||% "")[1] %||% "", character(1))
ntxt <- vapply(g("normalised_text"), function(x) paste(as.character(x %||% ""), collapse = " "), character(1))
kw   <- lapply(g("keywords"),  function(x) unlist(x %||% list()))
anc  <- lapply(g("ancillary"), function(x) unlist(x %||% list()))
lang <- vapply(g("input_language"), function(x) as.character(x %||% "")[1] %||% "", character(1))
valid <- vapply(recs, function(r) isTRUE(r$valid_json), logical(1))
nk <- vapply(kw, length, integer(1)); na_ <- vapply(anc, length, integer(1))

# ---- pre-registered + task checks (denominator = valid records) ----
V <- sum(valid)
sh <- function(x) sprintf("%.1f%% (%d/%d)", 100 * sum(x[valid]) / V, sum(x[valid]), V)
empty_kw   <- nk == 0L
empty_main <- !nzchar(trimws(main))
anc_no_kw  <- (na_ > 0L) & (nk == 0L)
nace_leak  <- grepl("NACE|n\\u00e6ringskode", ntxt, ignore.case = TRUE) |
              grepl("\\b\\d{2}\\.\\d{2,3}\\b", ntxt)              # dotted code like 47.11 / 47.110
# output-language heuristic: more English than Norwegian stopwords in normalised_text
sw_no <- stopwords::stopwords("no"); sw_en <- stopwords::stopwords("en")
not_bokmaal <- vapply(seq_along(ntxt), function(i) {
  if (!valid[i] || !nzchar(ntxt[i])) return(FALSE)
  toks <- unlist(strsplit(tolower(ntxt[i]), "[^a-zæøå]+")); toks <- toks[nzchar(toks)]
  en <- sum(toks %in% sw_en); no <- sum(toks %in% sw_no); en >= 2L & en > no
}, logical(1))

cat("\n===== throughput =====\n")
cat(sprintf("records=%d | fresh calls=%d cache=%d | invalid JSON=%d\n", nrow(smp), nrow(smp) - n_cache, n_cache, n_invalid))
fresh <- walls[!vapply(recs, function(r) isTRUE(r$from_cache), logical(1))]
cat(sprintf("seconds/record (fresh): mean=%.2f median=%.2f p90=%.2f | total wall=%.0fs\n",
            mean(fresh %||% NA), median(fresh %||% NA), as.numeric(quantile(fresh %||% NA, .9, na.rm = TRUE)), wall))
cat(sprintf("tokens: prompt=%d completion=%d total=%d\n", tok_p, tok_e, tok_p + tok_e))
cat("\n===== automated checks (denominator = valid records) =====\n")
cat(sprintf("empty keywords:                    %s\n", sh(empty_kw)))
cat(sprintf("empty main_activity:               %s\n", sh(empty_main)))
cat(sprintf("ancillary non-empty & keywords empty: %s\n", sh(anc_no_kw)))
cat(sprintf("normalised_text has NACE/code leak: %s\n", sh(nace_leak)))
cat(sprintf("output not Bokmaal (heuristic):    %s\n", sh(not_bokmaal)))
kwtab <- table(factor(nk[valid], levels = 0:max(nk[valid], 1)))
cat(sprintf("keyword count: mean=%.2f median=%.1f min=%d max=%d\n",
            mean(nk[valid]), median(nk[valid]), min(nk[valid]), max(nk[valid])))
cat("keyword-count distribution:\n"); print(kwtab)

# ---- metrics json ----
report <- list(prompt_version = prompt$version, model = MODEL, model_digest = md, seed = SEED,
  num_ctx = NUMCTX, n = nrow(smp), n_valid = V, n_invalid = n_invalid, n_from_cache = n_cache,
  seconds_per_record = list(mean = mean(fresh %||% NA), median = median(fresh %||% NA),
                            p90 = as.numeric(quantile(fresh %||% NA, .9, na.rm = TRUE))),
  wall_seconds = round(wall, 1), prompt_tokens = tok_p, completion_tokens = tok_e,
  checks = list(empty_keywords = sum(empty_kw[valid]), empty_main_activity = sum(empty_main[valid]),
    ancillary_no_keywords = sum(anc_no_kw[valid]), nace_leak = sum(nace_leak[valid]),
    not_bokmaal = sum(not_bokmaal[valid])),
  keyword_count = list(mean = mean(nk[valid]), median = median(nk[valid]),
    min = min(nk[valid]), max = max(nk[valid]), dist = as.list(kwtab)))
dir.create("runs", showWarnings = FALSE)
write_json(report, "runs/task06_v0.3_validate.json", auto_unbox = TRUE, pretty = TRUE, null = "null")

# ---- examples doc: 20 random + fallback probes ----
smp[, `:=`(row = .I, valid = valid, n_kw = nk, main = main, ntxt = ntxt,
           kw = vapply(kw, function(x) paste(x, collapse = ", "), character(1)),
           anc = vapply(anc, function(x) paste(x, collapse = ", "), character(1)), lang = lang,
           empty_kw = empty_kw, nace_leak = nace_leak, not_bokmaal = not_bokmaal)]
set.seed(SEED + 1L); ex_ix <- sort(sample(nrow(smp), min(20L, nrow(smp))))
probes <- c("Holdingselskap", "Borettslag", "Investering i aksjer")
probe_ix <- unlist(lapply(probes, function(p)
  smp[grepl(p, doc_text, ignore.case = TRUE), row][1]))
probe_ix <- probe_ix[!is.na(probe_ix)]
fmt_ex <- function(i) {
  r <- smp[i]
  flag <- paste(c(if (!r$valid) "INVALID-JSON", if (r$empty_kw) "EMPTY-KEYWORDS",
                  if (r$nace_leak) "CODE-LEAK", if (r$not_bokmaal) "NOT-BOKMAAL"), collapse = ", ")
  c(sprintf("### row %d (orgnr %s, input lang %s)%s", r$row, r$orgnr, r$lang,
            if (nzchar(flag)) paste0("  ⚠ ", flag) else ""),
    "**Input (D-B6):**", paste0("> ", gsub("\n", " / ", r$doc_text)),
    paste0("**main_activity:** ", r$main),
    paste0("**normalised_text:** ", r$ntxt),
    paste0("**keywords:** ", if (nzchar(r$kw)) r$kw else "(empty)"),
    paste0("**ancillary:** ", if (nzchar(r$anc)) r$anc else "(none)"), "")
}
out <- c("# Task 06 Part A — doc_enrich_v0.3 examples (qwen3:14b)", "",
  sprintf("Validation on %d random evaluation-subsample records (D-B6 text, seed %d). No",
          nrow(smp), SEED),
  "judgement below -- breakage is flagged inline (⚠). See runs/task06_v0.3_validate.json for the checks.",
  "", "## Twenty random examples", "")
for (i in ex_ix) out <- c(out, fmt_ex(i))
out <- c(out, "## Fallback probes (\"Holdingselskap\", \"Borettslag\", \"Investering i aksjer\")",
  "", if (length(probe_ix)) "(The six task-01 probes are not a defined artefact in the repo; using the reviewer's fallback trio, matched in the 500-record sample.)" else "(none of the fallback probe texts occur in the sample)", "")
for (i in probe_ix) out <- c(out, fmt_ex(i))
writeLines(out, "docs/task06_enrichment_examples.md")
cat(sprintf("\nwrote docs/task06_enrichment_examples.md (20 examples + %d probes) and runs/task06_v0.3_validate.json\n",
            length(probe_ix)))
