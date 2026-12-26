# R/mod_data.R -- screen 1, sub-tab "Data" (task 10 part A): files with roles (Add file, Connect database,
# Replace, Remove), one column mapping for all files, the document text as the models will see it, and the
# labelled share. Visual contract: the Data screen of docs/design/workbench_mockup.html. Every string is an i18n key;
# every operation is an intake_*() function (R/intake.R) over the out-of-core source layer (R/sources.R).
# Changes are saved automatically to the project config (config/<name>.yml) once they validate.
# Row-level controls send one event input each ({i, v}) instead of one Shiny input per row, so removing a file
# never leaves stale inputs behind. No side effects at source time.

`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

DATA_COL_ROLE_CHOICES <- c("id", "text_primary", "text_secondary", "text_more", "name", "label",
                           "covariate_yes", "covariate_no", "time", "language", "split", "ignore")

.data_js <- function(id, i, v = "this.value") sprintf("Shiny.setInputValue('%s', {i: %s, v: %s, n: Math.random()}, {priority: 'event'})", id, i, v)
.data_jsq <- function(x) jsonlite::toJSON(x, auto_unbox = TRUE)          # a column name as a JS string literal
.data_fmt <- function(x) if (is.null(x) || is.na(x)) "—" else format(x, big.mark = ",", scientific = FALSE, trim = TRUE)
.data_short <- function(x, n = 45L) { x <- as.character(x %||% ""); x[is.na(x)] <- ""; ifelse(nchar(x) > n, paste0(substr(x, 1, n), "…"), x) }
.data_select <- function(id, i, choices, labels, selected) shiny::tags$select(onchange = .data_js(id, i, "this.value"),
  lapply(seq_along(choices), function(k) shiny::tags$option(value = choices[k], selected = if (identical(choices[k], selected)) NA else NULL, labels[k])))

# the roles table <-> the select values (covariate availability is part of the role, as in the mockup)
.data_role_value <- function(r) ifelse(r$role == "covariate", ifelse(isTRUE_v(r$cov_available), "covariate_yes", "covariate_no"), r$role)
isTRUE_v <- function(x) !is.na(x) & x
.data_roles_from_value <- function(roles, col, v) {
  r <- data.table::copy(roles); k <- which(r$column == col)
  if (v %in% c("covariate_yes", "covariate_no")) { r$role[k] <- "covariate"; r$cov_available[k] <- v == "covariate_yes"
    if (is.na(r$cov_type[k])) r$cov_type[k] <- "categorical" }
  else { r$role[k] <- v; r$cov_available[k] <- NA; r$cov_type[k] <- NA_character_ }
  r
}

# the config file this project is saved to: its own file under config/, else config/<project name>.yml
.data_config_name <- function(cfg) {
  p <- cfg$.path %||% ""
  if (nzchar(p) && identical(normalizePath(dirname(p), mustWork = FALSE), normalizePath(file.path(cfg$.root, "config"), mustWork = FALSE)))
    tools::file_path_sans_ext(basename(p)) else (cfg$project$name %||% "project")
}

data_ui <- function(id) shiny::tags$section(class = "wb-screen", id = "screen_data_data", shiny::uiOutput(shiny::NS(id)("page")))

# reload: starts a new session after another project was opened, so that no screen keeps anything of the old one
data_server <- function(id, root = getwd(), job = NULL, active_cfg = NULL, lang = function() "en", reload = function() invisible()) {
  shiny::moduleServer(id, function(input, output, session) {
    ns <- session$ns; L <- function() lang()
    st <- shiny::reactiveValues(tick = 0L, ptick = 0L, scan = NULL, saved = NULL, modal = list())
    cfg <- shiny::reactive({ st$tick; if (is.null(active_cfg)) NULL else active_cfg() })
    note <- function(key, ..., type = "message") shiny::showNotification(i18n(key, ..., lang = L()), type = type)
    fail <- function(e) shiny::showNotification(conditionMessage(e), type = "error", duration = 8)

    # scan = everything the page shows that needs the data (columns + sample, labelled share, doc-text preview);
    # recomputed only when the files or the mapping change (all out-of-core)
    rescan <- function(c) {
      if (is.null(c) || !length(intake_files(c))) { st$scan <- NULL; return(invisible()) }
      st$scan <- tryCatch(list(roles = intake_column_roles(c, root), labelled = intake_labelled(c, root),
                               preview = tryCatch(intake_doc_preview(c, root), error = function(e) NULL),
                               columns = tryCatch(intake_check_columns(c, root), error = function(e) NULL),
                               cls = .data_cls_scan(c, root)),
                          error = function(e) list(error = conditionMessage(e)))
    }
    shiny::observeEvent(cfg(), rescan(cfg()), ignoreNULL = FALSE, priority = 10)      # before the page: one build per change

    # validate + save + make it the active project config
    commit <- function(c2) {
      tryCatch({ validate_project(c2)
        p <- project_save(c2, root)
        active_cfg(load_config(path = p, root = root)); st$saved <- p; TRUE }, error = function(e) { fail(e); FALSE })
    }

    output$page <- shiny::renderUI({
      c <- cfg(); l <- L(); sc <- st$scan
      head <- shiny::tagList(shiny::h1(i18n("title.data", lang = l)), shiny::p(class = "lead", i18n("data.lead", lang = l)),
                             wb_subtabs_ui("data", "data", l, .setup_mark(c, l)), shiny::uiOutput(ns("projects")))
      if (is.null(c)) return(shiny::tagList(head, shiny::div(class = "wb-placeholder", i18n("data.no_project", lang = l))))
      fl <- intake_files(c)
      roles_lab <- setNames(vapply(SRC_ROLES, function(r) i18n(paste0("data.role.", r), lang = l), character(1)), SRC_ROLES)
      files_tbl <- shiny::tags$table(class = "wb-table",
        shiny::tags$tr(shiny::tags$th(i18n("data.th_file", lang = l)), shiny::tags$th(i18n("data.th_role", lang = l)),
                       shiny::tags$th(class = "num", i18n("data.th_rows", lang = l)), shiny::tags$th(i18n("data.th_period", lang = l)), shiny::tags$th()),
        lapply(seq_along(fl), function(i) { f <- fl[[i]]
          meta <- if (identical(f$role, "reference")) shiny::tagList(
              shiny::tags$input(type = "text", value = f$period %||% "", placeholder = i18n("data.period_ph", lang = l), onchange = .data_js(ns("file_period"), i)),
              shiny::tags$input(type = "text", value = f$code_version %||% "", placeholder = i18n("data.code_version_ph", lang = l), onchange = .data_js(ns("file_version"), i)))
            else shiny::tags$span(class = "muted", "—")
          shiny::tags$tr(shiny::tags$td(.intake_label(f), if (identical(f$kind, "sql")) shiny::tags$span(class = "muted small", i18n("data.sql_tag", lang = l))),
            shiny::tags$td(.data_select(ns("file_role"), i, SRC_ROLES, roles_lab, f$role)),
            shiny::tags$td(class = "num", .data_fmt(f$rows)), shiny::tags$td(meta),
            shiny::tags$td(shiny::tags$button(class = "ghost", onclick = .data_js(ns("file_replace"), i, "1"), i18n("data.replace", lang = l)),
                           shiny::tags$button(class = "ghost", onclick = .data_js(ns("file_remove"), i, "1"), i18n("data.remove", lang = l)))) }))
      lab <- sc$labelled
      lab_line <- if (!is.null(lab) && nrow(lab)) shiny::p(class = "small", id = ns("labelled"), i18n("data.labelled", paste(vapply(seq_len(nrow(lab)), function(k)
        i18n("data.labelled_one", lab$file[k], .data_fmt(lab$labelled[k]), .data_fmt(lab$records[k]), sprintf("%.0f%%", 100 * (lab$share[k] %||% 0)), lang = l), character(1)), collapse = " · "), lang = l))
      cols_block <- if (!is.null(sc$error)) { if (!nrow(project_missing_files(c, root))) shiny::p(class = "flag", sc$error) } else if (!is.null(sc$roles)) {
        r <- sc$roles; rl <- vapply(DATA_COL_ROLE_CHOICES, function(x) i18n(paste0("data.colrole.", x), lang = l), character(1))
        types <- c("numeric", "categorical", "date"); tl <- vapply(types, function(x) i18n(paste0("data.covtype.", x), lang = l), character(1))
        tbl <- shiny::tags$table(class = "wb-table",
          shiny::tags$tr(shiny::tags$th(i18n("data.th_column", lang = l)), shiny::tags$th(i18n("data.th_sample", lang = l)), shiny::tags$th(i18n("data.th_role", lang = l))),
          lapply(seq_len(nrow(r)), function(k) { val <- .data_role_value(r[k])
            shiny::tags$tr(shiny::tags$td(r$column[k]), shiny::tags$td(class = "muted", .data_short(r$sample[k])),
              shiny::tags$td(.data_select(ns("col_role"), .data_jsq(r$column[k]), DATA_COL_ROLE_CHOICES, rl, val),
                if (r$role[k] == "covariate") .data_select(ns("col_type"), .data_jsq(r$column[k]), types, tl, r$cov_type[k]))) }))
        tr <- c$data$text_roles; vr <- as.character(unlist(c$text$variants[[c$text$default_variant]]))
        rule <- paste(vapply(vr, function(x) i18n(paste0("data.colrole.", switch(x, primary = "text_primary", secondary = "text_secondary", name = "name", "text_more")), lang = l), character(1)), collapse = " + ")
        panel <- shiny::div(class = "wb-panel", shiny::tags$b(i18n("data.preview_title", lang = l)),
          shiny::p(class = "small muted", i18n(if (isTRUE(c$text$skip_if_identical %||% TRUE)) "data.preview_rule_skip" else "data.preview_rule", rule, lang = l)),
          if (!is.null(sc$preview)) lapply(utils::head(sc$preview$text, 10L), function(t) shiny::p(class = "wb-doc", t)),
          if (!is.null(tr$name)) shiny::p(class = "small muted", i18n("data.name_policy", lang = l)))
        miss <- sc$columns; miss <- if (!is.null(miss)) miss[ok == FALSE]
        shiny::tagList(shiny::div(class = "wb-two", tbl, panel),
          if (!is.null(miss) && nrow(miss)) shiny::p(class = "flag", i18n("data.columns_missing", paste(sprintf("%s: %s", miss$file, miss$missing), collapse = "; "), lang = l)))
      }
      shiny::tagList(head, shiny::uiOutput(ns("missing")),
        shiny::h2(i18n("data.files", lang = l), wb_help("data.files_help", l)), files_tbl, lab_line,
        shiny::div(class = "action", shiny::actionButton(ns("add"), i18n("data.add_file", lang = l)),
                   shiny::actionButton(ns("add_db"), i18n("data.connect_db", lang = l)),
                   shiny::span(class = "note", i18n("data.formats", lang = l))),
        shiny::h2(i18n("data.columns", lang = l), wb_help("data.columns_help", l)), cols_block,
        shiny::uiOutput(ns("cls")), shiny::uiOutput(ns("health")))
    })
    # ---- the projects in config/ (R/projects.R), and input files that are not on this machine ----
    plist <- wb_watch(function() { st$ptick; cfg(); project_list(root) }, every = 5000, screen = ns("page"))
    pjobs <- wb_watch(function() { if (is.null(job)) return(character()); job$tick; q <- job_queue(root); busy <- job_busy(job)
        a <- c(if (busy) job$action, q$action); pr <- c(if (busy) job$project %||% "", q$project); unique(paste0(a, ifelse(nzchar(pr), paste0(" (", pr, ")"), ""))) }, job = job, every = 2000, screen = ns("page"))
    output$projects <- shiny::renderUI(project_list_ui(plist(), basename(cfg()$.path %||% ""), pjobs(), ns, L()))
    shiny::observeEvent(input$project_open, tryCatch({ project_open(root, input$project_open$f); reload() }, error = fail))
    shiny::observeEvent(input$project_refresh, { f <- input$project_refresh$f; st$modal$refresh <- f; l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n("projects.refresh", lang = l), i18n("projects.refresh_body", paste0("config/", f), lang = l), easyClose = TRUE,
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("project_refresh_go"), i18n("projects.refresh", lang = l), class = "primary")))) })
    shiny::observeEvent(input$project_refresh_go, { shiny::removeModal(); f <- st$modal$refresh
      # a job reads the working copy when it starts: not while one of this project runs or waits
      if (!is.null(job) && ((job_busy(job) && identical(job$config, f)) || f %in% job_queue(root)$config)) return(note("projects.refresh_busy", type = "warning"))
      tryCatch({ old <- project_refresh(root, f); note("projects.refreshed", paste0("config/", old)); st$ptick <- st$ptick + 1L
        if (identical(f, basename(cfg()$.path %||% ""))) reload() }, error = fail) })
    missing <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else project_missing_files(c, root) }, every = 5000, screen = ns("page"))
    output$missing <- shiny::renderUI({ m <- missing(); l <- L(); if (is.null(m) || !nrow(m)) return(NULL)
      shiny::div(class = "wb-panel", role = "alert", shiny::tags$b(class = "flag", i18n("projects.missing", nrow(m), lang = l)),
        shiny::tags$ul(lapply(seq_len(nrow(m)), function(k) shiny::tags$li(shiny::tags$b(m$file[k]), " ", i18n("projects.missing_in", lang = l), " ", shiny::tags$code(m$folder[k])))),
        shiny::p(class = "small muted", style = "margin:0", i18n("projects.missing_then", lang = l))) })
    # the files are there after all: read them
    shiny::observeEvent(missing(), if (!is.null(st$scan$error) && !nrow(missing())) rescan(cfg()), ignoreInit = TRUE)
    output$cls <- shiny::renderUI({ c <- cfg(); if (is.null(c)) NULL else .data_cls_ui(c, st$scan$cls, ns, L(), isTRUE(st$show_all)) })
    # the health check's result follows its job in an output of its own (task 17 part C)
    health <- wb_watch(function() { c <- cfg(); if (is.null(c)) NULL else health_read(c, root) }, job = job, every = 5000, screen = ns("page"))
    output$job_outcome <- wb_job_outcome(job, "health", root, cfg, L)
    output$health <- shiny::renderUI({ c <- cfg(); health(); if (is.null(c)) NULL else wb_health_ui(c, root, ns, L()) })

    # ---- file rows: role, reference period/version, replace, remove ----
    shiny::observeEvent(input$file_role, { c <- cfg(); e <- input$file_role
      tryCatch(commit(intake_set_role(c, as.integer(e$i), e$v)), error = fail) })
    meta_set <- function(field) function() { c <- cfg(); e <- input[[paste0("file_", field)]]; fl <- intake_files(c)
      fl[[as.integer(e$i)]][[if (field == "period") "period" else "code_version"]] <- e$v; c$files <- fl
      if (!identical(fl[[as.integer(e$i)]]$role, "reference") || (nzchar(fl[[as.integer(e$i)]]$period %||% "") && nzchar(fl[[as.integer(e$i)]]$code_version %||% ""))) commit(c)
      else { active_cfg(c) } }                      # a reference file needs both fields before the config validates
    shiny::observeEvent(input$file_period, meta_set("period")())
    shiny::observeEvent(input$file_version, meta_set("version")())
    shiny::observeEvent(input$file_remove, { i <- as.integer(input$file_remove$i); f <- intake_files(cfg())[[i]]
      st$modal$remove <- i
      shiny::showModal(shiny::modalDialog(title = i18n("data.remove_title", lang = L()), i18n("data.remove_body", .intake_label(f), lang = L()), easyClose = TRUE,
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = L())), shiny::actionButton(ns("remove_go"), i18n("data.remove", lang = L()), class = "btn-danger")))) })
    shiny::observeEvent(input$remove_go, { shiny::removeModal(); c <- cfg()
      tryCatch({ c2 <- intake_remove_file(c, st$modal$remove)
        if (!length(intake_files(c2))) { active_cfg(c2); note("data.removed_last") } else commit(c2) }, error = fail) })

    # ---- add / replace a file: path on this machine or an upload, then format options ----
    file_modal <- function(mode, i = NULL) {
      st$modal$mode <- mode; st$modal$i <- i; st$modal$spec <- NULL; l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n(if (mode == "add") "data.add_file" else "data.replace_title", lang = l), easyClose = TRUE,
        shiny::textInput(ns("f_path"), i18n("data.f_path", lang = l), width = "100%", placeholder = i18n("data.f_path_ph", lang = l)),
        shiny::fileInput(ns("f_upload"), i18n("data.f_upload", lang = l), width = "100%"),
        if (mode == "add") shiny::selectInput(ns("f_role"), i18n("data.th_role", lang = l),
          choices = setNames(SRC_ROLES, vapply(SRC_ROLES, function(r) i18n(paste0("data.role.", r), lang = l), character(1)))),
        shiny::uiOutput(ns("f_opts")),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = L())), shiny::actionButton(ns("f_go"), i18n(if (mode == "add") "data.add" else "data.replace", lang = L())))))
    }
    shiny::observeEvent(input$add, file_modal("add"))
    shiny::observeEvent(input$file_replace, file_modal("replace", as.integer(input$file_replace$i)))
    f_source <- shiny::reactive({
      up <- input$f_upload
      if (!is.null(up)) { d <- file.path(root, "data", "uploads", .data_config_name(cfg() %||% list(.root = root)))
        dir.create(d, recursive = TRUE, showWarnings = FALSE); dest <- file.path(d, up$name)
        file.copy(up$datapath, dest, overwrite = TRUE)
        return(proj_rel(root, dest)) }
      p <- trimws(input$f_path %||% ""); if (nzchar(p)) p else NULL })
    output$f_opts <- shiny::renderUI({ p <- f_source(); l <- L(); if (is.null(p)) return(NULL)
      kind <- tryCatch(src_kind_from_path(p), error = function(e) e)
      if (inherits(kind, "error")) return(shiny::p(class = "flag", conditionMessage(kind)))
      full <- proj_path(root, p); if (!file.exists(full)) return(shiny::p(class = "flag", i18n("data.f_missing", p, lang = l)))
      switch(kind,
        csv = , txt = { d <- src_detect_text(full)
          shiny::div(class = "wb-inline", shiny::p(class = "small muted", i18n("data.f_detected", lang = l)),
            shiny::selectInput(ns("f_delim"), i18n("data.f_delim", lang = l), choices = c(",", ";", "\t", "|"), selected = d$delim),
            shiny::selectInput(ns("f_enc"), i18n("data.f_encoding", lang = l), choices = SRC_ENCODINGS, selected = d$encoding),
            shiny::checkboxInput(ns("f_header"), i18n("data.f_header", lang = l), d$header)) },
        xlsx = shiny::div(class = "wb-inline", shiny::selectInput(ns("f_sheet"), i18n("data.f_sheet", lang = l), choices = readxl::excel_sheets(full)),
                          shiny::p(class = "small muted", i18n("data.f_xlsx_memory", lang = l))),
        rdata = shiny::div(class = "wb-inline", shiny::selectInput(ns("f_object"), i18n("data.f_object", lang = l), choices = src_rdata_objects(full)),
                           shiny::p(class = "small muted", i18n("data.f_rds_copy", lang = l))),
        rds = shiny::p(class = "small muted", i18n("data.f_rds_copy", lang = l)),
        NULL) })
    shiny::observeEvent(input$f_go, { p <- f_source(); if (is.null(p)) return(note("data.f_none", type = "warning"))
      kind <- tryCatch(src_kind_from_path(p), error = function(e) NULL); if (is.null(kind)) return(note("data.f_none", type = "warning"))
      o <- switch(kind, csv = , txt = list(delim = input$f_delim, encoding = input$f_enc, header = isTRUE(input$f_header)),
                  xlsx = list(sheet = input$f_sheet), rdata = list(object = input$f_object), NULL)
      spec <- Filter(Negate(is.null), list(path = p, kind = kind, options = o))
      shiny::removeModal(); id <- shiny::showNotification(i18n("data.reading", lang = L()), duration = NULL)
      on.exit(shiny::removeNotification(id))
      c <- cfg() %||% list(.root = root)
      tryCatch(commit(if (identical(st$modal$mode, "add")) intake_add_file(c, c(spec, list(role = input$f_role)), root)
                      else intake_replace_file(c, st$modal$i, spec, root)), error = fail) })

    # ---- connect a database (DBI): table or query; credentials as environment-variable NAMES only ----
    shiny::observeEvent(input$add_db, { l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n("data.connect_db", lang = l), easyClose = TRUE,
        shiny::selectInput(ns("db_driver"), i18n("data.db_driver", lang = l), choices = c("duckdb", "sqlite", "odbc")),
        shiny::textInput(ns("db_where"), i18n("data.db_where", lang = l), width = "100%"),
        shiny::radioButtons(ns("db_kind"), NULL, choices = setNames(c("table", "query"), c(i18n("data.db_table", lang = l), i18n("data.db_query", lang = l))), inline = TRUE),
        shiny::textAreaInput(ns("db_what"), NULL, width = "100%", rows = 3),
        shiny::div(class = "wb-inline", shiny::textInput(ns("db_user_env"), i18n("data.db_user_env", lang = l)),
                   shiny::textInput(ns("db_pw_env"), i18n("data.db_pw_env", lang = l))),
        shiny::p(class = "small muted", i18n("data.db_secret_note", lang = l)),
        shiny::selectInput(ns("db_role"), i18n("data.th_role", lang = l), choices = setNames(SRC_ROLES, vapply(SRC_ROLES, function(r) i18n(paste0("data.role.", r), lang = l), character(1)))),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("db_go"), i18n("data.add", lang = l))))) })
    shiny::observeEvent(input$db_go, { shiny::removeModal()
      s <- list(driver = input$db_driver, user_env = input$db_user_env, password_env = input$db_pw_env)
      if (identical(input$db_driver, "odbc")) s$dsn <- input$db_where else s$dbdir <- input$db_where
      if (identical(input$db_kind, "table")) s$table <- trimws(input$db_what) else s$query <- trimws(input$db_what)
      s <- Filter(function(x) !is.null(x) && nzchar(x), s)
      c <- cfg() %||% list(.root = root)
      tryCatch(commit(intake_add_file(c, list(kind = "sql", sql = s, role = input$db_role), root)), error = fail) })

    # ---- column roles: one mapping for all files ----
    shiny::observeEvent(input$col_role, { c <- cfg(); e <- input$col_role; r <- st$scan$roles; if (is.null(r)) return()
      tryCatch(commit(intake_apply_roles(c, .data_roles_from_value(r, e$i, e$v))), error = fail) })
    shiny::observeEvent(input$col_type, { c <- cfg(); e <- input$col_type; r <- data.table::copy(st$scan$roles); if (is.null(r)) return()
      r$cov_type[r$column == e$i] <- e$v; tryCatch(commit(intake_apply_roles(c, r)), error = fail) })

    # ---- classification: source, title columns, file, Klass snapshot, description sources, show all ----
    shiny::observeEvent(input$cls_source, { c <- cfg(); c$classification$source <- input$cls_source$v
      if (identical(c$classification$source, "api") && is.null(c$classification$api)) c$classification$api <- list(provider = "klass")
      commit(c) })
    shiny::observeEvent(input$cls_title, { c <- cfg(); e <- input$cls_title; i <- as.integer(e$i)
      c$classification$from_data$title_variants[[i]]$title_col <- e$v; commit(c) })
    shiny::observeEvent(input$cls_ts, { l <- L(); ts <- cfg()$classification$from_data$title_snapshot
      shiny::showModal(shiny::modalDialog(title = i18n("data.cls_title_snapshot_set", lang = l), easyClose = TRUE,
        shiny::textInput(ns("ts_path"), i18n("data.f_path", lang = l), width = "100%", value = ts$path %||% ""),
        shiny::textInput(ns("ts_key"), i18n("data.cls_title_snapshot_key", lang = l), value = ts$key %||% (proj_default_variant_key(cfg()) %||% "")),
        shiny::p(class = "small muted", i18n("data.cls_title_snapshot_note", lang = l)),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("ts_go"), i18n("data.add", lang = l))))) })
    shiny::observeEvent(input$ts_go, { shiny::removeModal(); c <- cfg(); p <- trimws(input$ts_path %||% "")
      c$classification$from_data$title_snapshot <- if (nzchar(p)) list(path = p, key = trimws(input$ts_key)) else NULL
      commit(c) })
    shiny::observeEvent(input$cls_showall, st$show_all <- !isTRUE(st$show_all))
    shiny::observeEvent(input$cls_file, { l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n("data.cls_file_title", lang = l), easyClose = TRUE,
        shiny::textInput(ns("cf_path"), i18n("data.f_path", lang = l), width = "100%", value = cfg()$classification$file$path %||% ""),
        shiny::div(class = "wb-inline", shiny::textInput(ns("cf_code"), i18n("data.cls_code_col", lang = l), value = "code"),
                   shiny::textInput(ns("cf_title"), i18n("data.cls_title_col", lang = l), value = "title"),
                   shiny::textInput(ns("cf_parent"), i18n("data.cls_parent_col", lang = l), value = "parent")),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("cf_go"), i18n("data.add", lang = l))))) })
    shiny::observeEvent(input$cf_go, { shiny::removeModal(); c <- cfg(); key <- proj_default_variant_key(c) %||% "title"
      c$classification$source <- "file"
      c$classification$file <- list(path = trimws(input$cf_path), code_col = input$cf_code, parent_col = input$cf_parent,
                                    title_variants = list(list(key = key, title_col = input$cf_title)))
      commit(c) })
    shiny::observeEvent(input$cls_fetch, { l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n("data.cls_fetch_title", lang = l), easyClose = TRUE,
        shiny::p(i18n("data.cls_fetch_body", lang = l)),
        shiny::div(class = "wb-inline", shiny::textInput(ns("kl_version"), i18n("data.cls_klass_version", lang = l), value = cfg()$classification$api$version %||% ""),
                   shiny::textInput(ns("kl_lang"), i18n("data.cls_klass_language", lang = l), value = cfg()$classification$api$language %||% "nb")),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("kl_go"), i18n("data.cls_fetch", lang = l))))) })
    shiny::observeEvent(input$kl_go, { shiny::removeModal(); c <- cfg()
      tryCatch({ r <- classification_fetch_klass(trimws(input$kl_version), trimws(input$kl_lang), root)
        c$classification$source <- "api"
        c$classification$api <- list(provider = "klass", version = trimws(input$kl_version), language = trimws(input$kl_lang),
                                     snapshot = r$snapshot, sha256 = r$sha256, fetched = r$fetched)
        commit(c) }, error = fail) })
    shiny::observeEvent(input$desc_add, { l <- L()
      shiny::showModal(shiny::modalDialog(title = i18n("data.desc_add", lang = l), easyClose = TRUE,
        shiny::textInput(ns("d_path"), i18n("data.f_path", lang = l), width = "100%"),
        shiny::fileInput(ns("d_upload"), i18n("data.f_upload", lang = l), width = "100%"),
        shiny::selectInput(ns("d_kind"), i18n("data.desc_kind", lang = l),
          choices = setNames(DESC_KINDS, vapply(DESC_KINDS, function(k) i18n(paste0("data.desc_kind_", k), lang = l), ""))),
        shiny::p(class = "small muted", i18n("data.desc_note", lang = l)),
        footer = shiny::tagList(shiny::modalButton(i18n("data.cancel", lang = l)), shiny::actionButton(ns("d_go"), i18n("data.add", lang = l))))) })
    shiny::observeEvent(input$d_go, { shiny::removeModal(); c <- cfg(); up <- input$d_upload
      p <- if (!is.null(up)) { d <- file.path(root, "data", "uploads", .data_config_name(c)); dir.create(d, recursive = TRUE, showWarnings = FALSE)
             dest <- file.path(d, up$name); file.copy(up$datapath, dest, overwrite = TRUE); substring(dest, nchar(root) + 2L) } else trimws(input$d_path %||% "")
      if (!nzchar(p)) return(note("data.f_none", type = "warning"))
      id <- shiny::showNotification(i18n("data.reading", lang = L()), duration = NULL); on.exit(shiny::removeNotification(id))
      tryCatch(commit(description_add(c, p, input$d_kind, root)), error = fail) })
    shiny::observeEvent(input$desc_remove, { tryCatch(commit(description_remove(cfg(), as.integer(input$desc_remove$i))), error = fail) })

    # ---- data health: the check runs as the one background job; the page re-reads its result when the job ends ----
    shiny::observeEvent(input$health_run, { c <- cfg(); if (is.null(c$.path) || is.null(job)) return()
      tryCatch(job_run(job, root, action = i18n("health.job", lang = L()), owner = "health", fn = health_job,
                       args = list(root = root, cfg_path = c$.path, engine_root = .engine_root(root))),
               wb_job_busy = function(e) shiny::showNotification(conditionMessage(e), type = "warning")) })

    list(saved = shiny::reactive(st$saved))
  })
}

# ---- the classification block (task 10 part C) ------------------------------------------------------------------
.data_cls_scan <- function(c, root) {
  sk <- tryCatch(skeleton_build(c, root), error = function(e) e)
  if (inherits(sk, "error")) return(list(error = conditionMessage(sk)))
  cn <- tryCatch(classification_label_counts(c, root), error = function(e) data.table::data.table(code = character(), n = numeric(), role = character()))
  list(skel = sk, validation = classification_validate(c, sk, cn), table = classification_class_table(c, sk, cn))
}
# a class without a title of its own: how many codes it holds, and the titles of a few of them (task 17 part E, item 13)
.data_no_title <- function(n, ex, l) {
  t <- if (identical(as.integer(n), 1L)) i18n("data.cls_codes_under_one", lang = l) else i18n("data.cls_codes_under", n, lang = l)
  if (!length(ex)) return(t)
  shiny::tagList(paste(.data_short(ex, 45L), collapse = " \u00b7 "), if (n > length(ex)) " \u00b7 \u2026", " ", shiny::span(class = "small muted", sub("^\u2014 ", "", t)))
}
.data_cls_ui <- function(c, cs, ns, l, show_all) {
  src <- proj_classification_source(c)
  opt <- function(v, ...) shiny::tags$label(class = "wb-radio", shiny::tags$input(type = "radio", name = ns("cls_src"), value = v,
    checked = if (identical(src, v)) NA else NULL, onchange = .data_js(ns("cls_source"), 0, "this.value")), ...)
  cols <- tryCatch(src_with(intake_files(c)[[1]], src_columns, c$.root), error = function(e) character())
  vars <- c$classification$from_data$title_variants %||% list()
  title_sel <- lapply(seq_along(vars), function(i) shiny::tagList(.data_select(ns("cls_title"), i, cols, paste0(cols, " (", vars[[i]]$key, ")"), vars[[i]]$title_col), " "))
  src_block <- shiny::div(
    opt("from_data", i18n("data.cls_from_data", lang = l), " ", if (length(vars)) title_sel), shiny::tags$br(),
    if (identical(src, "from_data")) shiny::div(class = "small muted", {
      ts <- c$classification$from_data$title_snapshot
      if (!is.null(ts)) i18n("data.cls_title_snapshot", basename(ts$path %||% ts), ts$key %||% "", lang = l) else i18n("data.cls_title_snapshot_none", lang = l) },
      " ", shiny::tags$button(class = "ghost", onclick = .data_js(ns("cls_ts"), 0, "1"), i18n("data.cls_title_snapshot_set", lang = l))),
    opt("file", i18n("data.cls_from_file", lang = l), " ", shiny::tags$button(class = "ghost", onclick = .data_js(ns("cls_file"), 0, "1"), i18n("data.cls_upload", lang = l)),
        if (identical(src, "file")) shiny::span(class = "small muted", c$classification$file$path %||% "")), shiny::tags$br(),
    opt("api", i18n("data.cls_from_api", lang = l), " ", shiny::tags$button(class = "ghost", onclick = .data_js(ns("cls_fetch"), 0, "1"), i18n("data.cls_fetch", lang = l)),
        if (identical(src, "api") && !is.null(c$classification$api$snapshot)) shiny::span(class = "small muted", i18n("data.cls_snapshot", basename(c$classification$api$snapshot), substr(c$classification$api$sha256 %||% "", 1, 10), lang = l))), shiny::tags$br(),
    opt("none", i18n("data.cls_none", lang = l)))
  status <- if (!is.null(cs$error)) shiny::p(class = "flag", cs$error) else if (!is.null(cs$skel)) {
    lv <- cs$skel$levels; v <- cs$validation
    lv_txt <- if (nrow(lv)) paste(sprintf("%s (%s)", lv$name, format(lv$n, big.mark = ",", trim = TRUE)), collapse = " \u00b7 ") else i18n("data.cls_no_levels", lang = l)
    chk <- if (!isTRUE(v$checked)) i18n("data.cls_not_checked", lang = l) else paste(c(
      if (nrow(v$unknown)) i18n("data.cls_unknown", nrow(v$unknown), paste(utils::head(sprintf("%s (%s)", v$unknown$code, format(v$unknown$n, big.mark = ",")), 5), collapse = ", "), lang = l)
      else i18n("data.cls_all_exist", lang = l),
      if (length(v$no_title)) i18n("data.cls_no_title", length(v$no_title), lang = l),
      if (isTRUE(v$level_mix)) i18n("data.cls_level_mix", paste(sprintf("%s: %s", v$label_levels$level, v$label_levels$N), collapse = ", "), lang = l),
      if (nrow(v$not_a_class)) i18n("data.cls_not_a_class", paste(v$not_a_class$code, collapse = ", "), lang = l)), collapse = " ")
    shiny::p(class = "small", id = ns("cls_status"), i18n("data.cls_levels", lv_txt, lang = l), " ", chk)
  }
  ds <- c$classification$descriptions %||% list()
  desc_tbl <- shiny::tags$table(class = "wb-table",
    shiny::tags$tr(shiny::tags$th(i18n("data.th_file", lang = l)), shiny::tags$th(i18n("data.desc_kind", lang = l)), shiny::tags$th(i18n("data.desc_coverage", lang = l)), shiny::tags$th()),
    lapply(seq_along(ds), function(i) { d <- ds[[i]]; cv <- d$coverage
      bl <- cv$best_level
      shiny::tags$tr(shiny::tags$td(basename(d$path)), shiny::tags$td(i18n(paste0("data.desc_kind_", d$kind), lang = l)),
        shiny::tags$td(if (!is.null(bl)) i18n("data.desc_cov_level", .data_fmt(bl$covered), .data_fmt(bl$total), bl$name, lang = l)
                       else i18n("data.desc_cov", .data_fmt(cv$covered), .data_fmt(cv$total), lang = l)),
        shiny::tags$td(shiny::tags$button(class = "ghost", onclick = .data_js(ns("desc_remove"), i, "1"), i18n("data.remove", lang = l)))) }))
  tb <- cs$table
  class_tbl <- if (!is.null(tb) && nrow(tb)) {
    show <- if (show_all) tb else utils::head(tb, 5L)
    excl <- unique(c(unlist(c$labels$exclude_codes), unlist(c$eval$exclude_divisions)))
    lvname <- if (!is.null(cs$skel) && nrow(cs$skel$levels)) cs$skel$levels$name[1] else ""
    shiny::tags$table(class = "wb-table",
      shiny::tags$tr(shiny::tags$th(i18n("data.th_code", lang = l)), shiny::tags$th(i18n("data.th_title", lang = l)), shiny::tags$th(class = "num", i18n("data.th_records", lang = l))),
      lapply(seq_len(nrow(show)), function(k) shiny::tags$tr(shiny::tags$td(show$code[k]),
        shiny::tags$td({ t <- show$title[k]; t <- if (is.na(t) || !nzchar(t)) .data_no_title(show$n_codes[k], show$examples[[k]], l) else t
          if (show$code[k] %in% excl) shiny::span(class = "muted", if (is.character(t)) i18n("data.cls_not_a_class_tag", t, lang = l) else shiny::tagList(t, i18n("data.cls_not_a_class_tag", "", lang = l))) else t }),
        shiny::tags$td(class = "num", .data_fmt(show$records[k])))),
      shiny::tags$tr(shiny::tags$td(colspan = 3, class = "muted", i18n("data.cls_count", .data_fmt(nrow(tb)), lvname, lang = l), " \u00b7 ",
        shiny::tags$a(href = "#", onclick = paste0(.data_js(ns("cls_showall"), 0, "1"), "; return false;"), i18n(if (show_all) "data.cls_show_less" else "data.cls_show_all", lang = l)))))
  }
  shiny::tagList(shiny::h2(i18n("data.classification", lang = l), wb_help("data.classification_help", l)),
    shiny::div(class = "wb-two",
      shiny::div(src_block, status,
        shiny::h2(i18n("data.descriptions", lang = l), wb_help("data.descriptions_help", l)), desc_tbl,
        shiny::div(class = "action", shiny::actionButton(ns("desc_add"), i18n("data.desc_add", lang = l)))),
      class_tbl))
}

# ---- the data-health block (task 10 part D): button + the flag list of the stored result ----------------------------
.health_fmt <- function(x) if (is.numeric(x)) format(x, big.mark = ",", scientific = FALSE, trim = TRUE) else as.character(x)
wb_health_flag_ui <- function(f, l) {
  # an example that occurs once is no example of a duplicate (task 17 part E, item 17)
  if (identical(f$key, "health.duplicates") && isTRUE(suppressWarnings(as.numeric(f$params[[3]])) <= 1)) f$key <- "health.duplicates_none"
  pr <- lapply(f$params, .health_fmt)               # a text may use only some of the parameters (positional %n$s)
  tx <- function(key) suppressWarnings(do.call(i18n, c(list(key), pr, list(lang = l))))
  shiny::tags$li(shiny::tags$span(class = paste("f", f$level)), tx(f$key), shiny::tags$small(tx(paste0(f$key, "_why"))))
}
wb_health_ui <- function(c, root, ns, l, busy = FALSE) {
  h <- tryCatch(health_read(c, root), error = function(e) NULL)
  shiny::tagList(shiny::h2(i18n("health.title", lang = l)),
    shiny::div(class = "action", shiny::tags$button(id = ns("health_run"), class = "btn btn-default action-button primary", disabled = if (busy) NA else NULL,
                                                    i18n("health.run", lang = l)),
               shiny::span(class = "note", if (is.null(h)) i18n("health.note", lang = l) else i18n("health.done", h$created, lang = l))),
    shiny::uiOutput(ns("job_outcome")),
    if (!is.null(h)) shiny::tags$ul(class = "wb-flags", id = ns("flags"), lapply(h$flags, wb_health_flag_ui, l = l)))
}
