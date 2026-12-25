# R/mod_settings.R -- the Settings screen (task 09 part C), after docs/design/spec_instellingen_llm.md and the mockup:
# provider, API key (only "found (source)" is ever shown), test connection, the project's external-data switch,
# the model pickers (fetched live), the throughput measurement and the interface-language note.
# Every string is an i18n key; every request goes through R/llm_provider.R, so the external-data policy applies.
# Test connection and throughput are background jobs (one at a time, cancel) and are only started after a
# confirmation that states what will be sent and the token estimate. No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# ---- background workers (run in a callr child through the job manager) ----------------------------------------------
.mod_settings_cfg <- function(root, cfg_path, pick) {
  setwd(root); source("R/load_engine.R"); load_engine(root)
  cfg <- load_config(path = cfg_path, root = root)
  llm_apply_pick(cfg, pick)
}
.mod_settings_test_bg <- function(root, cfg_path, pick) {
  cfg <- .mod_settings_cfg(root, cfg_path, pick)
  job_progress(stage = "test connection")
  res <- llm_test_connection(cfg); cat(if (isTRUE(res$json_schema)) "CONNECTED\n" else "NOT CONNECTED\n"); res
}
.mod_settings_throughput_bg <- function(root, cfg_path, pick, n = 100L) {
  cfg <- .mod_settings_cfg(root, cfg_path, pick)
  pv <- cfg$llm$prompt_versions$doc_enrich %||% "doc_enrich_v0.3"
  prompt <- load_prompt(file.path(root, "prompts", paste0(pv, ".md")))
  tr <- pq_read(proj_path(root, cfg$paths$train), col_select = tidyselect::all_of(proj_role_col(cfg, "primary")))[[1]]
  tr <- tr[!is.na(tr) & nzchar(trimws(tr))]                       # the TRAIN side only: never the locked test set
  set.seed(cfg$run$seed %||% 1L); texts <- tr[sample.int(length(tr), min(n, length(tr)))]
  llm_measure_throughput(cfg, root, texts, prompt, n = n, progress = function(f, msg) job_progress(stage = msg, progress = f))
}

# rough token estimate for the confirmation: the previous measurement if there is one, else the figures of the
# one measured call (555 prompt + 144 completion tokens for doc_enrich_v0.3); an ESTIMATE, labelled as such.
.settings_token_estimate <- function(root, pcfg, n = 100L) {
  rec <- llm_throughput_read(root, pcfg)
  per <- if (!is.null(rec) && !is.na(rec$prompt_tokens_per_text)) rec$prompt_tokens_per_text + rec$completion_tokens_per_text else 700
  list(tokens = round(n * per), cost = if (!is.na(pcfg$price_in) && !is.na(pcfg$price_out)) n * (0.8 * per * pcfg$price_in + 0.2 * per * pcfg$price_out) / 1e6 else NA_real_)
}

settings_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::tags$section(class = "wb-screen", id = "screen_settings", shiny::uiOutput(ns("page")))
}

settings_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en") {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(models = NULL, test = NULL, keymsg = "", tick = 0L)
    cfg0 <- shiny::reactive(if (is.null(active_cfg)) NULL else active_cfg())
    cfg_eff <- shiny::reactive({ c <- cfg0(); if (is.null(c)) NULL else llm_effective_cfg(c) })
    prov <- shiny::reactive({ c <- cfg_eff(); input$provider %||% c$llm$provider %||% "ollama" })
    cfg_sel <- shiny::reactive({ c <- cfg_eff(); if (is.null(c)) return(NULL); c$llm$provider <- prov(); c })
    pick <- shiny::reactive(list(provider = prov(), model = input$chat_model, embedding_model = input$emb_model))
    key_env <- function() { c <- cfg_sel(); if (is.null(c)) return(character())          # the dashboard key, handed to a job through its environment only
      k <- tryCatch(llm_key(llm_resolve(c)), error = function(e) NULL)
      if (!is.null(k) && isTRUE(k$found) && !is.null(k$value) && grepl("^dashboard|keyring", k$source)) c(WB_LLM_SESSION_KEY = k$value) else character() }

    # ---- models: fetched live when the provider or project changes, and on demand ----
    fetch_models <- function() { c <- cfg_sel(); if (is.null(c)) return(invisible())
      d <- tryCatch(llm_list_models(c), error = function(e) e)
      st$models <- d; st$tick <- st$tick + 1L }
    shiny::observeEvent(list(prov(), input$refresh, cfg0()), fetch_models(), ignoreNULL = FALSE)

    # ---- remember the pick per project (a user setting, not a project file) ----
    save_pick <- function() { c <- cfg0(); if (is.null(c)) return()
      if (is.null(input$chat_model) || is.null(input$emb_model)) return()      # the model lists are not on the page yet: the stored choice stays
      all <- user_setting_get("llm_choice", list()); pn <- project_name(c) %||% "-"
      p <- pick(); m <- st$models; have <- if (is.data.frame(m)) m$id else character()
      old <- if (identical(all[[pn]]$provider, p$provider)) all[[pn]]      # the list is empty (no server, no key): keep the stored model, never the "(none)" placeholder
      for (k in c("model", "embedding_model")) if (!(p[[k]] %in% have)) p[[k]] <- old[[k]]
      all[[pn]] <- Filter(function(x) !is.null(x) && nzchar(x), p); user_setting_set("llm_choice", all) }
    shiny::observeEvent(list(input$provider, input$chat_model, input$emb_model), save_pick(), ignoreInit = TRUE)

    # ---- the page: a frame, built once per project and language (task 17 part C). The key status, the model lists, the test
    # result and the throughput record are outputs of their own, so a finished test never empties a field being filled in ----
    project <- wb_watch(function() cfg0()$.path %||% if (!is.null(cfg0())) "-")
    now <- shiny::reactive({ c <- cfg_sel(); if (is.null(c)) return(NULL); list(c = c, pc = tryCatch(llm_resolve(c), error = function(e) NULL)) })
    output$keystatus <- shiny::renderUI({ x <- now(); l <- L(); st$tick; if (is.null(x$pc)) return(NULL); k <- llm_key_status(x$pc)
      if (identical(x$pc$provider, "ollama")) i18n("settings.key_not_needed", lang = l) else if (k$found) i18n("settings.key_found", k$source, lang = l) else i18n("settings.key_none", lang = l) })
    output$keymsg <- shiny::renderUI(st$keymsg)
    output$testresult <- shiny::renderUI({ t <- st$test; l <- L(); if (is.null(t)) return(NULL)
      if (isTRUE(t$reachable) && isTRUE(t$json_schema)) i18n("settings.test_ok", round(1000 * (t$latency_s %||% 0)),
         i18n(if (isTRUE(t$json_schema)) "settings.test_yes" else "settings.test_no", lang = l), i18n(if (isTRUE(t$seed)) "settings.test_yes" else "settings.test_no", lang = l), t$tokens %||% 0, lang = l)
      else i18n("settings.test_failed", t$message %||% "", lang = l) })
    output$policy <- shiny::renderUI({ x <- now(); l <- L(); pc <- x$pc; if (is.null(pc) || !llm_is_external(pc)) return(NULL)
      shiny::p(class = "small", if (!proj_external_allowed(cfg0())) i18n("settings.external_refused", pc$provider, lang = l) else i18n("settings.external_ok", cfg0()$llm$external_reason %||% "", lang = l)) })
    output$throughputrec <- shiny::renderUI({ x <- now(); l <- L(); st$tick; rec <- if (is.null(x$pc)) NULL else llm_throughput_read(root, x$pc)
      if (is.null(rec)) i18n("settings.throughput_none", lang = l)
      else i18n("settings.throughput_record", rec$measured, signif(rec$seconds_per_text, 3), round(rec$prompt_tokens_per_text), round(rec$completion_tokens_per_text),
                sprintf("%.0f%%", 100 * rec$valid_json_share), if (!is.null(rec$cost_per_1000_texts_usd) && !is.na(rec$cost_per_1000_texts_usd))
                  i18n("settings.throughput_cost", sprintf("%.2f", rec$cost_per_1000_texts_usd), lang = l) else "", lang = l) })
    output$models <- shiny::renderUI({ x <- now(); l <- L(); if (is.null(x)) return(NULL); c <- x$c; pc <- x$pc
      m <- st$models; chat <- emb <- character(); note <- ""
      if (inherits(m, "error")) note <- i18n("settings.models_failed", conditionMessage(m), lang = l)
      else if (!is.null(m)) { chat <- m[kind != "embedding" & kind != "other"]$id; emb <- m[kind == "embedding"]$id
        note <- i18n("settings.models_fetched", pc$base_url %||% "", nrow(m), lang = l) }
      saved <- user_setting_get("llm_choice", list())[[project_name(cfg0()) %||% "-"]]
      sel <- function(have, want) if (!is.null(want) && want %in% have) want else if (length(have)) have[1] else NULL
      shiny::tagList(
            shiny::div(class = "wb-inline",
            shiny::selectInput(ns("chat_model"), i18n("settings.chat_model", lang = l), choices = if (length(chat)) chat else i18n("settings.models_none", lang = l),
                               selected = sel(chat, saved$model %||% c$llm$model)),
            shiny::selectInput(ns("emb_model"), i18n("settings.embedding_model", lang = l), choices = if (length(emb)) emb else i18n("settings.models_none", lang = l),
                               selected = sel(emb, saved$embedding_model %||% c$llm$embedding_model))),
            shiny::p(class = "small muted", id = ns("modelnote"), note))
    })
    output$page <- shiny::renderUI({
      project(); c <- shiny::isolate(cfg_sel()); l <- L()
      if (is.null(c)) return(shiny::tagList(shiny::h1(i18n("title.settings", lang = l)), shiny::div(class = "wb-placeholder", i18n("settings.no_project", lang = l))))
      shiny::tagList(
        shiny::h1(i18n("title.settings", lang = l)), shiny::p(class = "lead", i18n("settings.lead", lang = l)),
        shiny::div(class = "wb-two",
          shiny::div(class = "wb-col",
            shiny::h2(i18n("settings.provider", lang = l)),
            shiny::selectInput(ns("provider"), NULL, choices = setNames(c("openai", "ollama", "openai_compat"),
              c(i18n("settings.provider_openai", lang = l), i18n("settings.provider_ollama", lang = l), i18n("settings.provider_ssp", lang = l))), selected = shiny::isolate(prov())),
            shiny::h2(i18n("settings.key", lang = l)), shiny::p(class = "small", shiny::uiOutput(ns("keystatus"), inline = TRUE)),
            shiny::passwordInput(ns("apikey"), NULL, placeholder = i18n("settings.key_placeholder", lang = l), width = "100%"),
            shiny::checkboxInput(ns("keyring"), i18n("settings.key_keyring", lang = l), FALSE),
            if (!llm_keyring_available()) shiny::p(class = "small muted", i18n("settings.key_keyring_unavailable", lang = l)),
            shiny::actionButton(ns("key_use"), i18n("settings.key_use", lang = l)), shiny::span(class = "small", shiny::uiOutput(ns("keymsg"), inline = TRUE)),
            shiny::div(class = "action", shiny::actionButton(ns("test"), i18n("settings.test", lang = l)), shiny::span(class = "small", shiny::uiOutput(ns("testresult"), inline = TRUE))),
            shiny::h2(i18n("settings.project", lang = l)),
            shiny::checkboxInput(ns("external"), i18n("settings.external", lang = l), proj_external_allowed(shiny::isolate(cfg0()))),
            shiny::conditionalPanel("input.external", ns = ns,
              shiny::textInput(ns("ext_reason"), i18n("settings.external_reason", lang = l), value = shiny::isolate(cfg0())$llm$external_reason %||% "", width = "100%")),
            shiny::p(class = "small muted", i18n("settings.external_hint", lang = l)),
            shiny::uiOutput(ns("policy")),
            shiny::actionButton(ns("ext_save"), i18n("settings.external_save", lang = l))),
          shiny::div(class = "wb-col",
            shiny::h2(i18n("settings.models", lang = l), wb_help("settings.models_help", l)),
            shiny::uiOutput(ns("models")),
            shiny::actionButton(ns("refresh"), i18n("settings.refresh", lang = l)),
            shiny::div(class = "action", shiny::actionButton(ns("throughput"), i18n("settings.throughput", lang = l))),
            shiny::p(class = "small", shiny::uiOutput(ns("throughputrec"), inline = TRUE)),
            shiny::h2(i18n("settings.language", lang = l)), shiny::p(class = "small muted", i18n("settings.language_note", lang = l)))))
    })

    # ---- API key: only ever kept in this session or the OS keyring ----
    shiny::observeEvent(input$key_use, {
      k <- input$apikey %||% ""; l <- L()
      r <- llm_session_key_set(prov(), k, keyring = isTRUE(input$keyring))
      st$keymsg <- switch(r, cleared = i18n("settings.key_cleared", lang = l), keyring = i18n("settings.key_set_keyring", lang = l),
                          i18n("settings.key_set_session", lang = l))
      shiny::updateTextInput(session, "apikey", value = ""); st$tick <- st$tick + 1L })

    # ---- the project's external-data switch (a surgical edit of the project yaml) ----
    shiny::observeEvent(input$ext_save, { c <- cfg0(); l <- L(); if (is.null(c) || is.null(c$.path)) return()
      allowed <- isTRUE(input$external); reason <- input$ext_reason %||% ""
      if (allowed && !nzchar(trimws(reason))) { shiny::showNotification(i18n("settings.external_need_reason", lang = l), type = "warning"); return() }
      tryCatch({ if (project_file_read_only(c$.path, root)) c$.path <- project_save(c, root); proj_set_external(c$.path, allowed, reason); active_cfg(load_config(path = c$.path, root = root))
                 shiny::showNotification(i18n("settings.external_saved", basename(c$.path), lang = l), type = "message") },
               error = function(e) shiny::showNotification(conditionMessage(e), type = "error")) })

    # ---- test connection / throughput: confirmation first, then a job ----
    busy <- function() !is.null(job) && job_busy(job)
    shiny::observe({ b <- busy(); for (i in c("test", "throughput")) shinyjs::toggleState(i, condition = !b) })
    ask <- function(title_key, body, go_id) shiny::showModal(shiny::modalDialog(title = i18n(title_key, lang = L()), body, easyClose = TRUE,
      footer = shiny::tagList(shiny::modalButton(i18n("settings.throughput_cancel", lang = L())), shiny::actionButton(ns(go_id), i18n("settings.throughput_start", lang = L())))))
    shiny::observeEvent(input$test, { c <- cfg_sel(); if (is.null(c)) return(); pc <- llm_resolve(c); l <- L()
      ask("settings.test", shiny::tagList(shiny::p(i18n("settings.test_confirm", pc$base_url, lang = l)),
        if (llm_is_external(pc)) shiny::p(i18n("settings.test_confirm_external", lang = l))), "test_go") })
    shiny::observeEvent(input$test_go, { shiny::removeModal(); c <- cfg_sel(); if (is.null(c) || busy()) { if (busy()) shiny::showNotification(i18n("settings.busy", lang = L()), type = "warning"); return() }
      st$test <- NULL
      tryCatch(job_run(job, root, action = "test connection", owner = "settings_test", fn = .mod_settings_test_bg,
                       args = list(root = root, cfg_path = c$.path, pick = pick()), env = key_env()),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    shiny::observeEvent(input$throughput, { c <- cfg_sel(); if (is.null(c)) return(); pc <- llm_resolve(c); l <- L(); est <- .settings_token_estimate(root, pc)
      ask("settings.throughput", shiny::tagList(shiny::p(i18n("settings.throughput_confirm", paste(pc$provider, pc$model), format(est$tokens, big.mark = ","), lang = l)),
        shiny::p(if (is.na(est$cost)) i18n("settings.throughput_confirm_nocost", lang = l) else i18n("settings.throughput_confirm_cost", sprintf("%.3f", est$cost), lang = l)),
        if (llm_is_external(pc)) shiny::p(i18n("settings.throughput_external", lang = l))), "tp_go") })
    shiny::observeEvent(input$tp_go, { shiny::removeModal(); c <- cfg_sel(); if (is.null(c) || busy()) return()
      tryCatch(job_run(job, root, action = "throughput", owner = "settings_tp", fn = .mod_settings_throughput_bg,
                       args = list(root = root, cfg_path = c$.path, pick = pick()), env = key_env()),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })
    done <- shiny::reactiveVal("")
    shiny::observe({ if (is.null(job)) return(); job$tick
      if (job$owner %in% c("settings_test", "settings_tp") && job_is_for(job, shiny::isolate(cfg0())) && job$state %in% c("finished", "failed", "cancelled") && !identical(done(), job$job_dir %||% "")) {
        done(job$job_dir %||% ""); l <- L(); res <- job$result
        if (identical(job$owner, "settings_test")) st$test <- if (is.list(res)) res else list(reachable = FALSE, message = paste(utils::tail(job$logs[["settings_test"]], 1), collapse = ""))
        else shiny::showNotification(if (is.list(res)) i18n("settings.throughput_done", lang = l) else i18n("settings.throughput_failed", paste(utils::tail(job$logs[["settings_tp"]], 1), collapse = ""), lang = l),
                                     type = if (is.list(res)) "message" else "error")
        st$tick <- st$tick + 1L } })
  })
}
