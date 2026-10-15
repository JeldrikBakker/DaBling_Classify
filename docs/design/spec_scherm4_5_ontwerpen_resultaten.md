# Classification Workbench — specificatie scherm 4 (Ontwerpen en draaien) en scherm 5 (Resultaten en rapport)

Scherm 4 is waar de vergelijking **ontworpen** wordt: de gebruiker stelt de rijen van de resultatentabel samen als pijplijnen en laat ze in één keer draaien. Scherm 5 is waar de tabel **gelezen** wordt. De scheiding is bewust: ontwerpen vóór meten is preregistratie, en het ontwerp wordt als geversioneerd bestand opgeslagen voordat er een cijfer bestaat.

---

## Scherm 4 — Ontwerpen en draaien

### 4A — Bouwstenen

| Soort | Voorbeelden | Leert? |
|---|---|---|
| voorbewerking | lowercase, stemming, lemmatisering, samenstellingen splitsen | nee (afgeleid uit train) |
| representatie | tf-idf, BM25, embeddings (model naar keuze) | vocab/IDF uit train |
| klasselagen | titels, notes, discriminatieve termen, LLM-keywords, menselijk, negatief bewijs; gewichten per laag en per niveau | nee |
| methode | majority, **register-opzoek** (referentielijst, exact/fuzzy), cosine (één vector / max over codes), logreg, fastText, kNN op embeddings, RAG (LLM kiest uit kandidaten) | ja / nee per methode |
| combinator | stemmen, RRF, stacking, reranker (LLM of model) | stacking en reranker: **ja** |
| conditie | drempel op score of gekalibreerde kans, "niet gevonden", top-k-shortlist | drempel: **tuningparameter** |

### 4B — Grammatica

- `A -> B` : na elkaar (voorbewerkingsketen, of cascade als B alleen draait op wat A overlaat)
- `A + B` : parallel, altijd gevolgd door `-> combinator`
- `B (< 0.8)` : conditie — B krijgt de records waarvoor de score van de vorige stap onder 0,8 ligt (of: `(niet gevonden)`, `(top 10)`)
- Presets: de standaardladder, het Noorse deliverable, "alleen baselines"

Voorbeelden (rijen van de tabel):
```
majority
tf-idf
stemming -> tf-idf
stemming -> klasselagen[titels+notes+llm] -> tf-idf(max over codes)
register -> logreg -> RAG (< 0.8)
cosine (top 10) -> RAG
logreg + fastText + BM25 -> reranker(llm)
```

Twee invoerwijzen die hetzelfde object opleveren: een **bouwer** (klikken, voor wie de termen niet kent) en een **tekstveld** met de grammatica. Het scherm tekent de geparsede pijplijn als diagram, met per stap: leert ja/nee, op welke split gefit, geschatte LLM-calls. Ongeldige pijplijnen (reranker zonder `+`, conditie zonder score) worden uitgelegd, niet geweigerd zonder reden.

### 4B-bis — Informatiebeleid per ontwerp

Twee betekenissen van "lekkage" worden uit elkaar gehouden. **Evaluatielekkage** (testinformatie in training of tuning) is in geen enkele modus toegestaan: zij maakt de schatting van de productiekwaliteit onbruikbaar. **Informatiegebruik** is een keuze per ontwerp:

| Beleid | Toegestaan | Waarvoor |
|---|---|---|
| **onderzoek** | geen identificerende velden (naam), referentielijst alleen als baseline, resultaten gelden als methodeclaim | generaliseerbaarheid van methoden, rapporten over methoden |
| **productie** | alles wat beschikbaar is op het moment van coderen: naam, referentielijst als feature en voorbeeldenpool, covariaten, LLM-kennis | het beste model voor dít register |

De evaluatieregels (splits, lockbox, gepaarde toetsing) zijn in beide gelijk. Elke rij en elk rapport draagt het beleid als label. In productiemodus adviseert het scherm een **temporele holdout** van de nieuwste records als testset: een LLM dat het register kent scoort op oude records beter dan op nieuwe, en nieuwe records zijn wat in productie gecodeerd wordt.

Optionele bouwsteen **ontkenningsproef**: de tekst en een genegeerde variant worden beide gescoord; het teken van het verschil dient als signaal in een cascade of als vlag voor handmatige review. Tegenhanger aan de klassekant is de laag negatief bewijs (scherm 2).

### 4C — Regels die het scherm afdwingt

- **Zelfde opzet voor elke rij**: splits, subsample, metrics, gepaarde toetsing — uit scherm 1B; niet instelbaar hier.
- **Lerende stappen fitten op train; drempels en combinators op dev** (of kruisgewijs binnen train). Automatisch; het rapport vermeldt het.
- **Verkennen op dev.** Standaard draait alles op dev (snelle modus: subsample van dev). De testset wordt alleen gebruikt voor **gepromoveerde** pijplijnen (zie 5C). Lockbox-teller zichtbaar.
- **Het ontwerp wordt opgeslagen vóór het draaien** (`experiments/<naam>_v<n>.yml`): rijen, presets, splits-versie, lagen-versies, seed. Wijzigen na het draaien = nieuwe versie.
- **Kosten vóór de klik**: per rij de geschatte rekentijd en LLM-calls (uit de doorvoermetingen); totaal onderaan.
- Cascades rapporteren per fase: welk deel is waar gecodeerd, met welke kwaliteit per fase.

### 4D — Automatisch zoeken

Voor wie niet weet wat de bouwstenen betekenen: één knop, één instelling (**tijdbudget**).
- Zoekruimte: de grammatica met de beschikbare lagen en methoden, met vaste presets als startpunt.
- **Multi-fidelity**: alle kandidaten op een klein sample, onderste helft weg, sample verdubbelen, herhalen tot het budget op is (successive halving).
- Alles op dev. Het logboek bewaart elke kandidaat met zijn cijfers; de winnaar wordt een gewone rij in het ontwerp en gaat daarna door de promotiestap naar test.
- Het scherm toont de ladder terwijl hij groeit, en waarschuwt bij de winnaar: "gekozen uit N kandidaten; verwacht dat het testcijfer lager is".

### 4E — Draaien en voortgang

- Eén hoofdknop: **Draai ontwerp**. Eén achtergrondjob tegelijk, app-breed zichtbaar.
- Voortgang per rij en per stap, met ETA uit de doorvoermetingen; rijen verschijnen in scherm 5 zodra ze klaar zijn.
- Annuleren laat afgeronde rijen staan en markeert de rest als niet gedraaid.
- Elke rij = een run-map (config, seed, versies, hardware, timings, LLM-stats), zoals nu.

---

## Scherm 5 — Resultaten en rapport

### 5A — De tabel zoals ontworpen

De rijen van scherm 4, in dezelfde volgorde, met de **drie eerste getallen**: top-1, top-10 en coverage bij 95 % accuratesse (gewogen, met CI), daarna macro-F1, kosten (seconden per 1 000 records, LLM-calls per record) en de split waarop gemeten is (dev / test). Dev- en testcijfers naast elkaar voor gepromoveerde rijen. Leesbare namen; technische id op aanvraag.

### 5B — Verdieping per rij en tussen rijen

- per rij: seen/unseen, per-klasse-tabel, confusiematrix (top-20), kalibratie, coverage-curve, `00`-blok, voor cascades per fase
- tussen rijen: gepaarde verschillen met CI en tekenovereenstemming, kies twee rijen
- **routing als één schuif**: drempel op de gekalibreerde score; direct zichtbaar: % automatisch, verwachte restfout in het auto-deel, aantal naar handmatig — en de knop om daar een `audit`-batch van te maken (scherm 3)
- **aggregaatblok**: voorspelde vs. ware klassenverdeling en de misclassificatiebias op totalen (het statistiekniveau)
- experimentlogboek: alles wat geprobeerd is, inclusief de automatische zoeker, met split en datum

### 5C — Promoveren naar de eindmeting

Een korte lijst rijen expliciet promoveren → éénmalige meting op de vergrendelde testset, met teller. Het verschil dev–test wordt getoond als optimisme-indicatie. Zonder promotie bestaat er geen testcijfer.

### 5D — Rapport

**Maak rapport** → Quarto-rapport met: het ontwerp letterlijk (de pijplijnregels, versies van lagen en splits), de tabel, de verdiepingen, de prompts verbatim, het aggregaatblok, het foutenraamwerk ingevuld, de hardware, en een handtekeningblok (analist, methodoloog). Exporteerbaar als HTML/PDF/Word; het rapport is het enige artefact met het stempel "gevalideerd", en alleen voor gepromoveerde rijen.

---

## Wat deze schermen níet doen

- Geen testcijfer zonder promotie; geen stille drempelkeuze op test.
- Geen rij zonder opgeslagen ontwerp vooraf.
- Geen winnaar zonder het logboek van de verliezers.

## Trunk-test

Scherm 4: iemand ziet in vijf seconden welke rijen er klaarstaan, wat ze gaan kosten en waar de knop zit. Scherm 5: welke rij de beste is, op welke split dat gemeten is, en hoeveel records bij de gekozen drempel naar de mens gaan.

---

## Wijzigingen na trunk-test ronde 1

- Het tekstveld **parseert live**; "What will run" is altijd actueel. Geen aparte knop.
- **Presets** zijn vooraf gevulde ontwerpen (standaardladder, Noors deliverable, alleen baselines); kiezen laadt de rijen; **Save as preset** bewaart een eigen ontwerp onder een naam als geversioneerd bestand.
- De **bouwer** is een rij knoppen per bouwsteen die tekst invoegen op de cursorpositie — voor wie de grammatica niet wil typen; beide wegen leveren hetzelfde object.
- **Voortgang**: bij Run kleurt elke rij onder "What will run" in terwijl hij draait; het kostenvak wordt een statusvak met timer, huidige rij, huidige stap (fitten op train / tunen op dev / voorspellen / metrics), percentage en ETA. Na afloop: "Done, rows are in Results".
- Previous/Next, met het informatiebeleid zichtbaar in de navigatiebalk.
- Scherm 5: de promotieknop telt de aangevinkte rijen ("Promote 3 rows to the test set"); gepromoveerde rijen tonen dev → test naast elkaar. De inhoud van het rapport staat als lijst naast de knop.
