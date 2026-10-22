# Task 11 — Screen 2: Enrich (layers, overlap control, Texts tab)

Read `CLAUDE.md`, `docs/design/spec_scherm2_verrijken.md` including its trunk-test changes, and the Classes and Texts tabs in `docs/design/workbench_mockup.html`. Everything this screen makes is a **layer**: a versioned artefact with provenance, cost record and inspection, switched on per run. The Norwegian ladder of task 05 (titles → per code → stemming → notes includes → LLM keywords → full) must come out as layer combinations, byte-identical to the reference. Branch per part; quick gate after each engine part; full gate, ESCO and parity at the end.

**Token budget for this task:** 0 LLM chat calls on Norwegian or ESCO texts (all class-side enrichment is in the cache). Allowed with your explicit approval per call batch: embeddings of class texts (≤ 1,500 calls) and a synthetic-example generation on the fixture only (≤ 30 calls). Every batch is announced with a token estimate first.

Start with a plan; wait for approval; one part per message.

## Part A — Layer framework

1. **Layer object** (`R/layers.R`): `id`, `kind` (titles / notes_includes / notes_excludes / data_terms / llm_keywords / embeddings / human / synthetic), `source` (file, API snapshot, prompt version + model digest, user + date), `version`, `cost` (calls, tokens, seconds, cache share), `inspection` (checks run, examples, `seen_by`, `seen_at`), `weight`, `declares` (rule 8). Stored under `data/processed/<project>/layers/<id>_v<n>/` with a manifest; never overwritten; a change is a new version.
2. **Class-text builder** takes a list of (layer, weight) and a representation (`one_vector` per class or `max_over_codes`) and produces the class texts the methods consume. The existing M1/M2a rungs are re-expressed as layer sets: `titles`; `titles+stem`; `titles+notes_includes`; `titles+notes_includes+llm_keywords+typical_descriptions`. **Gate:** each reproduces its task-05 reference byte-identically.
3. **"Seen" lock:** a layer whose inspection has not been marked seen cannot be selected in a run; the picker shows why.
4. Classes tab (`R/mod_classes.R`): the class table (records, units, description length and layers per class, a "needs" hint: cleaning for large classes, enrichment or synthetic for small), the layer table with on/off, Apply layers as a job, and the inspection panel per layer (twenty before/after examples, the automated checks from the spec, cost record).

Stop and report. Quick gate.

## Part B — New layers

5. **Data terms** (`data_terms`): discriminative terms per class from train(+reference) using log-odds against the rest (informative Dirichlet prior) and chi-square; count and threshold configurable; never from dev/test (a test proves it). Replaces the prototype's frequency-based seeds.
6. **Negative evidence** (`notes_excludes` and the stored LLM `excluded` field): a layer with a **negative weight** in the cosine scoring (subtracted similarity), never positive text. Registered as a cosine variant; compared paired against the includes-only rung on Norway (quick gate stays on the existing rungs).
7. **Human layer**: edits from the class table (add text, synonyms, exclusions, new class) stored with user, date, reason; shown examples on this screen come from train/dev only, labelled with their set; test examples are never shown (a test proves it).
8. **Embeddings layer**: class concept as a vector from the class description and/or labelled examples (provider from Settings; cache; cost record). Used for (a) contrastive keyword selection (close to this class, far from others) and (b) later the kNN/centroid method in task 13. For Norway: only with approval (≤ 1,500 embedding calls); for the fixture: a deterministic fake embedding so tests run offline.
9. **Hierarchy weights**: a weight vector per level (presets equal / 1-2-3 / 2-4-8 / custom) for the one-vector representation and for note inheritance; a run parameter, not a silent default.

Stop and report. Quick gate; paired results for the new rungs on Norway in `docs/results_task11.md`.

## Part C — Overlap control

10. For every layer set: the term × class overlap matrix (term, number of classes, which classes), shown per layer and per combination. Choices per term: keep, down-weight (factor), drop, or — for LLM layers — ask the LLM once to assign the term to the single best class (one call per shared term, with approval and token estimate; for Norway the result is cached and inspected before use). Resolutions are stored as part of the layer version.
11. Report: for the Norwegian `llm_keywords` layer (1,208 shared terms, "eiendom" in 11 classes, "drift" in 23): apply the **drop** and **down-weight** resolutions without LLM calls, run the cosine rung paired against the unresolved one, and report whether the 68/64 attractor pattern weakens. This is the first measured answer to the keyword-overlap principle.

Stop and report. Quick gate.

## Part D — Texts tab (Sonnet may build this part)

12. Cleaning: lower-case, stemming (Snowball per language), lemmatisation (udpipe per language, optional), **compound splitting** for Germanic languages (a dictionary- or corpus-based splitter; report its coverage on Norwegian), n-grams. Each is a registered preprocessing step with `declares`; preview before/after on ten texts; Apply as a job; derived from train only.
13. **Compound-splitting experiment on Norway:** `stemming` vs `split+stemming` on the M1 rung, paired; this was predicted to be the largest free gain after stemming — measure it.
14. Text enrichment: target (evaluation sample / full test behind confirmation), prompt version, the classification-agnostic prompt check (refuses prompts that mention the classification name, codes or class lists), cost before the click from the throughput record, fields → text variants as layers (`T_kw`, `T_norm`, `T_all`), ancillary never in text (test). No new LLM calls in this task; the Norwegian subsample enrichment is loaded from the cache as a layer.
15. Synthetic examples per class: prompt, generation as a job, de-duplication against all real unique texts including test (a match is leakage: dropped and counted), stored as a layer that is **unusable until coder review** (task 12). Fixture run only (≤ 30 calls, approval).

Stop and report with the status-report structure.

## Acceptance criteria

- The task-05 ladder reproduces byte-identically as layer combinations (full gate at the end).
- Every layer has provenance, version, cost, inspection and the seen lock; no layer selectable before "seen".
- Negative evidence is never positive text; data terms never from dev/test; test examples never shown on the screen — each proven by a test.
- Overlap matrix and resolutions exist for every layer; the Norwegian drop/down-weight experiment is reported with paired CIs.
- The compound-splitting experiment is reported.
- ESCO: the Classes tab works end to end on `esco_isco.yml` without a code change; `esco_none.yml` shows the layer table empty with the reason.
