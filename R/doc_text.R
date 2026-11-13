# R/doc_text.R -- the single document-text definition used by EVERY method (D-B6),
# plus the activity-text normalisation used for the seen/unseen flag (D-B1).
# No side effects at source time. (Canonical home of build_document_text(); the LLM
# scripts source this file.)

# D-B6: company_activity, then company_purpose when non-empty and not identical.
build_document_text <- function(activity, purpose) {
  a <- if (length(activity) == 0L || is.na(activity)) "" else trimws(activity)
  p <- if (length(purpose)  == 0L || is.na(purpose))  "" else trimws(purpose)
  if (nzchar(p) && !identical(txt_lower(p), txt_lower(a))) paste0(a, "\n", p) else a
}

# Vectorised over an activity column.
build_document_text_vec <- function(activity, purpose) {
  mapply(build_document_text, activity, purpose, USE.NAMES = FALSE)
}

# D-B1 normalisation for the seen/unseen flag: lower-case, collapse whitespace,
# strip trailing punctuation/whitespace. Vectorised.
normalise_activity <- function(x) proj_normalise_text(x)   # one definition (D-C3); kept for the scripts/tests that call it
