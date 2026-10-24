# Classification Workbench — specificatie scherm 3: Labelen

Twee gebruikers, twee gezichten. De **beheerder** maakt batches, kent toe en bewaakt kwaliteit; de **codeur** ziet alleen zijn wachtrij en de codeerkaart. Statuskaart en stappenbalk zoals op de andere schermen. Alles op dit scherm werkt per **unieke tekst** (met gewicht) uit scherm 1.

Kernregel die alles ordent: **elke batch heeft een doel**, en het doel bepaalt de trekking en het toegestane gebruik van de labels.

> **Besluit reviewer (taak 12, 2026-10-24): `eval` is samengevoegd met `audit`.** Er zijn vier doelen: `audit`, `train`, `gold`, `synthetic-review`. Een `audit` wordt getrokken uit de populatie waarop het model wordt toegepast, of uit de testsplit als alles gelabeld is; de rij `eval` hieronder geldt daarmee voor `audit`.

> **Besluit reviewer (taak 12 deel A-review, 2026-10-24): vijfde doel `coding`; het audit-kader is het automatisch gecodeerde deel.** `coding` = handmatig coderen van gerouteerde records (score < t): geen kanssteekproef (geen π), nooit een kwaliteitscijfer; de labels gaan naar de referentieset en de train-pool; modus vrij (suggesties toegestaan en geregistreerd). Purpose card: *Code routed records*. Een `audit` (met drempel) wordt getrokken uit de units met score ≥ t, PPS binnen strata als standaard (SRS als optie, met het design-effect in het advies), met een verhoogde kans vlak boven t; "π = 1 onder t" vervalt als audit-regel — onder t wordt gecodeerd, niet geaudit. Minimum per klasse standaard 5; het omvangadvies toont de halfbreedte mét en zónder minimum.

| Doel | Trekking | Gebruik van de labels | Suggesties zichtbaar? |
|---|---|---|---|
| `train` | vrij: onzekerheid, nabij drempel, onenigheid tussen modellen, zeldzame klassen | model verbeteren; referentielijst | mag (geregistreerd) |
| `eval` | kanssteekproef, inclusiekans per record opgeslagen | kwaliteit en drempel meten; gouden set | **nee (blind)** |
| `audit` | kanssteekproef binnen het automatisch gecodeerde deel | restfout in het auto-deel; drempelbevestiging | **nee (blind)** |
| `coding` | de gerouteerde units (score < t), grootste eerst; geen π | referentieset en train-pool; nooit een kwaliteitscijfer | mag (geregistreerd) |
| `gold` | handmatig gekozen of uit `eval` | referentie voor codeurs en voor het ankereffect | nee |
| `synthetic-review` | alle gegenereerde teksten van een synthetische laag (scherm 2) | codeur beoordeelt per tekst: geloofwaardig voor deze klasse? accepteren / afwijzen / aanpassen; alleen geaccepteerde gaan naar train; afwijzingspercentage = kwaliteitsmaat van de generator | n.v.t. (de klasse is gegeven) |

---

## 3A — Beheerder: batches en toekenning

**Batch maken.** Doel kiezen; steekproefontwerp per doel:
- `eval`/`audit`: binnen het automatisch gecodeerde deel (score ≥ t; zonder routering de hele populatie): gestratificeerd op klasse met minimum per klasse, PPS binnen strata (standaard) of SRS; óf **drempel-gewogen** (inclusiekans ∝ omvang × g(s), g = 1 bij t, lineair dalend naar g_min ver erboven) — alle inclusiekansen worden opgeslagen en de evaluatie weegt ermee terug; *(oorspronkelijk: "inclusiekans 1 onder de drempel" — vervallen, zie besluit boven)*
- `coding`: de units onder t, geen kanssteekproef;
- `train`: onzekerheid, afstand tot drempel, onenigheid tussen modellen, zeldzame klassen, random — combineerbaar;
- advies over omvang: benodigd aantal voor de gewenste CI-breedte, per klasse.

**Toekennen aan codeurs** met een instelbare **overlapfractie** (bijv. 20% dubbel gecodeerd) voor intercodeursbetrouwbaarheid; **gouden items** gemengd door de batch; codeurs zien elkaars labels niet.

**Bewaken.** Voortgang per codeur, IAA per batch (Cohen's kappa, Krippendorff's alfa) en per codeur over de tijd, gouden-itemscore, gemiddelde tijd per label, aandeel "niet codeerbaar". **Adjudicatie** van onenigheid: derde beslisser of gesprek; uitkomst geversioneerd.

**Codebook.** Versie zichtbaar; bij wijziging een lijst van labels die herzien moeten worden.

## 3B — Codeur: de codeerkaart

Links de tekst (met gewicht: "dit label geldt voor 14.644 records"), covariaten die bij coderen beschikbaar zijn, en de set waaruit het record komt.

Rechts de keuze:
- **suggesties** (als het doel ze toestaat): top-5 van het gekozen model of de RAG/LLM-pijplijn, met **redenering** en score; één klik om te kiezen;
- **zoeken**: lexicaal en semantisch in de klassebeschrijvingen én in de **referentielijst** ("hoe is dit eerder gecodeerd");
- **hiërarchisch** drill-down (eerst het zekere niveau); **multilabel** met primair/secundair;
- bij het kiezen van een label: de beschrijving en voorbeelden van dat label;
- altijd: **"niet codeerbaar"**, **"ambigu"**, en een commentaarveld;
- sneltoetsen; "weet niet, later" zet het record terug in de wachtrij.

**Drie modi** (per batch ingesteld, per label geregistreerd):
1. **blind** — geen suggestie; verplicht voor `eval`, `audit`, `gold`;
2. **eerst zelf, dan suggestie** — codeur kiest, ziet daarna de suggestie en bevestigt of wijzigt; beide keuzes worden opgeslagen (de experimentele variant);
3. **suggestie vooraf** — snelste modus; label geregistreerd als "met voorkennis".

## 3C — Herkomst en uitkomsten

Per label opgeslagen: codeur, tijdstip, batch, doel, modus, zichtbare suggesties en hun rangorde, of het label een suggestie was of zelf gekozen/gezocht, duur, codebook-versie, commentaar.

Afgeleide uitkomsten, automatisch:
- **ankereffect**: overeenstemming met goud in blinde versus niet-blinde modus;
- **codeurskwaliteit** en drift over de tijd;
- **ambiguïteit per klasse**: aandeel "ambigu"/"niet codeerbaar" en de labelverdeling bij overlap;
- **referentielijst** groeit met elk gevalideerd label, met ronde en doel, zodat lekkage naar test controleerbaar blijft.

**Pools, geen extra splits.** Train, dev en test blijven de enige splitsing van de gelabelde data. Daarnaast één pool: de **gouden set**, waarin alle `eval`-, `audit`- en `gold`-labels terechtkomen — alleen meten, nooit trainen. `train`-labels gaan naar train en tellen nooit mee in een cijfer. Audit-steekproeven worden getrokken uit de ongelabelde populatie waarop het model wordt toegepast (de externe validatie), niet uit de splits. Hergebruik van oude auditlabels voor training is een expliciete optie met waarschuwing, niet de default.

**De LLM als extra beoordelaar.** Op elke overlap-batch codeert de LLM blind mee. Gerapporteerd: overeenstemming LLM–codeur naast codeur–codeur (het menselijke plafond), beide tegen de gouden set, en LLM–codeur-onenigheid als selectiesignaal voor de volgende `train`-batch. Alleen op blinde labels: een codeur die de suggestie heeft gezien is geen onafhankelijke beoordelaar.

## 3D — De iteratieve lus (met scherm 4)

Per ronde: model draaien → `audit`-kanssteekproef labelen (blind, inclusiekansen opgeslagen) → kwaliteit en drempel meten op die steekproef → `train`-batch gericht labelen → hertrainen. Regels die het scherm afdwingt:
- een **vergrendelde holdout** die nooit voor selectie, training of drempelkeuze wordt gebruikt;
- elke ronde een **verse** `audit`-steekproef; de drempel van ronde n wordt pas vertrouwd als de audit van ronde n+1 hem bevestigt (meten op wat nog niet gezien is);
- `train`-labels tellen nooit mee in een kwaliteitsschatting;
- een **labelbudget** en een leercurve (kwaliteit per ronde tegen aantal labels) met een stopregel op de audit, met betrouwbaarheidsinterval.

---

## Wat het scherm níet doet

- Geen kwaliteitscijfer uit gericht getrokken labels, nooit.
- Geen suggesties bij `eval`/`audit`/`gold`.
- Geen label zonder herkomst.

## Trunk-test

Een codeur ziet in vijf seconden: wat hij moet coderen, hoeveel er nog zijn, welke modus geldt, en waar hij een klasse opzoekt. Een beheerder ziet: welke batches lopen, de IAA, en of de huidige ronde klaar is om het model te hertrainen.

---

## Wijzigingen na trunk-test ronde 1

- **New batch** opent een formulier; het doel wordt gekozen uit vijf kaarten in gewone taal: *Measure quality (audit)*, *Improve the model (train)*, *Code routed records* (taak 12), *Build a gold set*, *Check synthetic texts* — elk met één zin wat het is en waarom je het kiest. Daarna omvang (met advies), codeurs, overlap en gouden items.
- De codeerkaart toont in de niet-blinde modi de **LLM-suggesties als top-5 met score en redenering**, duidelijk gescheiden van de zoekresultaten; welke suggesties zichtbaar waren wordt per label vastgelegd. In blindmodus is het blok afwezig, niet verborgen.
- Dit scherm moet in de praktijk met codeurs getest worden vóór de bouw.
