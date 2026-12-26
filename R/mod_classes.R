# R/mod_classes.R -- screen 2, tab "Classes" (task 11 part A): the class table (records, unique texts, description
# length and layers per class, what would help), the layer table (source, version, cost, overlap, inspected, on/off),
# Apply layers as a job, and the inspection panel per layer (twenty before/after examples, automated checks, cost).
# A layer can only be marked "seen" after its inspection panel has been opened; only seen layers can be used.
# Visual contract: the Enrich/Classes screen of the mockup. Every string is an i18n key. No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

classes_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_enrich_classes", shiny::uiOutput(shiny::NS(id)("page")))

# per class (evaluation level): records and unique texts in train, description length (tokens) and layers, a hint
classes_overview <- function(cfg, root, layers) {
  key <- proj_default_variant_key(cfg); act <- cfg$enrich$active_layers %||% character()
  spec <- list(rep = "max_over_codes", key = "default", layers = c("titles", intersect(act, names(layers))))
  L2 <- lapply(layers, function(l) { l$seen <- TRUE; l })      # the preview shows the composition, whatever its lock state
  tab <- tryCatch(layer_compose(cfg, spec, L2), error = function(e) NULL); if (is.null(tab)) return(NULL)
  col <- paste0("text_", key)
  desc <- tab[, .(description = paste(unique(get(col)[!is.na(get(col))]), collapse = "; ")), by = .(class = div)]
  desc[, tokens := lengths(strsplit(trimws(description), "\\s+"))]
  desc[, n_layers := 1L + length(setdiff(spec$layers, "titles"))]
  rec <- units_class_counts(cfg, root) %||% data.table(class = character(), records = numeric(), unique = integer())   # precomputed (task 15 part B)
  out <- merge(desc, rec, by = "class", all.x = TRUE)
  out[, needs := fifelse(!is.na(records) & records < 50, "synthetic", fifelse(tokens < 30, "enrichment", fifelse(!is.na(records) & records >= 5000, "cleaning", "")))]
  out[order(-records, class, method = "radix", na.last = TRUE)][]
}

# the layer rows the screen shows: every built layer with its stored version (if any), cost, overlap and seen state
classes_layer_rows <- function(cfg, root, layers) {
  rbindlist(lapply(names(layers), function(id) { x <- layers[[id]]; vs <- layer_versions(cfg, root, id)
    m <- .layer_match(cfg, vs, x$content_sha256)
    data.table(id = id, kind = x$kind, version = m$version %||% NA_integer_, stored = !is.null(m),
               seen = isTRUE(m$inspection$seen), seen_by = m$inspection$seen_by %||% NA_character_, seen_at = m$inspection$seen_at %||% NA_character_,
               shared = m$inspection$checks$shared_terms %||% NA_integer_, calls = x$cost$calls %||% 0L, tokens = x$cost$tokens %||% 0L, fingerprints = as.integer((if (is.list(x$cost$fingerprints)) x$cost$fingerprints$distinct else x$cost$fingerprints) %||% NA)[1],
               seconds = x$cost$seconds %||% 0, legacy = x$kind %in% LAYER_LEGACY, negative = x$kind %in% LAYER_NEGATIVE,
               source = x$source$type %||% "", file = basename(x$source$file %||% x$source$from %||% "")) }))
}

classes_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", user = function() Sys.getenv("USER", "user")) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(open = NULL, viewed = character(), show_all = FALSE, tick = 0L, class = NULL, examples = list(), edits = 0L, est = NULL)
    cfg <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 10)
    # the tab reads stored layers only (part D); the progress message stays for the first read of a large project
    ready <- shiny::reactiveVal(FALSE)
    # what is stored is read again when a job ends or a file in the layers folder changes; not every tick (task 17 part C)
    stored <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else wb_stamp(c(layers_dir(c, root), file.path(units_project_dir(c, root), c("labels_train.parquet", "class_counts_train.json")))) }, job = job, every = 5000, screen = ns("page"))
    built <- shiny::reactive({ c <- cfg(); st$tick; stored()
      if (!ready()) return(NULL)
      if (is.null(c) || proj_classification_source(c) == "none") return(NULL)
      # read only (reviewer, part D): the stored versions with their stored inspection; Apply layers builds and stores
      tryCatch(layers_load_project(c, root), error = function(e) e) })
    # registered layers whose content is not on this machine: a fresh clone holds the manifests only (task 17 part D)
    unbuilt <- shiny::reactive({ c <- cfg(); st$tick; stored(); if (is.null(c)) NULL else tryCatch(layers_unbuilt(c, root), error = function(e) NULL) })
    # the page is a frame: what it looks like follows the project and whether there are stored layers; its tables, the class
    # panel and the inspection are outputs of their own
    frame <- wb_watch(function() { c <- cfg(); b <- built()
      list(path = c$.path, state = if (is.null(c)) "no_project" else if (proj_classification_source(c) == "none") "no_classification" else if (!ready()) "building"
             else if (inherits(b, "error")) "error" else if (!length(b)) { if (any(unbuilt()$by_apply)) "unbuilt" else "no_stored" } else "ok",
           message = if (inherits(b, "error")) conditionMessage(b), unbuilt = if (ready() && !is.null(c)) unbuilt()) }, screen = ns("page"))
    layers <- shiny::reactive({ b <- built(); if (inherits(b, "error") || !length(b)) NULL else b })
    keep <- wb_keeper(input)

    output$page <- shiny::renderUI({
      f <- frame(); l <- L(); if (is.null(f)) return(NULL)
      if (identical(f$state, "building")) {
        session$onFlushed(function() ready(TRUE), once = TRUE)
        return(shiny::tagList(shiny::h1(i18n("title.enrich", lang = l)), wb_subtabs_ui("enrich", "classes", l),
                              shiny::div(class = "wb-placeholder", i18n("enrich.building", lang = l)))) }
      head <- shiny::tagList(shiny::h1(i18n("title.enrich", lang = l)), shiny::p(class = "lead", i18n("enrich.lead", lang = l)), wb_subtabs_ui("enrich", "classes", l))
      if (identical(f$state, "no_project")) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      if (identical(f$state, "no_classification")) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("enrich.no_classification", lang = l))))
      if (identical(f$state, "error")) return(shiny::tagList(head, shiny::p(class = "flag", f$message)))
      if (f$state %in% c("no_stored", "unbuilt")) return(shiny::tagList(head,
        shiny::div(class = "wb-placeholder", id = ns(f$state), if (identical(f$state, "unbuilt")) i18n("enrich.unbuilt", sum(f$unbuilt$by_apply), lang = l) else i18n("enrich.no_stored", lang = l)),
        shiny::div(class = "action", shiny::tags$button(id = ns("apply"), class = "btn btn-default action-button primary", i18n("enrich.apply_layers", lang = l))), shiny::uiOutput(ns("job_outcome")), llm_frame(l)))
      ub <- f$unbuilt; note <- function(key, x) if (length(x)) shiny::p(class = "small muted", i18n(key, paste(x, collapse = ", "), lang = l))
      shiny::tagList(head, shiny::h2(i18n("enrich.classes", lang = l), wb_help("enrich.classes_help", l)), shiny::uiOutput(ns("classes")), shiny::uiOutput(ns("class_panel")),
        shiny::h2(i18n("enrich.layers", lang = l), wb_help("enrich.layers_help", l)), shiny::uiOutput(ns("layers")),
        shiny::div(class = "action", shiny::tags$button(id = ns("apply"), class = "btn btn-default action-button primary",
          i18n("enrich.apply_layers", lang = l)), shiny::span(class = "note", i18n("enrich.apply_note", lang = l))), shiny::uiOutput(ns("job_outcome")),
        note("enrich.unbuilt_some", ub$id[ub$by_apply]), note("enrich.unbuilt_other", ub$id[!ub$by_apply]),
        shiny::uiOutput(ns("inspection")), llm_frame(l))
    })

    # ---- enrich the classes with an LLM (task 17 part D, item 10): estimate, trial, full run ----------------------------------
    # the form is part of the frame; the estimate and the last run are outputs of their own
    llm_frame <- function(l) { c <- shiny::isolate(cfg()); e <- tryCatch(llm_effective_cfg(c), error = function(x) c)
      shiny::div(class = "wb-form", shiny::h2(i18n("enrich.llm_title", lang = l), wb_help("enrich.llm_help", l)),
        shiny::div(class = "wb-inline",
          shiny::selectInput(ns("llm_provider"), i18n("enrich.llm_provider", lang = l), stats::setNames(c("ollama", "openai", "openai_compat"), c(i18n("settings.provider_ollama", lang = l), i18n("settings.provider_openai", lang = l), i18n("settings.provider_ssp", lang = l))),
                             selected = e$llm$provider %||% "ollama"),
          shiny::textInput(ns("llm_model"), i18n("enrich.llm_model", lang = l), e$llm$model %||% ""),
          shiny::selectInput(ns("llm_prompt"), i18n("enrich.llm_prompt", lang = l), CLASS_ENRICH_PROMPTS)),
        shiny::p(class = "small muted", i18n("enrich.llm_model_note", lang = l)),
        shiny::div(class = "action", shiny::actionButton(ns("llm_estimate"), i18n("enrich.llm_estimate", lang = l)), shiny::span(class = "note", i18n("enrich.llm_estimate_note", lang = l))),
        shiny::uiOutput(ns("llm_est")), shiny::uiOutput(ns("llm_outcome")), shiny::uiOutput(ns("llm_last"))) }
    # another provider: its model is not known here (Settings remembers one choice per project), so it is filled in again
    shiny::observeEvent(input$llm_provider, { e <- tryCatch(llm_effective_cfg(cfg()), error = function(x) cfg())
      shiny::updateTextInput(session, "llm_model", value = if (identical(input$llm_provider, e$llm$provider %||% "ollama")) e$llm$model %||% "" else "") }, ignoreInit = TRUE)
    # an estimate holds for the choice and the project it was made for
    shiny::observeEvent(list(input$llm_provider, input$llm_model, input$llm_prompt, cfg()$.path), st$est <- NULL, ignoreInit = TRUE)
    shiny::observeEvent(input$llm_estimate, { c <- cfg(); m <- trimws(input$llm_model %||% ""); if (is.null(c$.path)) return()
      if (!nzchar(m)) return(shiny::showNotification(i18n("enrich.llm_need_model", lang = L()), type = "warning"))
      tryCatch({ pick <- list(provider = input$llm_provider, model = m); eff <- llm_effective_cfg(c)
        if (identical(pick$provider, eff$llm$provider %||% "ollama")) c2 <- llm_apply_pick(eff, pick) else c2 <- llm_apply_pick(c, pick)
        st$est <- c(class_enrich_app_estimate(c, root, llm_choice(llm_resolve(c2)), input$llm_prompt), list(cfg_path = c$.path)) }, error = fail) })
    .llm_est_line <- function(key, e, l, local) i18n(key, .data_fmt(e$codes), .data_fmt(e$cached), .data_fmt(e$calls), .data_fmt(e$tokens_in + e$tokens_out),
      if (local) i18n("enrich.llm_cost_local", lang = l) else if (is.na(e$cost_usd)) i18n("enrich.llm_cost_unknown", lang = l) else i18n("enrich.llm_cost", sprintf("%.3f", e$cost_usd), lang = l), lang = l)
    .llm_local <- function(e) identical(e$choice$provider, "ollama") && !llm_is_external(e$choice)
    output$llm_est <- shiny::renderUI({ e <- st$est; l <- L(); if (is.null(e)) return(NULL)
      shiny::tagList(shiny::p(shiny::strong(paste(e$choice$provider, e$choice$model, e$prompt, sep = ", "))),
        shiny::p(.llm_est_line("enrich.llm_est_trial", e$trial, l, .llm_local(e))), shiny::p(.llm_est_line("enrich.llm_est_full", e$full, l, .llm_local(e))),
        shiny::div(class = "action", shiny::actionButton(ns("llm_trial"), i18n("enrich.llm_trial", e$trial_n, lang = l)), shiny::actionButton(ns("llm_full"), i18n("enrich.llm_full", lang = l), class = "primary"))) })
    llm_start <- function(e, max_calls, trial_n) { c <- cfg(); if (is.null(job) || !identical(e$cfg_path, c$.path)) return()
      tryCatch({ pc <- llm_resolve(llm_confirmed_cfg(c, e$choice)); llm_assert_allowed(c, pc)
        job_run(job, root, action = i18n(if (trial_n > 0L) "enrich.llm_job_trial" else "enrich.llm_job", lang = L()), owner = "enrich", fn = class_enrich_job, env = llm_job_env(pc),
                args = list(root = root, cfg_path = c$.path, choice = e$choice, prompt = e$prompt, max_calls = max_calls, trial_n = trial_n, engine_root = .engine_root(root)))
        st$est <- NULL }, wb_job_busy = function(x) shiny::showNotification(conditionMessage(x), type = "warning"), error = fail) }
    shiny::observeEvent(input$llm_trial, { e <- st$est; if (!is.null(e)) llm_start(e, e$trial$calls, e$trial_n) })
    shiny::observeEvent(input$llm_full, { e <- st$est; l <- L(); if (is.null(e)) return()
      shiny::showModal(shiny::modalDialog(title = i18n("enrich.llm_confirm_title", lang = l), easyClose = TRUE,
        shiny::p(shiny::strong(paste(e$choice$provider, e$choice$model, e$prompt, sep = ", "))), shiny::p(.llm_est_line("enrich.llm_est_full", e$full, l, .llm_local(e))),
        shiny::numericInput(ns("llm_max"), i18n("enrich.llm_max", lang = l), value = e$full$calls, min = 0, step = 1), shiny::p(i18n("enrich.llm_confirm_layers", lang = l)),
        if (llm_is_external(e$choice)) shiny::p(i18n("enrich.llm_confirm_external", lang = l)),
        footer = shiny::tagList(shiny::modalButton(i18n("enrich.llm_cancel", lang = l)), shiny::actionButton(ns("llm_go"), i18n("enrich.llm_start", lang = l), class = "primary")))) })
    shiny::observeEvent(input$llm_go, { e <- st$est; m <- suppressWarnings(as.integer(input$llm_max)); if (is.null(e)) return(shiny::removeModal())
      if (!isTRUE(m >= e$full$calls)) return(shiny::showNotification(i18n("enrich.llm_over_max", e$full$calls, if (is.na(m)) "-" else m, lang = L()), type = "warning"))
      shiny::removeModal(); llm_start(e, m, 0L) })
    # the last trial or full run of this project, read from its record; a trial's answers next to the titles
    last_run <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else list(path = c$.path, stamp = wb_stamp(Sys.glob(file.path(.ce_dir(root), "*", "run.json")))) }, job = job, every = 5000, screen = ns("page"))
    output$llm_last <- shiny::renderUI({ last_run(); c <- shiny::isolate(cfg()); l <- L(); r <- if (is.null(c)) NULL else tryCatch(class_enrich_last(c, root), error = function(e) NULL); if (is.null(r)) return(NULL)
      full <- identical(r$kind, "full"); x <- r$result
      shiny::tagList(shiny::p(i18n(if (full) "enrich.llm_last_full" else "enrich.llm_last_trial", r$at, r$choice$provider, r$choice$model, r$prompt, .data_fmt(r$codes), .data_fmt(r$cost$calls), .data_fmt(r$cost$cache_hits), .data_fmt(r$valid), .data_fmt(length(r$invalid)), lang = l)),
        if (!is.null(r$aborted)) shiny::p(class = "flag", i18n("enrich.llm_stopped", r$aborted, lang = l)),
        if (full) shiny::p(if (isTRUE(r$complete)) i18n("enrich.llm_stored", r$file, paste(names(r$layers), paste0("v", unlist(r$layers)), collapse = ", "), lang = l) else i18n("enrich.llm_incomplete", lang = l)),
        if (length(r$invalid)) shiny::p(class = "small", i18n("enrich.llm_invalid", paste(vapply(r$invalid, function(i) sprintf("%s (%s)", i$code, i$invalid), ""), collapse = "; "), lang = l)),
        if (!full && !is.null(x) && any(x$status == "ok")) shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("data.th_code", lang = l)), shiny::tags$th(i18n("enrich.llm_th_title", lang = l)),
            shiny::tags$th(i18n("enrich.llm_th_keywords", lang = l)), shiny::tags$th(i18n("enrich.llm_th_typical", lang = l)), shiny::tags$th(i18n("enrich.llm_th_neighbours", lang = l))),
          lapply(which(x$status == "ok"), function(i) shiny::tags$tr(shiny::tags$td(x$code[i]), shiny::tags$td(x$code_title[i]), shiny::tags$td(x$keywords_text[i]), shiny::tags$td(x$typical_descriptions_text[i]), shiny::tags$td(x$excluded_codes_text[i])))))
    })
    # the end of a job of this project: a full run changed the config (file, prompt, model and cost together): read it again
    llm_done <- shiny::reactiveVal("")
    shiny::observe({ if (is.null(job)) return(); job$tick
      if (!identical(job$owner, "enrich") || !job_is_for(job, shiny::isolate(cfg())) || !job$state %in% c("finished", "failed") || identical(llm_done(), job$job_dir %||% "")) return()
      llm_done(job$job_dir %||% ""); p <- if (is.list(job$result)) job$result$config_path
      if (identical(job$state, "failed")) shiny::showNotification(i18n("enrich.llm_failed", paste(utils::tail(job$logs[["enrich"]], 2), collapse = " "), lang = L()), type = "error", duration = NULL)
      if (!is.null(p)) shiny::isolate(tryCatch(active_cfg(load_config(path = p, root = root)), error = fail)) })

    output$job_outcome <- wb_job_outcome(job, "layers", root, cfg, L)
    output$llm_outcome <- wb_job_outcome(job, "enrich", root, cfg, L)
    output$classes <- shiny::renderUI({ c <- cfg(); l <- L(); b <- layers(); if (is.null(b)) return(NULL); st$tick; ov <- classes_overview(c, root, b)
      show <- if (isTRUE(st$show_all) || is.null(ov)) ov else utils::head(ov, 6L)
      if (!is.null(show)) shiny::tags$table(class = "wb-table",
        shiny::tags$tr(shiny::tags$th(i18n("enrich.th_class", lang = l)), shiny::tags$th(class = "num", i18n("data.th_records", lang = l)),
                       shiny::tags$th(class = "num", i18n("enrich.th_unique", lang = l)), shiny::tags$th(i18n("enrich.th_description", lang = l)),
                       shiny::tags$th(i18n("enrich.th_needs", lang = l))),
        lapply(seq_len(nrow(show)), function(k) shiny::tags$tr(shiny::tags$td(shiny::tags$a(href = "#", onclick = paste0(.data_js(ns("class"), 0, jsonlite::toJSON(show$class[k], auto_unbox = TRUE)), "; return false;"), show$class[k])), shiny::tags$td(class = "num", .data_fmt(show$records[k])),
          shiny::tags$td(class = "num", .data_fmt(show$unique[k])),
          shiny::tags$td(.data_short(show$description[k], 70L), " ", shiny::span(class = "small muted",
            i18n(if (show$tokens[k] < 30) "enrich.desc_meta_thin" else "enrich.desc_meta", show$tokens[k], show$n_layers[k], lang = l))),
          shiny::tags$td(if (nzchar(show$needs[k])) i18n(paste0("enrich.needs_", show$needs[k]), lang = l) else ""))),
        shiny::tags$tr(shiny::tags$td(colspan = 5, class = "muted", i18n("enrich.count", .data_fmt(nrow(ov)), lang = l), " · ",
          shiny::tags$a(href = "#", onclick = paste0(.data_js(ns("show_all"), 0, "1"), "; return false;"), i18n(if (isTRUE(st$show_all)) "data.cls_show_less" else "data.cls_show_all", lang = l)))))
    })
    output$layers <- shiny::renderUI({ c <- cfg(); l <- L(); b <- layers(); if (is.null(b)) return(NULL); rows <- classes_layer_rows(c, root, b)
      act <- c$enrich$active_layers %||% character()
      shiny::tags$table(class = "wb-table",
        shiny::tags$tr(shiny::tags$th(), shiny::tags$th(i18n("enrich.th_layer", lang = l)), shiny::tags$th(i18n("enrich.th_source", lang = l)),
                       shiny::tags$th(i18n("enrich.th_cost", lang = l)), shiny::tags$th(i18n("enrich.th_overlap", lang = l)), shiny::tags$th(i18n("enrich.th_inspected", lang = l))),
        lapply(seq_len(nrow(rows)), function(k) { r <- rows[k]; is_title <- r$kind == "titles"
          shiny::tags$tr(
            shiny::tags$td(if (!is_title && !r$legacy && !r$negative) shiny::tags$input(type = "checkbox", checked = if (r$id %in% act) NA else NULL,
                disabled = if (!r$seen) NA else NULL, title = if (!r$seen) i18n("enrich.lock_hint", lang = l) else NULL,
                onchange = sprintf("Shiny.setInputValue('%s', {i: '%s', v: this.checked, n: Math.random()}, {priority: 'event'})", ns("toggle"), r$id))),
            shiny::tags$td(shiny::tags$a(href = "#", onclick = paste0(sprintf("Shiny.setInputValue('%s', {i: '%s', n: Math.random()}, {priority: 'event'})", ns("open"), r$id), "; return false;"),
                                         i18n(paste0("enrich.kind_", r$kind), lang = l), if (grepl("^titles\\.", r$id)) paste0(" (", sub("^titles\\.", "", r$id), ")")),
                           if (r$legacy) shiny::span(class = "small muted", " ", i18n("enrich.legacy", lang = l)),
                           if (r$negative) shiny::span(class = "small muted", " ", i18n("enrich.negative", lang = l))),
            shiny::tags$td(paste0(r$file, " · ", if (is.na(r$version)) i18n("enrich.not_applied", lang = l) else paste0("v", r$version))),
            shiny::tags$td(if (r$calls > 0) i18n("enrich.cost_llm", .data_fmt(r$calls), .data_fmt(r$tokens), round(r$seconds / 60, 1), lang = l) else "—",
                           if (!is.na(r$fingerprints)) shiny::span(class = "small muted", " · ", i18n("enrich.fingerprints", r$fingerprints, lang = l))),
            shiny::tags$td(if (is.na(r$shared)) "—" else i18n("enrich.shared_terms", .data_fmt(r$shared), lang = l)),
            shiny::tags$td(if (r$seen) shiny::span(class = "wb-pill", title = paste(r$seen_by, r$seen_at), "✔") else i18n("enrich.not_seen", lang = l))) }))
    })
    # the inspection of an opened layer, with the choice per shared word
    output$inspection <- shiny::renderUI({ c <- cfg(); l <- L(); b <- layers(); o <- st$open; if (is.null(b)) return(NULL); st$tick; rows <- classes_layer_rows(c, root, b)
      if (!is.null(o) && o %in% rows$id) { r <- rows[id == o]; vs <- layer_versions(c, root, o)
        m <- .layer_match(c, vs, b[[o]]$content_sha256)
        ins <- m$inspection %||% layer_inspect(c, b[[o]], b); ck <- ins$checks; ex <- as.data.table(ins$examples)
        flags <- list(
          i18n("enrich.chk_empty", ck$empty, ck$codes, lang = l),
          if (!is.null(ck$language)) i18n(paste0("enrich.chk_lang_", ck$language$status), sprintf("%.0f%%", 100 * ck$language$match_share), ck$language$top, lang = l),
          i18n("enrich.chk_padding", ck$codes_repeating_a_term, paste(unlist(ck$terms_per_code), collapse = "/"), lang = l),
          i18n("enrich.chk_codes", ck$codes_in_text, ck$classification_terms_in_text, lang = l),
          i18n("enrich.chk_shared", .data_fmt(ck$shared_terms), paste(sprintf("\"%s\" %s", ck$top_shared$term, ck$top_shared$n_classes), collapse = ", "), lang = l),
          if (!is.null(ck$codes_with_excluded_terms)) i18n("enrich.chk_excluded", ck$codes_with_excluded_terms, lang = l))
        shiny::tagList(shiny::h2(i18n("enrich.inspection", i18n(paste0("enrich.kind_", r$kind), lang = l), if (is.na(r$version)) "" else paste0("v", r$version), lang = l)),
          shiny::div(class = "wb-two",
            shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("data.th_code", lang = l)), shiny::tags$th(i18n("enrich.before", lang = l)), shiny::tags$th(i18n("enrich.after", lang = l))),
              lapply(seq_len(nrow(ex)), function(k) shiny::tags$tr(shiny::tags$td(ex$code[k]), shiny::tags$td(class = "muted", .data_short(ex$before[k], 60L)), shiny::tags$td(.data_short(ex$after[k], 120L))))),
            shiny::div(shiny::tags$ul(class = "wb-flags", lapply(Filter(Negate(is.null), flags), function(f) shiny::tags$li(f))),
              shiny::p(class = "small muted", if (r$calls > 0) i18n("enrich.cost_record", .data_fmt(r$calls), .data_fmt(r$tokens), round(r$seconds / 60, 1), lang = l) else i18n("enrich.cost_none", lang = l)),
              if (!is.na(r$version) && !r$seen) shiny::actionButton(ns("mark_seen"), i18n("enrich.mark_seen", lang = l), class = "primary")
              else if (r$seen) shiny::p(class = "small", i18n("enrich.seen_by", r$seen_by %||% "", r$seen_at %||% "", m$inspection$seen_basis %||% "", lang = l))
              else shiny::p(class = "small muted", i18n("enrich.apply_first", lang = l)))),
          classes_overlap_ui(c, root, b, o, r, c$enrich$active_layers %||% character(), ns, l, keep))
      }
    })
    # class panel: examples from train and dev only (never test), the human edits of the class and the edit form
    output$class_panel <- shiny::renderUI({ c <- cfg(); l <- L(); k <- st$class; if (is.null(layers())) return(NULL); st$tick; ks <- list(k, shiny::isolate(st$edits))
      if (!is.null(k)) { ex <- st$examples[[k]]; ed <- tryCatch(human_edits(c, root), error = function(e) NULL); ed <- if (!is.null(ed)) ed[code == k] else NULL
        shiny::tagList(shiny::h2(i18n("enrich.class_panel", k, lang = l)),
          shiny::div(class = "wb-two",
            shiny::div(shiny::h3(i18n("enrich.examples", lang = l)),
              if (is.null(ex) || !nrow(ex)) shiny::p(class = "muted", i18n("enrich.no_examples", lang = l))
              else shiny::tags$table(class = "wb-table", shiny::tags$tr(shiny::tags$th(i18n("enrich.th_set", lang = l)), shiny::tags$th(i18n("enrich.th_text", lang = l)),
                                                                        shiny::tags$th(class = "num", i18n("data.th_records", lang = l))),
                lapply(seq_len(nrow(ex)), function(j) shiny::tags$tr(shiny::tags$td(ex$set[j]), shiny::tags$td(.data_short(ex$text[j], 90L)), shiny::tags$td(class = "num", .data_fmt(ex$records[j])))))),
            shiny::div(shiny::h3(i18n("enrich.edits", lang = l)),
              if (is.null(ed) || !nrow(ed)) shiny::p(class = "muted", i18n("enrich.no_edits", lang = l))
              else shiny::tags$ul(lapply(seq_len(nrow(ed)), function(j) shiny::tags$li(shiny::strong(i18n(paste0("enrich.type_", ed$type[j]), lang = l)), " ", ed$text[j], " ",
                shiny::span(class = "small muted", i18n("enrich.edit_by", ed$user[j], ed$at[j], ed$reason[j], lang = l)), " ",
                shiny::tags$a(href = "#", onclick = paste0(.data_js(ns("edit_remove"), 0, as.character(ed$id[j])), "; return false;"), i18n("enrich.edit_remove", lang = l))))),
              shiny::selectInput(ns("edit_type"), i18n("enrich.edit_type", lang = l), stats::setNames(HUMAN_EDIT_TYPES, vapply(HUMAN_EDIT_TYPES, function(t) i18n(paste0("enrich.type_", t), lang = l), "")), selected = keep("edit_type", HUMAN_EDIT_TYPES[1], ks)),
              shiny::textAreaInput(ns("edit_text"), i18n("enrich.edit_text", lang = l), value = keep("edit_text", "", ks), rows = 2),
              shiny::textInput(ns("edit_reason"), i18n("enrich.edit_reason", lang = l), value = keep("edit_reason", "", ks)),
              shiny::actionButton(ns("edit_save"), i18n("enrich.edit_save", lang = l), class = "primary"),
              shiny::p(class = "small muted", i18n("enrich.edit_note", lang = l)))))
      }
    })

    shiny::observeEvent(input$show_all, st$show_all <- !isTRUE(st$show_all))
    shiny::observeEvent(input$res_save, { c <- cfg(); b <- built(); o <- st$open; if (is.null(o) || is.null(b[[o]]$version)) return()
      ov <- utils::head(overlap_matrix(c, b[[o]])[n_classes > 1L], 30L)
      ch <- vapply(seq_len(nrow(ov)), function(k) input[[paste0("res_", k)]] %||% "keep", "")
      f <- as.numeric(input$res_factor %||% 0.5)
      tab <- data.table(term = ov$term, action = ch, factor = ifelse(ch == "downweight", f, NA_real_), class = NA_character_)[action != "keep"]
      tryCatch({ resolution_save(c, root, o, b[[o]]$version, input$res_name, tab, rule = "chosen per word on the Classes tab", by = user())
        shiny::showNotification(i18n("enrich.res_saved", lang = L()), type = "message"); st$tick <- st$tick + 1L }, error = fail) })
    shiny::observeEvent(input$class, { c <- cfg(); k <- as.character(input$class$v %||% input$class)
      if (is.null(st$examples[[k]])) st$examples[[k]] <- tryCatch(class_examples(c, root, k, n = 10L), error = function(e) { fail(e); NULL })
      st$class <- k })
    shiny::observeEvent(input$edit_save, { c <- cfg(); k <- st$class; if (is.null(k)) return()
      tryCatch({ human_edit_add(c, root, k, input$edit_type, input$edit_text, user(), input$edit_reason)
        shiny::updateTextAreaInput(session, "edit_text", value = ""); shiny::updateTextInput(session, "edit_reason", value = "")
        shiny::showNotification(i18n("enrich.edit_saved", lang = L()), type = "message"); st$edits <- st$edits + 1L; st$tick <- st$tick + 1L }, error = fail) })      # saved: the form starts empty
    shiny::observeEvent(input$edit_remove, { c <- cfg(); id <- as.integer(input$edit_remove$v %||% input$edit_remove)
      tryCatch({ human_edit_remove(c, root, id, user()); st$tick <- st$tick + 1L }, error = fail) })
    shiny::observeEvent(input$open, { st$open <- input$open$i; st$viewed <- union(st$viewed, input$open$i) })
    shiny::observeEvent(input$mark_seen, { c <- cfg(); o <- st$open; b <- built(); if (is.null(o) || !(o %in% st$viewed)) return()
      vs <- layer_versions(c, root, o); m <- .layer_match(c, vs, b[[o]]$content_sha256)
      if (is.null(m)) return(); layer_mark_seen(c, root, o, m$version, by = user()); st$tick <- st$tick + 1L })
    shiny::observeEvent(input$toggle, { c <- cfg(); e <- input$toggle
      a <- c$enrich$active_layers %||% character(); a <- if (isTRUE(e$v)) union(a, e$i) else setdiff(a, e$i)
      c$enrich$active_layers <- as.list(a)
      tryCatch({ validate_project(c); p <- project_save(c, root); active_cfg(load_config(path = p, root = root)) }, error = fail) })
    shiny::observeEvent(input$apply, { c <- cfg(); if (is.null(c$.path) || is.null(job)) return()
      tryCatch(job_run(job, root, action = i18n("enrich.apply_job", lang = L()), owner = "layers", fn = layers_job, args = list(root = root, cfg_path = c$.path, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
  })
}

# the overlap block under an opened layer: the most shared words with a choice per word (keep / down-weight / drop),
# the stored resolutions of this version, and the overlap of the switched-on combination
classes_overlap_ui <- function(c, root, b, o, r, act, ns, l, keep = function(id, default, scope) default) {
  ks <- list(o, r$version)      # what was chosen for this layer version survives a redraw
  x <- b[[o]]; if (is.null(x) || r$negative) return(NULL)
  ov <- overlap_matrix(c, x); sh <- utils::head(ov[n_classes > 1L], 30L)
  comb <- Filter(Negate(is.null), lapply(union(paste0("titles.", proj_default_variant_key(c)), act), function(i) b[[i]]))
  ovc <- if (length(comb)) overlap_matrix(c, comb) else NULL
  stored <- if (!is.na(r$version)) resolutions_list(c, root, o, r$version) else character()
  ch <- stats::setNames(c("keep", "downweight", "drop"), vapply(c("res_keep", "res_downweight", "res_drop"), function(k) i18n(paste0("enrich.", k), lang = l), ""))
  shiny::tagList(shiny::h3(i18n("enrich.overlap", lang = l)),
    shiny::p(class = "small", i18n("enrich.overlap_summary", .data_fmt(nrow(ov)), .data_fmt(sum(ov$n_classes > 1L)), lang = l), " ",
             if (!is.null(ovc)) i18n("enrich.overlap_combination", .data_fmt(sum(ovc$n_classes > 1L)), lang = l)),
    shiny::p(class = "small muted", i18n("enrich.res_stored", if (length(stored)) paste(stored, collapse = ", ") else i18n("enrich.res_none", lang = l), lang = l)),
    if (nrow(sh)) shiny::tags$table(class = "wb-table",
      shiny::tags$tr(shiny::tags$th(i18n("enrich.th_term", lang = l)), shiny::tags$th(class = "num", i18n("enrich.th_n_classes", lang = l)),
                     shiny::tags$th(i18n("enrich.th_which", lang = l)), shiny::tags$th(i18n("enrich.th_choice", lang = l))),
      lapply(seq_len(nrow(sh)), function(k) shiny::tags$tr(shiny::tags$td(sh$term[k]), shiny::tags$td(class = "num", sh$n_classes[k]),
        shiny::tags$td(class = "small muted", .data_short(sh$classes[k], 60L)),
        shiny::tags$td(shiny::selectInput(ns(paste0("res_", k)), NULL, ch, selected = keep(paste0("res_", k), "keep", ks), width = "130px"))))),
    if (nrow(sh) && !is.na(r$version)) shiny::div(class = "action",
      shiny::numericInput(ns("res_factor"), i18n("enrich.res_factor", lang = l), keep("res_factor", 0.5, ks), min = 0.01, max = 1, step = 0.05, width = "160px"),
      shiny::textInput(ns("res_name"), i18n("enrich.res_name", lang = l), keep("res_name", "manual_1", ks), width = "200px"),
      shiny::actionButton(ns("res_save"), i18n("enrich.res_save", lang = l), class = "primary")),
    shiny::p(class = "small muted", i18n("enrich.res_llm_note", lang = l)))
}
