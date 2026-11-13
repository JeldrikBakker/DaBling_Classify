# R/class_text.R -- class texts per eval label (division), from the project's classification source
# (D-B2). For each configured title variant `key`, a class-text column `text_<key>` is built:
# the division-level text_<key> concatenates the unique titles of the fine codes under the division;
# the code-level text_<key> is the code's own title. Derived from TRAIN (titles are reference, no
# leakage). The column names and the fine-code column come from config, not hard-wired. No side
# effects at source time.

suppressMessages({library(arrow); library(data.table)})

build_class_text <- function(cfg,
                             train_path = file.path(cfg$.root, cfg$paths$train),
                             out_path   = file.path(cfg$.root, "data/processed/class_text.parquet")) {
  # task 15 part A (esco_none end to end): a project without a classification refuses here with the reason, instead of
  # failing inside proj_target on a missing code column
  if (identical(proj_classification_source(cfg), "none"))
    stop("CLASS TEXT: this project has no classification (classification.source: none); class texts and class-text layers need the classes' codes and titles -- define the classification on screen 1 (title columns in the data, a file or an API snapshot)", call. = FALSE)
  vars     <- proj_class_variants(cfg)                          # list of {key, title_col}
  keys     <- vapply(vars, `[[`, "", "key")
  tcol     <- setNames(vapply(vars, `[[`, "", "title_col"), keys)
  code_col <- cfg$classification$from_data$code_col

  dt <- as.data.table(read_parquet(train_path, col_select = tidyselect::all_of(c(code_col, unname(tcol)))))
  dt[, div2 := proj_target(cfg, dt[[code_col]])]
  sel   <- c("div2", code_col, unname(tcol))
  codes <- unique(dt[, ..sel])[txt_order(get(code_col))]

  # division-level: n_codes + one text_<key> column per variant (unique non-NA titles, "; "-joined)
  ct <- codes[, .(n_codes = uniqueN(get(code_col))), by = .(code = div2)][txt_order(code)]
  for (k in keys) { col <- tcol[[k]]
    agg <- codes[, .(v = paste(unique(get(col)[!is.na(get(col))]), collapse = "; ")),
                 by = .(code = div2)][txt_order(code)]
    ct[[paste0("text_", k)]] <- agg$v[match(ct$code, agg$code)] }

  # code-level table (one row per fine code) for the max-over-codes representation. div = the
  # eval label the code aggregates into; text_<key> = the code's own title.
  cc <- copy(codes); setnames(cc, c(code_col, "div2"), c("code", "div"))
  setnames(cc, unname(tcol), paste0("text_", keys))
  cc <- cc[, c("code", "div", paste0("text_", keys)), with = FALSE][txt_order(code)]

  dir.create(dirname(out_path), showWarnings = FALSE, recursive = TRUE)
  write_parquet(ct, out_path)
  codes_out <- file.path(dirname(out_path), "class_codes_text.parquet")
  write_parquet(cc, codes_out)
  # codes missing a title in the last (non-default) variant, reported by the caller
  last_col <- tcol[[keys[length(keys)]]]
  missing_alt <- codes[is.na(get(last_col)), unique(get(code_col))]
  list(class_text = ct, class_codes = cc, path = out_path, codes_path = codes_out,
       n_divisions = nrow(ct), n_codes = nrow(cc), codes_missing_alt = missing_alt)
}
