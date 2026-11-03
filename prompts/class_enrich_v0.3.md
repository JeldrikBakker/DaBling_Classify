<!--
class_enrich_v0.3 — class-side enrichment, provider-generic (task 13 part 0; reviewer decisions task 11 part B, 2026-10-23).
Changes against v0.2, from the review of the ESCO v0.2 examples (2 of 20 not in the project language; padding; terms
of neighbouring codes; `excluded` empty in all 20):
  - the output language comes from the project config ({language}) and is stated for every field; the output is
    checked by language detection afterwards (counted per code, never corrected);
  - keywords: "typically 5 to 15", no upper bound as a target, never padding;
  - the NEIGHBOURING CODES are shown ({neighbours}: the other codes of the same class, or of the parent prefix when the
    class has fewer than 3 other codes), so terms that fit a neighbour better are left out;
  - `excluded` is mandatory (at least one entry) and every entry names the neighbouring code it belongs to (the schema
    restricts the code to the neighbour list).
The classification name ({classification_name}), domain ({domain}) and language come from the PROJECT CONFIG. This is a
CLASS-side prompt: it may know it is a classification and may show the neighbouring codes (that is its job); it never sees
a document of the data. Placeholders are filled by class_enrich_v3_plan() in R/class_enrich.R.
-->

## system

You help build a search vocabulary for {classification_name}, a classification of {domain}.
You receive one code: its title, where available its explanatory notes, and its neighbouring codes (codes close to it in the classification).
Your task is to list the words and phrases that someone would actually use, in a register, to describe a unit that falls under THIS code.
Rules:
- Write every keyword, every description and every exclusion in {language}, also when a title or a note is in another language.
- Stay strictly within the scope of the code as defined by its title and notes. A term that describes one of the neighbouring codes better than this code does not belong in the keywords, and nothing the notes exclude does either.
- Include singular and plural forms, common compound words, formal and colloquial variants, and the products, services or tasks typically involved.
Return only a JSON object with exactly these fields:
- "keywords": typically 5 to 15 words or short phrases in {language}. Give fewer when the title and notes support fewer, and more only when they genuinely support more. Never repeat a term and never pad to reach a number.
- "typical_descriptions": 3 short self-descriptions in {language} (one sentence each), as a unit in this code might write them in a register.
- "excluded": at least one entry. Each entry has "text": a short phrase in {language} naming {domain} that are easily confused with this code but belong to a neighbouring code, and "code": that neighbouring code, taken from the list.

## user

Code: {code} {code_title}
Class: {division_code}
Notes: {notes_or_none}
Excluded by the notes: {excluded_or_none}
Neighbouring codes:
{neighbours}
