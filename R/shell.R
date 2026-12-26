# R/shell.R -- the app shell (task 09 part A): header, stepper, status card, job status bar, Previous/Next
# bar and the screen skeletons. Visual contract: docs/design/workbench_mockup.html. Every string comes from
# i18n(); the builders are plain functions returning htmltools tags (testable without a running app).
# Navigation is a flat sequence of (screen, sub-tab) so that Previous/Next follow the mockup order:
#   Data -> Setup -> Classes -> Texts -> Batches -> Coding -> Design -> Results.
# No side effects at source time. (Needs shiny; load after load_engine().)

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

WB_STEPS <- c("data", "enrich", "label", "design", "results")
WB_SUBS  <- list(data = c("data", "setup"), enrich = c("classes", "texts"), label = c("batches", "coding"))
WB_TASK  <- list(data = "task_10", enrich = "task_11", label = "task_12", design = "task_13", results = "task_14")

wb_nav_sequence <- function() {
  rows <- lapply(WB_STEPS, function(s) {
    subs <- WB_SUBS[[s]]
    data.frame(screen = s, sub = if (is.null(subs)) "" else subs, stringsAsFactors = FALSE)
  })
  do.call(rbind, rows)
}

# position of (screen, sub) in the sequence; a screen without sub-tabs has sub ""
.wb_pos <- function(screen, sub = "") {
  sq <- wb_nav_sequence()
  if (!nzchar(sub %||% "") && !is.null(WB_SUBS[[screen]])) sub <- WB_SUBS[[screen]][1]
  which(sq$screen == screen & sq$sub == (sub %||% ""))[1]
}
wb_nav_next <- function(screen, sub = "") {
  sq <- wb_nav_sequence(); i <- .wb_pos(screen, sub)
  if (is.na(i) || i >= nrow(sq)) NULL else as.list(sq[i + 1L, ])
}
wb_nav_prev <- function(screen, sub = "") {
  sq <- wb_nav_sequence(); i <- .wb_pos(screen, sub)
  if (is.na(i) || i <= 1L) NULL else as.list(sq[i - 1L, ])
}
# the human title of a navigation target: the sub-tab title if there is one, else the screen title
wb_nav_title <- function(target, lang = NULL) {
  if (nzchar(target$sub)) i18n(paste0("sub.", target$screen, ".", target$sub), lang = lang)
  else i18n(paste0("title.", target$screen), lang = lang)
}

.wb_go_js <- function(screen, sub = "") sprintf("Shiny.setInputValue('wb_goto', '%s|%s', {priority: 'event'})", screen, sub)

wb_format_duration <- function(secs) {
  if (is.null(secs) || is.na(secs)) return("—")
  secs <- round(secs); sprintf("%d:%02d", secs %/% 60L, secs %% 60L)
}

# ? help icon; the text is an i18n key
wb_help <- function(key, lang = NULL) shiny::tags$span(class = "wb-help", title = i18n(key, lang = lang), "?")

wb_header_ui <- function(project_name, lang = "en") {
  shiny::tags$header(class = "wb-header",
    shiny::tags$span(class = "brand", i18n("brand", lang = lang)),
    shiny::tags$span(class = "proj", if (is.na(project_name %||% NA)) i18n("header.no_project", lang = lang)
                                     else i18n("header.project", project_name, lang = lang)),
    shiny::tags$span(class = "spacer"),
    shiny::tags$select(id = "wb_lang_select", `aria-label` = i18n("header.language", lang = lang),
      onchange = "Shiny.setInputValue('wb_lang', this.value, {priority: 'event'})",
      shiny::tags$option(value = "en", selected = if (identical(lang, "en")) NA else NULL, "English"),
      shiny::tags$option(value = "nl", selected = if (identical(lang, "nl")) NA else NULL, "Nederlands"),
      shiny::tags$option(value = "de", selected = if (identical(lang, "de")) NA else NULL, "Deutsch")),
    shiny::tags$button(onclick = .wb_go_js("settings"), paste0("⚙ ", i18n("header.settings", lang = lang))))
}

# statuses: list(data=, enrich=, ...) each done|todo|blocked ; current: the screen being shown
wb_stepper_ui <- function(statuses, current, lang = NULL) {
  step <- function(s) {
    st <- statuses[[s]] %||% "todo"
    cls <- paste(c("wb-step", st, if (identical(current, s)) "current"), collapse = " ")
    shiny::tags$div(class = cls, `data-s` = s, `data-state` = st,
      title = i18n(paste0("step.state.", st), lang = lang), onclick = .wb_go_js(s),
      shiny::tags$span(class = "dot"), shiny::tags$span(i18n(paste0("step.", s), lang = lang)))
  }
  shiny::tags$nav(class = "wb-stepper", id = "stepper",
    lapply(WB_STEPS, step),
    shiny::tags$div(class = paste("wb-step settings", if (identical(current, "settings")) "current"), `data-s` = "settings",
      onclick = .wb_go_js("settings"), shiny::tags$span(class = "dot", style = "background:transparent"),
      paste0("⚙ ", i18n("step.settings", lang = lang))))
}

wb_status_card_ui <- function(ps, lang = NULL) {
  if (!isTRUE(ps$loaded))
    return(shiny::tags$div(class = "wb-status", shiny::tags$span(i18n("header.no_project", lang = lang))))
  nn <- function(x) if (is.null(x) || is.na(x)) i18n("status.none", lang = lang) else format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
  ov <- if (is.na(ps$overlap %||% NA_real_)) i18n("status.none", lang = lang) else sprintf("%.0f%%", 100 * ps$overlap)
  shiny::tags$div(class = "wb-status", id = "statuscard",
    shiny::tags$span(i18n("status.sets", lang = lang), ": ", shiny::tags$b(
      paste0(i18n("status.sets_value", nn(ps$sets$train), nn(ps$sets$dev), nn(ps$sets$test), lang = lang),
             " (", i18n("status.locked", lang = lang), ")")), wb_help("help.sets", lang)),
    shiny::tags$span(i18n("status.unique", lang = lang), ": ",
      if (!isTRUE(ps$units_computed)) shiny::tagList(
        shiny::tags$b(i18n(if (isTRUE(ps$units_stale)) "status.units_stale" else "status.not_computed", lang = lang)), " ",
        shiny::tags$button(id = "wb_units_btn", class = "wb-mini", onclick = "Shiny.setInputValue('wb_units_compute', Math.random(), {priority: 'event'})",
                           i18n("status.compute", lang = lang)))
      else shiny::tags$b(i18n("status.unique_value", nn(ps$unique), nn(ps$total), lang = lang)),
      if (!is.null(ps$blank) && !is.na(ps$blank) && ps$blank > 0)
        shiny::tags$span(class = "blank", paste0(" · ", i18n("status.blank", nn(ps$blank), lang = lang))),
      wb_help("help.unique", lang)),
    shiny::tags$span(i18n("status.overlap", lang = lang), ": ", shiny::tags$b(class = "flag", ov), wb_help("help.overlap", lang)),
    shiny::tags$span(i18n("status.flags", lang = lang), ": ",
      shiny::tags$b(class = if (isTRUE(ps$flags > 0)) "flag", nn(ps$flags)), wb_help("help.flags", lang)),
    shiny::tags$span(i18n("status.lockbox", lang = lang), ": ",
      shiny::tags$b(id = "lockcount", i18n("status.lockbox_value", nn(ps$lockbox), lang = lang)), wb_help("help.lockbox", lang)))
}

# job status bar: visible on every screen while a job runs (and for a moment after it ends)
# clock: a tag that follows the time by itself (elapsed, time left), so that the bar and its buttons are not redrawn
wb_job_clock_ui <- function(js, lang = NULL) shiny::tagList(
  shiny::tags$span(i18n("job.elapsed", wb_format_duration(js$elapsed_s), lang = lang)),
  shiny::tags$span(if (is.na(js$eta_s)) i18n("job.eta_unknown", lang = lang) else i18n("job.eta", wb_format_duration(js$eta_s), lang = lang)))
# ---- how the last job of a button ended (task 17 part E, item 11): next to that button, until the button is used again ----
# rec: job_outcome(); link: tags with the output (NULL when there is none)
wb_job_outcome_ui <- function(rec, root, lang = NULL, link = NULL) {
  if (is.null(rec)) return(NULL)
  bad <- identical(rec$state, "failed"); at <- if (nzchar(rec$at %||% "")) substr(rec$at, 1, 16) else ""
  shiny::tags$div(class = paste("wb-outcome", rec$state), role = if (bad) "alert" else "status",
    shiny::tags$b(trimws(sub(" +: ", ": ", i18n(paste0("job.", rec$state, "_at"), at, rec$action, lang = lang)))),
    if (identical(rec$state, "finished") && !is.null(link)) shiny::tags$div(link),
    if (bad) shiny::tags$pre(class = "small", if (nzchar(trimws(rec$message %||% ""))) rec$message else i18n("job.no_reason", lang = lang)),
    if (bad && length(rec$job_dir)) shiny::tags$div(class = "small muted", i18n("job.log_at", proj_rel(root, file.path(rec$job_dir, "log.txt")), lang = lang)))
}
# the output of a module that shows it; it is drawn again only when it differs
wb_job_outcome <- function(job, owners, root, cfg, lang, link = function(rec, l) NULL) {
  if (is.null(job)) return(shiny::renderUI(NULL))
  rec <- wb_watch(function() job_outcome(job, owners, cfg()), job = job)
  shiny::renderUI({ r <- rec(); if (is.null(r)) NULL else wb_job_outcome_ui(r, root, lang(), if (identical(r$state, "finished")) tryCatch(link(r, lang()), error = function(e) NULL)) })
}
# files the job returned: a link for a file under reports/out (the only folder that is served), the path for anything else
wb_out_link <- function(root, f) {
  n <- function(x) normalizePath(x, winslash = "/", mustWork = FALSE); base <- file.path(n(root), "reports", "out"); f <- n(f)
  if (!file.exists(f)) return(NULL)
  if (dir.exists(f) || !startsWith(f, paste0(base, "/"))) return(shiny::tags$span(class = "wb-path", proj_rel(n(root), f)))
  shiny::addResourcePath("wb_out", base); rel <- substring(f, nchar(base) + 2L)
  shiny::tags$a(href = paste0("wb_out/", paste(vapply(strsplit(rel, "/", fixed = TRUE)[[1]], utils::URLencode, "", reserved = TRUE), collapse = "/")), target = "_blank", rel = "noopener", basename(f))
}
wb_job_files <- function(root) function(rec, l) { r <- readRDS(file.path(rec$job_dir, "result.rds")); f <- if (is.character(r)) r[file.exists(r)] else character()
  if (!length(f)) return(NULL); if (length(f) > 6L) f <- unique(dirname(f))
  shiny::tagList(i18n("job.output", lang = l), lapply(f, function(x) shiny::tagList(" ", wb_out_link(root, x)))) }
# config: the file of the open project; a job of another project says whose it is (task 17 part F)
wb_job_bar_ui <- function(js, lang = NULL, clock = wb_job_clock_ui(js, lang), config = NULL) {
  if (is.null(js)) return(NULL)
  whose <- function(action, project, cf) if (is.null(config) || !nzchar(cf %||% "") || identical(cf, config)) action else i18n("job.of_project", action, project %||% cf, lang = lang)
  js$action <- whose(js$action, js$project, js$config)
  setv <- function(name, value) sprintf("Shiny.setInputValue('%s', '%s', {priority: 'event'})", name, value)
  # task 16: what waits in the queue, a paused queue, interrupted jobs (shown at once; resumed only on request)
  q <- js$queue; it <- js$interrupted %||% list()
  extra <- shiny::tagList(
    if (isTRUE(js$paused) && !is.null(q) && nrow(q)) shiny::tags$div(class = "wb-job-paused", id = "jobqueue_paused",
      shiny::tags$span(i18n("job.queue_paused", nrow(q), lang = lang)), " ",
      shiny::tags$button(id = "wb_queue_start_btn", onclick = setv("wb_queue_start", "go"), i18n("job.queue_start", lang = lang))),
    if (!is.null(q) && nrow(q)) shiny::tags$div(class = "wb-job-queue", id = "jobqueue",
      shiny::tags$b(i18n("job.queue_n", nrow(q), lang = lang)),
      lapply(seq_len(nrow(q)), function(k) shiny::tags$span(class = "wb-job-queued", `data-id` = q$id[k], i18n("job.queue_item", k, whose(q$action[k], q$project[k], q$config[k]), lang = lang), " ",
        shiny::tags$button(class = "wb-job-remove", onclick = setv("wb_queue_remove", q$id[k]), i18n("job.queue_remove", lang = lang))))),
    lapply(it, function(x) { done <- paste(c(if (nzchar(x$stage %||% "")) x$stage,
        if (!is.na(x$progress %||% NA)) i18n("job.interrupted_done", round(100 * x$progress), lang = lang)), collapse = ", ")
      if (!nzchar(done)) done <- i18n("job.interrupted_unknown", lang = lang)
      shiny::tags$div(class = "wb-job-interrupted", `data-id` = x$id,
      shiny::tags$span(i18n("job.interrupted", whose(x$action, x$project, x$config), x$started %||% "", done, lang = lang)), " ",
      shiny::tags$button(class = "wb-job-resume", onclick = setv("wb_job_resume", x$id), i18n("job.resume", lang = lang)), " ",
      shiny::tags$button(class = "wb-job-discard", onclick = setv("wb_job_discard", x$id), i18n("job.discard", lang = lang))) }))
  has_extra <- (!is.null(q) && nrow(q) > 0) || length(it) > 0
  if (identical(js$state, "idle") || is.null(js$state)) return(if (has_extra) shiny::tags$div(class = "wb-job", id = "jobbar", `data-state` = "idle", extra) else NULL)
  if (!isTRUE(js$busy)) {
    msg <- switch(js$state, finished = i18n("job.finished", js$action, lang = lang), failed = i18n("job.failed", js$action, lang = lang),
                  cancelled = i18n("job.cancelled", js$action, lang = lang), NULL)
    if (is.null(msg) && !has_extra) return(NULL)
    why <- if (identical(js$state, "failed") && nzchar(trimws(js$message %||% ""))) shiny::tags$span(class = "wb-job-why", strsplit(trimws(js$message), "\n", fixed = TRUE)[[1]][1])
    return(shiny::tags$div(class = "wb-job", id = "jobbar", `data-state` = js$state, shiny::tags$b(msg), why, extra))
  }
  bar <- if (!is.na(js$progress)) shiny::tags$div(class = "bar", shiny::tags$span(style = sprintf("width:%d%%", round(100 * js$progress))))
  shiny::tags$div(class = "wb-job", id = "jobbar", `data-state` = "running",
    shiny::tags$b(i18n("job.running", js$action, lang = lang)),
    if (nzchar(js$since %||% "")) shiny::tags$span(class = "wb-job-since", i18n("job.running_since", js$since, lang = lang)),
    if (nzchar(js$stage)) shiny::tags$span(i18n("job.stage", js$stage, lang = lang)),
    clock, bar,
    if (!is.na(js$progress)) shiny::tags$span(i18n("job.progress", round(100 * js$progress), lang = lang)),
    shiny::tags$button(id = "wb_job_cancel_btn", onclick = "Shiny.setInputValue('wb_job_cancel', Math.random(), {priority: 'event'})",
                       i18n("job.cancel", lang = lang)),
    extra)
}

# Previous / Next bar at the bottom of every screen (not on settings)
wb_nav_bar_ui <- function(screen, sub = "", lang = NULL, note = "", next_js = NULL) {
  if (!screen %in% WB_STEPS) return(NULL)
  pv <- wb_nav_prev(screen, sub); nx <- wb_nav_next(screen, sub)
  shiny::tags$div(class = "wb-nav", id = "navbar",
    if (!is.null(pv)) shiny::tags$button(id = "wb_prev", onclick = .wb_go_js(pv$screen, pv$sub),
      i18n("nav.previous_to", wb_nav_title(pv, lang), lang = lang)) else shiny::tags$span(),
    shiny::tags$span(class = "note", note),
    if (!is.null(nx)) shiny::tags$button(id = "wb_next", class = "primary", onclick = next_js %||% .wb_go_js(nx$screen, nx$sub),
      i18n("nav.next_to", wb_nav_title(nx, lang), lang = lang)) else shiny::tags$span())
}

# marks: a named list, sub-tab -> what is shown next to its label (the locked state of Setup)
wb_subtabs_ui <- function(screen, sub, lang = NULL, marks = list()) {
  subs <- WB_SUBS[[screen]]
  if (is.null(subs)) return(NULL)
  shiny::tags$div(class = "wb-subtabs", lapply(subs, function(s)
    shiny::tags$a(class = if (identical(s, sub)) "on", `data-sub` = s, onclick = .wb_go_js(screen, s),
                  i18n(paste0("sub.", screen, ".", s), lang = lang), marks[[s]])))
}

# a screen of the five-step flow: title, sub-tabs and a placeholder body until its task builds it
wb_screen_ui <- function(screen, sub = "", lang = NULL) {
  if (!nzchar(sub) && !is.null(WB_SUBS[[screen]])) sub <- WB_SUBS[[screen]][1]
  shiny::tags$section(class = "wb-screen", id = paste0("screen_", screen),
    shiny::tags$h1(i18n(paste0("title.", screen), lang = lang)),
    wb_subtabs_ui(screen, sub, lang),
    shiny::tags$div(class = "wb-placeholder",
      i18n("placeholder.body", i18n(paste0("placeholder.", WB_TASK[[screen]]), lang = lang), lang = lang)))
}

# <head>: title, favicon (without it the browser asks /favicon.ico and logs a 404) and the shell styles
wb_head <- function() shiny::tags$head(shiny::tags$title(i18n("brand")),
  shiny::tags$link(rel = "icon", type = "image/png", href = "workbench/dabling_icon.png"),
  shiny::tags$link(rel = "stylesheet", href = "workbench/workbench.css"), shiny::tags$script(src = "workbench/design.js"), shiny::tags$script(src = "workbench/modal.js"))
