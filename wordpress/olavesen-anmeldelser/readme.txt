=== Olavesen anmeldelser ===
Plateanmeldelser med terningkast for olavesen.eu, med utkast rett fra appen Skivejeger.

== Installering ==
1. Utvidelser → Legg til ny → Last opp utvidelse → velg olavesen-anmeldelser.zip → Aktiver.
2. Innstillinger → Permalenker → Lagre (gjør at /anmeldelser/ virker, gjøres også ved aktivering).
3. Profil → Applikasjonspassord → lag ett som heter «Skivejeger». Lim det inn i appen.

== Bruk ==
- Anmeldelser ligger under menyen «Anmeldelser», på /anmeldelser/navn-pa-plate/ og samlet på /anmeldelser/.
- Feltboksen «Plate og terningkast» i høyre kolonne har artist, album, år, format, plateselskap, terningkast og Discogs-lenke.
- Terning, platenavn og faktaboks legges automatisk rundt teksten.
- Egen Elementor-mal (Pro): bruk kortkodene [olavesen_platehode], [olavesen_terning storrelse="96"] og [olavesen_platefakta], og slå av den automatiske visningen med
  add_filter('olavesen_anm_auto_visning', '__return_false');
- Strukturerte data (Review av MusicAlbum med terningkast 1–6) legges inn i Yoast sin schema-graf.
