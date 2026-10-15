# R/mod_project.R -- "Project & data" tab as a DATA-INTAKE flow (task 08 part B). Existing projects
# open from the selector (as before); a new project is created by the intake wizard: choose file(s)
# -> preview 10 rows -> map columns (id, text roles, label, split, language) -> labelled? -> target
# rule -> classification source -> language + stemmer -> save as config/<name>.yml. Then profile (the
# generic profiler) and make splits (respecting a split column, else the two files). Nothing here is
# NACE/Norwegian-specific; every choice drives the project schema. The module is a thin layer over
# R/intake.R + R/gui_actions.R. No side effects at source time.

project_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::fluidPage(
    shiny::fluidRow(
      shiny::column(5,
        shiny::h4("Open an existing project"),
        shiny::selectInput(ns("config"), "Project config", choices = NULL),
        shiny::actionButton(ns("reload"), "Load / refresh"),
        shiny::hr(),
        shiny::h4("New project (data intake)"),
        shiny::textInput(ns("train_path"), "Training file (parquet/csv, path relative to project root)", ""),
        shiny::textInput(ns("test_path"), "Test file (leave blank if one file with a split column)", ""),
        shiny::textInput(ns("data_path"), "Single file (if using a split column)", ""),
        shiny::actionButton(ns("preview"), "Load preview", class = "btn-primary"),
        shiny::hr(),
        shiny::conditionalPanel(sprintf("output['%s']", ns("has_cols")),
          shiny::h5("1. Column mapping"),
          shiny::selectInput(ns("id_col"), "id column", choices = NULL),
          shiny::selectInput(ns("primary"), "primary text (required)", choices = NULL),
          shiny::selectInput(ns("secondary"), "secondary text", choices = c("(none)" = "")),
          shiny::selectInput(ns("name"), "name text", choices = c("(none)" = "")),
          shiny::selectInput(ns("split_col"), "split column", choices = c("(none)" = "")),
          shiny::selectInput(ns("language_col"), "language column", choices = c("(none)" = "")),
          shiny::h5("2. Labels"),
          shiny::checkboxInput(ns("labelled"), "the data is labelled", value = TRUE),
          shiny::conditionalPanel(sprintf("input['%s']", ns("labelled")),
            shiny::selectInput(ns("label_col"), "label column", choices = NULL),
            shiny::radioButtons(ns("target_kind"), "target rule",
              c("use as-is" = "as_is", "truncate to N chars" = "truncate"), "truncate", inline = TRUE),
            shiny::conditionalPanel(sprintf("input['%s'] == 'truncate'", ns("target_kind")),
              shiny::numericInput(ns("target_n"), "N characters", value = 2, min = 1, step = 1)),
            shiny::textInput(ns("exclude_codes"), "exclude codes (comma-separated)", "")),
          shiny::h5("3. Classification (class texts)"),
          shiny::radioButtons(ns("class_src"), "source",
            c("from the data" = "from_data", "from a file" = "file", "Klass API" = "api", "none" = "none"),
            "from_data"),
          shiny::conditionalPanel(sprintf("input['%s'] == 'from_data'", ns("class_src")),
            shiny::selectInput(ns("code_col"), "code column", choices = NULL),
            shiny::selectInput(ns("title_col"), "title column", choices = NULL)),
          shiny::conditionalPanel(sprintf("input['%s'] == 'file'", ns("class_src")),
            shiny::textInput(ns("class_file"), "class-text file (parquet/csv)", "")),
          shiny::conditionalPanel(sprintf("input['%s'] == 'api'", ns("class_src")),
            shiny::textInput(ns("klass_id"), "Klass id", ""), shiny::textInput(ns("klass_version"), "version", ""),
            shiny::textInput(ns("klass_language"), "language", "")),
          shiny::h5("4. Language"),
          shiny::textInput(ns("language_code"), "language code (quoted ISO, e.g. en, nb)", "en"),
          shiny::textInput(ns("stemmer"), "Snowball stemmer (blank = none)", "english"),
          shiny::textInput(ns("stopwords"), "stopwords language", "en"),
          shiny::textInput(ns("prompt_language"), "prompt language name", "English"),
          shiny::h5("5. Save"),
          shiny::textInput(ns("proj_name"), "project name (file config/<name>.yml)", ""),
          shiny::actionButton(ns("save"), "Save project config", class = "btn-success"),
          shiny::hr(),
          shiny::actionButton(ns("profile"), "Profile dataset"),
          shiny::actionButton(ns("splits"), "Make splits", class = "btn-warning"))),
      shiny::column(7,
        shiny::h4("Preview (first 10 rows)"), DT::DTOutput(ns("preview_tbl")),
        shiny::h4("Log"), shiny::verbatimTextOutput(ns("log")),
        shiny::h4("Profile"), shiny::verbatimTextOutput(ns("profile_out")),
        shiny::h4("Loaded project"), shiny::tableOutput(ns("paths")),
        shiny::verbatimTextOutput(ns("valid")))))
}

project_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL) {
  shiny::moduleServer(id, function(input, output, session) {
    set_active <- function(cfg) if (!is.null(active_cfg) && !is.null(cfg)) { cfg$.root <- root; active_cfg(cfg) }
    ns <- session$ns
    logbuf <- shiny::reactiveVal(character())
    say <- function(...) logbuf(c(logbuf(), paste0(...)))
    output$log <- shiny::renderText(paste(logbuf(), collapse = "\n"))

    # ---- existing project selector (open as before) ----
    cfgs <- list.files(file.path(root, "config"), pattern = "\\.ya?ml$")
    cfgs <- setdiff(cfgs, "schema.yml")
    nonex <- setdiff(cfgs, "example.yml")
    default_cfg <- if ("norway_nace.yml" %in% cfgs) "norway_nace.yml"
                   else if (length(nonex)) nonex[1] else if (length(cfgs)) cfgs[1] else NULL
    shiny::updateSelectInput(session, "config", choices = cfgs, selected = default_cfg)
    proj <- shiny::reactiveVal(NULL)
    load_proj <- function() { cn <- shiny::req(input$config)
      tryCatch({ p <- gui_load_project(config_name = cn, root = root); proj(p); set_active(p$cfg)
                 say("loaded project: ", cn) },
               error = function(e) { proj(NULL); shiny::showNotification(conditionMessage(e), type = "error") }) }
    shiny::observeEvent(input$config, load_proj())
    shiny::observeEvent(input$reload, load_proj())
    output$paths <- shiny::renderTable({ p <- shiny::req(proj())$paths
      data.frame(dataset = c("train", "test"), path = c(p$train, p$test),
                 rows = c(p$train_rows %||% NA, p$test_rows %||% NA)) })
    output$valid <- shiny::renderText({ p <- shiny::req(proj())
      sprintf("valid: %s | excluded: %s", paste(p$valid_divisions, collapse = ","),
              paste(p$exclude_divisions, collapse = ",")) })

    # ---- intake: preview + populate the column mappers ----
    preview <- shiny::reactiveVal(NULL)
    output$has_cols <- shiny::reactive(!is.null(preview()))
    shiny::outputOptions(output, "has_cols", suspendWhenHidden = FALSE)
    shiny::observeEvent(input$preview, {
      path <- if (nzchar(input$train_path)) input$train_path else input$data_path
      shiny::req(nzchar(path))
      fp <- file.path(root, path)
      tryCatch({
        d <- intake_read(fp, n = 10L); preview(d); cols <- names(d)
        m <- intake_infer_mapping(cols)
        none <- c("(none)" = "")
        upd <- function(inp, sel, allow_none = FALSE)
          shiny::updateSelectInput(session, inp, choices = if (allow_none) c(none, cols) else cols,
                                   selected = if (is.na(sel)) (if (allow_none) "" else cols[1]) else sel)
        upd("id_col", m$id_col); upd("primary", m$primary)
        upd("secondary", m$secondary, TRUE); upd("name", m$name, TRUE)
        upd("split_col", m$split_col, TRUE); upd("language_col", m$language_col, TRUE)
        upd("label_col", m$label_col); upd("code_col", m$label_col); upd("title_col", NA)
        say("preview loaded: ", nrow(d), " rows, ", length(cols), " columns")
      }, error = function(e) shiny::showNotification(conditionMessage(e), type = "error"))
    })
    output$preview_tbl <- DT::renderDT({ shiny::req(preview())
      DT::datatable(preview(), options = list(scrollX = TRUE, dom = "t"), rownames = FALSE) })

    # collect the intake mapping from the inputs
    mapping <- function() {
      nn <- function(x) if (is.null(x) || !nzchar(x)) NULL else x
      excl <- trimws(unlist(strsplit(input$exclude_codes %||% "", ",")))
      list(train_path = nn(input$train_path), test_path = nn(input$test_path), data_path = nn(input$data_path),
           project_key = gsub("[^A-Za-z0-9_.-]", "_", input$proj_name %||% ""),
           id_col = input$id_col, primary = input$primary, secondary = nn(input$secondary),
           name = nn(input$name), split_col = nn(input$split_col), language_col = nn(input$language_col),
           labelled = isTRUE(input$labelled), label_col = nn(input$label_col),
           target_kind = input$target_kind, target_n = input$target_n,
           exclude_codes = excl[nzchar(excl)],
           classification_source = input$class_src, code_col = nn(input$code_col),
           title_variants = if (identical(input$class_src, "from_data") && nzchar(input$title_col %||% ""))
             list(list(key = "primary", title_col = input$title_col)) else NULL,
           title_col = nn(input$title_col), class_file = nn(input$class_file),
           klass_id = nn(input$klass_id), klass_version = nn(input$klass_version), klass_language = nn(input$klass_language),
           language_code = input$language_code, stemmer = nn(input$stemmer), stopwords = input$stopwords,
           prompt_language = nn(input$prompt_language))
    }

    intake_cfg <- shiny::reactiveVal(NULL)
    shiny::observeEvent(input$save, {
      shiny::req(nzchar(input$proj_name))
      tryCatch({ res <- gui_new_project(mapping(), input$proj_name, root = root, progress = say)
                 intake_cfg(res$cfg); set_active(res$cfg)
                 shiny::updateSelectInput(session, "config",
                   choices = list.files(file.path(root, "config"), pattern = "\\.ya?ml$"))
                 shiny::showNotification(paste("Saved", basename(res$path)), type = "message") },
               error = function(e) { say("SAVE FAILED: ", conditionMessage(e))
                 shiny::showNotification(conditionMessage(e), type = "error") })
    })

    active_cfg <- function() intake_cfg() %||% tryCatch(proj()$cfg, error = function(e) NULL)
    output$profile_out <- shiny::renderText({ shiny::req(prof_txt()) })
    prof_txt <- shiny::reactiveVal(NULL)
    shiny::observeEvent(input$profile, {
      cfg <- active_cfg(); shiny::validate(shiny::need(!is.null(cfg), "save or load a project first"))
      cfg$.root <- root
      tryCatch({ P <- gui_profile_project(cfg, root = root, progress = say)$profile
                 prof_txt(paste(readLines(file.path(root, "docs",
                   sprintf("profile_%s.md", tools::file_path_sans_ext(basename(cfg$.path %||% "project")))),
                   warn = FALSE), collapse = "\n")) },
               error = function(e) { say("PROFILE FAILED: ", conditionMessage(e)); prof_txt(conditionMessage(e)) })
    })
    shiny::observeEvent(input$splits, {
      cfg <- active_cfg(); shiny::validate(shiny::need(!is.null(cfg), "save or load a project first"))
      cfg$.root <- root
      if (!is.null(job) && job_busy(job)) { shiny::showNotification("a job is running", type = "warning"); return() }
      tryCatch(gui_project_splits(cfg, root = root, progress = say),
               error = function(e) say("SPLITS FAILED: ", conditionMessage(e)))
    })
  })
}
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a
