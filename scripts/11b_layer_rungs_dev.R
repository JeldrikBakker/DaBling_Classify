# scripts/11b_layer_rungs_dev.R -- paired comparison of layer rungs on DEV (task 11 part B; v2 rule 5: explore on dev).
#
# Fits every rung on the train core of the locked splits (split == "train") and evaluates on the dev split with the
# natural class distribution (valid classes only); paired, class-stratified bootstrap of each rung against a baseline
# rung. The test set is not read (no lockbox use). Layers are built in memory and matched to their stored, inspected
# versions exactly as in a full harness run (strict: a build that differs from every stored version stops the script;
# an unseen layer is refused by the seen lock). A negative-weight sweep (--neg-weights) is a dev-only parameter study.
#
#   Rscript scripts/11b_layer_rungs_dev.R --config config/norway_nace.yml --baseline M1_notes_incl_maxcode \
#       --rungs M1_notes_incl_neg_maxcode,M1_notes_incl_dt_maxcode [--neg-weights 0.25,0.5,1] [--sample 10000] [--B 1000]
#
# Output: runs/dev/<id>/ with config, git commit, timings, dev_metrics.json and paired.json; a table on stdout.

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
baselines <- strsplit(flag("baseline", "M1_notes_incl_maxcode"), ",")[[1]]; baseline <- baselines[1]; rungs <- strsplit(flag("rungs", ""), ",")[[1]]
negw <- as.numeric(strsplit(flag("neg-weights", ""), ",")[[1]]); sample_n <- as.integer(flag("sample", "10000")); B <- as.integer(flag("B", "1000"))
full <- identical(flag("sample", ""), "full") || identical(flag("full", ""), "true") || "--full" %in% args
if (full) sample_n <- NA_integer_

run <- start_run(cfg, method = paste(c(baselines, rungs), collapse = "+"), mode = if (full) "full" else "sample", label = "dev")
dir <- file.path(root, "runs", "dev", run$id); dir.create(dirname(dir), showWarnings = FALSE); file.rename(run$dir, dir); run$dir <- dir   # dev runs apart from the benchmark runs
t <- proc.time()[["elapsed"]]
splits_dir <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
if (!is.null(v) && !identical(v, "v1")) splits_dir <- file.path(splits_dir, "versions", v)
train_path <- proj_path(root, cfg$paths$train)
sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = proj_path(root, cfg$paths$test))
excl <- cfg$eval$exclude_divisions %||% character(); valid_div <- setdiff(cfg$eval$valid_divisions %||% txt_sort(unique(sp$train$div2)), excl)
rec <- proj_read_records(cfg, train_path); tt <- units_record_text(cfg, units_build(cfg, rec), cfg$text$default_variant %||% "activity_purpose", rec)
core <- merge(sp$train[split == "train" & div2 %in% valid_div], tt, by = "orgnr"); dev <- merge(sp$train[split == "dev" & div2 %in% valid_div], tt, by = "orgnr")
if (!full) { set.seed(cfg$run$seed); if (nrow(dev) > sample_n) dev <- dev[sample(.N, sample_n)] }   # sample mode: dev only is sampled; the fit uses the whole core
ct <- build_class_text(cfg, train_path = train_path, out_path = file.path(run$dir, "class_text.parquet")); cfg$.class_codes <- ct$class_codes
L <- layers_build(cfg, root, ct, train = list(docs = core[, .(doc_id = orgnr, text)], labels = core$div2))
emb <- layer_load_stored(cfg, root, "embeddings"); if (!is.null(emb)) L$embeddings <- emb
cfg$.layers <- layers_attach(cfg, root, L, strict = TRUE); cfg$.valid_div <- valid_div
log_stage(run, "prepare", proc.time()[["elapsed"]] - t)

docs <- dev[, .(doc_id = orgnr, text)]; truth <- dev[, .(doc_id = orgnr, true_code = div2)]
# seen = the dev record's text (D-C3 normalised) occurs in the train core: the stratum where label-derived layers can memorise
nk <- function(x) txt_lower(trimws(gsub("\\s+", " ", x)), proj_text_locale(cfg))
meta <- dev[, .(doc_id = orgnr, weight = 1, seen_in_train = nk(text) %in% unique(nk(core$text)))]
variants <- c(setNames(as.list(unique(c(baselines, rungs))), unique(c(baselines, rungs))))
for (w in negw) for (r in rungs) if (!is.null(get_method(r)$rung$neg)) { sp2 <- get_method(r)$rung; sp2$neg$weight <- w
  id <- sprintf("%s@w%s", r, w); register_layer_method(id, id, sp2); variants[[id]] <- id }
# temperature sweep (--temperatures 0.02,0.05): every relatedness rung once per T (a dev-only parameter study)
for (tt in as.numeric(strsplit(flag("temperatures", ""), ",")[[1]])) for (r in rungs) if (identical(get_method(r)$rung$weighting$kind, "relatedness")) {
  sp2 <- get_method(r)$rung; sp2$weighting$temperature <- tt; id <- sprintf("%s@T%s", r, tt); register_layer_method(id, id, sp2); variants[[id]] <- id }
dd <- list(); res <- list()
for (id in names(variants)) { t <- proc.time()[["elapsed"]]; m <- get_method(variants[[id]])
  mod <- m$fit(core[, .(doc_id = orgnr, text)], core$div2, ct$class_text, cfg)
  pred <- predict_units(m, mod, docs, top_k = 10L); dd[[id]] <- build_eval_table(pred, truth, meta, c(1L, 5L, 10L))
  res[[id]] <- as.list(fast_weighted_metrics(dd[[id]][true %in% valid_div], valid_div)); res[[id]]$abstain <- mean(is.na(dd[[id]]$pred1))
  res[[id]]$acc_seen <- dd[[id]][seen_in_train == TRUE, mean(hit1)]; res[[id]]$acc_unseen <- dd[[id]][seen_in_train == FALSE, mean(hit1)]
  log_stage(run, id, proc.time()[["elapsed"]] - t) }
# watched classes (--watch 64,68): predicted vs true share, the confusions between them, and the top-5 confused pairs
watch <- strsplit(flag("watch", ""), ",")[[1]]
attract <- lapply(dd, function(d) { d <- d[true %in% valid_div]
  sh <- rbindlist(lapply(watch, function(k) data.table(class = k, true_share = mean(d$true == k), pred_share = mean(d$pred1 %in% k), recall = d[true == k, mean(hit1)])))
  pr <- CJ(true = watch, pred = watch)[true != pred][, n := mapply(function(a, b) d[true == a & pred1 %in% b, .N], true, pred)]
  top <- d[!is.na(pred1) & pred1 != true, .N, by = .(true, pred = pred1)][order(-N, true, pred, method = "radix")][1:5]
  list(shares = sh, pairs = pr, top_confusions = top) })
# every rung against every baseline (--baseline a,b: e.g. includes-only and the full notes)
pairs <- unlist(lapply(baselines, function(bl) lapply(setdiff(names(variants), bl), function(id) {
  x <- lapply(c("accuracy", "macro_f1"), function(mt) paired_bootstrap(dd[[id]], dd[[bl]], mt, valid_div, B = B, seed = cfg$bootstrap$seed %||% 1L))
  data.table(rung = id, vs = bl, metric = c("accuracy", "macro_f1"), diff = sapply(x, `[[`, "estimate"), lo = sapply(x, `[[`, "ci_lo"), hi = sapply(x, `[[`, "ci_hi")) })), recursive = FALSE)
pairs <- rbindlist(pairs)
jsonlite::write_json(list(n_dev = nrow(dev), n_core = nrow(core), sample = sample_n, metrics = res, watch = if (length(watch)) attract, layers = lapply(cfg$.layers, function(x) list(version = x$version %||% NA, seen = isTRUE(x$seen)))),
                     file.path(run$dir, "dev_metrics.json"), auto_unbox = TRUE, pretty = TRUE, digits = NA, null = "null")
jsonlite::write_json(pairs, file.path(run$dir, "paired.json"), pretty = TRUE, digits = NA)
finish_run(run, list(scope = "dev", n_dev = nrow(dev)))
cat(sprintf("dev n=%d (core n=%d)%s\n", nrow(dev), nrow(core), if (full) "" else sprintf(" [sample %d]", sample_n)))
cat(sprintf("seen share (dev text in the train core): %.4f\n", mean(meta$seen_in_train)))
for (id in names(res)) cat(sprintf("%-40s acc %.4f  top5 %.4f  macroF1 %.4f  abstain %.4f  acc seen %.4f  unseen %.4f\n", id, res[[id]]$accuracy, res[[id]]$top5, res[[id]]$macro_f1, res[[id]]$abstain, res[[id]]$acc_seen, res[[id]]$acc_unseen))
print(pairs[, .(rung, vs, metric, diff = round(diff, 4), lo = round(lo, 4), hi = round(hi, 4))], nrows = 200)
if (length(watch)) for (id in names(attract)) { a <- attract[[id]]
  cat(sprintf("%-40s %s | %s | top: %s\n", id, paste(sprintf("%s true %.4f pred %.4f rec %.3f", a$shares$class, a$shares$true_share, a$shares$pred_share, a$shares$recall), collapse = "; "),
              paste(sprintf("%s>%s %d", a$pairs$true, a$pairs$pred, a$pairs$n), collapse = " "), paste(sprintf("%s>%s %d", a$top_confusions$true, a$top_confusions$pred, a$top_confusions$N), collapse = ", "))) }
cat("run:", run$dir, "\n")
