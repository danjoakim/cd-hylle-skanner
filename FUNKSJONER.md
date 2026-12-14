# Skivejeger – funksjoner og logg

Oversikt over alt appen kan, hvor det ligger i koden, og hva som står igjen.
Oppdateres hver gang en funksjon legges til eller endres.

Sist oppdatert: 5. desember 2026

---

## 1. Jakt (fanen «Jakt»)

Til bruk i butikken: finn ut hva som står i hylla uten å stå tett inntil.

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Bilde av rygger | Ta bilde av CD-, LP- eller kassettrygger i hylle, kasse eller bunke. Bildemodellen (Gemini eller Mistral) leser artist, album, format og katalognummer. | `Skanner.swift`, `Bildeklienter.swift`, `skanneprompt.txt` |
| Flere bilder per økt | Funn fra alle bilder slås sammen, også mot gjenskinn. Appen sier fra når mange rygger var uleselige. | `Skanner.slaSammen` |
| Formatvalg | «Leter etter»: Alle, CD, LP eller Kassett. Styrer instruksen og Discogs-søket. | `Formatvalg` i `Modeller.swift` |
| Discogs-oppslag | Hvert funn bekreftes på Discogs: riktig navn, år, omslag og laveste pris. Alle funn slås opp først og prisene etterpå, så listen fylles raskt (Discogs tillater ett kall i sekundet). Ved like gode treff foretrekkes norske, skandinaviske og europeiske utgaver. Singler, promoer og EP-er med samme tittel som et album får lavere prioritet. Detaljsiden sier fra når utgaven er gjettet ut fra tittelen. | `DiscogsKlient.finnUtgivelse`, `landbonus` |
| Katalognummer | Katalognummeret på ryggen søkes først, så riktig utgave velges (Thriller og Thriller 25 skilles). Ulike katalognumre blir ulike funn. | `finnUtgivelse`, `finnKatalognummer`, `Skanner.erSamme` |
| Selvtitulerte album | Står bare bandnavnet på ryggen, prøves albumet med samme navn som bandet. Merkes «antatt selvtitulert». | `Skanner.kjorDiscogs` |
| Strekkode i bilde | Strekkoder i vanlige bilder leses først og gir nøyaktig utgave uten bildemodell. | `Strekkodeleser.swift` |
| Live strekkodeskanning | «Strekkode»: hold baksiden foran kameraet. Bipp og vibrasjon, plate etter plate. Deler flere pressinger koden, velges riktig format og deretter norsk, skandinavisk eller europeisk utgave. | `StrekkodeVisning.swift`, `Bipper.swift`, `bipp.wav` |
| Har du den fra før? | Funn merkes «Har fra før» (samme utgave) eller «Har albumet» (annen utgave), sjekket mot Min samling. | `Samling.eierstatus` |
| Ønsketreff | Ønskelisten ligger i bakgrunnen: funn som passer, får en stjerne der de står i listen. Ingen egen seksjon øverst, og ingen stjerne på album du har fra før. | `HovedVisning.erOnsket`, `Onskeliste.swift` |
| Del listen | Funnene kan deles som tekst (semikolonseparert). | `Skanner.delbarTekst` |
| Tøm listen | Knappen ved «Funnet» (og «Ny økt» i ⋯-menyen) tømmer funn og bilder etter bekreftelse. Ønskeliste og samling beholdes. | `Skanner.nyOkt` |
| Bilde fra bilderullen | I ⋯-menyen, til testing hjemme og i simulatoren. | `HovedVisning.swift` |
| Forklarende knapper | Mangler nøkkel eller token, forklarer knappen hva som mangler og leder til innstillingene. | `HovedVisning.Mangler` |

## 2. Min samling (fanen «Samling»)

Platene du eier. Virker uten Discogs-konto.

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Egen samling | Lagres på telefonen og kommer med i iCloud-sikkerhetskopien. | `Samling.swift` (`min-samling.json`) |
| Bipp inn platene | Strekkodeskanner i samlingsmodus: platene går rett i samlingen, ikke i jakten. Duplikatvarsel: samme utgave legges ikke inn igjen («Du har denne fra før»), og en annen utgave av et album du har, legges inn med varsel og vibrasjon. | `StrekkodeVisning(samlingsmodus:)` |
| Søk etter plate | For plater uten strekkode: søk på artist, tittel eller katalognummer og trykk på utgaven du har. Den regnes som bekreftet og legges også på Discogs hvis det er slått på. I «+»-menyen i Samling. | `DiscogsSokVisning.swift` |
| Skriv inn selv | Artist, album, format og år for hånd. Kan også redigeres senere. | `NyPlateVisning` |
| Hent fra Discogs | Henter Discogs-samlingen og legger inn platene som mangler. Fjerner aldri noe. | `Samling.hentFraDiscogs` |
| Legg på Discogs også | Valg i innstillingene: nye plater legges også i Discogs-samlingen. | `Innstillinger.speilTilDiscogs` |
| Rutenett og liste | Omslag i rutenett med format og terning, eller liste. | `SamlingVisning.swift` |
| Søk, filtre, sortering | Søk på artist og album. Filtre: Alle, CD, LP, Kassett, Uten terning, RS 500, 1001, Norske klassikere. Sortering: artist (standard), album, sist lagt til, terningkast. | `SamlingVisning.swift` |
| Alfabetisk hylle | Ved sortering på artist eller album deles samlingen i bokstaver med overskrifter som blir stående mens du blar, og et bokstavregister langs høyre kant (fra 20 plater). «The» teller ikke, Discogs-tall som «(2)» fjernes, Æ Ø Å kommer etter Z, og tall og tegn samles under #. Samme artist står med eldste plate først. Ved artistsortering står artisten øverst på hver plate. Terningkast deles i bolker per terning. | `Alfabet.swift`, `SamlingVisning.swift` |
| Legg i samlingen fra jakten | Fra detaljsiden til et funn. | `FunnDetaljVisning.samlingsseksjon` |
| Fjern fra samlingen | Bare i appen, ikke på Discogs. Terning og anmeldelse beholdes. | `SamlingsplateVisning` |
| Velg utgaven du har | Utgavevelger: utgavene med samme strekkode (også uoffisielle piratplater, merket) og alle utgavene av albumet, med format, land, år, plateselskap, katalognummer og antall eiere. Søkefeltet filtrerer listen, og kan også søke fritt på Discogs («Pink Floyd Division Bell», «CD EMD 1055») når hele albumet er feil. Albumet hentes også fra uoffisielle strekkodetreff, så en piratsamler i samlingen ikke stenger for riktig utgave. Treffene vises etter hvert som de kommer; utgavelisten hentes 50 om gangen i samme format som platen («Hent flere», «Vis alle formater»), fordi Discogs er treg på album med hundrevis av utgaver. Valgt utgave byttes i samlingen og på Discogs (den gamle fjernes), og regnes som bekreftet. Fra detaljsiden og fra resultatkortet når du bipper. Fra resultatkortet i jakten byttes funnet i listen (med ny pris), og platen i samlingen også hvis den ble lagt rett inn fra samme strekkode. | `UtgavevelgerVisning.swift`, `DiscogsKlient.versjoner`, `utgaverMedStrekkode` |
| Riktig utgave | Utgaver gjettet ut fra tittelen legges ikke på Discogs. Bipper du strekkoden senere, rettes platen og legges på Discogs. «Bipp strekkoden for riktig utgave» på detaljsiden bytter utgaven, også på Discogs (den gamle fjernes). «Dette er riktig utgave» bekrefter en utgave du har sjekket selv, for plater uten strekkode. | `Samling.byttUtgave`, `StrekkodeVisning(erstatter:)` |

## 3. Om albumet (detaljsiden)

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Omtale fra Wikipedia | Hele innledningen av artikkelen, norsk først, engelsk når den norske er svært kort. Artikkelen finnes via Discogs-ID i Wikidata, ikke ved å gjette på tittelen. | `Wikiklient.swift`, `Albuminfo.swift` |
| Omtale av artisten | Når albumet ikke har artikkel: artistens Wikipedia-artikkel, ellers artistprofilen på Discogs. | `Wikiklient.artistomtale`, `DiscogsKlient.artistprofil` |
| Sjanger, spor, merknader | Fra Discogs, for akkurat denne utgaven. | `DiscogsKlient.utgave` |
| Avsnitt og formatering | Teksten vises i avsnitt. Fet og kursiv fra Discogs beholdes. | `Avsnitt` i `AlbuminfoSeksjon.swift` |
| Lagres på telefonen | 90 dager, så den vises uten dekning. Tidsgrense 25 sekunder, og Discogs-delen prøves igjen hvis den ikke kom med. | `Albuminfolager` |

## 4. Terningkast og anmeldelser

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Din terning | 1–6 på detaljsiden. Trykk igjen for å fjerne. Gjelder albumet uansett utgave. | `Vurderinger.swift` |
| Anmeldelse | Så lang du vil, med ordtelling. Lagres mens du skriver. | `AnmeldelseVisning.swift` |
| Norske anmeldere (prøveversjon) | «Finn norske terningkast»: Gemini med Google-søk finner norske anmeldelser. Bare treff med lenke til et nettsted fra søket vises. Kun når du trykker. | `Anmelderklient.swift`, `Kritikere.swift`, `KritikerSeksjon.swift` |

## 4b. Nettsiden (olavesen.eu)

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Send til nettsiden | Knapp under anmeldelsen: sender den som utkast til WordPress (tittel «Artist – Album», tekst i avsnitt, ingress, artist, album, år, format, terningkast, Discogs-lenke). Sendt anmeldelse kan oppdateres; status endres ikke, så en publisert anmeldelse forblir publisert. Lenke til utkastet i WordPress. | `Nettsideklient.swift`, `AnmeldelseVisning.swift` |
| Innstillinger | Adresse (standard https://olavesen.eu), brukernavn og applikasjonspassord (i nøkkelringen). | `InnstillingerVisning.swift` |
| WordPress-tillegget | «Olavesen anmeldelser»: innholdstypen Anmeldelse på /anmeldelser/, feltboks, terning og faktaboks rundt teksten, kortkoder til Elementor-maler, schema.org Review av MusicAlbum i Yoast-grafen. | `wordpress/olavesen-anmeldelser/` |

## 5. Albumlister

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Rolling Stone 500 | 2023-utgaven, med plassering («RS 500 #42»). | `lister.json`, `Albumlister.swift` |
| 1001 album du må høre før du dør | Første utgave (2005), som den norske boka fra 2006 bygger på. | `lister.json` |
| Merker | På funn i jakten og på detaljsiden. I rutenettet i Min samling som små runde lapper øverst til høyre på omslaget (rust: RS 500 med plassnummer, svart: 1001, blå: NAK), og som stille tekst i listevisningen. Matcher på Discogs-master, ellers artist og tittel. | `Listemerker` i `ListeVisning.swift` |
| Oversikt | «Du har x av 500», med Har, Mangler og Alle. | `ListeOversiktVisning` |
| Fremdriftskort | Øverst i Min samling: listenavn, «x / 500» og en fremdriftslinje. Trykk åpner oversikten. | `Listefremdrift` i `SamlingVisning.swift` |
| Norske albumklassikere | Albumene fra serien Norske albumklassikere. Serien er bare kilden: listen gjelder albumet, så original-LP, gammel CD og nyutgivelsen teller likt. Samlealbum er holdt utenfor. Filter «Norske klassikere». | `liste-norske-klassikere.json`, `tools/undersok_nak.py`, `tools/lag_nak_liste.py`, workflowene «nak» og «nak-liste» |
| Henting | Workflowen «lister» henter listene fra MusicBrainz (ca. 40 minutter), lagrer `lister.json` og sender appen til TestFlight. | `tools/hent_lister.py`, `.github/workflows/lister.yml` |

## 6. Ønskeliste (fanen «Ønskeliste»)

| Funksjon | Hva den gjør | Kode |
|---|---|---|
| Artister og album | Uten album gjelder alle plater med artisten. Tåler små skrivefeil i lesingen. | `Onskeliste.swift`, `OnskelisteVisning.swift` |
| Fra detaljsiden | «Legg [artist] i ønskelisten», og «Legg i ønskelisten på Discogs». | `FunnDetaljVisning.swift` |

## 7. Innstillinger

- Bildemodell: Gemini (standard `gemini-3.8-flash`) eller Mistral (`mistral-medium-latest`), med egen nøkkel.
- Discogs-token og valuta for pris (EUR, USD, GBP, SEK. Discogs har ikke NOK).
- Discogs-samling: konto, sist hentet, «Hent samlingen fra Discogs», «Legg nye plater på Discogs også».
- Bippelyd ved strekkode (vibrasjon uansett, lyden følger lydløs-bryteren).
- Nøkler og token lagres i iOS-nøkkelringen, aldri i koden eller på GitHub.

## 8. Utseende

- Navnet Skivejeger i Playfair Display Black Italic.
- App-ikon: en vinylplate i riktige LP-proporsjoner på kremfarget bakgrunn, oksblodrød etikett med stor serif-S (Lora) og hullet gjennom, og en dartpil med gullflight som står skrått ut av rillene. Kilden ligger i `design/ikon/appikon-gullpil.svg`.
- Aksentfarge #B4410F.
- Skisser av skjermene ligger i designlerretet «CD-skanner – skjermbilder».

## 9. Bygg og levering

- `bygg.yml`: kompilerer ved hver push til `ios/` (macos-15-intel).
- `testflight.yml`: bygger og laster opp til TestFlight (macos-26, Xcode 26). Startes for hånd eller av listejobben.
- `lister.yml`: henter albumlistene fra MusicBrainz.
- Repoet er offentlig, så GitHub Actions er gratis.
- `tools/sammenlign_modeller.py`: sammenligner Gemini og Mistral på egne bilder, med Discogs-bekreftelse og katalognummer.

## 10. Lagring på telefonen

Alt ligger i Application Support og kommer med i iCloud-sikkerhetskopien. Det synkroniseres ikke mellom enheter.

| Fil | Innhold |
|---|---|
| `min-samling.json` | Samlingen |
| `vurderinger.json` | Terningkast og anmeldelser |
| `onskeliste.json` | Ønskelisten |
| `okt.json` | Funnene i jakten |
| `albuminfo-3.json` | Omtaler, sjanger og spor |
| `kritikere.json` | Norske terningkast |

---

## Står igjen / ideer

- **Nøkler for andre brukere:** en serverfunksjon (for eksempel Supabase i EU) som kaller Gemini, så vanlige brukere slipper egne nøkler. Må på plass før andre enn deg får appen.
- **Synk mellom enheter:** SwiftData med iCloud, når det trengs.
- **Nytt design for olavesen.eu:** musikkmagasin med anmeldelsene i front, porteføljen beholdt under en meny i samme design. Elementor og Yoast.
- **Profiler og flere anmeldere.**
- **Eget kamera mot gjenskinn:** dempet eksponering (omtrent −0,7 trinn) og varsel om gjenskinn i søkeren («vipp telefonen litt»). Venter etter ønske (5. des. 2026).
- **Høyere oppløsning eller bildet delt i to** for lengre rekkevidde. Ikke bestemt.
- **Mindre tenking i bildemodellen** for raskere lesing, hvis lesingen er det som tar tid. Må testes mot lesekvaliteten.
- **Bedre rangering av strekkodetreff:** offisielle før uoffisielle (piratplater med kopiert strekkode), så format, antall eiere på Discogs og land. Samleplater med «Various» trekkes ned. Vurdert 6. des. 2026, venter.
- **Matrisekode:** felt på detaljsiden som sjekkes mot utgavene for å finne nøyaktig pressing. Discogs-API-et kan ikke søke på matrisekode, så kandidatene må hentes én og én.
- **Teste lesekvaliteten:** Gemini mot Mistral mot Apples modell.
- **Norske terningkast:** se om prøveversjonen treffer godt nok, og vurder å legge inn karakterer for hånd.
- **Rettigheter før App Store:** sjekk bruken av listene og Discogs-omslag før appen gjøres offentlig.
- Gul varseltrekant ved TestFlight-opplasting er ikke sjekket.

---

## Logg

| Dato | Endring |
|---|---|
| 2026-05 | Prototype i Cursor: Expo-app, Gemini-backend og EasyOCR (`prototype/`). |
| 2026-12-04 | iPhone-app i SwiftUI: bildemodell og Discogs uten server. |
| 2026-12-04 | «Fra bilder» fjernet fra hovedknappene. Formatvalg: Alle, CD, LP, kassett. |
| 2026-12-04 | Strekkodelesing i bilder, og live strekkodeskanning med bippelyd. |
| 2026-12-04 | Discogs-samling: dublettvarsel, legg i samling og ønskeliste. |
| 2026-12-04 | Terningkast og anmeldelse på egne plater. |
| 2026-12-04 | Bygg i GitHub: kompilering ved push og TestFlight. |
| 2026-12-04 | Navnet Skivejeger, jegeren som app-ikon, Playfair Display i tittelen. |
| 2026-12-04 | Knappene forklarer hva som mangler i stedet for å være grå. |
| 2026-12-04 | Min samling: egen samling i appen, fanelinje (Jakt, Samling, Ønskeliste). |
| 2026-12-04 | Om albumet: omtale fra Wikipedia, sjanger og spor fra Discogs. |
| 2026-12-04 | Norske terningkast ved siden av din egen terning (prøveversjon). |
| 2026-12-05 | Omtalen hentes uavhengig av visningen, med tidsgrense, i avsnitt, og med artistomtale når albumet mangler artikkel. |
| 2026-12-05 | Albumlister: Rolling Stone 500 og 1001 album, med merker, oversikt og filtre. |
| 2026-12-05 | Selvtitulerte album når bare bandnavnet står på ryggen. |
| 2026-12-05 | Katalognummer fra ryggen gir riktig utgave. |
| 2026-12-05 | «Tøm listen»-knapp ved «Funnet», så hele listen kan tømmes etter et søk. |
| 2026-12-05 | Norske og europeiske utgaver foretrekkes når bare tittelen er lest, og gjettede utgaver merkes. |
| 2026-12-05 | Gjettede utgaver holdes unna Discogs. Strekkoden retter utgaven, og feil utgave kan byttes ut også på Discogs. |
| 2026-12-05 | «Dette er riktig utgave»: bekreft utgaven selv for plater uten strekkode. |
| 2026-12-05 | Min samling: fremdriftskort for albumlistene, og undertittel med fordeling på format. |
| 2026-12-05 | Album foretrekkes framfor singler og promoer med samme tittel, og hele tittelen (også tall som «81/92») leses. |
| 2026-12-05 | Bipp retter også gjettet plate med nesten samme tittel (singel mot album). Duplikatvarsel når du bipper inn en annen utgave av et album du har. |
| 2026-12-05 | Raskere liste: prisene hentes etter at alle funn er slått opp. |
| 2026-12-05 | Norske albumklassikere som albumliste (uten samlealbum), med filter og fremdriftskort. |
| 2026-12-06 | Utgavevelger: velg utgaven du faktisk har blant utgavene med samme strekkode og alle utgavene av albumet. |
| 2026-12-06 | Utgavevelgeren viser treff etter hvert og henter 50 utgaver om gangen i riktig format. |
| 2026-12-06 | Utgavevelgeren: fritt søk på Discogs, og riktig album selv når en piratsamler ligger i samlingen. |
| 2026-12-06 | Utgavevelgeren virker fra resultatkortet etter bipp også når platen ikke er i samlingen (viste «Fant ingen flere utgaver»). |
| 2026-12-06 | «Feil plate? Velg utgaven du har» også når du bipper inn i Samling. |
| 2026-12-06 | Ønskelisten i bakgrunnen: ingen egen seksjon på forsiden, og ingen stjerne på album du har fra før. |
| 2026-12-06 | «Søk etter plate» i Samling: legg inn plater uten strekkode ved å velge utgaven på Discogs. |
| 2026-12-06 | Nettsiden: WordPress-tillegget «Olavesen anmeldelser» og «Send til nettsiden» i appen (utkast via REST-API og applikasjonspassord). |
| 2026-12-07 | Min samling sorteres alfabetisk etter artist som standard, med bokstavoverskrifter og bokstavregister. |
| 2026-12-07 | Listemerkene er fjernet fra rutenettet i Min samling og vises som stille tekst i listevisningen. Detaljsiden og filtrene viser fortsatt listene. |
| 2026-12-07 | Listelapper: runde «prislapper» på omslaget i rutenettet, én per liste. |
| 2026-12-07 | Nytt app-ikon: vinylplate med stor S på etiketten og en gull dartpil i rillene. |
| 2026-12-08 | Bildemodellens svar tolkes romsligere (andre feltnavn, innpakket svar, enkeltplater som ikke kan leses hoppes over). Finner modellen ingen rygger, beholdes bildet som «Feilet» med modellens svar, så det kan prøves på nytt. |
| 2026-12-08 | Logoen (vinylplata med S og gull dartpil) brukes også inne i appen: øverst til venstre i Jakt, på tom Jakt-skjerm og på tom samling. Jegeren er fjernet. |
| 2026-12-09 | Strekkode fra Jakt med «Legg rett i samlingen» på: platene som bippes inn, blir ikke liggende i jakten med «I samlingen»-varsel. De fjernes fra økten når skanneren lukkes. Funn som lå i økten fra før, beholdes. |
| 2026-12-14 | Raskere: Gemini 3-modeller får lavt tenkenivå (og ingen lav temperatur, som Google fraråder), med automatisk nytt forsøk uten om modellen ikke godtar det. Discogs-kallene går tett så lenge telleren fra Discogs viser god margin, og ned til ett i sekundet nær grensen på 60 i minuttet. |
| 2026-12-14 | Funn fra ønskelisten står i en egen seksjon øverst i jakten («Fra ønskelisten!»), og hvert nytt ønskefunn gir et pling (og et lite vibrasjonsdunk). Lyden følger bippelyd-innstillingen. |
