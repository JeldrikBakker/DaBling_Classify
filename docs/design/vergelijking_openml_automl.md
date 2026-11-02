# De werkbank getoetst aan OpenML en de AutoML-benchmark

**Doel.** Vóór het plan van taak 13 (de composer) nagaan wat de benchmark-methodologie van OpenML en de AutoML-benchmark (AMLB) ons leert: wat we al hebben, wat we overnemen, wat we bewust anders doen. Bronnen: Gijsbers, *Systems for AutoML Research* (proefschrift TU/e, 2022: GAMA, OpenML-suites, AMLB); Gijsbers et al., *AMLB: an AutoML Benchmark* (JMLR 2024); Bischl et al., *OpenML Benchmarking Suites* (NeurIPS Datasets & Benchmarks 2021; OpenML-CC18); openml.org.

---

## 1. Begrippenkader: OpenML ↔ werkbank

OpenML beschrijft een experiment in vier objecten; de werkbank heeft er een één-op-één-tegenhanger van, maar noemt ze anders.

| OpenML | Betekenis | Werkbank | Opmerking |
|---|---|---|---|
| **dataset** | de data met metadata | project + databestanden (scherm 1) | wij hebben bovendien de unieke-tekstentabel met gewichten |
| **task** | dataset + doelvariabele + evaluatieprocedure (splits) + metriek | project + gesealde splits + evaluatieregels (scherm 1B) | onze `splits/manifest.json` met inhoudshash ís de taakdefinitie |
| **flow** | de pijplijndefinitie (algoritme + hyperparameters), machineleesbaar | een ontwerpregel van scherm 4 + de laagversies die hij gebruikt | de grammatica is onze flow-taal |
| **run** | flow toegepast op task, mét opgeslagen voorspellingen en evaluaties | run-map: config, seed, versies, voorspellingen in het contract, metrics | OpenML slaat voorspellingen op zodat metrics herberekend kunnen worden; wij ook |
| **benchmarking suite / study** | vaste verzameling tasks, gedeeld en herbruikbaar; resultaten eraan gekoppeld | preset / ontwerpbestand (`experiments/*.yml`) over één of meer projecten | voor fase 2 en 3 (tekstregimes) en voor vergelijking tussen NSI's |

**Aanbeveling.** De OpenML-termen overnemen als tweede naam in documentatie en instructieboek ("een ontwerpregel is wat OpenML een *flow* noemt"), en een **OpenML-achtige run-export** (task-definitie, flow-beschrijving, voorspellingen, evaluaties, versies) als uitvoerformaat in taak 14. Dat maakt resultaten leesbaar en vergelijkbaar buiten de tool. Of we daadwerkelijk naar openml.org uploaden is een aparte beslissing (de Noorse data is publiek; dat zou kunnen, en het zou de WP10-resultaten vindbaar maken).

---

## 2. Wat we al hebben dat overeenkomt met de beste praktijk

| Praktijk (bron) | Werkbank | Status |
|---|---|---|
| Taak vastgelegd met reproduceerbare splits (OpenML-tasks) | gesealde splits met inhoudshash, `SPLITS INTEGRITY`-check | ✔ strenger dan OpenML (die controleert niet of je de splits aanraakt) |
| Metriek is onderdeel van de taak | evaluatieregels in de config | ✔ |
| Baselines altijd mee (AMLB: constant predictor, (tuned) random forest) | majority (= constant predictor), logreg en fastText als supervised referenties | ✔ |
| Voorspellingen per run bewaren, niet alleen metrics (OpenML-runs) | output-contract per record, per run | ✔ |
| Herhaalde resampling voor onzekerheid (10-fold in AMLB) | gepaarde bootstrap binnen taak, CI's | ✔ andere vorm, zelfde doel; zie §3d |
| Kosten als eerste-orde-resultaat (AMLB: inference time, Pareto-front) | seconden per 1.000 records, LLM-calls, tokens, hardware-vingerafdruk | ✔ wij voegen LLM-kosten toe |
| Versies vastleggen; resultaten gedateerd (AMLB) | run-map met versies, git-commit, model-digest | ✔ ; "resultaten per datum" nog niet in rapporten (§3m) |
| Mislukte runs niet stilzwijgend weglaten (AMLB §5.1.3) | `ABORTED`-markering | ◐ geen imputatieregel in vergelijkingen (§3c) |
| Modulair en uitbreidbaar (GAMA: nieuwe componenten in < 170 regels) | registry, lagen, plugins met sjabloon | ✔ |
| Logboek van de zoektocht (GAMA-artefacten) | gepland in de automatische zoeker | ◐ |

---

## 3. Wat we overnemen of aanpassen (concreet, per taak)

**a. Constraints los van de taak (AMLB).** AMLB legt tijdbudget, cores, geheugen en schijf vast in een apart `constraints`-bestand, zodat één taak onder meerdere budgetten geëvalueerd kan worden. Wij hebben een hardware-vingerafdruk per run maar geen *gedeclareerd* budget. → Taak 13: een constraints-blok per ontwerp (tijdbudget, cores, geheugen, **LLM-budget in calls en tokens**), vastgelegd in de run en getoond in de tabel. Zonder dat is "methode A won" onvolledig: won hij binnen hetzelfde budget?

**b. Optimaliseer op de metriek waarop je evalueert (AMLB §5.1.2).** AMLB noemt dit "imperative". Onze composer tunet drempels en combinators op dev; de doelmetriek daarvan moet dezelfde zijn als de kopmetriek van het rapport (top-1, macro-F1 of coverage bij 95%). → Taak 13: één gedeclareerde **doelmetriek per ontwerp**; tuning en rapportage gebruiken dezelfde; afwijking is een fout, geen optie.

**c. Mislukte runs imputeren met de constante baseline (AMLB §5.1.3).** Falen is niet willekeurig: het correleert met moeilijke taken, dus weglaten vertekent ten gunste van de brekende methode. AMLB imputeert met de constant predictor — bewust streng. → Taak 13/14: een `ABORTED`-rij in een vergelijking krijgt de majority-score, zichtbaar gemarkeerd; plus een **foutentabel per type** (geheugen, tijd, data, implementatie), zoals AMLB §6.4.

**d. Aggregatie over meerdere taken (AMLB §6.1–6.2).** Zodra er meer dan één project of tekstregime is: (1) prestaties **schalen** tussen baseline (0) en beste waargenomen (1), zodat taken vergelijkbaar worden; (2) **rangordes** met Friedman-test en Nemenyi-post-hoc (critical-difference-diagrammen); (3) **Bradley-Terry-bomen** op datasetkenmerken (omvang, aantal klassen, tekstlengte, aandeel duplicaten) om te vinden *wanneer* welke methode wint. Dat laatste is precies de vraag van het testplan ("welke methode wint waar"). → Taak 14: deze drie als rapportblok dat verschijnt bij > 1 project; fase 2/3 levert de taken.

**e. Anytime-prestaties en zoeklogboek (GAMA §3.3, AMLB §5.3.1).** AMLB noemt het ontbreken van anytime-prestaties een beperking; GAMA logt elke geëvalueerde pijplijn met budget en afstamming. → Taak 13: de automatische zoeker logt elke kandidaat met fidelity (steekproefomvang), score en tijdstip; het rapport toont de convergentiecurve (beste score tegen verbruikt budget). Successive halving met **subsampling** (ASHA in GAMA, §3.2.1) is exact ons voorgestelde mechanisme; de parameters n, B, η en de minimale rung worden gedeclareerd.

**f. De winnaar van een zoektocht is optimistisch (proefschrift §2.4.3; Tsamardinos; BBC-CV).** De interne schatting die een model selecteerde is vertekend; nested CV of bootstrap-bias-correctie (BBC-CV) geeft een eerlijker schatting zonder nieuwe data. Wij lossen dit op met de lockbox-promotie, maar die kost een blik op de testset. → Taak 13: **BBC-CV als optionele correctie** op de dev-winnaar, zodat de gebruiker een gecorrigeerde dev-schatting krijgt vóór hij promoveert; het verschil met het testcijfer na promotie wordt gerapporteerd als meting van de correctie.

**g. Ensemble selection als combinator (Caruana et al.; auto-sklearn, GAMA §3.2.2).** Hill-climbing over out-of-fold-voorspellingen, goedkoop en sterk, met pruning van de slechtste modellen tegen overfitting. Wij hebben sinds taak 12 cross-fitted scores. → Taak 13: `ensemble_select` als combinator naast stemmen, RRF en stacking; gefit op dev/out-of-fold, nooit op test.

**h. Contaminatie door meta-learning ≈ contaminatie door LLM-pretraining (AMLB §5.3.3).** AMLB kan auto-sklearn 2 niet zuiver evalueren omdat zijn portfolio op dezelfde publieke datasets is geleerd; de auteurs noemen dat "not solvable in general" en rapporteren de resultaten met voorbehoud. Dat is exact ons argument over LLM's die het Noorse register kennen. → Instructieboek: de parallel benoemen; onze remedies (temporele holdout, informatiebeleid, externe validatie op verse data) zijn verdergaand dan wat AMLB kon doen.

**i. Overfitten op de benchmark (AMLB §5.4).** AMLB erkent dat publieke benchmarkdata niet "ongezien" zijn en heeft geen oplossing behalve omvang en diversiteit. Onze lockbox met teller en promotie is een sterkere maatregel voor één taak. → Niets veranderen; wel in het instructieboek als onderscheid uitleggen.

**j. Curatiecriteria van OpenML-CC18 voor onze gezondheidscheck.** CC18 sluit uit: klassen met < 20 waarnemingen, taken die triviaal oplosbaar zijn (één feature of simpele boom), near-duplicates van andere taken, label-lekkage. → Taak 15 (gezondheidscheck): vlaggen voor **triviale scheidbaarheid** (een simpele baseline haalt ~100%; onze fixture is daar het voorbeeld van), **lekkage via covariaten** (een covariaat die het label bijna perfect voorspelt), en **near-duplicate-datasets** bij meerdere projecten.

**k. Containers voor reproduceerbaarheid (AMLB §4).** AMLB draait elke framework in docker/singularity. Wij leunen op renv en `declares`; de cloud-sandbox liet zien dat R-versie, BLAS en locale toch verschillen geven (D-C1). → Taak 14b/15: een Dockerfile voor de productie-export en voor de poort, zodat "byte-identiek" op een gedefinieerd image geldt.

**l. Resultaten tussen frameworks zonder ablatie zijn niet toe te schrijven (AMLB §5.3.1).** AMLB kan een verschil tussen twee frameworks niet aan één ontwerpkeuze toeschrijven. Onze ladder-aanpak (één verandering per rij) is precies de ablatie die AMLB mist. → Taak 13: de composer waarschuwt als twee rijen in meer dan één bouwsteen verschillen en biedt "tussenrijen" aan.

**m. Resultaten per datum en versie (AMLB §6).** AMLB markeert resultaten met de versie en datum van elk framework. → Taak 14: een banner in elk rapport: "resultaten op <datum>, engine <commit>, modellen <versies>"; gehoste LLM-modellen met hun vingerafdrukken.

---

## 4. Wat we bewust anders doen, en waarom (NSI-context)

| Onderwerp | OpenML / AMLB | Werkbank | Reden |
|---|---|---|---|
| Diepte vs. breedte | veel taken, één meting per taak | één taak, veel treden, gepaarde toetsing, lockbox | een NSI wil weten of dít register automatisch gecodeerd kan worden; breedte komt met fase 2/3 |
| Testset | publiek, onbeperkt te gebruiken | vergrendeld, geteld, alleen na promotie | bescherming tegen stille optimalisatie; in AMLB onmogelijk omdat data publiek zijn |
| Labels | gegeven | **doelgebonden** (audit/train/gold/coding/synthetic-review) met inclusiekansen | mens-in-de-lus is in AMLB afwezig; voor registers is het de kern |
| Eenheid | de rij | de **unieke tekst met gewicht** | registerdata heeft 35–40% duplicaten; AMLB-data zijn i.i.d. per rij |
| Kosten | rekentijd | rekentijd **en LLM-calls/tokens** | de LLM is een terugkerende kostenpost |
| Kwaliteitsniveau | labelniveau | labelniveau **en aggregaatniveau** (klassenaandelen, misclassificatiebias) | het statistische product is een totaal, geen individuele code |
| Vertrouwen | AUC/logloss; kalibratie niet geëvalueerd ("highly dependent on the use case") | kalibratie, coverage bij doelnauwkeurigheid, routing | routing naar codeurs vereist een betrouwbaar vertrouwenssignaal |
| Gegeneraliseerde claims | methode wint over suite | methode wint onder **informatiebeleid** (onderzoek/productie) | LLM-kennis en identificerende velden zijn legitiem in productie, niet in een methodeclaim |

---

## 5. Toevoegingen aan het bouwplan

- **Taak 13**: constraints-blok per ontwerp incl. LLM-budget (3a); één doelmetriek voor tuning én rapport (3b); imputatie van mislukte rijen met majority + foutentabel (3c); zoeklogboek met fidelity en convergentiecurve, ASHA-parameters gedeclareerd (3e); BBC-CV als optionele correctie op de dev-winnaar (3f); `ensemble_select` als combinator (3g); waarschuwing bij rijen die in meer dan één bouwsteen verschillen (3l).
- **Taak 14**: OpenML-achtige run-export (§1); multi-taak-blok met geschaalde prestaties, CD-diagram en Bradley-Terry-boom bij > 1 project (3d); datum/versie-banner (3m).
- **Taak 14b/15**: Dockerfile voor export en poort (3k); gezondheidsvlaggen voor triviale scheidbaarheid, covariaat-lekkage en near-duplicate-datasets (3j).
- **Instructieboek**: de begrippenkaart task/flow/run (§1); de contaminatie-parallel (3h); het verschil tussen benchmark-overfitting en de lockbox (3i); waarom de ladder een ablatie is (3l).

## 6. Open vragen voor jou en de methodologen

1. Resultaten publiceren op openml.org (Noorse data is publiek)? Het maakt WP10-resultaten vindbaar en herbruikbaar; het vraagt een task-definitie op OpenML en een upload per run.
2. OpenML-termen (task, flow, run) als tweede naam in de interface, of alleen in de documentatie?
3. Welke aggregatie wordt de clusterstandaard als meerdere NSI's hun resultaten naast elkaar leggen: rangordes (CD), geschaalde prestaties, of beide?
