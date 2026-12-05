#!/usr/bin/env python3
"""Undersøker serien «Norske albumklassikere» (NACD001 …) før den eventuelt blir en albumliste.

Henter alle utgivelser fra nettbutikken (Shopify) og fra plateselskapet på Discogs, slår opp
master for hver Discogs-utgivelse og skriver en rapport over hvor mange som kan matches.
Kjøres av workflowen «nak» (GitHub Actions). Bare standardbiblioteket brukes.
DISCOGS_TOKEN er valgfri: med token 60 kall/min, uten 25 kall/min.
"""
import json
import os
import re
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path

AGENT = "Skivejeger/1.0 ( https://github.com/danjoakim/cd-hylle-skanner )"
TOKEN = os.environ.get("DISCOGS_TOKEN", "").strip()
PAUSE = 1.1 if TOKEN else 2.5
KJENT_UTGIVELSE = 24280229  # Pelle Parafins Bøljeband, NACD297 – gir oss label-id
UT = Path(__file__).resolve().parent / "ut"
_sist = 0.0


def hent_json(url, discogs=False):
    global _sist, TOKEN, PAUSE
    hoder = {"User-Agent": AGENT, "Accept": "application/json"}
    if discogs:
        vent = PAUSE - (time.time() - _sist)
        if vent > 0:
            time.sleep(vent)
        if TOKEN:
            hoder["Authorization"] = f"Discogs token={TOKEN}"
    for forsok in range(5):
        _sist = time.time()
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=hoder), timeout=30) as svar:
                return json.load(svar)
        except urllib.error.HTTPError as feil:
            if feil.code == 401 and "Authorization" in hoder:
                print("  token avvist, fortsetter uten (25 kall/min)", file=sys.stderr)
                TOKEN, PAUSE = "", 2.5
                del hoder["Authorization"]
                continue
            print(f"  feil ({feil}) for {url}, prøver igjen", file=sys.stderr)
            time.sleep(5 * (forsok + 1))
        except Exception as feil:
            print(f"  feil ({feil}) for {url}, prøver igjen", file=sys.stderr)
            time.sleep(5 * (forsok + 1))
    raise RuntimeError(f"Ga opp: {url}")


def nacd(tekst):
    m = re.search(r"NACD\s*-?\s*(\d{3,4})", tekst or "", re.I)
    return int(m.group(1)) if m else None


def fra_butikken():
    produkter, side = [], 1
    while True:
        data = hent_json(f"https://norskealbumklassikere.no/products.json?limit=250&page={side}")
        bolk = data.get("products", [])
        if not bolk:
            break
        produkter += bolk
        side += 1
    ut = {}
    for p in produkter:
        skuer = " ".join(v.get("sku") or "" for v in p.get("variants", []))
        nr = nacd(p.get("title")) or nacd(p.get("handle", "").replace("-", " ")) or nacd(skuer)
        if nr is None:
            continue
        ut.setdefault(nr, {"tittel": p.get("title"), "typer": p.get("product_type"),
                           "tagger": p.get("tags"), "handle": p.get("handle")})
    return len(produkter), ut


def fra_discogs():
    utg = hent_json(f"https://api.discogs.com/releases/{KJENT_UTGIVELSE}", discogs=True)
    label = next(l for l in utg["labels"] if "albumklassikere" in l["name"].lower())
    print(f"Discogs-label: {label['name']} (id {label['id']})")
    utgivelser, side = [], 1
    while True:
        data = hent_json(f"https://api.discogs.com/labels/{label['id']}/releases?per_page=100&page={side}",
                         discogs=True)
        utgivelser += data.get("releases", [])
        if side >= data.get("pagination", {}).get("pages", 1):
            break
        side += 1
    ut = {}
    for r in utgivelser:
        nr = nacd(r.get("catno"))
        if nr is None or nr in ut:
            continue
        ut[nr] = {"release": r["id"], "artist": r.get("artist"), "album": r.get("title"),
                  "format": r.get("format"), "aar": r.get("year")}
    print(f"{len(utgivelser)} utgivelser på labelen, {len(ut)} ulike NACD-numre. Slår opp master …")
    for i, (nr, u) in enumerate(sorted(ut.items())):
        d = hent_json(f"https://api.discogs.com/releases/{u['release']}", discogs=True)
        u["master"] = d.get("master_id")
        beskr = [x for f in d.get("formats", []) for x in f.get("descriptions", [])]
        u["samling"] = "Compilation" in beskr or (d.get("artists_sort") or "").startswith("Various")
        if u["master"]:
            m = hent_json(f"https://api.discogs.com/masters/{u['master']}", discogs=True)
            u["originalaar"] = m.get("year")
        if i % 50 == 0:
            print(f"  {i}/{len(ut)}")
    return label, ut


def main():
    UT.mkdir(exist_ok=True)
    antall_produkter, butikk = fra_butikken()
    print(f"Butikken: {antall_produkter} produkter, {len(butikk)} med NACD-nummer")
    label, discogs = fra_discogs()

    alle = sorted(set(butikk) | set(discogs))
    hoyest = max(alle) if alle else 0
    hull = [n for n in range(1, hoyest + 1) if n not in butikk and n not in discogs]
    bare_butikk = sorted(set(butikk) - set(discogs))
    med_master = [n for n, u in discogs.items() if u.get("master")]
    samlinger = [n for n, u in discogs.items() if u.get("samling")]

    rapport = [
        "# Norske albumklassikere – undersøkelse",
        f"- Høyeste NACD-nummer: {hoyest}",
        f"- I nettbutikken: {len(butikk)} ({antall_produkter} produkter totalt)",
        f"- På Discogs (label {label['id']}): {len(discogs)}",
        f"- Med master på Discogs: {len(med_master)}",
        f"- Uten master (må matches på artist og tittel): {len(discogs) - len(med_master)}",
        f"- Merket som samling/Various: {len(samlinger)}",
        f"- Bare i butikken, ikke på Discogs: {len(bare_butikk)}",
        f"- Numre som ikke finnes noe sted: {len(hull)} {hull[:40]}",
    ]
    tekst = "\n".join(rapport)
    print(tekst)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a") as f:
            f.write(tekst + "\n")
    (UT / "nak.json").write_text(json.dumps(
        {"label": label["id"], "butikk": butikk, "discogs": discogs, "rapport": rapport},
        ensure_ascii=False, indent=1))


if __name__ == "__main__":
    main()
