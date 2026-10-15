# The presence of this file disables Shiny's automatic alphabetical sourcing of R/ (loadSupport).
# That auto-loading is order-blind: it would source method_fasttext.R (which calls register_method()
# at source time) before registry.R, which errors. Instead there is ONE explicit load order in
# R/load_engine.R; app.R, scripts/ and the tests all call load_engine(). Do not delete this file.
