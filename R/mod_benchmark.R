# R/mod_benchmark.R -- "Benchmark" tab (task 04 Part C). Pick registered methods + variants, run
# them (each becomes its own run folder through gui_run_benchmark -> the shared run_benchmark), read
# results from run folders with the SAME functions the report uses (R/report_views.R), browse
# earlier runs, render the report, and see the lockbox counter. Nothing is computed here.

# background worker: run a set of (method) benchmarks sequentially through gui_run_benchmark.
# config_path selects the ACTIVE project's config (NULL => the default), so the Benchmark tab runs
# whatever project the Project tab has loaded.
.mod_bench_bg <- function(root, methods, config_path = NULL, text_variant, predict_text, mode, sample_n) {
  setwd(root)
  source("R/load_engine.R"); load_engine(root)          # single load order (incl. project, intake)
  cfg <- if (!is.null(config_path) && nzchar(config_path)) load_config(path = config_path, root = root)
         else load_config(root = root)
  for (m in methods) {
    cat("==== ", m, " ====\n"); flush.console()
    gui_run_benchmark(m, text_variant = if (identical(text_variant, "")) NULL else text_variant,
                      predict_text = if (identical(predict_text, "none")) NA else predict_text,
                      mode = mode, sample_n = as.integer(sample_n), cfg = cfg, root = root,
                      progress = function(x) { cat(x, "\n"); flush.console() })
  }
  cat("ALL DONE\n")
}

benchmark_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::fluidPage(
    shiny::h3("Benchmark"),
    shiny::tabsetPanel(
      shiny::tabPanel("Run",
        shiny::fluidRow(
          shiny::column(5, shiny::h5("Registered methods"), DT::DTOutput(ns("methods")),
            shiny::uiOutput(ns("methodpick"))),
          shiny::column(4,
            shiny::selectInput(ns("tvar"), "Text field",
              c("activity", "activity_purpose", "activity_purpose_name"), "activity_purpose"),
            shiny::selectInput(ns("ptext"), "Predict text (M2b/M2c)",
              c("none", "enriched_kw", "enriched_norm", "enriched_all"), "none"),
            shiny::radioButtons(ns("mode"), "Mode", c("sample" = "sample", "full" = "full"), "sample"),
            shiny::numericInput(ns("n"), "sample N", 10000, min = 100, step = 1000),
            shiny::actionButton(ns("run"), "Run selected methods", class = "btn-primary"),
            shiny::actionButton(ns("cancel"), "Cancel", class = "btn-danger")),
          shiny::column(3, shiny::h5("Lockbox (test-set evaluations)"),
            shiny::radioButtons(ns("lbmode"), NULL, c("full", "sample", "all"), "full", inline = TRUE),
            shiny::tableOutput(ns("lockbox")))),
        shiny::h5("Run log"), shiny::verbatimTextOutput(ns("log"))),
      shiny::tabPanel("Results",
        shiny::helpText("Pick runs to compare (newest first). All panels read the run folders with the report's own functions."),
        shiny::radioButtons(ns("runmode"), "Show runs of mode", c("full", "sample", "all"), "full", inline = TRUE),
        shiny::uiOutput(ns("runpick")),
        shiny::wellPanel(   # B3: render button directly under the run browser, clearly labelled
          shiny::strong("Report"),
          shiny::actionButton(ns("render"), "Render benchmark report for the selected runs",
                              class = "btn-success", icon = shiny::icon("file-lines")),
          shiny::uiOutput(ns("reportlink"))),
        shiny::h4("Comparison"), DT::DTOutput(ns("comparison")),
        shiny::h4("Seen / unseen"), DT::DTOutput(ns("strata")),
        shiny::h4("Paired difference"),
        shiny::fluidRow(shiny::column(4, shiny::uiOutput(ns("pairA"))),
                        shiny::column(4, shiny::uiOutput(ns("pairB"))),
                        shiny::column(4, shiny::selectInput(ns("pmetric"), "metric",
                          c("accuracy","top5","top10","macro_f1","weighted_f1"), "accuracy"))),
        DT::DTOutput(ns("paired")),
        shiny::h4("Per-division (one run)"), shiny::uiOutput(ns("pdpick")), DT::DTOutput(ns("perdiv")),
        shiny::h4("Confusion (top 20 divisions, one run)"), DT::DTOutput(ns("confusion")),
        shiny::h4("Coverage & reliability (one run)"),
        shiny::plotOutput(ns("coverage"), height = "260px"),
        shiny::plotOutput(ns("reliability"), height = "260px"),
        shiny::h4("Predictions for unclassified 00 (one run)"), DT::DTOutput(ns("block00")))))
}

benchmark_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns
    rvfile <- file.path(root, "R", "report_views.R")
    if (file.exists(rvfile) && !exists("rv_comparison")) source(rvfile)

    # the active project config (shared from the Project tab); falls back to the default config.
    pcfg <- shiny::reactive(if (!is.null(active_cfg)) active_cfg() else tryCatch(load_config(root = root), error = function(e) NULL))
    # task 08 point 7: when classification.source = none there are no class texts, so the label-free
    # (needs_class_text) methods cannot run and are greyed out with the reason shown.
    unavailable <- shiny::reactive({ c <- pcfg()
      if (!is.null(c) && identical(proj_classification_source(c), "none")) mtab()[needs_class_text == TRUE]$id else character() })

    # registered methods + flags (available_methods() returns a data.table id/label/flags)
    mtab <- shiny::reactive(tryCatch(available_methods(),
      error = function(e) data.table(id = character(), needs_labels = logical(),
                                     needs_class_text = logical(), needs_llm = logical())))
    # F6: human name main, technical id small; row selection keys on the id. Label-free methods a
    # classification=none project cannot support are dimmed and marked "needs class texts".
    output$methods <- DT::renderDT({ un <- unavailable()
      d <- mtab()[, .(method = sprintf("%s<br><small class='text-muted'>%s</small>%s", label, id,
                        ifelse(id %in% un, "<br><small class='text-danger'>needs class texts</small>", "")),
                      needs_labels, needs_llm)]
      DT::datatable(d, rownames = FALSE, escape = FALSE,
        options = list(pageLength = 15, dom = "t"), selection = "multiple") })
    output$methodpick <- shiny::renderUI({   # F3 + point 7: explain why Run is disabled / methods dimmed
      un <- unavailable()
      sel_un <- intersect(mtab()$id[input$methods_rows_selected %||% integer()], un)
      if (length(un))
        shiny::div(class = "text-muted", shiny::tags$small(sprintf(
          "classification.source = 'none': %d label-free method(s) need class texts and cannot run.", length(un))))
      else if (!length(input$methods_rows_selected))
        shiny::div(class = "text-warning", "Select at least one method above to enable Run.")
      else if (length(sel_un))
        shiny::div(class = "text-danger", sprintf("%s cannot run for this project (no class texts).", paste(sel_un, collapse = ", ")))
      else shiny::helpText(sprintf("%d method(s) selected.", length(input$methods_rows_selected))) })

    # the Text-field selector offers the ACTIVE project's variants (not the hard-wired NACE ones).
    shiny::observe({ c <- pcfg(); if (is.null(c) || is.null(c$text$variants)) return()
      shiny::updateSelectInput(session, "tvar", choices = names(c$text$variants),
                               selected = c$text$default_variant %||% names(c$text$variants)[1]) })

    output$lockbox <- shiny::renderTable(rv_lockbox(root, input$lbmode %||% "full"))

    # ---- run selected methods in background ----
    proc <- shiny::reactiveVal(NULL); logbuf <- shiny::reactiveVal(character())
    done_notified <- shiny::reactiveVal(TRUE)
    # F3: Run is enabled only when a method is selected and no job is running; the hint says why.
    shiny::observe(shinyjs::toggleState("run",
      condition = length(input$methods_rows_selected) > 0 && !(!is.null(job) && job_busy(job))))
    shiny::observeEvent(input$run, {
      sel <- input$methods_rows_selected
      if (!length(sel)) { shiny::showNotification("Select at least one method first.", type = "warning"); return() }
      if (!is.null(job) && job_busy(job)) {
        shiny::showNotification(paste("A job is already running:", job$action), type = "warning"); return() }
      methods <- setdiff(mtab()$id[sel], unavailable())    # point 7: drop methods the project can't run
      if (!length(methods)) { shiny::showNotification(
        "Selected methods need class texts, but classification.source = 'none'.", type = "warning"); return() }
      logbuf(character()); done_notified(FALSE)
      shiny::showNotification(sprintf("Started: %s (%s)", paste(methods, collapse = ", "), input$mode),
                              type = "message", duration = 4)   # B2: start feedback
      cpath <- tryCatch(pcfg()$.path, error = function(e) NULL)   # run the ACTIVE project's config
      p <- callr::r_bg(.mod_bench_bg, args = list(root = root, methods = methods, config_path = cpath,
        text_variant = input$tvar, predict_text = input$ptext, mode = input$mode, sample_n = input$n),
        supervise = TRUE, package = FALSE)
      proc(p); if (!is.null(job)) job_start(job, root, p, paste0("benchmark: ", paste(methods, collapse = ","))) })
    shiny::observe({ p <- proc(); if (is.null(p)) return(); shiny::invalidateLater(700, session)
      new <- tryCatch(p$read_output_lines(), error = function(e) character())
      if (length(new)) logbuf(c(logbuf(), new))
      if (!p$is_alive() && !done_notified()) { done_notified(TRUE)   # B2: end feedback
        shiny::showNotification("Benchmark run finished.", type = "message", duration = 5) } })
    output$log <- shiny::renderText(paste(logbuf(), collapse = "\n"))
    shiny::observeEvent(input$cancel, { p <- proc()
      if (!is.null(p) && p$is_alive()) { p$kill(); logbuf(c(logbuf(), "*** cancelled ***")) } })

    # ---- results: browse runs, then read them with report_views ----
    runs <- shiny::reactive({ shiny::invalidateLater(3000, session)
      d <- list.dirs(file.path(root, "runs"), recursive = FALSE)
      d <- d[file.exists(file.path(d, "eval_metrics.json"))]
      md <- input$runmode %||% "full"                        # (a) filter the run browser by mode
      if (md != "all") d <- d[vapply(d, function(x)
        identical(tryCatch(.rd(x, "summary.json")$mode, error = function(e) NA) %||% "full", md), logical(1))]
      d[order(file.info(d)$mtime, decreasing = TRUE)] })
    lab <- function(d) paste0(basename(d), "  (", tryCatch(.rlabel(d), error = function(e) "?"), ")")
    output$runpick <- shiny::renderUI({ ch <- setNames(runs(), vapply(runs(), lab, character(1)))
      shiny::checkboxGroupInput(ns("runsel"), NULL, choices = ch,
        selected = utils::head(runs(), 3), inline = FALSE) })
    onerun <- function() { s <- input$runsel; if (length(s)) s[1] else NULL }
    output$pairA <- shiny::renderUI(shiny::selectInput(ns("pa"), "run A", choices = input$runsel))
    output$pairB <- shiny::renderUI(shiny::selectInput(ns("pb"), "run B", choices = input$runsel))
    output$pdpick <- shiny::renderUI(shiny::selectInput(ns("pd"), "run", choices = input$runsel))

    output$comparison <- DT::renderDT({ shiny::req(input$runsel)
      DT::datatable(rv_comparison(input$runsel), rownames = FALSE, options = list(dom = "t")) })
    output$strata <- DT::renderDT({ shiny::req(input$runsel)
      DT::datatable(rv_strata(input$runsel), rownames = FALSE, options = list(dom = "t")) })
    output$paired <- DT::renderDT({ shiny::req(input$pa, input$pb)
      DT::datatable(rv_paired(input$pa, input$pb, input$pmetric), rownames = FALSE, options = list(dom = "t")) })
    output$perdiv <- DT::renderDT({ d <- shiny::req(input$pd %||% onerun())
      DT::datatable(rv_per_division(d), rownames = FALSE, options = list(pageLength = 20)) })
    output$confusion <- DT::renderDT({ d <- shiny::req(input$pd %||% onerun())
      DT::datatable(rv_confusion(d), rownames = FALSE, options = list(scrollX = TRUE, dom = "t")) })
    output$block00 <- DT::renderDT({ d <- shiny::req(input$pd %||% onerun()); b <- rv_block00(d)
      shiny::validate(shiny::need(!is.null(b), "no 00 predictions (predict-text run)"))
      DT::datatable(b, rownames = FALSE, options = list(dom = "t")) })
    output$coverage <- shiny::renderPlot({ d <- shiny::req(input$pd %||% onerun()); rv_coverage_plot(d) })
    output$reliability <- shiny::renderPlot({ d <- shiny::req(input$pd %||% onerun()); rv_reliability_plot(d) })

    # ---- render report (B3 + F5: ALWAYS feedback -- busy / done-with-link / error-with-message).
    # rstate is one of: "idle" (before the first click -> "Not rendered yet."), "busy" (rendering
    # now), or a result list from gui_render_report (ok+html, or ok=FALSE+message). The UI reflects
    # rstate, so a slow render shows a spinner and a failing render shows its message -- never a
    # silent no-op and never a stale "Not rendered yet." after a click. ----
    rstate <- shiny::reactiveVal("idle")
    output$dlreport <- shiny::downloadHandler(   # download the same rendered file (browser-safe)
      filename = function() "benchmark_report.html",
      content = function(file) { st <- rstate()
        src <- if (is.list(st) && isTRUE(st$ok)) st$html else file.path(root, "reports", "benchmark_report.html")
        file.copy(src, file, overwrite = TRUE) })
    output$reportlink <- shiny::renderUI({ st <- rstate()
      if (identical(st, "idle")) shiny::helpText("Not rendered yet.")
      else if (identical(st, "busy"))
        shiny::div(shiny::icon("spinner", class = "fa-spin"), " Rendering report ...")
      else if (isTRUE(st$ok)) shiny::tagList(
          # /reports/<file> is served over http via addResourcePath (app.R); a bare file:// link from
          # the http app page is blocked by the browser. Plus a downloadButton for the same file.
          shiny::tags$a(href = paste0("/reports/", basename(st$html)), target = "_blank",
                        shiny::strong(paste0("open ", basename(st$html)))),
          shiny::span(" · "),
          shiny::downloadButton(ns("dlreport"), "Download", class = "btn-sm btn-default"),
          shiny::tags$div(shiny::tags$small(paste0("path: ", st$html))))
      else shiny::div(class = "alert alert-danger",
                      paste("render failed:", st$message %||% "unknown error")) })
    shiny::observeEvent(input$render, {
      if (!length(input$runsel)) {
        shiny::showNotification("Select at least one run to render.", type = "warning"); return() }
      rstate("busy")                                     # F5: show busy immediately
      shiny::showNotification("Rendering report ...", type = "message", duration = 4)
      res <- tryCatch(gui_render_report(input$runsel, root = root, progress = function(x) invisible()),
                      error = function(e) list(ok = FALSE, message = conditionMessage(e)))
      rstate(res)                                         # F5: done-with-link or error-with-message
      shiny::showNotification(if (isTRUE(res$ok)) "Report rendered." else
        paste("Render failed:", res$message %||% "unknown error"),
        type = if (isTRUE(res$ok)) "message" else "error", duration = if (isTRUE(res$ok)) 5 else NULL) })
  })
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
