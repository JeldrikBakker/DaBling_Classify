# app.R -- Classification Workbench: the shell (task 09 part A). Header, stepper with per-step status, status
# card, job status bar, five screen placeholders (built in tasks 10-14) with Previous/Next, Settings, and a
# Legacy entry that keeps the earlier Project / Enrichment / Labelling / Benchmark modules reachable so the
# parity test and the regression gates keep running. Nothing is computed here: every action calls the engine
# (R/gui_actions.R) and every long action goes through the ONE job manager (R/jobs.R). Start: shiny::runApp().

suppressPackageStartupMessages({library(shiny); library(DT); library(shinyjs)})
source("R/load_engine.R")
root <- load_engine()
if (dir.exists(file.path(root, "reports")))      # rendered reports are served over http (a file:// link from an http page is blocked)
  shiny::addResourcePath("reports", file.path(root, "reports"))
shiny::addResourcePath("workbench", file.path(root, "inst", "www"))
invisible(tryCatch(plugins_load(root), error = function(e) NULL))   # user-added methods in methods/ (validated on the fixture, cached by file hash)

ui <- function(request) {
  i18n_set_lang(interface_language())          # the page is built in the user's stored interface language
  shiny::tagList(
    shinyjs::useShinyjs(), wb_head(),
    shiny::uiOutput("wb_header"), shiny::uiOutput("wb_stepper"), shiny::uiOutput("wb_status"), shiny::uiOutput("wb_jobbar"),
    shiny::uiOutput("wb_main"),
    # the earlier modules live in ONE static container (shown on demand) so their inputs, logs and start-up choices survive
    # navigation; their labels follow the interface language at page load (a reload applies a language change to them)
    shinyjs::hidden(shiny::tags$div(id = "wb_data", data_ui("data"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_setup", setup_ui("setup"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_classes", classes_ui("classes"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_texts", texts_ui("texts"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_batches", batches_ui("batches"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_coding", coding_ui("coding"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_design", design_ui("design"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_results", results_ui("results"))),
    shinyjs::hidden(shiny::tags$div(id = "wb_settings", settings_ui("settings"))),
    shinyjs::hidden(shiny::tags$section(class = "wb-screen", id = "wb_legacy",
      shiny::tags$h1(i18n("title.legacy")), shiny::tags$p(class = "lead", i18n("legacy.note")),
      shiny::tabsetPanel(id = "legacy_tabs",
        shiny::tabPanel(i18n("legacy.project"), project_ui("project")),
        shiny::tabPanel(i18n("legacy.enrich"),  enrichment_ui("enrich")),
        shiny::tabPanel(i18n("legacy.label"),   labelling_ui("label")),
        shiny::tabPanel(i18n("legacy.bench"),   benchmark_ui("bench"))))),
    shiny::uiOutput("wb_navbar"))
}

server <- function(input, output, session) {
  lang <- shiny::reactiveVal(interface_language())      # a user setting, persisted
  nav  <- shiny::reactiveValues(screen = "data", sub = list(data = "data", enrich = "classes", label = "batches"))
  job  <- do.call(shiny::reactiveValues, as.list(job_new()))     # the single app-wide job (same object shape as in the tests)
  active_cfg <- shiny::reactiveVal(tryCatch(load_config(root = root), error = function(e) NULL))

  # ---- start-up: a job still alive from a previous session? (pid file, cross-platform) ----
  orphan <- job_find_orphan(root)
  if (!is.null(orphan)) {
    shiny::showModal(shiny::modalDialog(title = i18n("orphan.title"),
      i18n("orphan.body", orphan$pid, orphan$action, orphan$since),
      footer = shiny::tagList(shiny::actionButton("job_wait", i18n("orphan.wait")),
                              shiny::actionButton("job_kill", i18n("orphan.terminate"), class = "btn-danger")),
      easyClose = FALSE))
  }
  shiny::observeEvent(input$job_kill, { job_resolve_orphan(root, orphan, terminate = TRUE); shiny::removeModal() })
  shiny::observeEvent(input$job_wait, shiny::removeModal())

  # ---- the job timer: collect output, detect the end (isolate: polling must not retrigger itself) ----
  shiny::observe({ shiny::invalidateLater(700, session); shiny::isolate(job_poll(job, root)) })
  shiny::observeEvent(input$wb_job_cancel, job_cancel(job, root))
  # the status card's "Compute": build the unit tables (data step) as the one background job
  shiny::observeEvent(input$wb_units_compute, { c <- active_cfg(); if (is.null(c$.path)) return()
    tryCatch(job_run(job, root, action = i18n("status.units_job", lang = lang()), owner = "units", fn = units_job,
                     args = list(root = root, cfg_path = c$.path)),
             wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })

  # ---- navigation ----
  shiny::observeEvent(input$wb_goto, {
    p <- strsplit(input$wb_goto, "|", fixed = TRUE)[[1]]; scr <- p[1]; sb <- if (length(p) > 1) p[2] else ""
    nav$screen <- scr
    if (nzchar(sb) && !is.null(WB_SUBS[[scr]])) nav$sub[[scr]] <- sb
  })
  shiny::observeEvent(input$wb_lang, { l <- input$wb_lang
    if (l %in% I18N_LANGUAGES && !identical(l, lang())) { lang(l); user_setting_set("interface_lang", l)
      shiny::showNotification(i18n("legacy.reload_hint", lang = l), type = "message", duration = 6) } })
  shiny::observe(i18n_set_lang(lang()))                  # module servers and renderUI code read the global option

  cur_sub <- shiny::reactive(nav$sub[[nav$screen]] %||% "")

  # ---- project state for the status card and the stepper (re-read when the job ends, and every 10 s) ----
  pstatus <- shiny::reactive({ job$state; shiny::invalidateLater(10000, session); project_status(active_cfg(), root) })

  output$wb_header <- shiny::renderUI(wb_header_ui(pstatus()$name %||% NA_character_, lang()))
  output$wb_stepper <- shiny::renderUI(wb_stepper_ui(pstatus()$steps %||% list(), nav$screen, lang()))
  output$wb_status <- shiny::renderUI(wb_status_card_ui(pstatus(), lang()))
  output$wb_jobbar <- shiny::renderUI({ job$tick; shiny::invalidateLater(1000, session); wb_job_bar_ui(job_status(job), lang()) })
  output$wb_navbar <- shiny::renderUI({
    on_setup <- identical(nav$screen, "data") && identical(cur_sub(), "setup")
    nt <- if (identical(nav$screen, "data") && identical(cur_sub(), "data") && !is.null(active_cfg()$.path))
      i18n("data.saved_as", sub(paste0(root, "/"), "", active_cfg()$.path, fixed = TRUE), lang = lang())
      else if (on_setup) i18n("setup.next_note", lang = lang())
      else if (identical(nav$screen, "design")) i18n("design.policy_note", active_cfg()$policy$information %||% "research", lang = lang()) else ""
    # Next on Setup locks the setup first (the module navigates on success)
    wb_nav_bar_ui(nav$screen, cur_sub(), lang(), note = nt,
                  next_js = if (on_setup) "Shiny.setInputValue('wb_setup_next', Math.random(), {priority: 'event'})") })

  shiny::observe(shinyjs::toggle("wb_legacy", condition = identical(nav$screen, "legacy")))
  shiny::observe(shinyjs::toggle("wb_settings", condition = identical(nav$screen, "settings")))
  shiny::observe(shinyjs::toggle("wb_data", condition = identical(nav$screen, "data") && identical(cur_sub(), "data")))
  shiny::observe(shinyjs::toggle("wb_setup", condition = identical(nav$screen, "data") && identical(cur_sub(), "setup")))
  shiny::observe(shinyjs::toggle("wb_classes", condition = identical(nav$screen, "enrich") && identical(cur_sub(), "classes")))
  shiny::observe(shinyjs::toggle("wb_texts", condition = identical(nav$screen, "enrich") && identical(cur_sub(), "texts")))
  shiny::observe(shinyjs::toggle("wb_batches", condition = identical(nav$screen, "label") && identical(cur_sub(), "batches")))
  shiny::observe(shinyjs::toggle("wb_coding", condition = identical(nav$screen, "label") && identical(cur_sub(), "coding")))
  shiny::observe(shinyjs::toggle("wb_design", condition = identical(nav$screen, "design")))
  shiny::observe(shinyjs::toggle("wb_results", condition = identical(nav$screen, "results")))
  output$wb_main <- shiny::renderUI({
    scr <- nav$screen
    if (scr %in% c("data", "enrich", "label", "design", "results")) NULL     # static containers above
    else if (scr %in% WB_STEPS) wb_screen_ui(scr, cur_sub(), lang())
    else NULL    # settings and legacy: static containers above
  })

  data_server("data", root = root, job = job, active_cfg = active_cfg, lang = lang)
  classes_server("classes", root = root, job = job, active_cfg = active_cfg, lang = lang)
  texts_server("texts", root = root, job = job, active_cfg = active_cfg, lang = lang)
  batches_server("batches", root = root, job = job, active_cfg = active_cfg, lang = lang)
  coding_server("coding", root = root, active_cfg = active_cfg, lang = lang)
  design_server("design", root = root, job = job, active_cfg = active_cfg, lang = lang)
  results_server("results", root = root, job = job, active_cfg = active_cfg, lang = lang)
  setup_server("setup", root = root, job = job, active_cfg = active_cfg, lang = lang,
               next_trigger = shiny::reactive(input$wb_setup_next), goto = function(scr) nav$screen <- scr)
  settings_server("settings", root = root, job = job, active_cfg = active_cfg, lang = lang)
  project_server("project", root = root, job = job, active_cfg = active_cfg)
  enrichment_server("enrich", root = root, job = job)
  labelling_server("label")
  benchmark_server("bench", root = root, job = job, active_cfg = active_cfg)
}

shinyApp(ui, server)
