# Classification Workbench — specificatie scherm 2: Verrijken

Ontwerpprincipe zoals scherm 1: statuskaart bovenaan, één hoofdactie per deel, uitleg achter `?`, elke actie gelogd en geversioneerd. Scherm 2 werkt uitsluitend op de **tabel van unieke teksten** en het **schema-skelet** uit scherm 1, en levert **lagen** op: geversioneerde artefacten die in scherm 4 per run aan of uit gezet worden. Niets op dit scherm is een stille wijziging; elke laag heeft een herkomst, een versie en een kostenrecord.

Projectbrede afspraak: interface-taal (Engels standaard; Nederlands en Duits via i18n, uitbreidbaar) en data-taal (per project, uit de config) zijn gescheiden. Prompts en voorbewerking volgen de data-taal.

---

## 2A — Overzicht per klasse

Wat het scherm toevoegt aan de statuskaart: een tabel per klasse met aantal records en unieke teksten, lengte van de huidige beschrijving, welke lagen er al zijn, en een vlag voor klassen die alleen een titel hebben. Dit is de kaart van waar verrijking nodig is. Sorteerbaar op zeldzaamheid en op magerte van de beschrijving.

## 2B — Voorbewerking van tekst (gratis, eerst)

Per project instelbaar, met voorbeeld vóór/na op tien teksten:
- kleine letters, interpunctie, cijfers, stopwoorden (per taal)
- **stemming** (Snowball per taal) of **lemmatisering** (taalmodel per taal; zwaarder, nauwkeuriger)
- **samenstellingen splitsen** voor Germaanse talen (Noors, Nederlands, Duits) — apart aan/uit, want het is voor deze talen vermoedelijk de grootste winst na stemming
- n-gramkeuze (woord, karakter)

Alles wat uit data wordt afgeleid, komt uit **train** (en eventueel referentie), nooit uit dev of test. Het scherm toont die regel niet als tekst maar als een vergrendelde bronkeuze.

## 2C — Klassebeschrijvingen: bronnen en lagen

Elke klasse heeft een gelaagde beschrijving. Lagen:

| Laag | Herkomst | Hoe gemaakt |
|---|---|---|
| **titels** | schema-skelet (scherm 1) | gegeven |
| **officiële notes** | bestand of API; `includes` en `excludes` apart | gekoppeld op code; bij ontbreken overerving van de ouder (instelbaar) |
| **uit gelabelde data** | train(+referentie) | termen met een **discriminatieve maat** (log-odds tegen de rest, chi-kwadraat), niet op frequentie; aantal en drempel instelbaar |
| **LLM-keywords** | prompt (geversioneerd), model, parameters | per code; velden keywords / typische beschrijvingen / `excluded`; cache |
| **LLM-embeddings** | embeddingmodel | klasseconcept als vector: uit beschrijving en/of uit gelabelde voorbeelden; keywordselectie contrastief (dicht bij deze klasse, ver van andere) |
| **menselijk** | gebruiker | aanvullingen per klasse (synoniemen, toelichting, voorbeelden, uitsluitingen), met naam, datum en reden |
| **synthetische voorbeelden** | LLM, prompt geversioneerd | per (zeldzame) klasse voorbeeldteksten in registerstijl uit titel, notes en uitsluitingen; **alleen bruikbaar na codeursbeoordeling** (scherm 3, doel `synthetic-review`); **alleen voor train**, nooit in eval/audit/goud; elke tekst wordt tegen de tabel van unieke echte teksten (incl. test) ontdubbeld — een match is lekkage en wordt geschrapt en geteld; het rapport toont per klasse het aandeel synthetisch in train en een ablatie met/zonder op de audit |

Koppeling van bronnen aan codes gebeurt op code; mismatches (codes zonder bron, bronnen zonder code, versieverschil van de classificatie) worden getoond en moeten opgelost of expliciet genegeerd worden.

**Overlapcontrole — verplicht voor elke laag.** Na het aanmaken of wijzigen van een laag berekent het scherm per term in hoeveel klassen hij voorkomt en toont een overlapmatrix tussen klassen. Termen in meer dan één klasse krijgen een keuze: behouden, afzwakken (gewicht), schrappen, of — bij LLM-lagen — een tweede prompt die de term aan de best passende klasse toewijst. Dit is de uitwerking van het principe: een term versterkt een klasse alleen als hij niet ook bij andere hoort.

**Negatief bewijs.** De `excludes`-notes en het `excluded`-veld van de LLM zijn een eigen laag met negatief gewicht; ze worden nooit als positieve tekst meegenomen (de les uit de Noorse notes-trede).

**Menselijke laag — waarschuwing in het scherm.** Aanvullingen mogen komen uit vakkennis en uit het bekijken van train- of dev-records. Bij elk getoond voorbeeldrecord staat uit welke set het komt; voorbeelden uit test worden niet getoond op dit scherm. Wie termen uit testfouten toevoegt, tunet op de testset.

**Gewichten.** Per laag een gewicht, en bij hiërarchische beschrijvingen een gewichtsvector per niveau (presets: gelijk; 1-2-3; 2-4-8; vrij instelbaar). Beide zijn experimentvariabelen die scherm 4 per run kan variëren; de representatie zelf (één vector per klasse versus max over codes) eveneens.

## 2D — Verrijking van de tekstdata

- Werkt per unieke tekst; boven de knop staat het aantal unieke teksten, het aantal dat al in de cache zit, en de **geprojecteerde tijd en tokens** op basis van een meting op honderd teksten.
- Doel: standaard de evaluatiesubsample; de volledige set alleen na bevestiging met projectie.
- Prompt geversioneerd, classificatie-agnostisch (afgedwongen: het scherm controleert de prompttekst op classificatienamen en codelijsten en weigert), taal uit de config, output via JSON-schema met velden hoofdactiviteit / genormaliseerde tekst / keywords / bijzaken / taal.
- Keuze welke velden in de documenttekst gaan (hoofdactiviteit + keywords; genormaliseerde zin; alles) — als laag, zodat scherm 4 ze vergelijkt.

## 2E — Inspectie: wat heeft de verrijking gedaan?

Elke laag heeft een inspectiepaneel, want hier ging het in het Noorse project tweemaal mis voordat iemand keek:
- twintig willekeurige vóór/na-voorbeelden, met de set waaruit ze komen
- automatische checks met vlaggen: lege velden, taal afwijkend van de config, **padding** (herhaalde of generieke termen; verdeling van het aantal termen), classificatietermen of codes in de output, overlap met andere klassen (2C), termen uit de `excludes` die alsnog positief zijn meegenomen
- kostenrecord: calls, tokens, tijd, cache-aandeel, mislukkingen

Een laag kan pas in scherm 4 gebruikt worden als de inspectie is bekeken (een vinkje "gezien", gelogd met datum).

## 2F — Verkenningsmodus (geen schema)

Als scherm 1 "geen schema" heeft gekozen: clusteren op embeddings, per cluster voorbeelden en een LLM-voorstel voor naam en omschrijving → **concept-schema**, dat de gebruiker redigeert (samenvoegen, splitsen, hernoemen). Het resultaat is een schema-skelet dat terug naar scherm 1 gaat; pas daarna is er een project met klassen. Uitkomsten uit deze modus zijn nooit "geclassificeerde data".

---

## Wat het scherm níet doet

- Geen modellen draaien, geen metrics (scherm 4); geen labelen (scherm 3).
- Geen afleiding uit dev of test, en geen voorbeelden uit test in beeld.
- Geen laag zonder herkomst, versie, kostenrecord en inspectie.

## Trunk-test (acceptatie)

Iemand die het scherm cold ziet, kan in vijf seconden zeggen: welke lagen er zijn voor dit project, welke klassen mager beschreven zijn, wat een verrijking gaat kosten vóór hij erop klikt, en waar hij ziet wat de vorige verrijking heeft gedaan.

---

## Wijzigingen na trunk-test ronde 1

- Twee tabbladen: **Classes** (eerst) en **Texts**. Schoonmaken (lowercase, stemming, lemmatisering, samenstellingen splitsen) staat onder Texts met een eigen **Apply**; verrijking van klassen onder Classes met **Apply layers**. De twee lopen niet meer door elkaar.
- De klassentabel is het werkblad: beschrijving bewerken, tekst toevoegen, klasse aanmaken, en bij zeldzame klassen **synthetische voorbeelden genereren** — alles als menselijke of synthetische laag met herkomst. Een aparte knop "add human additions" bestaat niet meer.
- Per klasse een hint wat helpt: grote klassen baat bij schoonmaken, kleine bij verrijking of synthetische data.
- Lagen zijn schakelaars in één tabel; LLM-lagen draaien na Apply in de achtergrond met voortgang.
- Previous/Next op beide tabbladen.
