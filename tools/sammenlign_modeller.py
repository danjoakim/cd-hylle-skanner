#!/usr/bin/env python3
"""
Sammenlign bildemodeller på de samme CD-bildene, med samme instruks som iPhone-appen.

Kjører Gemini og/eller Mistral på hvert bilde, og (hvis DISCOGS_TOKEN er satt)
sjekker hvor mange av lesningene som finnes på Discogs. Bekreftede funn er det
beste målet på hvor godt en modell leser ryggene.

Bruk:
    python3 tools/sammenlign_modeller.py bilde1.jpg [bilde2.jpg …]
    python3 tools/sammenlign_modeller.py --bare gemini bilde.jpg
    python3 tools/sammenlign_modeller.py --format lp kasse.jpg

Nøkler leses fra miljøvariabler eller fra .env i rotmappen:
    GEMINI_API_KEY, MISTRAL_API_KEY, DISCOGS_TOKEN
Valgfritt: GEMINI_MODEL, MISTRAL_MODEL

Bare standardbiblioteket trengs. Er Pillow installert, skaleres bildene ned
til 2560 px slik som i appen.
"""

from __future__ import annotations

import argparse
import base64
import json
import os
import re
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request
from datetime import datetime
from difflib import SequenceMatcher
from io import BytesIO
from pathlib import Path

ROT = Path(__file__).resolve().parent.parent
PROMPT_FIL = ROT / "ios" / "CDSkanner" / "skanneprompt.txt"
RESULTATMAPPE = ROT / "tools" / "resultater"

STANDARD_GEMINI = "gemini-3.8-flash"
STANDARD_MISTRAL = "mistral-medium-latest"
MAKS_SIDE = 2560

# Samme tillegg som Formatvalg.instrukstillegg i appen (Modeller.swift).
FORMATTILLEGG = {
    "alle": "Brukeren leter etter alle formater. Oppgi formatet for hver plate.",
    "cd": "Brukeren leter bare etter CD-er. Ta bare med CD-er.",
    "lp": "Brukeren leter bare etter LP-er og andre vinylplater. Ta bare med vinyl.",
    "kassett": "Brukeren leter bare etter kassetter. Ta bare med kassetter.",
}
DISCOGS_FORMAT = {"cd": "CD", "lp": "Vinyl", "vinyl": "Vinyl", "ep": "Vinyl", "singel": "Vinyl",
                  "single": "Vinyl", "kassett": "Cassette", "cassette": "Cassette", "mc": "Cassette"}


# ---------------------------------------------------------------- oppsett

def les_dotenv() -> None:
    fil = ROT / ".env"
    if not fil.is_file():
        return
    for linje in fil.read_text(encoding="utf-8").splitlines():
        linje = linje.strip()
        if not linje or linje.startswith("#") or "=" not in linje:
            continue
        nokkel, _, verdi = linje.partition("=")
        nokkel, verdi = nokkel.strip(), verdi.strip().strip("'\"")
        if nokkel and nokkel not in os.environ:
            os.environ[nokkel] = verdi


def ssl_kontekst():
    import ssl

    try:
        import certifi

        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


SSL = None


def http(url: str, *, data: dict | None = None, headere: dict | None = None, tidsavbrudd: int = 180) -> dict:
    global SSL
    if SSL is None:
        SSL = ssl_kontekst()
    kropp = json.dumps(data).encode("utf-8") if data is not None else None
    foresporsel = urllib.request.Request(url, data=kropp, headers=headere or {})
    if kropp is not None:
        foresporsel.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(foresporsel, timeout=tidsavbrudd, context=SSL) as svar:
            return json.loads(svar.read().decode("utf-8"))
    except urllib.error.HTTPError as feil:
        tekst = feil.read().decode("utf-8", errors="replace")
        raise RuntimeError(f"HTTP {feil.code}: {tekst[:400]}") from None


# ---------------------------------------------------------------- bilder

def forbered_bilde(sti: Path) -> bytes:
    try:
        from PIL import Image, ImageOps
    except ImportError:
        return sti.read_bytes()

    bilde = ImageOps.exif_transpose(Image.open(sti)).convert("RGB")
    bilde.thumbnail((MAKS_SIDE, MAKS_SIDE))
    ut = BytesIO()
    bilde.save(ut, format="JPEG", quality=80)
    return ut.getvalue()


def tolk_json(tekst: str) -> dict:
    start = min((i for i in (tekst.find("{"), tekst.find("[")) if i >= 0), default=-1)
    slutt = max(tekst.rfind("}"), tekst.rfind("]"))
    if start < 0 or slutt < start:
        raise ValueError(f"Fant ikke JSON i svaret: {tekst[:200]}")
    data = json.loads(tekst[start : slutt + 1])
    if isinstance(data, list):
        return {"rygger_sett": None, "uleselige": None, "plater": data}
    return data


# ---------------------------------------------------------------- modeller

def kjor_gemini(jpeg: bytes, prompt: str) -> dict:
    nokkel = os.environ["GEMINI_API_KEY"]
    modell = os.environ.get("GEMINI_MODEL", STANDARD_GEMINI)
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{modell}:generateContent"
    svar = http(
        url,
        headere={"x-goog-api-key": nokkel},
        data={
            "contents": [{
                "role": "user",
                "parts": [
                    {"text": prompt},
                    {"inlineData": {"mimeType": "image/jpeg", "data": base64.b64encode(jpeg).decode()}},
                ],
            }],
            "generationConfig": {"temperature": 0.1, "responseMimeType": "application/json"},
        },
    )
    deler = (svar.get("candidates") or [{}])[0].get("content", {}).get("parts", [])
    tekst = "".join(d.get("text", "") for d in deler if not d.get("thought"))
    return tolk_json(tekst)


def kjor_mistral(jpeg: bytes, prompt: str) -> dict:
    nokkel = os.environ["MISTRAL_API_KEY"]
    modell = os.environ.get("MISTRAL_MODEL", STANDARD_MISTRAL)
    svar = http(
        "https://api.mistral.ai/v1/chat/completions",
        headere={"Authorization": f"Bearer {nokkel}"},
        data={
            "model": modell,
            "temperature": 0.1,
            "response_format": {"type": "json_object"},
            "messages": [{
                "role": "user",
                "content": [
                    {"type": "text", "text": prompt},
                    {"type": "image_url", "image_url": "data:image/jpeg;base64," + base64.b64encode(jpeg).decode()},
                ],
            }],
        },
    )
    innhold = svar["choices"][0]["message"]["content"]
    if isinstance(innhold, list):
        innhold = "".join(b.get("text", "") for b in innhold if b.get("type") in (None, "text"))
    return tolk_json(innhold)


MODELLER = {
    "gemini": ("GEMINI_API_KEY", kjor_gemini, lambda: os.environ.get("GEMINI_MODEL", STANDARD_GEMINI)),
    "mistral": ("MISTRAL_API_KEY", kjor_mistral, lambda: os.environ.get("MISTRAL_MODEL", STANDARD_MISTRAL)),
}


# ---------------------------------------------------------------- Discogs

def normaliser(tekst: str) -> str:
    tekst = re.sub(r"\(\d+\)", " ", tekst).replace("&", " and ").replace("*", "")
    tekst = unicodedata.normalize("NFKD", tekst.casefold())
    tekst = "".join(t for t in tekst if not unicodedata.combining(t))
    ord_ = re.sub(r"[^\w]+", " ", tekst).split()
    if len(ord_) > 1 and ord_[0] == "the":
        ord_ = ord_[1:]
    return " ".join(ord_)


def likhet(a: str, b: str) -> float:
    x, y = normaliser(a), normaliser(b)
    if not x or not y:
        return 1.0 if x == y else 0.0
    if x == y:
        return 1.0
    kortest, lengst = sorted((x, y), key=len)
    if len(kortest) >= 4 and f" {kortest} " in f" {lengst} ":
        return 0.9
    return SequenceMatcher(None, x, y).ratio()


class Discogs:
    def __init__(self, token: str) -> None:
        self.token = token
        self.siste = 0.0
        self.buffer: dict[tuple[str, str], str | None] = {}

    def _sok(self, parametre: dict) -> list[dict]:
        vent = 1.1 - (time.monotonic() - self.siste)
        if vent > 0:
            time.sleep(vent)
        self.siste = time.monotonic()
        url = "https://api.discogs.com/database/search?" + urllib.parse.urlencode(parametre)
        svar = http(url, headere={
            "Authorization": f"Discogs token={self.token}",
            "User-Agent": "CDSkanner-sammenligning/1.0",
        }, tidsavbrudd=30)
        return svar.get("results", [])

    def bekreft(self, artist: str, album: str, format_: str | None = None, katalognummer: str = "") -> str | None:
        """Returnerer «Artist - Album» fra Discogs, eller None.

        Katalognummeret prøves først, fordi det skiller utgaver (som Thriller og Thriller 25).
        """
        nokkel = (normaliser(artist), normaliser(album), format_ or "", katalognummer)
        if nokkel in self.buffer:
            return self.buffer[nokkel]

        filter_ = {"format": format_} if format_ else {}
        forsok = []
        if katalognummer:
            forsok.append({"type": "release", "catno": katalognummer, "per_page": 10,
                           **({"artist": artist} if artist else {})})
        if artist and album:
            grunnlag = {"type": "release", "artist": artist, "release_title": album, "per_page": 10}
            if filter_:
                forsok.append({**grunnlag, **filter_})
            forsok.append(grunnlag)
        forsok.append({"type": "release", "q": f"{artist} {album}".strip(), "per_page": 10, **filter_})

        funnet = None
        for parametre in forsok:
            beste, beste_poeng = None, 0.0
            for r in self._sok(parametre):
                tittel = r.get("title", "")
                d_artist, _, d_album = tittel.partition(" - ")
                if not d_album:
                    d_artist, d_album = "", tittel
                if artist and album:
                    poeng = 0.5 * likhet(d_artist, artist) + 0.5 * likhet(d_album, album)
                else:
                    poeng = likhet(d_artist, artist) if artist else likhet(d_album, album)
                if poeng > beste_poeng:
                    beste, beste_poeng = tittel, poeng
            if beste and beste_poeng >= 0.6:
                funnet = beste
                break

        self.buffer[nokkel] = funnet
        return funnet


# ---------------------------------------------------------------- hovedløp

def main() -> int:
    les_dotenv()
    parser = argparse.ArgumentParser(description="Sammenlign bildemodeller på CD-bilder.")
    parser.add_argument("bilder", nargs="+", type=Path)
    parser.add_argument("--bare", choices=sorted(MODELLER), action="append",
                        help="Kjør bare denne modellen (kan gjentas)")
    parser.add_argument("--uten-discogs", action="store_true", help="Hopp over Discogs-sjekken")
    parser.add_argument("--format", choices=sorted(FORMATTILLEGG), default="alle",
                        help="Hva det letes etter, som formatvalget i appen (standard: alle)")
    args = parser.parse_args()

    prompt = PROMPT_FIL.read_text(encoding="utf-8") + "\n\n" + FORMATTILLEGG[args.format]
    valgte = args.bare or sorted(MODELLER)
    aktive = [navn for navn in valgte if os.environ.get(MODELLER[navn][0])]
    for navn in valgte:
        if navn not in aktive:
            print(f"Hopper over {navn}: {MODELLER[navn][0]} er ikke satt.", file=sys.stderr)
    if not aktive:
        print("Ingen API-nøkler funnet. Se docstringen øverst i filen.", file=sys.stderr)
        return 1

    discogs = None
    if not args.uten_discogs and os.environ.get("DISCOGS_TOKEN"):
        discogs = Discogs(os.environ["DISCOGS_TOKEN"])
    elif not args.uten_discogs:
        print("DISCOGS_TOKEN er ikke satt, så funnene blir ikke bekreftet.", file=sys.stderr)

    alle_resultater = []
    oppsummering: dict[str, dict[str, float]] = {n: {"lest": 0, "bekreftet": 0, "uleselige": 0, "sekunder": 0.0} for n in aktive}

    for sti in args.bilder:
        if not sti.is_file():
            print(f"Finner ikke {sti}", file=sys.stderr)
            continue
        jpeg = forbered_bilde(sti)
        print("\n" + "=" * 78)
        print(f"{sti.name}  ({len(jpeg) // 1024} kB sendt)")
        print("=" * 78)

        for navn in aktive:
            _, funksjon, modellnavn = MODELLER[navn]
            start = time.monotonic()
            try:
                svar = funksjon(jpeg, prompt)
            except Exception as feil:  # noqa: BLE001 – vis feilen og fortsett
                print(f"\n{navn} ({modellnavn()}): FEIL – {feil}")
                continue
            sekunder = time.monotonic() - start
            plater = [p for p in svar.get("plater", []) if isinstance(p, dict)]

            print(f"\n{navn} ({modellnavn()}) – {sekunder:.1f} s – "
                  f"{len(plater)} lest, {svar.get('uleselige', '?')} uleselige, "
                  f"{svar.get('rygger_sett', '?')} rygger sett")
            bekreftet = 0
            for p in plater:
                artist, album = str(p.get("artist", "")).strip(), str(p.get("album", "")).strip()
                lest_format = str(p.get("format", "")).strip()
                katalognummer = str(p.get("katalognummer", "")).strip()
                linje = (f"  {artist or '?'} – {album or '?'}  [{lest_format or '?'}, {p.get('sikkerhet', '')}"
                         + (f", {katalognummer}" if katalognummer else "") + "]")
                if discogs:
                    format_ = DISCOGS_FORMAT.get(lest_format.casefold()) or DISCOGS_FORMAT.get(args.format)
                    treff = discogs.bekreft(artist, album, format_, katalognummer)
                    p["discogs"] = treff
                    if treff:
                        bekreftet += 1
                        linje = "  ✓" + linje[1:] + (f"  → {treff}" if normaliser(treff) != normaliser(f"{artist} {album}") else "")
                    else:
                        linje = "  ✗" + linje[1:]
                print(linje)

            o = oppsummering[navn]
            o["lest"] += len(plater)
            o["bekreftet"] += bekreftet
            o["uleselige"] += int(svar.get("uleselige") or 0)
            o["sekunder"] += sekunder
            alle_resultater.append({"bilde": sti.name, "modell": navn, "modellnavn": modellnavn(),
                                    "sekunder": round(sekunder, 1), "svar": svar})

    print("\n" + "=" * 78)
    print("OPPSUMMERING")
    print("=" * 78)
    for navn, o in oppsummering.items():
        bekreftelse = f", {int(o['bekreftet'])} bekreftet på Discogs" if discogs else ""
        print(f"{navn:8} {int(o['lest'])} lest{bekreftelse}, {int(o['uleselige'])} uleselige, "
              f"{o['sekunder']:.0f} s totalt")

    if alle_resultater:
        RESULTATMAPPE.mkdir(parents=True, exist_ok=True)
        fil = RESULTATMAPPE / f"sammenligning_{datetime.now():%Y%m%d_%H%M%S}.json"
        fil.write_text(json.dumps(alle_resultater, ensure_ascii=False, indent=2), encoding="utf-8")
        print(f"\nRådata lagret i {fil}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
