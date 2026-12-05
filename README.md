# Skivejeger (CD-skanner)

En iPhone-app for å finne ut hvilke CD-er som står i en bruktbutikk, uten å måtte stå tett inntil hylla.

**Alle funksjoner, hva som står igjen, og loggen: se [FUNKSJONER.md](FUNKSJONER.md).**

Ta bilde av CD-ryggene, enten de står i en hylle, ligger i en kasse eller i en bunke. Appen leser ryggene med en bildemodell, slår opp hvert funn på Discogs og viser en liste med album, år, omslag og laveste pris. Plater på ønskelisten legges øverst.

## Slik fungerer det

```
bilde(r) fra kamera eller bilderull
  → skaleres ned til maks 2560 px
  → strekkode i bildet? → Discogs-oppslag på koden (nøyaktig utgave), ferdig
  → ellers: bildemodell (Gemini eller Mistral) leser ryggene → JSON
  → funn fra alle bilder i økten slås sammen
  → Discogs: riktig navn, år, omslag, laveste pris (CD-utgaver foretrekkes)
  → liste, med ønsketreff øverst
```

- **Ingen server.** Appen snakker direkte med bildemodellen og Discogs, så den virker i butikken over mobilnett.
- **Gjenskinn.** Bildemodellen oppgir hvor mange rygger den ikke kunne lese. Appen ber deg da ta et bilde til fra en annen vinkel. Funnene slås sammen, og duplikater fjernes (også via Discogs-ID).
- **Strekkode, med bipp.** «Strekkode»-knappen åpner en live-skanner: hold baksiden av platen foran kameraet, så bipper det og nøyaktig riktig utgave havner i listen. Du kan bippe plate etter plate uten å trykke. Strekkoder i vanlige bilder blir også lest, og da brukes ikke bildemodellen for det bildet.
- **Har du den fra før?** Appen henter Discogs-samlingen din og lagrer den på telefonen. Plater du allerede eier, merkes «Har fra før» (samme utgave) eller «Har albumet» (annen utgave). Fra detaljsiden kan du legge en plate i samlingen eller i ønskelisten på Discogs, og strekkodeskanneren kan legge plater rett i samlingen.
- **Terningkast og anmeldelse.** Gi plata en terning fra 1 til 6 og skriv en anmeldelse, kort eller lang. Vurderingen gjelder albumet uansett utgave, og lagres på telefonen. Dette er første steg mot terningkast fra mange anmeldere.
- **Discogs som fasit.** En lesning som ikke finnes på Discogs, markeres som «ikke funnet». Det er ofte et tegn på at modellen har lest feil.
- **Nøkler** legges inn i appen og lagres i iOS-nøkkelringen. De ligger aldri i koden.
- **Ingen eksterne pakker.** Bare SwiftUI og Apples egne rammeverk.

## Kom i gang

Krever Xcode 16 eller nyere og iOS 17 eller nyere på telefonen.

1. Åpne `ios/CDSkanner.xcodeproj` i Xcode.
2. Velg målet **CDSkanner** → **Signing & Capabilities** → velg teamet ditt under **Team**.
   Endre **Bundle Identifier** hvis Xcode sier at `no.olavesen.cdskanner` er opptatt.
3. Koble til iPhonen, velg den som mål og trykk ▶︎.
   (Første gang må du kanskje slå på utviklermodus på telefonen og stole på utvikleren under Innstillinger → Generelt → VPN og enhetsadministrasjon.)
4. I appen: ⋯ → Innstillinger. Legg inn:
   - **Gemini-nøkkel** fra [Google AI Studio](https://aistudio.google.com/apikey), *eller* **Mistral-nøkkel** fra [Mistral](https://console.mistral.ai/api-keys)
   - **Discogs-token** fra [discogs.com/settings/developers](https://www.discogs.com/settings/developers)

## Bygg i GitHub

- **`bygg`** kompilerer appen ved hver push som endrer `ios/`. Den trenger ingen nøkler. Kompileringsfeil vises som røde linjer på siden for kjøringen under *Actions*.
- **`testflight`** bygger, signerer og sender appen til TestFlight, akkurat som Prek!. Kjøres for hånd: *Actions → testflight → Run workflow*.

Første gang for TestFlight:
1. Legg inn de samme tre hemmelighetene som i Prek!-repoet, under *Settings → Secrets and variables → Actions* i dette repoet: `ASC_KEY_ID`, `ASC_ISSUER_ID` og `ASC_KEY_P8`. Hemmeligheter deles ikke mellom repoer.
2. Registrer bundle-ID-en `no.olavesen.cdskanner` på [developer.apple.com](https://developer.apple.com/account/resources/identifiers/list) (*Identifiers → +*).
3. Opprett appen i [App Store Connect](https://appstoreconnect.apple.com/apps) (*+ → New App*), med den bundle-ID-en. Navnet må være unikt i App Store, så velg et som er ledig.
4. Kjør `testflight`. Bygget dukker opp i TestFlight-appen på telefonen etter noen minutter.

## Hvilken bildemodell er best?

Det må testes på ekte bilder. `tools/sammenlign_modeller.py` kjører Gemini og Mistral på de samme bildene, med samme instruks som appen (`ios/CDSkanner/skanneprompt.txt`). Den teller også hvor mange funn som bekreftes på Discogs:

```bash
# Nøkler i .env i rotmappen: GEMINI_API_KEY, MISTRAL_API_KEY, DISCOGS_TOKEN
python3 tools/sammenlign_modeller.py bilder/test/*.jpg
```

Bare standardbiblioteket trengs. Er Pillow installert, skaleres bildene ned slik som i appen.

Instruksen til modellen ligger i `ios/CDSkanner/skanneprompt.txt`. Endrer du den der, endres både appen og testverktøyet.

## Mappestruktur

| Mappe | Innhold |
|---|---|
| `ios/` | iPhone-appen (SwiftUI) |
| `ios/CDSkanner/Modell/` | Funn, sammenslåing, ønskeliste, innstillinger, tekstmatching |
| `ios/CDSkanner/Tjenester/` | Klienter for Gemini, Mistral og Discogs |
| `ios/CDSkanner/Visninger/` | Skjermbildene |
| `tools/` | Sammenligning av bildemodeller |
| `prototype/gemini-backend/` | Første versjon: FastAPI-server med Gemini Vision |
| `prototype/expo-frontend/` | Første versjon: Expo-app som sendte bildet til serveren |
| `prototype/easyocr/` | Tidlig versjon med EasyOCR og Discogs (fra jobbmaskinen) |

## Begrensninger

- Bildene sendes til leverandøren av bildemodellen (Google eller Mistral).
- Discogs tillater 60 kall i minuttet. Appen venter litt over ett sekund mellom hvert kall, så en hylle med 30 plater tar omtrent ett minutt å slå opp ferdig.
- Discogs har ikke norske kroner. Prisen vises i EUR, USD, GBP eller SEK.
- Prisen er laveste pris akkurat nå for den utgaven appen fant. Utgaven er ikke nødvendigvis den samme som står i hylla.
