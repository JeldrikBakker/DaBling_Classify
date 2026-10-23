# R/mod_benchmark.R -- i18n("ui.bench.benchmark") tab (task 04 Part C). Pick registered methods + variants, run
# them (each becomes its own run folder through gui_run_benchmark -> the shared run_benchmark), read
# results from run folders with the SAME functions the report uses (R/report_views.R), browse
# earlier runs, render the report, and see the lockbox counter. Nothing is computed here.

# background worker: run a set of (method) benchmarks sequentially through gui_run_benchmark.
# config_path selects the ACTIVE project's config (NULL => the default), so the Benchmark tab runs
# whatever project the Project tab has loaded.
.mod_bench_bg <- function(root, methods, config_path = NULL, text_variant, predict_text, mode, sample_n, promote = NULL) {
  setwd(root)
  source("R/load_engine.R"); load_engine(root)          # single load order (incl. project, intake)
  cfg <- if (!is.null(config_path) && nzchar(config_path)) load_config(path = config_path, root = root)
         else load_config(root = root)
  for (i in seq_along(methods)) {
    m <- methods[i]
    job_progress(stage = m, progress = (i - 1) / length(methods))          # progress = methods finished / methods
    cat("==== ", m, " ====\n"); flush.console()
    gui_run_benchmark(m, text_variant = if (identical(text_variant, "")) NULL else text_variant,
                      predict_text = if (identical(predict_text, "none")) NA else predict_text,
                      mode = mode, sample_n = as.integer(sample_n), cfg = cfg, root = root, promote = promote,
                      progress = function(x) { cat(x, "\n"); flush.console() })
  }
  job_progress(stage = "done", progress = 1)
  cat("ALL DONE\n")
}

# background worker: render the benchmark report for the chosen runs (a job, like every long action)
.mod_render_bg <- function(root, run_dirs) {
  setwd(root)
  source("R/load_engine.R"); load_engine(root)
  gui_render_report(run_dirs, root = root, progress = function(x) { cat(x, "\n"); flush.console() })
}

benchmark_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::fluidPage(
    shiny::h3(i18n("ui.bench.benchmark")),
    shiny::tabsetPanel(
      shiny::tabPanel(i18n("ui.bench.run"),
        shiny::fluidRow(
          shiny::column(5, shiny::h5(i18n("ui.bench.registered_methods")), DT::DTOutput(ns("methods")),
            shiny::uiOutput(ns("methodpick"))),
          shiny::column(4,
            shiny::selectInput(ns("tvar"), i18n("ui.bench.text_field"),
              c("activity", "activity_purpose", "activity_purpose_name"), "activity_purpose"),
            shiny::selectInput(ns("ptext"), i18n("ui.bench.predict_text_m2b_m2c"),
              c("none", "enriched_kw", "enriched_norm", "enriched_all"), "none"),
            shiny::radioButtons(ns("mode"), i18n("ui.bench.mode"), c("sample" = "sample", "full" = "full"), "sample"),
            shiny::numericInput(ns("n"), i18n("ui.bench.sample_n"), 10000, min = 100, step = 1000),
            shiny::textInput(ns("promote"), i18n("ui.bench.promote_reason")),          # a full run reads the locked test set: a promotion
            shiny::actionButton(ns("run"), i18n("ui.bench.run_selected_methods"), class = "btn-primary"),
            shiny::actionButton(ns("cancel"), i18n("ui.bench.cancel"), class = "btn-danger")),
          shiny::column(3, shiny::h5(i18n("ui.bench.lockbox_test_set_evaluations")),
            shiny::radioButtons(ns("lbmode"), NULL, c("full", "sample", "all"), "full", inline = TRUE),
            shiny::tableOutput(ns("lockbox")))),
        shiny::h5(i18n("ui.bench.run_log")), shiny::verbatimTextOutput(ns("log"))),
      shiny::tabPanel(i18n("ui.bench.results"),
        shiny::helpText(i18n("help.bench.results")),
        shiny::radioButtons(ns("runmode"), i18n("ui.bench.show_runs_of_mode"), c("full", "sample", "all"), "full", inline = TRUE),
        shiny::uiOutput(ns("runpick")),
        shiny::wellPanel(   # B3: render button directly under the run browser, clearly labelled
          shiny::strong(i18n("ui.bench.report")),
          shiny::actionButton(ns("render"), i18n("ui.bench.render_benchmark_report_for_the"),
                              class = "btn-success", icon = shiny::icon("file-lines")),
          shiny::uiOutput(ns("reportlink"))),
        shiny::h4(i18n("ui.bench.comparison")), DT::DTOutput(ns("comparison")),
        shiny::h4(i18n("ui.bench.seen_unseen")), DT::DTOutput(ns("strata")),
        shiny::h4(i18n("ui.bench.paired_difference")),
        shiny::fluidRow(shiny::column(4, shiny::uiOutput(ns("pairA"))),
                        shiny::column(4, shiny::uiOutput(ns("pairB"))),
                        shiny::column(4, shiny::selectInput(ns("pmetric"), "metric",
                          c("accuracy","top5","top10","macro_f1","weighted_f1"), "accuracy"))),
        DT::DTOutput(ns("paired")),
        shiny::h4(i18n("ui.bench.per_division_one_run")), shiny::uiOutput(ns("pdpick")), DT::DTOutput(ns("perdiv")),
        shiny::h4(i18n("ui.bench.confusion_top_20_divisions_one")), DT::DTOutput(ns("confusion")),
        shiny::h4(i18n("ui.bench.coverage_reliability_one_run")),
        shiny::plotOutput(ns("coverage"), height = "260px"),
        shiny::plotOutput(ns("reliability"), height = "260px"),
        shiny::h4(i18n("ui.bench.predictions_for_unclassified_00_one")), DT::DTOutput(ns("block00")))))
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
        shiny::div(class = "text-muted", shiny::tags$small(i18n("help.bench.none_class_texts", length(un))))
      else if (!length(input$methods_rows_selected))
        shiny::div(class = "text-warning", i18n("help.bench.select_one"))
      else if (length(sel_un))
        shiny::div(class = "text-danger", i18n("help.bench.cannot_run", paste(sel_un, collapse = ", ")))
      else shiny::helpText(i18n("help.bench.n_selected", length(input$methods_rows_selected))) })

    # the Text-field selector offers the ACTIVE project's variants (not the hard-wired NACE ones).
    shiny::observe({ c <- pcfg(); if (is.null(c) || is.null(c$text$variants)) return()
      shiny::updateSelectInput(session, "tvar", choices = names(c$text$variants),
                               selected = c$text$default_variant %||% names(c$text$variants)[1]) })

    output$lockbox <- shiny::renderTable(rv_lockbox(root, input$lbmode %||% "full"))

    # ---- run selected methods in background ----
    notified_dir <- shiny::reactiveVal("")          # which finished job we already announced
    # F3: Run is enabled only when a method is selected and no job is running; the hint says why.
    shiny::observe(shinyjs::toggleState("run",
      condition = length(input$methods_rows_selected) > 0 && !(!is.null(job) && job_busy(job))))
    shiny::observeEvent(input$run, {
      sel <- input$methods_rows_selected
      if (!length(sel)) { shiny::showNotification(i18n("ui.bench.select_at_least_one_method"), type = "warning"); return() }
      if (!is.null(job) && job_busy(job)) {
        shiny::showNotification(paste(i18n("ui.bench.a_job_is_already_running"), job$action), type = "warning"); return() }
      methods <- setdiff(mtab()$id[sel], unavailable())    # point 7: drop methods the project can't run
      if (!length(methods)) { shiny::showNotification(
        i18n("ui.bench.selected_methods_need_class_texts"), type = "warning"); return() }
      promote <- trimws(input$promote %||% "")
      if (identical(input$mode, "full") && !nzchar(promote)) { shiny::showNotification(i18n("ui.bench.promote_needed"), type = "warning", duration = 10); return() }
      shiny::showNotification(i18n("ui.bench.started_s_s", paste(methods, collapse = ", "), input$mode),
                              type = "message", duration = 4)   # B2: start feedback
      cpath <- tryCatch(pcfg()$.path, error = function(e) NULL)   # run the ACTIVE project's config
      tryCatch(job_run(job, root, action = paste0("benchmark: ", paste(methods, collapse = ",")), owner = "bench",
                       fn = .mod_bench_bg, args = list(root = root, methods = methods, config_path = cpath,
                         text_variant = input$tvar, predict_text = input$ptext, mode = input$mode, sample_n = input$n,
                         promote = if (identical(input$mode, "full")) promote else NULL)),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    # end-of-job feedback (B2): once per finished benchmark job
    shiny::observe({ job$tick
      if (!is.null(job) && identical(job$owner, "bench") && job$state %in% c("finished", "failed", "cancelled") &&
          !identical(notified_dir(), job$job_dir %||% "")) { notified_dir(job$job_dir %||% "")
        shiny::showNotification(switch(job$state, finished = i18n("ui.bench.benchmark_run_finished"), failed = i18n("ui.bench.benchmark_run_failed"),
                                       i18n("ui.bench.benchmark_run_cancelled")), type = "message", duration = 5) } })
    output$log <- shiny::renderText({ job$tick; paste(job$logs[["bench"]], collapse = "\n") })
    shiny::observeEvent(input$cancel, job_cancel(job, root))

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
    output$pairA <- shiny::renderUI(shiny::selectInput(ns("pa"), i18n("ui.bench.run_a"), choices = input$runsel))
    output$pairB <- shiny::renderUI(shiny::selectInput(ns("pb"), i18n("ui.bench.run_b"), choices = input$runsel))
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
      shiny::validate(shiny::need(!is.null(b), i18n("ui.bench.no_00_predictions_predict_text")))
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
      if (identical(st, "idle")) shiny::helpText(i18n("help.bench.not_rendered"))
      else if (identical(st, "busy"))
        shiny::div(shiny::icon("spinner", class = "fa-spin"), i18n("ui.bench.rendering_report"))
      else if (isTRUE(st$ok)) shiny::tagList(
          # /reports/<file> is served over http via addResourcePath (app.R); a bare file:// link from
          # the http app page is blocked by the browser. Plus a downloadButton for the same file.
          shiny::tags$a(href = paste0("/reports/", basename(st$html)), target = "_blank",
                        shiny::strong(paste0(i18n("ui.bench.open"), basename(st$html)))),
          shiny::span(" · "),
          shiny::downloadButton(ns("dlreport"), i18n("ui.bench.download"), class = "btn-sm btn-default"),
          shiny::tags$div(shiny::tags$small(paste0(i18n("ui.bench.path"), st$html))))
      else shiny::div(class = "alert alert-danger",
                      i18n("help.bench.render_failed", st$message %||% i18n("ui.bench.unknown_error"))) })
    shiny::observeEvent(input$render, {
      if (!length(input$runsel)) {
        shiny::showNotification(i18n("ui.bench.select_at_least_one_run"), type = "warning"); return() }
      rstate("busy")                                     # F5: show busy immediately
      started <- tryCatch({ job_run(job, root, action = "render report", owner = "render", fn = .mod_render_bg,
                                    args = list(root = root, run_dirs = input$runsel)); TRUE },
                          wb_job_busy = function(e) { shiny::showNotification(conditionMessage(e), type = "warning"); FALSE })
      if (!started) { rstate("idle"); return() }
      shiny::showNotification(i18n("ui.bench.rendering_report_2"), type = "message", duration = 4) })
    # the render job ends -> done-with-link or error-with-message (F5), never a silent no-op
    rendered_dir <- shiny::reactiveVal("")
    shiny::observe({ job$tick
      if (!is.null(job) && identical(job$owner, "render") && job$state %in% c("finished", "failed", "cancelled") &&
          !identical(rendered_dir(), job$job_dir %||% "")) { rendered_dir(job$job_dir %||% "")
        res <- if (identical(job$state, "finished") && is.list(job$result)) job$result else
          list(ok = FALSE, message = if (identical(job$state, "cancelled")) "cancelled" else paste(utils::tail(job$logs[["render"]], 1), collapse = ""))
        rstate(res)
        shiny::showNotification(if (isTRUE(res$ok)) i18n("ui.bench.report_rendered") else paste(i18n("ui.bench.render_failed"), res$message %||% i18n("ui.bench.unknown_error")),
          type = if (isTRUE(res$ok)) "message" else "error", duration = if (isTRUE(res$ok)) 5 else NULL) } })
  })
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
