# Task 11 part B — inspection examples of the unseen Norwegian layers

Twenty examples per layer (`set.seed(1)` sample, as stored in each manifest) and the automated checks. A layer enters a run only after it is marked seen (seen lock). Generated from the manifests by the task-11 part B status script; nothing here was edited by hand.

## `data_terms` v1 — data_terms

Source: data terms (train core only). Codes: 623, empty: 4. Terms per code (min/median/p90/max): 0/25/25/25. Codes or classification name in text: 0 / 0. Shared terms across classes: 293 (top: produksjon 28, produsere 12, bearbeiding 7, distribusjon 7, drift 7). Language: uncertain (top danish, 4% match).

| # | code | before (title) | after (this layer) |
|---|---|---|---|
| 1 | 77 | Utleie og leasing av biler og andre lette motorvogner; Utleie og leasing av lastebiler; Utleie og leasing av s… | utleie maskiner utstyr anleggsmaskiner leasing personell fører personbiler bilutleie biler stillas kjøretøy lastebiler lys lyd tilhengere verktøy lifter utleige bygg telt landbruksmaskiner anleggsutstyr lysutstyr transportmidler |
| 2 | 41 | Oppføring av bygninger | oppføring bygninger bygg tømrer vedlikehold rehabilitering nybygg snekkerarbeid entreprenørvirksomhet renovering anlegg restaurering tilbygg snekker tømrerarbeid byggevirksomhet oppussing tømrertjenester hus tømrervirksomhet boliger byggevarer vinduer dører kjøkken |
| 3 | 00 | Uoppgitt |  |
| 4 | 35 | Produksjon av elektrisitet fra ikke-fornybare kilder; Produksjon av elektrisitet fra vannkraft; Produksjon av … | energi elektrisk kraft produksjon elektrisitet kraftverk vannkraft bygge fornybar utbygging kraftproduksjon strøm vannkraftverk energiproduksjon energiforsyning omsetning verksemd bioenergi overføring sikker distribusjon småskala vindkraft biogass sal |
| 5 | 47 | Detaljhandel med bredt vareutvalg med hovedvekt på nærings- og nytelsesmidler; Detaljhandel med bredt vareutva… | klær butikkhandel brukte salg nettbutikk netthandel detaljhandel biler handel tilbehør butikk import sko interiør dagligvarer personbiler nye bredt via vareutvalg kosmetikk smykker sportsutstyr varer motorsykler |
| 6 | 14 | Produksjon av klær av trikotasje og heklede klær; Produksjon av yttertøy; Produksjon av undertøy; Produksjon a… | søm klær bunader produksjon bunad tilbehør systue sying design omsøm skredder brodering tekstiler husflid kjoler tekstil stoffer bunadsøm konfeksjon skreddervirksomhet strikkede skreddertjenester egenproduserte folkedrakter retting |
| 7 | 66 | Administrasjon av finansmarkeder; Verdipapirmegling; Andre tjenester tilknyttet finansieringsvirksomhet og kol… | forsikring investeringsfond alternative investeringstjenester investeringsrådgivning forsikringsformidling forsikringer finansielle fond forvalter yte verdipapirfond lovlig konsesjon forsikringsvirksomhet portefølje formidling forsikringsprodukter aktiv forsikringsmegling verdipapirhandelloven skadeforsikring pensjonskasser innløsning lov |
| 8 | 58 | Utgivelse av bøker; Utgivelse av aviser; Utgivelse av blader og tidsskrifter; Utgivelsesvirksomhet ellers, unn… | utgivelse forlagsvirksomhet bøker utgi forlag programvare avis uavhengig publikasjoner publisering tidsskrifter dataspill litteratur aviser journalistikk partipolitisk informasjon edb medievirksomhet redaksjonelle forlags magasiner blader dataprogrammer utgivelser |
| 9 | 21 | Produksjon av farmasøytiske råvarer; Produksjon av farmasøytiske preparater | legemidler farmasøytiske preparater farmasøytisk produksjon medisinsk medisinske bruk forskning utvikling produkter behandling eierskap produsere distribusjon aktiviteter |
| 10 | 61 | Kabelbasert, satellittbasert og trådløs telekommunikasjon; Videresalg av telekommunikasjon og formidlingstjene… | telekommunikasjon fiber bredbånd trådløs telekommunikasjonstjenester fibernett kabel telefoni kabelbasert tele internett telekom bredbåndstjenester infrastruktur utbygging kommunikasjon nett overfører innholdstjenester teletjenester telecom kabelnett mobiltelefoni bredbåndsnett operatørvirksomhet |
| 11 | 84 | Generell offentlig administrasjon; Offentlig administrasjon tilknyttet helsestell, undervisning, kultur og ann… | statens brann kommuner plikter lov låneopptak forskrifter oppgaver utbyggingen henhold foretar iks administrerer lovpålagte fylke kommunenes ulykker vegvesen avtaler eierne kommunene akutt strekningen kommuneloven samsvar |
| 12 | 07 | Bryting av jernmalm; Bryting av ikke-jernholdig malm ellers | bryting mineraler leting utvinning måtte |
| 13 | 82 | Kontortjenester; Telefonvakttjenester og telefonsalg; Kongress-, messe- og utstillingsvirksomhet; Formidlingst… | telefonsalg vegne kontortjenester registrering telefon messer inkassovirksomhet domener domenenavn messe inkasso oppfylle kravene konferanser utstillingsvirksomhet arrangere administrative konsulentvirksomhet kongress markedsføring telemarketing fordringer inngåelse fakturering hjelpe |
| 14 | 38 | Innsamling av ikke-farlig avfall; Innsamling av farlig avfall; Materialgjenvinning; Energigjenvinning; Annen g… | avfall innsamling gjenvinning mottak sortering avfallshåndtering farlig behandling avfallstransport renovasjon resirkulering håndtering transport avfallsbehandling materialgjenvinning eierkommunene slam miljømessig bearbeiding metaller deponering behandle kommunene gjennvinning miljømessige |
| 15 | 87 | Tjenester i avlastningsboliger/-institusjoner; Helse- og omsorgstjenester i bofelleskap, samlokaliserte omsorg… | omsorgstjenester omsorg helse avlastning psykisk asylmottak barnevern botilbud barn omsorgs utviklingshemmede omsorgsboliger sykehjem ungdom omsorgssektoren bofellesskap heldøgns rehabiliteringssenter rusomsorg eldreomsorg barnevernstjenester mennesker funksjonshemmede nære stiftelsen |
| 16 | 95 | Reparasjon og vedlikehold av datamaskiner og kommunikasjonsutstyr; Reparasjon og vedlikehold av elektronikk ti… | reparasjon biler bilpleie bilverksted vedlikehold kjøretøy bil motorvogner reparasjoner lakkering motorsykler deler service verksted dekk bildeler brukte bilvask motorkjøretøy oppretting rekvisita unntatt polering vask reperasjon |
| 17 | 49 | Passasjertransport med jernbane; Passasjertransport med sporvei; Godstransport med jernbane; Passasjertranspor… | transport vei gods godstransport transportvirksomhet persontransport transporttjenester lastebiltransport drosjekjøring lastebil varetransport taxi flytting veg logistikk drosje sjåfør flyttetransport avfallstransport buss drosjevirksomhet varer transportoppdrag drosjetransport drosjebiltransport |
| 18 | 33 | Reparasjon og vedlikehold av bearbeidede metallprodukter; Reparasjon og vedlikehold av maskiner; Reparasjon og… | reparasjon maskiner landbruk service industri skogbruk vedlikehold mekanisk ellers anlegg båter utstyr reparasjoner verksted bygg motorer deler anleggsmaskiner mekaniske landbruksmaskiner båtmotorer båt sveising industrimaskiner skip |
| 19 | 36 | Uttak fra kilde, rensing og distribusjon av vann | vann avløpsanlegg skaffe medlemmene medlemmer medlemmenes kommune drifte anlegget avløp rensing vedlikeholde langt foretaket anlegge kommunalt forsyne vannverk drikkevann oppsamling vannforsyning interesser vatn forsvarlig privat |
| 20 | 46 | Agenturhandel med jordbruksråvarer, levende dyr, tekstilråvarer og halvfabrikater; Agenturhandel med brensel, … | import engroshandel handel eksport salg agenturvirksomhet agentur utstyr engros distribusjon produkter vin agenturhandel importere alkoholholdige service drikkevarer byggevarer videresalg engrossalg maskiner tekstiler fisk matvarer handelsvirksomhet |

## `titles_top.nb` v1 — titles_top

Source: skeleton top level. Codes: 623, empty: 1. Terms per code (min/median/p90/max): 0/2/4/6. Codes or classification name in text: 0 / 0. Shared terms across classes: 12 (top: industri 6, tjenester 5, ellers 4, bryting 3, tilkn 3). Language: uncertain (top danish, 14% match).

| # | code | before (title) | after (this layer) |
|---|---|---|---|
| 1 | 20.20 | Produksjon av plantevern-, skadedyr- og desinfeksjonsmidler og andre landbrukskjemiske produkter | Kjemisk industri |
| 2 | 75.00 | Veterinærtjenester | Veterinærtjenester |
| 3 | 64.32 | Andre egeninvesteringsselskaper | Finansieringsvirksomhet |
| 4 | 42.91 | Bygging av havne- og damanlegg | Anleggsvirksomhet |
| 5 | 33.19 | Reparasjon og vedlikehold av annet utstyr | Maskinreparasjon og -installasjon |
| 6 | 25.51 | Overflatebehandling av metaller | Metallvareindustri |
| 7 | 43.24 | Annet installasjonsarbeid | Spes. bygge- og anleggsvirksomhet |
| 8 | 93.29 | Fritidsvirksomhet ellers | Sports-, fornøyelses- og fritidsaktiviteter |
| 9 | 35.16 | Lagring av elektrisitet | Kraftforsyning |
| 10 | 71.20 | Teknisk prøving og analyse | Arkitekt- og tekn. konsulentvirks. mv. |
| 11 | 46.23 | Engroshandel med levende dyr | Engroshandel |
| 12 | 92.00 | Lotteri- og gamblingvirksomhet | Lotteri- og gamblingvirksomhet |
| 13 | 06.10 | Utvinning av råolje | Utvinning av råolje og naturgass |
| 14 | 16.25 | Produksjon av dører og vinduer i tre | Trelast- og trevareindustri |
| 15 | 68.12 | Utvikling og salg av byggeprosjekter | Eiendomsvirksomhet |
| 16 | 47.55 | Detaljhandel med innredningsartikler ikke nevnt annet sted | Detaljhandel |
| 17 | 94.91 | Aktiviteter i religiøse organisasjoner | Aktiviteter i medlemsorgansiasjoner |
| 18 | 46.18 | Agenturhandel med spesialisert vareutvalg ellers | Engroshandel |
| 19 | 95.40 | Formidlingstjenester tilknyttet reparasjon og vedlikehold av datamaskiner, husholdningsvarer og varer til pers… | Rep./vedlikeh. varer til pers. bruk mv. |
| 20 | 85.52 | Annen undervisning innenfor kultur | Undervisning |

## `notes_excludes` v1 — notes_excludes

Source: klass notes. Codes: 704, empty: 67. Terms per code (min/median/p90/max): 0/34/90.7/270. Codes or classification name in text: 632 / 0. Shared terms across classes: 1347 (top: grupperes 85, under 84, andre 67, annet 61, nevnt 57). Language: uncertain (top danish, 2% match).

| # | code | before (title) | after (this layer) |
|---|---|---|---|
| 1 | 94.20 | Aktiviteter i arbeidstakerorganisasjoner | Utdanning som tilbys av arbeidstakerorganisasjoner grupperes under næring 85 Undervisning. Aktiviteter tilknyttet yrkesorganisasjoner grupperes under 94.12 Aktiviteter i yrkessammenslutninger. |
| 2 | 18.20 | Reproduksjon av innspilte opptak | Reproduksjon av trykt materiale grupperes under 18.11 Trykking av aviser, 18.12 Trykking ellers. Programvareutgivelse grupperes under 58.2 Utgivelse av programvare. Produksjon og distribusjon av filmopptak, videobånd og filmer på plater eller lignende medier grupperes under 59.11 Produksjon av film, video og fjernsynsprogrammer, 59.12 Etterarbeid knyttet til produksjon av film, video og fjernsynsprogrammer eller 59.13 Distribusjon av film og video. Reproduksjon av kinofilm for kinodistribusjon grupperes under 59.12 Etterarbeid knyttet til produksjon av film, video og fjernsynsprogrammer. Produksjon av masterkopier for plater eller lydmateriale grupperes under 59.20 Produksjon og utgivelse av musikk- og lydopptak. |
| 3 | 66.22 | Forsikringsformidling |  |
| 4 | 58.13 | Utgivelse av blader og tidsskrifter | Produksjon av tv- eller videonyhetsprogrammer grupperes under 59.11 Produksjon av film, video og fjernsynsprogrammer. Distribusjon av innhold via blogger grupperes under 60.39 Annen virksomhet for distribuering av innhold. Aktiviteter utført av fotojournalister som ikke selv publiserer sitt eget innhold grupperes under 74.20 Fotografvirksomhet. Aktiviteter utført av journalister der innholdet blir publisert av en tredjepart grupperes under 90.11 Skapende kunstnerisk virksomhet innenfor litteratur og musikalsk komposisjon. |
| 5 | 38.21 | Materialgjenvinning | Produksjon av nye ferdige produkter fra sekundære råvarer (uansett om de sekundære råvarene er selvprodusert eller ikke selvprodusert), f.eks. spinning av garn fra garnrester, fremstilling av papirmasse fra papiravfall, mønsterskjæring av gummidekk eller produksjon av metall fra metallskrap grupperes under næringshovedområde C Industri. Bearbeiding av kjernebrensel grupperes under 20.13 Produksjon av andre uorganiske kjemiske råvarer. Omsmelting av plast for å produsere granulater eller forbindelser grupperes under 20.16 Produksjon av basisplast. Omsmelting av jernavfall og -skrap grupperes under 24.10 Produksjon av jern og stål, samt ferrolegeringer. Produksjon av biogass fra avfall som leveres til gassforsyning grupperes under 35.21 Produksjon av gass. Energigjenvinning som følge av termisk behandling av avfall grupperes under 38.22 Energigjenvinning. Deponering av avfall uten gjenvinning og behandling før deponering grupperes under 38.3 Avfallshåndtering uten gjenvinning. Engroshandel med gjenvinnbare og ombrukbare materialer grupperes under 46.87 Engroshandel med avfall og skrap. |
| 6 | 32.99 | Annen industriproduksjon ikke nevnt annet sted | Produksjon av veker grupperes under 13.96 Produksjon av tekstiler til teknisk og industriell bruk. Produksjon av arbeidstøy grupperes under 14.23 Produksjon av arbeidstøy. Produksjon av papirornamenter grupperes under 17.25 Produksjon av varer av papir og papp ellers. Produksjon av hodeplagg av plast, unntatt sikkerhetshjelmer, grupperes under 22.26 Produksjon av plastprodukter ellers. Produksjon av individuelt beskyttende masker, f.eks. FFP2, FFP3, kirurgiske masker, grupperes under 32.50 Produksjon av medisinske og tanntekniske instrumenter og utstyr. |
| 7 | 24.52 | Støping av stål |  |
| 8 | 42.12 | Bygging av jernbaner og undergrunnsbaner | Installasjon av belysning og elektriske signalanlegg grupperes under 43.21 Elektrisk installasjonsarbeid. Prosjektledelse for byggevirksomhet grupperes under 71.1 Arkitektvirksomhet og teknisk konsulentvirksomhet. Ingeniørvirksomhet grupperes under 71.12 Teknisk konsulentvirksomhet. |
| 9 | 85.59 | Annen undervisning ellers | Lese- og skriveundervisning for voksne grupperes under 85.20 Grunnskoleundervisning. Undervisning i studieforberedende utdanningsprogrammer grupperes under 85.31 Videregående opplæring innenfor studieforberedende utdanningsprogram. Teknisk og yrkesfaglig videregående opplæring grupperes under 85.32 Videregående opplæring innenfor yrkesfaglige utdanningsprogram. |
| 10 | 33.17 | Reparasjon og vedlikehold av andre sivile transportmidler | Fabrikkoverhaling og -ombygging av lokomotiver og jernbanevogner grupperes under 30.20 Produksjon av lokomotiver og annet rullende materiell til jernbane og sporvei. Reparasjon og vedlikehold av handlevogner grupperes under 33.11 Reparasjon og vedlikehold av motorer for bruk i jernbanevirksomhet grupperes under 33.12 Reparasjon og vedlikehold av maskiner. Reparasjon og vedlikehold av militære kampkjøretøy grupperes under 33.18 Reparasjon og vedlikehold av militære stridskjøretøy, skip, båter, luft- og romfartøy. Reparasjon av sykler grupperes under 95.29 Reparasjon og vedlikehold av andre husholdningsvarer og varer til personlig bruk ikke nevnt annet sted. Reparasjon og vedlikehold av motorsykler grupperes under 95.32 Reparasjon og vedlikehold av motorsykler. |
| 11 | 64.21 | Holdingforetak i finanskonsern | Holdingforetak i finanskonsern uten andre finansforetak enn betalingsforetak og e-pengeforetak som datterselskaper grupperes i samsvar med hovedvirksomheten til datterselskapene. |
| 12 | 43.91 | Murerarbeid |  |
| 13 | 85.40 | Undervisning ved andre høgskoler | Ikke-formell utdanning og opplæring grupperes under 85.5 Annen undervisning. |
| 14 | 03.21 | Produksjon av fisk, bløtdyr, krepsdyr og pigghuder i sjø og brakkvann | Oppdrett av frosk grupperes under 03.22 Akvakultur i ferskvann. Drift av sportsfiskevann og -dammer grupperes under 93.19 Sportsaktiviteter ikke nevnt annet sted. |
| 15 | 15.11 | Beredning og farging av lær og pelsskinn | Produksjon av huder og skinn som del av oppdrett grupperes under 01.4 Husdyrhold. Produksjon av rå huder og skinn som del av slakting grupperes under 10.11 Bearbeiding og konservering av kjøtt unntatt fjørfekjøtt. Produksjon av skinnklær grupperes under 14.24 Produksjon av klær av lær og pelsvarer. Produksjon av imitert skinn ikke basert på naturlig skinn grupperes under 22.12 Produksjon av gummiprodukter ellers eller 22.26 Produksjon av plastprodukter ellers. |
| 16 | 61.20 | Videresalg av telekommunikasjon og formidlingstjenester tilknyttet telekommunikasjon | Levering av telekommunikasjonstjenester fra operatøren av telekommunikasjonsinfrastrukturen grupperes under 61.10 Kabelbasert, satellittbasert og trådløs telekommunikasjon. |
| 17 | 94.11 | Aktiviteter i næringslivs- og arbeidsgiverorganisasjoner | Aktiviteter i yrkessammenslutninger grupperes under 94.12 Aktiviteter i yrkessammenslutninger. Aktiviteter i fagforeninger grupperes under 94.20 Aktiviteter i arbeidstakerorganisasjoner. Aktiviteter i andre medlemsorganisasjoner ikke nevnt annet sted grupperes under 94.99 Aktiviteter i andre medlemsorganisasjoner ikke nevnt annet sted. Aktiviteter i internasjonale organisasjoner av administrativ karakter grupperes under 99.00 Aktiviteter i internasjonale organisasjoner og organer. |
| 18 | 47.12 | Detaljhandel med bredt vareutvalg ellers | Ikke-spesialisert detaljhandel med brukte varer grupperes under 47.79 Detaljhandel med brukte varer. |
| 19 | 85.59 | Annen undervisning ellers | Lese- og skriveundervisning for voksne grupperes under 85.20 Grunnskoleundervisning. Undervisning i studieforberedende utdanningsprogrammer grupperes under 85.31 Videregående opplæring innenfor studieforberedende utdanningsprogram. Teknisk og yrkesfaglig videregående opplæring grupperes under 85.32 Videregående opplæring innenfor yrkesfaglige utdanningsprogram. |
| 20 | 43.41 | Takarbeid | Innvendig isolering av tak grupperes under 43.23 Installasjon av isoleringsmateriale. |

## `llm_excluded` v1 — llm_excluded

Source: llm class enrichment. Codes: 623, empty: 66. Terms per code (min/median/p90/max): 0/13/18/33. Codes or classification name in text: 0 / 0. Shared terms across classes: 627 (top: produksjon 49, drift 30, salg 18, reparasjon 17, andre 16). Language: uncertain (top danish, 12% match).

| # | code | before (title) | after (this layer) |
|---|---|---|---|
| 1 | 20.20 | Produksjon av plantevern-, skadedyr- og desinfeksjonsmidler og andre landbrukskjemiske produkter | produksjon av gjødsel; produksjon av nitrogenforbindelser; produksjon av mineralgjødsel; produksjon av organisk gjødsel; produksjon av næringsmidler for planter |
| 2 | 75.00 | Veterinærtjenester | drift av husdyrpleiesenter; saueklipping; husdyrkontroll; beitetjenester; dyrinsseminasjon |
| 3 | 64.32 | Andre egeninvesteringsselskaper | verdipapirfond; alternative investeringsfond (AIF); regulerte investeringsfond; fond med egen forvaltning; fond som utøver ledelse |
| 4 | 42.91 | Bygging av havne- og damanlegg | bygging av undervannsrørledninger; legging av undervannskabler; prosjektledelse av bygge- og anleggsarbeid |
| 5 | 33.19 | Reparasjon og vedlikehold av annet utstyr | reparasjon av møbler for husholdninger; reparasjon av sykler; reparasjon og sying av klær; reparasjon av husholdningsvarer; reparasjon av personlig bruksgoder |
| 6 | 25.51 | Overflatebehandling av metaller | trykking på metaller; metallbelegging av plast; kledning av uedle metaller med sølv eller gull; varmebehandling av metaller; maling av metaller på bygninger |
| 7 | 43.24 | Annet installasjonsarbeid | installasjon av industrimaskiner; vedlikehold av industriutstyr; installasjon av varmeanlegg; installasjon av elektriske systemer; installasjon av sanitærsystemer |
| 8 | 93.29 | Fritidsvirksomhet ellers | transport med kabelbaner og skiheiser; fisketurer og sjøfart med passasjerer; overnatting i fritidsparker; drift av campingplasser; sikkerhetsarrangementer ved konserter og utstillinger |
| 9 | 35.16 | Lagring av elektrisitet | produksjon av elektrisitet fra fornybare kilder; produksjon av elektrisitet fra ikke-fornybare kilder; distribusjon av elektrisitet til kunder; drift av kraftverk; produksjon av strøm for offentlig bruk |
| 10 | 71.20 | Teknisk prøving og analyse | inspeksjon av rør under reparasjon; stikkprøvetaking i logistikken; penetrasjonstest av datasystemer; rådgivning for sertifisering; DNA-sekvensering for forskning |
| 11 | 46.23 | Engroshandel med levende dyr |  |
| 12 | 92.00 | Lotteri- og gamblingvirksomhet | drift av kortspillklubber; aktiviteter i idrettslag og -klubber; organisering av idrettsarrangementer; spill i private sammenhenger; spill i idrettsforeninger |
| 13 | 06.10 | Utvinning av råolje | utvinning av kondensater; produksjon av NGL fra råolje; drift av rørledninger; raffinering av petroleumsprodukter; undersøkelser i olje- og gasssektoren |
| 14 | 16.25 | Produksjon av dører og vinduer i tre |  |
| 15 | 68.12 | Utvikling og salg av byggeprosjekter | oppføring av bygninger; renovering av eksisterende bygninger; maler- og glassarbeid; anleggsarbeid for bygging; utleie av eiendom |
| 16 | 47.55 | Detaljhandel med innredningsartikler ikke nevnt annet sted | installasjon av brannalarmer; salg av solcellepaneler med installasjon; salg av gardiner; salg av gulvfliser av kork; salg av musikkinstrumenter |
| 17 | 94.91 | Aktiviteter i religiøse organisasjoner | religiøs utdanning; helsetjenester fra religiøse organisasjoner; sosialtjenester fra religiøse organisasjoner; undervisning i religiøse sammenhenger; religiøs helsearbeid |
| 18 | 46.18 | Agenturhandel med spesialisert vareutvalg ellers | engroshandel for egen regning; kommisjonærvirksomhet med eierskapsoverføring; forsikringsagentvirksomhet; eiendomsmeglervirksomhet; auksjonshandel av motorvogner for egen regning |
| 19 | 95.40 | Formidlingstjenester tilknyttet reparasjon og vedlikehold av datamaskiner, husholdningsvarer og varer til pers… |  |
| 20 | 85.52 | Annen undervisning innenfor kultur | undervisning som fører til formell kvalifikasjon; utdanning i fremmedspråk; formidlingsaktiviteter; videregående opplæring; høyere utdanning |

