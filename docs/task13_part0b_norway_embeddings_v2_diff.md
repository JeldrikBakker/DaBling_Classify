# Task 13 part 0b — Norwegian `embeddings` v2 against v1 (non-class "00" removed)

Rebuilt from the cache only (`scripts/11c_embeddings.R --max-calls 0 --go`, run without an API key in the environment): 2,802 inputs, 2,802 cached, **0 calls**. v1 stays stored.
Concept vectors 87 -> 86 ("00" Uoppgitt gone). Selected (class, term) pairs 776 -> 801, 765 in both. Classes with terms 81 -> 82 (07 gets one). 26 classes change their term set. 344 of 623 code texts change, of which 180 only in the order of the same terms.

Why: "00" was the "other" class in the contrastive selection; without it the contrast of every class changes slightly, and terms near the selection threshold move in or out.

| class | title | terms v1 | terms v2 | removed | added |
|---|---|---|---|---|---|
| 01 | Jordbruk og tjenester tilknyttet jordbruk, jakt og viltstell | 2 | 4 |  | gårdsbruk, oppdrett |
| 07 | Bryting av metallholdig malm | 0 | 1 |  | måtte |
| 10 | Produksjon av nærings- og nytelsesmidler | 9 | 10 |  | kaffe |
| 16 | Produksjon av trelast og varer av tre, kork, strå og flettematerialer, unntatt møbler | 3 | 4 |  | tre |
| 30 | Produksjon av andre transportmidler | 5 | 6 |  | båter |
| 37 | Oppsamling og behandling av avløpsvann | 8 | 10 |  | oppsamling, kommune |
| 38 | Innsamling, gjenvinning og behandling av avfall | 14 | 15 |  | containere |
| 39 | Miljøutbedring, opprydding og lignende aktivitet | 4 | 6 |  | forurensede, jord |
| 41 | Oppføring av bygninger | 11 | 12 |  | oppføring |
| 51 | Lufttransport | 10 | 11 |  | gods |
| 62 | Dataprogrammering, konsulentvirksomhet og andre tjenester tilknyttet informasjonsteknologi | 11 | 13 |  | system, app |
| 65 | Forsikringsvirksomhet, unntatt trygdeordninger underlagt offentlig forvaltning | 7 | 8 |  | beskrevet |
| 66 | Tjenester tilknyttet finansiell virksomhet | 9 | 11 |  | forvaltet, fond |
| 70 | Hovedkontortjenester og administrativ rådgivning | 15 | 15 | administrativ | økonomisk |
| 72 | Forskning og eksperimentell utvikling | 15 | 15 | innovasjon | utvikle |
| 73 | Annonse- og reklamevirksomhet, markedsundersøkelser og PR og kommunikasjonstjenester | 15 | 15 | profilering | markedet |
| 74 | Annen faglig, vitenskapelig og teknisk virksomhet | 7 | 8 |  | illustrasjon |
| 75 | Veterinærtjenester | 15 | 15 | veterinærprodukter | hund |
| 77 | Utleie- og leasingvirksomhet | 5 | 7 |  | utleie, utleige |
| 78 | Arbeidskrafttjenester | 15 | 15 | headhunting | personalutvelgelse |
| 80 | Etterforsknings- og vakttjenester | 15 | 15 | vektertjeneste | alarm |
| 86 | Helsetjenester | 15 | 15 | helserelatert, psykologtjenester, helserelaterte | akupunktur, pasienter, psykisk |
| 88 | Omsorgs- og sosialtjenester uten botilbud | 5 | 8 |  | ungdom, praktisk, utenfor |
| 90 | Kunstnerisk virksomhet og underholdningsvirksomhet | 15 | 15 | konsert | scene |
| 91 | Drift av biblioteker, arkiver, museer og annen kulturvirksomhet | 15 | 15 | dokumentasjon | historisk |
| 96 | Personlig tjenesteyting | 11 | 12 |  | skjønnhet |
