# R/mod_enrichment.R -- i18n("ui.enrich.enrichment") tab (task 04 Part B). Three panels: division descriptions
# (nb/en + n_codes); enrich divisions (class-side prompt, cached LLM, before/after); enrich text
# data (doc_enrich prompt, subsample by default, full behind confirmation). Nothing is computed
# here -- the buttons call gui_enrich_classes() / gui_enrich_texts() in a callr background process
# (non-freezing, cancellable), and each run is a run folder with prompt text, model digest and LLM
# stats. Read-only displays come from the stored artefacts.

# background worker: source engine + gui_actions and run one enrichment action
.mod_enrich_bg <- function(root, action, prompt_version, target = "subsample", confirmed = FALSE) {
  setwd(root)
  source(file.path(root, "R", "load_engine.R")); load_engine(root)   # one explicit load order
  cfg <- load_config(root = root)
  pr <- function(m) { cat(m, "\n"); flush.console() }
  res <- if (action == "enrich_classes")
    gui_enrich_classes(cfg, prompt_version, root = root, progress = pr)
  else gui_enrich_texts(cfg, prompt_version, target = target, confirmed = confirmed,
                        root = root, progress = pr)
  cat(if (isTRUE(res$ok)) "DONE\n" else paste0("NOT RUN: ", res$message, "\n"))
}

enrichment_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::fluidPage(
    shiny::h3(i18n("ui.enrich.enrichment")),
    shiny::tabsetPanel(
      shiny::tabPanel(i18n("ui.enrich.division_descriptions"),
        shiny::p(i18n("help.enrich.classes")),
        DT::DTOutput(ns("classtext"))),
      shiny::tabPanel(i18n("ui.enrich.enrich_divisions"),
        shiny::fluidRow(
          shiny::column(4,
            shiny::selectInput(ns("cprompt"), i18n("ui.enrich.class_side_prompt"), choices = NULL),
            shiny::actionButton(ns("run_classes"), i18n("ui.enrich.enrich_divisions"), class = "btn-primary"),
            shiny::helpText(i18n("help.enrich.cached")),
            shiny::uiOutput(ns("cprompt_note"))),
          shiny::column(8,
            shiny::h5(i18n("ui.enrich.before_after_per_division")),
            shiny::selectInput(ns("divsel"), i18n("ui.enrich.division"), choices = NULL),
            DT::DTOutput(ns("beforeafter"))))),
      shiny::tabPanel(i18n("ui.enrich.enrich_text_data"),
        shiny::fluidRow(
          shiny::column(4,
            shiny::selectInput(ns("tprompt"), i18n("ui.enrich.text_prompt"), choices = NULL),
            shiny::radioButtons(ns("target"), i18n("ui.enrich.target_set"),
              choices = c("evaluation subsample (10,000)" = "subsample", "full valid test" = "full"),
              selected = "subsample"),
            shiny::uiOutput(ns("full_confirm")),
            shiny::actionButton(ns("run_texts"), i18n("ui.enrich.enrich_text_data"), class = "btn-primary")),
          shiny::column(8,
            shiny::h5(i18n("ui.enrich.llm_statistics_one_time_cost")),
            shiny::tableOutput(ns("textstats")),
            shiny::h5(i18n("ui.enrich.this_gui_run_cached_calls")),
            shiny::tableOutput(ns("runstats")),
            shiny::h5(i18n("ui.enrich.twenty_random_input_output_examples")),
            DT::DTOutput(ns("textexamples"))))),
      shiny::tabPanel(i18n("ui.enrich.run_log"),
        shiny::actionButton(ns("cancel"), i18n("ui.enrich.cancel_running_enrichment"), class = "btn-danger"),
        shiny::h5(i18n("ui.enrich.this_run_s_stats")), shiny::tableOutput(ns("runstats_log")),
        shiny::verbatimTextOutput(ns("log")))))
}

enrichment_server <- function(id, root = getwd(), job = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    rp <- function(p) file.path(root, p)
    # prompt choices
    cprompts <- sub("\\.md$", "", list.files(rp("prompts"), pattern = "^class_enrich_.*\\.md$"))
    tprompts <- sub("\\.md$", "", list.files(rp("prompts"), pattern = "^doc_enrich_.*\\.md$"))
    shiny::updateSelectInput(session, "cprompt", choices = if (length(cprompts)) cprompts else i18n("ui.enrich.none_yet"))
    shiny::updateSelectInput(session, "tprompt", choices = tprompts,
      selected = if ("doc_enrich_v0.3" %in% tprompts) "doc_enrich_v0.3" else if (length(tprompts)) tprompts[1] else NULL)
    output$cprompt_note <- shiny::renderUI(
      if (!length(cprompts)) shiny::div(class = "alert alert-warning", i18n("help.enrich.no_class_prompt")) else NULL)

    # Panel A: division descriptions
    ct <- tryCatch(as.data.frame(arrow::read_parquet(rp("data/processed/class_text.parquet"))),
                   error = function(e) NULL)
    output$classtext <- DT::renderDT({ shiny::validate(shiny::need(!is.null(ct), i18n("ui.enrich.class_text_parquet_not_built")))
      show <- c(intersect(c("code", "n_codes"), names(ct)), grep("^text_", names(ct), value = TRUE))
      DT::datatable(ct[, show], rownames = FALSE, options = list(pageLength = 10)) })

    # Panel B: before/after per division from the class enrichment artefact
    ce <- tryCatch(as.data.table(arrow::read_parquet(rp("data/processed/class_enrich_v0.1.parquet"))),
                   error = function(e) NULL)
    shiny::observe({
      if (!is.null(ce)) shiny::updateSelectInput(session, "divsel",
        choices = txt_sort(unique(ce$division_code)),
        selected = if ("68" %in% ce$division_code) "68" else txt_sort(unique(ce$division_code))[1]) })
    output$beforeafter <- DT::renderDT({
      shiny::validate(shiny::need(!is.null(ce), i18n("ui.enrich.run_enrich_divisions_first_or")))
      d <- ce[division_code == shiny::req(input$divsel)]
      DT::datatable(as.data.frame(d[, .(code, `before (title)` = code_title,
        `after (+ keywords)` = keywords_text, typical_descriptions = typical_descriptions_text)]),
        rownames = FALSE, options = list(pageLength = 10)) })

    # Panel C: full-target confirmation + stats + examples
    output$full_confirm <- shiny::renderUI({
      if (identical(input$target, "full")) {
        cost <- tryCatch(jsonlite::read_json(rp("runs/task06_text_enrich_cost.json")), error = function(e) NULL)
        hrs <- tryCatch(cost$projection$full_valid_test$hours, error = function(e) NA)
        shiny::tagList(
          shiny::div(class = "alert alert-danger",
            i18n("help.enrich.full_cost", if (is.null(hrs) || is.na(hrs)) "?" else hrs)),
          shiny::checkboxInput(session$ns("confirm_full"), i18n("ui.enrich.i_understand_the_cost_enrich"), FALSE))
      } })
    tstats <- tryCatch(jsonlite::read_json(rp("runs/task06_text_enrich_cost.json"), simplifyVector = TRUE),
                       error = function(e) NULL)
    output$textstats <- shiny::renderTable({ s <- tstats
      shiny::validate(shiny::need(!is.null(s), i18n("ui.enrich.text_enrichment_not_run_yet")))
      total <- (s$calls_fresh %||% 0) + (s$calls_from_cache %||% 0)
      data.frame(metric = c(i18n("ui.enrich.unique_texts"),i18n("ui.enrich.calls_made_fresh"),i18n("ui.enrich.cache_hits"),i18n("ui.enrich.cache_hit_rate"),
                            i18n("ui.enrich.tokens_total"),i18n("ui.enrich.seconds_per_record"),i18n("ui.enrich.invalid_json_failures")),
        value = c(s$unique_texts, s$calls_fresh, s$calls_from_cache,
                  sprintf("%.1f%%", 100 * (s$calls_from_cache %||% 0) / max(total, 1)),
                  format(s$tokens_total, big.mark = ","), s$seconds_per_record, s$invalid_json)) })
    tex <- tryCatch(as.data.table(arrow::read_parquet(rp("data/processed/doc_enrich_v0.3_subsample.parquet"))),
                    error = function(e) NULL)
    output$textexamples <- DT::renderDT({
      shiny::validate(shiny::need(!is.null(tex), i18n("ui.enrich.text_enrichment_artefact_not_built")))
      set.seed(1); d <- tex[sample(.N, min(20, .N))]
      DT::datatable(as.data.frame(d[, .(orgnr, main_activity, keywords_text, normalised_text)]),
                    rownames = FALSE, options = list(pageLength = 10)) })

    # this GUI run's own stats (read from the run folder's llm_stats.json when it finishes)
    runstats <- shiny::reactiveVal(NULL); rundir <- shiny::reactiveVal(NA_character_)
    output$runstats <- shiny::renderTable({ s <- runstats()
      if (is.null(s)) return(data.frame(metric = i18n("ui.enrich.no_gui_run_yet"), value = "")[0, ])
      total <- (s$calls_fresh %||% s$n_calls_made %||% 0) + (s$calls_from_cache %||% s$n_from_cache %||% 0)
      fresh <- s$calls_fresh %||% s$n_calls_made %||% 0; cache <- s$calls_from_cache %||% s$n_from_cache %||% 0
      data.frame(metric = c(i18n("ui.enrich.calls_made_fresh"), i18n("ui.enrich.cache_hits"), i18n("ui.enrich.cache_hit_rate"), i18n("ui.enrich.wall_min")),
        value = c(fresh, cache, sprintf("%.1f%%", 100 * cache / max(total, 1)), s$wall_minutes %||% NA)) })
    # same this-run stats shown in the Run log tab, so BOTH enrich actions give feedback (B2)
    output$runstats_log <- shiny::renderTable({ s <- runstats()
      if (is.null(s)) return(data.frame(metric = i18n("ui.enrich.no_run_yet"), value = "")[0, ])
      total <- (s$calls_fresh %||% s$n_calls_made %||% 0) + (s$calls_from_cache %||% s$n_from_cache %||% 0)
      data.frame(metric = c(i18n("ui.enrich.calls_made_fresh"), i18n("ui.enrich.cache_hits"), i18n("ui.enrich.cache_hit_rate"), i18n("ui.enrich.invalid_json"), i18n("ui.enrich.wall_min")),
        value = c(s$calls_fresh %||% s$n_calls_made %||% 0, s$calls_from_cache %||% s$n_from_cache %||% 0,
                  sprintf("%.1f%%", 100 * (s$calls_from_cache %||% s$n_from_cache %||% 0) / max(total, 1)),
                  s$invalid_json %||% s$n_invalid_json %||% 0, s$wall_minutes %||% NA)) })

    # ---- both enrich actions go through the ONE job manager ----
    last_action <- shiny::reactiveVal(""); notified_dir <- shiny::reactiveVal("")
    shiny::observe({ b <- !is.null(job) && job_busy(job)
      shinyjs::toggleState("run_classes", condition = !b); shinyjs::toggleState("run_texts", condition = !b) })
    launch <- function(action, prompt_version, target = "subsample", confirmed = FALSE) {
      rundir(NA_character_); runstats(NULL); last_action(action)
      ok <- tryCatch({ job_run(job, root, action = action, owner = "enrich", fn = .mod_enrich_bg,
                               args = list(root = root, action = action, prompt_version = prompt_version,
                                           target = target, confirmed = confirmed)); TRUE },
                     wb_job_busy = function(e) { shiny::showNotification(conditionMessage(e), type = "warning"); FALSE })
      if (ok) shiny::showNotification(paste(i18n("ui.enrich.started"), action), type = "message", duration = 3)   # B2: start feedback
    }
    shiny::observeEvent(input$run_classes, {
      if (!length(cprompts)) { shiny::showNotification(i18n("ui.enrich.no_class_prompt_available")); return() }
      launch("enrich_classes", input$cprompt) })
    shiny::observeEvent(input$run_texts, {   # B1: pass the confirmation through to the runner
      full <- identical(input$target, "full")
      if (full && !isTRUE(input$confirm_full)) {
        shiny::showNotification(i18n("ui.enrich.confirm_the_full_test_cost"), type = "warning"); return() }
      launch("enrich_texts", input$tprompt, target = input$target, confirmed = isTRUE(input$confirm_full)) })
    # the run folder is announced on the job's output ("RUNDIR: ..."); when the job ends read its LLM stats
    shiny::observe({ job$tick
      if (is.null(job) || !identical(job$owner, "enrich")) return()
      for (ln in job$logs[["enrich"]]) if (grepl("^RUNDIR: ", ln)) rundir(sub("^RUNDIR: ", "", ln))
      if (job$state %in% c("finished", "failed", "cancelled") && !identical(notified_dir(), job$job_dir %||% "")) {
        notified_dir(job$job_dir %||% "")
        rd <- rundir(); f <- if (!is.na(rd)) file.path(rd, "llm_stats.json") else NA
        if (!is.na(f) && file.exists(f) && is.null(runstats()))
          runstats(tryCatch(jsonlite::read_json(f, simplifyVector = TRUE), error = function(e) NULL))
        s <- runstats() %||% list()      # B2: end feedback + stats even when all-cache
        cache <- s$calls_from_cache %||% s$n_from_cache %||% 0
        fresh <- s$calls_fresh %||% s$n_calls_made %||% 0
        inv   <- s$invalid_json %||% s$n_invalid_json %||% 0
        shiny::showNotification(i18n("ui.enrich.done_s_s_cache_s",
          last_action(), cache, fresh, inv), type = "message", duration = 8) } })
    output$log <- shiny::renderText({ job$tick; paste(job$logs[["enrich"]], collapse = "\n") })
    shiny::observeEvent(input$cancel, {
      if (is.null(job) || !job_busy(job)) { shiny::showNotification(i18n("ui.enrich.nothing_running")); return() }
      job_cancel(job, root) })
  })
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
