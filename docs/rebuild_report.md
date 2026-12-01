# Rebuild report — Classification Workbench, tasks 09–15

_Task 15 part C, item 13. The rebuild turned the benchmark harness of tasks 01–08 into a five-screen workbench over one
engine (design: `docs/design/bouwplan_v2.md`, the five screen specifications and the mockup). Period: 2026-10-15
(environment move and task 08b, the preparation) to 2026-11-14. Sources: `docs/DECISIONS.md` (every decision and gate
result), the LLM cache `cache/llm/`, the lockbox log `runs/lockbox_access.jsonl` and the results notes. No number in this
report is estimated; where a source does not hold a figure, the report says so._

---

## 1. What was built, per task

| Task | Parts | What was built |
|---|---|---|
| **08b** (preparation) | A–E, closing | Locale independence of all text handling (D-C4); a Unicode-safe text key (D-C3); scores rounded once to 12 significant digits with a code tie-break (D-C2); the harness reads and never writes canonical data (D-C5); the regression gates `scripts/11_regression_gate.R` (D-C1); the M3 reference replaced by a deterministic `thread = 1` run, with the re-referencing rule |
| **09** | A, B, C | The shell (header, stepper, status card, Previous / Next), the one app-wide job manager (status, cancel, `ABORTED`, pid file), i18n en / nl / de as a user setting, the provider layer (Ollama native `/api/chat`; OpenAI-compatible only under the per-project external policy), the Settings screen |
| **10** | A–D | Screen 1: out-of-core intake and column roles; **the unit of work = the unique text with a weight** (D-D1–D-D6; weighted metrics equal full-data metrics, tested); the classification block and extra descriptions; the health check and Setup with sealed split versions (`01c_health_setup.R --reproduce` byte-identical for Norway and ESCO) |
| **11** | A, B, C, C2, D | Screen 2: the layer framework (provenance, version, cost record, inspection, the seen lock); new layers (data terms, embeddings, notes split, LLM excluded, titles top); overlap control; graded weights (class-level IDF, relatedness); the Texts tab (cleaning steps, compound splitting, text layers, synthetic examples) |
| **12** | A–D | Screen 3: batches with purposes and sampling designs (inclusion probabilities), the coding card with label provenance and pools, label quality (agreement, the LLM as extra rater), the iteration loop (audit estimate, rounds, threshold checks); out-of-fold scores (`12a_crossfit.R`) |
| **13** | 0, 0b, 0c, A, B, B2, C1–C3d, D1–D4 | Screen 4: non-classes out of the embeddings, ESCO LLM layers v0.3, the neighbour map; the design grammar with parser and declarations; new blocks (BM25, kNN, register, vote / RRF / stack / rerank / ensemble_select, tie-breaker, prior_adjust); RAG (offline, then on the fixture and on Norway dev); running designs, automatic search on dev, user methods (plugins), the Design tab |
| **14** | 0, A, B, C | Screen 5: the table (dev; promoted rows dev → test), promotion through the harness, drill-down, routing with per-class thresholds, aggregate shares, curves, the design report (HTML / PDF via Typst / Word), the research bundle, the OpenML-style export, the multi-project block |
| **14b** | A, B | The production export (`predict_new()`, artefacts, thresholds, its own `renv.lock`, a Dockerfile; built from the blocks' declarations) with validation in a clean session (Norway fastText and ESCO logreg: codes, ranks, scores and routes identical); the screen-5 button |
| **15** | A, A2, B, C | GUI = script parity per screen (byte-identical after one documented volatile list); fixture v2; ESCO through all screens by script; the unlabelled population path (one predict function shared by the export and the workbench); clean-up (Legacy removed, scripts archived, every screen under 3 s on Norway, NL / DE complete, the executor split per block family); this documentation |

## 2. Gate history

The gate runner writes no log of its own; its results are recorded per part in `docs/DECISIONS.md`. The table lists the
gates that closed a task or a part that touched the engine (the quick-gate-only parts in between are in DECISIONS). The
check count grew with the gates: 70 checks (M0a, M1_stem, M2a_full, M0b, M3) until task 10; the ladder gate (128 checks,
the eight label-free rungs) in task 11 part A; **166 checks** (M0a, M0b, M3 and the eight rungs) from task 11 part D;
from task 13 part D1 the full gate also runs **through the design path** (every gate method as a design row).

| When | Part | Gate | Result |
|---|---|---|---|
| 2026-10-16 | 08b closing | full gate (after re-referencing M3) | 70 / 70 passed; M0b 96 of 10,000 top-1 codes differ (0.96 %, platform); M3 identical |
| 2026-10 | 09 closing | full gate | 70 checks, 0 failed |
| 2026-10 | 10 part B | full gate | 70 checks, 0 failed |
| 2026-10 | 11 part A | ladder gate | 128 checks, 0 failed |
| 2026-10 | 11 part D (end of task 11) | full gate + ESCO + parity | 166 checks, 0 failed; ESCO M2a_full refused by the layer lock (ESCO LLM layers discarded, as decided) |
| 2026-11-02 | 12 part D (end of task 12) | full gate + suite + parity | 166 / 0; suite 3,481, 0 failed |
| 2026-11-04 | 13 part 0 | full gate + ESCO | 166 / 0 |
| 2026-11 | 13 part 0c | suite | 1 failure + 1 error — `test-layers.R` regression runs on a changed `titles.nb`, refused as intended by the new rule; the test now runs them as promotions |
| 2026-11-11 | 13 part D1, first attempt | full gate (design path) | **did not complete**: the disk filled up (22 kept fastText models, 21.7 GB); not a code failure. Reviewer: models deleted; v2 rule 9 |
| 2026-11-11 | 13 part D1 | full gate (design path) + ESCO | 166 / 0 — the deliverable preset reproduces the committed figures as design rows |
| 2026-11-12 | 13 part D4 (end of task 13) | full gate (design path) + ESCO + parity | 166 / 0 |
| 2026-11 | 14 part C (end of task 14) | full gate (design path) + ESCO + parity | 166 / 0 (after a container restart killed the first attempt) |
| 2026-11-13 | 14b part B | full gate + ESCO + parity | 166 / 0; suite 5,184, 0 failed |
| 2026-11-13 | 15 part A2 | full gate + ESCO + parity | 166 / 0; suite 5,316, 0 failed; parity 71 / 0 |
| 2026-11-13 | 15 part B | quick + full gate + ESCO + parity | 48 / 0 and 166 / 0 (with the executor split); suite 5,262 with 1 error (a leftover Legacy test, removed) |
| 2026-11-14 | 15 part C | suite on the merged commit; full gate + ESCO + parity | suite 5,261, 0 failed, 0 errors; 166 / 0; parity 59 / 0 (§2.1) |

**ESCO parity** (`config/esco_isco.yml`, `--regression`, weighted accuracy): M0a 0.0918, M1_stem_maxcode 0.3509,
M2a_kw_maxcode 0.3887, M2a_full_maxcode 0.4224, M0b 0.6100 — unchanged at every end-of-task gate since the ESCO LLM
layers v0.3 (task 13 part 0); before that M2a_full was 0.3644 (layers v0.2).

**Regression runs in the lockbox log** (`scope: "regression"`; each gate run of a method writes two lines, evaluation
subsample and full valid test set): **374 runs on 19 days** between 2026-10-16 and 2026-11-13 (Norwegian and ESCO).
They are logged and not counted. Busiest days: 2026-11-13 (73 runs), 2026-11-11 (45), 2026-10-23 (43), 2026-10-22 (42).

### 2.1 Gates of part C

- Offline suite on the merged commit of part B (`ccda7921`): **5,261 expectations, 0 failed, 0 errors, 0 skipped**
  (217 warnings; 55 files, 379 tests); `test-gui-parity.R` 59 / 0.
- On the part-C head (`25920f54`, documentation only): `test-gui-parity.R` **59 / 0**; full gate through the design path
  **166 checks, 0 failed**; ESCO parity 0.0918 / 0.3509 / 0.3887 / 0.4224 / 0.6100, equal to the reference; `splits/`
  and `data/processed/` unchanged. 0 LLM calls; lockbox counter 3.

## 3. LLM totals

**From the cache (`cache/llm/`, read 2026-11-14).** Every successful call is stored once, keyed by its content; a cached
rerun adds no record. The table therefore counts **distinct calls whose answer was stored**, not attempts: a failed
call that was not cached is not in it, and a retry that succeeded counts once. Dates are the files' dates; the Ollama
records were copied in the environment move of 2026-10-15, so their dates are not their call dates (they come from tasks
01–08).

| Calls | Model / provider | Records | Prompt tokens | Completion tokens | Duration (h) | Fingerprints | Task |
|---|---|---|---|---|---|---|---|
| text enrichment (`doc_enrich` v0.1–v0.3) | qwen3:14b, Ollama | 9,389 | 4,527,670 | 1,261,921 | 4.47 | — (not recorded then) | 01, 06 |
| text enrichment with the input record stored | qwen3:14b, Ollama | 97 | 24,594 | 11,429 | 0.04 | 1 digest | 01 |
| class enrichment v0.1 / v0.2 | qwen3:14b, Ollama | 1,043 | 563,898 | 365,954 | 1.30 | 1 digest | 05 (623, Norway), 08 (417, ESCO) |
| synthetic examples (fixture) | gpt-4.1-nano, OpenAI | 8 | 1,517 | 1,107 | 0.00 | 1 | 11 D |
| class enrichment v0.3 and the LLM rater on the fixture | gpt-4o-mini, OpenAI | 482 | 279,252 | 66,735 | 0.02 | 4 | 12 C, 13 part 0 |
| classification calls with a confidence (RAG, rater) | gpt-4o-mini, OpenAI | 1,543 | 2,062,098 | 41,702 | 0.46 | 8 | 13 C2–C3d |
| **all chat calls** | | **12,562** | **7,459,029** | **1,748,848** | **6.29** | | |
| embeddings (cached texts) | text-embedding-3-small, OpenAI | 17,157 texts | not stored per text | — | — | — | 11 B, C2 |

- The 482 records of the second gpt-4o-mini group: the ESCO class enrichment v0.3 (420 calls; DECISIONS: 269,435 +
  66,140 tokens by the API) and the fixture LLM rater twice (31 + 31 calls). The cache sums match DECISIONS exactly for
  the 451 records of 2026-11-04 (420 + the rater's second run, 9,817 + 595 tokens). The 31 records of the rater's first
  run (task 12 part C, 2026-10-29) carry no token counts in the cache; DECISIONS records 10,109 + 584 tokens for them.
  Those tokens are missing from the table's sum, not zero. DECISIONS also records that the first session of the v0.3
  enrichment was stopped after 286 answers and left no log, so its invalid answers (not cached) are not measurable.
- All 1,140 Ollama records that carry a model digest have the same one
  (`bdbd181c33f2ed1b31c972991882db3cf4d192569092138a7d29e973cd9debe8`); the 9,389 older text-enrichment records carry
  none.
- **Cross-checks with DECISIONS:** the 1,543 classification calls are the RAG calls "all within the approvals" of task
  13 part C; the 8 synthetic calls and their 2,624 tokens are task 11 part D's; 623 + 417 = 1,040 of the 1,043
  class-enrichment records are task 05's and task 08's runs; the source of the other 3 records is not recorded. The embedding calls of
  task 11 part C2 are recorded in DECISIONS as 35 calls and 188,305 tokens (the API's count); the cache stores texts, not
  calls.
- **The rebuild itself (tasks 09–15)** made the OpenAI calls of the table (8 + 482 + 1,543 chat calls; the embeddings)
  and no Ollama calls (no Ollama in the container). Tasks 14, 14b and 15 made 0 calls.

## 4. Results that moved during the rebuild

All on Norway; dev figures unless test is said (v2 rule 5: explore on dev).

- **Compound splitting** (task 11 part D): a free gain (no labels, no LLM) after stemming — `M1_stem_split_maxcode`
  against `M1_stem_maxcode` on full dev (39,957 records): accuracy **+0.0294 [+0.0258, +0.0332]**, macro-F1 +0.0216
  [+0.0136, +0.0302] (`docs/results_task11.md`). Its cost (90× the stemmed rung) turned out to be the per-document
  reassembly of tokens, not the splitting; the split vocabulary became a preprocessing artefact.
- **Relatedness weights** (task 11 part C2): graded class membership of words from word and class embeddings —
  **+4.3 / +4.7 / +3.3 points** (includes T = 0.05 / keywords T = 0.05 / full T = 0.1) on dev, and the 68 → 64
  attractor weakens (902 → 518 errors on keywords). Chosen on dev; class-level IDF gave +2.4 / +1.6 / +0.35 points.
  Negative evidence (excludes subtracted) hurt at every weight (finding F1 of the instruction book).
- **prior_adjust** (task 13 part D1): `ensemble_select -> prior_adjust` top-1 0.7407, **+0.0032 [−0.0004, +0.0069]**
  against the ensemble (not significant), macro-F1 **+0.0223 [+0.0055, +0.0412]**; the predicted share of class 68
  0.263 → 0.239 (true 0.204), 64 → 68 errors 146 → 123. On fastText alone: top-1 +0.0002, macro-F1 +0.0161 [+0.0025,
  +0.0264]. A first run without renormalisation gave coverage@95 0.0001 — an artefact, fixed before any figure was used.
- **RAG** (task 13 part C): on a register with a good supervised model the LLM as the chooser makes the shortlist worse
  (fastText's candidates add +0.057, the LLM gives −0.043 of it back; within the same candidates fastText's first choice
  ≈ 0.73 against the LLM's 0.67; no RAG threshold reaches 95 % accuracy). RAG's role is the label-free route:
  M2a_full → RAG **0.632** against the label-free cosine 0.356. 1,543 calls.
- **Combiners** (task 13 part B, dev sample of 10,000): `logreg + fastText + kNN -> ensemble_select` top-1 **0.7386**,
  coverage@95 0.454, against fastText 0.7287 / 0.3675; a stack with the label-free cosine adds nothing (F5).
- **The test-set figures** of the rebuild (promotions): fastText (`thread = 1`) on Norway test, weighted: top-1 0.7214,
  macro-F1 0.5446, coverage@95 0.373 (task 14b); ESCO logreg 0.6100 (task 14b).

## 5. Open items

- The validation on the reference machine (Windows, R 4.5.3): `docs/validation_reference_machine.md` — the full gate
  (M3 at `thread = 1` across platforms has never been compared), `renv::restore()` from an export, the first Docker
  build of an export, Typst PDF on Windows, Ollama with the cache and one real call.
- The colleague tests (trunk test, coder test with two coders on a real audit batch, design test):
  `docs/trunk_test.md`; not yet held.
- The German interface table: complete, to be checked by a native speaker.
- No project has a real unlabelled population file yet (path tested on the fixture and on ESCO).
- findGlobals on composed rows: two remaining entries outside the exported rows' paths (DECISIONS, task 15 part B).
- Instruction-book items not yet acted on: a logit or Wilson-type audit interval near accuracy 1 (F3); the prompt
  question on ancillary clauses in `doc_enrich_v0.3`'s normalised text (task 11 part D).
- The instruction book itself: outline in `docs/instruction_book/`; the writing is a separate deliverable.
- **M0b's platform stability (not blocking; reviewer, task 16 part B):** a dev experiment with a stricter LiblineaR
  convergence tolerance (`epsilon`, default 0.01 for type 0) to see whether M0b becomes more stable across platforms.
  Background: M0b was re-referenced on Linux after a container rebuild (122 of 10,000 top-1 codes and 0.0016 against
  the Windows reference; same code, vocabulary, training set and C); its gate now holds within one platform and the
  difference between platforms is reported (D-C1, DECISIONS task 16 part B). The experiment runs on dev only (no
  lockbox look); a change of the default would change M0b's results and needs its own decision and re-reference.
  **Held open until the reference machine takes part** (reviewer, task 16 close): platform stability can only be
  measured with two platforms on the same setting, so the experiment runs the same `epsilon` values on dev both in a
  Linux container and on the Windows reference machine and compares the two; a run on one platform alone says nothing
  about it.
