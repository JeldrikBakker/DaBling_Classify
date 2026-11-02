# R/synthetic.R -- SYNTHETIC EXAMPLES per class (task 11 part D, item 15).
#
# One LLM call per class: the class description (title, includes, excludes) in, n register-style examples out (prompt
# synthetic_v1.0, JSON {"examples": [...]}, temperature 0, cached by the provider-generic key: a rerun is free). Every
# example is de-duplicated against ALL real unique texts of the project -- train AND test, every text role and the
# default document text, D-C3 normalised -- and a match is leakage: dropped and counted (per file). The result is a
# layer of kind "synthetic" that is UNUSABLE until coder review (task 12, purpose `synthetic-review`): it cannot be
# composed into a run, and it is for training only, never evaluation.
# The external-LLM policy is the provider layer's (llm_assert_allowed); every batch needs approval with an estimate.
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# prompts live in the code root (ENGINE_ROOT, set by load_engine), not in a project folder
.prompt_path <- function(version) file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = getwd()), "prompts", paste0(version, ".md"))
SYNTH_SCHEMA <- list(type = "object", properties = list(examples = list(type = "array", items = list(type = "string"))),
                     required = list("examples"), additionalProperties = FALSE)

# the class descriptions (target level): titles of the class's codes; includes/excludes notes where the project has them
synth_class_descriptions <- function(cfg, layers) {
  key <- proj_default_variant_key(cfg); ti <- layers[[paste0("titles.", key)]]$content
  one <- function(L) if (is.null(L)) NULL else L$content[, .(v = paste(unique(text[!is.na(text) & nzchar(text)]), collapse = " ")), by = .(class = div)]
  d <- ti[, .(title = paste(unique(text[!is.na(text)]), collapse = "; ")), by = .(class = div)]
  inc <- one(layers$notes_includes); exc <- one(layers$notes_excludes)
  d[, includes := if (is.null(inc)) "" else inc$v[match(class, inc$class)]][, excludes := if (is.null(exc)) "" else exc$v[match(class, exc$class)]]
  d[is.na(includes), includes := ""][is.na(excludes), excludes := ""]
  d[!class %in% (cfg$eval$exclude_divisions %||% character())][txt_order(class)][]
}

.synth_render <- function(tmpl, d, n, language) {
  r <- function(x, k, v) gsub(paste0("{", k, "}"), v, x, fixed = TRUE)
  out <- r(r(r(r(tmpl, "title", d$title), "includes", if (nzchar(d$includes)) d$includes else "-"), "excludes", if (nzchar(d$excludes)) d$excludes else "-"), "n", n)
  r(out, "language", language)
}

# estimate before any call: calls = classes not in the cache; tokens from the rendered prompts (3 characters per token)
# plus n examples of ~15 words (~25 tokens each)
synth_estimate <- function(cfg, root, desc, n = 10L, cache_dir = file.path(root, "cache/llm"), pcfg = llm_resolve(cfg)) {
  pr <- load_prompt(.prompt_path("synthetic_v1.0")); lang <- proj_prompt_language(cfg)
  rows <- lapply(seq_len(nrow(desc)), function(i) { s <- .synth_render(pr$system, desc[i], n, lang); u <- .synth_render(pr$user, desc[i], n, lang)
    list(cached = file.exists(file.path(cache_dir, paste0(llm_cache_key(pcfg, pr$version, s, u), ".json"))), chars = nchar(s) + nchar(u)) })
  fresh <- !vapply(rows, `[[`, TRUE, "cached")
  list(classes = nrow(desc), cached = sum(!fresh), calls = sum(fresh), tokens_est = sum(ceiling(vapply(rows, `[[`, 0, "chars")[fresh] / 3) + n * 25L), model = pcfg$model)
}

# generation: one call per class (cache first); returns the examples, the de-duplication and the cost record
synth_generate <- function(cfg, root, desc, n = 10L, cache_dir = file.path(root, "cache/llm"), pcfg = llm_resolve(cfg), chat = NULL) {
  llm_assert_allowed(cfg, pcfg)
  pr <- load_prompt(.prompt_path("synthetic_v1.0")); lang <- proj_prompt_language(cfg)
  chat <- chat %||% function(s, u) llm_chat(cfg, s, u, SYNTH_SCHEMA, "synthetic_examples", pcfg)
  calls <- 0L; tokens <- 0; secs <- 0; fails <- 0L; hits <- 0L; ex <- list(); fps <- character()
  for (i in seq_len(nrow(desc))) { s <- .synth_render(pr$system, desc[i], n, lang); u <- .synth_render(pr$user, desc[i], n, lang)
    key <- llm_cache_key(pcfg, pr$version, s, u); rec <- cache_get(cache_dir, key)
    if (is.null(rec)) { r <- chat(s, u); calls <- calls + 1L
      tokens <- tokens + sum(unlist(r$metrics[c("prompt_tokens", "completion_tokens", "prompt_eval_count", "eval_count")]), na.rm = TRUE)
      secs <- secs + as.numeric(r$metrics$duration_s %||% r$metrics$total_duration %||% 0)
      parsed <- tryCatch(jsonlite::fromJSON(r$content %||% r$text %||% ""), error = function(e) NULL)
      rec <- list(class = desc$class[i], ok = !is.null(parsed$examples), examples = as.list(parsed$examples %||% character()), metrics = r$metrics)
      if (isTRUE(rec$ok)) cache_put(cache_dir, key, rec)
    } else hits <- hits + 1L
    if (!isTRUE(rec$ok)) fails <- fails + 1L
    fps <- c(fps, as.character(rec$metrics$fingerprint %||% NA))                      # per call, also for cached answers
    ex[[i]] <- data.table(class = desc$class[i], text = trimws(as.character(unlist(rec$examples)))) }
  ex <- rbindlist(ex)[nzchar(text)]
  list(examples = ex, cost = list(calls = calls, tokens = tokens, seconds = secs, cache_share = if (nrow(desc)) hits / nrow(desc) else NA_real_, failures = fails,
                                  fingerprints = fingerprint_summary(fps)),
       prompt = pr$version, model = pcfg$model, provider = pcfg$provider)
}

# de-duplication against every real unique text (train and test files; every text role and the default document text)
synth_dedup <- function(cfg, root, ex) {
  loc <- proj_text_locale(cfg); nk <- function(x) proj_normalise_text(x, loc)
  files <- lapply(c(train = cfg$paths$train, test = cfg$paths$test), function(p) {
    rec <- proj_read_records(cfg, proj_path(root, p), label = FALSE)
    tt <- units_record_text(cfg, units_build(cfg, rec, label_col = NULL), proj_default_text_variant(cfg), rec)
    roles <- intersect(names(rec), unlist(units_role_cols(cfg), use.names = FALSE)); unique(c(nk(unlist(rec[, ..roles], use.names = FALSE)), nk(tt$text))) })
  ex <- copy(ex)[, key := nk(text)]
  ex[, `:=`(in_train = key %in% files$train, in_test = key %in% files$test)]
  dup <- duplicated(ex$key)
  list(kept = ex[!(in_train | in_test) & !dup, .(class, text)],
       dropped = ex[in_train | in_test, .(class, text, in_train, in_test)],
       counts = list(generated = nrow(ex), leakage_train = sum(ex$in_train), leakage_test = sum(ex$in_test), duplicates = sum(dup & !(ex$in_train | ex$in_test)),
                     kept = sum(!(ex$in_train | ex$in_test) & !dup)))
}

# the layer: kind "synthetic", per class the kept examples, UNUSABLE until coder review
synth_layer <- function(cfg, gen, dd) {
  content <- dd$kept[, .(code = class, div = class, text)]
  x <- .layer("synthetic", "synthetic", proj_default_variant_key(cfg), content,
              list(type = "llm synthetic examples", prompt = gen$prompt, model = gen$model, provider = gen$provider, dedup = dd$counts),
              gen$cost, declares = list(files = c("layers.R", "synthetic.R", "cost.R"), packages = c("data.table", "jsonlite")))
  x$review <- list(status = "pending", usable = FALSE, purpose = "synthetic-review", note = "training only after coder review (task 12); never evaluation")
  x
}
