# starts a job that takes 15 s and ends (probe, task 17 part E+G)
a <- commandArgs(TRUE); code <- a[1]; root <- a[2]; source(file.path(code, "R", "proc_guard.R")); source(file.path(code, "R", "jobs.R"))
Sys.setenv(WB_CODE_ROOT = code); j <- job_new()
job_run(j, root, "steps", function() { for (i in 1:20) { cat("step", i, "\n"); Sys.sleep(1) }; "done" })
s <- readLines(file.path(root, "runs", "jobs", "supervisor.lock", "pid")); cat("starter", Sys.getpid(), "supervisor", s[1], "child", j$pid, "\n")
Sys.sleep(2); cat("supervisor alive just before the end:", job_supervisor_alive(root), "\n")
if (length(a) > 2) { cat("waiting\n"); Sys.sleep(60) }
