# Task 09 — Foundations: shell, job manager, i18n, LLM connection

Read `CLAUDE.md` (v2 rules), `docs/design/bouwplan_v2.md`, `docs/design/spec_instellingen_llm.md`, and open `docs/design/workbench_mockup.html` in a browser — the header, stepper, status card, Previous/Next bar and the Settings screen are what this task builds. The five screens themselves come in tasks 10–14; in this task they are placeholders that show the stepper and status card and nothing else, **except** that the existing Benchmark and Enrichment functionality must remain reachable (temporarily under a "Legacy" entry) so that parity and the regression gates keep running.

Start with a plan: files to create or change, order, risks for the regression gates. Wait for approval. Then one part per message; status report after each part; stop.

## Part A — Shell and job manager

1. New `app.R` skeleton with: header (brand, project name, interface-language selector, settings), **stepper** (1 Data & setup · 2 Enrich · 3 Label · 4 Design & run · 5 Results & report · Settings right-aligned) with per-step status (done / current / to do / blocked) derived from the project state, **status card** on every screen (project, sets with role, total and unique records, test texts seen in train, open flags, "Test set used: n×" with its help text), and a **Previous / Next bar** at the bottom of each screen. Sub-tabs within a screen (Data | Setup, Classes | Texts, Batches | Coding) are part of the Next order (Batches → Coding → Design).
2. **Job manager** (`R/jobs.R`): one background job app-wide (callr, as now); status bar visible on every screen (action, stage, elapsed, ETA, progress); all run buttons disabled while a job runs; Cancel kills the process and writes `ABORTED`; a pid file in the run folder; on app start, detect a job from a previous session and offer wait / terminate. Every existing GUI action (enrich, benchmark, render) goes through it.
3. **Help texts**: a `?` component whose text comes from an i18n key; all current inline explanations become keys.
4. Legacy entry: the task-04 Benchmark and Enrichment modules reachable under "Legacy" until tasks 11 and 13 replace them. Parity test and ESCO regression pass through the new shell.

Stop and report.

## Part B — i18n

5. Translation tables (`inst/i18n/en.json`, `nl.json`, `de.json`): English complete; Dutch and German for the stepper, screen titles, Next/Previous, primary buttons, status card and all help texts of this task. Missing keys fall back to English and are logged once.
6. Interface language is a user setting (persisted); data language stays a project setting. A test asserts that no UI string is hard-coded outside the tables (grep for quoted UI strings in `R/mod_*.R`).

Stop and report.

## Part C — LLM connection and Settings screen

7. Provider layer (`R/llm_provider.R`): `openai` (api.openai.com, OpenAI-compatible), `ollama` (native `/api/chat` for `think:false` and JSON schema), `openai_compat` (any base URL, for SSPCloud). Same interface for chat and embeddings. Cache keyed per provider + model + prompt version + params + input (existing digest pattern). Per-call record: provider, model id, `system_fingerprint`/digest, tokens, duration.
8. API key resolution in this order: environment variable → `api_key_env` reference in the project yaml → dashboard input (session only, or OS keyring via the `keyring` package, user's choice). Never written to a project file, run folder or log; the screen shows only "key found (source)".
9. **Model picker**: list fetched live (`/v1/models` or `/api/tags`); two pickers (chat, embedding); nothing hard-coded. "Test connection" (reachability, latency, JSON-schema and seed support). "Measure throughput on 100 texts" from the active project (seconds, tokens, and for paid providers estimated cost per 1,000 texts) — stored as the project's throughput record that later screens use for "cost before the click".
10. **Project flag "data may be sent to an external provider"** (default off). When off, the provider layer refuses `openai` and any non-local `openai_compat` base URL for that project with a clear error; a test proves it.
11. Settings screen as in the mockup. Record the quantisation/fingerprint of the active model in `hardware.json` as now.

Stop and report with the status-report structure.

## Acceptance criteria

- Every screen shows stepper, status card and Previous/Next; sub-tab order matches the mockup.
- Exactly one background job can run; cancel and restart detection work (tested headless where possible; the live path is on the manual checklist).
- All runs from tasks 03–08 still reproduce through the new shell (parity test, Norwegian byte-identity, ESCO).
- No UI string outside the i18n tables; NL and DE render the stepper, titles and buttons.
- Model list is fetched, not hard-coded; external provider refused when the project flag is off; no key ever appears in any file under the project.
