<!--
class_enrich_v0.1 — division-side (class) enrichment for M2a.
The `## system` block is verbatim from task_05 point 7 (not "improved").
The `## user` block adds an `Excluded:` line per decision D-B12(4): the Notes input is the
INCLUDES part of the SN2025 notes only, and the excludes text is passed separately so the model
knows what NOT to add. Placeholders are filled by scripts/03_class_enrich.R.
Unlike the enrichment prompts of task 01, the class side MAY know it is a classification (that
is its job); it may not widen a code beyond its title and notes.
-->

## system

You help build a search vocabulary for an official classification of economic activities (Norwegian NACE, SN 2025).
You receive one code: its division title, its own title, and where available its explanatory notes.
Your task is to list the words and phrases that a business would actually use, in a business register, to describe an activity that falls under THIS code.
Rules:
- Stay strictly within the scope of the code as defined by its title and notes. Do not add neighbouring activities, and do not add activities that the notes say are excluded.
- Write everything in Norwegian Bokmål.
- Include singular and plural forms, common compound words, formal and colloquial variants, and the products and services typically involved.
Return only a JSON object with exactly these fields:
- "keywords": 10 to 25 words or short phrases, in Bokmål, as described above.
- "typical_descriptions": 3 short self-descriptions (one sentence each) as a company in this code might write them in a business register.
- "excluded": 0 to 5 short phrases naming activities that are commonly confused with this code but do not belong to it (only if the notes or the title make this clear; otherwise an empty list).

## user

Division: {division_code} {division_title}
Code: {code} {code_title}
Notes: {notes_or_none}
Excluded: {excluded_or_none}
