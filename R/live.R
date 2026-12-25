# R/live.R -- screens that hold still (task 17 part C). A page is built once per project, language or real change of its
# data; whatever follows a job, a file or a choice sits in a small output of its own. Two helpers do the work:
#   wb_watch()  a value that is re-read when something MAY have changed (a job started or ended, a timer, a reactive it
#               reads) but wakes its readers only when the value really DIFFERS; idle screens are therefore never redrawn
#   wb_keeper() keeps what the user filled in when an output with inputs has to be redrawn after all
# No side effects at source time. (Needs shiny.)

# read:   a function without arguments; reactives read in it count (project, st$tick, ...)
# job:    the app's job object: read again when its state changes (start, end, the next job of the queue)
# every:  also read again every so many milliseconds (0 = no timer): for files that others write
# screen: the full id of an output of the screen; nothing is read while it is hidden, and it is read again when shown
# Returns a function (a reactive value). An error in read() is raised in the readers, as with a reactive.
wb_watch <- function(read, job = NULL, every = 0, screen = NULL, session = shiny::getDefaultReactiveDomain()) {
  v <- shiny::reactiveVal(NULL)
  shiny::observe({
    if (!is.null(screen) && !isFALSE(session$clientData[[paste0("output_", screen, "_hidden")]])) return()
    if (!is.null(job)) job$state
    if (every > 0) shiny::invalidateLater(every, session)
    x <- tryCatch(read(), error = function(e) structure(list(message = conditionMessage(e)), class = "wb_watch_error"))
    v(x)                                     # reactiveVal: no signal when the new value is identical
  }, priority = 50)                          # before the outputs of the same flush
  function() { x <- v(); if (inherits(x, "wb_watch_error")) stop(x$message, call. = FALSE); x }
}

# files as a value: path, size and time of every file (folders with everything in them); cheap, no file is read
wb_stamp <- function(paths) {
  d <- paths[dir.exists(paths)]
  f <- c(setdiff(paths, d), unlist(lapply(d, list.files, recursive = TRUE, full.names = TRUE, all.files = TRUE)))
  i <- file.info(f, extra_cols = FALSE); paste(f, i$size, format(as.numeric(i$mtime), digits = 17))
}

# keep <- wb_keeper(input); keep(id, default, scope): the default when the input is drawn for the first time in this scope
# (a batch, a layer version, a unit, ...), after that what the user filled in. group = TRUE: nothing ticked stays nothing.
wb_keeper <- function(input) {
  seen <- list()
  function(id, default, scope = "", group = FALSE) {
    s <- paste(scope, collapse = "|"); again <- identical(seen[[id]], s); seen[[id]] <<- s
    if (!again) return(default)
    shiny::isolate({ v <- input[[id]]
      if (!is.null(v)) v else if (group && id %in% names(input)) character() else default })
  }
}
