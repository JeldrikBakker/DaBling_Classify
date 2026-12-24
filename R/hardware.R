# R/hardware.R -- hardware/software fingerprint helpers. The Ollama model block (quantisation,
# parameter count, manifest digest) is captured via `ollama show` + /api/tags so every run records
# exactly which model produced any LLM output. Source R/llm_ollama.R first (ollama_model_digest).
# No side effects at source time.

suppressMessages({library(jsonlite)})
`%||%` <- function(a, b) if (is.null(a) || length(a) == 0L) b else a

# The CPU model and the RAM of this machine, on every platform (task 17 part A): the one place that asks for them
# (environment.json of a run, the hardware block of a design run and of the report). Linux reads /proc, Windows asks
# PowerShell (CIM), other systems ask sysctl. A field that the platform does not give is NA; never a warning.
# win, cpuinfo, meminfo and ask are arguments for the tests.
machine_info <- function(win = identical(.Platform$OS.type, "windows"), cpuinfo = "/proc/cpuinfo", meminfo = "/proc/meminfo", ask = .machine_ask) {
  num <- function(x) { v <- suppressWarnings(as.numeric(gsub("[^0-9]", "", x))); if (length(v) == 1L && !is.na(v)) v else NA_real_ }
  ln <- function(f, key) { l <- if (file.exists(f)) tryCatch(readLines(f, warn = FALSE), error = function(e) character()) else character(); grep(paste0("^", key), l, value = TRUE)[1] }
  if (win) {
    cim <- function(cls, prop) ask("powershell", c("-NoProfile", "-Command", sprintf("(Get-CimInstance %s).%s", cls, prop)))
    cpu <- cim("Win32_Processor", "Name"); if (is.na(cpu)) cpu <- Sys.getenv("PROCESSOR_IDENTIFIER", NA_character_)
    return(list(cpu = cpu, ram_gb = round(num(cim("Win32_ComputerSystem", "TotalPhysicalMemory")) / 1024^3, 1)))
  }
  cpu <- trimws(sub("^[^:]*:", "", ln(cpuinfo, "model name"))); if (is.na(cpu) || !nzchar(cpu)) cpu <- ask("sysctl", c("-n", "machdep.cpu.brand_string"))
  ram <- num(ln(meminfo, "MemTotal")) / 1024^2; if (is.na(ram)) ram <- num(ask("sysctl", c("-n", "hw.memsize"))) / 1024^3
  list(cpu = cpu, ram_gb = round(ram, 1))
}
# the first line of a command's output; NA when the command is missing, fails or says nothing (its error text is dropped)
.machine_ask <- function(cmd, args) {
  if (!nzchar(Sys.which(cmd))) return(NA_character_)
  o <- tryCatch(suppressWarnings(system2(cmd, args, stdout = TRUE, stderr = FALSE)), error = function(e) character())
  if (!is.null(attr(o, "status"))) return(NA_character_)
  o <- trimws(o[nzchar(trimws(o))]); if (length(o)) o[1] else NA_character_
}

# Parse a value out of `ollama show <model>` (indented "key   value" lines). Robust to Ollama
# being down (returns NA fields).
ollama_model_info <- function(model = "qwen3:14b", api_base = "http://localhost:11434") {
  show <- tryCatch(system2("ollama", c("show", model), stdout = TRUE, stderr = FALSE),
                   error = function(e) character())
  g <- function(key) {
    ln <- grep(paste0("^\\s*", key, "\\b"), show, ignore.case = TRUE, value = TRUE)
    ln <- ln[grepl("\\S\\s{2,}\\S", ln)]              # only "key  <value>" lines, not headers
    if (!length(ln)) return(NA_character_)
    trimws(sub(paste0("^\\s*", key, "\\s+"), "", ln[1], ignore.case = TRUE))
  }
  digest <- tryCatch(ollama_model_digest(model, api_base), error = function(e) NA_character_)
  list(model = model, architecture = g("architecture"), parameters = g("parameters"),
       quantization = g("quantization"), context_length = g("context length"),
       manifest_digest = digest %||% NA_character_)
}

# Refresh the `ollama_model` block in runs/hardware.json (preserving the rest); write it back.
# Called at the start of every harness run so the model fingerprint is always current.
ensure_hardware_fingerprint <- function(path, model = "qwen3:14b",
                                        api_base = "http://localhost:11434", provider = "ollama") {
  hw <- if (file.exists(path)) tryCatch(read_json(path, simplifyVector = TRUE),
                                        error = function(e) list()) else list()
  # the Ollama quantisation/digest block only for a local Ollama as before; other providers report their fingerprint per call
  if (identical(provider, "ollama")) hw$ollama_model <- ollama_model_info(model, api_base)
  host <- tryCatch(httr2::url_parse(api_base)$hostname %||% "", error = function(e) "")
  hw$llm_provider <- list(provider = provider, model = model, endpoint_host = host,
                          external = identical(provider, "openai") || !llm_is_local(api_base),
                          note = if (identical(provider, "ollama")) "model digest: see ollama_model" else "hosted/remote model: exact repetition is not guaranteed; the cache is the only guarantee; per-call fingerprints are in the call records")
  dir.create(dirname(path), showWarnings = FALSE, recursive = TRUE)
  tmp <- paste0(path, ".tmp")
  write_json(hw, tmp, auto_unbox = TRUE, pretty = TRUE, null = "null")
  file.rename(tmp, path)
  invisible(hw)
}
