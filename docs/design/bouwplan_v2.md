# Classification Workbench v2 — bouwplan voor Claude Code

Dit plan zet de vijf schermspecificaties en de mockup om in zeven bouwtaken. Elke taak is in delen geknipt die Claude Code afzonderlijk uitvoert en afsluit met een statusrapport; de review gebeurt hier, zoals bij taak 01–08. Twee harde regressiepoorten lopen door alle taken heen: de Noorse runs blijven byte-identiek reproduceerbaar (of het verschil is verklaard en vastgelegd), en de ESCO-casus blijft van bestand tot rapport draaien zonder codewijziging.

## 1. Wat je aan Claude Code meegeeft

Zet in de projectmap `C:\Users\Gebruiker\Documents\AIML4OS\docs\design\`:

| Bestand | Rol |
|---|---|
| `spec_scherm1_data.md` | scherm 1 (Data en Opzet) |
| `spec_scherm2_verrijken.md` | scherm 2 |
| `spec_scherm3_labelen.md` | scherm 3 |
| `spec_scherm4_5_ontwerpen_resultaten.md` | scherm 4 en 5 |
| `spec_instellingen_llm.md` | instellingen, providers, modelkeuze |
| `workbench_mockup.html` | de klikbare mockup — het visuele contract: layout, bewoordingen, knoppen, volgorde |
| `bouwplan_v2.md` | dit plan |

Vervang daarnaast `CLAUDE.md` door de nieuwe versie (`CLAUDE_v2.md`, hernoemen naar `CLAUDE.md`). De oude regels blijven gelden; er komen er zeven bij (zie dat bestand).

De mockup is leidend voor wat de gebruiker ziet: Claude Code bouwt wat daar staat, in die volgorde en met die bewoordingen, en meldt elke afwijking. De specs zijn leidend voor wat er onder de knoppen gebeurt.

## 2. Werkwijze per taak

1. **Plan eerst.** Begin elke taak met: "Lees de taak en de relevante spec en de mockup. Geef een plan: welke bestanden je aanmaakt of wijzigt, in welke volgorde, en wat de risico's zijn voor de regressiepoorten. Bouw nog niets." Lees het plan; als het klopt: "Akkoord, deel A."
2. **Eén deel per bericht.** Nooit een hele taak in één keer. Na elk deel het statusrapport in de vaste structuur, dan stoppen.
3. **Regressiepoorten na elk deel dat de engine raakt**: Noorse runs byte-identiek (M0a, M1_stem_maxcode, M2a_full_maxcode, M0b, M3) en de ESCO-pariteitstest. Een afwijking wordt niet weggewerkt maar verklaard; verklaring in DECISIONS.md.
4. **Commit per deel**, werkboom schoon, tests groen.
5. **Bij vastlopen**: stoppen, "Waar sta je, wat staat op schijf, wat zat je te doen", en in kleinere stappen verder — zoals in september.
6. **Pro-abonnement**: de gebruiksvensters zijn de beperking. Houd delen klein, laat Claude Code niet zelfstandig door naar het volgende deel, en gebruik Sonnet waar het kan (zie §4). Een taak die een venster overschrijdt, pakt het volgende venster gewoon weer op — alles staat in git.

## 3. De zeven taken

### Taak 09 — Fundering (schil, jobs, i18n, LLM-verbinding)
- A. Nieuwe schil: stappenbalk met status per stap, statuskaart op elk scherm, Previous/Next-navigatie, één achtergrondjob app-breed met statusbalk, pid-bestand en herstart-check; `?`-hulpteksten als i18n-sleutels.
- B. i18n: vertaaltabellen (EN volledig, NL en DE voor stappenbalk, knoppen en hulpteksten), interface-taal los van data-taal.
- C. Providerlaag: OpenAI API, Ollama, OpenAI-compatibel (SSPCloud); sleutel via omgevingsvariabele, yaml-verwijzing of dashboard (keyring/sessie); modellijst opgevraagd; verbindingstest; doorvoermeting; per-call vingerafdruk; projectvlag "data mag extern" als harde weigering.
- Poort: alle bestaande runs draaien ongewijzigd via de nieuwe schil (pariteit).

### Taak 10 — Scherm 1: Data en Opzet
- A. Out-of-core intake (DuckDB/Arrow; SQL-bron), bestandsrollen met Replace/Remove, kolomrollen (id, tekst, naam/identifier, label met enkel/meervoudig/hiërarchisch, covariaat met "beschikbaar bij coderen", tijd, taal, split), samengestelde documenttekst met voorbeeld.
- B. **Tabel van unieke teksten met gewichten en labelverdeling** als product van scherm 1 — dit raakt de hele engine: alle methoden en metrics werken op die tabel; fastText en andere modellen zonder gewichten vouwen uit of trekken gewogen. Poort: Noorse cijfers identiek.
- C. Classificatieblok (bron: data/bestand/API/geen; niveaus; voorbeeldtabel) en upload van extra beschrijvingen als bronnen voor scherm 2.
- D. Gezondheidscheck als job met vlaggen; Opzet: reparaties (groepsbewust hersplitsen, temporele split, referentie-overlap, kleine klassen) met Apply en versies; evaluatieregels (doelniveau, niveaus gebruikt, uitsluiten, steekproefomvang, informatiebeleid, referentiesetgebruik).

### Taak 11 — Scherm 2: Verrijken
- A. Lagenraamwerk: elke laag met herkomst, versie, kostenrecord, inspectie en "gezien"-vergrendeling; lagen als schakelaars; Apply met achtergrondjob.
- B. Nieuwe lagen: discriminatieve termen uit gelabelde data (log-odds), negatief bewijs (excludes en `excluded`) met negatief gewicht, menselijke laag via de bewerkbare klassentabel, LLM-embeddings als klasseconcept.
- C. **Overlapcontrole** per laag: overlapmatrix, keuzes behouden/afzwakken/schrappen/LLM-toewijzing.
- D. Texts-tab: samenstellingen splitsen, lemmatisering, tekstverrijking met kosten vóór de klik en de classificatie-agnostische promptcheck; synthetische voorbeelden per klasse (generatie; beoordeling in taak 12) met ontdubbeling tegen alle echte teksten.
- Poort: de Noorse ladder reproduceert als laagcombinaties.

### Taak 12 — Scherm 3: Labelen
- A. Batches met doel (audit / train / gold / synthetic-review), steekproefontwerpen incl. drempel-gewogen met opgeslagen inclusiekansen, omvangadvies, toekenning met overlap en gouden items.
- B. Codeerkaart: unieke tekst met gewicht, zoeken in beschrijvingen en referentielijst (lexicaal en semantisch), hiërarchisch en multilabel, niet-codeerbaar/ambigu/commentaar, drie modi met LLM-top-5 en redenering, herkomst per label.
- C. Kwaliteit: IAA per batch en per codeur, gouden-itemscore, adjudicatie, ankereffect, LLM als blinde mede-beoordelaar; pools (gouden set apart van train); iteratiestand met budget, leercurve en stopregel.
- Dit scherm wordt daarna eerst met twee codeurs getest voordat taak 13 start.

### Taak 13 — Scherm 4: Ontwerpen en draaien
- A. Grammatica en parser (`->`, `+` met combinator, condities, `layers[...]`), live diagram, bouwer, presets opslaan als geversioneerde ontwerpbestanden; fit-routering per bouwsteen (train / dev) en informatiebeleid afgedwongen.
- B. Nieuwe bouwstenen: register-opzoek, BM25, kNN op embeddings, RAG met shortlist, combinators (stemmen, RRF, stacking, reranker), cascades met coverage per fase, ontkenningsproef.
- C. Draaien op dev standaard, snelle modus op subsample, voortgang per rij en stap met timer en ETA, annuleren.
- D. Automatisch zoeken met successive halving, tijdbudget, logboek van alle kandidaten.
- Poort: het Noorse deliverable als preset reproduceert de gecommitte cijfers.

### Taak 14 — Scherm 5: Resultaten en rapport
- A. Tabel zoals ontworpen (dev → test), promotie naar de lockbox met teller, verdiepingen, routingschuif met directe consequenties en "maak audit-batch".
- B. Aggregaatblok (misclassificatiebias op klassenverdeling, gecorrigeerde totalen).
- C. Rapport: ontwerp letterlijk, prompts, foutenraamwerk, hardware en vingerafdrukken, handtekeningblok; export HTML/PDF/Word.

### Taak 15 — Pariteit, validatie, overdracht
- Pariteitstests per scherm (GUI = engine), Noorse en ESCO-regressie, precompute van views, de validatielijst voor jou (zoals `dashboard_validatie.md`), README en het begin van het instructieboek (de hulpteksten zijn de kiem).

## 4. Welk model voor welke taak

| Taak | Model | Waarom |
|---|---|---|
| 09 Fundering | Sonnet; Opus alleen voor de jobmanager (deel A) | vooral goed omschreven schilwerk; de jobmanager moet robuust zijn |
| 10 Data en Opzet | **Opus** | de unieke-tekstentabel verandert de hele engine; regressiepoort moet exact blijven |
| 11 Verrijken | Opus voor A–C (lagen, negatief bewijs, overlap); Sonnet voor D (UI, Texts-tab) | methodologische keuzes in A–C |
| 12 Labelen | **Opus** | nieuw, steekproefontwerpen met inclusiekansen, IAA, pools |
| 13 Ontwerpen | **Opus** | parser, fit-routering, combinators, successive halving |
| 14 Resultaten | Sonnet; Opus voor B (aggregaatcorrectie) | views over bestaande artefacten |
| 15 Pariteit | Sonnet | tests en documentatie |

"Opus" en "Sonnet" zijn de hoogste en de middelste optie in jouw `/model`-menu. Wissel per taak; wissel niet midden in een deel.

## 5. Volgorde en moment van testen

09 → 10 → 11 → **trunk-test met collega op de echte schermen 1 en 2** → 12 → **test met twee codeurs** → 13 → 14 → 15 → volledige validatie. Na 10 en 11 kun je het Noorse deliverable al opnieuw draaien vanuit de nieuwe schermen; dat is de eerste echte controle dat de herbouw niets gebroken heeft.

## 6. Toevoegingen na de tweede mockup-review (oktober)

### Eigen methoden toevoegen (plugins) — in taak 13, deel A
De standaard bestaat al: `register_method(id, label, fit, predict, needs_labels, needs_llm)` en het output-contract `(doc_id, code, score, rank)`. Wat erbij komt:
- een map `methods/` (of `plugins/`) waarin een gebruiker één R-bestand zet dat `register_method()` aanroept; `load_engine()` laadt die map als laatste;
- een **sjabloonbestand** `methods/TEMPLATE_method.R` met de signatuur van `fit` en `predict`, de verplichte velden (`needs_labels`, `needs_llm`, `declares` — zie export), en commentaar in gewone taal;
- **validatie bij laden**: de methode wordt op de synthetische fixture gefit en voorspeld; het contract wordt gecontroleerd; faalt dat, dan verschijnt de methode in de picker als "ongeldig: <reden>" en niet als keuze;
- een knop **Add method** op scherm 4 die het bestand uploadt naar `methods/` en de validatie start; de methode is daarna een gewone rij in het ontwerp;
- later: dezelfde interface voor Python via reticulate, met hetzelfde sjabloon.
Plugins zijn code en draaien in het proces van de werkbank; dat is voor intern gebruik aanvaardbaar en wordt in de README benoemd.

### Productie-export — nieuwe taak 14b (na scherm 5)
Een benchmark-dashboard is geen productiecomponent. Na promotie van een pijplijn moet de werkbank een **zelfstandig, minimaal artefact** kunnen uitleveren dat in een statistisch proces hangt. Aanpak: **export by construction**, niet statisch strippen van willekeurige code.
- Elke bouwsteen (methode, voorbewerking, laag, combinator) **declareert** wat hij nodig heeft: de R-functies/bestanden en de pakketten (`declares = list(files = ..., packages = ...)`). Het ontwerp van scherm 4 kent de bouwstenen van de pijplijn, dus de vereiste set is de vereniging van hun declaraties; `codetools::findGlobals` als controle dat niets vergeten is (en een test die faalt als een gedeclareerde set de fixture niet kan voorspellen).
- Het exportpakket bevat: de benodigde engine-functies, de gefitte artefacten (model, vocabulaire/IDF, klasselagen, kalibratie, drempels), één entrypoint `predict_new(texts, covariates)` dat gerangschikte codes, gekalibreerde scores en de routingbeslissing (auto / handmatig) teruggeeft, een `renv.lock` met alleen de benodigde pakketten, een README met de herkomst (ontwerp, versies, rapport-hash, informatiebeleid) en de modelkaart. **Nooit**: de testset, de lockbox, de GUI, de LLM-cache van evaluatiedata.
- Vorm: een R-package (`dabling.<project>`) of een map met `source()`-volgorde; keuze in het plan. Een `targets`/visNetwork-afhankelijkheidsgraaf is een nuttige weergave van dezelfde declaraties, geen vervanging ervan.
- Acceptatie: het exportpakket voorspelt op de fixture en op een steekproef van de testset exact wat de werkbank voorspelde (contract-gelijk), zonder de werkbank geïnstalleerd te hebben.

### Raakt dit taak 09 of 10?
Nauwelijks. Taak 09 heeft `load_engine()` als enige laadvolgorde en de registry als enige methode-interface — precies de twee haken die plugins en export nodig hebben. Eén regel komt er nu al bij in CLAUDE.md (v2-regel 8): **elke bouwsteen declareert zijn afhankelijkheden** (bestanden, pakketten). Taak 10 bouwt niets dat daarmee botst, maar nieuwe engine-bestanden volgen de regel vanaf nu, zodat 14b niet hoeft te achterhalen wat waarvan afhangt.

## 7. Toevoegingen november

### Python-methoden als plugin — taak 13, deel A
Hetzelfde sjabloon als het R-bestand, in Python: `fit(texts, labels, cfg)` en `predict(model, texts, top_k)` die een dataframe in het output-contract teruggeven; een generieke R-wrapper via reticulate; dezelfde validatie op de fixture bij het laden; `declares` met de Python-pakketten (requirements). Een Python-gebruiker schrijft twee functies en nooit een regel R. Pythonomgeving via `uv`/venv in de projectmap; afwezigheid van Python maakt de plugin "niet beschikbaar", geen fout.

### Export van meerdere modellen — taak 14b
Twee exportvormen: **productie** (één pijplijn, minimaal artefact, `predict_new()`), en **onderzoeksbundel** (een reeks pijplijnen met hun resultaten, het ontwerp letterlijk, prompts, splits-versie en rapport — reproduceerbaar als supplement bij een paper).

### Benchmark-methodologie toetsen aan OpenML en de AutoML-benchmark — vóór het plan van taak 13
Literatuur: Gijsbers (thesis 2022, reproducible benchmarks; AutoML benchmark), Vanschoren (OpenML). Vergelijkingsdocument: wat de workbench al heeft (task/flow/run ≈ projectconfig + gesealde splits / ontwerpregel / run-map met contract), wat we overnemen (vocabulaire, OpenML-compatibele run-export, budgetten en herhaalde folds in het automatisch zoeken, rapporteren van mislukte runs, aggregatie over datasets), en wat we bewust anders doen (lockbox met teller, doelgebonden labels, kostenkolom, aggregaatniveau).

### Beslissingen na de OpenML/AutoML-toets (november)
- Publiceren op OpenML is nu geen doel; de run-export in OpenML-vorm (taak 14) is de voorbereiding, zodat uploaden later één stap is.
- OpenML-termen (task, flow, run) alleen als tweede naam in de documentatie en het instructieboek, niet in de interface; UI-keuzes volgen na gebruikerstesten.
- Aggregatie over meerdere taken: nog open; advies als het zover is: rangordes (CD) én geschaalde prestaties, zoals AMLB.
- De toevoegingen uit `vergelijking_openml_automl.md` §5 gaan in de plannen van taak 13, 14, 14b en 15.

### Visualisaties in scherm 5 en het rapport — taak 14
Regel: elk cijfer in de hoofdtabel dat een curve samenvat, wordt ook als curve getoond.
- **Top-k-curve**: accuracy bij k = 1…10, één lijn per geselecteerde rij (uit de opgeslagen rangordes).
- **Coverage–accuracy-curve**: x = aandeel automatisch gecodeerd, y = nauwkeurigheid in dat deel, één lijn per rij, met de 95%- en 90%-lijnen en de gekozen drempel als markering; het hoofdbeeld naast de routingschuif. Bron: `coverage_curve.json`.
- Beide in het rapport bij de hoofdtabel; in de GUI interactief (rijen aan/uit).

### Taak 13b — Verkenningsmodus (schema uit de data), na taak 13
Voor datasets zonder classificatie en zonder labels (open antwoorden op vragenlijsten). Spec: scherm 2, §2F.
- A. Clusteren op embeddings van de unieke teksten (instelbare granulariteit; hiërarchisch zodat samenvoegen en splitsen natuurlijk zijn); per cluster representatieve voorbeelden, omvang (gewogen) en kernwoorden.
- B. LLM-voorstel per cluster: naam, omschrijving, afbakening, typische voorbeelden — als concept-schema met herkomst en versie; de mens redigeert in de klassentabel (samenvoegen, splitsen, hernoemen, beschrijvingen aanscherpen, "rest"-cluster benoemen); elke bewerking gelogd.
- C. Terug naar scherm 1 als schema-skelet met beschrijvingen als lagen; daarna de normale weg: kleine audit-batch om te meten of het schema betrouwbaar te coderen is (intercodeursbetrouwbaarheid uit taak 12), en pas dan classificatie met de labelvrije ladder of RAG, met audits uit de ongelabelde populatie als kwaliteitscijfer.
- Poorten: uitkomsten uit deze modus zijn nooit "geclassificeerde data" zonder audit; het concept-schema is een versie, de goedgekeurde versie is een eigen artefact.
- Acceptatie: een open-antwoordset (fixture of WP10-materiaal) van ruwe teksten tot goedgekeurd schema en eerste audit, zonder codewijziging.
