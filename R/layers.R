# R/layers.R -- the LAYER framework of screen 2 (task 11 part A).
#
# A layer is a versioned piece of class description with provenance: id, kind, key (the title variant / language),
# source, version, cost record, inspection (automated checks, examples, seen_by / seen_at / seen_basis), weight and
# `declares` (v2 rule 8). Content: one row per code (code, div, text). Stored versions live under
# data/processed/<project>/layers/<id>_v<n>/ (content.parquet gitignored, manifest.json tracked); a version is never
# overwritten -- different content is a new version.
#
# Class texts for the methods are COMPOSED from a layer set (a "rung"): representation (one_vector per class or
# max_over_codes), tokenizer (word / stem; a setting of the rung, not a layer), and the layers in a fixed order.
# With weight 1 a composition is the historical concatenation: the non-empty parts joined by ". " (title first);
# weights other than 1 and negative evidence are a weighted sum of per-layer tf-idf vectors (task 11 part B) and are
# never applied silently. The task-05 ladder is defined as rungs over these layers and reproduces byte-identically.
#
# The SEEN LOCK: a layer whose stored version has not been marked seen cannot be composed into a run. The harness
# builds layer contents in memory (D-C5) and takes the inspection status from the stored manifest with the SAME
# content hash; a built content that matches no stored version is refused (fatal, as D-D5 for unit tables).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

LAYER_KINDS    <- c("titles", "titles_top", "notes_includes", "notes_excludes", "notes_full_legacy", "data_terms", "llm_keywords",
                    "llm_typical", "llm_excluded", "embeddings", "human", "human_excluded", "synthetic", "text_enrichment",
                    "neighbour_map")
# a NEIGHBOUR MAP (task 13 part 0b, reviewer decision): code -> the codes it is easily confused with, as codes only (the
# class enrichment v0.3's `excluded` codes; the LLM's exclusion texts were the neighbours' titles and are dropped).
# Content text = the neighbour codes joined by "; ". Never class text, never negative text: it is read by
# layer_neighbour_map() (top-2 tie-breaker, relatedness pairs) and goes through the seen lock like any layer.
LAYER_STRUCTURAL <- c("neighbour_map")
LAYER_NEGATIVE <- c("notes_excludes", "llm_excluded", "human_excluded")   # negative evidence: never positive text (part B)
LAYER_LEGACY   <- c("notes_full_legacy")
LAYER_LABEL_DERIVED <- c("data_terms", "embeddings")          # derived from train labels: a rung using them is supervised                     # only to reproduce M1_notes_maxcode; not selectable in designs
# fixed composition order (title first), as in the historical builders
LAYER_ORDER    <- c("titles", "notes_full_legacy", "notes_includes", "notes_excludes", "llm_keywords", "llm_typical", "llm_excluded", "data_terms",
                    "embeddings", "human", "synthetic")      # excludes: only as a low-weight positive layer (part C2)

# ---- the task-05 ladder as rungs (method ids stay) ---------------------------------------------------------------
# key: "default" = the project's default title variant; "second" = the second configured variant (M1_en)
LADDER <- list(
  M1_nb                 = list(rep = "one_vector",     tok = "word", key = "default", layers = "titles"),
  M1_en                 = list(rep = "one_vector",     tok = "word", key = "second",  layers = "titles"),
  M1_nb_maxcode         = list(rep = "max_over_codes", tok = "word", key = "default", layers = "titles"),
  M1_stem_maxcode       = list(rep = "max_over_codes", tok = "stem", key = "default", layers = "titles"),
  M1_notes_maxcode      = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_full_legacy")),
  M1_notes_incl_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_includes")),
  M2a_kw_maxcode        = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords")),
  M2a_full_maxcode      = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_includes", "llm_keywords", "llm_typical")))

# ---- part B rungs (new ids; not in the regression ladder) ---------------------------------------------------------
# neg: negative evidence -- score = cos(doc, positive code text) - weight * cos(doc, negative code text), per code, then
#      the max over codes; the weight is a pre-declared value of the rung (a dev sweep may vary it, never test)
# hier: hierarchy weights for the one-vector representation -- class vector = L2( sum_l w_l * L2(tf-idf(level-l text)) ),
#      levels from the top (titles_top = the class's own title) down to the code titles; preset or custom weights
NEG_WEIGHT <- 0.5
RUNGS_B <- list(
  M1_dt_maxcode             = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "data_terms")),
  M1_notes_incl_dt_maxcode  = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_includes", "data_terms")),
  M1_notes_incl_neg_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_includes"),
                                   neg = list(layers = "notes_excludes", weight = NEG_WEIGHT), selectable = FALSE),
  M2a_full_neg_maxcode      = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "notes_includes", "llm_keywords", "llm_typical"),
                                   neg = list(layers = c("notes_excludes", "llm_excluded"), weight = NEG_WEIGHT), selectable = FALSE),
  M1_emb_maxcode            = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "embeddings")),
  M1_nb_hier_equal          = list(rep = "one_vector", tok = "word", key = "default", layers = c("titles_top", "titles"), hier = "equal", selectable = FALSE),
  M1_nb_hier_123            = list(rep = "one_vector", tok = "word", key = "default", layers = c("titles_top", "titles"), hier = "1-2-3", selectable = FALSE),
  M1_nb_hier_248            = list(rep = "one_vector", tok = "word", key = "default", layers = c("titles_top", "titles"), hier = "2-4-8", selectable = FALSE))

# part D: compound splitting before stemming (the splitter is fitted on the train core in the rung's fit)
RUNGS_D <- list(M1_stem_split_maxcode = list(rep = "max_over_codes", tok = "stem_split", key = "default", layers = "titles"))

# part C: the Norwegian overlap experiment -- llm_keywords with its shared words dropped / down-weighted (1/n_classes)
RUNGS_C <- list(
  M2a_kw_drop_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords"), resolve = list(llm_keywords = "drop_shared")),
  M2a_kw_down_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c("titles", "llm_keywords"), resolve = list(llm_keywords = "downweight_shared")))

# part C2: graded weights (class-level IDF, relatedness) and the excludes as a low-weight positive layer
.kw  <- c("titles", "llm_keywords"); .full <- c("titles", "notes_includes", "llm_keywords", "llm_typical"); .incl <- c("titles", "notes_includes")
RUNGS_C2 <- list(
  M1_notes_incl_excl10_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c(.incl, "notes_excludes"), layer_weights = list(notes_excludes = 0.10)),
  M1_notes_incl_excl25_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c(.incl, "notes_excludes"), layer_weights = list(notes_excludes = 0.25)),
  M1_notes_incl_excl50_maxcode = list(rep = "max_over_codes", tok = "stem", key = "default", layers = c(.incl, "notes_excludes"), layer_weights = list(notes_excludes = 0.50)),
  M1_notes_incl_cidf_maxcode   = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .incl, weighting = list(kind = "class_idf", f = "sqrt")),
  M2a_kw_cidf_sqrt_maxcode     = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .kw,   weighting = list(kind = "class_idf", f = "sqrt")),
  M2a_kw_cidf_k_maxcode        = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .kw,   weighting = list(kind = "class_idf", f = "k")),
  M2a_full_cidf_sqrt_maxcode   = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .full, weighting = list(kind = "class_idf", f = "sqrt")),
  M1_notes_incl_rel_maxcode    = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .incl, weighting = list(kind = "relatedness", temperature = 0.05)),
  M2a_kw_rel_maxcode           = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .kw,   weighting = list(kind = "relatedness", temperature = 0.05)),
  M2a_full_rel_maxcode         = list(rep = "max_over_codes", tok = "stem", key = "default", layers = .full, weighting = list(kind = "relatedness", temperature = 0.10)))   # dev optimum
rm(.kw, .full, .incl)

# hierarchy weight presets, from the top level down (a run parameter: the rung names it, layers_used.json records it)
HIER_PRESETS <- list(equal = function(L) rep(1, L), `1-2-3` = function(L) as.numeric(seq_len(L)), `2-4-8` = function(L) 2^seq_len(L))
hier_weights <- function(preset, L, custom = NULL) {
  if (identical(preset, "custom")) { if (length(custom) != L) stop("HIER: custom weights need one value per level (", L, ")", call. = FALSE); return(as.numeric(custom)) }
  f <- HIER_PRESETS[[preset]]; if (is.null(f)) stop("HIER: unknown preset '", preset, "'", call. = FALSE); f(L)
}

# the variant key of a rung for a project
.rung_key <- function(cfg, spec) if (identical(spec$key, "second")) proj_class_variant_keys(cfg)[2] else proj_default_variant_key(cfg)

# ---- building layer contents (in memory; deterministic) ---------------------------------------------------------
# ct: build_class_text() result (code-level titles in ct$class_codes, in the engine's code order)
.layer <- function(id, kind, key, content, source, cost = NULL, declares = list(files = "layers.R", packages = "data.table")) {
  cn <- as.data.table(content)
  content <- cn[, .(code = as.character(code), div = as.character(div), text = as.character(text))]
  if (identical(kind, "neighbour_map") && "basis" %in% names(cn)) content[, basis := as.character(cn$basis)]   # notes / derived (task 13 part B)
  list(id = id, kind = kind, key = key, content = content, source = source,
       cost = cost %||% list(calls = 0L, tokens = 0L, seconds = 0, cache_share = NA_real_, failures = 0L),
       weight = 1, declares = declares, content_sha256 = .content_hash(content))
}

layers_build <- function(cfg, root, ct, train = NULL) {
  out <- list(); keys <- proj_class_variant_keys(cfg)
  src_titles <- list(type = proj_classification_source(cfg), from = cfg$paths$train,
                     columns = vapply(proj_class_variants(cfg), function(v) v$title_col, ""))
  for (k in keys[!is.na(keys)]) {
    cc <- ct$class_codes; out[[paste0("titles.", k)]] <- .layer(paste0("titles.", k), "titles", k, cc[, .(code, div, text = get(paste0("text_", k)))], src_titles)
  }
  key <- proj_default_variant_key(cfg)
  # the class's own title (top level of the skeleton, e.g. the division title from the Klass snapshot), for the
  # hierarchy-weighted one-vector rungs; absent when the skeleton has one level or no titles at the top
  sk <- tryCatch(skeleton_build(cfg, root), error = function(e) NULL)
  tcol <- paste0("title_", key)
  if (!is.null(sk) && nrow(sk$levels) >= 2L && tcol %in% names(sk$codes)) {
    top <- sk$codes[level == 1L, .(div = code, t = get(tcol))]; base <- unique(ct$class_codes[, .(code, div)])
    base[, text := top$t[match(div, top$div)]]
    if (any(!is.na(base$text))) out[[paste0("titles_top.", key)]] <- .layer(paste0("titles_top.", key), "titles_top", key, base[, .(code, div, text)],
        list(type = "skeleton top level", level = sk$levels$name[1], title_source = paste(txt_sort(unique(na.omit(sk$codes[level == 1L]$title_source))), collapse = ",")),
        declares = list(files = c("layers.R", "classification.R"), packages = c("data.table", "jsonlite")))
  }
  kp <- proj_path(root, cfg$paths$klass_notes %||% "")
  if (nzchar(cfg$paths$klass_notes %||% "") && file.exists(kp)) {
    cn <- build_class_codes_notes(ct$class_codes, kp, key)
    src <- list(type = "klass notes", file = cfg$paths$klass_notes, sha256 = digest::digest(file = kp, algo = "sha256"),
                rule = "ancestor-filled; includes/excludes split at the excludes heading (D-B12(3))")
    out$notes_full_legacy <- .layer("notes_full_legacy", "notes_full_legacy", key, cn[, .(code, div, text = notes_full)], src,
                                    declares = list(files = c("layers.R", "klass_notes.R"), packages = c("data.table", "jsonlite")))
    out$notes_includes <- .layer("notes_includes", "notes_includes", key, cn[, .(code, div, text = notes_incl)], src,
                                 declares = list(files = c("layers.R", "klass_notes.R"), packages = c("data.table", "jsonlite")))
    # one row per code (reviewer, part B): the code table repeats a code once per title variant in the data (704 rows
    # for 623 codes); the notes are a function of the code, so the duplicates carry nothing (negative evidence is matched by code)
    out$notes_excludes <- .layer("notes_excludes", "notes_excludes", key, unique(cn[, .(code, div, text = notes_excl)], by = "code"), src,
                                 declares = list(files = c("layers.R", "klass_notes.R"), packages = c("data.table", "jsonlite")))
    # task 13 part B (reviewer 2026-11-05): the codes the excludes NAME ("... grupperes under 85.1") are the official easily
    # confused codes -> a neighbour map, 0 calls; codes without such a reference get their hierarchy siblings, labelled derived
    nn <- notes_neighbour_content(unique(cn[, .(code, div, text = notes_excl)], by = "code"))
    out$notes_neighbours <- .layer("notes_neighbours", "neighbour_map", key, nn, modifyList(src, list(rule = "codes named in the excludes notes (a reference to a higher level = the codes under it); hierarchy siblings (same parent) for codes without, basis 'derived'")),
                                   declares = list(files = c("layers.R", "klass_notes.R"), packages = c("data.table", "jsonlite")))
  }
  ep <- proj_path(root, cfg$paths$class_enrich %||% "")
  if (nzchar(cfg$paths$class_enrich %||% "") && file.exists(ep)) {
    e <- as.data.table(pq_read(ep))
    base <- unique(ct$class_codes[, .(code, div)])
    src <- list(type = "llm class enrichment", file = cfg$paths$class_enrich, sha256 = digest::digest(file = ep, algo = "sha256"),
                prompt = cfg$classification$enrich_prompt %||% cfg$llm$prompt_versions$class_enrich %||% sub("^.*(class_enrich_v[0-9.]+)\\.parquet$", "\\1", cfg$paths$class_enrich),
                model = cfg$classification$enrich_model %||% cfg$llm$model %||% NA_character_)
    cost <- cfg$classification$enrich_cost %||% NULL
    pick <- function(col) { d <- merge(base, e[, .(code, v = get(col))], by = "code", all.x = TRUE); d[is.na(v), v := ""]; d[, .(code, div, text = v)] }
    out$llm_keywords <- .layer("llm_keywords", "llm_keywords", key, pick("keywords_text"), src, cost)
    out$llm_typical  <- .layer("llm_typical", "llm_typical", key, pick("typical_descriptions_text"), src, cost)
    if ("excluded_codes_text" %in% names(e)) {           # v0.3+: the codes only, as a neighbour map; the texts are not used
      out$llm_neighbours <- .layer("llm_neighbours", "neighbour_map", key, unique(pick("excluded_codes_text"), by = "code"), src, cost)
    } else if ("excluded_text" %in% names(e)) out$llm_excluded <- .layer("llm_excluded", "llm_excluded", key, pick("excluded_text"), src, cost)
  }
  out <- c(out, human_layers(cfg, root, ct))
  # data terms: only from a train core the caller passes (the harness's own, or layer_train_core() for Apply layers)
  if (!is.null(train)) out$data_terms <- data_terms_layer(cfg, ct, train$docs, train$labels, list(splits_version = train$splits_version %||% NA))
  out
}

# a stored version read back as a layer (for layers that are built only by an explicit, possibly costly call, e.g.
# embeddings): the latest version, or the given one
layer_load_stored <- function(cfg, root, id, version = NULL) {
  vs <- layer_versions(cfg, root, id); if (!length(vs)) return(NULL)
  m <- if (is.null(version)) layer_version_in_use(cfg, vs) else Filter(function(x) identical(as.integer(x$version), as.integer(version)), vs)[[1]]
  f <- file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, m$version), "content.parquet"); if (!file.exists(f)) return(NULL)
  x <- .layer(id, m$kind, m$key, pq_read(f), m$source, m$cost, m$declares)
  x
}

# the neighbour map from the excludes notes: every code-like token of a code's excludes text that is a code of the
# classification (or a higher level of it: then the codes under it) and not the code itself; basis "notes". A code whose
# excludes name no other code gets its hierarchy siblings (the codes with the same parent = the code without its last
# character), basis "derived". Project-agnostic: only the code set of the layer is used.
notes_neighbour_content <- function(ex) {
  ex <- as.data.table(ex); codes <- ex$code
  under <- function(t) { if (t %in% codes) return(t); h <- codes[startsWith(codes, t) & substr(codes, nchar(t) + 1L, nchar(t) + 1L) %in% c(".", as.character(0:9))]; h }
  refs <- lapply(seq_len(nrow(ex)), function(i) { tx <- ex$text[i] %||% ""; if (is.na(tx) || !nzchar(tx)) return(character())
    tk <- unique(regmatches(tx, gregexpr("(?<![0-9A-Za-z.])[0-9][0-9A-Za-z]*(?:\\.[0-9A-Za-z]+)*(?![0-9A-Za-z])", tx, perl = TRUE))[[1]])
    setdiff(unique(unlist(lapply(tk, under))), ex$code[i]) })
  parent <- function(cd) sub("\\.$", "", substr(cd, 1L, nchar(cd) - 1L))
  sib <- lapply(codes, function(cd) { p <- parent(cd); if (!nzchar(p)) return(character()); setdiff(codes[parent(codes) == p], cd) })
  has <- lengths(refs) > 0L
  data.table(code = codes, div = ex$div, text = vapply(seq_along(codes), function(i) paste(if (has[i]) refs[[i]] else sib[[i]], collapse = ";"), ""),
             basis = ifelse(has, "notes", ifelse(lengths(sib) > 0L, "derived", "none")))
}

# the neighbour map as pairs (code, neighbour, class, neighbour_class); only a SEEN layer (the seen lock); codes outside
# the layer's own code set and self-references are dropped. NULL when the project has no neighbour map.
layer_neighbour_map <- function(cfg, layers = cfg$.layers, id = "llm_neighbours") {
  L <- layers[[id]]; if (is.null(L)) return(NULL)
  if (!identical(L$kind, "neighbour_map")) stop("LAYER: '", id, "' is not a neighbour map", call. = FALSE)
  if (!isTRUE(L$seen)) stop(sprintf("LAYER LOCK: layer '%s' (%s) has not been marked seen; inspect it on the Enrich screen first", id, L$version_label %||% "not stored"), call. = FALSE)
  x <- L$content[nzchar(text)]; nb <- strsplit(x$text, ";", fixed = TRUE)
  d <- data.table(code = rep(x$code, lengths(nb)), neighbour = trimws(unlist(nb)), basis = rep(x$basis %||% rep("llm", nrow(x)), lengths(nb)))
  dv <- unique(L$content[, .(code, div)])
  d <- unique(d[nzchar(neighbour) & neighbour != code & neighbour %in% dv$code])
  d[, `:=`(class = dv$div[match(code, dv$code)], neighbour_class = dv$div[match(neighbour, dv$code)])][]
}

# ---- composing class texts for a rung --------------------------------------------------------------------------
# Returns the table the cosine methods read: one_vector -> (code = class, n_codes, text_<key>), as build_class_text's
# division table; max_over_codes -> (code, div, text_<key>) in the code-title order. Every used layer must be SEEN.
layer_compose <- function(cfg, spec, layers = cfg$.layers) {
  key <- .rung_key(cfg, spec); col <- paste0("text_", key)
  ids <- vapply(spec$layers, function(k) if (k %in% c("titles", "titles_top")) paste0(k, ".", key) else k, "")
  for (id in ids) { L <- layers[[id]]
    if (is.null(L)) layers_need(cfg, cfg$.root, id)         # registered, but its content is not on this machine: never silently left out
    if (is.null(L) && id != ids[1]) next                    # an absent optional layer (e.g. no notes for the project) adds nothing
    if (is.null(L)) stop("LAYER: no titles layer '", id, "' for this project", call. = FALSE)
    if (!isTRUE(L$seen)) stop(sprintf("LAYER LOCK: layer '%s' (%s) has not been marked seen; inspect it on the Enrich screen first", id,
                                      L$version_label %||% "not stored"), call. = FALSE)
    if (L$kind %in% LAYER_STRUCTURAL) stop("LAYER: '", id, "' is a neighbour map (codes), never class text", call. = FALSE)
    if (identical(L$kind, "synthetic")) stop("SYNTHETIC: layer '", id, "' is unusable until coder review (task 12); synthetic examples are training documents, never class text", call. = FALSE)
    if (L$kind %in% LAYER_NEGATIVE && !(as.numeric(spec$layer_weights[[id]] %||% 1) < 1))
      stop("LAYER: negative evidence '", id, "' is never positive text (only with an explicit layer weight < 1)", call. = FALSE)
  }
  rs <- .rung_resolutions(cfg, spec, layers)              # part C: overlap resolutions (drop / llm_assign on the text)
  for (id in names(rs)) layers[[id]]$content <- .resolution_apply_text(layers[[id]]$content, rs[[id]]$table)
  base <- layers[[ids[1]]]$content                       # titles, in the engine's code order (may repeat a code)
  extra <- ids[-1][vapply(ids[-1], function(i) !is.null(layers[[i]]), TRUE)]
  extra <- extra[order(match(vapply(extra, function(i) layers[[i]]$kind, ""), LAYER_ORDER))]
  if (identical(spec$rep, "one_vector")) {
    if (length(extra)) stop("LAYER: a one_vector composition with more than titles is a hierarchy rung (layer_levels)", call. = FALSE)
    d <- base[, .(n_codes = uniqueN(code), v = paste(unique(text[!is.na(text)]), collapse = "; ")), by = div]
    setnames(d, c("div", "v"), c("code", col)); d <- d[txt_order(code)]; return(d[])
  }
  txt <- base$text
  if (length(extra)) {
    parts <- lapply(extra, function(i) { x <- layers[[i]]$content; v <- x$text[match(base$code, x$code)]; v[is.na(v)] <- ""; v })
    has <- Reduce(`|`, lapply(parts, nzchar))
    joined <- do.call(paste, c(list(txt), parts, sep = "\x1f"))
    joined <- vapply(strsplit(joined, "\x1f", fixed = TRUE), function(p) paste(p[nzchar(p)], collapse = ". "), "")
    txt <- ifelse(has, joined, txt)                       # no extra text: the title as it is (a missing title stays missing)
  }
  out <- data.table(code = base$code, div = base$div); out[[col]] <- txt
  tf <- .resolution_term_factor(rs); if (length(tf)) setattr(out, "term_factor", tf)
  # part C2: the per-layer parts of every code text, for a weighted composition (only when the rung weights)
  if (!is.null(spec$weighting) || !is.null(spec$layer_weights)) {
    parts <- c(setNames(list(ifelse(is.na(base$text), "", base$text)), ids[1]),
               setNames(lapply(extra, function(i) { x <- layers[[i]]$content; v <- x$text[match(base$code, x$code)]; v[is.na(v)] <- ""; v }), extra))
    setattr(out, "parts", parts) }
  out[]
}

# the resolutions a rung names (spec$resolve = list(<layer id> = <resolution name>)), loaded from the attached layer's
# version folder; a resolution of a layer that is not in the rung is an error
.rung_resolutions <- function(cfg, spec, layers) {
  if (is.null(spec$resolve)) return(list())
  setNames(lapply(names(spec$resolve), function(id) { L <- layers[[id]]
    if (!(id %in% spec$layers)) stop("RESOLUTION: layer '", id, "' is not part of this rung", call. = FALSE)
    if (is.null(L)) stop("RESOLUTION: layer '", id, "' is not available in this project", call. = FALSE)
    if (is.null(L$version)) stop("RESOLUTION: layer '", id, "' has no stored version", call. = FALSE)
    resolution_load(cfg, cfg$.root, id, L$version, spec$resolve[[id]]) }), names(spec$resolve))
}
# down-weight factors (word -> factor; the smallest when several resolutions name a word)
.resolution_term_factor <- function(rs) {
  d <- rbindlist(lapply(rs, function(r) r$table[action == "downweight", .(term, factor)]))
  if (!nrow(d)) return(numeric()); d <- d[, .(factor = min(factor)), by = term]; setNames(d$factor, d$term)
}

# negative evidence of a rung: (code, div, text_<key>) in the positive table's code order, the negative layers' texts
# joined by ". " ("" where a code has none). Each negative layer must be seen; only LAYER_NEGATIVE kinds are allowed.
layer_compose_neg <- function(cfg, spec, layers = cfg$.layers, pos = layer_compose(cfg, spec, layers)) {
  key <- .rung_key(cfg, spec); col <- paste0("text_", key); ids <- spec$neg$layers
  parts <- lapply(ids, function(id) { L <- layers[[id]]; if (is.null(L)) { layers_need(cfg, cfg$.root, id); return(rep("", nrow(pos))) }
    if (!(L$kind %in% LAYER_NEGATIVE)) stop("LAYER: '", id, "' is not negative evidence", call. = FALSE)
    if (!isTRUE(L$seen)) stop(sprintf("LAYER LOCK: layer '%s' (%s) has not been marked seen; inspect it on the Enrich screen first", id, L$version_label %||% "not stored"), call. = FALSE)
    v <- L$content$text[match(pos$code, L$content$code)]; v[is.na(v)] <- ""; v })
  txt <- vapply(seq_len(nrow(pos)), function(i) paste(Filter(nzchar, vapply(parts, `[`, "", i)), collapse = ". "), "")
  out <- data.table(code = pos$code, div = pos$div); out[[col]] <- txt; out[]
}

# the level texts of a hierarchy rung (one vector per class): one table (code = class, text) per layer in the rung's
# order -- titles_top = the class title, titles = the code titles joined by "; " (as M1_nb); every layer seen
layer_levels <- function(cfg, spec, layers = cfg$.layers) {
  key <- .rung_key(cfg, spec)
  lapply(spec$layers, function(k) { id <- if (k %in% c("titles", "titles_top")) paste0(k, ".", key) else k; L <- layers[[id]]
    if (is.null(L)) stop("LAYER: hierarchy level '", id, "' is not available in this project", call. = FALSE)
    if (!isTRUE(L$seen)) stop(sprintf("LAYER LOCK: layer '%s' (%s) has not been marked seen; inspect it on the Enrich screen first", id, L$version_label %||% "not stored"), call. = FALSE)
    if (L$kind %in% LAYER_NEGATIVE) stop("LAYER: negative evidence '", id, "' is never positive text", call. = FALSE)
    d <- L$content[, .(text = paste(unique(text[!is.na(text) & nzchar(text)]), collapse = "; ")), by = .(code = div)][txt_order(code)]
    d[] })
}

# ---- stored versions: manifests (tracked) + content (gitignored) ------------------------------------------------
# every stored class-side layer of a project at its latest version, with its stored inspection (the Classes tab reads
# only this: no build at display time; Apply layers builds, inspects and stores). Document-side text layers are skipped.
# need: layers the caller cannot do without; when one is registered but its content is not on this machine: stop
layers_load_project <- function(cfg, root, need = character()) {
  layers_need(cfg, root, need)
  d <- list.dirs(layers_dir(cfg, root), recursive = FALSE); ids <- unique(sub("_v[0-9]+$", "", basename(d[grepl("_v[0-9]+$", basename(d))])))
  out <- list()
  for (id in ids) { vs <- layer_versions(cfg, root, id); if (!length(vs)) next; m <- layer_version_in_use(cfg, vs)
    if (identical(m$kind, "text_enrichment")) next
    x <- tryCatch(layer_load_stored(cfg, root, id), error = function(e) NULL); if (is.null(x)) next
    x$version <- m$version; x$version_label <- sprintf("%s_v%s", id, m$version); x$inspection <- m$inspection; x$seen <- isTRUE(m$inspection$seen)
    x$review <- m$review; out[[id]] <- x }
  out
}
layers_dir <- function(cfg, root = cfg$.root) file.path(dirname(units_project_dir(cfg, root)), "layers")
layer_versions <- function(cfg, root, id) {
  d <- list.dirs(layers_dir(cfg, root), recursive = FALSE); d <- d[startsWith(basename(d), paste0(id, "_v"))]
  m <- lapply(d, function(x) tryCatch(jsonlite::read_json(file.path(x, "manifest.json"), simplifyVector = TRUE), error = function(e) NULL))
  m <- Filter(Negate(is.null), m); m[order(vapply(m, function(x) as.integer(x$version), 0L))]
}

# the version of a layer the project uses: the latest one. For the LLM enrichment: the latest one made from the file the
# project config names, so that going back to an earlier enrichment file shows that file's layers (task 17 part D)
LAYER_FROM_ENRICHMENT <- c("llm_keywords", "llm_typical", "llm_neighbours", "llm_excluded")
.same_enrichment <- function(m, file) m$id %in% LAYER_FROM_ENRICHMENT && nzchar(file %||% "") && identical(gsub("\\", "/", m$source$file %||% "", fixed = TRUE), gsub("\\", "/", file, fixed = TRUE))
layer_version_in_use <- function(cfg, vs) {
  own <- Filter(function(m) .same_enrichment(m, cfg$paths$class_enrich), vs)
  if (length(own)) own[[length(own)]] else vs[[length(vs)]]
}

# the stored version with this content: the one in use when it has it, else the latest one that does (NULL: none)
.layer_match <- function(cfg, vs, sha) { if (!length(vs)) return(NULL)
  u <- layer_version_in_use(cfg, vs); if (identical(u$content_sha256, sha)) return(u)
  hit <- Filter(function(m) identical(m$content_sha256, sha), vs); if (length(hit)) hit[[length(hit)]] }

# Registered, not built here (task 17 part D): the manifests are in git, the content files are not. One row per class-side
# layer whose version in use has no content on this machine; by_apply: Apply layers can write it (embeddings and synthetic
# examples are built by an explicit step, an enrichment file the project no longer names is not read)
layers_unbuilt <- function(cfg, root) {
  d <- basename(list.dirs(layers_dir(cfg, root), recursive = FALSE)); ids <- unique(sub("_v[0-9]+$", "", d[grepl("_v[0-9]+$", d)]))
  rbindlist(c(list(data.table(id = character(), kind = character(), version = integer(), by_apply = logical())), lapply(ids, function(id) {
    vs <- layer_versions(cfg, root, id); if (!length(vs)) return(NULL); m <- layer_version_in_use(cfg, vs)
    if (identical(m$kind, "text_enrichment") || file.exists(file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, m$version), "content.parquet"))) return(NULL)
    dropped <- id == "llm_excluded" && any(vapply(layer_versions(cfg, root, "llm_neighbours"), function(x) .same_enrichment(x, cfg$paths$class_enrich), NA))   # v0.3+: a neighbour map instead
    data.table(id = id, kind = m$kind, version = as.integer(m$version), by_apply = !dropped && !m$kind %in% c("embeddings", "synthetic") && (!id %in% LAYER_FROM_ENRICHMENT || .same_enrichment(m, cfg$paths$class_enrich))) })))
}
layers_need <- function(cfg, root, ids) {
  if (!length(ids) || is.null(root)) return(invisible(TRUE))
  for (id in ids) { vs <- layer_versions(cfg, root, id); if (!length(vs)) next; m <- layer_version_in_use(cfg, vs)
    if (!file.exists(file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, m$version), "content.parquet")))
      stop(sprintf("LAYER: '%s' v%s is registered but its content is not on this machine; build it first (%s)", id, m$version,
                   if (identical(m$kind, "embeddings")) "scripts/11c_embeddings.R" else "Enrich, Classes, Apply layers; 0 LLM calls"), call. = FALSE) }
  invisible(TRUE)
}

# attach version, inspection and the seen flag from the stored manifest with the same content hash. A layer whose
# content matches no stored version gets seen = FALSE; when stored versions exist but none matches, the build differs
# from what was inspected: in a harness run that is fatal (strict = TRUE).
layers_attach <- function(cfg, root, layers, strict = FALSE, inherit = FALSE) {
  for (id in names(layers)) {
    vs <- layer_versions(cfg, root, id); hit <- Filter(function(m) identical(m$content_sha256, layers[[id]]$content_sha256), vs)
    if (length(hit)) { m <- .layer_match(cfg, vs, layers[[id]]$content_sha256)
      layers[[id]]$version <- m$version; layers[[id]]$version_label <- sprintf("%s_v%s", id, m$version)
      layers[[id]]$inspection <- m$inspection; layers[[id]]$seen <- isTRUE(m$inspection$seen)
      if (!is.null(m$cost)) layers[[id]]$cost <- m$cost
    } else if (inherit && length(vs)) {                   # sample mode: the sampled build cannot match; take the latest version's state
      m <- vs[[length(vs)]]; layers[[id]]$version <- m$version; layers[[id]]$version_label <- sprintf("%s_v%s (sample)", id, m$version)
      layers[[id]]$inspection <- m$inspection; layers[[id]]$seen <- isTRUE(m$inspection$seen); layers[[id]]$inherited <- TRUE
    } else {
      if (strict && length(vs)) stop(sprintf("HARD CHECK failed: layer '%s' as built differs from every stored version (%s); rebuild and inspect it (Enrich, Apply layers)",
                                             id, paste(sprintf("v%s", vapply(vs, function(m) as.character(m$version), "")), collapse = ", ")), call. = FALSE)
      layers[[id]]$seen <- FALSE
    }
  }
  layers
}

# write the layers of a project as stored versions (Apply layers): a content that equals the latest version is not
# written again; a different content becomes the next version (never overwritten), unseen until inspected. When that
# version's content files are not on this machine (a fresh clone holds the manifests only) they are written into its folder:
# no new version, the manifest and its seen flag stay (task 17 part D). An LLM layer belongs to its enrichment file: made
# again from an earlier file it is that file's version, made from a new file it is a new version, also with equal content.
# only: the ids to write (the others are built for the inspection context only; task 13 part B writes one new layer)
layers_write_project <- function(cfg, root, ct = NULL, progress = function(m) invisible(), data_terms = proj_labelled(cfg), extra = list(), only = NULL) {
  ct <- ct %||% build_class_text(cfg, train_path = proj_path(root, cfg$paths$train), out_path = tempfile(fileext = ".parquet"))
  train <- if (isTRUE(data_terms)) { progress("train core"); layer_train_core(cfg, root) } else NULL
  L <- c(layers_build(cfg, root, ct, train = train), extra); dir.create(layers_dir(cfg, root), recursive = TRUE, showWarnings = FALSE); out <- list()
  for (id in if (is.null(only)) names(L) else intersect(names(L), only)) { progress(id); x <- L[[id]]; vs <- layer_versions(cfg, root, id)
    same <- Filter(function(m) identical(m$content_sha256, x$content_sha256) && (if (id %in% LAYER_FROM_ENRICHMENT) .same_enrichment(m, x$source$file) else m$version == vs[[length(vs)]]$version), vs)
    if (length(same)) { m <- same[[length(same)]]; .layer_write_files(x, file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, m$version))); out[[id]] <- m; next }
    v <- if (length(vs)) max(vapply(vs, function(m) as.integer(m$version), 0L)) + 1L else 1L
    d <- file.path(layers_dir(cfg, root), sprintf("%s_v%d", id, v)); dir.create(d)
    .layer_write_files(x, d)
    m <- list(id = id, kind = x$kind, key = x$key, version = v, created = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), source = x$source,
              cost = x$cost, weight = x$weight, declares = x$declares, content_sha256 = x$content_sha256, n_codes = nrow(x$content),
              legacy = x$kind %in% LAYER_LEGACY, negative = x$kind %in% LAYER_NEGATIVE, review = x$review,
              inspection = c(layer_inspect(cfg, x, L), list(seen = FALSE, seen_by = NULL, seen_at = NULL, seen_basis = NULL)))
    jsonlite::write_json(m, file.path(d, "manifest.json"), auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA)
    out[[id]] <- m }
  out
}

# the content files of a layer version that are not there yet: content; terms (data terms: scores of the kept terms);
# vectors and selection (embeddings: class concept vectors). An existing file is never touched; written beside and renamed,
# so a job that is stopped leaves no half file
.layer_write_files <- function(x, d) for (k in c("terms", "vectors", "selection", "content")) { f <- file.path(d, paste0(k, ".parquet"))
  if (is.null(x[[k]]) || file.exists(f)) next
  tmp <- paste0(f, ".", Sys.getpid(), ".tmp"); arrow::write_parquet(x[[k]], tmp); if (!file.rename(tmp, f)) stop("LAYER: could not write ", f, call. = FALSE) }

# mark a stored version seen (who, when, on what basis) -- the only way through the seen lock
layer_mark_seen <- function(cfg, root, id, version, by, basis = "inspected on the Enrich screen") {
  f <- file.path(layers_dir(cfg, root), sprintf("%s_v%s", id, version), "manifest.json")
  m <- jsonlite::read_json(f, simplifyVector = FALSE)
  if (isTRUE(m$inspection$discarded)) stop(sprintf("LAYER: %s v%s was discarded after review (%s); it cannot be marked seen", id, version, m$inspection$review %||% ""), call. = FALSE)
  m$inspection$seen <- TRUE; m$inspection$seen_by <- by; m$inspection$seen_at <- format(Sys.time(), "%Y-%m-%d %H:%M:%S"); m$inspection$seen_basis <- basis
  jsonlite::write_json(m, f, auto_unbox = TRUE, pretty = TRUE, null = "null", digits = NA); invisible(m)
}

# ---- inspection: automated checks + examples (stored in the manifest; the "seen" flag is set by a person) ---------
.layer_terms <- function(x, locale) { w <- stringi::stri_split_regex(txt_lower(ifelse(is.na(x), "", x), locale), "[^\\p{L}\\p{N}]+")
  lapply(w, function(v) v[nchar(v) >= 3L]) }
layer_term_overlap <- function(cfg, x, by = c("div", "code")) {
  by <- match.arg(by); loc <- proj_text_locale(cfg)
  stopw <- tryCatch(stopwords::stopwords(proj_stopwords(cfg)), error = function(e) character())
  tt <- .layer_terms(x$content$text, loc)
  d <- data.table(cls = rep(x$content[[by]], lengths(tt)), term = unlist(tt))[!term %in% stopw]
  d <- unique(d)[, .(n_classes = .N, classes = paste(utils::head(txt_sort(cls), 30), collapse = ",")), by = term]
  d[order(-n_classes, term, method = "radix")][]
}
layer_inspect <- function(cfg, x, L = list(), n_examples = 20L) {
  if (x$kind %in% LAYER_STRUCTURAL) return(.inspect_neighbour_map(cfg, x, L, n_examples))
  loc <- proj_text_locale(cfg); txt <- x$content$text; ok <- !is.na(txt) & nzchar(trimws(txt))
  chk <- list(codes = nrow(x$content), empty = sum(!ok))
  # language of the layer text (same honest rule as the health check: a confusable top language is "uncertain")
  lc <- cfg$language$code %||% ""; want <- HEALTH_TEXTCAT[[lc]]
  if (requireNamespace("textcat", quietly = TRUE) && length(want) && sum(ok) >= 5L) {
    s <- utils::head(txt[ok][order(nchar(txt[ok]), decreasing = TRUE)], 200L); det <- table(textcat::textcat(s)) / length(s)
    top <- names(det)[which.max(det)]
    chk$language <- list(match_share = sum(det[names(det) %in% want]), top = top,
                         status = if (top %in% want) "match" else if (top %in% (HEALTH_CONFUSABLE[[lc]] %||% character())) "uncertain" else "differs")
  }
  # padding: terms per code and terms repeated within a code
  tt <- .layer_terms(txt, loc); nt <- lengths(tt)
  chk$terms_per_code <- as.list(stats::quantile(nt, c(0, .5, .9, 1), names = FALSE)); chk$codes_repeating_a_term <- sum(vapply(tt, anyDuplicated, 0L) > 0L)
  # codes or the classification's own name in the output
  codes <- unique(x$content$code); pat <- "\\b[0-9]{2}\\.[0-9]{1,3}\\b"
  chk$codes_in_text <- sum(grepl(pat, txt[ok], perl = TRUE))
  nm <- cfg$classification$name %||% ""
  chk$classification_terms_in_text <- if (nzchar(nm)) sum(grepl(txt_lower(strsplit(nm, " ")[[1]][1], loc), txt_lower(txt[ok], loc), fixed = TRUE)) else 0L
  # overlap between classes (part C resolves it)
  ov <- layer_term_overlap(cfg, x, "div")
  chk$shared_terms <- sum(ov$n_classes > 1L); chk$top_shared <- utils::head(ov[n_classes > 1L, .(term, n_classes)], 5L)
  # excludes text taken in positively (per code)
  ex <- L$notes_excludes
  if (!is.null(ex) && !(x$kind %in% LAYER_NEGATIVE)) {
    et <- .layer_terms(ex$content$text[match(x$content$code, ex$content$code)], loc)
    chk$codes_with_excluded_terms <- sum(mapply(function(a, b) length(intersect(a, b)) > 3L, tt, et))
  }
  # examples: before = the title, after = title + this layer
  ti <- L[[paste0("titles.", x$key)]]
  if (identical(x$kind, "data_terms") || identical(x$kind, "embeddings")) {   # per class: one example per class, not per code
    xc <- unique(x$content[, .(code = div, div, text)]); set.seed(1L); k <- sample.int(nrow(xc), min(n_examples, nrow(xc)))
    return(list(checks = chk, examples = data.table(code = xc$code[k], before = if (!is.null(ti)) vapply(xc$div[k], function(dv) paste(unique(ti$content[div == dv]$text), collapse = "; "), "") else NA_character_, after = xc$text[k])))
  }
  set.seed(1L); k <- sample.int(nrow(x$content), min(n_examples, nrow(x$content)))
  ex_tab <- data.table(code = x$content$code[k], before = if (!is.null(ti)) ti$content$text[match(x$content$code[k], ti$content$code)] else NA_character_,
                       after = txt[k])
  list(checks = chk, examples = ex_tab)
}

# a neighbour map: codes, not text -- checks on the pairs (unknown codes, self-references, symmetry, within / across
# classes) and examples with the neighbours' titles
.inspect_neighbour_map <- function(cfg, x, L, n_examples) {
  ct <- x$content; ok <- nzchar(ct$text); nb <- strsplit(ct$text, ";", fixed = TRUE); nb <- lapply(nb, trimws)
  d <- data.table(code = rep(ct$code, lengths(nb)), nb = unlist(nb))[nzchar(nb)]
  known <- d$nb %in% ct$code; d2 <- unique(d[known & nb != code])
  key <- paste(d2$code, d2$nb); rev <- paste(d2$nb, d2$code)
  dv <- ct$div[match(d2$nb, ct$code)]; own <- ct$div[match(d2$code, ct$code)]
  n <- lengths(nb)
  chk <- list(codes = nrow(ct), empty = sum(!ok), pairs = nrow(d2), unknown_codes = sum(!known), self_references = sum(d$nb == d$code),
              neighbours_per_code = as.list(stats::quantile(n[ok], c(0, .5, .9, 1), names = FALSE)), symmetric_share = round(mean(rev %in% key), 4),
              same_class_share = round(mean(dv == own), 4))
  ti <- L[[paste0("titles.", x$key)]]; tt <- function(cc) if (is.null(ti)) cc else paste(sprintf("%s %s", cc, ti$content$text[match(cc, ti$content$code)]), collapse = "; ")
  set.seed(1L); k <- sample.int(nrow(ct), min(n_examples, nrow(ct)))
  list(checks = chk, examples = data.table(code = ct$code[k], before = if (!is.null(ti)) ti$content$text[match(ct$code[k], ti$content$code)] else NA_character_,
                                           after = vapply(nb[k], tt, "")))
}

# ---- rungs as registered methods (ids stay) -----------------------------------------------------------------------
# fit composes the class texts from the seen layers (cfg$.layers, attached by the harness) and runs the existing
# cosine fit; prediction is unchanged
register_layer_method <- function(id, label, spec) {
  fit <- function(train_docs, train_labels, class_text, cfg) {
    key <- .rung_key(cfg, spec)
    if (!is.null(spec$hier)) {
      lv <- layer_levels(cfg, spec); w <- hier_weights(spec$hier, length(lv), cfg$enrich$hierarchy_custom)
      return(.cosine_hier_fit(train_docs, lv, w, cfg, key))
    }
    tab <- layer_compose(cfg, spec); tf <- attr(tab, "term_factor"); parts <- attr(tab, "parts")
    weigh <- if (!is.null(parts)) .weighting_counts(cfg, spec, parts, tab$div, cfg$.layers) else NULL
    if (!is.null(spec$neg)) tab$neg_text <- layer_compose_neg(cfg, spec, pos = tab)[[paste0("text_", key)]]
    if (identical(spec$rep, "one_vector")) .cosine_fit(train_docs, tab, cfg, key)
    else { tok <- switch(spec$tok %||% "word", stem = .stem_tok(cfg),
                         stem_split = { cm <- compound_model_for(cfg, cfg$.root, train_docs$text)   # learns from THIS train core; stored split table if the same model
                                        cat(sprintf("compound splitter: %d train words, split table %s\n", length(cm$freq), cm$split_table)); .stem_split_tok(cfg, cm) },
                         txt_tokenizer(proj_text_locale(cfg)))
      m <- .cosine_maxcode_fit(train_docs, class_text, cfg, key, tok = tok, codes = tab, term_factor = tf, weigh = weigh)
      if (!is.null(spec$neg)) m$neg_w <- as.numeric(spec$neg$weight); m }
  }
  # data terms are learned from train LABELS (and the embedding layer selects among them): such a rung is supervised
  register_method(id, label, fit, if (identical(spec$rep, "one_vector")) .cosine_predict else .cosine_maxcode_predict,
                  needs_labels = any(c(spec$layers, spec$neg$layers) %in% LAYER_LABEL_DERIVED), needs_llm = FALSE)
  m <- get_method(id); m$rung <- spec; m$selectable <- !identical(spec$selectable, FALSE)   # measured negative results: not selectable in designs
  assign(id, m, envir = method_registry); invisible(id)
}

# the background job behind "Apply layers"
layers_job <- function(root, cfg_path, engine_root = root) {
  setwd(root); source(file.path(engine_root, "R", "load_engine.R")); load_engine(engine_root)
  cfg <- load_config(path = cfg_path, root = root)
  w <- layers_write_project(cfg, root, progress = function(m) job_progress(stage = m))
  cat(sprintf("layers: %s\n", paste(sprintf("%s v%s", names(w), vapply(w, function(m) as.character(m$version), "")), collapse = ", ")))
  invisible(TRUE)
}
