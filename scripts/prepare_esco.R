# scripts/prepare_esco.R -- build the SECOND (non-NACE) project's data from the public ESCO/ISCO
# occupations set (task 08 part B, point 5). Source: danieldux/ESCO on Hugging Face
# (esco_occupations.jsonl). Each record is one ESCO occupation mapped to its ISCO-08 code. We turn it
# into a text-to-code dataset: document = occupation name (+ description); label = the 4-digit ISCO
# unit-group code (target rule truncates it to the 2-digit sub-major group, as NACE does to 2 digits);
# class titles = the official ISCO group titles. Language is English (a different language + stemmer +
# stopwords than the Norwegian case, which is the point). Writes gitignored train/test parquets.
# The data are NOT committed (data/ is gitignored); only config/esco_isco.yml is.
suppressMessages({library(jsonlite); library(data.table); library(arrow)})

src  <- "data/raw/esco/esco_occupations.jsonl"
stopifnot(file.exists(src))
raw  <- as.data.table(jsonlite::stream_in(file(src), verbose = FALSE))

d <- raw[, .(
  esco_id     = sprintf("esco_%05d", .I),
  occupation  = trimws(as.character(ESCO_OCCUPATION)),
  description = trimws(as.character(ESCO_DESCRIPTION)),
  isco_code   = sprintf("%04s", trimws(as.character(ISCO_CODE_4))),   # 4-digit unit group
  isco_title  = trimws(as.character(ISCO_LABEL_4)),                   # official group title (class text)
  lang        = as.character(LANGUAGE))]
d <- d[nzchar(occupation) & grepl("^[0-9]{4}$", isco_code) & nzchar(isco_title)]
d[, isco2 := substr(isco_code, 1, 2)]

# stratified 75/25 train/test split on the 2-digit group (seed 1); keep >=1 train row per group.
set.seed(1)
d[, .rid := .I]
test_ids <- d[, {
  n <- .N; k <- if (n <= 1L) 0L else max(1L, floor(n * 0.25))
  if (k == 0L) integer(0) else sample(.rid, k)
}, by = isco2]$V1
d[, split := ifelse(.rid %in% test_ids, "test", "train")]

dir.create("data/processed/esco", showWarnings = FALSE, recursive = TRUE)
cols <- c("esco_id", "occupation", "description", "isco_code", "isco_title", "lang")
write_parquet(d[split == "train", ..cols], "data/processed/esco/train.parquet")
write_parquet(d[split == "test",  ..cols], "data/processed/esco/test.parquet")

cat(sprintf("ESCO prepared: %d records -> train %d / test %d ; %d 4-digit codes, %d 2-digit groups\n",
            nrow(d), d[split=="train", .N], d[split=="test", .N],
            data.table::uniqueN(d$isco_code), data.table::uniqueN(d$isco2)))
cat("2-digit group sizes (train): min/median/max =",
    paste(quantile(d[split=="train", .N, by=isco2]$N, c(0,.5,1)), collapse="/"), "\n")
