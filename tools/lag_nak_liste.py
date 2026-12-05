#!/usr/bin/env python3
"""Lager albumlisten «Norske albumklassikere» fra undersøkelsen (tools/ut/nak.json).

Serien er bare kilden til hvilke album som er viktige å ha. Listen kobles til albumet
(MusicBrainz-gruppen og Discogs-masteren), så original-LP, gammel CD og nyutgivelsen teller likt.
Samlealbum holdes utenfor: bare originalalbum og nyutgivelser av dem.

Bruk: python3 tools/lag_nak_liste.py [sti til nak.json]
"""
import json
import sys
import time
from pathlib import Path

ROT = Path(__file__).resolve().parent.parent
INN = Path(sys.argv[1]) if len(sys.argv) > 1 else ROT / "tools" / "ut" / "nak.json"
UT = ROT / "ios" / "CDSkanner" / "liste-norske-klassikere.json"


def main():
    utgivelser = json.loads(INN.read_text(encoding="utf-8"))["utgivelser"]
    album, sett = [], set()
    samlinger = uleselige = doble = 0
    for nr in sorted(utgivelser, key=int):
        u = utgivelser[nr]
        if "Compilation" in (u.get("type") or []):
            samlinger += 1
            continue
        artist = (u.get("mb_artist") or u.get("artist") or "").strip()
        tittel = (u.get("mb_album") or u.get("album") or "").strip()
        if not artist or not tittel:
            uleselige += 1
            continue
        nokkel = u.get("gruppe") or f"{artist.lower()}|{tittel.lower()}"
        if nokkel in sett:
            doble += 1  # samme album utgitt to ganger i serien (f.eks. CD og LP)
            continue
        sett.add(nokkel)
        oppforing = {"artist": artist, "album": tittel}
        aar = u.get("originalaar") or u.get("aar")
        if aar:
            oppforing["aar"] = str(aar)
        if u.get("master"):
            oppforing["master"] = u["master"]
        album.append(oppforing)

    album.sort(key=lambda a: (a["artist"].lower(), a.get("aar", ""), a["album"].lower()))
    UT.write_text(json.dumps({
        "hentet": time.strftime("%Y-%m-%d"),
        "lister": [{"id": "norske-klassikere", "navn": "Norske albumklassikere", "kort": "Norsk klassiker",
                    "kilde": "Serien Norske albumklassikere (nettbutikken og MusicBrainz)", "album": album}],
    }, ensure_ascii=False, separators=(",", ":")) + "\n", encoding="utf-8")
    print(f"{len(album)} album. Utelatt: {samlinger} samlealbum, {uleselige} uleselige, {doble} doble.")
    print(f"Med Discogs-master: {sum(1 for a in album if 'master' in a)}")


if __name__ == "__main__":
    main()
