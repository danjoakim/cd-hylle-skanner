#!/usr/bin/env python3
"""Undersøker serien «Norske albumklassikere» (NACD001 …) før den eventuelt blir en albumliste.

Henter alle utgivelser fra nettbutikken (Shopify), finner albumet (release group) på
MusicBrainz – først via plateselskapet, ellers ved søk på artist og tittel – og slår opp
Discogs-master derfra, slik `hent_lister.py` gjør. Skriver en rapport og tools/ut/nak.json.
Kjøres av workflowen «nak» (GitHub Actions). Bare standardbiblioteket brukes.
"""
import json
import os
import re
import sys
import urllib.parse
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from hent_lister import AGENT, artistnavn, hent, master_id  # noqa: E402

UT = Path(__file__).resolve().parent / "ut"
SJANGRE = {"60-tallet", "70-tallet", "80-tallet", "90-tallet", "prog", "punk/new wave", "jazz",
           "folk/viser", "filmmusikk", "60s", "70s", "80s", "90s", "folk", "viser", "blues", "rock"}


def log(*a):
    print(*a, file=sys.stderr, flush=True)


def nacd(tekst):
    m = re.search(r"NACD\s*-?\s*(\d{3,4})", tekst or "", re.I)
    return int(m.group(1)) if m else None


def tolk_tittel(tittel):
    """«Artist - Album - 1981 - Prog - NACD292» → artist, album, år."""
    deler = [d.strip() for d in re.split(r"\s+[-–—]\s+", tittel or "") if d.strip()]
    deler = [d for d in deler if not re.fullmatch(r"NACD\s*\d+.*", d, re.I)]
    aar = None
    for i, d in enumerate(deler):
        if re.fullmatch(r"(19|20)\d\d", d):
            aar, deler = d, deler[:i]
            break
    deler = [d for d in deler if d.lower() not in SJANGRE]
    if len(deler) < 2:
        return (deler[0] if deler else ""), "", aar
    return deler[0], " - ".join(deler[1:]), aar


def fra_butikken():
    produkter, side = [], 1
    while True:
        url = f"https://norskealbumklassikere.no/products.json?limit=250&page={side}"
        req = urllib.request.Request(url, headers={"User-Agent": AGENT})
        with urllib.request.urlopen(req, timeout=30) as svar:
            bolk = json.load(svar).get("products", [])
        if not bolk:
            break
        produkter += bolk
        side += 1
    ut = {}
    for p in produkter:
        skuer = " ".join(v.get("sku") or "" for v in p.get("variants", []))
        nr = nacd(p.get("title")) or nacd(p.get("handle", "").replace("-", " ")) or nacd(skuer)
        if nr is None or nr in ut:
            continue
        artist, album, aar = tolk_tittel(p.get("title"))
        ut[nr] = {"tittel": p.get("title"), "artist": artist, "album": album, "aar": aar}
    log(f"Butikken: {len(produkter)} produkter, {len(ut)} med NACD-nummer")
    return ut


def fra_mb_label():
    """NACD-nummer → release group, for utgivelsene MusicBrainz har på plateselskapet."""
    q = urllib.parse.quote('label:"Norske Albumklassikere"')
    treff = hent(f"label?query={q}&limit=5&fmt=json").get("labels", [])
    labels = [l for l in treff if "albumklassikere" in l.get("name", "").lower()]
    if not labels:
        log("Fant ikke plateselskapet på MusicBrainz")
        return {}
    ut = {}
    for label in labels:
        log(f"MusicBrainz-label: {label['name']} ({label['id']})")
        offset = 0
        while True:
            data = hent(f"release?label={label['id']}&inc=release-groups+labels&limit=100&offset={offset}&fmt=json")
            for r in data.get("releases", []):
                for li in r.get("label-info", []):
                    nr = nacd(li.get("catalog-number"))
                    if nr and r.get("release-group"):
                        ut.setdefault(nr, r["release-group"]["id"])
            offset += 100
            if offset >= data.get("release-count", 0):
                break
    log(f"  {len(ut)} NACD-numre på labelen")
    return ut


def sok_gruppe(artist, album):
    if not artist or not album:
        return None
    rens = lambda s: re.sub(r'[\\"]', " ", s)
    q = urllib.parse.quote(f'artist:"{rens(artist)}" AND releasegroup:"{rens(album)}"')
    for g in hent(f"release-group?query={q}&limit=3&fmt=json").get("release-groups", []):
        if int(g.get("score", 0)) >= 90:
            return g["id"]
    return None


def main():
    UT.mkdir(exist_ok=True)
    butikk = fra_butikken()
    label = fra_mb_label()
    resultat = {}
    for i, nr in enumerate(sorted(butikk), 1):
        b = butikk[nr]
        gruppe, kilde = label.get(nr), "label"
        if not gruppe:
            gruppe, kilde = sok_gruppe(b["artist"], b["album"]), "søk"
        oppf = {**b, "kilde": kilde if gruppe else None}
        if gruppe:
            d = hent(f"release-group/{gruppe}?inc=url-rels+artist-credits&fmt=json")
            oppf.update({"gruppe": gruppe, "mb_artist": artistnavn(d.get("artist-credit")),
                         "mb_album": d.get("title"), "originalaar": (d.get("first-release-date") or "")[:4],
                         "type": [d.get("primary-type")] + (d.get("secondary-types") or []),
                         "master": master_id(d.get("relations"))})
        resultat[nr] = oppf
        if i % 50 == 0:
            log(f"  {i}/{len(butikk)}")

    hoyest = max(butikk) if butikk else 0
    funnet = [o for o in resultat.values() if o.get("gruppe")]
    med_master = [o for o in funnet if o.get("master")]
    samlinger = [o for o in funnet if "Compilation" in (o.get("type") or [])]
    rapport = [
        "# Norske albumklassikere – undersøkelse",
        f"- NACD-numre i butikken: {len(butikk)} (høyeste {hoyest}, mangler {hoyest - len(butikk)})",
        f"- Funnet på MusicBrainz: {len(funnet)} (via label {sum(o['kilde'] == 'label' for o in funnet)}, "
        f"via søk {sum(o['kilde'] == 'søk' for o in funnet)})",
        f"- Med Discogs-master: {len(med_master)}",
        f"- Bare artist og tittel å matche på: {len(butikk) - len(med_master)}",
        f"- Samlealbum: {len(samlinger)}",
        f"- Uleselige butikktitler: {sum(1 for b in butikk.values() if not b['album'])}",
    ]
    tekst = "\n".join(rapport)
    print(tekst)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(tekst + "\n")
    (UT / "nak.json").write_text(json.dumps({"rapport": rapport, "utgivelser": resultat},
                                            ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
