# CD-Hylle-Skanner (MVP v0.1)

Et Python- og React Native-basert verktøy for lynrask skanning, tolking og arkivering av fysiske CD-samlinger basert på bilder av platerygger. 

Systemet bruker en visuell AI-modell til å identifisere artister, albumtitler og plateselskaper direkte fra ustrukturerte bilder av CD-stabler, selv under utfordrende lysforhold og med gjenskinn i plastcovere.

---

## 🛠 Arkitektur & Komponenter

Applikasjonen er delt i to uavhengige moduler:

### 1. Backend (`/`)
* **Rammeverk:** FastAPI (Python)
* **Kjerne-logikk:** Mottar råbilder via en POST-forespørsel (`/scan`), vasker dataene og sender dem videre til Googles `gemini-2.5-pro`-modell med et strengt systemprompt.
* **Modell-instruks:** Modellen er instruert til å returnere ren, strukturert JSON (Artist, Album, Kommentar) uten AI-buzzwords, samt være fullstendig ærlig i kommentarfeltet dersom tekst er uleselig eller basert på deduksjon (f.eks. gjenkjenning av plateselskap-logoer).

### 2. Frontend (`/cd-skanner-frontend`)
* **Rammeverk:** React Native med Expo Go for kjapp reallive-testing på mobil.
* **Funksjonalitet:** Et minimalistisk og ryddig grensesnitt med én primærknapp: *«Ta bilde av hylle»*. Bildet skytes med telefonens eget kamera og sendes direkte som Multipart FormData til backenden.

---

## 📈 Status, Erfaringer & Kjente Avvik

Under de første testkjøringene har arkitekturen bevist ekstremt sterke evner til visuell deduksjon, men også avdekket klassiske barndomssykdommer for en tidlig versjon:

* **Styrker:** Modellen klarer å identifisere artister utelukkende basert på albumtittel og logoer (f.eks. *R.E.M. – Reveal* via Warner Bros.-logoen) selv om artistnavnet er skjult.
* **Sårbarheter ved gjenskinn:** Kraftig lysrefleksjon i CD-covere kan føre til at artistnavn faller ut (f.eks. *The September When – Huggermugger* ble stående med ukjent artist).
* **Falske positiver:** Ved uleselig tekst kan synsmodellen bli overkreativ og hallusinere uønskede pop-artister (f.eks. *Christina Aguilera*) inn i samlingen basert på tynne, metalliske rygger. Dette løses med bedre kameravinkel eller strengere filtrering i promptet.

---

## 🚀 Veien Videre (Fredagstesten)

Neste milesteol er en **reell live-test i felten** på bruktbutikken. For å slippe avhengighet av lokal maskinvare hjemme, er planen videre:

1. **Sky-migrering:** Klargjøre Python-backenden for ekstern hosting ved å konfigurere `requirements.txt` og `Procfile`.
2. **Deploy:** Rulle ut backenden på en webtjener (Render) for 100 % global tilgjengelighet over 4G/5G.
3. **Produksjonstest:** Skanne fysiske kasser live i butikken for umiddelbar verifisering av potensielle kjøp.
