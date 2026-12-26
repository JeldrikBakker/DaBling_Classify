# temporary: does renv's sandbox lock stay behind on Windows, and does a job then hang?
say <- function(...) { cat(format(Sys.time(), "%H:%M:%S"), ..., "\n"); flush(stdout()) }
sb <- renv:::renv_paths_sandbox(); lock <- paste0(sb, ".lock"); say("lock path", lock, "| now there:", dir.exists(lock)); if (dir.exists(lock)) say(readLines(file.path(lock, "owner")))
start <- function(sandbox) callr::r_bg(function() { 1 }, env = c(callr::rcmd_safe_env(), RENV_CONFIG_SANDBOX_ENABLED = sandbox))
wait <- function(ps, s) { t0 <- Sys.time(); while (any(vapply(ps, function(p) p$is_alive(), TRUE)) && difftime(Sys.time(), t0, units = "secs") < s) Sys.sleep(0.1); vapply(ps, function(p) p$is_alive(), TRUE) }
plant <- function() { dir.create(lock, recursive = TRUE); writeLines(c(sprintf("Host: %s", Sys.info()[["nodename"]]), sprintf("Pid: %i", Sys.getpid())), file.path(lock, "owner")) }
unlink(lock, recursive = TRUE); plant()
for (s in c("TRUE", "FALSE")) { p <- start(s); a <- wait(list(p), 90); say("lock of a living process, sandbox", s, ": still waiting after 90 s:", a); p$kill_tree() }
con <- file(file.path(lock, "owner"), "r"); say("unlink while the owner file is open, status", unlink(lock, recursive = TRUE, force = TRUE), "| lock still there:", dir.exists(lock), "| owner still there:", file.exists(file.path(lock, "owner"))); close(con); unlink(lock, recursive = TRUE)
left <- 0; n <- 0; hung <- 0; t0 <- Sys.time()
while (difftime(Sys.time(), t0, units = "mins") < 14) { n <- n + 1; ps <- lapply(1:3, function(i) start("TRUE")); a <- wait(ps, 75); if (any(a)) { hung <- hung + sum(a); say("round", n, "waiting:", sum(a), "| owner:", paste(readLines(file.path(lock, "owner")), collapse = " "), "| pids:", paste(vapply(ps, function(p) p$get_pid(), 1L), collapse = " "), "| me", Sys.getpid()) }
  for (p in ps) p$kill_tree(); if (dir.exists(lock)) { left <- left + 1; say("round", n, "lock left behind:", paste(tryCatch(readLines(file.path(lock, "owner")), error = function(e) "no owner"), collapse = " "), "| pids:", paste(vapply(ps, function(p) p$get_pid(), 1L), collapse = " ")); unlink(lock, recursive = TRUE, force = TRUE) } }
say("rounds of 3:", n, "| locks left behind:", left, "| processes that hung:", hung)
