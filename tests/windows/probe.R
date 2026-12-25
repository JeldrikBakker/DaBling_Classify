# Task 17 part B: what Windows does, measured before anything is fixed (run by the windows workflow, input `probe`).
# Everything happens in tempdir(). 0 LLM calls, no test set.
suppressMessages(library(arrow)); say <- function(...) cat(sprintf(...), "\n", sep = "")
try1 <- function(label, e) say("%-70s %s", label, tryCatch({ v <- force(e); if (identical(v, FALSE)) "FALSE" else "ok" }, warning = function(w) paste("WARNING", conditionMessage(w)), error = function(x) paste("ERROR", substr(gsub("\n", " ", conditionMessage(x)), 1, 230))))
say("TMP=%s | TEMP=%s | TMPDIR=%s", Sys.getenv("TMP"), Sys.getenv("TEMP"), Sys.getenv("TMPDIR")); say("tempdir()                = %s", tempdir())
say("normalizePath(tempdir()) = %s", normalizePath(tempdir())); owd <- setwd(tempdir()); say("getwd() in tempdir()     = %s", getwd()); setwd(owd)
say("--- parquet"); d <- data.frame(id = as.character(1:50000), x = runif(50000))
for (mm in c(TRUE, FALSE)) for (copy in c(FALSE, TRUE)) { f <- tempfile(fileext = ".parquet"); write_parquet(d, f); k <- read_parquet(f, mmap = mm); if (copy) k <- data.table::as.data.table(k)
  l <- sprintf("read with mmap=%s%s, result still held: ", mm, if (copy) ", as.data.table" else "")
  try1(paste0(l, "overwrite"), write_parquet(d[1:10, ], f)); g <- paste0(f, ".tmp"); write_parquet(d[1:20, ], g)
  try1(paste0(l, "rename a new file over it"), file.rename(g, f)); try1(paste0(l, "unlink"), { unlink(f); !file.exists(f) }); invisible(k$id[1]) }
f <- tempfile(fileext = ".parquet"); write_parquet(d, f); k <- as.data.frame(lapply(read_parquet(f), function(v) v[1:5])); rm(k)
try1("read with mmap=TRUE, result dropped, no gc: overwrite", write_parquet(d[1:10, ], f)); invisible(gc()); try1("the same after gc()", write_parquet(d[1:10, ], f))
say("--- system2(env =)"); rs <- file.path(R.home("bin"), "Rscript")
s <- tempfile(fileext = ".R"); writeLines("cat('script ran, LC_ALL=', Sys.getenv('LC_ALL'), '\\n')", s)
show <- function(l, o) say("%s\n    status %s | %s", l, attr(o, "status") %||% 0L, paste(o, collapse = " | ")); `%||%` <- function(a, b) if (is.null(a)) b else a
show("system2(Rscript, script, env = 'LC_ALL=C.UTF-8')", suppressWarnings(system2(rs, s, stdout = TRUE, stderr = TRUE, env = "LC_ALL=C.UTF-8")))
show("system2(Rscript, script)", suppressWarnings(system2(rs, s, stdout = TRUE, stderr = TRUE)))
h <- c(file.path(getwd(), "scripts", "02_harness.R"), "--method", "M1_stem_split_maxcode", "--full")
show("02_harness.R --full without a reason, env = 'LC_ALL=C.UTF-8' (as the test does)", utils::tail(suppressWarnings(system2(rs, h, stdout = TRUE, stderr = TRUE, env = "LC_ALL=C.UTF-8")), 4))
show("02_harness.R --full without a reason, no env", utils::tail(suppressWarnings(system2(rs, h, stdout = TRUE, stderr = TRUE)), 4))
