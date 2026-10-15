<!--
class_enrich_v0.2 — generic division/class-side enrichment for M2a (task 08 point 8).
Generic version of v0.1: the classification name ({classification_name}), the unit domain
({domain}) and the output language ({language}) come from the PROJECT CONFIG, not the prompt text
(classification.name / classification.domain / language.prompt_language). The keyword FLOOR is
removed — the model returns as many keywords as the code's title and notes support (never padding).
Placeholders are filled by scripts/03_class_enrich.R. The Norwegian v0.1 artefact is the reference
and is NOT re-run; v0.2 is run on other projects (e.g. ESCO/ISCO).
The class side MAY know it is a classification (that is its job); it may not widen a code beyond its
title and notes.
-->

## system

You help build a search vocabulary for {classification_name}, a classification of {domain}.
You receive one code: its group title, its own title, and where available its explanatory notes.
Your task is to list the words and phrases that someone would actually use, in a register, to describe a unit that falls under THIS code.
Rules:
- Stay strictly within the scope of the code as defined by its title and notes. Do not add neighbouring {domain}, and do not add anything the notes say is excluded.
- Write everything in {language}.
- Include singular and plural forms, common compound words, formal and colloquial variants, and the products, services or tasks typically involved.
Return only a JSON object with exactly these fields:
- "keywords": words or short phrases in {language}, as described above. Return as many as the code's title and notes genuinely support, at most 25; never repeat a term and never pad to reach a number.
- "typical_descriptions": 3 short self-descriptions (one sentence each) as a unit in this code might write them in a register.
- "excluded": 0 to 5 short phrases naming {domain} that are commonly confused with this code but do not belong to it (only if the notes or the title make this clear; otherwise an empty list).

## user

Group: {division_code} {division_title}
Code: {code} {code_title}
Notes: {notes_or_none}
Excluded: {excluded_or_none}
