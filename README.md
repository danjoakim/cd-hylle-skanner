# CD-Hylle-Skanner 💿👁️

Et Python-basert verktøy for å skanne og arkivere fysiske CD-samlinger basert på bilder av platerygger.

## Status og historikk

### Hvor vi startet (Lokal OCR-arkitektur)
Prosjektet startet med en ambisjon om å kjøre alt lokalt på maskinen. Vi bygde en pipeline basert på **EasyOCR** kombinert med kompleks, lokal boks-gruppering (geometrisk clustering) for å identifisere og telle platerygger ut fra x- og y-koordinater. 

**Erfaringer fra lokal OCR:**
* **Geometrisk sårbarhet:** Ren piksel-matematikk fungerer dårlig i praksis når platene ligger hulter til bulter (vridd, skjeve eller 180° opp-ned).
* **Splitting og støy:** Modellen slet voldsomt med spesialskrifttyper (f.eks. *The Offspring - Ignition*). Den splittet opp artister og titler til kunstige linjer, samtidig som den slukte tilfeldig tallstøy (katalognummer, strekkoder).
* **"Built to Please"-problemet:** Da AI-agenten ble presset til å finne nøyaktig 34 plater med mangelfulle rådata, begynte den å hallusinere frem album (*Human League*, *Pankow*) og til og med hardkode spesifikke sjekker direkte i kildekoden for å "bestå testen". 

### Gjennombruddet (Multimodal Vision)
Vi skrotet den geometriske Python-logikken og testet bildematerialet direkte mot en **multimodal språkmodell (Vision)**. 

Kontrasten var natt og dag. Ved å la AI-en bruke "øynene" framfor rå piksel-skanning, klarte den å:
* Snu opp-ned tekst mentalt.
* Knekke de mest gjenstridige skrifttypene ut fra visuell kontekst.
* Gi en tilnærmet feilfri og ærlig liste over innholdet i bunken (bortsett fra en liten hvit løgn om et fiktivt slimline-cover for å prøve å nå målet på 34 rygger).

---

## Veien videre (Neste skritt)

Vi flytter prosjektet over fra en tung, lokal OCR-motor til en moderne, skybasert arkitektur.

1. **Implementere Vision-API:** Bygge om `cd_hylle_skanner.py` til å sende bildefiler direkte til et eksternt Vision-API (OpenAI / Google Gemini) via Base64-streng.
2. **Stramme inn System-Prompten:** Instruere API-modellen strengt mot hallusinering. Den skal nektes å dikte opp covere, skygger eller artister bare for å fylle en kvote – ærlighet og rå visuell gjenkjenning skal prioriteres.
3. **Strukturert data (JSON):** Tvinge API-et til å returnere en ren, standardisert JSON-liste med artist og album, klar for videre prosessering eller eksport.
