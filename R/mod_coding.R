# R/mod_coding.R -- the Coding tab of screen 3 (task 12 part B; the coder's side): the coding card.
# Login field (pseudonymous coder id; default = the coder whose local display name is the Settings user), the coder's
# open batches and queue, the card: text with its weight, set and covariates; suggestions by mode (blind: the block is
# ABSENT from the page, not hidden; decide-first: shown only after the coder's own choice, both recorded; suggestions-
# first: shown, the label recorded "with prior knowledge"); search in the class descriptions (lexical / semantic, 0
# calls) and in the reference set; hierarchical drill-down along the skeleton; second label, cannot code, ambiguous,
# comment, later; keyboard shortcuts. A synthetic-review batch shows the given class with accept / reject / edit.
# Every label is written by label_write() with its full provenance. No side effects at source time.

coding_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_label_coding", shiny::uiOutput(shiny::NS(id)("page")))

coding_server <- function(id, root = getwd(), active_cfg = NULL, lang = function() "en", user = function() Sys.getenv("USER", "user")) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(coder = NULL, batch = NULL, unit = NULL, t0 = Sys.time(), label = NULL, via = "none", rank = -1L, second = NULL,
                                pick_second = FALSE, first = NULL, revealed = FALSE, tick = 0L)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    ix <- shiny::reactive({ c <- cfg(); if (is.null(c)) NULL else tryCatch(class_search_index(c, root), error = function(e) NULL) })
    rload <- shiny::reactive({ c <- cfg(); if (is.null(c) || !proj_labelled(c)) list(ix = NULL, status = "unlabelled") else tryCatch(reference_index_load(c, root), error = function(e) list(ix = NULL, status = "error")) })
    rix <- shiny::reactive(rload()$ix)                                         # the stored artefact; the card never builds it
    rval <- shiny::reactive({ c <- cfg(); st$tick; if (is.null(c)) NULL else tryCatch(reference_validated(c, root), error = function(e) NULL) })
    skel <- shiny::reactive({ c <- cfg(); if (is.null(c)) NULL else tryCatch(skeleton_build(c, root), error = function(e) NULL) })
    default_coder <- function(c) { co <- label_coders(c); nm <- tryCatch(user_setting_get("coder_names", list()), error = function(e) list())
      hit <- names(nm)[vapply(nm, function(x) identical(x, user()), TRUE)]; if (length(hit) && hit[1] %in% co) hit[1] else if (length(co)) co[1] else NULL }
    batch <- shiny::reactive({ c <- cfg(); st$tick; if (is.null(c) || is.null(st$batch)) NULL else tryCatch(batch_read(c, root, st$batch), error = function(e) NULL) })
    queue <- shiny::reactive({ b <- batch(); st$tick; if (is.null(b) || is.null(st$coder)) NULL else coder_queue(cfg(), root, b, st$coder) })
    texts <- shiny::reactive({ b <- batch(); if (is.null(b)) NULL else unit_texts(cfg(), root, b) })
    reset_card <- function() { st$label <- NULL; st$via <- "none"; st$rank <- -1L; st$second <- NULL; st$pick_second <- FALSE; st$first <- NULL; st$revealed <- FALSE; st$t0 <- Sys.time() }
    shiny::observe({ q <- queue(); u <- if (!is.null(q) && nrow(q$todo)) q$todo$unit_id[1] else NULL
      if (!identical(u, st$unit)) { st$unit <- u; reset_card() } }, priority = 20)      # before the card: one drawing per unit
    title_of <- function(code) { s <- skel(); t <- if (!is.null(s)) s$codes[[paste0("title_", proj_default_variant_key(cfg()))]][match(code, s$codes$code)] else NA
      if (is.na(t) && !is.null(ix())) t <- ix()$codes$title[match(code, ix()$codes$code)]; if (is.na(t)) "" else t }
    choose_js <- function(code, via, rank = -1L) sprintf("Shiny.setInputValue('%s', {c: %s, v: '%s', r: %d, n: Math.random()}, {priority: 'event'})", ns("choose"), jsonlite::toJSON(code, auto_unbox = TRUE), via, as.integer(rank))
    hit_row <- function(code, extra, via, rank = -1L, l) shiny::tags$tr(shiny::tags$td(shiny::tags$b(code)), shiny::tags$td(title_of(code)), shiny::tags$td(class = "small muted", extra),
                                                                        shiny::tags$td(shiny::tags$a(href = "#", onclick = paste0(choose_js(code, via, rank), "; return false;"), i18n("coding.choose", lang = l))))

    # the page is a frame (task 17 part C): login, card, suggestions, search results and the chosen label are outputs of their
    # own, so that a choice or a search does not take the cursor or a comment away
    keep <- wb_keeper(input)
    has_cfg <- wb_watch(function() !is.null(cfg()))
    output$page <- shiny::renderUI({
      l <- L()
      head <- shiny::tagList(shiny::h1(i18n("title.label", lang = l)), shiny::p(class = "lead", i18n("batches.lead", lang = l)), wb_subtabs_ui("label", "coding", l))
      if (!isTRUE(has_cfg())) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      shiny::tagList(head, shiny::uiOutput(ns("login")), shiny::uiOutput(ns("card")))
    })
    open_batches <- wb_watch(function() { c <- cfg(); if (is.null(c)) return(data.table()); st$tick; cur <- st$coder %||% default_coder(c)
      if (!is.null(cur)) tryCatch(coder_batches(c, root, cur), error = function(e) data.table()) else data.table() }, every = 5000, screen = ns("page"))
    output$login <- shiny::renderUI({ c <- cfg(); l <- L(); if (is.null(c)) return(NULL)
      co <- label_coders(c); cur <- st$coder %||% default_coder(c); bl <- open_batches() %||% data.table()
      shiny::div(class = "wb-two", shiny::selectInput(ns("coder"), i18n("coding.coder", lang = l), stats::setNames(co, vapply(co, coder_display, "")), selected = cur),
        shiny::selectInput(ns("batch"), i18n("coding.batch", lang = l), if (nrow(bl)) stats::setNames(bl$id, paste(vapply(bl$purpose, function(p) i18n(paste0("batches.purpose_", sub("-", "_", p)), lang = l), ""), bl$id)) else character(),
                             selected = shiny::isolate(st$batch)))
    })
    revealed <- function(m) !identical(m$mode, "blind") && (identical(m$mode, "suggestions-first") || isTRUE(st$revealed))
    output$card <- shiny::renderUI({ c <- cfg(); l <- L(); if (is.null(c)) return(NULL)
      b <- batch(); q <- queue()
      if (is.null(b) || is.null(q)) return(shiny::tagList(shiny::div(class = "wb-placeholder", i18n("coding.pick_batch", lang = l))))
      m <- b$manifest
      status <- shiny::p(class = "small", i18n("coding.status", i18n(paste0("batches.purpose_", sub("-", "_", m$purpose)), lang = l), q$done, q$total,
                                               i18n(paste0("batches.mode_", sub("-", "_", m$mode)), lang = l), lang = l),
                         if (identical(m$mode, "blind")) shiny::span(class = "muted", " — ", i18n("coding.blind_note", lang = l)),
                         if (identical(m$source$pools, "none")) shiny::span(class = "muted", " — ", i18n("batches.coding_no_population", lang = l)))
      if (!nrow(q$todo)) return(shiny::tagList(status, shiny::div(class = "wb-placeholder", i18n("coding.queue_done", lang = l))))
      u <- st$unit; tx <- texts(); tr <- tx[unit_id == u]; ks <- list(m$id, u); ur <- b$units[which(b$units$unit_id == u)]
      left <- shiny::div(class = "wb-card", shiny::div(class = "text", tr$text),
        shiny::p(class = "small muted", i18n("coding.covers", .data_fmt(ur$n %||% 1L), lang = l), " ", i18n("coding.set", m$source$role %||% (if (identical(m$purpose, "synthetic-review")) "synthetic" else "—"), lang = l)))
      if (identical(m$purpose, "synthetic-review")) {
        right <- shiny::div(shiny::p(i18n("coding.given_class", tr$class, title_of(tr$class), lang = l)),
          shiny::textAreaInput(ns("edit_text"), i18n("coding.edit_text", lang = l), value = keep("edit_text", tr$text, ks), rows = 2),
          shiny::div(class = "action", shiny::actionButton(ns("accept"), i18n("coding.accept", lang = l), class = "primary"),
                     shiny::actionButton(ns("reject"), i18n("coding.reject", lang = l)), shiny::actionButton(ns("edited"), i18n("coding.save_edit", lang = l))))
        return(shiny::tagList(status, shiny::div(class = "wb-two", left, right)))
      }
      s1 <- skel(); lv1 <- if (!is.null(s1)) s1$codes[level == 1L] else NULL
      search <- shiny::div(shiny::h3(i18n("coding.find", lang = l)), shiny::textInput(ns("q"), NULL, value = shiny::isolate(input$q) %||% "", placeholder = i18n("coding.search_placeholder", lang = l)),
        shiny::checkboxInput(ns("semantic"), i18n("coding.semantic", lang = l), value = isTRUE(shiny::isolate(input$semantic))),
        shiny::uiOutput(ns("hits")),
        if (!is.null(lv1)) shiny::selectInput(ns("drill1"), i18n("coding.drilldown", lang = l), c(stats::setNames("", "—"), stats::setNames(lv1$code, paste(lv1$code, lv1[[paste0("title_", proj_default_variant_key(c))]]))), selected = shiny::isolate(input$drill1) %||% ""),
        shiny::uiOutput(ns("drill")))
      chosen <- shiny::div(class = "wb-chosen",
        shiny::uiOutput(ns("chosen")),
        shiny::textInput(ns("comment"), i18n("coding.comment", lang = l), value = keep("comment", "", ks)),
        shiny::div(class = "action",
          shiny::actionButton(ns("save"), i18n("coding.save", lang = l), class = "primary"), shiny::actionButton(ns("second"), i18n("coding.add_second", lang = l)),
          shiny::actionButton(ns("cannot"), i18n("coding.cannot_code", lang = l)), shiny::actionButton(ns("ambiguous"), i18n("coding.ambiguous", lang = l)),
          shiny::actionButton(ns("later"), i18n("coding.later", lang = l))),
        shiny::p(class = "small muted", i18n("coding.shortcuts", lang = l)))
      keys <- shiny::tags$script(shiny::HTML(sprintf(paste0("document.onkeydown = function(e){ if (['INPUT','TEXTAREA','SELECT'].indexOf(e.target.tagName) >= 0) return;",
        " var m = {'Enter':'%s','a':'%s','c':'%s','l':'%s'}; if (m[e.key]) { document.getElementById(m[e.key]).click(); e.preventDefault(); }",
        " if (e.key === '/') { document.getElementById('%s').focus(); e.preventDefault(); } };"), ns("save"), ns("ambiguous"), ns("cannot"), ns("later"), ns("q"))))
      # blind: not even an empty place for suggestions on the page
      shiny::tagList(status, shiny::div(class = "wb-two", left, shiny::div(if (!identical(m$mode, "blind")) shiny::uiOutput(ns("sugg")), search, chosen)), keys)
    })
    output$sugg <- shiny::renderUI({ c <- cfg(); l <- L(); b <- batch(); u <- st$unit; if (is.null(b) || is.null(u) || identical(b$manifest$purpose, "synthetic-review")) return(NULL)
      # suggestions: absent in blind mode; decide-first only after the coder's own choice
      if (revealed(b$manifest)) { sg <- unit_suggestions(c, root, b, u)
        shiny::div(class = "wb-sugg", shiny::h3(i18n("coding.suggestions", lang = l)),
          shiny::tags$table(class = "wb-table", lapply(seq_len(nrow(sg)), function(k) hit_row(sg$code[k], sprintf("%.2f", sg$score[k]), "suggestion", sg$rank[k], l)))) } else NULL
    })
    output$hits <- shiny::renderUI({ c <- cfg(); l <- L(); if (is.null(c)) return(NULL)
      lex <- if (nzchar(input$q %||% "")) class_search_lexical(ix(), input$q) else data.table()
      sem <- if (nzchar(input$q %||% "") && isTRUE(input$semantic)) class_search_semantic(c, root, input$q) else NULL
      ref <- if (nzchar(input$q %||% "") && !is.null(rix())) reference_search(rix(), input$q, validated = rval()) else data.table()
      rnote <- if (!rload()$status %in% c("ok", "unlabelled")) shiny::p(class = "small muted", i18n(paste0("coding.refindex_", rload()$status), lang = l))
      shiny::tagList(
        if (nrow(lex)) shiny::tagList(shiny::h4(i18n("coding.lexical_head", lang = l)), shiny::tags$table(class = "wb-table", lapply(seq_len(nrow(lex)), function(k) hit_row(lex$code[k], i18n("coding.lexical", lang = l), "search_lexical", -1L, l)))),
        if (!is.null(sem)) shiny::tagList(shiny::h4(i18n("coding.semantic_head", lang = l)), shiny::p(class = "small muted", sem$note), if (nrow(sem$hits)) shiny::tags$table(class = "wb-table", lapply(seq_len(nrow(sem$hits)), function(k) hit_row(sem$hits$code[k], i18n("coding.semantic_hit", lang = l), "search_semantic", -1L, l)))),
        rnote,
        if (nrow(ref)) shiny::tagList(shiny::h3(i18n("coding.reference", lang = l)), shiny::tags$table(class = "wb-table", lapply(seq_len(nrow(ref)), function(k)
          shiny::tags$tr(shiny::tags$td(.data_short(ref$text[k], 60L)), shiny::tags$td(shiny::tags$b(ref$code[k])), shiny::tags$td(class = "small muted", i18n("data.th_records", lang = l), " ", ref$records[k],
                                                                                                    if (identical(ref$source[k], "label")) shiny::span(" · ", i18n("coding.ref_label", ref$purpose[k], lang = l))),
                         shiny::tags$td(shiny::tags$a(href = "#", onclick = paste0(choose_js(ref$code[k], "reference"), "; return false;"), i18n("coding.choose", lang = l))))))))
    })
    output$drill <- shiny::renderUI({ c <- cfg(); l <- L(); s1 <- skel()
        if (!is.null(s1) && nzchar(input$drill1 %||% "")) { ch <- s1$codes[parent == input$drill1 | (level == 2L & proj_target(c, code) == input$drill1 & is.na(parent))]
          shiny::tagList(shiny::tags$a(href = "#", onclick = paste0(choose_js(input$drill1, "drilldown"), "; return false;"), i18n("coding.choose_level", input$drill1, lang = l)),
            if (nrow(ch)) shiny::tags$table(class = "wb-table", lapply(seq_len(nrow(ch)), function(k) hit_row(ch$code[k], "", "drilldown", -1L, l)))) }
    })
    output$chosen <- shiny::renderUI({ l <- L(); m <- batch()$manifest; if (is.null(m)) return(NULL)
      shiny::tagList(
        shiny::p(shiny::tags$b(i18n("coding.label", lang = l)), " ", if (is.null(st$label)) "—" else paste(st$label, title_of(st$label)),
                 if (!is.null(st$second)) shiny::span(" + ", st$second, " ", title_of(st$second))),
        if (identical(m$mode, "decide-first") && !isTRUE(st$revealed)) shiny::p(class = "small muted", i18n("coding.decide_first_note", lang = l)))
    })

    shiny::observeEvent(input$coder, { st$coder <- input$coder; st$batch <- NULL })
    shiny::observeEvent(input$batch, { if (nzchar(input$batch %||% "")) st$batch <- input$batch })
    shiny::observeEvent(input$choose, { e <- input$choose
      if (isTRUE(st$pick_second)) { st$second <- e$c; st$pick_second <- FALSE } else { st$label <- e$c; st$via <- e$v; st$rank <- as.integer(e$r) } })
    shiny::observeEvent(input$second, st$pick_second <- TRUE)
    write <- function(status, label = NA_TEXT) { c <- cfg(); b <- batch(); m <- b$manifest
      shown <- if (!identical(m$mode, "blind") && (identical(m$mode, "suggestions-first") || isTRUE(st$revealed))) { sg <- unit_suggestions(c, root, b, st$unit); sprintf("%s:%d:%.4f", sg$code, sg$rank, sg$score) } else character()
      tryCatch({ label_write(c, root, b, st$unit, st$coder, status, label = label, label_secondary = st$second %||% NA_TEXT, comment = input$comment %||% "",
                             via = if (status == "coded") st$via else "none", suggestions_shown = shown, suggestion_source = if (length(shown)) m$source$run %||% NA_TEXT else NA_TEXT,
                             chosen_rank = if (identical(st$via, "suggestion")) st$rank else -1L, first_choice = st$first %||% NA_TEXT,
                             duration_s = as.numeric(difftime(Sys.time(), st$t0, units = "secs")), edited_text = if (status == "edited") input$edit_text else NA_TEXT)
        st$tick <- st$tick + 1L }, error = fail) }
    shiny::observeEvent(input$save, { m <- batch()$manifest
      if (is.null(st$label)) return(shiny::showNotification(i18n("coding.no_label", lang = L()), type = "warning"))
      if (identical(m$mode, "decide-first") && !isTRUE(st$revealed)) { st$first <- st$label; st$revealed <- TRUE; return() }   # own choice recorded, now the suggestions
      write("coded", st$label) })
    shiny::observeEvent(input$cannot, write("cannot_code"))
    shiny::observeEvent(input$ambiguous, write("ambiguous", st$label %||% NA_TEXT))
    shiny::observeEvent(input$later, { label_later(cfg(), root, st$batch, st$unit, st$coder); st$tick <- st$tick + 1L })
    shiny::observeEvent(input$accept, write("accepted"))
    shiny::observeEvent(input$reject, write("rejected"))
    shiny::observeEvent(input$edited, write("edited"))
  })
}
