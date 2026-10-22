# R/layers_human.R -- the HUMAN layer (task 11 part B): edits a person makes from the class table, and the examples
# the class panel shows.
#
# Edits: add text, synonyms, an exclusion, or a new class -- each stored with user, date and reason in
# data/processed/<project>/layers/human_edits.json (tracked: small, and it is the provenance). Text and synonyms form
# the positive `human` layer; exclusions form the negative `human_excluded` layer (negative evidence, never positive
# text); a new class is stored and listed but does not enter a layer: it changes the label space, which is a design
# decision of task 13. Removing an edit keeps it in the file, marked removed (who, when).
#
# Examples: drawn from the TRAIN and DEV splits only, each labelled with its set; the test set is never read here
# (a test proves it).
# No side effects at source time.

suppressMessages({library(data.table)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

HUMAN_EDIT_TYPES <- c("text", "synonyms", "exclusion", "new_class")
human_edits_path <- function(cfg, root = cfg$.root) file.path(layers_dir(cfg, root), "human_edits.json")

human_edits <- function(cfg, root = cfg$.root, include_removed = FALSE) {
  p <- human_edits_path(cfg, root)
  empty <- data.table(id = integer(), code = character(), type = character(), text = character(), user = character(), at = character(),
                      reason = character(), parent = character(), removed = logical(), removed_by = character(), removed_at = character())
  if (!file.exists(p)) return(empty)
  e <- jsonlite::read_json(p, simplifyVector = FALSE)$edits
  if (!length(e)) return(empty)
  d <- rbindlist(lapply(e, function(x) data.table(id = as.integer(x$id), code = x$code, type = x$type, text = x$text, user = x$user, at = x$at,
                                                   reason = x$reason, parent = x$parent %||% NA_character_, removed = isTRUE(x$removed),
                                                   removed_by = x$removed_by %||% NA_character_, removed_at = x$removed_at %||% NA_character_)))
  if (!include_removed) d <- d[removed == FALSE]
  d[]
}

.human_write <- function(cfg, root, d) {
  dir.create(dirname(human_edits_path(cfg, root)), recursive = TRUE, showWarnings = FALSE)
  jsonlite::write_json(list(project = cfg$project$name %||% NA, edits = lapply(seq_len(nrow(d)), function(i) as.list(d[i]))),
                       human_edits_path(cfg, root), auto_unbox = TRUE, pretty = TRUE, null = "null", na = "null")
}

# add an edit; `code` is a class (target level) or a code of the skeleton; a new class names its parent (or NA)
human_edit_add <- function(cfg, root, code, type, text, user, reason, parent = NA_character_) {
  type <- match.arg(type, HUMAN_EDIT_TYPES)
  if (!nzchar(trimws(text %||% ""))) stop("HUMAN: an edit needs a text", call. = FALSE)
  if (!nzchar(trimws(reason %||% ""))) stop("HUMAN: an edit needs a reason", call. = FALSE)
  if (!nzchar(trimws(user %||% ""))) stop("HUMAN: an edit needs a user", call. = FALSE)
  d <- human_edits(cfg, root, include_removed = TRUE)
  new <- data.table(id = if (nrow(d)) max(d$id) + 1L else 1L, code = as.character(code), type = type, text = trimws(text), user = user,
                    at = format(Sys.time(), "%Y-%m-%d %H:%M:%S"), reason = trimws(reason), parent = as.character(parent), removed = FALSE,
                    removed_by = NA_character_, removed_at = NA_character_)
  .human_write(cfg, root, rbind(d, new)); invisible(new)
}
human_edit_remove <- function(cfg, root, id, user) {
  d <- human_edits(cfg, root, include_removed = TRUE); if (!id %in% d$id) stop("HUMAN: no edit ", id, call. = FALSE)
  k <- which(d$id == id); d$removed[k] <- TRUE; d$removed_by[k] <- user; d$removed_at[k] <- format(Sys.time(), "%Y-%m-%d %H:%M:%S")
  .human_write(cfg, root, d); invisible(d[k])
}

# the two layers built from the edits (NULL when there are none of that sign). An edit on a class applies to every
# code of the class; an edit on a code to that code. Texts of several edits are joined by ". " in edit order.
human_layers <- function(cfg, root, ct) {
  d <- human_edits(cfg, root); out <- list(); if (!nrow(d)) return(out)
  base <- unique(ct$class_codes[, .(code, div)]); key <- proj_default_variant_key(cfg)
  src <- list(type = "human edits", file = sub(paste0("^", normalizePath(root, mustWork = FALSE), "/?"), "", human_edits_path(cfg, root)),
              edits = d$id, users = unique(d$user))
  mk <- function(types) { e <- d[type %in% types]; if (!nrow(e)) return(NULL)
    t <- vapply(seq_len(nrow(base)), function(i) { hit <- e[code == base$code[i] | code == base$div[i]]; paste(hit$text, collapse = ". ") }, "")
    base[, .(code, div, text = t)] }
  pos <- mk(c("text", "synonyms")); neg <- mk("exclusion")
  dec <- list(files = c("layers.R", "layers_human.R"), packages = c("data.table", "jsonlite"))
  if (!is.null(pos)) out$human <- .layer("human", "human", key, pos, c(src, list(sign = "positive")), declares = dec)
  if (!is.null(neg)) out$human_excluded <- .layer("human_excluded", "human_excluded", key, neg, c(src, list(sign = "negative")), declares = dec)
  out
}

# examples for a class from TRAIN and DEV only (never test): the most frequent unique texts first, with their set.
class_examples <- function(cfg, root, class, n = 10L, sets = c("train", "dev")) {
  if (!all(sets %in% c("train", "dev"))) stop("EXAMPLES: only train and dev examples are ever shown (asked: ", paste(sets, collapse = ","), ")", call. = FALSE)
  splits_dir <- file.path(root, cfg$paths$splits %||% "splits"); v <- cfg$setup$splits_version
  if (!is.null(v) && !identical(v, "v1")) splits_dir <- file.path(splits_dir, "versions", v)
  train_path <- proj_path(root, cfg$paths$train)
  sp <- splits_load(cfg, dir = splits_dir, train_path = train_path, test_path = proj_path(root, cfg$paths$test))
  tr <- sp$train[split %in% sets & div2 == class]            # only the train file's sets; sp$test is never used
  if (!nrow(tr)) return(data.table(set = character(), text = character(), records = integer()))
  rec <- proj_read_records(cfg, train_path)
  tt <- units_record_text(cfg, units_build(cfg, rec), cfg$text$default_variant %||% "activity_purpose", rec)
  if (identical(sp$manifest$layout, "pooled")) { rt <- proj_read_records(cfg, proj_path(root, cfg$paths$test))   # records the version moved into train/dev
    tt <- rbind(tt, units_record_text(cfg, units_build(cfg, rt), cfg$text$default_variant %||% "activity_purpose", rt)) }
  x <- merge(tr[, .(orgnr, set = split)], tt, by = "orgnr")[!is.na(text) & nzchar(text)]
  x <- x[, .(records = .N), by = .(set, text)][order(-records, set, text, method = "radix")]
  utils::head(x, n)[]
}
