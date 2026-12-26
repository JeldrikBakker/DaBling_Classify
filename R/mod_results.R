# R/mod_results.R -- screen 5, Results & report (task 14 part A; docs/design/workbench_mockup.html is the visual contract).
# The table as designed (rows of a saved design in design order; top-1, top-10, coverage@95 with CIs, macro-F1, cost,
# split, policy; failed rows imputed with their failure type), promotion of ticked rows to the locked test set (a
# confirmation that states the counter, a reason, one background job; promoted rows show dev -> test and the gap as the
# optimism of exploring), the drill-down per row, the paired comparison of two rows and the experiment log. Every figure
# comes from R/results.R (the report of part C reads the same functions). Routing and the aggregate block: part B; the
# report: part C. No side effects at source time.

# number formats (not language: kept out of the UI calls so the i18n scan sees only translatable text)
.RES_FMT_CI_PCT <- " [%s, %s]"; .RES_FMT_ROW <- "%d. %s"; .RES_FMT_RANK <- "%.2f"; .RES_FMT_PCT1 <- "%.1f%%"; .RES_FMT_PT <- " %+.1f pt"; .RES_FMT_BIAS <- "%+.1f pt (%s)"; .RES_FMT_CI <- " [%.3f, %.3f]"; .RES_FMT_DIFF <- "%+.3f"; .RES_FMT_DIFF_CI <- " [%+.3f, %+.3f]"; .RES_FMT_DESIGN <- "%s (%s)"
.results_pct <- function(x) if (is.na(x)) "—" else sprintf("%.0f%%", 100 * x)
.results_num <- function(x, d = 3L) if (is.na(x)) "—" else formatC(x, format = "f", digits = d)
.results_ci <- function(lo, hi, pct = FALSE) if (is.na(lo) || is.na(hi)) NULL else
  shiny::tags$span(class = "small muted ci", if (pct) sprintf(.RES_FMT_CI_PCT, .results_pct(lo), .results_pct(hi)) else sprintf(.RES_FMT_CI, lo, hi))
.results_cost <- function(x) if (is.na(x)) "—" else if (x < 1) "<1" else format(round(x), big.mark = ",")
.results_check_js <- function(id) sprintf("Shiny.setInputValue('%s', Array.from(document.querySelectorAll('.wb-promote:checked')).map(function(x){return +x.value}), {priority: 'event'}); Shiny.setInputValue('%s_n', Math.random(), {priority: 'event'})", id, id)

results_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_results", shiny::uiOutput(shiny::NS(id)("page")))

results_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en") {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(tick = 0L, owner = NULL, ticked = list(run = NULL, rows = integer()))
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 12)
    # what is on disk, read again when a job starts or ends; the readers wake only when it differs (task 17 part C: starting a
    # job must not redraw this screen, F22)
    scr <- ns("page"); keep <- wb_keeper(input)
    designs <- wb_watch(function() { c <- cfg(); st$tick; if (is.null(c)) return(NULL); tryCatch(results_designs(c, root), error = function(e) NULL) }, job = job, screen = scr)
    sel <- shiny::reactive({ ds <- designs(); if (is.null(ds) || !nrow(ds)) return(NULL); k <- input$design %||% ds$design_key[1]; x <- ds[design_key == k]; if (nrow(x)) x else ds[1] })
    tab <- wb_watch(function() { s <- sel(); c <- cfg(); st$tick; if (is.null(s)) return(NULL)
      tryCatch(results_table(c, root, s$latest_run, compute = FALSE), error = function(e) { fail(e); NULL }) }, job = job, screen = scr)   # CIs from the jobs' caches only
    lockbox <- wb_watch(function() { st$tick; lockbox_uses(root) }, job = job, every = 5000, screen = scr)
    frame <- wb_watch(function() { ds <- designs(); list(path = cfg()$.path, state = if (is.null(cfg())) "no_project" else if (is.null(ds) || !nrow(ds)) "none" else "ok") }, screen = scr)

    output$page <- shiny::renderUI({
      f <- frame(); l <- L(); if (is.null(f)) return(NULL)
      head <- shiny::tagList(shiny::h1(i18n("title.results", lang = l)), shiny::p(class = "lead", i18n("results.lead", lang = l)))
      if (identical(f$state, "no_project")) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      if (identical(f$state, "none")) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("results.none", lang = l))))
      shiny::tagList(head,
        shiny::div(class = "action wb-inline", style = "margin:0 0 10px",
          shiny::uiOutput(ns("design_choice")),
          shiny::checkboxInput(ns("show_ids"), i18n("results.show_ids", lang = l), value = isTRUE(shiny::isolate(input$show_ids)))),
        shiny::uiOutput(ns("table")),
        shiny::div(class = "action", shiny::uiOutput(ns("promote_btn"), inline = TRUE), shiny::tags$span(class = "note", shiny::uiOutput(ns("lockbox_line"), inline = TRUE))), shiny::uiOutput(ns("promote_outcome")),
        shiny::div(class = "wb-two", style = "margin-top:22px",
          shiny::div(class = "wb-panel", shiny::h2(style = "margin-top:0", i18n("results.h_routing", lang = l)), shiny::uiOutput(ns("routing")), shiny::uiOutput(ns("audit_outcome"))),
          shiny::div(class = "wb-panel", shiny::h2(style = "margin-top:0", i18n("results.h_aggregate", lang = l)), shiny::uiOutput(ns("aggregate")))),
        shiny::h2(i18n("results.h_curves", lang = l)), shiny::uiOutput(ns("curves")),
        shiny::h2(i18n("results.h_detail", lang = l)), shiny::uiOutput(ns("detail")),
        shiny::h2(i18n("results.h_paired", lang = l)), shiny::uiOutput(ns("paired")),
        shiny::uiOutput(ns("multi")),
        shiny::h2(i18n("results.h_report", lang = l)),
        shiny::div(class = "action wb-inline", style = "margin-top:0",
          shiny::checkboxGroupInput(ns("rep_formats"), NULL, inline = TRUE, choices = stats::setNames(c("html", "pdf", "docx"), c(i18n("results.fmt_html", lang = l), i18n("results.fmt_pdf", lang = l), i18n("results.fmt_docx", lang = l))), selected = keep("rep_formats", c("html", "pdf", "docx"), group = TRUE)),
          shiny::actionButton(ns("rep_go"), i18n("results.make_report", lang = l), class = "primary"),
          shiny::actionButton(ns("exp_openml"), i18n("results.export_openml", lang = l)), shiny::actionButton(ns("exp_bundle"), i18n("results.export_bundle", lang = l))),
        shiny::uiOutput(ns("job_outcome")),
        shiny::uiOutput(ns("prod_export")), shiny::uiOutput(ns("pop_score")),
        shiny::div(class = "wb-panel", style = "margin-top:12px", shiny::tags$b(i18n("results.report_contains_h", lang = l)), shiny::p(class = "small", style = "margin:6px 0 0", i18n("results.report_contains", lang = l))),
        shiny::uiOutput(ns("outputs")),
        shiny::h2(i18n("results.h_log", lang = l)), shiny::uiOutput(ns("log")))
    })

    output$design_choice <- shiny::renderUI({ ds <- designs(); l <- L(); if (is.null(ds) || !nrow(ds)) return(NULL)
      shiny::selectInput(ns("design"), i18n("results.design", lang = l), stats::setNames(ds$design_key, sprintf(.RES_FMT_DESIGN, ds$design_key, ds$date)), selected = shiny::isolate(input$design) %||% ds$design_key[1], selectize = FALSE) })
    output$lockbox_line <- shiny::renderUI(i18n("results.lockbox", lockbox(), lang = L()))
    # the rows ticked for promotion belong to the run they were ticked in: they survive a redraw of the table, not a change of
    # design, and a row that is promoted meanwhile is no longer counted
    shiny::observeEvent(list(input$promote_rows, input$promote_rows_n), st$ticked <- list(run = sel()$latest_run, rows = as.integer(input$promote_rows)), priority = 20)
    ticked <- function() { t <- tab(); k <- st$ticked; if (is.null(t) || is.null(k$run) || !identical(k$run, sel()$latest_run)) return(integer())
      intersect(k$rows, t$row[!t$failed & is.na(t$promoted_run) & !t$llm]) }
    output$table <- shiny::renderUI({
      t <- tab(); l <- L(); if (is.null(t) || !nrow(t)) return(NULL); ids <- isTRUE(input$show_ids); on <- shiny::isolate(ticked())
      cell <- function(dev, test, lo, hi, pct = FALSE, tlo = NA, thi = NA) { f <- if (pct) .results_pct else .results_num
        shiny::tags$td(class = "num", f(dev), .results_ci(lo, hi, pct), if (!is.na(test)) shiny::tagList(" → ", shiny::tags$b(f(test)), .results_ci(tlo, thi, pct))) }
      best <- if (any(!t$failed)) t$row[!t$failed][which.max(t$top1[!t$failed])] else NA
      shiny::tagList(
        shiny::tags$table(class = "wb-table", id = "restable",
          shiny::tags$tr(lapply(c("th_pipeline", "th_split", "th_top1", "th_top10", "th_auto95", "th_macro_f1", "th_sec", "th_llm", "th_promote"), function(k)
            shiny::tags$th(class = if (!k %in% c("th_pipeline", "th_split", "th_promote")) "num", i18n(paste0("results.", k), lang = l), if (k == "th_promote") wb_help("results.help_promote", l)))),
          lapply(seq_len(nrow(t)), function(k) { r <- t[k]
            can_promote <- !r$failed && is.na(r$promoted_run) && !r$llm
            shiny::tags$tr(class = if (identical(r$row, best)) "best",
              shiny::tags$td(r$text, if (ids) shiny::tags$div(class = "small muted", r$id),
                if (r$failed) shiny::tags$div(class = "small flag", i18n("results.imputed", r$failure_type %||% "", lang = l)),
                if (!is.na(r$promoted_run)) shiny::tags$div(class = "small muted", i18n("results.promoted_on", r$promoted_date, r$promoted_reason, lang = l))),
              shiny::tags$td(r$split),
              cell(r$top1, r$test_top1, r$top1_lo, r$top1_hi, tlo = r$test_top1_lo, thi = r$test_top1_hi),
              cell(r$top10, r$test_top10, r$top10_lo, r$top10_hi),
              cell(r$coverage95, r$test_coverage95, r$coverage95_lo, r$coverage95_hi, pct = TRUE, tlo = r$test_coverage95_lo, thi = r$test_coverage95_hi),
              cell(r$macro_f1, r$test_macro_f1, NA, NA),
              shiny::tags$td(class = "num", .results_cost(r$sec_per_1000)),
              shiny::tags$td(class = "num", if (r$llm_per_record > 0) sprintf("%.2f", r$llm_per_record) else "0",
                if (r$tokens_per_record > 0) shiny::tags$div(class = "small muted", i18n("results.tokens", .results_cost(r$tokens_per_record), lang = l))),
              shiny::tags$td(if (can_promote) shiny::tags$input(type = "checkbox", class = "wb-promote", value = r$row, checked = if (r$row %in% on) NA else NULL, onchange = .results_check_js(ns("promote_rows")))
                             else if (r$llm && is.na(r$promoted_run)) shiny::tags$span(class = "small muted", title = i18n("results.llm_refused", lang = l), "—"))) })),
        shiny::tags$p(class = "small muted", i18n("results.note", t$policy[1] %||% "", .data_fmt(t$n_dev[1]), lang = l)),
        if (any(!is.na(t$top1_lo) & t$top1_hi - t$top1_lo < 1e-12 | !is.na(t$top10_lo) & t$top10_hi - t$top10_lo < 1e-12)) shiny::tags$p(class = "small muted", i18n("results.zero_ci", lang = l)),
        if (any(!is.na(t$test_coverage95) & is.na(t$test_coverage95_lo))) shiny::tags$p(class = "small muted", i18n("results.no_test_cov_ci", lang = l)),
        if (any(!is.na(t$promoted_run))) shiny::tags$p(class = "small muted", i18n("results.optimism", lang = l)))
    })
    output$promote_btn <- shiny::renderUI({ n <- length(ticked()); l <- L()
      shiny::actionButton(ns("promote"), i18n(if (n == 1L) "results.promote_one" else "results.promote_n", n, lang = l), class = "primary") })

    # ---- promotion: the confirmation states the counter; a reason is required; one background job ------------------------
    shiny::observeEvent(input$promote, { n <- length(ticked()); l <- L()
      if (!n) return(shiny::showNotification(i18n("results.promote_none", lang = l), type = "warning"))
      shiny::showModal(shiny::modalDialog(title = i18n("results.confirm_title", lang = l),
        shiny::p(i18n("results.confirm_body", n, lockbox(), lockbox() + n, lang = l)), shiny::p(class = "small muted", i18n("results.confirm_reuse", lang = l)),
        shiny::textAreaInput(ns("reason"), i18n("results.reason", lang = l), width = "100%", rows = 2),
        footer = shiny::tagList(shiny::modalButton(i18n("results.cancel", lang = l)), shiny::actionButton(ns("promote_go"), i18n("results.confirm", lang = l), class = "primary")))) })
    shiny::observeEvent(input$promote_go, tryCatch({ c <- cfg(); s <- sel(); l <- L(); rows <- ticked(); if (!length(rows)) stop(i18n("results.promote_none", lang = l), call. = FALSE)
      if (!nzchar(trimws(input$reason %||% ""))) stop(i18n("results.reason_required", lang = l), call. = FALSE)
      if (is.na(s$file)) stop(i18n("results.no_design_file", lang = l), call. = FALSE)
      shiny::removeModal(); if (is.null(job)) return(invisible())
      job_run(job, root, action = i18n("results.job_promote", length(rows), s$design_key, lang = l), owner = "results_promote", fn = results_promote_job,
              args = c(list(root = root, design_path = s$file, rows = rows, reason = trimws(input$reason), engine_root = get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)),
                       if (!is.null(c$.path)) list(cfg_path = c$.path) else list(cfg = c)))
      st$owner <- "results" }, wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"), error = fail))

    # ---- drill-down per row ------------------------------------------------------------------------------------------------
    output$detail <- shiny::renderUI({ t <- tab(); l <- L(); if (is.null(t) || !nrow(t)) return(NULL)
      ch <- stats::setNames(t$row, sprintf(.RES_FMT_ROW, t$row, t$text)); r0 <- shiny::isolate(input$detail_row) %||% t$row[1]
      shiny::tagList(shiny::div(class = "action wb-inline", style = "margin:0 0 8px",
        shiny::selectInput(ns("detail_row"), i18n("results.row", lang = l), ch, selected = r0, selectize = FALSE), shiny::uiOutput(ns("detail_split_ui"), inline = TRUE)),
        shiny::uiOutput(ns("detail_body"))) })
    output$detail_split_ui <- shiny::renderUI({ t <- tab(); l <- L(); r0 <- as.integer(input$detail_row %||% NA); if (is.null(t) || is.na(r0)) return(NULL)
      if (is.na(t[row == r0]$promoted_run[1] %||% NA)) return(NULL)
      shiny::radioButtons(ns("detail_split"), NULL, inline = TRUE, selected = shiny::isolate(input$detail_split) %||% "dev",
                          choices = stats::setNames(c("dev", "test"), c(i18n("results.split_dev", lang = l), i18n("results.split_test", lang = l)))) })
    detail_data <- shiny::reactive({ t <- tab(); s <- sel(); r0 <- as.integer(input$detail_row %||% NA); if (is.null(t) || is.na(r0)) return(NULL)
      r <- t[row == r0]; if (!nrow(r)) return(NULL); test <- identical(input$detail_split, "test") && !is.na(r$promoted_run)
      ev <- if (test) results_test_eval(r$promoted_run) else results_row_eval(s$latest_run, r0)
      sm <- tryCatch(jsonlite::read_json(file.path(s$latest_run, "summary.json"), simplifyVector = TRUE), error = function(e) NULL)
      valid <- if (test) jsonlite::read_json(file.path(r$promoted_run, "eval_metrics.json"), simplifyVector = TRUE)$overall$valid_divisions else sm$valid
      list(r = r, test = test, ev = ev, det = if (!is.null(ev)) results_detail(ev, valid) else NULL, ex = results_row_extras(s$latest_run, r0),
           excl = if (test) results_excluded_block(r$promoted_run) else NULL, search = results_search_of(cfg(), root, s$design_key)) })
    output$detail_body <- shiny::renderUI({ x <- detail_data(); l <- L(); if (is.null(x)) return(NULL)
      if (is.null(x$det)) return(shiny::div(class = "wb-placeholder", i18n(if (x$r$failed) "results.detail_failed" else "results.detail_old", x$ex$failed %||% "", lang = l)))
      d <- x$det; p3 <- function(v) sprintf("%.3f", v)
      tbl <- function(df, cols, heads, fmt = list()) shiny::tags$table(class = "wb-table", shiny::tags$tr(lapply(heads, shiny::tags$th)),
        lapply(seq_len(nrow(df)), function(k) shiny::tags$tr(lapply(cols, function(cc) { v <- df[[cc]][k]; shiny::tags$td(if (!is.null(fmt[[cc]])) fmt[[cc]](v) else as.character(v)) }))))
      h <- function(k) shiny::h3(i18n(paste0("results.d_", k), lang = l))
      shiny::tagList(
        shiny::div(class = "wb-two",
          shiny::div(h("seen"), if (!is.null(d$seen)) tbl(d$seen, c("seen", "records", "share", "top1"), c(i18n("results.c_seen", lang = l), i18n("results.c_records", lang = l), i18n("results.c_share", lang = l), i18n("results.th_top1", lang = l)),
                                                       list(seen = function(v) i18n(if (isTRUE(v)) "results.seen_yes" else "results.seen_no", lang = l), share = .results_pct, top1 = p3)),
                     h("calibration"), if (!is.null(d$reliability)) shiny::p(i18n("results.ece_brier", p3(d$reliability$ece), p3(d$reliability$brier), lang = l)) else shiny::p(class = "muted", i18n("results.no_calibrated", lang = l)),
                     shiny::plotOutput(ns("plot_cov"), height = "220px")),
          shiny::div(h("confusion"), tbl(d$confusion, c("true", "predicted", "weight"), c(i18n("results.c_true", lang = l), i18n("results.c_predicted", lang = l), i18n("results.c_weight", lang = l)), list(weight = function(v) format(round(v, 1), big.mark = ","))))),
        h("per_class"), tbl(utils::head(d$per_class, 30L), c("class", "records", "true_share", "predicted_share", "precision", "recall", "f1"),
                            c(i18n("results.c_class", lang = l), i18n("results.c_records", lang = l), i18n("results.c_true_share", lang = l), i18n("results.c_pred_share", lang = l), i18n("results.c_precision", lang = l), i18n("results.c_recall", lang = l), "F1"),
                            list(true_share = .results_pct, predicted_share = .results_pct, precision = p3, recall = p3, f1 = p3)),
        if (nrow(d$per_class) > 30L) shiny::p(class = "small muted", i18n("results.per_class_more", nrow(d$per_class), lang = l)),
        if (!x$test && !is.null(x$ex$stages) && nrow(x$ex$stages) > 1L) shiny::tagList(h("stages"), tbl(x$ex$stages, intersect(c("stage", "block", "method", "role", "docs", "share", "accuracy"), names(x$ex$stages)),
            intersect(c("stage", "block", "method", "role", "docs", "share", "accuracy"), names(x$ex$stages)), list(share = .results_pct, accuracy = function(v) if (is.na(v)) "—" else p3(v)))),
        if (!is.null(x$ex$rag)) shiny::tagList(h("rag"), shiny::p(i18n("results.rag_line", x$ex$rag$calls, x$ex$rag$from_cache, format(x$ex$rag$tokens, big.mark = ","), x$ex$rag$fingerprints, lang = l)),
                                                tbl(x$ex$rag$outcomes, c("outcome", "N"), c(i18n("results.c_outcome", lang = l), i18n("results.c_records", lang = l)))),
        h("excluded"), if (!is.null(x$excl)) shiny::tagList(shiny::p(i18n("results.excluded_line", x$excl$records, lang = l)), tbl(x$excl$predicted, c("code", "N"), c(i18n("results.c_predicted", lang = l), i18n("results.c_records", lang = l))))
                       else shiny::p(class = "small muted", i18n("results.excluded_dev", lang = l)),
        if (!is.null(x$search)) shiny::tagList(h("search"), shiny::p(i18n("results.search_line", x$search$summary$evaluations %||% NA, basename(x$search$dir), lang = l)),
                                               if (!is.null(x$search$curve)) shiny::plotOutput(ns("plot_search"), height = "200px")))
    })
    output$plot_cov <- shiny::renderPlot({ x <- detail_data(); cv <- x$det$coverage$curve; if (is.null(cv) || !nrow(cv)) return(NULL)
      graphics::par(mar = c(4, 4, 1, 1)); graphics::plot(cv$coverage, cv$accuracy, type = "l", lwd = 2, col = "#0f766e", xlim = c(0, 1), ylim = c(min(0.5, min(cv$accuracy, na.rm = TRUE)), 1),
        xlab = i18n("results.ax_coverage", lang = L()), ylab = i18n("results.ax_accuracy", lang = L())); graphics::abline(h = c(0.95, 0.90), lty = c(2, 3), col = "grey50") },
      width = 480, height = 220)   # a fixed size: a width that follows the page can loop (scrollbar on / off)
    output$plot_search <- shiny::renderPlot({ x <- detail_data(); cv <- x$search$curve; if (is.null(cv) || !nrow(cv)) return(NULL)
      yc <- intersect(c("best", "objective", "best_objective"), names(cv))[1]; xc <- intersect(c("seconds", "elapsed", "evaluation", "fidelity"), names(cv))[1]; if (is.na(yc) || is.na(xc)) return(NULL)
      graphics::par(mar = c(4, 4, 1, 1)); graphics::plot(cv[[xc]], cv[[yc]], type = "s", lwd = 2, col = "#1d4ed8", xlab = xc, ylab = yc) }, width = 480, height = 200)

    # ---- paired comparison ---------------------------------------------------------------------------------------------------
    # its choices follow the rows only: a job that ends fills in intervals in the table, and the computed difference stays (part E)
    pair_rows <- wb_watch(function() { t <- tab(); if (is.null(t)) NULL else data.frame(row = t$row, text = t$text) }, screen = scr)
    output$paired <- shiny::renderUI({ t <- pair_rows(); l <- L(); if (is.null(t) || nrow(t) < 2L) return(shiny::p(class = "muted", i18n("results.paired_need_two", lang = l)))
      ch <- stats::setNames(t$row, sprintf(.RES_FMT_ROW, t$row, t$text))
      shiny::tagList(shiny::div(class = "action wb-inline", style = "margin:0",
        shiny::selectInput(ns("pa"), i18n("results.pair_a", lang = l), ch, selected = shiny::isolate(input$pa) %||% t$row[1], selectize = FALSE), shiny::selectInput(ns("pb"), i18n("results.pair_b", lang = l), ch, selected = shiny::isolate(input$pb) %||% t$row[2], selectize = FALSE),
        shiny::selectInput(ns("pm"), i18n("results.metric", lang = l), stats::setNames(c("accuracy", "top10", "macro_f1"), c(i18n("results.th_top1", lang = l), i18n("results.th_top10", lang = l), i18n("results.th_macro_f1", lang = l))), selected = shiny::isolate(input$pm) %||% "accuracy", selectize = FALSE),
        shiny::actionButton(ns("pgo"), i18n("results.compare", lang = l))),
        shiny::uiOutput(ns("paired_out"))) })
    # computed on request only (a bootstrap of 1,000 resamples), never while the screen renders
    output$paired_out <- shiny::renderUI({ shiny::req(input$pgo); s <- sel(); l <- L()
      a <- as.integer(shiny::isolate(input$pa) %||% NA); b <- as.integer(shiny::isolate(input$pb) %||% NA); pm <- shiny::isolate(input$pm) %||% "accuracy"; if (is.null(s) || is.na(a) || is.na(b)) return(NULL)
      if (a == b) return(shiny::p(class = "muted", i18n("results.paired_same", lang = l)))
      sm <- tryCatch(jsonlite::read_json(file.path(s$latest_run, "summary.json"), simplifyVector = TRUE), error = function(e) NULL)
      ea <- results_row_eval(s$latest_run, a); eb <- results_row_eval(s$latest_run, b)
      if (is.null(ea) || is.null(eb)) return(shiny::p(class = "muted", i18n("results.paired_missing", lang = l)))
      x <- tryCatch(results_paired(ea, eb, pm, sm$valid), error = function(e) e)
      if (inherits(x, "error")) return(shiny::p(class = "flag", conditionMessage(x)))
      shiny::p(shiny::tags$b(sprintf(.RES_FMT_DIFF, x$estimate)), sprintf(.RES_FMT_DIFF_CI, x$ci_lo, x$ci_hi), " · ", i18n("results.paired_line", sprintf("%.0f%%", 100 * x$share_same_sign), x$B, nrow(ea), lang = l),
        shiny::tags$br(), shiny::tags$span(class = "small muted", i18n("results.paired_read", lang = l))) })

    # ---- experiment log --------------------------------------------------------------------------------------------------------
    runs_log <- wb_watch(function() { c <- cfg(); st$tick; if (is.null(c)) NULL else tryCatch(results_log(c, root), error = function(e) NULL) }, job = job, screen = scr)
    output$log <- shiny::renderUI({ l <- L(); if (is.null(cfg())) return(NULL)
      lg <- runs_log(); if (is.null(lg) || !nrow(lg)) return(shiny::p(class = "muted", i18n("results.log_none", lang = l)))
      shiny::tags$table(class = "wb-table", shiny::tags$tr(lapply(c("c_when", "c_kind", "c_what", "c_split", "c_policy"), function(k) shiny::tags$th(i18n(paste0("results.", k), lang = l)))),
        lapply(seq_len(min(nrow(lg), 50L)), function(k) shiny::tags$tr(shiny::tags$td(lg$date[k]), shiny::tags$td(i18n(paste0("results.kind_", gsub(" ", "_", lg$kind[k])), lang = l)),
                                                              shiny::tags$td(lg$what[k]), shiny::tags$td(lg$split[k]), shiny::tags$td(lg$policy[k] %||% "")))) })

    # ---- part B: routing as one slider -------------------------------------------------------------------------------------
    row_ev <- function(r, test) if (test) results_test_eval(r$promoted_run) else results_row_eval(sel()$latest_run, r$row)
    output$routing <- shiny::renderUI({ t <- tab(); l <- L(); if (is.null(t) || !nrow(t)) return(NULL); ok <- t[failed == FALSE]
      if (!nrow(ok)) return(NULL); best <- ok$row[which.max(ok$top1)]
      shiny::tagList(shiny::div(class = "wb-inline", shiny::selectInput(ns("rt_row"), i18n("results.row", lang = l), stats::setNames(ok$row, sprintf(.RES_FMT_ROW, ok$row, ok$text)),
                                                                 selected = shiny::isolate(input$rt_row) %||% best, selectize = FALSE)),
        shiny::div(class = "wb-slider", shiny::tags$span(i18n("results.rt_threshold", lang = l)),
          shiny::sliderInput(ns("rt_t"), NULL, min = 0.50, max = 0.99, value = shiny::isolate(input$rt_t) %||% 0.90, step = 0.01, ticks = FALSE, width = "220px")),
        shiny::uiOutput(ns("routing_out"))) })
    routing_data <- shiny::reactive({ t <- tab(); r0 <- as.integer(input$rt_row %||% NA); tt <- as.numeric(input$rt_t %||% 0.9); if (is.null(t) || is.na(r0)) return(NULL)
      r <- t[row == r0]; if (!nrow(r)) return(NULL); test <- !is.na(r$promoted_run); ev <- row_ev(r, test); if (is.null(ev) || !"p" %in% names(ev)) return(list(r = r, test = test, none = TRUE))
      th <- if (!test && isTRUE(input$rt_per_class)) results_row_thresholds(sel()$latest_run, r0) else NULL
      list(r = r, test = test, ev = ev, x = results_routing(ev, tt, th), has_th = !test && !is.null(results_row_thresholds(sel()$latest_run, r0))) })
    output$routing_out <- shiny::renderUI({ d <- routing_data(); l <- L(); if (is.null(d)) return(NULL)
      if (isTRUE(d$none)) return(shiny::p(class = "muted", i18n("results.no_calibrated", lang = l))); x <- d$x
      shiny::tagList(
        if (d$has_th) shiny::checkboxInput(ns("rt_per_class"), i18n("results.rt_per_class", lang = l), value = isTRUE(shiny::isolate(input$rt_per_class))),
        shiny::div(class = "wb-two", style = "gap:10px;margin-top:6px",
          shiny::tags$span(class = "big", .results_pct(x$coverage), shiny::tags$small(i18n("results.rt_auto", lang = l))),
          shiny::tags$span(class = "big", sprintf(.RES_FMT_PCT1, 100 * x$expected_error), shiny::tags$small(i18n("results.rt_err", sprintf(.RES_FMT_PCT1, 100 * x$measured_error), .data_fmt(x$auto_n), lang = l))),
          shiny::tags$span(class = "big", format(round(x$manual_records), big.mark = ","), shiny::tags$small(i18n(if (d$test) "results.rt_manual_test" else "results.rt_manual_dev", lang = l)))),
        shiny::p(class = "small muted", i18n(if (d$test) "results.rt_source_test" else "results.rt_source_dev", format(round(x$population), big.mark = ","), lang = l)),
        if (d$test) shiny::div(class = "action wb-inline", shiny::numericInput(ns("rt_size"), i18n("results.rt_size", lang = l), value = keep("rt_size", 1200, d$r$promoted_run), min = 10, step = 100),
                               shiny::actionButton(ns("rt_audit"), i18n("results.rt_audit", lang = l)))
        else shiny::p(class = "small muted", i18n("results.rt_audit_promoted_only", lang = l))) })
    shiny::observeEvent(input$rt_audit, tryCatch({ d <- routing_data(); c <- cfg(); l <- L(); if (is.null(d) || !d$test) return(invisible())
      if (is.null(job)) return(invisible())
      spec <- list(purpose = "audit", frame = "subsample", source = d$r$promoted_run, threshold = as.numeric(input$rt_t), size = as.integer(input$rt_size %||% 1200), min_per_class = 5L, seed = 1L)
      job_run(job, root, action = i18n("results.job_audit", as.integer(input$rt_size %||% 1200), format(input$rt_t), lang = l), owner = "results_audit", fn = results_audit_job,
              args = c(list(root = root, spec = spec, engine_root = get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)), if (!is.null(c$.path)) list(cfg_path = c$.path) else list(cfg = c))) },
      wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"), error = fail))

    # ---- part B: the aggregate block (on request; cached in the row folder) --------------------------------------------------
    output$aggregate <- shiny::renderUI({ t <- tab(); l <- L(); if (is.null(t) || !nrow(t)) return(NULL); ok <- t[failed == FALSE]; if (!nrow(ok)) return(NULL)
      shiny::tagList(shiny::div(class = "action wb-inline", style = "margin:0",
        shiny::selectInput(ns("ag_row"), i18n("results.row", lang = l), stats::setNames(ok$row, sprintf(.RES_FMT_ROW, ok$row, ok$text)), selected = shiny::isolate(input$ag_row) %||% ok$row[which.max(ok$top1)], selectize = FALSE),
        shiny::actionButton(ns("ag_go"), i18n("results.ag_compute", lang = l))),
        shiny::p(class = "small muted", i18n("results.ag_note", lang = l)), shiny::uiOutput(ns("aggregate_out"))) })
    output$aggregate_out <- shiny::renderUI({ shiny::req(input$ag_go); l <- L(); t <- shiny::isolate(tab()); s <- shiny::isolate(sel()); r0 <- as.integer(shiny::isolate(input$ag_row))
      r <- t[row == r0]; if (!nrow(r)) return(NULL)
      a <- tryCatch(results_aggregate(cfg(), root, s$latest_run, r), error = function(e) e)
      if (inherits(a, "error")) return(shiny::p(class = "flag", conditionMessage(a)))
      tb <- a$table[order(-abs(bias_naive))][seq_len(min(.N, 10L))]; p1 <- function(x) if (is.na(x)) "\u2014" else sprintf(.RES_FMT_PCT1, 100 * x); pb <- function(x) if (is.na(x)) "" else sprintf(.RES_FMT_PT, 100 * x)
      top <- aggregate_top_bias(a, 2L)
      shiny::tagList(
        shiny::p(i18n("results.ag_line", paste(sprintf(.RES_FMT_BIAS, 100 * top$bias_naive, top$class), collapse = ", "), p1(a$tv_naive), p1(a$tv_cal), lang = l)),
        shiny::tags$table(class = "wb-table", shiny::tags$tr(lapply(c("c_class", "ag_true", "ag_naive", "ag_cal", "ag_inv"), function(k) shiny::tags$th(i18n(paste0("results.", k), lang = l)))),
          lapply(seq_len(nrow(tb)), function(k) { x <- tb[k]; shiny::tags$tr(shiny::tags$td(x$class), shiny::tags$td(p1(x$true_share)),
            shiny::tags$td(p1(x$naive_share), shiny::tags$span(class = "small muted", pb(x$bias_naive))),
            shiny::tags$td(shiny::tags$b(p1(x$corrected_cal)), shiny::tags$span(class = "small muted", if (!is.na(x$cal_lo)) sprintf(.RES_FMT_CI_PCT, p1(x$cal_lo), p1(x$cal_hi)))),
            shiny::tags$td(p1(x$corrected_inv), if (!is.na(x$corrected_inv) && x$corrected_inv < 0) shiny::tags$span(class = "small flag", i18n("results.ag_negative", lang = l)))) })),
        shiny::p(class = "small muted", i18n("results.ag_setting", a$setting, a$B, lang = l),
                 if (length(a$inv_reason) && !all(is.na(a$inv_reason))) paste0(" ", i18n("results.ag_inv_note", paste(stats::na.omit(a$inv_reason), collapse = "; "), lang = l)),
                 if (length(a$negative_inv)) paste0(" ", i18n("results.ag_negatives", paste(a$negative_inv, collapse = ", "), lang = l)))) })

    # ---- part B: the two curves (rows on / off; the routing threshold as a marker) -------------------------------------------
    output$curves <- shiny::renderUI({ t <- tab(); l <- L(); if (is.null(t) || !nrow(t)) return(NULL); ok <- t[failed == FALSE]
      shiny::tagList(shiny::checkboxGroupInput(ns("cv_rows"), NULL, inline = TRUE, choices = stats::setNames(ok$row, sprintf(.RES_FMT_ROW, ok$row, ok$text)),
                                               selected = shiny::isolate(input$cv_rows) %||% utils::head(ok$row, 5L)),
        shiny::div(class = "wb-two", shiny::plotOutput(ns("plot_topk"), height = "320px"), shiny::plotOutput(ns("plot_covacc"), height = "320px")),
        shiny::p(class = "small muted", i18n("results.cv_note", lang = l))) })
    curve_evs <- shiny::reactive({ t <- tab(); s <- sel(); rr <- as.integer(input$cv_rows %||% integer()); if (is.null(t) || !length(rr)) return(list())
      x <- lapply(rr, function(i) results_row_eval(s$latest_run, i)); names(x) <- sprintf(.RES_FMT_ROW, rr, t$text[match(rr, t$row)]); Filter(Negate(is.null), x) })
    output$plot_topk <- shiny::renderPlot(results_plot_topk(curve_evs(), lang = L()), width = 520, height = 320)
    output$plot_covacc <- shiny::renderPlot({ d <- routing_data(); mk <- if (!is.null(d$x) && !d$test && as.integer(input$rt_row %||% -1) %in% as.integer(input$cv_rows %||% integer())) d$x else NULL
      results_plot_coverage(curve_evs(), lang = L(), marker = mk) }, width = 520, height = 320)

    # ---- part C: the report, the exports (one background job each) and the multi-project block --------------------------------
    run_job <- function(action, fn, args) tryCatch({ c <- cfg(); if (is.null(job)) return(invisible())
      job_run(job, root, action = action, owner = "results", fn = fn, args = c(args, list(root = root, engine_root = get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)),
                                                                               if (!is.null(c$.path)) list(cfg_path = c$.path) else list(cfg = c))) },
      wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"), error = fail)
    shiny::observeEvent(input$rep_go, { s <- sel(); if (is.null(s)) return(); f <- input$rep_formats %||% "html"
      run_job(i18n("results.job_report", s$design_key, lang = L()), report_job, list(run_dir = s$latest_run, formats = f)) })
    shiny::observeEvent(input$exp_openml, { s <- sel(); if (is.null(s)) return(); run_job(i18n("results.job_openml", s$design_key, lang = L()), export_job, list(run_dir = s$latest_run, what = "openml")) })
    shiny::observeEvent(input$exp_bundle, { s <- sel(); if (is.null(s)) return(); run_job(i18n("results.job_bundle", s$design_key, lang = L()), export_job, list(run_dir = s$latest_run, what = "bundle")) })
    # how the last job of each button ended: the reason and the log, or the files (task 17 parts B and E)
    output$job_outcome <- wb_job_outcome(job, "results", root, cfg, L, link = wb_job_files(root))
    output$promote_outcome <- wb_job_outcome(job, "results_promote", root, cfg, L); output$audit_outcome <- wb_job_outcome(job, "results_audit", root, cfg, L)
    made <- wb_watch(function() { s <- sel(); if (is.null(s)) return(NULL); c <- cfg()
      base <- sprintf("%s_%s_%s", c$project$name %||% "project", s$design_key, basename(s$latest_run))
      rep <- Sys.glob(file.path(root, "reports", "out", paste0(base, ".*"))); ex <- Sys.glob(file.path(root, "reports", "out", "openml", paste0(base, "_row*.json")))
      bd <- file.path(root, "reports", "out", "bundles", base); if (!length(rep) && !length(ex) && !dir.exists(bd)) return(NULL)
      c(rep, ex, if (dir.exists(bd)) bd) }, job = job, every = 5000, screen = scr)
    output$outputs <- shiny::renderUI({ f <- made(); if (length(f)) shiny::tags$ul(class = "small", lapply(f, function(x) shiny::tags$li(wb_out_link(root, x)))) })
    multi <- shiny::reactive({ s <- sel(); c <- cfg(); if (is.null(s) || is.null(c)) return(NULL)
      cf <- file.path(root, "config", project_files(root))
      cfgs <- Filter(Negate(is.null), lapply(cf, function(p) tryCatch(suppressWarnings(load_config(path = p, root = root)), error = function(e) NULL)))
      cfgs <- cfgs[!duplicated(vapply(cfgs, function(x) x$project$name %||% "", ""))]
      tryCatch(results_multiproject(cfgs, root, s$design), error = function(e) NULL) })
    output$multi <- shiny::renderUI({ mp <- multi(); l <- L(); if (is.null(mp) || is.null(mp$average)) return(NULL)
      pr <- mp$projects; av <- mp$average
      shiny::tagList(shiny::h2(i18n("results.h_multi", lang = l)),
        shiny::p(class = "small muted", i18n("results.multi_projects", paste(sprintf(.RES_FMT_DESIGN, pr$project, pr$evidence), collapse = ", "), mp$N, mp$k, lang = l)),
        shiny::tags$table(class = "wb-table", shiny::tags$tr(lapply(c("c_row", "multi_rank", "multi_scaled"), function(k) shiny::tags$th(i18n(paste0("results.", k), lang = l)))),
          lapply(seq_len(nrow(av)), function(k) shiny::tags$tr(shiny::tags$td(av$canonical[k]), shiny::tags$td(class = "num", sprintf(.RES_FMT_RANK, av$mean_rank[k])), shiny::tags$td(class = "num", sprintf(.RES_FMT_RANK, av$mean_scaled[k]))))),
        shiny::p(class = "small muted", if (!is.null(mp$friedman)) i18n("results.multi_friedman", sprintf(.RES_FMT_RANK, mp$friedman$statistic), format.pval(mp$friedman$p, digits = 2), sprintf(.RES_FMT_RANK, mp$cd), lang = l)),
        if (!is.na(mp$warning)) shiny::p(class = "small flag", i18n("results.multi_warning", mp$N, sprintf(.RES_FMT_RANK, mp$cd), lang = l)),
        shiny::plotOutput(ns("plot_cd"), height = "220px")) })
    output$plot_cd <- shiny::renderPlot({ mp <- multi(); if (is.null(mp$average)) return(NULL); results_plot_cd(mp) }, width = 720, height = 220)

    # ---- task 14b: "Export for production" for promoted rows (the one background job; the folder and its zip) -------------------
    output$prod_export <- shiny::renderUI({ t <- tab(); l <- L(); if (is.null(t)) return(NULL); pr <- t[!is.na(promoted_run)]
      if (!nrow(pr)) return(shiny::p(class = "small muted", i18n("results.prod_none", lang = l)))
      shiny::div(class = "action wb-inline", style = "margin-top:6px",
        shiny::selectInput(ns("prod_row"), i18n("results.prod_row", lang = l), stats::setNames(pr$row, sprintf(.RES_FMT_ROW, pr$row, pr$text)), selected = shiny::isolate(input$prod_row) %||% pr$row[1], selectize = FALSE),
        shiny::actionButton(ns("prod_go"), i18n("results.prod_export", lang = l), class = "primary")) })
    # ---- task 15 part A2: "Score the population" (promoted rows; under the research policy also dev rows, fitted first and labelled so)
    output$pop_score <- shiny::renderUI({ t <- tab(); l <- L(); c <- cfg(); if (is.null(t) || is.null(c)) return(NULL)
      if (is.null(proj_population_path(c))) return(shiny::p(class = "small muted", i18n("results.pop_none", lang = l)))
      research <- identical(tryCatch(design_load(sel()$file)$policy, error = function(e) NULL) %||% "production", "research")   # dev rows only under the research policy
      ok <- t[failed == FALSE & (!is.na(promoted_run) | research)]; if (!nrow(ok)) return(shiny::p(class = "small muted", i18n("results.pop_no_rows", lang = l)))
      lab <- sprintf(.RES_FMT_ROW, ok$row, ok$text); lab[is.na(ok$promoted_run)] <- paste(lab[is.na(ok$promoted_run)], i18n("results.pop_dev_mark", lang = l))
      shiny::div(class = "action wb-inline", style = "margin-top:6px",
        shiny::selectInput(ns("pop_row"), i18n("results.pop_row", lang = l), stats::setNames(ok$row, lab), selected = shiny::isolate(input$pop_row) %||% ok$row[1], selectize = FALSE),
        shiny::actionButton(ns("pop_go"), i18n("results.pop_go", lang = l), class = "primary"),
        shiny::p(class = "small muted", i18n("results.pop_note", lang = l))) })
    shiny::observeEvent(input$pop_go, { t <- tab(); s <- sel(); r <- t[row == as.integer(input$pop_row)]; if (!nrow(r)) return()
      run_job(i18n("results.job_pop", r$text, lang = L()), population_job,
              if (!is.na(r$promoted_run)) list(run_dir = r$promoted_run) else list(design_path = s$file, row = r$row)) })
    shiny::observeEvent(input$prod_go, { t <- tab(); r <- t[row == as.integer(input$prod_row)]; if (!nrow(r) || is.na(r$promoted_run)) return()
      run_job(i18n("results.job_prod", r$text, lang = L()), export_production_job, list(run_dir = r$promoted_run)) })
    invisible(NULL)
  })
}
