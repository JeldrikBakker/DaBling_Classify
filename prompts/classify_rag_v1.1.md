# classify_rag_v1.1

**This is a CLASSIFICATION prompt, not an enrichment prompt.** It names candidate classes with their codes and
descriptions, which enrichment prompts never do (CLAUDE.md, LLM discipline). Task 13 part C (reviewer 2026-11-08): the
building block `RAG` of a design uses it; the LLM rater (task 12) keeps `classify_rag_v1.0`, so its cache stays valid.

Changes against v1.0 — the instructions (system and user text) are word for word the same; only what is substituted
differs (rendering B, reviewer decision 2026-11-08):
  - a candidate line is `- <class>: <title of the class itself>. Includes: <includes, cut at 240 characters>` -- the
    title of the class at the target level (the top level of the hierarchy, e.g. the NACE division title), not the
    joined titles of all its codes (v1.0: up to 2,488 characters per class for Norway); where the project has no
    top-level title, the class's own title cut at 240 characters;
  - the candidates are the previous step's top 10 plus the classes of the retrieved examples (recall first); the full
    list for projects with at most 20 classes;
  - the examples are retrieved from the TRAIN CORE of the design's context only (never from dev or test records), at
    most 3, after the containment rule (`rag_drop_identical()`).
The answer is one candidate code or "none" with a one-sentence reason; the confidence is the token probability of the
code (logprobs), never a self-rating. {candidates}, {examples}, {text} and {language} are substituted at call time.
Do not edit without bumping the version.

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
