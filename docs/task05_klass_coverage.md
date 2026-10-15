# Task 05 Part B — SN 2025 (Klass) notes coverage

Source: `data/raw/klass/sn2025_v3218_nb.json` (classification 6, version 3218, SN2025,
validFrom 2025-01-01; fetched 2026-09-04). Provenance + SHA-256 in [DECISIONS.md D-B10]. Notes
= the *Omfatter* / *Omfatter ikke* (includes / excludes) explanatory texts; HTML stripped,
token = whitespace-delimited word.

## Code alignment with the register (parquet)

The register's finest classification code (`nace_21_code`) is the **NACE 4-digit group** in `DD.DD` form (e.g. `84.22`); there are **623** of them. SN2025 exposes these as **level 4** (651 codes). The register's 87 two-digit prefixes map to SN2025 **level 2** (87 divisions).

| set | count | in the other but not this |
| --- | --- | --- |
| register codes (DD.DD) | 623 | 29 SN2025 level-4 codes have no company in train |
| SN2025 level-4 codes | 651 | 1 register code absent from SN2025: `00.00` (Uoppgitt) |
| register divisions | 87 | 1 SN2025 division absent from train: `98` (Udifferensierte husholdningsaktiviteter) |
| SN2025 level-2 divisions | 87 | 1 register division absent from SN2025: `00` (Uoppgitt) |

So the only genuine code mismatch is the administrative **`00` / `00.00` "Uoppgitt"**, which is already excluded from every metric (D-B7). The 29 unused SN2025 codes and the unused division `98` are simply codes with no companies in the training data.

## Notes coverage

| level | items with own notes | median note length (tokens) |
| --- | --- | --- |
| register codes (623, matched to L4) | 622 / 623 (100.0%) | 96 |
| register divisions (87, matched to L2) | 78 / 87 (90.7%) | 92 |
| all SN2025 items (any level) | 1596 / 1785 | 84 |

Only **`00.00`** among the 623 register codes has no notes; divisions without their own division-level notes still have notes on their child codes. In the notes variant a code with no own notes inherits its nearest ancestor's notes (group -> division).

> Note on class-vector count: the max-over-codes representation builds **704** code-title
> vectors from the **623** unique codes — 81 codes appear in the register with more than one
> `nace_21_name_nb` spelling, and each distinct (code, title) pair becomes its own vector
> (all sharing that code's notes). Aggregation to divisions is unaffected.

## Includes / excludes split (task 05, point 6b)

Each code's notes are split into an **includes** part and an **excludes** part at the first
excludes heading. In SN2025 the heading is almost always `Ekskluderer:` (1297 of 1596
non-empty notes), with `Omfatter ikke` (9) and `Ekskl.` (2) as rare variants.

| | count |
| --- | --- |
| unique register codes | 623 |
| with any notes | 622 |
| **with an excludes part** | **557 (89.4%)** |
| median excludes length (tokens, codes with excludes) | 50 |

The excludes part is stored as a separate field (`notes_excl`) in the notes artefact
`data/processed/class_notes_split.parquet` and **never** enters a class vector with positive
weight — it is negative evidence for later use (Part C prompt input; a future two-stage
re-ranker, phase 1b). The lexical rung `M1_notes_incl_maxcode` uses **title + includes-notes**
only.

## Three examples

**Division 41 — Oppføring av bygninger**  
> Omfatter:
Denne næringen omfatter generell byggevirksomhet for bygninger av alle typer og størrelser. Virksomheten omfatter bygging, reparasjon, tilbygging, påbygging og ombygging, oppføring av prefabrikkerte bygninger på stedet, samt midlertidige bygninger. Videre omfattes bygging av hele bygninger ...

**Code 47.11 — Detaljhandel med bredt vareutvalg med hovedvekt på nærings- og nytelsesmidler**  
> Omfatter:
Detaljhandel med bredt vareutvalg (f.eks. klær, møbler, apparater, jernvarer, kosmetikk) der matvarer, drikkevarer eller tobakk bør være dominerende.
Ekskluderer:
Detaljhandel med drivstoff i kombinasjon med mat, drikke, produkter for vedlikehold av kjøretøy, tjenester for bilvasking mv.,  ...

**Code 64.22 — Spesielle holdingselskaper**  
> Omfatter:
Foretak som inngår i konsern hvor alle andre foretak i konsernet er hjemmehørende i utlandet. De spesielle holdingselskapene har få eller ingen ansatte og liten fysisk tilstedeværelse utover en postadresse. De tar ofte opp lån eller plasserer midler på vegne av konsernet, men deltar ikke i ...

