# CD-skanner – notater for Claude

- Hovedproduktet er iPhone-appen i `ios/` (SwiftUI, iOS 17+, Swift 5-modus, ingen eksterne pakker).
- Xcode-prosjektet bruker synkroniserte mapper (objectVersion 77): nye filer under `ios/CDSkanner/` kommer automatisk med. Ikke legg til filreferanser i `project.pbxproj` for hånd.
- Instruksen til bildemodellen ligger i `ios/CDSkanner/skanneprompt.txt` og deles med `tools/sammenlign_modeller.py`. Formattilleggene (`Formatvalg.instrukstillegg` / `FORMATTILLEGG`) og JSON-formatet (`rygger_sett`, `uleselige`, `plater[artist, album, format, katalognummer, sikkerhet, merknad]`) må holdes likt begge steder.
- Discogs: maks 60 kall/min. All trafikk går gjennom `DiscogsKlient` (actor med innebygd venting).
- Brukergrensesnitt, kode og kommentarer er på norsk (bokmål). Unngå æøå i fil- og typenavn.
- `prototype/` er eldre forsøk og brukes bare som referanse.
- `FUNKSJONER.md` er oversikten over alle funksjoner, hva som står igjen, og loggen. Oppdater den i samme commit når en funksjon legges til, endres eller fjernes.
