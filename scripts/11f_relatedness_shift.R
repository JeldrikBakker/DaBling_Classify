# scripts/11f_relatedness_shift.R -- where the relatedness weights shift the class descriptions (task 11 part C2).
# Label-free, cache only (0 calls). For a rung's layers and a temperature T:
#  - per class: the share of its description's word mass it keeps, sum_w W[c, w] / n_w over its own words (W = softmax
#    over classes of cos(word, class concept) / T); the classes with the lowest and highest retained share;
#  - for a pair of classes (default 68, 64): the words both descriptions contain, with W in each -- which words the first
#    keeps (W higher for it) and which the second gets; and the first class's own words that relate most to the second.
#
#   Rscript scripts/11f_relatedness_shift.R --config config/norway_nace.yml --layers titles,llm_keywords --T 0.05 --pair 68,64

suppressWarnings(suppressMessages({ source(file.path("R", "load_engine.R")); load_engine(getwd()) }))
args <- commandArgs(trailingOnly = TRUE)
flag <- function(n, d = NULL) { i <- match(paste0("--", n), args); if (is.na(i) || i == length(args)) d else args[i + 1L] }
root <- getwd(); cfg <- load_config(path = flag("config", "config/norway_nace.yml"), root = root)
lay <- strsplit(flag("layers", "titles,llm_keywords"), ",")[[1]]; T <- as.numeric(flag("T", "0.05")); pair <- strsplit(flag("pair", "68,64"), ",")[[1]]
key <- proj_default_variant_key(cfg); mid <- cfg$enrich$embeddings$model_id
ct <- build_class_text(cfg, train_path = proj_path(root, cfg$paths$train), out_path = tempfile(fileext = ".parquet"))
L <- layers_attach(cfg, root, layers_build(cfg, root, ct)); con <- embed_concepts(cfg, L)
txt <- rbindlist(lapply(lay, function(id) { x <- L[[if (id == "titles") paste0("titles.", key) else id]] %||% layer_load_stored(cfg, root, id); x$content[, .(div, text)] }))
excl <- cfg$eval$exclude_divisions %||% character(); txt <- txt[!div %in% excl]; con <- con[!class %in% excl]
stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg)), error = function(e) character())
cw <- txt[, .(word = relatedness_words(cfg, text)), by = div]; cw <- unique(cw)[!word %in% stopw]   # stopwords never reach the tf-idf
words <- sort(unique(cw$word))
C <- .l2(embed_cached(con$text, embed_cache_only(mid), mid)$M); E <- .l2(embed_cached(words, embed_cache_only(mid), mid)$M)
S <- (E %*% t(C)) / T; S <- exp(S - apply(S, 1, max)); R <- S / rowSums(S); dimnames(R) <- list(words, con$class)
cw[, W := R[cbind(match(word, words), match(div, con$class))]]
ret <- cw[, .(words = .N, retained = mean(W), own_best = mean(W == apply(R[word, , drop = FALSE], 1, max))), by = div][order(retained)]
cat(sprintf("layers %s, T = %s: %d classes, %d words\n", paste(lay, collapse = "+"), T, nrow(ret), length(words)))
cat("lowest retained share (mean W of own words; share of own words whose best class is this one):\n"); print(head(ret, 8))
cat("highest:\n"); print(tail(ret, 5))
a <- pair[1]; b <- pair[2]
both <- intersect(cw[div == a]$word, cw[div == b]$word)
sh <- data.table(word = both, W_a = R[both, a], W_b = R[both, b])[order(-(W_a - W_b))]
setnames(sh, c("W_a", "W_b"), paste0("W_", c(a, b)))
cat(sprintf("words in both %s and %s (%d): kept by %s first, taken by %s last\n", a, b, length(both), a, b)); print(sh, nrows = 40)
own <- data.table(word = cw[div == a]$word)[, `:=`(W_own = R[word, a], W_other = R[word, b], best = colnames(R)[apply(R[word, , drop = FALSE], 1, which.max)])]
cat(sprintf("%s's own words that relate most to %s:\n", a, b)); print(head(own[order(-W_other)], 12))
cat(sprintf("%s's own words it keeps most strongly:\n", a)); print(head(own[order(-W_own)], 12))
