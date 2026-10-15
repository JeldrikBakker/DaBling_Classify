# scripts/01_profile.R
# Task B / S1 -- Data profile of the Norwegian business register parquet files.
# Pure functions here (no side effects at source time); a CLI driver at the bottom
# runs the profile and writes docs/01_data_profile_summary.md + a bar chart PNG.
# The Quarto report reports/01_data_profile.qmd sources this file and calls run_profile().

suppressMessages({
  library(arrow)
  library(data.table)
  library(stringi)
})

# ---- helpers ---------------------------------------------------------------

.n_tokens <- function(x) {
  # simple whitespace tokeniser; NA -> 0 tokens
  x[is.na(x)] <- ""
  as.integer(stri_count_regex(stri_trim_both(x), "\\S+"))
}

.norm_text <- function(x) {
  # lowercase + collapse whitespace + trim (for near-duplicate detection)
  stri_trim_both(stri_replace_all_regex(stri_trans_tolower(x), "\\s+", " "))
}

.is_blank <- function(x) is.na(x) | stri_trim_both(x) == ""

.load <- function(path) {
  as.data.table(read_parquet(path, col_select = c(
    "orgnr", "company_name", "company_activity", "company_purpose",
    "language", "nace_21_code", "nace_21_name_nb", "nace_21_name_en"
  )))
}

# ---- per-text-field profile ------------------------------------------------

profile_text_field <- function(x) {
  tok <- .n_tokens(x)
  list(
    n            = length(x),
    n_blank      = sum(.is_blank(x)),
    share_blank  = mean(.is_blank(x)),
    n_under3tok  = sum(tok < 3),
    share_under3 = mean(tok < 3),
    tok_quantiles = quantile(tok, c(0, .1, .25, .5, .75, .9, .99, 1), names = TRUE),
    tok_mean     = mean(tok)
  )
}

# ---- main ------------------------------------------------------------------

run_profile <- function(train_path = "train_norwaydata_2026-01-13.parquet",
                        test_path  = "test_norwaydata_2026-01-13.parquet",
                        lang_sample = 2000L, seed = 1L) {
  tr <- .load(train_path)
  te <- .load(test_path)

  P <- list(meta = list(train_path = train_path, test_path = test_path,
                        generated = as.character(Sys.time()), seed = seed))

  # -- 2. row counts
  P$rows <- list(train = nrow(tr), test = nrow(te))

  # -- 1. schema (types come from arrow schema)
  sch <- read_parquet(train_path, as_data_frame = FALSE)$schema
  P$schema <- data.table(column = sch$names,
                         type = vapply(seq_along(sch$names),
                                       function(i) sch$field(i-1L)$type$ToString(), character(1)))

  # -- 3. NACE target
  code <- tr$nace_21_code
  fmt_ok <- grepl("^[0-9]{2}\\.[0-9]{2}$", code)
  div <- function(x) ifelse(grepl("^[0-9]{2}", x), substr(x, 1, 2), NA_character_)
  tr[, div2 := div(nace_21_code)]
  te[, div2 := div(nace_21_code)]
  P$nace <- list(
    format_regex   = "^[0-9]{2}\\.[0-9]{2}$",
    example_codes  = head(unique(code), 8),
    n_distinct_full_train = uniqueN(tr$nace_21_code),
    n_distinct_full_test  = uniqueN(te$nace_21_code),
    n_fail_parse_train    = sum(!fmt_ok),
    n_fail_parse_test     = sum(!grepl("^[0-9]{2}\\.[0-9]{2}$", te$nace_21_code)),
    n_div2_train          = uniqueN(tr$div2),
    n_div2_test           = uniqueN(te$div2)
  )

  # -- 4. class distribution at 2-digit
  dtr <- tr[, .N, by = div2][order(-N)]
  dte <- te[, .N, by = div2][order(-N)]
  dtr[, share := N / sum(N)]
  dte[, share := N / sum(N)]
  setnames(dtr, "N", "n_train"); setnames(dte, "N", "n_test")
  dist <- merge(dtr[, .(div2, n_train, share_train = share)],
                dte[, .(div2, n_test, share_test = share)], by = "div2", all = TRUE)
  dist[is.na(n_train), n_train := 0L][is.na(n_test), n_test := 0L]
  dist <- dist[order(-n_train)]
  P$dist2 <- dist
  P$class <- list(
    top10_share_train = sum(head(dtr$n_train, 10)) / nrow(tr),
    n_lt50   = sum(dtr$n_train < 50),
    n_lt100  = sum(dtr$n_train < 100),
    n_lt500  = sum(dtr$n_train < 500),
    same_class_set = setequal(unique(tr$div2), unique(te$div2)),
    in_train_not_test = setdiff(unique(tr$div2), unique(te$div2)),
    in_test_not_train = setdiff(unique(te$div2), unique(tr$div2))
  )

  # -- 5. text fields
  P$text <- list(
    company_name     = profile_text_field(tr$company_name),
    company_activity = profile_text_field(tr$company_activity),
    company_purpose  = profile_text_field(tr$company_purpose)
  )
  # dataset's own language field
  P$lang_field <- as.data.table(tr[, .N, by = language][order(-N)])
  # independent detector on a random sample of activity text
  set.seed(seed)
  idx <- sample(which(!.is_blank(tr$company_activity)), min(lang_sample, sum(!.is_blank(tr$company_activity))))
  samp <- tr$company_activity[idx]
  P$lang_detect <- tryCatch({
    suppressWarnings({
      library(textcat)
      det <- textcat(samp)  # Cavnar-Trenkle n-gram, TC_byte_profiles
    })
    dd <- as.data.table(table(detected = det))[order(-N)]
    dd[, share := N / sum(N)]
    list(detector = "textcat (Cavnar-Trenkle n-gram, TC_byte_profiles)",
         n = length(samp), table = dd)
  }, error = function(e) list(detector = "textcat (failed)", error = conditionMessage(e)))

  # -- 6. duplicates on activity text
  dup_stats <- function(x) {
    nb <- .is_blank(x)
    xn <- x[!nb]
    list(n = length(x), n_nonblank = length(xn),
         n_distinct = uniqueN(xn),
         n_dup_records = length(xn) - uniqueN(xn),
         share_dup_records = (length(xn) - uniqueN(xn)) / length(x))
  }
  P$dup <- list(train_exact = dup_stats(tr$company_activity),
                test_exact  = dup_stats(te$company_activity))
  # near-duplicates (normalised)
  P$dup$train_near <- dup_stats(.norm_text(tr$company_activity))
  P$dup$test_near  <- dup_stats(.norm_text(te$company_activity))
  # cross-split: activity text present in both
  tr_set  <- unique(tr$company_activity[!.is_blank(tr$company_activity)])
  te_act  <- te$company_activity
  te_in_tr <- te_act %in% tr_set
  tr_setn <- unique(.norm_text(tr$company_activity[!.is_blank(tr$company_activity)]))
  te_in_tr_n <- .norm_text(te_act) %in% tr_setn
  P$dup$cross <- list(
    n_shared_distinct_exact = length(intersect(tr_set, unique(te_act[!.is_blank(te_act)]))),
    n_test_rows_in_train_exact = sum(te_in_tr & !.is_blank(te_act)),
    share_test_in_train_exact  = sum(te_in_tr & !.is_blank(te_act)) / nrow(te),
    n_test_rows_in_train_near  = sum(te_in_tr_n & !.is_blank(te_act)),
    share_test_in_train_near   = sum(te_in_tr_n & !.is_blank(te_act)) / nrow(te)
  )

  # -- 7. oddities
  topfreq <- function(dt) {
    z <- dt[!.is_blank(company_activity), .N, by = company_activity][order(-N)]
    head(z, 15)
  }
  P$odd <- list(
    top_activity_train = topfreq(tr),
    top_activity_test  = topfreq(te),
    test_looking_name  = sum(grepl("\\btest\\b", tr$company_name, ignore.case = TRUE), na.rm = TRUE),
    test_looking_act   = sum(grepl("\\btest\\b", tr$company_activity, ignore.case = TRUE), na.rm = TRUE),
    max_tokens_activity = max(.n_tokens(tr$company_activity)),
    na_name_en_codes = uniqueN(tr[is.na(nace_21_name_en), nace_21_code])
  )

  P
}

# ---- summary writer --------------------------------------------------------

write_summary_md <- function(P, path = "docs/01_data_profile_summary.md") {
  f <- function(x) formatC(x, format = "d", big.mark = " ")
  pc <- function(x) sprintf("%.2f%%", 100 * x)
  L <- c()
  a <- function(...) L[[length(L) + 1]] <<- paste0(...)

  a("# 01 — Data profile summary (S1)")
  a("")
  a("_Generated ", P$meta$generated, " from `", P$meta$train_path, "` and `", P$meta$test_path, "`. Descriptive only._")
  a("")
  a("## Row counts")
  a("- Train: **", f(P$rows$train), "** rows")
  a("- Test: **", f(P$rows$test), "** rows")
  a("")
  a("## NACE target (`nace_21_code`)")
  a("- Format: `NN.NN` (regex `", P$nace$format_regex, "`), e.g. ", paste(P$nace$example_codes, collapse = ", "))
  a("- Distinct full-depth codes: train **", P$nace$n_distinct_full_train, "**, test **", P$nace$n_distinct_full_test, "**")
  a("- Codes failing to parse: train **", P$nace$n_fail_parse_train, "**, test **", P$nace$n_fail_parse_test, "**")
  a("- Distinct 2-digit divisions: train **", P$nace$n_div2_train, "**, test **", P$nace$n_div2_test, "**")
  a("")
  a("## 2-digit class distribution")
  a("- Share of 10 largest classes (train): **", pc(P$class$top10_share_train), "**")
  a("- Classes with < 50 train records: **", P$class$n_lt50, "**; < 100: **", P$class$n_lt100, "**; < 500: **", P$class$n_lt500, "**")
  a("- Train and test share the same 2-digit class set: **", P$class$same_class_set, "**")
  if (length(P$class$in_train_not_test)) a("  - only in train: ", paste(P$class$in_train_not_test, collapse=", "))
  if (length(P$class$in_test_not_train)) a("  - only in test: ", paste(P$class$in_test_not_train, collapse=", "))
  a("")
  a("## Text fields (train)")
  for (nm in names(P$text)) {
    tf <- P$text[[nm]]
    a("- **", nm, "**: blank ", pc(tf$share_blank), " (", f(tf$n_blank), "), < 3 tokens ",
      pc(tf$share_under3), "; token quantiles (min/25/50/75/90/99/max): ",
      paste(round(tf$tok_quantiles[c(1,3,4,5,6,7,8)]), collapse = "/"))
  }
  a("")
  a("### Language")
  a("- Dataset `language` field: ", paste(sprintf("%s=%s", P$lang_field$language, f(P$lang_field$N)), collapse = ", "))
  if (!is.null(P$lang_detect$table)) {
    a("- Detector: ", P$lang_detect$detector, " on ", P$lang_detect$n, " sampled activity texts:")
    dd <- P$lang_detect$table
    for (i in seq_len(min(nrow(dd), 8))) a("  - ", dd$detected[i], ": ", pc(dd$share[i]), " (", dd$N[i], ")")
  } else {
    a("- Detector unavailable: ", P$lang_detect$error)
  }
  a("")
  a("## Duplicates (activity text)")
  d <- P$dup
  a("- Train exact dup records: **", f(d$train_exact$n_dup_records), "** (", pc(d$train_exact$share_dup_records), "); distinct texts ", f(d$train_exact$n_distinct))
  a("- Test exact dup records: **", f(d$test_exact$n_dup_records), "** (", pc(d$test_exact$share_dup_records), "); distinct texts ", f(d$test_exact$n_distinct))
  a("- Train near-dup records (normalised): **", f(d$train_near$n_dup_records), "** (", pc(d$train_near$share_dup_records), ")")
  a("- Test near-dup records (normalised): **", f(d$test_near$n_dup_records), "** (", pc(d$test_near$share_dup_records), ")")
  a("- **Cross-split (leakage flag):** test rows whose activity text also appears in train — exact **", f(d$cross$n_test_rows_in_train_exact), "** (", pc(d$cross$share_test_in_train_exact), " of test); normalised **", f(d$cross$n_test_rows_in_train_near), "** (", pc(d$cross$share_test_in_train_near), ")")
  a("")
  a("## Oddities")
  a("- Records with company name matching the word 'test': **", P$odd$test_looking_name, "**; activity: **", P$odd$test_looking_act, "**")
  a("- Max tokens in an activity text: **", P$odd$max_tokens_activity, "**")
  a("- Full-depth codes with no English name: **", P$odd$na_name_en_codes, "**")
  a("- Most frequent activity texts (train), top 5:")
  tt <- P$odd$top_activity_train
  for (i in seq_len(min(5, nrow(tt)))) a("  - ", f(tt$N[i]), "x — \"", substr(tt$company_activity[i], 1, 90), "\"")
  a("")
  writeLines(unlist(L), path)
  invisible(path)
}

# ---- CLI driver ------------------------------------------------------------

if (sys.nframe() == 0) {
  args <- commandArgs(trailingOnly = TRUE)
  sample_n <- NA_integer_
  for (a in args) if (grepl("^--sample=", a)) sample_n <- as.integer(sub("^--sample=", "", a))
  message("Running data profile", if (!is.na(sample_n)) sprintf(" (--sample=%d ignored: profile always uses full data)", sample_n) else "")
  P <- run_profile()
  dir.create("data/processed", showWarnings = FALSE, recursive = TRUE)
  saveRDS(P, "data/processed/profile_01.rds")
  dir.create("reports/figures", showWarnings = FALSE, recursive = TRUE)
  png("reports/figures/dist2_train.png", width = 1100, height = 520)
  op <- par(mar = c(5, 4, 3, 1))
  barplot(P$dist2$n_train, names.arg = P$dist2$div2, las = 2, cex.names = 0.5,
          col = "steelblue", border = NA,
          main = "2-digit NACE division frequency (train)", ylab = "n records")
  par(op); dev.off()
  write_summary_md(P)
  message("Wrote docs/01_data_profile_summary.md, data/processed/profile_01.rds, reports/figures/dist2_train.png")
}
