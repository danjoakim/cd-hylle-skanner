#!/usr/bin/env python3
"""Henter albumlister (Rolling Stone 500, 1001 album …) fra MusicBrainz til appen.

MusicBrainz har listene som «serier» av release groups, og release groups lenker til
Discogs-masteren. Resultatet lagres i ios/CDSkanner/lister.json og følger med appen,
så den virker uten nett og uten å spørre MusicBrainz.

Kjøres av GitHub Actions (workflowen «lister»), fordi det tar ca. 30 minutter med
MusicBrainz sin grense på ett kall i sekundet. Bare standardbiblioteket brukes.
"""
import json
import re
import sys
import time
import urllib.request
from pathlib import Path

LISTER = [
    {"id": "rs500", "navn": "Rolling Stone 500", "kort": "RS 500",
     "serie": "bb3d9d84-75b8-4e67-8ad7-dcc38f764bf3", "rangert": True},
    {"id": "1001", "navn": "1001 album du må høre før du dør", "kort": "1001",
     "serie": "4bc2a338-e1d8-4546-8a61-640da8aaf888", "rangert": False},
]

AGENT = "Skivejeger/1.0 ( https://github.com/danjoakim/cd-hylle-skanner )"
UT = Path(__file__).resolve().parent.parent / "ios" / "CDSkanner" / "lister.json"
_sist = 0.0


def hent(sti):
    global _sist
    vent = 1.1 - (time.time() - _sist)
    if vent > 0:
        time.sleep(vent)
    url = f"https://musicbrainz.org/ws/2/{sti}"
    for forsok in range(5):
        _sist = time.time()
        try:
            req = urllib.request.Request(url, headers={"User-Agent": AGENT, "Accept": "application/json"})
            with urllib.request.urlopen(req, timeout=30) as svar:
                return json.load(svar)
        except Exception as feil:  # 503 ved for mange kall, eller nettfeil
            print(f"  feil ({feil}), prøver igjen", file=sys.stderr)
            time.sleep(3 * (forsok + 1))
    raise RuntimeError(f"Ga opp: {url}")


def master_id(relasjoner):
    for rel in relasjoner or []:
        m = re.search(r"discogs\.com/master/(\d+)", (rel.get("url") or {}).get("resource", ""))
        if m:
            return int(m.group(1))
    return None


def artistnavn(kreditt):
    return "".join(k.get("name", "") + k.get("joinphrase", "") for k in kreditt or []).strip()


def hent_liste(liste):
    serie = hent(f"series/{liste['serie']}?inc=release-group-rels&fmt=json")
    print(f"{liste['id']}: «{serie.get('name')}»", file=sys.stderr)
    album = []
    rels = [r for r in serie.get("relations", []) if r.get("release_group")]
    for i, rel in enumerate(rels, 1):
        gruppe = rel["release_group"]
        nr = (rel.get("attribute-values") or {}).get("number") or rel.get("ordering-key")
        detaljer = hent(f"release-group/{gruppe['id']}?inc=url-rels+artist-credits&fmt=json")
        aar = (detaljer.get("first-release-date") or "")[:4]
        oppforing = {
            "artist": artistnavn(detaljer.get("artist-credit")),
            "album": detaljer.get("title") or gruppe.get("title", ""),
        }
        if liste["rangert"] and nr is not None:
            try:
                oppforing["nr"] = int(str(nr).split(".")[0])
            except ValueError:
                pass
        if aar:
            oppforing["aar"] = aar
        master = master_id(detaljer.get("relations"))
        if master:
            oppforing["master"] = master
        album.append(oppforing)
        if i % 50 == 0:
            print(f"  {i}/{len(rels)}", file=sys.stderr)
    album.sort(key=lambda a: (a.get("nr", 10**6), a.get("aar", ""), a["artist"]))
    medMaster = sum(1 for a in album if "master" in a)
    print(f"  {len(album)} album, {medMaster} med Discogs-master", file=sys.stderr)
    return {"id": liste["id"], "navn": liste["navn"], "kort": liste["kort"],
            "kilde": serie.get("name", ""), "album": album}


def main():
    resultat = {"hentet": time.strftime("%Y-%m-%d"), "lister": [hent_liste(l) for l in LISTER]}
    UT.write_text(json.dumps(resultat, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"Skrev {UT}", file=sys.stderr)


if __name__ == "__main__":
    main()
