# app.R -- Classification Workbench GUI: a thin shell over the engine (tasks 02-07). Nothing is
# computed here; every action calls a function in R/gui_actions.R, which the CLI scripts also call.
# One background job runs at a time app-wide (F2): a shared `job` state, a status bar on every tab,
# run buttons disabled while a job runs, and a start-up check for a job still alive from a previous
# session (pid file). Start with: shiny::runApp().  Old prototype modules live in R/legacy/.

suppressPackageStartupMessages({library(shiny); library(DT); library(shinyjs)})
source("R/load_engine.R")
root <- load_engine()
# Serve rendered reports over http so the GUI can open/download them: a file:// link from an http
# page is blocked by the browser (opened empty popups). This maps reports/ to /reports/<file>.
if (dir.exists(file.path(root, "reports")))
  shiny::addResourcePath("reports", file.path(root, "reports"))

ui <- navbarPage(
  title = "Classification Workbench", id = "nav",
  header = tagList(shinyjs::useShinyjs(), uiOutput("statusbar")),
  tabPanel("Project & data", project_ui("project")),
  tabPanel("Enrichment",     enrichment_ui("enrich")),
  tabPanel("Labelling",      labelling_ui("label")),
  tabPanel("Benchmark",      benchmark_ui("bench")))

server <- function(input, output, session) {
  job <- reactiveValues(proc = NULL, action = "", since = NULL)   # the single app-wide job
  # the active project config, shared across tabs (set by the Project tab, read by Benchmark so it
  # runs the selected project and greys out methods the project cannot support).
  active_cfg <- reactiveVal(tryCatch(load_config(root = root), error = function(e) NULL))

  # start-up check: a job still alive from a previous session?
  live <- find_live_job(root)
  if (!is.null(live) && isTRUE(live$alive)) {
    showModal(modalDialog(title = "A background job is still running from a previous session",
      sprintf("PID %s (%s), started %s. Wait for it, or terminate it and mark its run ABORTED?",
              live$pid, live$action, live$since),
      footer = tagList(actionButton("job_wait", "Wait for it"),
                       actionButton("job_kill", "Terminate it", class = "btn-danger")),
      easyClose = FALSE))
  } else clear_job_pid(root)   # stale pid file from a clean shutdown
  observeEvent(input$job_kill, {
    if (!is.null(live)) tryCatch(tools::pskill(live$pid), error = function(e) NULL)
    clear_job_pid(root); abort_incomplete_runs(root, "terminated at app start"); removeModal() })
  observeEvent(input$job_wait, removeModal())

  busy <- reactive({ p <- job$proc; !is.null(p) && isTRUE(tryCatch(p$is_alive(), error = function(e) FALSE)) })
  output$statusbar <- renderUI({
    if (busy()) div(class = "alert alert-warning", style = "margin:4px 8px;padding:6px 10px",
      shiny::icon("spinner"), sprintf(" busy: %s since %s", job$action, format(job$since, "%H:%M:%S")))
    else NULL })
  # clear the shared job when its process ends (the modules keep their own handle for the log)
  observe({ p <- job$proc; if (is.null(p)) return()
    invalidateLater(700, session)
    if (!isTRUE(tryCatch(p$is_alive(), error = function(e) FALSE))) { job$proc <- NULL; clear_job_pid(root) } })

  project_server("project", root = root, job = job, active_cfg = active_cfg)
  enrichment_server("enrich", root = root, job = job)
  labelling_server("label")
  benchmark_server("bench", root = root, job = job, active_cfg = active_cfg)
}

shinyApp(ui, server)
