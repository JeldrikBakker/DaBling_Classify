# R/mod_setup.R -- screen 1, sub-tab "Setup" (task 10 part D): fix what the health check found (each applied set of
# fixes writes a NEW split version with a diff; nothing is overwritten), the evaluation rules, and Next, which locks
# the setup (the chosen version and the test set's hash). Visual contract: the Setup screen of the mockup. Every
# string is an i18n key; the work is done by R/setup.R and runs as the one background job. No side effects at source.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

setup_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_data_setup", shiny::uiOutput(shiny::NS(id)("page")))

# the fixes the health result proposes (one row each); dedup is always "applied" (the engine's unit of work)
setup_fix_rows <- function(cfg, h) {
  if (is.null(h)) return(list())
  fl <- setNames(h$flags, vapply(h$flags, function(f) f$id, "")); rows <- list()
  if (!is.null(fl$overlap) && !is.null(fl$overlap$fix)) rows$groupwise <- list(fix = "groupwise", params = fl$overlap$params)
  rows$dedup <- list(fix = "dedup", applied = TRUE, params = fl$duplicates$params %||% list())
  if (!is.null(fl$rare) && !is.null(fl$rare$fix)) rows$eval_sample <- list(fix = "eval_sample", params = fl$rare$params)
  if (!is.null(cfg$data$time_col)) rows$temporal <- list(fix = "temporal", params = list())
  if (!is.null(fl$reference_overlap) && !is.null(fl$reference_overlap$fix)) rows$reference_exclude <- list(fix = "reference_exclude", params = fl$reference_overlap$params)
  if (!is.null(fl$inconsistent) && !is.null(fl$inconsistent$fix)) rows$inconsistent <- list(fix = "inconsistent", params = fl$inconsistent$params)
  rows
}

# the locked state next to the tab's own label, on both tabs of the screen (Next locks Setup and leaves it, F11)
.setup_mark <- function(c, l) list(setup = if (isTRUE(c$setup$locked)) shiny::span(class = "wb-pill wb-lock", i18n("setup.locked_mark", lang = l)))
setup_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en",
                         next_trigger = function() NULL, goto = function(screen) invisible()) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(sel = character(), last = NULL)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    commit <- function(c2) tryCatch({ validate_project(c2)
      p <- project_save(c2, root); active_cfg(load_config(path = p, root = root)); TRUE },
      error = function(e) { fail(e); FALSE })

    # the page is built from everything in the config except the rules set on it (a rule's own field already shows its
    # value, and a rebuild would take the cursor out of it); the fixes follow the health check in an output of their own
    base <- wb_watch(function() { c <- cfg(); if (is.null(c)) return(NULL)
      for (k in c("eval", "bootstrap", "calibrate", "reference_use", "policy", "llm", "enrich")) c[[k]] <- NULL
      c$setup$eval_sample <- NULL; c$labels$target_rule <- NULL; c$labels$target_rule_base <- NULL; c })
    health <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else tryCatch(health_read(c, root), error = function(e) NULL) }, job = job, every = 5000, screen = ns("page"))
    lockbox <- wb_watch(function() lockbox_uses(root), job = job, every = 5000, screen = ns("page"))
    keep <- wb_keeper(input)

    output$fixes <- shiny::renderUI({
      base(); c <- shiny::isolate(cfg()); l <- L(); h <- health(); if (is.null(c)) return(NULL)
      if (is.null(h)) return(shiny::p(class = "flag", i18n("setup.no_health", lang = l)))
      dis <- if (isTRUE(c$setup$locked)) NA else NULL; sel <- shiny::isolate(st$sel)
      rows <- setup_fix_rows(c, h); es <- c$setup$eval_sample %||% list(target = c$run$subsample_target, min_per_class = 200L)
      shiny::tags$table(class = "wb-table",
        shiny::tags$tr(shiny::tags$th(i18n("setup.th_finding", lang = l)), shiny::tags$th(i18n("setup.th_proposal", lang = l)),
                       shiny::tags$th(i18n("setup.th_meaning", lang = l)), shiny::tags$th()),
        lapply(rows, function(r) { pr <- lapply(r$params, .health_fmt)
          tx <- function(k) suppressWarnings(do.call(i18n, c(list(k), pr, list(lang = l))))
          extra <- switch(r$fix,
            eval_sample = shiny::div(class = "wb-fields",
              shiny::numericInput(ns("es_min"), i18n("setup.min_per_class", lang = l), es$min_per_class %||% 200L, min = 1),
              shiny::numericInput(ns("es_target"), i18n("setup.sample_size", lang = l), es$target, min = 100)),
            temporal = shiny::textInput(ns("cutoff"), i18n("setup.cutoff", lang = l), value = keep("cutoff", "", c$.path), placeholder = i18n("setup.cutoff_ph", lang = l), width = "160px"),
            NULL)
          shiny::tags$tr(shiny::tags$td(i18n(paste0("setup.finding_", r$fix), lang = l)), shiny::tags$td(tx(paste0("setup.proposal_", r$fix)), extra),
            shiny::tags$td(class = "muted", tx(paste0("setup.meaning_", r$fix))),
            shiny::tags$td(if (isTRUE(r$applied)) shiny::span(class = "wb-pill", i18n("setup.applied", lang = l))
              else shiny::tags$label(shiny::tags$input(type = "checkbox", disabled = dis, checked = if (r$fix %in% sel) NA else NULL,
                onchange = sprintf("Shiny.setInputValue('%s', {i: '%s', v: this.checked, n: Math.random()}, {priority: 'event'})", ns("fix"), r$fix)),
                " ", i18n("setup.apply", lang = l)))) }))
    })
    output$job_outcome <- wb_job_outcome(job, "setup", root, cfg, L)
    output$apply_btn <- shiny::renderUI(shiny::tags$button(id = ns("apply"), class = "btn btn-default action-button primary",
      disabled = if (isTRUE(cfg()$setup$locked) || !length(st$sel)) NA else NULL, i18n("setup.apply_fixes", lang = L())))
    output$diff_line <- shiny::renderUI({ last <- st$last; if (!is.null(last)) shiny::p(class = "wb-panel small", id = ns("diff"), i18n("setup.diff", last$version,
      last$sets$base$train, last$sets$new$train, last$sets$base$dev, last$sets$new$dev, last$sets$base$test, last$sets$new$test,
      last$classes_changed, last$eval_sample$base, last$eval_sample$new, lang = L())) })
    output$advice <- shiny::renderUI({ c <- cfg(); if (is.null(c)) return(NULL); n <- c$setup$eval_sample$target %||% c$run$subsample_target
      shiny::p(class = "small muted", i18n("setup.advice", format(n, big.mark = ","), sprintf("%.1f", setup_sample_advice(n)), c$setup$eval_sample$min_per_class %||% 200L, lang = L())) })
    output$lockbox_line <- shiny::renderUI({ base(); c <- shiny::isolate(cfg()); if (is.null(c)) return(NULL)
      m <- tryCatch(jsonlite::read_json(file.path(.setup_splits_base(c, root), "manifest.json")), error = function(e) NULL); if (is.null(m)) return(NULL)
      i18n("setup.lockbox", format(m$counts$test, big.mark = ","), paste0(substr(m$content_sha256$test %||% "", 1, 4), "…", substr(m$content_sha256$test %||% "", 62, 64)), lockbox(), lang = L()) })

    output$page <- shiny::renderUI({
      base(); c <- shiny::isolate(cfg()); l <- L()
      head <- shiny::tagList(shiny::h1(i18n("title.data", lang = l)), shiny::p(class = "lead", i18n("data.lead", lang = l)),
                             wb_subtabs_ui("data", "setup", l, .setup_mark(c, l)))
      if (is.null(c)) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      locked <- isTRUE(c$setup$locked)
      dis <- if (locked) NA else NULL
      lock_line <- if (locked) shiny::p(class = "wb-panel wb-locked", id = ns("locked"), i18n("setup.locked", c$setup$locked_at %||% "", c$setup$splits_version %||% "v1", lang = l), " ",
                                        shiny::actionLink(ns("unlock"), i18n("setup.unlock", lang = l)))
      vs <- tryCatch(setup_versions(c, root), error = function(e) NULL)
      ver_sel <- if (!is.null(vs) && nrow(vs)) shiny::selectInput(ns("version"), i18n("setup.version", lang = l),
          choices = setNames(vs$version, ifelse(nzchar(vs$fixes), paste0(vs$version, " (", vs$fixes, ")"), paste0(vs$version, " ", i18n("setup.canonical", lang = l)))),
          selected = c$setup$splits_version %||% "v1")
      # ---- evaluation rules ----
      sk <- tryCatch(skeleton_build(c, root), error = function(e) NULL)
      lv <- if (!is.null(sk) && identical(sk$source, "from_data") && nrow(sk$levels) == 2L) sk$levels$name else character()
      cur_lv <- if (identical(c$labels$target_rule$kind, "as_is") && length(lv) == 2L) lv[2] else lv[1] %||% ""
      ru <- c$reference_use %||% list(lookup = FALSE, example_pool = FALSE, extra_train = FALSE)
      left <- shiny::div(class = "wb-panel wb-form",
        if (length(lv)) shiny::selectInput(ns("target_level"), i18n("setup.target_level", lang = l), choices = lv, selected = cur_lv)
        else shiny::p(class = "small muted", i18n("setup.target_level_fixed", lang = l)),
        shiny::selectInput(ns("levels_used"), i18n("setup.levels_used", lang = l), selected = c$eval$levels_used %||% "target_only",
          choices = setNames(c("target_only", "target_and_below", "all"), c(i18n("setup.lu_target", lang = l), i18n("setup.lu_below", lang = l), i18n("setup.lu_all", lang = l)))),
        shiny::textInput(ns("exclude"), i18n("setup.exclude", lang = l), paste(unlist(c$eval$exclude_divisions), collapse = ", ")),
        shiny::uiOutput(ns("advice")),
        shiny::div(class = "wb-inline", shiny::numericInput(ns("boot_B"), i18n("setup.bootstrap", lang = l), c$bootstrap$B %||% 1000L, min = 100, width = "100px"),
          shiny::selectInput(ns("calib"), i18n("setup.calibration", lang = l), selected = c$calibrate$method %||% "isotonic",
            choices = setNames(c("isotonic", "platt"), c(i18n("setup.cal_isotonic", lang = l), i18n("setup.cal_platt", lang = l))))),
        shiny::p(class = "small muted", id = ns("lockbox"), shiny::uiOutput(ns("lockbox_line"), inline = TRUE)))
      right <- shiny::div(class = "wb-panel wb-form",
        shiny::tags$p(shiny::tags$b(i18n("setup.reference_use", lang = l))),
        shiny::checkboxInput(ns("ru_lookup"), i18n("setup.ru_lookup", lang = l), isTRUE(ru$lookup)),
        shiny::checkboxInput(ns("ru_pool"), i18n("setup.ru_pool", lang = l), isTRUE(ru$example_pool)),
        shiny::checkboxInput(ns("ru_extra"), i18n("setup.ru_extra", lang = l), isTRUE(ru$extra_train)),
        shiny::tags$p(shiny::tags$b(i18n("setup.policy", lang = l)), wb_help("setup.policy_help", l)),
        shiny::radioButtons(ns("policy"), NULL, selected = c$policy$information %||% "research",
          choices = setNames(c("research", "production"), c(i18n("setup.policy_research", lang = l), i18n("setup.policy_production", lang = l)))))
      shiny::tagList(head, lock_line,
        shiny::h2(i18n("setup.fix_title", lang = l)), shiny::uiOutput(ns("fixes")),
        shiny::div(class = "action", shiny::uiOutput(ns("apply_btn"), inline = TRUE),
          shiny::span(class = "note", i18n("setup.apply_note", lang = l))),
        shiny::uiOutput(ns("job_outcome")),
        shiny::uiOutput(ns("diff_line")), ver_sel,
        shiny::h2(i18n("setup.rules_title", lang = l)),
        shiny::tags$fieldset(disabled = dis, style = "border:0;padding:0;margin:0", shiny::div(class = "wb-two", left, right)))
    })

    # ---- fixes ----
    shiny::observeEvent(input$fix, { e <- input$fix; st$sel <- if (isTRUE(e$v)) union(st$sel, e$i) else setdiff(st$sel, e$i) })
    shiny::observeEvent(input$apply, { c <- cfg(); if (is.null(c$.path) || is.null(job) || !length(st$sel)) return()
      params <- list(min_per_class = input$es_min %||% 200L, eval_target = input$es_target %||% c$run$subsample_target,
                     cutoff = if (nzchar(trimws(input$cutoff %||% ""))) trimws(input$cutoff) else NULL)
      tryCatch(job_run(job, root, action = i18n("setup.job", lang = L()), owner = "setup", fn = setup_apply_job,
                       args = list(root = root, cfg_path = c$.path, fixes = st$sel, params = params, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    seen_job <- shiny::reactiveVal("")
    shiny::observe({ if (is.null(job)) return(); job$tick
      if (identical(job$owner, "setup") && identical(job$state, "finished") && job_is_for(job, shiny::isolate(cfg())) && !identical(seen_job(), job$job_dir %||% "")) {
        seen_job(job$job_dir %||% ""); v <- job$result; c <- cfg()
        d <- tryCatch(jsonlite::read_json(file.path(.setup_splits_base(c, root), "versions", v, "diff.json")), error = function(e) NULL)
        st$last <- d; st$sel <- character()
        c$setup$splits_version <- v; shiny::isolate(commit(c)) } })
    shiny::observeEvent(input$version, { c <- cfg(); if (identical(input$version, c$setup$splits_version %||% "v1") || isTRUE(c$setup$locked)) return()
      c$setup$splits_version <- input$version; commit(c) }, ignoreInit = TRUE)

    # ---- evaluation rules (saved as they change; sample settings act through a new version) ----
    rule <- function(r) { c <- cfg(); if (is.null(c) || isTRUE(c$setup$locked)) return(); commit(setup_set_rules(c, r)) }
    shiny::observeEvent(input$levels_used, { if (!identical(input$levels_used, cfg()$eval$levels_used %||% "target_only")) rule(list(levels_used = input$levels_used)) }, ignoreInit = TRUE)
    shiny::observeEvent(input$exclude, { x <- trimws(strsplit(input$exclude, ",")[[1]]); x <- x[nzchar(x)]
      if (!identical(x, as.character(unlist(cfg()$eval$exclude_divisions)))) rule(list(exclude = x)) }, ignoreInit = TRUE)
    shiny::observeEvent(input$boot_B, { if (!is.na(input$boot_B) && !identical(as.integer(input$boot_B), as.integer(cfg()$bootstrap$B))) rule(list(bootstrap_B = input$boot_B)) }, ignoreInit = TRUE)
    shiny::observeEvent(input$calib, { if (!identical(input$calib, cfg()$calibrate$method %||% "isotonic")) rule(list(calibration = input$calib)) }, ignoreInit = TRUE)
    shiny::observeEvent(list(input$ru_lookup, input$ru_pool, input$ru_extra), {
      r <- list(lookup = isTRUE(input$ru_lookup), example_pool = isTRUE(input$ru_pool), extra_train = isTRUE(input$ru_extra))
      if (!identical(r, (cfg()$reference_use %||% list(lookup = FALSE, example_pool = FALSE, extra_train = FALSE))[names(r)])) rule(list(reference_use = r)) }, ignoreInit = TRUE)
    shiny::observeEvent(input$policy, { if (!identical(input$policy, cfg()$policy$information %||% "research")) rule(list(policy = input$policy)) }, ignoreInit = TRUE)
    shiny::observeEvent(list(input$es_min, input$es_target), { c <- cfg(); es <- c$setup$eval_sample
      if (is.na(input$es_min %||% NA) || is.na(input$es_target %||% NA)) return()
      if (!identical(as.integer(input$es_min), as.integer(es$min_per_class %||% 200L)) || !identical(as.integer(input$es_target), as.integer(es$target %||% c$run$subsample_target)))
        rule(list(min_per_class = input$es_min, eval_target = input$es_target)) }, ignoreInit = TRUE)
    shiny::observeEvent(input$target_level, { c <- cfg(); sk <- tryCatch(skeleton_build(c, root), error = function(e) NULL)
      if (is.null(sk) || nrow(sk$levels) != 2L || isTRUE(c$setup$locked)) return()
      base <- c$labels$target_rule_base %||% c$labels$target_rule
      want <- if (identical(input$target_level, sk$levels$name[2])) list(kind = "as_is") else base
      if (identical(want, c$labels$target_rule)) return()
      c$labels$target_rule_base <- base; c$labels$target_rule <- want
      if (commit(c)) shiny::showNotification(i18n("setup.target_changed", lang = L()), type = "warning", duration = 10) }, ignoreInit = TRUE)

    # ---- lock / unlock ----
    shiny::observeEvent(input$unlock, { c <- cfg(); commit(setup_unlock(c)) })
    shiny::observeEvent(next_trigger(), { c <- cfg(); if (is.null(c)) return()
      if (isTRUE(c$setup$locked)) return(goto("enrich"))
      tryCatch({ c2 <- setup_lock(c, root); if (commit(c2)) { shiny::showNotification(i18n("setup.locked_now", c2$setup$splits_version, lang = L()), type = "message"); goto("enrich") } },
               error = function(e) fail(e)) }, ignoreInit = TRUE)
  })
}
