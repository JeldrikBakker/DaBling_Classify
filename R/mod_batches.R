# R/mod_batches.R -- the Batches tab of screen 3 (task 12 part A; the manager's side): the batch table, New batch with the
# four purpose cards (plain language, as in the mockup), the design per purpose with size advice, coders / overlap / gold
# items, Create as a job (batch_from_spec -> batch_create), and the iteration panel (part D: the latest round in the
# mockup's two lines, the round table = the learning curve, the stop-rule status, Close a round on a complete audit).
# Part C: the agreement column (Krippendorff's alpha on overlap units) and the quality panel per batch -- coder-coder
# agreement (kappa per pair, alpha), disagreements with versioned adjudication, the LLM rater (estimate first, then a
# budgeted run as a job), coders over time with the gold-item score, ambiguity per class, the anchoring effect -- and
# the reference index (built here as a job; the coding card only reads it).
# Coders are pseudonymous ids; their display names come from a local user setting. No side effects at source time.

batches_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_label_batches", shiny::uiOutput(shiny::NS(id)("page")))

batches_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", user = function() Sys.getenv("USER", "user")) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(new = FALSE, purpose = NULL, tick = 0L, frames = list(), qbatch = NULL, estimate = NULL, form = 0L, adj = 0L)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    # the labels folder and the stored reference index: read again when a job ends or one of their files changes (task 17 part C)
    files <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else wb_stamp(c(labels_dir(c, root), unlist(reference_index_paths(c, root)))) }, job = job, every = 5000, screen = ns("page"))
    keep <- wb_keeper(input)
    blist <- shiny::reactive({ c <- cfg(); st$tick; files(); if (is.null(c)) return(data.table()) ; tryCatch(batches_list(c, root), error = function(e) data.table()) })
    sources <- shiny::reactive({ c <- cfg(); st$tick; if (is.null(c)) return(data.table()); tryCatch(label_score_sources(c, root), error = function(e) data.table()) })
    frame <- function(dir, role) { k <- paste(dir, role); if (is.null(st$frames[[k]])) st$frames[[k]] <- audit_frame(cfg(), root, dir, role); st$frames[[k]] }

    output$page <- shiny::renderUI({
      c <- cfg(); l <- L()
      head <- shiny::tagList(shiny::h1(i18n("title.label", lang = l)), shiny::p(class = "lead", i18n("batches.lead", lang = l)), wb_subtabs_ui("label", "batches", l))
      if (is.null(c)) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      shiny::tagList(head, shiny::uiOutput(ns("batches")),
        shiny::div(class = "action", shiny::actionButton(ns("new"), i18n("batches.new", lang = l), class = "primary")), shiny::uiOutput(ns("job_outcome")),
        shiny::uiOutput(ns("form")),
        shiny::uiOutput(ns("quality")), shiny::uiOutput(ns("job_outcome_q")),
        shiny::h2(i18n("batches.iteration", lang = l)), shiny::uiOutput(ns("iteration")))
    })
    output$job_outcome <- wb_job_outcome(job, "batches", root, cfg, L)
    output$job_outcome_q <- wb_job_outcome(job, c("batches_llm", "batches_ref"), root, cfg, L)
    output$batches <- shiny::renderUI({ c <- cfg(); l <- L(); b <- blist(); if (is.null(c)) return(NULL)
      shiny::tags$table(class = "wb-table",
        shiny::tags$tr(lapply(c("th_batch", "th_purpose", "th_design", "th_size", "th_coders", "th_agreement", "th_progress"), function(k) shiny::tags$th(i18n(paste0("batches.", k), lang = l)))),
        if (!nrow(b)) shiny::tags$tr(shiny::tags$td(colspan = 7, class = "muted", i18n("batches.none", lang = l)))
        else lapply(seq_len(nrow(b)), function(k) { r <- b[k]
          shiny::tags$tr(shiny::tags$td(if (!is.na(r$round)) i18n("batches.round", r$round, lang = l), " ", shiny::span(class = "small muted", r$id)),
            shiny::tags$td(i18n(paste0("batches.purpose_", sub("-", "_", r$purpose)), lang = l)),
            shiny::tags$td(i18n(paste0("batches.design_", r$design), lang = l)),
            shiny::tags$td(class = "num", .data_fmt(r$units), shiny::span(class = "small muted", " · ", i18n("batches.records", .data_fmt(r$records), lang = l))),
            shiny::tags$td(paste0(r$coders, " · ", round(100 * r$overlap), "%")),
            shiny::tags$td({ a <- if (r$overlap > 0) tryCatch(batch_agreement(c, root, r$id), error = function(e) NULL) else NULL
              if (is.null(a) || !a$units) "—" else i18n("batches.q_alpha_cell", sprintf("%.2f", a$alpha), a$units, lang = l) }),
            shiny::tags$td(i18n(paste0("batches.status_", r$status %||% "open"), lang = l))) }))
    })

    # ---- part D: the iteration loop ----------------------------------------------------------------------------------
    output$iteration <- shiny::renderUI({
      c <- cfg(); l <- L(); st$tick; b <- blist(); if (is.null(c)) return(NULL)
      t <- tryCatch(rounds_table(c, root), error = function(e) data.table()); rs <- tryCatch(rounds_status(c, root), error = function(e) NULL)
      p1 <- function(x) ifelse(is.na(x), "—", sprintf("%.1f", 100 * x)); thr <- function(x) ifelse(is.na(x), "—", sprintf("%.2f", x))
      chk <- function(x) if (is.na(x)) "" else i18n(paste0("batches.it_check_", gsub(" ", "_", x)), lang = l)
      head <- if (nrow(t)) { r <- t[.N]; pr <- if (nrow(t) >= 2L) t[.N - 1L] else NULL
        gain <- if (!is.null(pr) && r$labels_spent > pr$labels_spent) 1000 * (r$accuracy - pr$accuracy) / (r$labels_spent - pr$labels_spent) else NA_real_
        shiny::div(class = "panel", shiny::p(shiny::tags$b(i18n("batches.round", r$round, lang = l)), " — ",
          i18n("batches.it_line1", thr(r$threshold_used), p1(r$accuracy), p1(r$lo), p1(r$hi), p1(r$coverage), lang = l),
          if (!is.na(r$previous_check)) paste0(" · ", i18n("batches.it_previous", r$round - 1L, chk(r$previous_check), lang = l)), shiny::tags$br(),
          i18n("batches.it_line2", .data_fmt(rs$labels_spent), if (is.na(rs$budget)) "—" else .data_fmt(rs$budget), lang = l),
          if (!is.na(gain)) paste0(" · ", i18n("batches.it_gain", sprintf("%+.1f", 100 * gain), lang = l)),
          " — ", shiny::tags$b(i18n(paste0("batches.it_state_", gsub("[: ]+", "_", rs$state)), lang = l)))) }
        else shiny::div(class = "panel", shiny::p(class = "muted", i18n("batches.it_none", lang = l), " ", if (!is.null(rs)) i18n("batches.it_line2", .data_fmt(rs$labels_spent), if (is.na(rs$budget)) "—" else .data_fmt(rs$budget), lang = l)))
      tbl <- if (nrow(t)) shiny::tags$table(class = "wb-table",
        shiny::tags$tr(lapply(c("it_th_round", "it_th_run", "it_th_threshold", "it_th_quality", "it_th_coverage", "it_th_chosen", "it_th_check", "it_th_labels"), function(k) shiny::tags$th(i18n(paste0("batches.", k), lang = l)))),
        lapply(seq_len(nrow(t)), function(k) shiny::tags$tr(shiny::tags$td(t$round[k]), shiny::tags$td(paste(t$method[k], shiny::span(class = "small muted", t$run[k]))),
          shiny::tags$td(thr(t$threshold_used[k])), shiny::tags$td(i18n("batches.it_cell_quality", p1(t$accuracy[k]), p1(t$lo[k]), p1(t$hi[k]), lang = l)), shiny::tags$td(i18n("batches.it_cell_pct", p1(t$coverage[k]), lang = l)),
          shiny::tags$td(thr(t$threshold_chosen[k])), shiny::tags$td(chk(t$previous_check[k])), shiny::tags$td(class = "num", .data_fmt(t$labels_spent[k])))))
      used <- if (nrow(t)) t$audit else character()
      au <- if (nrow(b)) b[purpose == "audit" & !id %in% used & status != "locked"] else b; src <- sources(); s <- if (nrow(src)) src[kind %in% c("test", "population")] else src
      form <- if (nrow(au) && nrow(s)) shiny::div(class = "wb-form", shiny::h3(i18n("batches.it_close", lang = l)),
        shiny::div(class = "wb-two", shiny::selectInput(ns("it_audit"), i18n("batches.it_audit", lang = l), au$id, selected = keep("it_audit", NULL)), shiny::selectInput(ns("it_run"), i18n("batches.it_run", lang = l), stats::setNames(s$dir, paste(s$method, s$id)), selected = keep("it_run", NULL))),
        shiny::p(class = "small muted", i18n("batches.it_rules", rounds_opts(c)$target_accuracy * 100, lang = l)),
        shiny::actionButton(ns("it_add"), i18n("batches.it_close", lang = l), class = "primary"))
      shiny::tagList(head, tbl, form)
    })
    shiny::observeEvent(input$it_add, tryCatch({ round_add(cfg(), root, input$it_run, input$it_audit, by = user()); st$tick <- st$tick + 1L }, error = fail))

    # ---- part C: quality per batch ----------------------------------------------------------------------------------
    output$quality <- shiny::renderUI({
      c <- cfg(); l <- L(); b <- blist(); st$tick; if (is.null(c)) return(NULL)
      tr <- function(cells, th = FALSE) shiny::tags$tr(lapply(cells, function(x) if (th) shiny::tags$th(x) else shiny::tags$td(x)))
      pct <- function(x) ifelse(is.na(x), "—", sprintf("%.0f%%", 100 * x)); num <- function(x) ifelse(is.na(x), "—", sprintf("%.2f", x))
      rl <- tryCatch(reference_index_status(c, root), error = function(e) list(status = "error"))
      refx <- shiny::div(class = "small", i18n(paste0("batches.q_refindex_", rl$status), if (identical(rl$status, "ok")) .data_fmt(rl$meta$units) else "", lang = l), " ",
        shiny::tags$button(id = ns("build_ref"), class = "btn btn-default action-button", i18n("batches.q_build_ref", lang = l)))
      lab <- if (nrow(b)) b[purpose != "synthetic-review"] else b
      if (!nrow(lab)) return(shiny::tagList(shiny::h2(i18n("batches.quality", lang = l)), refx))
      sel <- qsel(); ks <- list(sel, shiny::isolate(st$adj))        # an adjudication being filled in survives a redraw
      a <- tryCatch(batch_agreement(c, root, sel), error = function(e) NULL); d <- tryCatch(disagreements(c, root, sel), error = function(e) data.table())
      rr <- tryCatch(llm_rater_report(c, root, sel), error = function(e) NULL); cq <- tryCatch(coder_quality(c, root), error = function(e) data.table())
      am <- tryCatch(ambiguity_by_class(c, root), error = function(e) NULL); an <- tryCatch(anchoring_effect(c, root), error = function(e) NULL)
      agree <- if (is.null(a) || !a$units) shiny::p(class = "muted", i18n("batches.q_no_overlap", lang = l)) else shiny::tagList(
        shiny::p(i18n("batches.q_alpha", num(a$alpha), a$units, pct(a$all_agree), lang = l)),
        if (nrow(a$pairs)) shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_pair", lang = l), i18n("batches.q_units", lang = l), i18n("batches.q_agree", lang = l), "κ"), TRUE),
          lapply(seq_len(nrow(a$pairs)), function(k) tr(c(paste(coder_display(a$pairs$coder_a[k]), "–", coder_display(a$pairs$coder_b[k])), a$pairs$units[k], pct(a$pairs$agree[k]), num(a$pairs$kappa[k]))))))
      adj <- if (!nrow(d)) NULL else shiny::tagList(shiny::h3(i18n("batches.q_disagreements", nrow(d), sum(!is.na(d$adjudicated)), lang = l)),
        shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_unit", lang = l), i18n("batches.q_labels", lang = l), i18n("batches.q_adjudicated", lang = l)), TRUE),
          lapply(seq_len(nrow(d)), function(k) tr(c(d$unit_id[k], d$labels[k], if (is.na(d$adjudicated[k])) "—" else sprintf("%s (v%d)", d$adjudicated[k], d$version[k]))))),
        shiny::div(class = "wb-two", shiny::selectInput(ns("adj_unit"), i18n("batches.q_unit", lang = l), d$unit_id, selected = keep("adj_unit", NULL, ks)), shiny::textInput(ns("adj_label"), i18n("batches.q_adj_label", lang = l), value = keep("adj_label", "", ks)),
          shiny::radioButtons(ns("adj_method"), NULL, stats::setNames(ADJUDICATION_METHODS, c(i18n("batches.q_third_coder", lang = l), i18n("batches.q_decision", lang = l))), selected = keep("adj_method", ADJUDICATION_METHODS[1], ks), inline = TRUE),
          shiny::textInput(ns("adj_comment"), i18n("coding.comment", lang = l), value = keep("adj_comment", "", ks))),
        shiny::actionButton(ns("adjudicate"), i18n("batches.q_adjudicate", lang = l)))
      llm <- shiny::tagList(shiny::h3(i18n("batches.q_llm", lang = l)),
        if (!is.null(rr) && nrow(rr$coders)) shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_rater", lang = l), i18n("batches.q_coder", lang = l), i18n("batches.q_units", lang = l), i18n("batches.q_agree", lang = l), "κ"), TRUE),
          lapply(seq_len(nrow(rr$coders)), function(k) tr(c(rr$coders$rater[k], coder_display(rr$coders$coder[k]), rr$coders$units[k], pct(rr$coders$agree[k]), num(rr$coders$kappa[k]))))),
        if (!is.null(rr) && nrow(rr$final)) shiny::p(class = "small", paste(vapply(seq_len(nrow(rr$final)), function(k) i18n("batches.q_llm_final", rr$final$rater[k], rr$final$basis[k], pct(rr$final$agree[k]), rr$final$units[k], lang = l), ""), collapse = "; ")),
        if (!is.null(rr$runs) && nrow(rr$runs)) shiny::p(class = "small", paste(vapply(seq_len(nrow(rr$runs)), function(k) i18n("batches.q_rater_run", rr$runs$at[k], rr$runs$calls[k], rr$runs$cache_hits[k],
          .data_fmt(rr$runs$prompt_tokens[k] + rr$runs$completion_tokens[k]), rr$runs$fingerprints[k], lang = l), ""), collapse = " · ")),
        if (!is.null(rr$note)) shiny::p(class = "small muted", rr$note),
        if (!is.null(st$estimate)) { e <- st$estimate; shiny::p(class = "small", i18n("batches.q_estimate", e$units, e$cached, e$calls, .data_fmt(e$tokens), e$model, e$provider,
                                                                                     if (is.na(e$cost_usd)) "—" else sprintf("%.4f", e$cost_usd), e$over_budget, lang = l), " ", i18n("batches.q_max", e$calls, lang = l)) },
        shiny::div(class = "action", shiny::actionButton(ns("llm_estimate"), i18n("batches.q_llm_estimate", lang = l)),
          if (!is.null(st$estimate) && st$estimate$calls + st$estimate$cached > 0) shiny::tags$button(id = ns("llm_run"), class = "btn btn-default action-button",
                                                                       i18n("batches.q_llm_run", st$estimate$calls, lang = l))),
        shiny::p(class = "small muted", i18n("batches.q_llm_note", lang = l)))
      cqt <- if (nrow(cq)) shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_coder", lang = l), i18n("batches.th_batch", lang = l), i18n("batches.q_labels", lang = l), i18n("batches.q_agree", lang = l),
                                                                      i18n("batches.q_gold", lang = l), i18n("batches.q_sec", lang = l), i18n("coding.cannot_code", lang = l), i18n("coding.ambiguous", lang = l)), TRUE),
        lapply(seq_len(nrow(cq)), function(k) tr(c(coder_display(cq$coder[k]), cq$batch_id[k], cq$labels[k] %||% 0, pct(cq$overlap_agree[k]),
                                                    if (is.na(cq$gold_items[k])) "—" else sprintf("%s (%d)", pct(cq$gold_correct[k]), cq$gold_items[k]), num(cq$sec_per_label[k]), pct(cq$cannot_code[k]), pct(cq$ambiguous[k])))))
      amb <- if (!is.null(am)) shiny::div(class = "wb-two",
        shiny::div(shiny::h4(i18n("batches.q_amb_labels", lang = l)), if (nrow(am$labels)) shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_class", lang = l), i18n("batches.q_labels", lang = l), i18n("coding.ambiguous", lang = l), i18n("coding.cannot_code", lang = l)), TRUE),
          lapply(seq_len(min(10L, nrow(am$labels))), function(k) tr(c(am$labels$class[k], am$labels$labels[k], pct(am$labels$ambiguous[k]), pct(am$labels$cannot_code[k]))))) else shiny::p(class = "muted", "—")),
        shiny::div(shiny::h4(i18n("batches.q_amb_register", lang = l)), if (nrow(am$register)) shiny::tags$table(class = "wb-table", tr(c(i18n("batches.q_class", lang = l), i18n("batches.q_units", lang = l), i18n("batches.q_mixed", lang = l), i18n("batches.q_entropy", lang = l)), TRUE),
          lapply(seq_len(min(10L, nrow(am$register))), function(k) tr(c(am$register$class[k], .data_fmt(am$register$units[k]), pct(am$register$mixed_units[k]), num(am$register$entropy[k]))))) else shiny::p(class = "muted", "—")))
      anc <- if (!is.null(an)) shiny::tagList(if (nrow(an$table)) shiny::p(paste(vapply(seq_len(nrow(an$table)), function(k) i18n("batches.q_anchor_cell", an$table$visibility[k], pct(an$table$agree_with_gold[k]), an$table$labels[k], lang = l), ""), collapse = " · ")),
                                             if (nzchar(an$note)) shiny::p(class = "small muted", an$note))
      shiny::tagList(shiny::h2(i18n("batches.quality", lang = l)), refx,
        shiny::selectInput(ns("qbatch"), i18n("batches.th_batch", lang = l), stats::setNames(lab$id, paste(vapply(lab$purpose, function(p) i18n(paste0("batches.purpose_", sub("-", "_", p)), lang = l), ""), lab$id)), selected = sel),
        shiny::h3(i18n("batches.q_agreement", lang = l)), agree, adj, llm,
        shiny::h3(i18n("batches.q_coders", lang = l)), cqt, shiny::h3(i18n("batches.q_ambiguity", lang = l)), amb,
        shiny::h3(i18n("batches.q_anchoring", lang = l)), anc)
    })
    qsel <- shiny::reactive({ b <- blist(); ids <- if (nrow(b)) b[purpose != "synthetic-review"]$id else character()
      if (!length(ids)) NULL else if (!is.null(st$qbatch) && st$qbatch %in% ids) st$qbatch else ids[1] })
    shiny::observeEvent(input$qbatch, { if (!identical(input$qbatch, st$qbatch)) { st$qbatch <- input$qbatch; st$estimate <- NULL } })
    shiny::observeEvent(input$adjudicate, tryCatch({ adjudicate(cfg(), root, qsel(), input$adj_unit, trimws(input$adj_label), by = user(), method = input$adj_method, comment = input$adj_comment %||% "")
      st$adj <- st$adj + 1L; st$tick <- st$tick + 1L }, error = fail))
    shiny::observeEvent(input$llm_estimate, tryCatch({ c <- cfg(); bt <- batch_read(c, root, qsel()); pc <- llm_resolve(llm_effective_cfg(c))
      e <- llm_rater_estimate(c, llm_rater_plan(c, root, bt, pc, cache_dir = file.path(root, "cache", "llm")), as.integer(c$labels$llm_rater_max_calls %||% 50L), pc)
      st$estimate <- c(e, list(batch_id = bt$manifest$id, cfg_path = c$.path %||% "", choice = llm_choice(pc))) }, error = fail))
    # Run: exactly what the estimate on the screen shows -- its batch, provider, model and number of fresh calls (task 17 part D)
    shiny::observeEvent(input$llm_run, { c <- cfg(); e <- st$estimate; if (is.null(e) || !identical(e$cfg_path, c$.path %||% "")) return(); st$estimate <- NULL
      if (is.null(job)) return(tryCatch({ c2 <- llm_confirmed_cfg(c, e$choice); llm_rater_run(c2, root, batch_read(c, root, e$batch_id), e$calls, by = user(), cache_dir = file.path(root, "cache", "llm")); st$tick <- st$tick + 1L }, error = fail))
      tryCatch({ pc <- llm_resolve(llm_confirmed_cfg(c, e$choice)); llm_assert_allowed(c, pc)
        job_run(job, root, action = i18n("batches.q_llm", lang = L()), owner = "batches_llm", fn = llm_rater_job, env = llm_job_env(pc),
                args = list(root = root, cfg_path = c$.path, batch_id = e$batch_id, max_calls = e$calls, choice = e$choice, engine_root = .engine_root(root))) },
               wb_job_busy = function(x) { st$estimate <- e; shiny::showNotification(conditionMessage(x), type = "warning") }, error = fail) })
    shiny::observeEvent(input$build_ref, { c <- cfg(); if (is.null(job)) return(tryCatch({ reference_index_build(c, root); st$tick <- st$tick + 1L }, error = fail))
      tryCatch(job_run(job, root, action = i18n("batches.q_build_ref", lang = L()), owner = "batches_ref", fn = reference_index_job, args = list(root = root, cfg_path = c$.path, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })

    output$form <- shiny::renderUI({
      if (!isTRUE(st$new)) return(NULL)
      c <- cfg(); l <- L(); pu <- st$purpose; src <- sources(); k0 <- function(id, default, group = FALSE) keep(id, default, list(pu, shiny::isolate(st$form)), group)
      cards <- lapply(LABEL_PURPOSES, function(p) { k <- sub("-", "_", p)
        shiny::div(class = paste("purp", if (identical(pu, p)) "on"), onclick = sprintf("Shiny.setInputValue('%s', {p: '%s', n: Math.random()}, {priority: 'event'})", ns("purpose"), p),
                   shiny::tags$b(i18n(paste0("batches.card_", k), lang = l)), shiny::span(i18n(paste0("batches.card_", k, "_text"), lang = l))) })
      body <- if (is.null(pu)) NULL else switch(pu,
        audit = { s <- src[kind %in% c("test", "population")]
          shiny::tagList(shiny::radioButtons(ns("design"), i18n("batches.design", lang = l), stats::setNames(c("stratified", "threshold"), c(i18n("batches.design_stratified", lang = l), i18n("batches.design_threshold", lang = l))), selected = k0("design", "stratified"), inline = TRUE),
            shiny::selectInput(ns("source"), i18n("batches.source_test", lang = l), stats::setNames(s$dir, paste(s$method, s$id)), selected = k0("source", NULL)),
            shiny::checkboxInput(ns("pps"), i18n("batches.pps", lang = l), value = k0("pps", TRUE)),
            shiny::div(class = "wb-two", shiny::numericInput(ns("size"), i18n("batches.size", lang = l), k0("size", 1200), min = 10, step = 100),
              shiny::numericInput(ns("min_per_class"), i18n("batches.min_per_class", lang = l), k0("min_per_class", 5), min = 0),
              shiny::numericInput(ns("threshold"), i18n("batches.threshold_optional", lang = l), k0("threshold", NA), min = 0, max = 1, step = 0.05)),
            shiny::uiOutput(ns("advice"))) },
        coding = { s <- src[kind %in% c("test", "population")]
          shiny::tagList(if (proj_labelled(c) && is.null(proj_population_path(c))) shiny::p(class = "wb-notice small", i18n("batches.coding_no_population", lang = l)),shiny::selectInput(ns("source"), i18n("batches.source_test", lang = l), stats::setNames(s$dir, paste(s$method, s$id)), selected = k0("source", NULL)),
            shiny::div(class = "wb-two", shiny::numericInput(ns("threshold"), i18n("batches.threshold_required", lang = l), k0("threshold", 0.8), min = 0, max = 1, step = 0.05),
              shiny::numericInput(ns("size"), i18n("batches.size_routed", lang = l), k0("size", NA), min = 1, step = 100)),
            shiny::selectInput(ns("mode"), i18n("batches.mode", lang = l), stats::setNames(LABEL_MODES, vapply(LABEL_MODES, function(m) i18n(paste0("batches.mode_", sub("-", "_", m)), lang = l), "")), selected = k0("mode", "suggestions-first"))) },
        train = { s <- src[kind == "train"]
          shiny::tagList(shiny::selectInput(ns("source"), i18n("batches.source_train", lang = l), stats::setNames(s$dir, paste(s$method, s$id)), selected = k0("source", NULL)),
            shiny::selectInput(ns("source2"), i18n("batches.source2", lang = l), c(stats::setNames("", i18n("batches.none_option", lang = l)), stats::setNames(s$dir, paste(s$method, s$id))), selected = k0("source2", NULL)),
            shiny::div(class = "wb-two", lapply(c("uncertainty", "disagreement", "llm_disagreement", "rare", "random"), function(k)
              shiny::numericInput(ns(paste0("share_", k)), i18n(paste0("batches.comp_", k), lang = l), k0(paste0("share_", k), c(uncertainty = 50, disagreement = 0, llm_disagreement = 0, rare = 25, random = 25)[[k]]), min = 0, max = 100))),
            shiny::numericInput(ns("size"), i18n("batches.size", lang = l), k0("size", 2000), min = 10, step = 100),
            shiny::selectInput(ns("mode"), i18n("batches.mode", lang = l), stats::setNames(LABEL_MODES, vapply(LABEL_MODES, function(m) i18n(paste0("batches.mode_", sub("-", "_", m)), lang = l), "")), selected = k0("mode", "suggestions-first"))) },
        gold = { b <- blist(); fa <- if (nrow(b)) b[purpose == "audit" & status %in% c("done", "adjudicated", "locked")] else b
          shiny::tagList(shiny::selectInput(ns("audit_id"), i18n("batches.gold_from", lang = l), if (nrow(fa)) fa$id else character(), selected = k0("audit_id", NULL)),
                         if (!nrow(fa)) shiny::p(class = "small muted", i18n("batches.gold_none", lang = l))) },
        `synthetic-review` = { vs <- layer_versions(c, root, "synthetic")
          shiny::tagList(shiny::selectInput(ns("version"), i18n("batches.layer_version", lang = l), vapply(vs, function(m) as.character(m$version), ""), selected = k0("version", NULL)),
                         if (!length(vs)) shiny::p(class = "small muted", i18n("batches.synthetic_none", lang = l))) })
      co <- label_coders(c)
      common <- if (!is.null(pu)) shiny::tagList(
        shiny::checkboxGroupInput(ns("coders"), i18n("batches.coders", lang = l), stats::setNames(co, vapply(co, coder_display, "")), selected = k0("coders", co, group = TRUE), inline = TRUE),
        shiny::div(class = "wb-two",
          shiny::selectInput(ns("overlap"), i18n("batches.overlap", lang = l), c("20%" = 0.2, "10%" = 0.1, "0%" = 0), selected = k0("overlap", NULL)),
          shiny::selectInput(ns("gold_share"), i18n("batches.gold_share", lang = l), c("0%" = 0, "5%" = 0.05), selected = k0("gold_share", NULL))),
        if (pu %in% LABEL_BLIND_PURPOSES) shiny::p(class = "small", i18n("batches.blind_forced", lang = l)),
        shiny::div(class = "action", shiny::tags$button(id = ns("create"), class = "btn btn-default action-button primary",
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

    shiny::observeEvent(input$new, { st$new <- TRUE; st$form <- st$form + 1L; st$purpose <- NULL })
    shiny::observeEvent(input$cancel, { st$new <- FALSE; st$purpose <- NULL })
    shiny::observeEvent(input$purpose, st$purpose <- input$purpose$p)
    shiny::observeEvent(input$create, { c <- cfg(); pu <- st$purpose; if (is.null(c$.path) || is.null(pu)) return()
      spec <- list(purpose = pu, coders = input$coders, overlap = as.numeric(input$overlap %||% 0), gold_share = as.numeric(input$gold_share %||% 0), by = user())
      spec <- c(spec, switch(pu,
        audit = list(design = input$design, source = input$source, size = input$size, min_per_class = input$min_per_class, pps = !isFALSE(input$pps),
                     threshold = if (is.null(input$threshold) || is.na(input$threshold)) NULL else input$threshold),
        coding = list(source = input$source, threshold = input$threshold, size = if (is.null(input$size) || is.na(input$size)) NULL else input$size, mode = input$mode),
        train = list(source = input$source, source2 = if (nzchar(input$source2 %||% "")) input$source2 else NULL, size = input$size, mode = input$mode,
                     components = Filter(function(x) x$share > 0, lapply(c("uncertainty", "disagreement", "llm_disagreement", "rare", "random"), function(k) list(kind = k, share = as.numeric(input[[paste0("share_", k)]] %||% 0))))),
        gold = list(audit_id = input$audit_id), `synthetic-review` = list(version = input$version)))
      if (is.null(job)) return(tryCatch({ batch_from_spec(c, root, spec); st$tick <- st$tick + 1L; st$new <- FALSE }, error = fail))
      tryCatch(job_run(job, root, action = i18n("batches.create_job", lang = L()), owner = "batches", fn = batch_job, args = list(root = root, cfg_path = c$.path, spec = spec, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning"))
      st$new <- FALSE })
  })
}
