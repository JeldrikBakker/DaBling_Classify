# Task 05 Part C — class-enrichment examples (class_enrich_v0.1)

Model **qwen3:14b** (`bdbd181c33f2ed1b31c`), think off, temperature 0, seed 1, num_ctx 2048. One call per unique
four-digit code. Calls made **623** (cache hits 0), invalid JSON **0**, notes truncated **123**.
Tokens: prompt 389,360, completion 258,292, total 647,652. Wall-clock **55.9 min**.

## Breakage scan

- invalid JSON: **0** of 623
- fewer than 10 keywords (prompt asked 10-25): **0**
- empty typical_descriptions: **0**

Language and scope were scanned manually on the sample below; only the counts above are
automatic. (The LLM `excluded` field is stored in the artefact but never enters a class vector.)

## Twenty random examples

### 06.10 — Utvinning av råolje
- **keywords** (26): råoljeutvinning; bituminøs skifer; oljeholdig skifer; tjæresand; råoljeproduksjon; dekantering; avsalting; tørking; stabilisering; oljefelt; oljeprosessering; oljeproduksjon; råolje; oljefeltutvinning; oljeprosesser; oljefeltarbeid; oljefeltutvinning; oljefeltproduksjon; oljefeltarbeider; oljefeltarbeid; oljefeltarbeidere; oljefeltarbeid; oljefeltarbeid; oljefeltarbeid; oljefeltarbeid; oljefeltarbeid
- **typical_descriptions**: Vi utfører utvinning av råolje fra oljefelt i Norge. | Vi er engasjert i produksjon av råolje fra bituminøs skifer. | Vårt virksomhet omfatter prosessering av råolje gjennom dekantering og stabilisering.
- **excluded** (stored, not used): utvinning av kondensater; produksjon av NGL fra råolje; drift av rørledninger; raffinering av petroleumsprodukter; undersøkelser i olje- og gasssektoren

### 16.25 — Produksjon av dører og vinduer i tre
- **keywords** (25): treverk; dørproduksjon; vinduproduksjon; treverkrammer; dører av tre; vinduer av tre; treverkterskler; treverkrammer og terskler; dører og vinduer; treverkproduksjon; dører og vinduer i tre; treverkrammer for dører; treverkrammer for vinduer; treverkproduksjon av dører; treverkproduksjon av vinduer; treverkrammer og terskler; dører av treverk; vinduer av treverk; treverkrammer for dører og vinduer; treverkproduksjon av dører og vinduer; treverkrammer og terskler for dører; treverkrammer og terskler for vinduer; treverkproduksjon av dører og vinduer i tre; treverkrammer og terskler i tre; treverkproduksjon av dører og vinduer med treverkrammer
- **typical_descriptions**: Vi produserer dører og vinduer av treverk med fokus på kvalitet og design. | Vi spesialiserer oss i produksjon av treverkrammer og terskler for dører og vinduer. | Vi lager dører og vinduer i treverk som brukes i både private og offentlige bygg.
- **excluded** (stored, not used): (none)

### 20.20 — Produksjon av plantevern-, skadedyr- og desinfeksjonsmidler og andre landbrukskjemiske produkter
- **keywords** (25): plantevernmidler; skadedyrmidler; desinfeksjonsmidler; landbrukskjemikalier; insektmidler; ugrassmidler; soppdrepende midler; gnagerutrydningsmidler; biocider; plantevekstregulatorer; middmidler; sneglemidler; frøspiringshemmere; kjemiske produkter for landbruk; landbrukskjemikalier; produksjon av plantevernmidler; produksjon av desinfeksjonsmidler; kjemiske midler for skadedyr; landbrukskjemikalier; produksjon av biocider; kjemiske produkter for plantevern; plantevernprodukter; kjemiske midler for landbruk; produksjon av landbrukskjemikalier; kjemiske produkter for desinfeksjon
- **typical_descriptions**: Vi produserer plantevernmidler og skadedyrmidler for bruk i landbruket. | Vårt selskap spesialiserer seg i produksjon av desinfeksjonsmidler og biocider. | Vi utvikler og produserer landbrukskjemiske produkter som plantevernmidler og plantevekstregulatorer.
- **excluded** (stored, not used): produksjon av gjødsel; produksjon av nitrogenforbindelser; produksjon av mineralgjødsel; produksjon av organisk gjødsel; produksjon av næringsmidler for planter

### 25.51 — Overflatebehandling av metaller
- **keywords** (26): overflatebehandling; galvanisering; farging av metaller; anodisering; pulverbelegging; lakkering; metallbelegging; elektroplettering; fosfatering; kromatering; belegging av metaller; emaljering; overflatebehandling av metaller; metallbehandling; overflatebehandlere; overflatebehandlingstjenester; metallbeleggingstjenester; overflatebehandling av metallprodukt; overflatebehandling av metallvarer; metallbelegging av produkter; overflatebehandling av metall; overflatebehandling av metaller; overflatebehandlingstjenester; overflatebehandling av metallvarer; overflatebehandling av metallprodukt; overflatebehandling av metallvarer
- **typical_descriptions**: Vi utfører overflatebehandling av metaller som galvanisering, lakkering og anodisering for å forbedre holdbarheten og estetikken på metallvarer. | Vi tilbyr tjenester i form av overflatebehandling av metaller, inkludert fosfatering, kromatering og pulverbelegging. | Vår virksomhet spesialiserer seg i overflatebehandling av metaller, som farging, belegging og elektroplettering av metallvarer.
- **excluded** (stored, not used): trykking på metaller; metallbelegging av plast; kledning av uedle metaller med sølv eller gull; varmebehandling av metaller; maling av metaller på bygninger

### 33.19 — Reparasjon og vedlikehold av annet utstyr
- **keywords** (25): reparasjon av utstyr; vedlikehold av utstyr; reparasjon av fiskegarn; bøting av garn; reparasjon av rep; reparasjon av liner; reparasjon av lerret; reparasjon av presenninger; reparasjon av gjødselposer; reparasjon av kjemikalieposer; reparasjon av trepaller; reparasjon av transportfat; reparasjon av tønner; reparasjon av spillemaskiner; reparasjon av spilleautomater; reparasjon av sykehussenger; vedlikehold av annet utstyr; reparasjon av industriutstyr; reparasjon av spesialutstyr; utbedring av gjenstander; vedlikehold av spesialutstyr; reparasjon av eldre utstyr; reparasjon av skadede gjenstander; vedlikehold av transportutstyr; reparasjon av spesialmaskiner
- **typical_descriptions**: Vi utfører reparasjon og vedlikehold av spesialutstyr og industriutstyr som ikke dekkes av andre næringsgrupper. | Vi reparerer fiskegarn, rep, liner og gjødselposer, samt vedlikeholder spillemaskiner og sykehussenger. | Vår virksomhet omfatter reparation og utbedring av transportfat, tønner og lignende gjenstander.
- **excluded** (stored, not used): reparasjon av møbler for husholdninger; reparasjon av sykler; reparasjon og sying av klær; reparasjon av husholdningsvarer; reparasjon av personlig bruksgoder

### 35.16 — Lagring av elektrisitet
- **keywords** (25): elektrisitetslagring; batterilagring; pumpelagringsanlegg; trykkluftlagring; energilagring; energikonvertering; strømnett; elektrisk energi; lagring av strøm; energiproduksjon; energiedistribusjon; elektrisitetsdistribusjon; lagringsanlegg; energibehandling; strømoppsparing; elektrisitetsbehandling; energimodul; strømlagring; energikapasitet; strømreservering; elektrisk lagring; energipåføring; strømtilførsel; energipålagring; strømbehandling
- **typical_descriptions**: Vi opererer innenfor lagring av elektrisitet ved hjelp av batterilagringsanlegg og pumpelagringsanlegg. | Vår virksomhet består i å konvertere, lagre og distribuere elektrisk energi til strømnett. | Vi tilbyr løsninger for lagring og rekonvertering av elektrisk energi til bruk i strømnett.
- **excluded** (stored, not used): produksjon av elektrisitet fra fornybare kilder; produksjon av elektrisitet fra ikke-fornybare kilder; distribusjon av elektrisitet til kunder; drift av kraftverk; produksjon av strøm for offentlig bruk

### 42.91 — Bygging av havne- og damanlegg
- **keywords** (25): bygging av havneanlegg; bygging av damer; vannvei byggverk; havnebasseng; elver og marinaer; hydromekaniske byggverk; låser og sluser; demninger; diker; mudring av vannveier; ramper; vannvei anlegg; havnebygging; vannhåndtering; vannvei konstruksjoner; bygging av vannveier; vannhåndlingsanlegg; vannvei byggverk; vannhåndlingsverk; vannvei infrastruktur; vannhåndlingsprosjekter; vannvei bygg; vannhåndlingsbygg; vannvei konstruksjoner; vannhåndlingsverk
- **typical_descriptions**: Vi utfører bygging og ombygging av vannveier, havnebassenger og elver. | Vi spesialiserer oss i bygging av hydromekaniske byggverk som sluser og ramper. | Vi bygger demninger, diker og utfører mudring av vannveier.
- **excluded** (stored, not used): bygging av undervannsrørledninger; legging av undervannskabler; prosjektledelse av bygge- og anleggsarbeid

### 43.24 — Annet installasjonsarbeid
- **keywords** (25): installasjon av heiser; installasjon av rulletrapper; installasjon av automatiske dører; installasjon av lynavledere; installasjon av sentralstøvsugere; installasjon av persienner; installasjon av gjerder; installasjon av rekkverk; installasjon av brannstiger; installasjon av skilt; installasjon av låser; vedlikehold av installasjoner; reparasjon av bygningsutstyr; automatisering av bygningssystemer; fallsikring for bygningsarbeidere; installasjon av markiser; installasjon av trappeheiser; installasjon av roterende dører; installasjon av sikkerhetsutstyr; installasjon av vinduautomatisering; installasjon av dørautomatisering; installasjon av bygningsutstyr; vedlikehold av heiser; vedlikehold av rulletrapper; installasjon av personlig sikkerhetsutstyr
- **typical_descriptions**: Vi utfører installasjon av heiser, rulletrapper og automatiske dører i bygninger. | Vi tilbyr installasjon og vedlikehold av sikkerhetsutstyr og automatiserte systemer i bygninger. | Vårt virksomhet omfatter installasjon av gjerder, rekkverk og brannstiger i byggeprosjekter.
- **excluded** (stored, not used): installasjon av industrimaskiner; vedlikehold av industriutstyr; installasjon av varmeanlegg; installasjon av elektriske systemer; installasjon av sanitærsystemer

### 46.18 — Agenturhandel med spesialisert vareutvalg ellers
- **keywords** (25): agenturhandel; spesialisert vareutvalg; farmasøytiske varer; medisinske varer; parfyme; toalettartikler; rengjøringsmidler; spill og leker; sportsartikler; sykler; bøker og aviser; kontorartikler; musikkinstrumenter; ur og klokker; smykker; fotografisk utstyr; optisk utstyr; biler og lastebiler; campingvogner; mopeder; motorsykler; avfallshåndtering; auksjonshandel; motorkjøretøy; tilbehør til kjøretøy
- **typical_descriptions**: Vi er en agenturhandelsbedrift som selger spesialiserte varer som parfyme, medisinske produkter og sykler. | Vi driver agenturhandel med biltilbehør, motorsykler og rengjøringsmidler for profesjonelle kunder. | Vår virksomhet omfatter agenturhandel med avfall og optisk utstyr gjennom samarbeid med tredjepart.
- **excluded** (stored, not used): engroshandel for egen regning; kommisjonærvirksomhet med eierskapsoverføring; forsikringsagentvirksomhet; eiendomsmeglervirksomhet; auksjonshandel av motorvogner for egen regning

### 46.23 — Engroshandel med levende dyr
- **keywords** (26): kjæledyrforhandel; kjæledyr; engroshandel av levende dyr; levende dyr i storhandel; forhandlere av kjæledyr; kjæledyrlevering; dyr i storhandel; kjæledyrforretning; dyr i massehandel; kjæledyrhandel; kjæledyrleverandør; kjæledyrforretningsdrivende; kjæledyrforhandlere; dyr i storhandel; kjæledyr i storhandel; kjæledyrforhandel; kjæledyrleveringsservice; kjæledyrforhandlere; kjæledyrforretningsdrivende; kjæledyrleverandører; kjæledyrforhandlere; kjæledyrforretningsdrivende; kjæledyrleverandører; kjæledyrforhandlere; kjæledyrforretningsdrivende; kjæledyrleverandører
- **typical_descriptions**: Vi selger levende kjæledyr til forretningskunder i stor mengde. | Vi er en leverandør av levende kjæledyr til butikker og forretningskunder. | Vi tilbyr storhandel av levende kjæledyr til profesjonelle kjøpere.
- **excluded** (stored, not used): (none)

### 47.55 — Detaljhandel med møbler, belysningsutstyr, dekketøy og andre innredningsartikler
- **keywords** (26): møbler; belysning; dekketøy; innredningsartikler; husholdningsredskaper; bestikk; serviser; glassvarer; porselen; keramikk; treverk; korkverk; flettverk; husholdningsapparater; solenergiverk; parasoller; babyutstyr; barnevogn; gåstol; innredningsvarer; husholdningsutstyr; innredningsbutikk; innredningsverksted; innredningsprodukter; innredningsartikler; innredningsbutikk
- **typical_descriptions**: Vi selger møbler, belysning og innredningsartikler til private og bedrifter. | Vi tilbyr et bredt utvalg av dekketøy, husholdningsredskaper og babyutstyr. | Vi er en butikk som spesialiserer seg på innredningsvarer og husholdningsutstyr.
- **excluded** (stored, not used): installasjon av brannalarmer; salg av solcellepaneler med installasjon; salg av gardiner; salg av gulvfliser av kork; salg av musikkinstrumenter

### 64.32 — Finansstiftelser og egeninvesteringsselskaper
- **keywords** (25): finansstiftelse; egeninvesteringsselskap; kollektiv investering; verdipapirinvestering; investeringsselskap; fond for flere deltakere; ikke-regulert fond; investering på vegne av andre; fond uten egen administrasjon; investeringsstrategi; fond med fast definisjon; ikke-foretaksfond; fond uten ledelse; fond for private deltakere; fond uten regulering; fond for kollektive investeringer; fond uten egen drift; fond for fremtidige investeringer; fond uten egen forvaltning; fond for investeringer i verdipapirer; fond uten egen ledelse; fond for deltakere; fond uten egen drift; fond for investeringer; fond for kollektive formål
- **typical_descriptions**: Vi er en finansstiftelse som investerer i verdipapirer på vegen av våre deltakere etter en fast definert strategi. | Vårt selskap er et egeninvesteringsselskap som administrerer kollektive investeringer for private deltakere. | Vi er et investeringsfond som ikke utøver ledelse eller administrasjon av de investeringsobjektene vi holder.
- **excluded** (stored, not used): verdipapirfond; alternative investeringsfond (AIF); regulerte investeringsfond; fond med egen forvaltning; fond som utøver ledelse

### 68.12 — Utvikling og salg av byggeprosjekter
- **keywords** (25): byggeprosjektutvikling; eiendomssalg; boligutvikling; eiendomsdeling; parsellering; eiendomsklaring; byggeprosjekt; eiendomsvirksomhet; fast eiendom; byggeprosjekter for salg; eiendomssamling; byggeprosjektforberedelse; boligbyggelag; eiendomsvidereutvikling; eiendomssalg for bygging; eiendomsparsellering; byggeprosjektutvikling for salg; eiendomssalg og utvikling; eiendomssalg for boliger; eiendomssalg for anlegg; eiendomssalg for bygging; eiendomssalg og forberedelse; eiendomssalg og klaring; eiendomssalg og utvikling; eiendomssalg og bygging
- **typical_descriptions**: Vi utvikler og selger byggeprosjekter for boliger og andre bygninger. | Vi deler fast eiendom i parseller og forbereder eiendom for bygging og salg. | Vi er engasjert i utvikling av byggeprosjekter for senere salg og videreutvikling.
- **excluded** (stored, not used): oppføring av bygninger; renovering av eksisterende bygninger; maler- og glassarbeid; anleggsarbeid for bygging; utleie av eiendom

### 71.20 — Teknisk prøving og analyse
- **keywords** (26): teknisk prøving; analyse av materialer; kjemisk testing; fysisk testing; materialprøving; kvalitetstesting; sikkerhetstesting; miljøanalyse; radiografisk testing; ytelsestesting; sammensetningsanalyse; renhetsanalyse; drivstoffanalyse; sikkerhetsvurdering; prøving av produkter; sertifisering; maskinetest; vibrasjonstest; akustisk test; stivhetstest; styrketest; radioaktivitetstest; modellprøving; laboratorieanalyse; kvalitetssikring; miljøindikatorer
- **typical_descriptions**: Vi utfører tekniske prøvninger og analyser av materialer og produkter for å sikre kvalitet og sikkerhet. | Vårt virksomhet omfatter fysisk og kjemisk testing av materialer samt sertifisering av produkter. | Vi tilbyr analyse- og prøvingsdienster for industrielle og miljørelaterte formål.
- **excluded** (stored, not used): inspeksjon av rør under reparasjon; stikkprøvetaking i logistikken; penetrasjonstest av datasystemer; rådgivning for sertifisering; DNA-sekvensering for forskning

### 75.00 — Veterinærtjenester
- **keywords** (25): dyrlege; dyrehelsehjelp; dyrekontroll; dyrebesøk; dyreoperasjoner; dyretransport; dyrekiropraktikk; dyrekosthold; dyrepatologi; dyrediagnostikk; dyrepleie; dyrebehandling; dyrebesiktelse; dyreundersøkelse; dyremedisiner; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje; dyre massasje
- **typical_descriptions**: Vi tilbyr fullverdige veterinære tjenester for både gårdsdyr og kjæledyr, inkludert sykepleie, operasjoner og diagnostikk. | Vår praksis spesialiserer seg på dyrehelsehjelp, dyrekontroll og kliniske undersøkelser for både husdyr og kjæledyr. | Vi utfører dyretransport, dyrekiropraktikk og dyrekostholdstjenester for alle typer dyr.
- **excluded** (stored, not used): drift av husdyrpleiesenter; saueklipping; husdyrkontroll; beitetjenester; dyrinsseminasjon

### 85.52 — Undervisning innenfor kultur
- **keywords** (26): kunstundervisning; musikkundervisning; dansundervisning; dramaskole; kunstskole; fotoskole; kulturundervisning; studio for kunst; kurs i scenekunst; undervisning i hobby; fritidsundervisning; selvutviklingsundervisning; lærer i kunst; instruktør i musikk; kunstlærer; danselærer; musikklærer; kulturkurs; kunstklasse; musikkklasse; dansklasse; undervisning i scenekunst; kunstundervisning for voksne; fotokurs; kunststudio; musikkstudio
- **typical_descriptions**: Vi tilbyr undervisning i musikk, kunst og dans for voksne og barn i fritids- og hobbyøyemed. | Vår skole gir strukturert undervisning i scenekunst og fotografisk uttrykk for personer som søker selvutvikling. | Vi er et studio som tilbyr kurs og undervisning i kunst, drama og musikk uten å gi formelle kvalifikasjoner.
- **excluded** (stored, not used): undervisning som fører til formell kvalifikasjon; utdanning i fremmedspråk; formidlingsaktiviteter; videregående opplæring; høyere utdanning

### 92.00 — Lotteri- og gamblingvirksomhet
- **keywords** (25): lotteri; gambling; veddemål; kasino; spillemaskiner; lodd; bookmaker; sportspodd; kortspill; quiz-app; veddemålsdrift; spill; innkastmaskiner; premier; veddemålsselskap; spillutnyttelse; spilldrift; spillaktiviteter; spillutvikling; spillforretning; spilltjenester; spillplattformer; spillapp; spillutvikling; spillplattform
- **typical_descriptions**: Drift av kasinoer og spillemaskiner med myntinnkast. | Arrangør av lotteri og quiz-app med premier. | Utøver av veddemålsaktiviteter innenfor sport og bookmaker-tjenester.
- **excluded** (stored, not used): drift av kortspillklubber; aktiviteter i idrettslag og -klubber; organisering av idrettsarrangementer; spill i private sammenhenger; spill i idrettsforeninger

### 93.29 — Fornøyelses- og fritidsaktiviteter ikke nevnt annet sted
- **keywords** (25): fornøyelsesaktiviteter; fritidsaktiviteter; karuseller; spill; fritidsparker; utleie av utstyr; datarom; airsoft; paintball; escape room; bowling; lyd- og lysforestillinger; fyrverkeri; selvbetjente fornøyelsesenheter; fornøyelsesparker; fritidsutstyr; utfluktsområder; laserspill; underholdningsaktiviteter; fornøyelsesarrangementer; fritidsarrangementer; fornøyelsesenheter; fritidsanlegg; fornøyelsesutstyr; fritidsaktiviteter i aldershjem
- **typical_descriptions**: Vi tilbyr diverse fornøyelses- og fritidsaktiviteter som karuseller, spill og escape room-aktiviteter for hele familien. | Drift av fritidsparker med utleie av fritidsutstyr og underholdningsarrangementer for alle aldersgrupper. | Vi organiserer og driftar fritids- og fornøyelsesaktiviteter som laserspill, bowling og fyrverkeri på arrangementer og fester.
- **excluded** (stored, not used): transport med kabelbaner og skiheiser; fisketurer og sjøfart med passasjerer; overnatting i fritidsparker; drift av campingplasser; sikkerhetsarrangementer ved konserter og utstillinger

### 94.91 — Aktiviteter i religiøse organisasjoner
- **keywords** (25): religiøs tjeneste; kirkeaktivitet; moskeetjenester; templeaktivitet; synagogetjenester; religiøs rekreasjon; begravelsesseremoni; klosteraktivitet; klostervesen; religiøs fellesskap; religiøs underholdning; religiøs kultur; religiøs fest; religiøs utøvelse; religiøs samling; religiøs praksis; religiøs rådgivning; religiøs veiledning; religiøs utdanning; religiøs formidling; religiøs tilbud; religiøs aktivitet; religiøs trossamfunn; religiøs fellesskapstjeneste; religiøs kirketjeneste
- **typical_descriptions**: Vi tilbyr religiøse tjenester og aktiviteter i kirker og andre religiøse steder. | Vi organiserer religiøse seremonier, inkludert begravelsesseremonier og andre religiøse begivenheter. | Vi arbeider med religiøs rekreasjon og tilbyr tjenester i klostre og klostervesen.
- **excluded** (stored, not used): religiøs utdanning; helsetjenester fra religiøse organisasjoner; sosialtjenester fra religiøse organisasjoner; undervisning i religiøse sammenhenger; religiøs helsearbeid

### 95.40 — Formidlingstjenester tilknyttet reparasjon og vedlikehold av datamaskiner, husholdningsvarer og varer til personlig bruk, og motorvogner og motorsykler
- **keywords** (26): formidlingstjenester; reparasjon; vedlikehold; datamaskiner; husholdningsvarer; personlige varer; motorvogner; motorsykler; kundekontakt; tjenesteleverandører; gebyr; provisjon; annonseplass; digitale plattformer; telefon; post; oppfølging; kundeservice; tjenesteforbindelser; kundekontakt; reparasjonsservice; vedlikeholdstjenester; formidling; tjenesteforbindelser; kundekontakt; tjenesteleverandør
- **typical_descriptions**: Vi fungerer som en mellomtjener mellom kunder og leverandører av reparasjonstjenester for datamaskiner og husholdningsvarer. | Vi tilbyr formidling av vedlikeholdstjenester for motorvogner og motorsykler gjennom både digitale og tradisjonelle kanaler. | Vår virksomhet består i å knytte sammen kunder med tjenesteleverandører innen reparasjon og vedlikehold av personlige varer.
- **excluded** (stored, not used): (none)

