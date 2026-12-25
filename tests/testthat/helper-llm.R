# helper (auto-sourced by testthat): a fake LLM server on this machine for background jobs, which cannot take a fake chat
# function (task 17 part D). It answers Ollama's /api/chat and the OpenAI path /v1/chat/completions, writes every request to
# requests.jsonl (path, model, the code or "-", key) and never calls anything. What it answers can be changed while it
# runs: the file mode.txt holds "ok", "http" (every call fails), "http_after:<n>" or "invalid:<code>".
fake_llm <- function(env = parent.frame()) {
  d <- tempfile("llm"); dir.create(d); port <- app_port(); writeLines("ok", file.path(d, "mode.txt")); file.create(file.path(d, "requests.jsonl"))
  writeLines(c(sprintf("d <- %s; port <- %d", deparse(normalizePath(d, "/")), port), '
    n <- 0L; J <- function(x) as.character(jsonlite::toJSON(x, auto_unbox = TRUE, null = "null"))
    app <- list(call = function(req) { b <- jsonlite::fromJSON(rawToChar(req$rook.input$read()), simplifyVector = FALSE); n <<- n + 1L
      u <- b$messages[[2]]$content; oa <- grepl("completions", req$PATH_INFO); sc <- if (oa) b$response_format$json_schema$schema else b$format; Encoding(u) <- "UTF-8"
      code <- if (grepl("^Code: ", u)) sub("^Code: (\\\\S+).*", "\\\\1", strsplit(u, "\\n")[[1]][1]) else "-"; mode <- readLines(file.path(d, "mode.txt"), warn = FALSE)[1]
      cat(J(list(path = req$PATH_INFO, model = b$model, code = code, num_ctx = b$options$num_ctx, key = req$HTTP_AUTHORIZATION)), "\\n", file = file.path(d, "requests.jsonl"), append = TRUE, sep = "")
      js <- function(status, x) list(status = status, headers = list("Content-Type" = "application/json"), body = J(x))
      if (mode == "http" || (startsWith(mode, "http_after:") && n > as.integer(sub("http_after:", "", mode)))) return(js(500L, list(error = "the fake server fails")))
      p <- sc$properties; ex <- p$excluded$items
      a <- if (!is.null(p$keywords)) { nb <- unlist(if (is.null(ex$enum)) ex$properties$code$enum else ex$enum)[1]
             list(keywords = list(paste("word", code), "second term"), typical_descriptions = list("We make things.", "We sell things.", "We repair things."),
                  excluded = if (identical(mode, paste0("invalid:", code))) list("ZZZZ") else if (is.null(ex$enum)) list(list(text = "something else", code = nb)) else list(nb)) }
           else list(code = unlist(p$code$enum)[1], reason = "because")
      txt <- J(a)
      if (oa) js(200L, list(model = b$model, system_fingerprint = "fp_fake", choices = list(list(finish_reason = "stop", message = list(content = txt))), usage = list(prompt_tokens = 100L, completion_tokens = 40L)))
      else js(200L, list(model = b$model, message = list(content = txt), prompt_eval_count = 100L, eval_count = 40L, total_duration = 1e7)) })
    s <- httpuv::startServer("127.0.0.1", port, app); repeat httpuv::service(200)'), file.path(d, "server.R"))
  p <- processx::process$new(file.path(R.home("bin"), "Rscript"), c("--vanilla", file.path(d, "server.R")), stdout = file.path(d, "log"), stderr = "2>&1", cleanup = TRUE,
                             env = c("current", R_LIBS = paste(.libPaths(), collapse = .Platform$path.sep)))
  withr::defer(if (p$is_alive()) p$kill(), envir = env); t0 <- Sys.time()
  up <- function() suppressWarnings(tryCatch({ k <- socketConnection("127.0.0.1", port, open = "r+", timeout = 2); close(k); TRUE }, error = function(e) FALSE))
  while (!up() && p$is_alive() && difftime(Sys.time(), t0, units = "secs") < 60) Sys.sleep(0.2)
  if (!up()) stop("the fake LLM server did not start: ", paste(readLines(file.path(d, "log"), warn = FALSE), collapse = " | "))
  list(url = sprintf("http://127.0.0.1:%d", port), dir = d, mode = function(m) writeLines(m, file.path(d, "mode.txt")),
       requests = function() { x <- readLines(file.path(d, "requests.jsonl"), warn = FALSE)
         data.table::rbindlist(c(list(data.table::data.table(path = character(), model = character(), code = character())), lapply(x, function(z) Filter(Negate(is.null), jsonlite::fromJSON(z)))), fill = TRUE) })
}
