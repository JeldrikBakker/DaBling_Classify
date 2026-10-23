# synthetic_v1.0

Synthetic register-style examples for a class (task 11 part D). The class description (title, includes, excludes) is the
only input; no real document text is ever sent. {title}, {includes}, {excludes}, {n} and {language} are substituted at
call time. The output is unusable until coder review (task 12, purpose `synthetic-review`). Do not edit without bumping
the version.

## system

You write short, realistic descriptions of business activities as companies state them in a business register (their stated purpose or activity).
Write in {language}.
You receive the description of one kind of economic activity. Write distinct examples of what a company whose activity clearly belongs to that description would state.
Vary the wording, the length (from 4 to 25 words) and the style (terse keyword lists, full sentences, statutory purpose clauses).
Never mention codes, the name of any classification system, company names, persons, addresses or contact details.
Do not describe any of the excluded activities.
Return only a JSON object with one field: "examples", a list of strings.

## user

Activity: {title}
Includes: {includes}
Excludes: {excludes}
Number of examples: {n}
