# Bevindingen eerste test op Windows, 24 december 2026

Voor Claude Code. Commit `5c0cc33c`, Windows, R 4.5.3, project `esco_isco` via `config\config.yml`.
Ernst: **B** blokkeert, **F** fout met omweg, **K** klein of cosmetisch, **D** documentatie, **?** nog te bevestigen.
Niets is gewijzigd aan de code. Eerst een plan, per bevinding de oorzaak bevestigen voordat er iets wordt aangepast.

| # | Scherm / stap | Verwacht | Gezien | Ernst |
|---|---|---|---|---|
| 1 | Start | Project laden in het scherm (validatielijst: "load config/norway_nace.yml") | Geen laadknop; de app leest `config/config.yml`, dat niet in git staat. Omweg: projectbestand kopiëren naar `config\config.yml` | D |
| 2 | `renv::restore()` | Vult de bibliotheek | `png 0.1.9` niet gevonden (lockfile `0.1.9`, bron `0.1-9`); `reticulate` faalt mee; daardoor wordt geen enkel pakket geplaatst en start de app niet. Omweg: `renv::install('png@0.1-9')`, dan `renv::restore(exclude = 'png')` | B |
| 3 | `renv::restore()` | Binaries | `duckdb` bouwt 23 minuten uit broncode, `DBI` ook | K |
| 4 | Start app | Geen meldingen | Drie keer `cannot open file ...\WindowsApps\python3.exe` (Store-alias van Windows) bij het zoeken naar Python voor plug-ins | K |
| 5 | Alle schermen | Tekst selecteren en keuzelijsten werken normaal | Selectie en open keuzelijsten verdwijnen. **Oorzaak bevestigd:** `job_poll()` verhoogt elke 700 ms `job$tick`, ook zonder job, en hele pagina's hangen daarvan af | F |
| 6 | 1 Data, klassentabel | Titel per klasse | Bij elke klasse staat "— (24 codes)"; de doelklassen op 2 cijfers hebben geen titel (titels bestaan alleen op 4 cijfers) | F |
| 7 | 1 Data, statuskaart | *Unique texts* met knop *Compute* | Statuskaart niet als zodanig herkend en geen *Compute* gezien; de gezondheidscontrole meldt wel 2.269 unieke teksten. Nagaan of de tabel al bestond of door een andere stap is gebouwd | ? |
| 8 | Primaire knoppen (*Run data health check*, *Apply layers*) | Herkenbaar als knop | Blauw vlak zonder marge of ronding; leest als een label | K |
| 9 | 1 Data, gezondheidscontrole | Duidelijke zin over duplicaten | `"3D animator" occurs 1 times` bij 0% duplicaten: voorbeeld en getal zeggen niets | K |
| 10 | Setup, kleine klassen | Velden op één regel | *min. per class* en *sample size* staan onder elkaar met het label gebroken over drie regels | K |
| 13 | 2 Enrich, melding na job | Opvallende bevestiging | "Finished: Apply layers" staat in een smalle balk bovenaan en viel niet op | K |
| 14 | 4 Design, *What will run* | Rijen vullen zich geleidelijk, zoals in de mockup | Rijen springen van leeg naar vol. Joblog: rij 1–5 samen in 2 s, fastText 8 s, totaal 12 s. In de code bestaat geen geleidelijke vulling binnen een rij | K |
| 15 | 4 Design, tijdschatting | Begrijpelijke schatting | "measured: 2 min on 10,000 dev records (measured on 233 records; the predict time scaled)" terwijl dev 233 records heeft en de run 12 s duurde | K |
| 16 | 5 Results, grafieken | Legenda naast of onder de grafiek | Legenda ligt over de lijnen in beide grafieken | K |
| 17 | 5 Results, tabel | Rijen verschillen | `tf-idf` en `BM25` hebben exact dezelfde top-1 (0,150 [0,112; 0,193]) en top-10 (0,279 [0,232; 0,335]); macro-F1 verschilt (0,175 en 0,171). Nagaan of dit klopt bij klassen zonder titeltekst (zie 6) | ? |
| 18 | 5 Results, routing | Verwachte fout sluit aan op gemeten fout | Bij drempel 0,9: verwacht 0,9%, gemeten 5,1% op 17% van 233 records. Kleine aantallen; alleen tonen met het aantal records erbij | K |
| 20 | Ontwerpnaam | Naamveld valt op vóór het draaien | Ontwerp is opgeslagen als `my_design_v1`; het naamveld is over het hoofd gezien | K |

### Aanvulling, na controle van de schijf en de joblogs

Dit vervangt eerdere conclusies van 24 december die niet klopten.

| # | Scherm / stap | Verwacht | Gezien | Ernst |
|---|---|---|---|---|
| 12 | *Apply layers* in een verse clone | Lagen op het scherm | **Oorzaak bevestigd.** De manifesten staan in git, `content.parquet` niet. `layers_write_project()` slaat een laag met gelijke hash over en schrijft de inhoud niet terug. **Correctie:** dit blokkeert ontwerprijen niet; `design_ctx_dev()` bouwt de lagen zelf. Wel geraakt: het scherm en functies die opgeslagen laaginhoud lezen (labelen, LLM-codeur, rondes) | F |
| 12b | Hashes van de ESCO-lagen | Gelijk aan Linux | Bevestigd: de job meldt de bestaande versies (titles.en v1, llm_keywords v2, llm_typical v2, llm_neighbours v1, data_terms v1) | goed |
| 11 | Setup › Next | Vergrendeling zichtbaar op Setup | *Next* vergrendelt de opzet en slaat dat op in `config\config.yml`. **Correctie:** dat bestand staat in `.gitignore`, dus `git status` toont dit niet. `splits/` is niet gewijzigd | K |
| 21 | 5 Results, *Make report* | Rapport in `reports\out\` | Alle rapportjobs mislukt: `System command 'quarto.exe' failed`. De eigenlijke Quarto-melding wordt onderdrukt (`quiet = TRUE`), dus de oorzaak is nog onbekend | F |
| 22 | 5 Results, formaatvinkjes | Keuze blijft staan | **Oorzaak bevestigd:** de pagina wordt bij de start van een job opnieuw opgebouwd en zet alle drie de vinkjes terug | F |
| 23 | Verse clone | Schone `git status` na een run | `data/processed/esco_isco/prep/manifest.json` is nieuw en niet genegeerd | K |
| 24 | Joblog | Geen Linux-meldingen | `cannot open file '/proc/cpuinfo'` en `'/proc/meminfo'` | K |
| 25 | Mislukte job | Valt op | Mislukte rapportjobs vielen niet op; het leek alsof er niets gebeurde | F |
| 26 | Exports | Bestanden in `reports\out\` | Werken: zeven OpenML-bestanden en een complete onderzoeksbundel. **Correctie:** eerder stond hier dat deze mappen leeg waren | goed |
| 27 | 2 Enrich, LLM-verrijking van klassen | Vanuit het scherm te starten, met schatting en voortgang (mockup) | Geen knop: *Apply layers* slaat alleen bestaande teksten op. Nieuwe verrijking kan alleen via een script, en een kleine proef vooraf kan met `13a_class_enrich_v03.R` niet | F |

## Cijfers van deze run (dev, 233 records, exploratief)

| Rij | Top-1 | Top-10 | Automatisch bij 95% | Macro-F1 |
|---|---|---|---|---|
| majority | 0,090 | 0,090 | 0% | 0,004 |
| tf-idf | 0,150 | 0,279 | 0% | 0,175 |
| stemming -> tf-idf(max over codes) | 0,433 | 0,858 | 0% | 0,367 |
| BM25 | 0,150 | 0,279 | 0% | 0,171 |
| kNN | 0,554 | 0,858 | 11% | 0,369 |
| fastText | 0,330 | 0,730 | 0% | 0,112 |
| logreg | 0,618 | 0,918 | 26% | 0,359 |

Majority en logreg liggen op het niveau van de pariteitsrun op de testset (0,0918 en 0,6100).

## Nog niet getest
Batch aanmaken en coderen, promotie, exports, alles met een taalmodel, automatisch zoeken, hervatten na een onderbroken
job, een rapport in welk formaat ook, het Noorse project.
