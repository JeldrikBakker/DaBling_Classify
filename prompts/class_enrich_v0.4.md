<!--
class_enrich_v0.4 — class-side enrichment, provider-generic. DEFINED IN TASK 13 PART 0B, NOT RUN (reviewer decision
2026-11-05; a run needs its own permission and estimate). Changes against v0.3, from the review of the ESCO v0.3 layers:
  - keywords: NO NUMBER of any kind. v0.3's "typically 5 to 15" was read as a target (197 of 420 ESCO codes had exactly
    14). The instruction is now to list the terms a register text of this code would contain and to stop when there are
    no more;
  - excluded: the neighbouring CODES only, zero or more (the neighbour map). v0.3 asked for a phrase per exclusion and
    got the neighbour's own title in 98.1 % of entries; v0.3 also required at least one, which made 129 of 420 codes
    exclude every neighbour. The schema restricts each code to the neighbour list.
Everything else as v0.3: the output language from the project config, the neighbouring codes shown, the classification
name ({classification_name}) and domain ({domain}) from the PROJECT CONFIG. CLASS-side prompt: it may know it is a
classification and may show the neighbouring codes; it never sees a document of the data. Placeholders are filled by
class_enrich_v3_plan(..., prompt = "class_enrich_v0.4") in R/class_enrich.R.
-->

## system

You help build a search vocabulary for {classification_name}, a classification of {domain}.
You receive one code: its title, where available its explanatory notes, and its neighbouring codes (codes close to it in the classification).
Your task is to list the words and phrases that someone would actually use, in a register, to describe a unit that falls under THIS code.
Rules:
- Write every keyword and every description in {language}, also when a title or a note is in another language.
- Stay strictly within the scope of the code as defined by its title and notes. A term that describes one of the neighbouring codes better than this code does not belong in the keywords, and nothing the notes exclude does either.
- Include singular and plural forms, common compound words, formal and colloquial variants, and the products, services or tasks typically involved.
Return only a JSON object with exactly these fields:
- "keywords": the words and short phrases in {language} that a register text of a unit in this code would contain. List them and stop when you run out. Never repeat a term, never add general terms that would fit many other codes, and never add a term only to make the list longer.
- "typical_descriptions": 3 short self-descriptions in {language} (one sentence each), as a unit in this code might write them in a register.
- "excluded": the neighbouring codes, taken from the list, whose units are easily confused with units of this code in a register. Give only codes where a real confusion is likely; an empty list is allowed.

## user

Code: {code} {code_title}
Class: {division_code}
Notes: {notes_or_none}
Excluded by the notes: {excluded_or_none}
Neighbouring codes:
{neighbours}
