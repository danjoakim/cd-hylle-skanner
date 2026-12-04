# CD-hylle-skanner

Prototype i Python som leser tekst fra bilder av CD-rygger, slår opp utgivelser på Discogs og eksporterer en samlingsliste til CSV.

## Hva den gjør

1. **Bildebehandling (OpenCV)**  
   Bildet gjøres om til gråtoner, støy dempes, kontrasten økes (CLAHE) og teksten skjerpes med adaptiv terskling.

2. **OCR (EasyOCR)**  
   Teksten leses i fire retninger (0°, 90°, 180° og 270°), så både horisontale og vertikale rygger fanges opp. Første skanning kan ta flere minutter. Resultatet lagres i `ocr_cache.json`.

3. **Støyfilter**  
   Korte fragmenter og generiske enkeltord (for eksempel `success`, `land`, `music`) hoppes over, med mindre de er koblet til en kjent artist.

4. **Discogs-oppslag**  
   Gjenstående tekstfragmenter sendes til Discogs sitt søke-API (`type=release` og `type=artist`). For hvert treff hentes albumtittel, utgivelsesår og en markedsverdi i EUR. Discogs har ikke en offentlig snittpris for alle salg, så verdien er snitt av prisforslag når det finnes, ellers laveste listepris.

5. **Ønskeliste**  
   Fuzzy matching (`rapidfuzz`) sjekker teksten mot artistene **Vamp**, **Sissel** og **16 Horsepower**. Fragmentet `Horn` søkes spesifikt som **Melissa Horn**, og kobles ikke til 16 Horsepower.

6. **CSV-eksport**  
   Hver kjøring som finner Discogs-treff skriver `cd_samling_eksport.csv` (UTF-8) med kolonnene:

   | Kolonne | Innhold |
   |---|---|
   | Artist | Artist fra Discogs |
   | Albumtittel | Albumtittel |
   | Utgivelsesår | År |
   | Markedsverdi (EUR) | Pris i EUR |
   | Release-ID | Discogs release-ID |
   | Dato skannet | Dato for kjøringen |

## Hva pakken inneholder

| Fil | Rolle |
|---|---|
| `cd_hylle_skanner.py` | Hele appen (OCR, cache, Discogs, CSV) |
| `requirements.txt` | Python-avhengigheter |
| `.env.example` | Mal for Discogs-token |
| `.gitignore` | Filer som ikke skal versjoneres |
| `README.md` | Denne filen |

Disse opprettes lokalt når du kjører appen, og er **ikke** med i zip-filen:

| Fil / mappe | Hvorfor den utelates |
|---|---|
| `.env` | Inneholder personlig Discogs-token |
| `.venv/` | Lokalt Python-miljø |
| `.easyocr_models/` | Nedlastede OCR-modeller (store) |
| `ocr_cache.json` | Cache fra forrige skanning |
| `cd_samling_eksport.csv` | Resultatfil fra forrige kjøring |
| `bilder/` | Dine egne hyllebilder |

## Hvordan den er bygget

Ett enkelt skript, uten web-rammeverk eller database.

```
bilde
  → OpenCV (gråtoner, kontrast, terskling)
  → EasyOCR (fire rotasjoner)
  → ocr_cache.json
  → støyfilter + artist-overrides
  → Discogs API (søk + markedsverdi)
  → terminal + cd_samling_eksport.csv
```

- **OpenCV** forbehandler bildet før OCR.
- **EasyOCR** (PyTorch) leser tekst. Modeller lastes ned til `.easyocr_models/` første gang. Ingen separat Tesseract-installasjon.
- **rapidfuzz** gjør fuzzy matching mot ønskelisten.
- **urllib** kaller Discogs (`https://api.discogs.com`) med token fra `.env`. SSL bruker `certifi` på macOS.
- Mellom Discogs-kall venter skriptet litt over ett sekund, så API-grensen ikke sprenges.
- Cache sjekkes på filsti, endringstid og filstørrelse. Endrer du bildet, skannes det på nytt.

Viktige innstillinger øverst i `cd_hylle_skanner.py`:

- `WISHLIST` – artister som fuzzy-matches
- `FRAGMENT_ARTIST_OVERRIDES` – f.eks. `horn` → `Melissa Horn`
- `GENERIC_WORDS` – ord som filtreres bort
- `FUZZY_THRESHOLD` – minste likhetsscore (standard 72)
- `MAX_DISCOGS_LOOKUPS` – maks antall Discogs-søk per bilde (standard 30)

## Kom i gang

Krever Python 3.10 eller nyere.

```bash
python3 -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt

cp .env.example .env
# Sett DISCOGS_TOKEN i .env (personlig token fra discogs.com/settings/developers)

mkdir -p bilder
# Legg ett eller flere bilder (.jpg, .png, …) i bilder/

python cd_hylle_skanner.py
```

Første kjøring laster ned EasyOCR-modeller og skanner bildet. Senere kjøringer leser `ocr_cache.json` og går rett til Discogs.

### Flagg

```bash
python cd_hylle_skanner.py                  # cache hvis den finnes, ellers OCR
python cd_hylle_skanner.py --force          # skann bildet på nytt
python cd_hylle_skanner.py bilde.jpg        # ett bestemt bilde
python cd_hylle_skanner.py --no-discogs     # bare OCR, ingen API-kall
python cd_hylle_skanner.py --gpu            # bruk GPU hvis tilgjengelig
```

Du kan også slette `ocr_cache.json` manuelt for å tvinge en ny skanning.

## Begrensninger

Dette er en prototype. Hele hyller i ett bilde gir mye OCR-støy, og Discogs-treffene kan være feil når teksten er kort eller feilstavet. Beskjærte enkelt-rygger gir bedre treff.
