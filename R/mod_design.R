# R/mod_design.R -- screen 4, Design & run (task 13 part D4; docs/design/workbench_mockup.html is the visual contract).
# Left: the preset picker with "Save as preset", the design text field (parsed live, debounced), the builder (click to
# insert at the cursor; the same semantics as design_builder_insert(); user-added methods appear as blocks), and the
# automatic search (a time budget -> design_search as the one background job). Right: "What will run" -- every row as
# chips (orange edge: fitted on train; teal edge: uses the LLM), with its errors explained, its warnings, what it resolves
# to and its last MEASURED time ("not measured" otherwise) -- the cost box (measured times only, from earlier dev runs;
# during a run it becomes the status box: elapsed, current row, %, ETA; at the end "Done, rows are in Results"), the run
# button (the design is SAVED first, then design_run runs on dev as the one background job) and the lockbox counter.
# Nothing is computed here: the parser, the declarations, the cost and the runs are engine functions (R/design*.R).
# The grammar tokens on the builder buttons are the design language itself (not translated). No side effects at source time.

# the builder of the mockup, in its order; label = what the button shows, token = what is inserted
DESIGN_BUILDER_UI <- data.frame(stringsAsFactors = FALSE,
  token = c("stemming", "split compounds", "tf-idf", "BM25", "embeddings", "layers[titles+notes]", "register", "logreg", "fastText", "kNN", "RAG",
            "rerank(llm)", "->", "+", "(< 0.8)", "(top 10)"),
  label = c("stemming", "split compounds", "tf-idf", "BM25", "embeddings", "layers[\u2026]", "register", "logreg", "fastText", "kNN", "RAG",
            "reranker", "\u2192", "+", "(< 0.8)", "(top 10)"))
# the rest of the grammar's builder tokens (R/design.R DESIGN_BUILDER), after the mockup's
.design_more_tokens <- function() setdiff(DESIGN_BUILDER, DESIGN_BUILDER_UI$token)
.DESIGN_ARROW <- "\u2192"; .DESIGN_PLUS <- "+"
.design_builder_js <- function(id, token) sprintf("wbDesignAdd('%s', %s)", id, jsonlite::toJSON(token, auto_unbox = TRUE))
.design_fmt_secs <- function(s) if (is.na(s)) NA_character_ else if (s < 90) sprintf("%.0f s", s) else if (s < 5400) sprintf("%.0f min", s / 60) else sprintf("%.1f h", s / 3600)
.design_fmt_clock <- function(s) if (is.na(s)) "\u2014" else sprintf("%d:%02d", as.integer(s %/% 60), as.integer(round(s %% 60)))

# the presets in the picker: the built-in ones, the saved ones (experiments/<project>/presets/), "My design (unsaved)"
design_preset_choices <- function(cfg, root, lang = NULL) {
  b <- c(ladder = "design.preset_ladder", deliverable = "design.preset_deliverable", baselines = "design.preset_baselines")
  ch <- stats::setNames(names(b), vapply(b, i18n, "", lang = lang))
  saved <- if (!is.null(cfg)) unique(sub("_v[0-9]+\\.yml$", "", list.files(file.path(design_dir(cfg, root), "presets"), pattern = "_v[0-9]+\\.yml$"))) else character()
  saved <- setdiff(saved, names(b))
  c(ch, stats::setNames(saved, vapply(saved, function(s) i18n("design.preset_saved", s, lang = lang), "")), stats::setNames("mine", i18n("design.preset_mine", lang = lang)))
}

design_ui <- function(id) {
  ns <- shiny::NS(id)
  btn <- function(tok, lab) shiny::tags$button(type = "button", onclick = .design_builder_js(ns("dsl"), tok), lab)
  shiny::tags$section(class = "wb-screen", id = "screen_design",
    shiny::tags$h1(i18n("title.design")), shiny::tags$p(class = "lead", i18n("design.lead")),
    shiny::tags$div(class = "wb-two",
      shiny::tags$div(
        shiny::tags$h2(i18n("design.h_design"), wb_help("design.help_design")),
        shiny::tags$div(class = "action wb-inline", style = "margin:0 0 8px",
          shiny::selectInput(ns("preset"), i18n("design.preset"), choices = c(ladder = "ladder"), selected = "ladder", selectize = FALSE),
          shiny::actionButton(ns("save_preset"), i18n("design.save_preset"), class = "ghost")),
        shiny::textAreaInput(ns("dsl"), NULL, value = design_preset("ladder"), width = "100%", rows = 10, resize = "vertical"),
        shiny::tags$p(class = "small muted", style = "margin:6px 0 2px", i18n("design.builder_hint")),
        shiny::tags$div(class = "wb-builder", lapply(seq_len(nrow(DESIGN_BUILDER_UI)), function(k) btn(DESIGN_BUILDER_UI$token[k], DESIGN_BUILDER_UI$label[k]))),
        shiny::tags$div(class = "wb-builder more", lapply(.design_more_tokens(), function(t) btn(t, t)), shiny::uiOutput(ns("plugin_builder"), inline = TRUE)),
        shiny::tags$h2(i18n("design.h_search")),
        shiny::tags$div(class = "wb-panel",
          shiny::tags$div(class = "wb-slider", shiny::tags$span(i18n("design.time_budget")),
            shiny::sliderInput(ns("budget"), NULL, min = 10, max = 240, value = 60, step = 5, post = i18n("design.min_unit"), ticks = FALSE, width = "220px"),
            shiny::actionButton(ns("search"), i18n("design.search"))),
          shiny::tags$p(class = "small muted", i18n("design.search_note")))),
      shiny::tags$div(
        shiny::tags$h2(i18n("design.h_will_run")),
        shiny::uiOutput(ns("parsed")),
        shiny::tags$div(class = "wb-panel", style = "margin-top:14px", id = ns("statusbox"), shiny::uiOutput(ns("cost"))),
        shiny::tags$div(class = "wb-form wb-inline wb-design-meta",
          shiny::selectInput(ns("objective"), i18n("design.objective"), choices = DESIGN_OBJECTIVES, selected = "top1", selectize = FALSE),
          shiny::numericInput(ns("sample"), i18n("design.sample"), value = 10000, min = 100, step = 1000),
          shiny::numericInput(ns("llm_calls"), i18n("design.llm_calls"), value = 0, min = 0, step = 100),
          shiny::numericInput(ns("llm_tokens"), i18n("design.llm_tokens"), value = 0, min = 0, step = 10000)),
        shiny::tags$div(class = "wb-form wb-design-name", shiny::textInput(ns("name"), i18n("design.name"), value = "my_design"), shiny::tags$p(class = "small muted", i18n("design.name_hint"))),
        shiny::tags$div(class = "action", shiny::actionButton(ns("run"), i18n("design.run"), class = "primary"),
          shiny::tags$span(class = "note", shiny::uiOutput(ns("lockbox"), inline = TRUE))),
        shiny::uiOutput(ns("job_outcome")))))
}

design_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", goto = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(tick = 0L, saved = NULL, run_dir = NULL, run_owner = NULL)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    policy <- shiny::reactive(cfg()$policy$information %||% "research")
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 12)
    busy <- function() !is.null(job) && isTRUE(job_busy(job))
    text <- shiny::debounce(shiny::reactive(input$dsl %||% ""), 350)

    # ---- presets ---------------------------------------------------------------------------------------------------------
    shiny::observe({ c <- cfg(); st$tick; sel <- shiny::isolate(input$preset) %||% "ladder"; ch <- design_preset_choices(c, root, L())
      shiny::updateSelectInput(session, "preset", choices = ch, selected = if (sel %in% ch) sel else "mine") })
    shiny::observeEvent(input$preset, { p <- input$preset; if (identical(p, "mine")) return()
      v <- tryCatch(design_preset(p, root, cfg()), error = function(e) { fail(e); NULL }); if (!is.null(v) && !identical(v, input$dsl)) shiny::updateTextAreaInput(session, "dsl", value = v) }, ignoreInit = TRUE)
    # an edit that leaves the preset's text makes the design "My design (unsaved)"
    shiny::observeEvent(text(), { p <- shiny::isolate(input$preset) %||% "ladder"; if (identical(p, "mine")) return()
      v <- tryCatch(design_preset(p, root, cfg()), error = function(e) NULL)
      if (!identical(trimws(v %||% ""), trimws(text()))) shiny::updateSelectInput(session, "preset", selected = "mine") }, ignoreInit = TRUE)

    # ---- the design object: built by the engine from the text (the same object as a script's --design file) ---------------
    make <- function() { c <- cfg(); if (is.null(c)) stop(i18n("data.no_project", lang = L()), call. = FALSE)
      design_new(c, root, input$name %||% "my_design", input$dsl %||% "", objective = input$objective %||% "top1", policy = policy(),
                 constraints = list(llm_calls = as.numeric(input$llm_calls %||% 0), llm_tokens = as.numeric(input$llm_tokens %||% 0))) }
    shiny::observeEvent(input$save_preset, tryCatch({ c <- cfg(); d <- make(); f <- design_save(d, c, root, preset = TRUE)
      st$tick <- st$tick + 1L; shiny::updateSelectInput(session, "preset", choices = design_preset_choices(c, root, L()), selected = d$name)
      shiny::showNotification(i18n("design.saved_preset", d$name, proj_rel(root, f), lang = L()), type = "message") }, error = fail))

    # ---- live parsing -----------------------------------------------------------------------------------------------------
    parsed <- shiny::reactive(design_parse(text(), policy()))
    # measured times, the running design's rows and the job itself: read again when they may have changed; their readers wake
    # only when they did (task 17 part C)
    scr <- ns("parsed")
    index <- wb_watch(function() { c <- cfg(); st$tick; if (is.null(c)) return(NULL); tryCatch(design_time_index(c, root), error = function(e) NULL) }, job = job, screen = scr)
    n_asked <- shiny::reactive({ n <- suppressWarnings(as.numeric(input$sample)); if (length(n) != 1L || is.na(n) || n <= 0) 10000 else n })
    # times and counts are stated for the records a run really uses: never more than the project has (task 17 part E, F15)
    n_have <- wb_watch(function() { c <- cfg(); st$tick; if (is.null(c)) NULL else design_dev_available(c, root) }, job = job, screen = scr)
    n_dev <- shiny::reactive(min(n_asked(), n_have() %||% Inf, na.rm = TRUE))
    harness <- wb_watch(function() { c <- cfg(); st$tick; p <- parsed(); if (is.null(c) || !p$n) return(NULL)
      res <- vapply(p$rows, function(r) design_resolve_row(r, c), ""); tryCatch(design_harness_times(c, root, res), error = function(e) NULL) }, job = job, screen = scr)
    cost <- shiny::reactive({ p <- parsed(); ix <- index(); if (!p$n || is.null(ix)) return(NULL); design_cost(p$rows, n_dev(), ix, cfg()) })
    output$plugin_builder <- shiny::renderUI({ st$tick
      ids <- names(Filter(function(b) !is.null(b$method) && !is.na(b$method) && startsWith(b$method, "plugin_"), DESIGN_BLOCKS))
      lapply(ids, function(t) shiny::tags$button(type = "button", class = "plugin", onclick = .design_builder_js(ns("dsl"), t), t)) })

    run_rows <- wb_watch(function() { if (!is.null(job)) { job$tick; if (busy()) shiny::invalidateLater(1000, session) }; d <- st$run_dir; if (is.null(d)) return(NULL)
      f <- file.path(d, "status.json"); if (!file.exists(f)) return(NULL); tryCatch(jsonlite::read_json(f, simplifyVector = TRUE)$rows, error = function(e) NULL) }, screen = scr)

    # what the running design says about its row: its number, since when, and the measured seconds of an earlier run (or none)
    running <- wb_watch(function() { if (is.null(job)) return(NULL); job$tick; if (!identical(job$owner, "design") || !busy()) return(NULL)
      shiny::invalidateLater(1000, session); .status_read(job$status_file)$item }, job = job, screen = scr)
    output$job_outcome <- wb_job_outcome(job, c("design", "design_search"), root, cfg, L,
      link = function(rec, l) shiny::tags$a(href = "#", onclick = paste0(.wb_go_js("results"), "; return false;"), i18n("job.see_results", lang = l)))

    output$parsed <- shiny::renderUI({
      p <- parsed(); l <- L(); c <- cfg(); k <- cost(); rr <- run_rows(); ru <- running()
      if (!p$n) return(shiny::tags$p(class = "muted", i18n("design.empty", lang = l)))
      ab <- design_ablation(p, policy())
      rows <- lapply(seq_len(p$n), function(i) { r <- p$rows[[i]]
        dc <- if (isTRUE(r$ok)) design_declare(r, c, NULL, input$objective %||% "top1") else NULL
        chips <- if (length(r$stages)) unlist(lapply(seq_along(r$stages), function(s) { br <- r$stages[[s]]$branches
          x <- unlist(lapply(seq_along(br), function(j) { b <- br[[j]]; b0 <- b; b0$cond <- NULL
            stp <- if (!is.null(dc)) dc$steps[stage == s][j] else NULL
            learn <- isTRUE(stp$learns); llm <- isTRUE(stp$llm_max > 0); avail <- is.null(stp) || isTRUE(stp$available)
            cls <- paste(c("chip", if (llm) "llm" else if (learn) "learn", if (!avail) "planned"), collapse = " ")
            tip <- if (!is.null(stp)) i18n("design.chip_tip", stp$fit_on, if (is.na(stp$tunes_on_dev)) "-" else stp$tunes_on_dev, stp$llm_calls_per_record, stp$built_in, lang = l) else NULL
            cond <- if (!is.null(stp) && nzchar(stp$condition)) stp$condition else NULL
            c(list(shiny::tags$span(class = cls, title = tip, design_row_text(list(stages = list(list(branches = list(b0))))), if (!is.null(cond)) shiny::tags$span(class = "cond", cond))),
              if (j < length(br)) list(shiny::tags$span(class = "plus", .DESIGN_PLUS))) }), recursive = FALSE)
          c(x, if (s < length(r$stages)) list(shiny::tags$span(class = "arrow", .DESIGN_ARROW))) }), recursive = FALSE) else list(shiny::tags$span(class = "chip bad", r$text))
        ki <- if (!is.null(k)) k[row == i] else NULL
        info <- if (!isTRUE(r$ok)) NULL else c(
          if (!is.na(dc$resolves_to)) i18n("design.resolves", dc$resolves_to, lang = l) else if (isTRUE(dc$runnable)) i18n("design.composed", lang = l) else i18n("design.not_runnable", lang = l),
          if (!is.null(ki) && !is.na(ki$seconds)) paste0(i18n("design.measured_row", .design_fmt_secs(ki$seconds), .data_fmt(n_dev()), lang = l),
            if (!is.na(ki$n_measured) && ki$n_measured != n_dev()) paste0(" ", i18n("design.measured_scaled", .data_fmt(ki$n_measured), lang = l)) else "")
          else { hz <- harness(); hz <- if (!is.null(hz) && !is.na(dc$resolves_to)) hz[method == dc$resolves_to] else NULL
            if (!is.null(hz) && nrow(hz)) i18n("design.measured_harness", .design_fmt_secs(hz$seconds), hz$mode, lang = l) else i18n("design.not_measured", lang = l) },
          if (isTRUE(dc$llm_calls_per_record_max > 0)) i18n("design.llm_row", dc$llm_calls_per_record_max, lang = l))
        state <- if (!is.null(rr) && i <= nrow(rr) && identical(rr$text[i], r$text)) rr$state[i] else NA_character_
        est <- if (identical(state, "running") && identical(as.integer(ru$n), i) && is.numeric(ru$estimate_s) && ru$estimate_s > 0) ru$estimate_s else NULL
        shiny::tags$div(class = paste("prow", if (!is.na(state)) paste0("st-", state)), style = if (identical(state, "done") || identical(state, "failed")) "--p:100%" else NULL,
          if (!is.null(est)) shiny::tags$span(class = "fill", style = sprintf("animation-duration:%.1fs;animation-delay:-%.1fs", est, max(0, as.numeric(Sys.time()) - ru$t0))),
          shiny::tags$div(class = "chips", shiny::tags$span(class = "rown", i), chips),
          if (length(info)) shiny::tags$div(class = "small muted", paste(info, collapse = " \u00b7 ")),
          if (!is.null(ki) && !is.na(ki$steps_seconds)) shiny::tags$div(class = "small muted steps-sum", i18n("design.steps_sum", .design_fmt_secs(ki$steps_seconds), .data_fmt(n_dev()), lang = l)),
          if (!isTRUE(r$ok) || length(dc$errors)) shiny::tags$div(class = "small flag", paste(c(r$errors, dc$errors), collapse = "; ")),
          if (length(r$warnings)) shiny::tags$div(class = "small muted", paste(r$warnings, collapse = "; ")),
          if (!is.na(state)) shiny::tags$div(class = "small muted state", if (is.null(est)) i18n(paste0("design.row_", state), lang = l) else i18n("design.row_running_est", .design_fmt_secs(est), lang = l))) })
      shiny::tagList(rows,
        if (length(ab)) shiny::tags$div(class = "small flag", lapply(ab, function(a) shiny::tags$p(i18n("design.ablation", a$rows[1], a$rows[2], a$differ, lang = l),
          if (length(a$intermediate)) paste0(" ", i18n("design.ablation_add", paste(a$intermediate, collapse = " | "), lang = l))))),
        shiny::tags$p(class = "small muted", i18n("design.legend", p$n, lang = l)))
    })

    # ---- the cost box / the status box ----------------------------------------------------------------------------------
    # the job in this box: only a job started here, with its clock; NULL (and so nothing to redraw) for any other job
    js_mine <- wb_watch(function() { if (is.null(job) || is.null(st$run_owner)) return(NULL); job$tick; if (!identical(job$owner, st$run_owner)) return(NULL)
      js <- job_status(job); if (isTRUE(js$busy)) shiny::invalidateLater(1000, session) else js$elapsed_s <- js$eta_s <- NA_real_; js[c("state", "busy", "stage", "progress", "elapsed_s", "eta_s", "log", "item")] }, screen = scr)
    output$cost <- shiny::renderUI({
      l <- L(); js <- js_mine(); mine <- !is.null(js)
      if (mine && isTRUE(js$busy))
        return(shiny::tags$span(class = "big", .design_fmt_clock(js$elapsed_s),
          shiny::tags$small(paste(c(js$stage, if (!is.na(js$progress)) sprintf("%.0f%%", 100 * js$progress), if (!is.na(js$eta_s)) i18n("design.eta", .design_fmt_clock(js$eta_s), lang = l) else if (!is.null(js$item)) i18n("design.no_eta", lang = l)), collapse = " \u00b7 "))))
      if (mine && js$state %in% c("finished", "failed", "cancelled")) {
        if (identical(js$state, "finished")) { s <- tryCatch(jsonlite::read_json(file.path(st$run_dir %||% "", "summary.json")), error = function(e) NULL)
          msg <- if (identical(st$run_owner, "design_search")) i18n("design.search_done", lang = l)
                 else i18n("design.done", length(s$table %||% list()), { x <- .design_fmt_secs(as.numeric(s$seconds %||% NA)); if (is.na(x)) "\u2014" else x }, lang = l)
          return(shiny::tags$span(class = "big", i18n("design.done_big", lang = l), shiny::tags$small(msg))) }
        return(shiny::tags$span(class = "big flag", i18n(paste0("design.state_", js$state), lang = l), shiny::tags$small(utils::tail(js$log, 1) %||% ""))) }
      k <- cost(); p <- parsed(); if (is.null(k) || !nrow(k)) return(shiny::tags$span(class = "big", "\u2014", shiny::tags$small(i18n("design.cost_note", lang = l))))
      m <- k[!is.na(seconds)]; calls <- sum(k$llm_calls, na.rm = TRUE); bound <- any(k$llm_bound)
      shiny::tags$span(class = "big", if (nrow(m)) .design_fmt_secs(sum(m$seconds)) else "\u2014",
        shiny::tags$small(i18n("design.cost_line", p$n, paste0(if (bound) "\u2264" else "\u2248", .data_fmt(round(calls))), .data_fmt(n_dev()), lang = l),
          shiny::tags$br(), i18n("design.cost_measured", nrow(m), p$n, lang = l), " ", i18n("design.cost_note", lang = l)))
    })
    lockbox <- wb_watch(function() { st$tick; lockbox_uses(root) }, job = job, every = 5000, screen = scr)
    output$lockbox <- shiny::renderUI(i18n("design.lockbox", lockbox(), lang = L()))

    # ---- run: save first, then the one background job --------------------------------------------------------------------
    eng <- function() get0("ENGINE_ROOT", envir = globalenv(), ifnotfound = root)
    cfg_args <- function(c) if (!is.null(c$.path)) list(cfg_path = c$.path) else list(cfg = c)
    shiny::observeEvent(input$run, tryCatch({ c <- cfg(); d <- make()
      if (!isTRUE(d$ok)) stop(paste(c(i18n("design.not_saved", lang = L()), d$errors), collapse = "\n"), call. = FALSE)
      f <- design_save(d, c, root); st$saved <- f; st$tick <- st$tick + 1L
      if (is.null(job)) return(invisible())
      b <- design_load(f); st$run_dir <- NULL
      job_run(job, root, action = i18n("design.job_run", d$name, lang = L()), owner = "design", fn = design_run_job,
              args = c(list(root = root, design_path = f, sample_n = n_asked(), engine_root = eng()), cfg_args(c)))
      st$run_owner <- "design"
      st$run_dir_base <- design_run_dir(c, root, b) }, wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"), error = fail))
    # the run folder of the running design (design_run writes status.json there; job_note_run records it)
    shiny::observe({ if (is.null(job)) return(); job$tick; if (!identical(st$run_owner, "design")) return()
      d <- job_status(job)$run_dir; if (length(d) && !identical(d[1], shiny::isolate(st$run_dir))) st$run_dir <- d[1]
      else if (!length(d) && !is.null(st$run_dir_base) && is.null(shiny::isolate(st$run_dir))) { x <- list.dirs(st$run_dir_base, recursive = FALSE); if (length(x)) st$run_dir <- max(x) } })
    shiny::observeEvent(input$search, tryCatch({ c <- cfg(); if (is.null(c)) stop(i18n("data.no_project", lang = L()), call. = FALSE)
      if (is.null(job)) return(invisible())
      job_run(job, root, action = i18n("design.job_search", input$name, lang = L()), owner = "design_search", fn = design_search_job,
              args = c(list(root = root, name = input$name %||% "my_design", objective = input$objective %||% "top1", policy = policy(), time_budget_min = as.numeric(input$budget %||% 60),
                            llm_calls = as.numeric(input$llm_calls %||% 0), llm_tokens = as.numeric(input$llm_tokens %||% 0), engine_root = eng()), cfg_args(c)))
      st$run_owner <- "design_search"; st$run_dir <- NULL }, wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"), error = fail))
    invisible(list(saved = shiny::reactive(st$saved)))
  })
}
