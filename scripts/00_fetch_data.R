# scripts/00_fetch_data.R -- fetch the raw data with SHA-256 verification.
#   Norwegian train/test parquet -> project root (read-only afterwards)
#   ESCO occupations (Hugging Face) -> data/raw/esco/
# Expected hashes live in config/data_checksums.tsv. A missing hash is computed on the first
# download and recorded there (trust-on-first-use; says so loudly); a mismatch stops the script.
# Existing files are never overwritten. No LLM calls, no secrets.


base <- "https://minio.lab.sspcloud.fr/projet-aiml4os-wp10/NorwayData"
items <- list(
  list(path = "train_norwaydata_2026-01-13.parquet", url = file.path(base, "train_norwaydata_2026-01-13.parquet")),
  list(path = "test_norwaydata_2026-01-13.parquet",  url = file.path(base, "test_norwaydata_2026-01-13.parquet")),
  list(path = "data/raw/esco/esco_occupations.jsonl",
       url  = "https://huggingface.co/datasets/danieldux/ESCO/resolve/main/esco_occupations.jsonl",
       prefix = "dec242a73229a58c"))   # docs/DECISIONS.md (only a prefix was recorded)

sums_file <- "config/data_checksums.tsv"
sums <- if (file.exists(sums_file)) read.delim(sums_file, stringsAsFactors = FALSE) else
  data.frame(path = character(), sha256 = character())
sha <- function(p) unname(tools::sha256sum(p))   # base R >= 4.5, no package needed
options(timeout = 3600)
status <- character()

for (it in items) {
  p <- it$path
  if (!file.exists(p)) {
    dir.create(dirname(p), showWarnings = FALSE, recursive = TRUE)
    tmp <- paste0(p, ".part")
    ok <- tryCatch({ utils::download.file(it$url, tmp, mode = "wb", quiet = TRUE); TRUE },
                   error = function(e) { message("DOWNLOAD FAILED: ", it$url, " -- ", conditionMessage(e)); FALSE })
    if (!ok) { status[p] <- "download failed (network)"; next }
    file.rename(tmp, p)
  }
  h <- sha(p); want <- sums$sha256[sums$path == p]
  if (length(want)) {
    if (h != want) stop(sprintf("SHA-256 MISMATCH for %s\n  expected %s\n  got      %s", p, want, h))
    status[p] <- "ok (matches recorded hash)"
  } else {
    if (!is.null(it$prefix) && !startsWith(h, it$prefix))
      stop(sprintf("SHA-256 of %s (%s) does not start with the DECISIONS prefix %s", p, h, it$prefix))
    sums <- rbind(sums, data.frame(path = p, sha256 = h))
    write.table(sums, sums_file, sep = "\t", quote = FALSE, row.names = FALSE)
    status[p] <- "ok (hash computed and RECORDED now: trust-on-first-use)"
  }
  cat(sprintf("%-45s %s  %s\n", p, h, status[p]))
}
cat("\n"); print(status)
if (any(grepl("failed", status))) quit(status = 1)
