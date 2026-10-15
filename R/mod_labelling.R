# R/mod_labelling.R -- "Labelling" tab. Placeholder only (phase 2): an interactive labelling /
# active-learning workflow is out of scope for deliverable 1.
labelling_ui <- function(id) {
  ns <- shiny::NS(id)
  shiny::fluidPage(
    shiny::h3("Labelling"),
    shiny::div(class = "alert alert-info",
      shiny::strong("Phase 2 placeholder."),
      shiny::p("Interactive labelling / active learning is not part of deliverable 1 (the controlled benchmark). This tab is reserved for the phase-2 human-in-the-loop workflow.")))
}
labelling_server <- function(id) {
  shiny::moduleServer(id, function(input, output, session) invisible(NULL))
}
