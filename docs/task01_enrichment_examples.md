# Task 01 — enrichment examples (doc_enrich_v0.1, qwen3:14b)

20 input -> output pairs for human inspection. Descriptive only; flag only obvious
breakage (empty fields, wrong language, refusal, classification codes / NACE terms).

## Example 1 (orgnr 924005661, language Bokmål)

**Input:**

> Kjøp/salg og distribusjon av olivenolje på julemarked og Internett.

**normalised_text:**

> Bedriften kjøper og selger olivenolje, og distribuerer den gjennom julemarked og internett.

**keywords:** kjøp/salg, distribusjon, olivenolje, julemarked, internett
**input_language:** no

## Example 2 (orgnr 924771402, language Bokmål)

**Input:**

> Virksomhetsutvikling, rådgivning og andre konsulenttjenester.

**normalised_text:**

> Virksomheten tilbyr utvikling av virksomheter, rådgivning og andre konsulenttjenester.

**keywords:** virksomhetsutvikling, rådgivning, konsulenttjenester, bedriftsutvikling, konsulentvirksomhet
**input_language:** no

## Example 3 (orgnr 996834883, language Bokmål)

**Input:**

> Eie og viderutvikle tomter og eiendommer.
> Utvikle, eie og drifte fast eiendom.

**normalised_text:**

> Bedriften eier og utvikler tomter og eiendommer, og utvikler, eier og driver fast eiendom.

**keywords:** eiendom, tomter, utvikling, drift, fast eiendom, eierskap
**input_language:** no

## Example 4 (orgnr 922196044, language Bokmål)

**Input:**

> Byggevirksomhet, nybygg, rehabilitering og rådgivning.

**normalised_text:**

> Virksomheten utfører byggearbeid, både nybygg og rehabilitering, samt gir rådgivning innen byggebransjen.

**keywords:** byggevirksomhet, nybygg, rehabilitering, rådgivning, byggebransje
**input_language:** no

## Example 5 (orgnr 924692472, language Bokmål)

**Input:**

> Å være et investeringsselskap, herunder investeringer i aksjer, andeler i selskap etter selskapsloven og utenlandske selskaper, obligasjoner, fast eiendom og annet som står i naturlig forbindelse med dette.

**normalised_text:**

> Selskapet er et investeringsselskap som gjør investeringer i aksjer, andeler i selskaper etter selskapsloven og utenlandske selskaper, obligasjoner, fast eiendom og andre formuer som er naturlig forbundet med dette.

**keywords:** investeringsselskap, aksjer, andeler, obligasjoner, fast eiendom, utenlandske selskaper, formuer, investeringer
**input_language:** no

## Example 6 (orgnr 898432882, language Bokmål)

**Input:**

> Utleievirksomhet/næringseiendom.
> Eie og utleie av næringseiendom som selskapet eier.

**normalised_text:**

> Selskapet eier og leier ut næringsbygg som de selv eier.

**keywords:** næringsbygg, eiendom, utleie, eie, næringsdrivende eiendom
**input_language:** no

## Example 7 (orgnr 932016427, language Bokmål)

**Input:**

> Frisering og skjønnhetspleie.

**normalised_text:**

> Bedriften tilbyr frisering og skjønnhetspleie.

**keywords:** frisering, skjønnhetspleie, hårpleie, kosmetikk, behandling, salon, tilbud, service
**input_language:** no

## Example 8 (orgnr 836194802, language Nynorsk)

**Input:**

> Bilpleie. Bilvask.
> Tilby bilpleietjenester, herunder, men ikke begrenset til, vask, polering, lakkrens, rustbeskyttelse og andre tjenester som forbedrer og opprettholder bilens utseende.

**normalised_text:**

> Bilpleie og bilvask tilbys, inkludert vask, polering, lakkrens, rustbeskyttelse og andre tjenester som forbedrer og opprettholder bilens utseende.

**keywords:** bilpleie, bilvask, polering, lakkrens, rustbeskyttelse, bilvasktjenester, utseendeopprettelse
**input_language:** no

## Example 9 (orgnr 814015912, language Bokmål)

**Input:**

> Eierskap inn IT eller annen virksomhet.
> Eie et eller flere selskaper i sammenheng med utvikling av it løsninger.

**normalised_text:**

> Bedriften eier ett eller flere selskaper som er knyttet til utvikling av IT-løsninger.

**keywords:** IT-løsninger, selskapsdrift, eierskap, utvikling, IT-utvikling
**input_language:** no

## Example 10 (orgnr 932455447, language Nynorsk)

**Input:**

> Reparasjon av maskiner til landbruk/skogbruk, bygg- og anlegg og industri ellers.

**normalised_text:**

> Bedriften utfører reparasjon av maskiner brukt i landbruk og skogbruk, samt bygg- og anleggsnæringen og industrielle sektorer.

**keywords:** maskiner, reparasjon, landbruk, skogbruk, bygg- og anlegg, industri, vedlikehold, maskinreparasjon, teknisk service, maskinverksted
**input_language:** no

## Example 11 (orgnr 911800829, language Bokmål)

**Input:**

> Å eie aksjer i andre selskaper.
> Eie aksjer i andre selskaper, samt virksomhet som står i naturlig sammenheng med dette.

**normalised_text:**

> Virksomheten består i å eie aksjer i andre selskaper samt å drive virksomhet som er naturlig knyttet til dette.

**keywords:** aksjeeierskap, selskapsdrift, finansiering, invesering, eierstruktur, kapitalforvaltning, selskapsforhold, økonomisk virksomhet
**input_language:** no

## Example 12 (orgnr 990298661, language Bokmål)

**Input:**

> Kjøp, salg, utleie og utvikling av fast eiendom og hva som hermed står i forbindelse samt investering i andre seskaper.
> Eiendomsvirksomhet, herunder erverv, utvikling, drift, utleie og salg av fast eiendom og annet som hører naturlig sammen med dette.

**normalised_text:**

> Bedriften er opptatt av kjøp, salg, utleie og utvikling av fast eiendom samt investeringer i andre selskaper. Virksomheten omfatter erverv, utvikling, drift, utleie og salg av fast eiendom og tilhørende aktiviteter.

**keywords:** fast eiendom, kjøp, salg, utleie, utvikling, investering, eiendomsvirksomhet, drift, selskaper, erverv
**input_language:** no

## Example 13 (orgnr 883245342, language Bokmål)

**Input:**

> Butikkhandel med blomster.
> Drive blomsterbutikk med de ting det medfører, samt å delta i andre selskaper innenfor samme bransje.

**normalised_text:**

> Butikken selger blomster og er involvert i andre selskaper innen samme bransje.

**keywords:** blomsterbutikk, blomster, handel, selskaper, bransje
**input_language:** no

## Example 14 (orgnr 917445710, language Bokmål)

**Input:**

> Naprapati, fysikalsk behandling, forebyggende trening og rehabilitering ved ulike smertetilstander i bevegelsesapparatet, samt annen virksomhet som står i nær tilknytning til dette.

**normalised_text:**

> Naprapati, fysisk behandling, forebyggende trening og rehabilitering ved ulike smertetilstander i bevegelsesapparatet, samt andre virksomheter som er knyttet til dette feltet.

**keywords:** naprapati, fysisk behandling, forebyggende trening, rehabilitering, smertetilstander, bevegelsesapparat, helsevesen, fysioterapi
**input_language:** no

## Example 15 (orgnr 913752996, language Bokmål)

**Input:**

> Samle båtfolk og andre interesserte i en organisasjon som skal ivareta båtlivets interesser, samt skape ei trygg havn og et godt milø.

**normalised_text:**

> Organisasjonen samler sammen båtfolk og andre interesserte for å ivareta båtlivets interesser, samt skape en trygg havn og et godt miljø.

**keywords:** båtfolk, organisasjon, båtlivets interesser, trygg havn, godt miljø
**input_language:** no

## Example 16 (orgnr 920236235, language Bokmål)

**Input:**

> Frisørtjenester og skjønnhetspleie.
> Levere frisørtjenester og drive skjønnhetspleie.

**normalised_text:**

> Bedriften tilbyr frisørtjenester og utfører skjønnhetspleie.

**keywords:** frisørtjenester, skjønnhetspleie, hårpleie, kosmetikk, behandlingstjenester
**input_language:** no

## Example 17 (orgnr 997106814, language Bokmål)

**Input:**

> Import og salg av datamaskiner, elektronikk og kommunikasjonsutstyr fra Kina.

**normalised_text:**

> Bedriften importerer og selger datamaskiner, elektronikk og kommunikasjonsutstyr fra Kina.

**keywords:** import, salg, datamaskiner, elektronikk, kommunikasjonsutstyr, Kina
**input_language:** no

## Example 18 (orgnr 924520132, language Bokmål)

**Input:**

> Drift og utleie av eiendommer for andre enn selskapet.
> Drift og utleie av eiendom og andre produkter/tjenester som naturlig hører sammen med dette, herunder å delta i andre selskaper med lignende virksomhet.

**normalised_text:**

> Virksomheten omfatter drift og utleie av eiendommer for andre enn selskapet, samt drift og utleie av eiendommer og andre produkter eller tjenester som naturlig hører sammen med dette. Dette inkluderer også deltagelse i andre selskaper med lignende virksomhet.

**keywords:** drift, utleie, eiendommer, tjenester, selskapsdeltagelse, økonomiske aktiviteter, næringsdrift, eiendomsdrift, alliert selskap, næringsområde
**input_language:** no

## Example 19 (orgnr 928988783, language Bokmål)

**Input:**

> Regnskap og bokføring.
> Regnskapsføring, rådgivning og annen konsulentvirksomhet som naturlig hører herunder.

**normalised_text:**

> Bedriften utfører regnskapsføring, rådgivning og andre konsulenttjenester som er naturlig knyttet til dette feltet.

**keywords:** regnskapsføring, rådgivning, konsulentvirksomhet, regnskap, bokføring, økonomisk rådgivning, forretningskonsulent
**input_language:** no

## Example 20 (orgnr 922689318, language Bokmål)

**Input:**

> Graving og transport, utleie av anleggsmaskiner.
> Graving og transport, utleie av anleggsmaskiner og andre produkter/tjenester som naturlig hører til dette, herunder å delta i andre selskap med lignende virksomhet, og kjøp og salg av aksjer eller på annen måte gjøre seg interessert i andre foretak. Selskapet kan også drive med kjøp/drift av fast eiendom.

**normalised_text:**

> Selskapet driver med graving, transport og utleie av anleggsmaskiner. Det kan også delta i selskaper med lignende virksomhet, kjøpe og selge aksjer, drive med kjøp og drift av fast eiendom, samt tilby andre produkter og tjenester som naturlig hører sammen med hovedvirksomheten.

**keywords:** graving, transport, utleie av anleggsmaskiner, kjøp og salg av aksjer, drift av fast eiendom, samarbeid med andre selskaper, tjenester relatert til anleggsmaskiner
**input_language:** no

