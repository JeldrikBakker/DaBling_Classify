# Task 06 Part A — doc_enrich_v0.3 examples (qwen3:14b)

Validation on 500 random evaluation-subsample records (D-B6 text, seed 1). No
judgement below -- breakage is flagged inline (⚠). See runs/task06_v0.3_validate.json for the checks.

## Twenty random examples

### row 75 (orgnr 931041509, input lang no)
**Input (D-B6):**
> Dagligvarebutikk. / Selv, gjennom hel- eller deleide selskaper eller ved samarbeide med andre virksomheter, å forestå drift av dagligvareforretning og annen virksomhet beslektet med denne.
**main_activity:** drift av dagligvareforretning
**normalised_text:** Virksomheten drives gjennom egen drift, hel- eller deleide selskaper eller i samarbeid med andre virksomheter, og omfatter drift av dagligvarebutikk samt andre virksomheter som er beslekt med dette.
**keywords:** drift av dagligvarebutikk, dagligvareforretning
**ancillary:** (none)

### row 131 (orgnr 898715272, input lang no)
**Input (D-B6):**
> Selskapet skal utvikle tjenester og produkter for kommunikasjon og informasjon for aktørene i næringseiendomsbransjen, samt virksomhet med tilknytning til dette.
**main_activity:** utvikling av tjenester og produkter for kommunikasjon og informasjon i næringseiendomsbransjen
**normalised_text:** Selskapet utvikler tjenester og produkter for kommunikasjon og informasjon for aktører i næringseiendomsbransjen, samt virksomhet med tilknytning til dette.
**keywords:** utvikling av tjenester og produkter for kommunikasjon og informasjon, næringseiendomsbransjen
**ancillary:** (none)

### row 178 (orgnr 998710545, input lang no)
**Input (D-B6):**
> Investeringer innen eiendom samt andre selskaper. / Investering i eiendom, andre selskaper, opprette aksje-strategier som andre kan kjøpe seg inn i samt alt som herved står i denne forbindelse.
**main_activity:** Investering i eiendom og andre selskaper
**normalised_text:** Virksomheten driver investeringer innen eiendom og andre selskaper. De oppretter også aksje-strategier som andre kan kjøpe seg inn i, samt alle aktiviteter som hører til dette.
**keywords:** investering i eiendom, aksje-strategier
**ancillary:** (none)

### row 198 (orgnr 913257960, input lang no)
**Input (D-B6):**
> Undervisning i bridge og bridgereiser i inn- og utland.
**main_activity:** Undervisning i bridge og organisering av bridgereiser
**normalised_text:** Virksomheten tilbyr undervisning i bridge samt organisering av bridgereiser både i Norge og i utlandet.
**keywords:** undervisning i bridge, bridgereiser
**ancillary:** (none)

### row 204 (orgnr 980161781, input lang no)
**Input (D-B6):**
> Næringsvirksomhet i tilknytning til og formidling av opplevelser tilknyttet kystkultur. / Å eie og drive RS Christiansund på en slik måte at hun blir ambassadør for byen, at hun blir et maritimt lærested for unge og at hun som flaggskip framstår som kulturbærer til beste for byen og dens befolkning. Stiftelsen skal videre bidra til å skape aktiviteter og tiltak for å utvikle et levende, helhetlig nasjonalt kystkultursenter i Kristiansund der kulturhistoriske tradisjoner, bevaring og formidling av eldre kystkultur står sentralt. Stiftelsen skal stimulere til næringsvirksomhet med stedlig forandring. Videre vil stiftelsen også kunne samarbeide om aktiviteter og tiltak i andre kommuner, herunder engasjere seg i andre tilknyttede virksomheter.
**main_activity:** formidling av kystkultur
**normalised_text:** Stiftelsen har næringsvirksomhet i tilknytning til og formidling av opplevelser tilknyttet kystkultur. Stiftelsen eier og driver RS Christiansund slik at den blir en ambassadør for byen, et maritimt lærested for unge og et kulturbærer for byen og dens befolkning. Stiftelsen bidrar til å skape aktiviteter og tiltak for å utvikle et levende, helhetlig nasjonalt kystkultursenter i Kristiansund der kulturhistoriske tradisjoner, bevaring og formidling av eldre kystkultur står sentralt. Stiftelsen stimulerer til næringsvirksomhet med stedlig forandring og kan samarbeide om aktiviteter og tiltak i andre kommuner, herunder engasjere seg i andre tilknyttede virksomheter.
**keywords:** formidling av kystkultur, næringsvirksomhet med stedlig forandring
**ancillary:** (none)

### row 262 (orgnr 982224586, input lang no)
**Input (D-B6):**
> Restaurantvirksomhet.
**main_activity:** Restaurantvirksomhet
**normalised_text:** Virksomheten driver en restaurant.
**keywords:** restaurantvirksomhet
**ancillary:** (none)

### row 273 (orgnr 982974348, input lang no)
**Input (D-B6):**
> Produksjon og salg av hagemøbler i tre (norsk eik).
**main_activity:** Produksjon og salg av hagemøbler i tre
**normalised_text:** Bedriften produserer og selger hagemøbler i tre, spesielt norsk eik.
**keywords:** hagemøbler i tre, norsk eik
**ancillary:** (none)

### row 297 (orgnr 932412837, input lang no)
**Input (D-B6):**
> Utendørs renhold og vedlikehold. Dronetjenester. Teknisk konstruksjon. Hundeinstruktør. Konsulent. / Utvendig renhold og vedlikehold. Dronetjenester. Teknisk konstruksjon. Hundeinstruktør. Konsulenttjenester.
**main_activity:** Utendørs renhold og vedlikehold
**normalised_text:** Virksomheten utfører utendørs renhold og vedlikehold, tilbyr dronetjenester, teknisk konstruksjon, hundeinstruksjon og konsulenttjenester.
**keywords:** Utendørs renhold og vedlikehold, Dronetjenester
**ancillary:** Teknisk konstruksjon, Hundeinstruktør, Konsulenttjenester

### row 306 (orgnr 916871937, input lang no)
**Input (D-B6):**
> Salg av kjøkken, baderoms- og garderobeinnredninger, samt salg av tilbehør til bad og kjøkken. / Eiendomsinvestering, og drift av eiendommer. Selskapet skal også drive markedsføring og salg av kjøkkenløsninger, samt andre produkter naturlig forbundet med dette. Selskapet skal også kunne investere i verdipapirer og delta i andre virksomheter.
**main_activity:** Salg av kjøkken, baderoms- og garderobeinnredninger
**normalised_text:** Selskapet driver salg av kjøkken, baderoms- og garderobeinnredninger samt tilbehør til bad og kjøkken. Det driver også eiendomsinvestering og drift av eiendommer.
**keywords:** salg av kjøkken, baderoms- og garderobeinnredninger, eiendomsinvestering
**ancillary:** drift av eiendommer, markedsføring og salg av kjøkkenløsninger, investere i verdipapirer, delta i andre virksomheter

### row 341 (orgnr 916981619, input lang no)
**Input (D-B6):**
> Utvikle og selge husflids- og håndverksarbeid, herunder vedlikehold og reparasjon/restaurering av ulike produkter. Den kan også innen kjøp/salg/produksjon ha interesser innen andre bransjer og næringer. Bedriften utfører i tillegg ulike oppdrag innen service- og vaktmestertjenester. Den påtar seg også ulike oppdrag innen jord- og skogbaserte næringer, og andre oppdrag forøvrig, herunder kjøp og salg. Bedriften påtar seg også oppdrag innen andre service- og tjenestebaserte næringer. Bedriften kan i tillegg gjøre seg interessert i øvrige næringer som eiendom og forvaltning innen finansbasert næring.
**main_activity:** Utvikling og salg av husflids- og håndverksarbeid
**normalised_text:** Bedriften utvikler og selger husflids- og håndverksarbeid, herunder vedlikehold og reparasjon/restaurering av ulike produkter. I tillegg utfører bedriften oppdrag innen service- og vaktmestertjenester, jord- og skogbaserte næringer, samt andre service- og tjenestebaserte næringer. Bedriften kan også ha interesser innen kjøp, salg og produksjon i andre bransjer og næringer, samt innenfor eiendom og forvaltning i finansbaserte næringer.
**keywords:** husflids- og håndverksarbeid, vedlikehold og reparasjon/restaurering
**ancillary:** kjøp/salg/produksjon i andre bransjer og næringer, service- og vaktmestertjenester, jord- og skogbaserte næringer, andre service- og tjenestebaserte næringer, eiendom og forvaltning innen finansbasert næring

### row 349 (orgnr 918811370, input lang no)
**Input (D-B6):**
> Andre tjenester tilknyttet forsikringsvirksomhet.
**main_activity:** Andre tjenester tilknyttet forsikringsvirksomhet
**normalised_text:** Virksomheten tilbyr andre tjenester som er tilknyttet forsikringsvirksomhet.
**keywords:** Andre tjenester tilknyttet forsikringsvirksomhet
**ancillary:** (none)

### row 371 (orgnr 979285752, input lang no)
**Input (D-B6):**
> Forretningsvirksomhet innen sveise- og rørleggerbransjen.
**main_activity:** sveising og rørlegging
**normalised_text:** Virksomheten driver med sveising og rørlegging.
**keywords:** sveising, rørlegging
**ancillary:** (none)

### row 381 (orgnr 923796878, input lang no)
**Input (D-B6):**
> Kjøp og salg av brukte motoriserte kjøretøy.
**main_activity:** kjøp og salg av brukte motoriserte kjøretøy
**normalised_text:** Virksomheten drives i hovedsak ved kjøp og salg av brukte motoriserte kjøretøy.
**keywords:** kjøp av brukte motoriserte kjøretøy, salg av brukte motoriserte kjøretøy
**ancillary:** (none)

### row 392 (orgnr 979439776, input lang no)
**Input (D-B6):**
> Engroshandel med fisk, skalldyr og bløtdyr. / Produksjon og foredling av fiskeprodukter samt alt som står i forbindelse med dette, herunder deltakelse i andre selskaper med lignende virksomhet.
**main_activity:** produksjon og foredling av fiskeprodukter
**normalised_text:** Virksomheten driver engroshandel med fisk, skalldyr og bløtdyr. De produserer og foredler fiskeprodukter samt utfører andre aktiviteter som er knyttet til dette, og deltar i selskaper med lignende virksomhet.
**keywords:** produksjon og foredling av fiskeprodukter, engroshandel med fisk, skalldyr og bløtdyr
**ancillary:** deltakelse i andre selskaper med lignende virksomhet

### row 416 (orgnr 912891720, input lang no)
**Input (D-B6):**
> Drive produksjon og handel.
**main_activity:** produksjon og handel
**normalised_text:** Virksomheten driver produksjon og handel.
**keywords:** produksjon, handel
**ancillary:** (none)

### row 449 (orgnr 998893178, input lang no)
**Input (D-B6):**
> Drive virksomhet innenfor informasjonsteknologi selv, eller ved å eie aksjer i selskaper med denne type virksomhet, samt rådgivning, bedriftsutvikling / Å drive virksomhet innenfor informasjonsteknologi selv, eller ved å eie aksjer i selskaper med denne type virksomhet, samt rådgivning, bedriftsutvikling, kjøp og salg av fast eiendom eller aksjer i andre selskaper, samt det som naturlig står i forbindelse med dette.
**main_activity:** drift av virksomhet innen informasjonsteknologi
**normalised_text:** Virksomheten drives enten direkte innenfor informasjonsteknologi eller gjennom eierskap i selskaper med denne type virksomhet. Det er også tilstede med rådgivning, bedriftsutvikling, kjøp og salg av fast eiendom eller aksjer i andre selskaper, samt aktiviteter som naturlig hører sammen med dette.
**keywords:** informasjonsteknologi, rådgivning, bedriftsutvikling
**ancillary:** kjøp og salg av fast eiendom eller aksjer i andre selskaper, aktiviteter som naturlig står i forbindelse med dette

### row 463 (orgnr 915202047, input lang no)
**Input (D-B6):**
> Rådgivning innen regnskap og økonomi. / Rådgivning innen økonomi.
**main_activity:** Rådgivning innen økonomi
**normalised_text:** Virksomheten tilbyr rådgivning innenfor regnskap og økonomi.
**keywords:** rådgivning innen regnskap, rådgivning innen økonomi
**ancillary:** (none)

### row 464 (orgnr 944843078, input lang no)
**Input (D-B6):**
> Utleie av jord.
**main_activity:** Utleie av jord
**normalised_text:** Virksomheten driver med utleie av jord.
**keywords:** utleie av jord
**ancillary:** (none)

### row 465 (orgnr 934778847, input lang no)
**Input (D-B6):**
> Utleie av fast eiendom. / Drive med investering og utvikling av fast eiendom. Samt annen virksomhet som naturleg har sammenheng med dette, herunder utleie av næringsbygg.
**main_activity:** Investering og utvikling av fast eiendom
**normalised_text:** Virksomheten drives med investering og utvikling av fast eiendom, samt andre virksomheter som naturlig har sammenheng med dette, herunder utleie av næringsbygg.
**keywords:** investering og utvikling av fast eiendom, utleie av næringsbygg
**ancillary:** annen virksomhet som naturleg har sammenheng med dette

### row 480 (orgnr 917152187, input lang no)
**Input (D-B6):**
> Veterinærkontor. / Veterinærtjenester og kjøp og salg av for og pleiemidler til dyr.
**main_activity:** Veterinærtjenester
**normalised_text:** Virksomheten tilbyr veterinærtjenester samt kjøp og salg av for- og pleiemidler til dyr.
**keywords:** veterinærtjenester, kjøp og salg av for- og pleiemidler til dyr
**ancillary:** (none)

## Fallback probes ("Holdingselskap", "Borettslag", "Investering i aksjer")

(The six task-01 probes are not a defined artefact in the repo; using the reviewer's fallback trio, matched in the 500-record sample.)

### row 92 (orgnr 931163760, input lang no)
**Input (D-B6):**
> Holdingselskap. / Eie andre AS.
**main_activity:** Holdingselskap
**normalised_text:** Det er et holdingselskap som eier andre AS.
**keywords:** holdingselskap, eie andre AS
**ancillary:** (none)

### row 32 (orgnr 950657154, input lang no)
**Input (D-B6):**
> Borettslag.
**main_activity:** Borettslag
**normalised_text:** Virksomheten er et borettslag.
**keywords:** borettslag
**ancillary:** (none)

### row 9 (orgnr 989208802, input lang no)
**Input (D-B6):**
> Investerings- og forvaltningsvirksomhet, herunder investering i aksjer, andeler og andre finansielle plasseringer, samt investering i eiendom og annen forretningsmessig virksomhet.
**main_activity:** Investering og forvaltning av finansielle plasseringer og eiendom
**normalised_text:** Virksomheten driver investerings- og forvaltningsvirksomhet, som inkluderer investeringer i aksjer, andeler og andre finansielle plasseringer, samt investeringer i eiendom og annen forretningsmessig virksomhet.
**keywords:** investering i aksjer, investering i eiendom
**ancillary:** (none)

