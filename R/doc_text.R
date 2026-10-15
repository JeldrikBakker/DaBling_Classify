# R/doc_text.R -- the single document-text definition used by EVERY method (D-B6),
# plus the activity-text normalisation used for the seen/unseen flag (D-B1).
# No side effects at source time. (Canonical home of build_document_text(); the LLM
# scripts source this file.)

# D-B6: company_activity, then company_purpose when non-empty and not identical.
build_document_text <- function(activity, purpose) {
  a <- if (length(activity) == 0L || is.na(activity)) "" else trimws(activity)
  p <- if (length(purpose)  == 0L || is.na(purpose))  "" else trimws(purpose)
  if (nzchar(p) && !identical(tolower(p), tolower(a))) paste0(a, "\n", p) else a
}

# Vectorised over an activity column.
build_document_text_vec <- function(activity, purpose) {
  mapply(build_document_text, activity, purpose, USE.NAMES = FALSE)
}

# Text-field ablation variants (task 03 part B):
#  - "activity"              : company_activity only
#  - "activity_purpose"      : D-B6 (activity + purpose), the main variant
#  - "activity_purpose_name" : D-B6 text with company_name appended
build_doc_text_variant <- function(activity, purpose, name,
                                   variant = "activity_purpose") {
  a <- ifelse(is.na(activity), "", trimws(activity))
  if (variant == "activity") return(a)
  base <- build_document_text_vec(activity, purpose)
  if (variant == "activity_purpose") return(base)
  if (variant == "activity_purpose_name") {
    nm <- ifelse(is.na(name), "", trimws(name))
    return(ifelse(nzchar(nm), paste0(base, "\n", nm), base))
  }
  stop("unknown text variant: ", variant)
}

# D-B1 normalisation for the seen/unseen flag: lower-case, collapse whitespace,
# strip trailing punctuation/whitespace. Vectorised.
normalise_activity <- function(x) {
  x <- ifelse(is.na(x), "", x)
  x <- tolower(x)
  x <- gsub("\\s+", " ", x, perl = TRUE)
  x <- trimws(x)
  x <- sub("[[:punct:][:space:]]+$", "", x)  # strip trailing punctuation
  x
}
