# R/mod_batches.R -- the Batches tab of screen 3 (task 12 part A; the manager's side): the batch table, New batch with the
# four purpose cards (plain language, as in the mockup), the design per purpose with size advice, coders / overlap / gold
# items, Create as a job (batch_from_spec -> batch_create), and the iteration panel (a placeholder until part D).
# Coders are pseudonymous ids; their display names come from a local user setting. No side effects at source time.

batches_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_label_batches", shiny::uiOutput(shiny::NS(id)("page")))

batches_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", user = function() Sys.getenv("USER", "user")) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(new = FALSE, purpose = NULL, tick = 0L, frames = list())
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    blist <- shiny::reactive({ c <- cfg(); st$tick; if (!is.null(job)) job$tick; if (is.null(c)) return(data.table()) ; tryCatch(batches_list(c, root), error = function(e) data.table()) })
    sources <- shiny::reactive({ c <- cfg(); st$tick; if (is.null(c)) return(data.table()); tryCatch(label_score_sources(c, root), error = function(e) data.table()) })
    frame <- function(dir, role) { k <- paste(dir, role); if (is.null(st$frames[[k]])) st$frames[[k]] <- audit_frame(cfg(), root, dir, role); st$frames[[k]] }

    output$page <- shiny::renderUI({
      c <- cfg(); l <- L()
      head <- shiny::tagList(shiny::h1(i18n("title.label", lang = l)), shiny::p(class = "lead", i18n("batches.lead", lang = l)), wb_subtabs_ui("label", "batches", l))
      if (is.null(c)) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      b <- blist()
      tbl <- shiny::tags$table(class = "wb-table",
        shiny::tags$tr(lapply(c("th_batch", "th_purpose", "th_design", "th_size", "th_coders", "th_agreement", "th_progress"), function(k) shiny::tags$th(i18n(paste0("batches.", k), lang = l)))),
        if (!nrow(b)) shiny::tags$tr(shiny::tags$td(colspan = 7, class = "muted", i18n("batches.none", lang = l)))
        else lapply(seq_len(nrow(b)), function(k) { r <- b[k]
          shiny::tags$tr(shiny::tags$td(if (!is.na(r$round)) i18n("batches.round", r$round, lang = l), " ", shiny::span(class = "small muted", r$id)),
            shiny::tags$td(i18n(paste0("batches.purpose_", sub("-", "_", r$purpose)), lang = l)),
            shiny::tags$td(i18n(paste0("batches.design_", r$design), lang = l)),
            shiny::tags$td(class = "num", .data_fmt(r$units), shiny::span(class = "small muted", " · ", i18n("batches.records", .data_fmt(r$records), lang = l))),
            shiny::tags$td(paste0(r$coders, " · ", round(100 * r$overlap), "%")),
            shiny::tags$td("—"), shiny::tags$td(i18n(paste0("batches.status_", r$status %||% "open"), lang = l))) }))
      shiny::tagList(head, tbl,
        shiny::div(class = "action", shiny::actionButton(ns("new"), i18n("batches.new", lang = l), class = "primary")),
        if (isTRUE(st$new)) shiny::uiOutput(ns("form")),
        shiny::h2(i18n("batches.iteration", lang = l)), shiny::div(class = "wb-placeholder", i18n("batches.iteration_placeholder", lang = l)))
    })

    output$form <- shiny::renderUI({
      c <- cfg(); l <- L(); pu <- st$purpose; src <- sources()
      cards <- lapply(LABEL_PURPOSES, function(p) { k <- sub("-", "_", p)
        shiny::div(class = paste("purp", if (identical(pu, p)) "on"), onclick = sprintf("Shiny.setInputValue('%s', {p: '%s', n: Math.random()}, {priority: 'event'})", ns("purpose"), p),
                   shiny::tags$b(i18n(paste0("batches.card_", k), lang = l)), shiny::span(i18n(paste0("batches.card_", k, "_text"), lang = l))) })
      body <- if (is.null(pu)) NULL else switch(pu,
        audit = { s <- src[kind == "test"]
          shiny::tagList(shiny::radioButtons(ns("design"), i18n("batches.design", lang = l), stats::setNames(c("stratified", "threshold"), c(i18n("batches.design_stratified", lang = l), i18n("batches.design_threshold", lang = l))), inline = TRUE),
            shiny::selectInput(ns("source"), i18n("batches.source_test", lang = l), stats::setNames(s$dir, paste(s$method, s$id))),
            shiny::checkboxInput(ns("pps"), i18n("batches.pps", lang = l), value = TRUE),
            shiny::div(class = "wb-two", shiny::numericInput(ns("size"), i18n("batches.size", lang = l), 1200, min = 10, step = 100),
              shiny::numericInput(ns("min_per_class"), i18n("batches.min_per_class", lang = l), 5, min = 0),
              shiny::numericInput(ns("threshold"), i18n("batches.threshold_optional", lang = l), NA, min = 0, max = 1, step = 0.05)),
            shiny::uiOutput(ns("advice"))) },
        coding = { s <- src[kind == "test"]
          shiny::tagList(shiny::selectInput(ns("source"), i18n("batches.source_test", lang = l), stats::setNames(s$dir, paste(s$method, s$id))),
            shiny::div(class = "wb-two", shiny::numericInput(ns("threshold"), i18n("batches.threshold_required", lang = l), 0.8, min = 0, max = 1, step = 0.05),
              shiny::numericInput(ns("size"), i18n("batches.size_routed", lang = l), NA, min = 1, step = 100)),
            shiny::selectInput(ns("mode"), i18n("batches.mode", lang = l), stats::setNames(LABEL_MODES, vapply(LABEL_MODES, function(m) i18n(paste0("batches.mode_", sub("-", "_", m)), lang = l), "")), selected = "suggestions-first")) },
        train = { s <- src[kind == "train"]
          shiny::tagList(shiny::selectInput(ns("source"), i18n("batches.source_train", lang = l), stats::setNames(s$dir, paste(s$method, s$id))),
            shiny::selectInput(ns("source2"), i18n("batches.source2", lang = l), c(stats::setNames("", i18n("batches.none_option", lang = l)), stats::setNames(s$dir, paste(s$method, s$id)))),
            shiny::div(class = "wb-two", lapply(c("uncertainty", "disagreement", "rare", "random"), function(k)
              shiny::numericInput(ns(paste0("share_", k)), i18n(paste0("batches.comp_", k), lang = l), c(uncertainty = 50, disagreement = 0, rare = 25, random = 25)[[k]], min = 0, max = 100))),
            shiny::numericInput(ns("size"), i18n("batches.size", lang = l), 2000, min = 10, step = 100),
            shiny::selectInput(ns("mode"), i18n("batches.mode", lang = l), stats::setNames(LABEL_MODES, vapply(LABEL_MODES, function(m) i18n(paste0("batches.mode_", sub("-", "_", m)), lang = l), "")), selected = "suggestions-first")) },
        gold = { b <- blist(); fa <- if (nrow(b)) b[purpose == "audit" & status %in% c("done", "adjudicated", "locked")] else b
          shiny::tagList(shiny::selectInput(ns("audit_id"), i18n("batches.gold_from", lang = l), if (nrow(fa)) fa$id else character()),
                         if (!nrow(fa)) shiny::p(class = "small muted", i18n("batches.gold_none", lang = l))) },
        `synthetic-review` = { vs <- layer_versions(c, root, "synthetic")
          shiny::tagList(shiny::selectInput(ns("version"), i18n("batches.layer_version", lang = l), vapply(vs, function(m) as.character(m$version), "")),
                         if (!length(vs)) shiny::p(class = "small muted", i18n("batches.synthetic_none", lang = l))) })
      co <- label_coders(c)
      common <- if (!is.null(pu)) shiny::tagList(
        shiny::checkboxGroupInput(ns("coders"), i18n("batches.coders", lang = l), stats::setNames(co, vapply(co, coder_display, "")), selected = co, inline = TRUE),
        shiny::div(class = "wb-two",
          shiny::selectInput(ns("overlap"), i18n("batches.overlap", lang = l), c("20%" = 0.2, "10%" = 0.1, "0%" = 0)),
          shiny::selectInput(ns("gold_share"), i18n("batches.gold_share", lang = l), c("0%" = 0, "5%" = 0.05))),
        if (pu %in% LABEL_BLIND_PURPOSES) shiny::p(class = "small", i18n("batches.blind_forced", lang = l)),
        shiny::div(class = "action", shiny::tags$button(id = ns("create"), class = "btn btn-default action-button primary", disabled = if (!is.null(job) && job_busy(job)) NA else NULL,
                                                        i18n("batches.create", lang = l)), shiny::actionButton(ns("cancel"), i18n("batches.cancel", lang = l))))
      shiny::div(class = "wb-form", shiny::h2(i18n("batches.what_for", lang = l)), shiny::div(class = "purps", cards), body, common)
    })

    output$advice <- shiny::renderUI({ l <- L(); shiny::req(input$source, input$size)
      thr <- if (is.null(input$threshold) || is.na(input$threshold)) NULL else as.numeric(input$threshold)
      a <- tryCatch({ fr <- audit_population(frame(input$source, "test"), thr); d <- input$design %||% "stratified"; pps <- !isFALSE(input$pps)
        if (identical(d, "threshold") && is.null(thr)) stop("threshold design needs a threshold")
        mk <- function(mn) size_advice(planned_pi(fr, as.integer(input$size), d, as.integer(mn), thr, pps = pps), fr$n, fr$pred1)
        list(with = mk(input$min_per_class %||% 5L), without = mk(0L), units = nrow(fr)) }, error = function(e) NULL)
      if (is.null(a)) return(NULL)
      shiny::tagList(if (!is.null(thr)) shiny::p(class = "small muted", i18n("batches.auto_part", .data_fmt(a$units), thr, lang = l)),
        shiny::p(class = "small", i18n("batches.advice2", sprintf("%.1f", 100 * a$with$half_width), sprintf("%.2f", a$with$design_effect), sprintf("%.1f", 100 * a$without$half_width),
                                       sprintf("%.2f", a$without$design_effect), if (is.na(a$with$worst_class_half_width)) "—" else sprintf("%.0f", 100 * a$with$worst_class_half_width), lang = l))) })

    shiny::observeEvent(input$new, { st$new <- TRUE; st$purpose <- NULL })
    shiny::observeEvent(input$cancel, { st$new <- FALSE; st$purpose <- NULL })
    shiny::observeEvent(input$purpose, st$purpose <- input$purpose$p)
    shiny::observeEvent(input$create, { c <- cfg(); pu <- st$purpose; if (is.null(c$.path) || is.null(pu)) return()
      spec <- list(purpose = pu, coders = input$coders, overlap = as.numeric(input$overlap %||% 0), gold_share = as.numeric(input$gold_share %||% 0), by = user())
      spec <- c(spec, switch(pu,
        audit = list(design = input$design, source = input$source, size = input$size, min_per_class = input$min_per_class, pps = !isFALSE(input$pps),
                     threshold = if (is.null(input$threshold) || is.na(input$threshold)) NULL else input$threshold),
        coding = list(source = input$source, threshold = input$threshold, size = if (is.null(input$size) || is.na(input$size)) NULL else input$size, mode = input$mode),
        train = list(source = input$source, source2 = if (nzchar(input$source2 %||% "")) input$source2 else NULL, size = input$size, mode = input$mode,
                     components = Filter(function(x) x$share > 0, lapply(c("uncertainty", "disagreement", "rare", "random"), function(k) list(kind = k, share = as.numeric(input[[paste0("share_", k)]] %||% 0))))),
        gold = list(audit_id = input$audit_id), `synthetic-review` = list(version = input$version)))
      if (is.null(job)) return(tryCatch({ batch_from_spec(c, root, spec); st$tick <- st$tick + 1L; st$new <- FALSE }, error = fail))
      tryCatch(job_run(job, root, action = i18n("batches.create_job", lang = L()), owner = "batches", fn = batch_job, args = list(root = root, cfg_path = c$.path, spec = spec)),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"))
      st$new <- FALSE })
  })
}
