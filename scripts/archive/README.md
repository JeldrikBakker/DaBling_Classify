# scripts/archive/ — one-off scripts that still run (task 15 part B)

These scripts produced a figure, a check or an acceptance result for an earlier task. They still run from the
project root (`Rscript scripts/archive/<name>.R ...`), but no screen, gate or report calls them any more.
Scripts that no longer run were deleted (git history keeps them); both lists are in `docs/DECISIONS.md` (task 15 part B).

| Script | Why archived |
|---|---|
| `00_llm_throughput.R` | Task C probe: LLM enrichment throughput on Ollama; the decision (sequential, num_parallel = 1) is recorded. |
| `00c_concurrency.R` | Task C probe: concurrency of Ollama calls; decision recorded. |
| `00d_enrich_v02.R` | Task C: doc_enrich_v0.2 on 100 documents; v0.2 superseded by v0.3 and the text layers (task 11). |
| `04_text_enrich_validate.R` | Task 06 part A: validation of doc_enrich_v0.3 on 500 records; result in docs/results_task06.md. |
| `05_text_enrich_subsample.R` | Task 06 part B: doc_enrich_v0.3 on the evaluation subsample; superseded by the text layers (Enrich > Texts). |
| `10_report_repro_check.R` | Task P4: compares two rendered benchmark reports byte for byte; done once for the performance work. |
| `12_tie_report.R` | D-C2 impact report of score rounding and the tie-break; decision recorded. |
| `11g_synthetic_fixture.R` | Task 11 part D: synthetic examples on the fixture (cached; reruns are free). |
| `12c_llm_rater_fixture.R` | Task 12 part C: the LLM as an extra rater on the fixture (cached; reruns are free). |
| `12d_audit_validation.R` | Task 12 part D: acceptance test of the audit estimator on a full run. |
| `gen_class_enrich_examples.R` | Task 05: writes docs/task05_class_enrichment_examples.md. |
| `gen_learning_curve_fig.R` | Task 07: renders reports/figures/learning_curve.png. |
| `gen_results_task05.R` | Task 05: writes docs/results_task05.md. |
| `gen_results_task07.R` | Task 07: writes docs/results_task07.md. |
