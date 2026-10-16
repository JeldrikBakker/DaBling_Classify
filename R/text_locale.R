# R/text_locale.R -- ONE place for everything that would otherwise depend on the system locale (D-C4).
# Rules for the whole engine:
#   * lower-casing        -> txt_lower()  (stringi/ICU with an explicit locale; never base::tolower)
#   * sorting / ordering  -> txt_sort() / txt_order() (method = "radix": code-point order, NA last)
#   * factor levels, table(), split() on character keys -> txt_factor() / txt_table() / txt_split()
#   * word tokenisation   -> txt_tokenizer(locale) (ICU word breaks, explicit REAL locale: the project language)
#   * tie-breaking        -> always an explicit, fixed key (never "whatever the collation says")
# `unique()` and data.table `by=` keep order of first appearance and are locale-free; where a SORTED
# distinct set is needed use txt_sort(unique(x)). No side effects at source time.

# NB stringi silently ignores pseudo-locales such as "root"/"und"/"" and falls back to the *session*
# default (C.UTF-8 -> en_US_POSIX splits "m.v" into m|v, nl_NL keeps "m.v"), so a real locale is always
# passed. TXT_DEFAULT_LOCALE is used when a project declares no language.
TXT_DEFAULT_LOCALE <- "en_US"

txt_lower <- function(x, locale = TXT_DEFAULT_LOCALE) {
  x <- as.character(x)
  stringi::stri_trans_tolower(x, locale = locale)
}

# code-point (byte) order for character keys; numeric/integer keys keep their natural order.
txt_order <- function(..., decreasing = FALSE) order(..., decreasing = decreasing, method = "radix", na.last = TRUE)
txt_sort  <- function(x, decreasing = FALSE) x[txt_order(x, decreasing = decreasing)]

# factor with levels in radix order (the base default sorts levels with the locale collation)
txt_factor <- function(x) {
  x <- as.character(x)
  factor(x, levels = txt_sort(unique(x[!is.na(x)])))
}
txt_table <- function(x, ...) table(txt_factor(x), ...)
txt_split <- function(x, f, ...) split(x, txt_factor(f), ...)

# text2vec::word_tokenizer calls stringi with the *system default* locale; pin it to a real locale.
# (suppressWarnings: ICU notes that the break rules come from its root bundle -- harmless, and it
# would otherwise be emitted on every call.)
txt_tokenizer <- function(locale = TXT_DEFAULT_LOCALE) {
  force(locale)
  function(strings, ...) {
    res <- suppressWarnings(stringi::stri_split_boundaries(strings,
             opts_brkiter = stringi::stri_opts_brkiter(type = "word", locale = locale, skip_word_none = TRUE)))
    names(res) <- names(strings)
    res
  }
}
txt_word_tokenizer <- txt_tokenizer()

# warn (do not fail) when the session is not UTF-8: results no longer depend on it, but reading
# non-ASCII config / data in a non-UTF-8 session is still fragile (YAML parse errors).
txt_check_locale <- function() {
  ct <- Sys.getlocale("LC_CTYPE")
  if (!grepl("UTF-?8", ct, ignore.case = TRUE))
    warning("session locale '", ct, "' is not UTF-8: set LC_ALL=C.UTF-8 (or any UTF-8 locale) to read ",
            "non-ASCII configs/data. Results do not depend on the locale (D-C4).", call. = FALSE)
  invisible(ct)
}
