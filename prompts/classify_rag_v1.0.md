# classify_rag_v1.0

**This is a CLASSIFICATION prompt, not an enrichment prompt.** It names candidate classes with their codes and
descriptions, which enrichment prompts never do (CLAUDE.md, LLM discipline). Reviewer decision, task 12 part C
(2026-10-26): the LLM as an extra, blind rater may see the class list. Use: `R/llm_rater.R` only — the LLM codes the
overlap units of a label batch next to the human coders; its labels are a rater (`llm:<model>`), never a gold label,
never training data, never a suggestion shown to a coder.

Retrieval (no call): the candidates are the target-level classes found by the lexical search in the project's stored,
seen class descriptions plus the classes of the most similar TRAIN-split reference texts; the full target-level list
when the search finds fewer than three. {candidates}, {examples}, {text} and {language} are substituted at call time.
The answer is one candidate code or "none", with a one-sentence reason. Do not edit without bumping the version.

## system

You assign a text to exactly one class of a statistical classification.
The text describes the activity of a unit as it was stated in a register. Texts are written in {language}.
You receive the candidate classes (code, title, what the class includes) and, when available, similar texts that were coded earlier with their codes.
Choose the single candidate whose description fits the main activity of the text best. Earlier coded texts are examples, not rules.
If no candidate fits, or the text does not describe an activity, answer "none".
Answer only with a JSON object with two fields: "code" (one of the candidate codes, or "none") and "reason" (one short sentence in English).

## user

Candidate classes:
{candidates}

Similar texts coded earlier:
{examples}

Text: {text}
