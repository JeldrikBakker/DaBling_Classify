# Classification Workbench — specificatie scherm 1: Data en Opzet

Ontwerpprincipe (Krug): het scherm legt zichzelf uit. Eén hoofdactie per deel, goede defaults, geen uitleg-alinea's (uitleg achter `?`), en een stappenbalk bovenaan die toont waar de gebruiker is. Op elk scherm staat dezelfde compacte **statuskaart**: project, sets met rol, totaal en uniek aantal records, overlap, openstaande rode vlaggen. Schermen herhalen die informatie niet; ze voegen hun eigen perspectief toe (scherm 2: per klasse; scherm 4: per run). Scherm 1 bestaat uit twee delen die na elkaar komen: **1A Data** (de data goed krijgen) en **1B Opzet** (de evaluatie eerlijk maken). Beide eindigen met een opgeslagen projectconfig die een script zonder GUI kan draaien.

---

## 1A — Data

### Stap 1: bestanden

- Eén of meer bestanden; per bestand een **rol**: `train`, `dev`, `test`, `referentie`, `ongelabeld`, of `nog te splitsen` (één bestand, splitsing volgt in 1B).
- Formaten: csv/txt (scheidingsteken en encoding worden gedetecteerd en zijn aanpasbaar; kopregel ja/nee), xlsx (werkbladkeuze), parquet, rds, RData (objectkeuze), en een **SQL-databaseverbinding** (DBI/ODBC; tabel of query als bron) met dezelfde kolomkoppeling als bestanden.
- **Niets wordt volledig in het werkgeheugen geladen.** Voorbeeld, tellingen, duplicaten, overlap en labelverdelingen draaien out-of-core (DuckDB/Arrow, of in de database zelf). Het product van scherm 1 is een tabel van **unieke teksten met gewichten en labelverdeling**; pas die gaat later de analyses in, en alleen de gekoppelde kolommen.
- Per bestand vastgelegd: pad, hash, datum, aantal rijen, en voor `referentie` ook **periode** en **classificatieversie** van de codes.
- Meerdere bestanden met verschillende rollen moeten dezelfde kolomkoppeling kunnen krijgen (eenmaal koppelen, toepassen op alle).

### Stap 2: kolommen koppelen

Alleen gekoppelde kolommen worden ingelezen; de rest wordt genegeerd. Rollen:

| Rol | Wat | Bijzonderheden |
|---|---|---|
| **id** | recordsleutel | ontbreekt → wordt aangemaakt, met melding |
| **tekst** | één of meer tekstkolommen | volgorde, en de regel voor samenvoegen (overslaan als identiek); per hiërarchieniveau een tekst mogelijk |
| **naam / identifier** | identificerende tekst | aparte rol; uitgesloten onder informatiebeleid *onderzoek*, toegestaan onder *productie* (scherm 4); privacyvlag: niet naar externe LLM |
| **label** | één of meer labelkolommen | enkel/meervoudig (scheidingsteken of meerdere kolommen); hiërarchisch: kolom per niveau of afleidregel uit één code; restcodes die geen klasse zijn |
| **covariaat** | hulpvariabelen | type (numeriek/categorisch/datum); **beschikbaar op het moment van coderen? ja/nee** (nee → nooit als feature) |
| **tijd** | datum/periode | voor temporele splits en drift |
| **taal** | taalcode per record | anders één taal voor de dataset |
| **split** | bestaande indeling | alleen bij één bestand met rolkolom |

- Live voorbeeld: tien records met de **samengestelde documenttekst** zoals de modellen die gaan zien.
- Gedeeltelijk gelabeld: welke records een label hebben wordt afgeleid en getoond (aantal en aandeel).

### Stap 3: schema-skelet

Codes, hiërarchie (parent of afleidregel) en korte titels. Bron:
- uit de data (titelkolom per code),
- een bestand (code, titel, parent),
- een API (bijv. SSB Klass, Eurostat RAMON) — eenmaal opgehaald, als snapshot met hash bewaard,
- **geen schema** (alleen teksten, eventueel zonder labels → verkenningsmodus later).

Validatie direct na koppelen: labels die niet in het schema voorkomen, codes zonder titel, niveaus die niet kloppen. Rijke beschrijvingen (notes, lange documenten, andere bronnen) horen bij scherm 2 (verrijking).

### Stap 4: datagezondheid (automatisch, scanbaar)

Eén paneel met vlaggen (groen/geel/rood) en per vlag de consequentie:

- lege of zeer korte teksten; tekstlengteverdeling
- duplicaten binnen elke set (exact en genormaliseerd); een **frequentietabel van unieke teksten** (de zeer frequente boilerplate bovenaan, de zeldzame onderaan) om de data op die as te verkennen
- **overlap tussen sets** (train↔test, referentie↔test): aantal en aandeel; per testtekst het aantal keren dat hij in train voorkomt (de continue versie van seen/unseen)
- **inconsistente labels**: identieke tekst met verschillende codes — per unieke tekst de labelverdeling; de spreiding daarvan is de ambiguïteitsmaat en de bovengrens van wat een model kan leren
- labelverdeling, zeldzame klassen (onder 50/100 records), klassen alleen in train of alleen in test
- codes buiten het schema; restcodes
- taaldetectie vs. opgegeven taal
- covariaten: ontbrekende waarden, en de leakage-vraag per covariaat beantwoord

Hoofdactie: **Project opslaan** → `config/<naam>.yml`, geldig volgens het schema, draaibaar zonder GUI.

---

## 1B — Opzet (evaluatieontwerp)

Komt na 1A; defaults zijn zo gekozen dat één klik volstaat. Elke keuze is zichtbaar en gelogd.

### Stap 5: sets vormen of repareren

Op basis van de vlaggen uit stap 4 doet het scherm voorstellen; de gebruiker kiest, de tool legt de consequentie uit:

| Bevinding | Voorstel | Wat de tool erbij zegt |
|---|---|---|
| overlap train↔test | **groepsbewust hersplitsen** (identieke teksten in dezelfde set) | de oorspronkelijke sets blijven als versie bewaard |
| veel duplicaten | **ontdubbelen met gewichten**: identieke teksten worden één rij met frequentiegewicht; bij verschillende labels één rij met labelverdeling | verliest geen informatie; gewogen metrics zijn exact gelijk aan die op de volledige set; modellen zonder gewichten (fastText) worden bij training uitgevouwen of gewogen getrokken |
| scheve of kleine klassen | gestratificeerde splitsing; evaluatiesubsample met minimum per klasse en gewichten | per-klasse-cijfers zijn anders ruis |
| tijdvariabele aanwezig | **temporele split** (train oud, test nieuw) | eerlijker voor productiegebruik; meet drift |
| geen splitsing | train/dev/test uit één bestand, gestratificeerd, vaste seed | dev voor tuning, test vergrendeld |
| inconsistente labels | markeren; optie: uitsluiten van test, behouden in train | bovengrens van wat een model kan leren |
| referentieset overlapt test | uitsluiten van de overlappende records | anders meet je een opzoektabel |

### Stap 6: evaluatieregels

- doelregel (welk niveau; afleiding uit code), uitgesloten restcodes
- **lockbox**: testset vergrendeld met hash en evaluatieteller (zichtbaar)
- evaluatiesubsample: regel, omvang, gewichten naar populatie
- seen/unseen-normalisatie
- bootstrap-instellingen, kalibratiemethode
- **referentieset-gebruik**: opzoektabel (baseline), voorbeeldenpool, extra train — meerdere tegelijk mogelijk, elk expliciet aan/uit

Hoofdactie: **Opzet vastleggen** → splits als geversioneerde id-lijsten met manifest; nooit overschrijven; teller op nul.

---

## Wat het scherm níet doet

- Geen verrijking (scherm 2), geen labelen (scherm 3), geen modellen (scherm 4).
- Geen stilzwijgende keuzes: elke reparatie is een zichtbare, gelogde beslissing.
- Geen data buiten de gekoppelde kolommen in het geheugen of in run-mappen.

## Trunk-test (acceptatie)

Iemand die het scherm cold ziet, kan in vijf seconden zeggen: welk project, of de data al gekoppeld is, wat de volgende hoofdactie is, en waar de rode vlaggen staan.

---

## Wijzigingen na trunk-test ronde 1

- Per bestand **Replace** en **Remove**; het Noorse project is een voorbeeldproject dat verwijderd kan worden.
- Het classificatieblok is volwaardig: bron kiezen (data / bestand upload / API / geen), gevonden niveaus, een tabel met voorbeeldklassen (code, titel, aantal records) en een apart blok **extra beschrijvingen** (notes, documenten, keywordlijsten) dat hier geüpload wordt en op scherm 2 als lagen verschijnt. Alles wat data is komt op één plek binnen.
- De gezondheidscheck is een **knop met voortgang** die in de achtergrond draait; het scherm blokkeert niet.
- Geen "Save project"; **Next** slaat op en gaat door, **Previous** gaat terug. Onderin staat waar het is opgeslagen.
- De lockbox-teller heet "Test set used: n×" met uitleg: elke meting op de testset maakt het eindcijfer iets optimistischer.
- Setup: knop **Apply selected fixes** voert de aangevinkte reparaties uit en toont wat veranderde; Next zet de opzet vast.
- Evaluatieregels: **doelniveau** kiezen en of methoden alleen dat niveau of ook lagere niveaus gebruiken; **steekproefomvang** instelbaar met advies ernaast; informatiebeleid (onderzoek / productie) staat hier.
