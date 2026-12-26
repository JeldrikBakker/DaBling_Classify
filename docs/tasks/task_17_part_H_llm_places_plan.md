# Task 17 part H: the remaining places that call an LLM without looking at Settings (plan, not built)

_Written in part E+G at the reviewer's request. Nothing here is built. Start only after approval._

**Goal.** Before a run the user sees which provider and model will be used and how many new calls it can make. The job then
uses exactly that. Today the LLM rater and class enrichment work this way (part D); three other places do not.

**How it works today** (read in the code)

| Place | Provider and model | Number of calls |
|---|---|---|
| RAG rows on Design, and the search with an LLM budget (`design_rag_step()` in `R/rag.R`) | the project config, whatever Settings shows; recorded in the row's cost, without the address | limited by the design's budget (0 by default); the screen shows an upper limit |
| The same row run again | the project config of that moment, also when the first run used another model | answers in `cache/llm` are free, but only for the same model |
| The projection on the Texts tab (`text_enrich_projection()`) | the project config | 0: it only counts stored answers |

**Correction to the part D report:** it named results, a population and a promotion as places where RAG rows run again. A
promotion and a population refuse a row with an LLM step, before anything is read. Running again therefore means: the same
design again on dev, or Resume after an interruption.

## 1. RAG rows and the search

1. Design shows a line above **Run** when a row uses the LLM: provider, model, and "at most N new calls". N is the smaller of the
   declared limit (records × calls per record) and the design's LLM budget.
2. The exact number cannot be known beforehand: the prompt holds the shortlist of the previous step, which has not run yet. So
   the button asks for confirmation of the **maximum**; when the step starts, the job counts the exact number (`rag_estimate()`)
   and shows it in the job bar. If it is above the maximum, the step makes no call at all (this check exists for some runs:
   `rag_all_or_nothing`; it becomes the rule for jobs from the screen).
3. `design_job()` and `design_search_job()` get `llm = list(choice, max_calls, max_tokens)`; the job applies it with
   `llm_confirmed_cfg()` and `llm_assert_allowed()`, as the rater does. A key goes through `llm_job_env()` only.
4. The row's cost record also gets the address, without credentials.
5. Scripts (`13b`–`13d`) stay as they are: the config and the flags decide.

## 2. Running a row again

1. **Resume** uses the choice stored with the interrupted job, never the present Settings.
2. **A design that ran before:** the screen offers the recorded provider and model as the default, and says so when Settings
   differ. With the recorded choice, stored answers cost 0 calls. Another model is allowed, as a new run.
3. When the recorded model is not available: say so and stop. No silent replacement.
4. Old runs without a recorded address: use the address of the project config for that provider, and say so.
5. If LLM rows are ever allowed in a promotion or a population, the recorded choice is the only one allowed. That is a separate
   decision and not part of H.

## 3. The projection on the Texts tab

`text_enrich_projection()` gets the choice of Settings, and names the model it counted for. Still 0 calls. The hours come from a
speed test; when that was done with another model, show "not measured" instead of hours.

## Not in part H

Synthetic texts and embeddings stay scripts. The prompts, the cache keys and the results of existing runs do not change.

## Tests (mock transport, 0 real calls)

- Settings differ from the config: the job uses the confirmed choice; changing Settings after the confirmation changes nothing.
- One call more than the maximum: no call is made, and the message names both numbers.
- Resume after an interruption, with other Settings: the recorded choice; the calls add up to those of an uninterrupted run.
- A design run again with the recorded choice: 0 new calls, identical predictions.
- An external provider that the project does not allow: refused before the first call.
- Texts: the count follows Settings; no hours for a model that was not measured.
- The existing RAG and design tests stay unchanged. Full gate, ESCO parity, GUI parity.

## Size, risk and order

Three steps in this order: 3 (small, one function), 1, 2. The main risk is the cache key: it must stay byte for byte the same,
or stored answers are asked again. A test compares the keys before and after.

## Questions

1. Is one confirmed maximum per run enough, or one per row?
2. May a design run again with another model overwrite nothing and appear as a second run (proposal), or should it be refused?
3. `R/rag.R` line 141 has a defect that belongs here: `raw` (the answer as text, up to 500 characters) and `error` stand behind a
   comment sign on the same line, so they have not been stored since task 13. No result uses them. Repair it in part H?
