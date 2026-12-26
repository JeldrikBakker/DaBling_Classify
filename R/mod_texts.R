# R/mod_texts.R -- the Texts tab of screen 2 (task 11 part D): cleaning (registered steps, preview on ten train texts,
# Apply cleaning as a job: the compound splitter is fitted on the train core) and text enrichment (target, prompt with
# the classification-agnostic check, cost projection before the click, the text layers T_kw / T_norm / T_all from the
# stored enrichment with their inspection). No LLM call is made from this tab in task 11 ("Enrich texts" stays off).
# No side effects at source time.

texts_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_enrich_texts", shiny::uiOutput(shiny::NS(id)("page")))

texts_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", user = function() Sys.getenv("USER", "user")) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(steps = c("lowercase", "stem"), open = NULL, tick = 0L, preview = NULL)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    # ten train texts for the preview (train split only; never dev or test)
    sample_texts <- shiny::reactive({ c <- cfg(); if (is.null(c)) return(character())
      tryCatch({ tc <- layer_train_core(c, root); set.seed(1L); tc$docs$text[sample.int(nrow(tc$docs), min(10L, nrow(tc$docs)))] }, error = function(e) character()) })
    # stored layers and the cleaning record: read again when a job ends or their files change (task 17 part C)
    stored <- wb_watch(function() { c <- cfg(); st$tick; if (is.null(c)) return(list())
      ids <- names(TEXT_LAYER_VARIANTS); stats::setNames(lapply(ids, function(id) { v <- layer_versions(c, root, id); if (length(v)) v[[length(v)]] else NULL }), ids) }, job = job, every = 5000, screen = ns("page"))
    prep <- wb_watch(function() { c <- cfg(); if (is.null(c)) return(NULL)
      mf <- file.path(prep_dir(c, root), "manifest.json"); if (file.exists(mf)) tryCatch(jsonlite::read_json(mf), error = function(e) NULL) }, job = job, every = 5000, screen = ns("page"))

    prompts <- function() sub("\\.md$", "", list.files(file.path(get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root), "prompts"), pattern = "^doc_enrich_v.*\\.md$"))

    output$page <- shiny::renderUI({
      c <- cfg(); l <- L(); steps <- shiny::isolate(st$steps)      # a frame: results, checks and stored layers are outputs of their own
      head <- shiny::tagList(shiny::h1(i18n("title.enrich", lang = l)), shiny::p(class = "lead", i18n("enrich.lead", lang = l)), wb_subtabs_ui("enrich", "texts", l))
      if (is.null(c)) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      # cleaning
      avail <- vapply(names(PREP_STEPS), function(s) isTRUE(PREP_STEPS[[s]]$available(c)), TRUE)
      steps_ui <- lapply(names(PREP_STEPS), function(s) shiny::tags$label(class = "wb-check",
        shiny::tags$input(type = "checkbox", checked = if (s %in% steps) NA else NULL, disabled = if (!avail[[s]]) NA else NULL,
          onchange = sprintf("Shiny.setInputValue('%s', {s: '%s', v: this.checked, n: Math.random()}, {priority: 'event'})", ns("step"), s)),
        " ", i18n(paste0("texts.step_", s), lang = l), if (!avail[[s]]) shiny::span(class = "small muted", " ", i18n("texts.unavailable", lang = l))))
      clean <- shiny::tagList(shiny::h2(i18n("texts.cleaning", lang = l), wb_help("texts.cleaning_help", l)), shiny::div(class = "wb-checks", steps_ui),
        shiny::p(class = "small muted", i18n("texts.train_only", lang = l), " ",
                 shiny::uiOutput(ns("compound"), inline = TRUE)),
        shiny::div(class = "action", shiny::actionButton(ns("preview"), i18n("texts.preview", lang = l)),
          shiny::tags$button(id = ns("apply_clean"), class = "btn btn-default action-button primary",
                             i18n("texts.apply_cleaning", lang = l))), shiny::uiOutput(ns("job_outcome")), shiny::uiOutput(ns("preview_table")))
      # enrichment
      pvs <- prompts()
      pv_sel <- shiny::isolate(input$prompt) %||% utils::tail(pvs, 1L)
      enrich <- shiny::tagList(shiny::h2(i18n("texts.enrich", lang = l), wb_help("texts.enrich_help", l)),
        shiny::div(class = "wb-two",
          shiny::div(shiny::radioButtons(ns("target"), i18n("texts.target", lang = l), stats::setNames(c("eval", "full"), c(i18n("texts.target_eval", lang = l), i18n("texts.target_full", lang = l))),
                                         selected = shiny::isolate(input$target) %||% "eval"),
                     shiny::selectInput(ns("prompt"), i18n("texts.prompt", lang = l), pvs, selected = pv_sel)),
          shiny::div(shiny::uiOutput(ns("agnostic")),
                     shiny::uiOutput(ns("projection")))),
        shiny::div(class = "action", shiny::tags$button(class = "btn btn-default", disabled = NA, i18n("texts.enrich_button", lang = l)),
                   shiny::span(class = "note", i18n("texts.no_calls_note", lang = l))),
        shiny::uiOutput(ns("layers")),
        shiny::div(class = "action", shiny::tags$button(id = ns("apply_text"), class = "btn btn-default action-button",
                                                        i18n("texts.apply_text_layers", lang = l))), shiny::uiOutput(ns("job_outcome_text")))
      shiny::tagList(head, clean, enrich, shiny::uiOutput(ns("inspection")))
    })
    output$job_outcome <- wb_job_outcome(job, "texts", root, cfg, L)
    output$job_outcome_text <- wb_job_outcome(job, "text_layers", root, cfg, L)
    output$compound <- shiny::renderUI({ m <- prep(); if (!is.null(m$compound)) i18n("texts.compound_stored", .data_fmt(m$compound$words), .data_fmt(m$compound$docs), lang = L()) })
    output$preview_table <- shiny::renderUI({ pv <- st$preview; l <- L()
      if (!is.null(pv)) shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("enrich.before", lang = l)), shiny::tags$th(i18n("enrich.after", lang = l))),
        lapply(seq_len(nrow(pv)), function(k) shiny::tags$tr(shiny::tags$td(class = "muted", .data_short(pv$before[k], 70L)), shiny::tags$td(.data_short(pv$after[k], 90L))))) })
    output$agnostic <- shiny::renderUI({ c <- cfg(); l <- L(); if (is.null(c)) return(NULL)
      p <- input$prompt %||% utils::tail(prompts(), 1L); chk <- tryCatch(prompt_check_agnostic(c, prompt_read(root, p)), error = function(e) list(ok = FALSE, reasons = conditionMessage(e)))
      shiny::p(if (isTRUE(chk$ok)) i18n("texts.agnostic_ok", lang = l) else shiny::span(class = "flag", i18n("texts.agnostic_refused", paste(chk$reasons, collapse = "; "), lang = l))) })
    output$layers <- shiny::renderUI({ l <- L(); if (is.null(cfg())) return(NULL)
      sl <- stored()
      lay_rows <- lapply(names(TEXT_LAYER_VARIANTS), function(id) { m <- sl[[id]]
        shiny::tags$tr(shiny::tags$td(shiny::tags$a(href = "#", onclick = paste0(sprintf("Shiny.setInputValue('%s', {i: '%s', n: Math.random()}, {priority: 'event'})", ns("open"), id), "; return false;"),
                                                    i18n(paste0("texts.layer_", id), lang = l))),
                       shiny::tags$td(if (is.null(m)) i18n("enrich.not_applied", lang = l) else paste0("v", m$version, " · ", .data_fmt(m$n_docs))),
                       shiny::tags$td(if (!is.null(m) && isTRUE(m$inspection$seen)) "✔" else i18n("enrich.not_seen", lang = l))) })
      shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("enrich.th_layer", lang = l)), shiny::tags$th(i18n("texts.th_version", lang = l)), shiny::tags$th(i18n("enrich.th_inspected", lang = l))), lay_rows) })
    output$inspection <- shiny::renderUI({ l <- L(); o <- st$open; m <- if (!is.null(o)) stored()[[o]] else NULL
      if (!is.null(m)) { ck <- m$inspection$checks; ex <- as.data.table(m$inspection$examples)
        shiny::tagList(shiny::h2(i18n("enrich.inspection", i18n(paste0("texts.layer_", o), lang = l), paste0("v", m$version), lang = l)),
          shiny::tags$ul(class = "wb-flags", shiny::tags$li(i18n("texts.chk", ck$docs, ck$empty, ck$fallback_raw, ck$ancillary_in_text, ck$codes_in_text, lang = l))),
          shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("enrich.th_set", lang = l)), shiny::tags$th(i18n("enrich.before", lang = l)), shiny::tags$th(i18n("enrich.after", lang = l))),
            lapply(seq_len(nrow(ex)), function(k) shiny::tags$tr(shiny::tags$td(ex$set[k]), shiny::tags$td(class = "muted", .data_short(ex$before[k], 70L)), shiny::tags$td(.data_short(ex$after[k], 90L))))),
          if (!isTRUE(m$inspection$seen)) shiny::actionButton(ns("mark_seen"), i18n("enrich.mark_seen", lang = l), class = "primary")) }
    })
    output$projection <- shiny::renderUI({ c <- cfg(); l <- L(); if (is.null(c) || is.null(input$prompt)) return(NULL)
      tx <- tryCatch({ if (identical(input$target, "full")) { rec <- proj_read_records(c, proj_path(root, c$paths$test), label = FALSE)
          units_record_text(c, units_build(c, rec, label_col = NULL), proj_default_text_variant(c), rec)$text }
        else { e <- pq_read(proj_path(root, c$paths$text_enrich %||% "data/processed/doc_enrich_v0.3_subsample.parquet"), col_select = "doc_text"); e$doc_text } }, error = function(e) character())
      pj <- tryCatch(text_enrich_projection(c, root, tx, input$prompt), error = function(e) NULL); if (is.null(pj)) return(NULL)
      shiny::p(class = "small", i18n("texts.projection", .data_fmt(pj$unique), .data_fmt(pj$cached), .data_fmt(pj$fresh), round(pj$hours, 1), .data_fmt(pj$tokens), pj$model, pj$measured_on, lang = l),
               if (identical(input$target, "full")) shiny::span(class = "flag", " ", i18n("texts.full_confirm", lang = l))) })

    shiny::observeEvent(input$step, { e <- input$step; st$steps <- if (isTRUE(e$v)) union(st$steps, e$s) else setdiff(st$steps, e$s) })
    shiny::observeEvent(input$preview, { c <- cfg(); tryCatch({
      m <- if ("compound_split" %in% st$steps) prep_load_compound(c, root) %||% stop(i18n("texts.apply_first", lang = L()), call. = FALSE) else NULL
      st$preview <- prep_preview(c, st$steps, sample_texts(), m) }, error = fail) })
    shiny::observeEvent(input$apply_clean, { c <- cfg(); if (is.null(c$.path) || is.null(job)) return()
      tryCatch(job_run(job, root, action = i18n("texts.apply_job", lang = L()), owner = "texts", fn = prep_job, args = list(root = root, cfg_path = c$.path, steps = st$steps, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    shiny::observeEvent(input$apply_text, { c <- cfg(); if (is.null(c$.path) || is.null(job)) return()
      tryCatch(job_run(job, root, action = i18n("texts.apply_text_job", lang = L()), owner = "text_layers", fn = text_layers_job, args = list(root = root, cfg_path = c$.path, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    shiny::observeEvent(input$open, st$open <- input$open$i)
    shiny::observeEvent(input$mark_seen, { c <- cfg(); o <- st$open; m <- stored()[[o]]; if (is.null(m)) return()
      tryCatch({ layer_mark_seen(c, root, o, m$version, by = user(), basis = "inspected on the Texts tab"); st$tick <- st$tick + 1L }, error = fail) })
  })
}
