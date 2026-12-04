#!/usr/bin/env python3
"""
CD-hylle-skanner: forbehandler bilder av CD-rygger, kjører EasyOCR,
søker Discogs, og eksporterer samling til CSV.
"""

from __future__ import annotations

import argparse
import csv
import json
import re
import ssl
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from datetime import date, datetime, timezone
from functools import lru_cache
from pathlib import Path

import cv2
import easyocr
import numpy as np
from rapidfuzz import fuzz, process

# Ønskeliste (artister)
WISHLIST = ["Vamp", "Sissel", "16 Horsepower"]

FUZZY_THRESHOLD = 72
WISHLIST_DIRECT_THRESHOLD = 88
MIN_FRAGMENT_LEN = 4
MIN_OCR_CONFIDENCE = 0.25
MAX_DISCOGS_LOOKUPS = 30
DISCOGS_MATCH_THRESHOLD = 45
DISCOGS_SEARCH_PER_PAGE = 5

# OCR-fragment (normalisert) → fast Discogs-artist (f.eks. etternavn alene på rygg)
FRAGMENT_ARTIST_OVERRIDES: dict[str, str] = {
    "horn": "Melissa Horn",
}

# Eneords-fragmenter som ofte gir falske Discogs-treff (ignoreres med mindre ønskeliste/override)
GENERIC_WORDS = frozenset(
    {
        "success",
        "land",
        "good",
        "music",
        "musk",
        "finn",
        "jones",
        "wain",
        "sate",
        "colt",
        "maxel",
        "domj",
        "bodre",
        "enxo",
        "adagk",
        "adcadl",
        "fiano",
        "nusic",
        "absdlu",
        "absolure",
        "burx",
        "shania",
        "bryan",
        "mlcd",
        "mlpcd",
        "sacd",
        "tdk",
        "atnts",
        "kid",
        "loba",
        "sonne",
        "skjeb",
    }
)

DEFAULT_LANGS = ["en", "no"]
MODEL_DIR = Path(__file__).parent / ".easyocr_models"
ENV_FILE = Path(__file__).parent / ".env"
OCR_CACHE_FILE = Path(__file__).parent / "ocr_cache.json"
CSV_EXPORT_FILE = Path(__file__).parent / "cd_samling_eksport.csv"
CACHE_VERSION = 1

DISCOGS_API = "https://api.discogs.com"
USER_AGENT = "CDHylleSkanner/1.0"

CSV_COLUMNS = [
    "Artist",
    "Albumtittel",
    "Utgivelsesår",
    "Markedsverdi (EUR)",
    "Release-ID",
    "Dato skannet",
]


@dataclass
class OcrResult:
    fragments: list[tuple[str, float]]
    raw_by_rotation: list[tuple[int, str]]


@dataclass
class DiscogsMatch:
    fragment: str
    release_id: int
    artist: str
    album: str
    year: str | None
    market_value: float | None
    currency: str | None
    value_source: str
    search_method: str


def load_dotenv(path: Path = ENV_FILE) -> None:
    if not path.is_file():
        return
    for line in path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, _, value = line.partition("=")
        key, value = key.strip(), value.strip().strip("'\"")
        if key and key not in __import__("os").environ:
            __import__("os").environ[key] = value


def _ssl_context() -> ssl.SSLContext:
    try:
        import certifi

        return ssl.create_default_context(cafile=certifi.where())
    except ImportError:
        return ssl.create_default_context()


def normalize_fragment_key(fragment: str) -> str:
    return re.sub(r"\s+", " ", fragment.strip()).casefold()


def fragment_artist_override(fragment: str) -> str | None:
    return FRAGMENT_ARTIST_OVERRIDES.get(normalize_fragment_key(fragment))


def split_discogs_title(title: str) -> tuple[str, str]:
    if " - " in title:
        artist, album = title.split(" - ", 1)
        return artist.strip(), album.strip()
    return "", title.strip()


def matches_wishlist_artist(fragment: str) -> bool:
    match = process.extractOne(fragment, WISHLIST, scorer=fuzz.ratio)
    if match is None:
        return False
    _artist, score, _ = match
    return score >= WISHLIST_DIRECT_THRESHOLD


def is_noise_fragment(fragment: str) -> bool:
    cleaned = re.sub(r"\s+", " ", fragment.strip())
    if len(cleaned) < MIN_FRAGMENT_LEN:
        return True
    if fragment_artist_override(cleaned):
        return False
    if matches_wishlist_artist(cleaned):
        return False
    if cleaned.casefold() in GENERIC_WORDS:
        return True
    return False


def rank_fragments(fragments: list[tuple[str, float]]) -> list[tuple[str, float]]:
    """Prioriter flerords-fragmenter og høy konfidens før oppslag."""

    def sort_key(item: tuple[str, float]) -> tuple[int, int, int, float]:
        text, confidence = item
        word_count = len(text.split())
        return (-word_count, -len(text), -confidence, text.casefold())

    return sorted(fragments, key=sort_key)


def enrich_fragments_from_raw(ocr_result: OcrResult) -> list[tuple[str, float]]:
    """Kombiner detekterte bokser med enkeltlinjer fra rå OCR-tekst."""
    best: dict[str, tuple[str, float]] = {}
    for text, confidence in ocr_result.fragments:
        key = re.sub(r"\s+", " ", text).casefold()
        best[key] = (text, confidence)

    for _angle, raw in ocr_result.raw_by_rotation:
        for line in raw.splitlines():
            cleaned = line.strip()
            if not is_useful_fragment(cleaned):
                continue
            key = re.sub(r"\s+", " ", cleaned).casefold()
            if key not in best:
                best[key] = (cleaned, 0.5)

    return list(best.values())


def filter_fragments_for_discogs(
    fragments: list[tuple[str, float]],
) -> tuple[list[tuple[str, float]], list[str]]:
    kept: list[tuple[str, float]] = []
    skipped: list[str] = []
    for text, confidence in fragments:
        if is_noise_fragment(text):
            skipped.append(text)
            continue
        kept.append((text, confidence))
    return rank_fragments(kept)[:MAX_DISCOGS_LOOKUPS], skipped


class DiscogsClient:
    def __init__(self, token: str, currency: str = "EUR") -> None:
        self.token = token
        self.currency = currency
        self._ssl = _ssl_context()
        self._last_request_at = 0.0
        self._min_interval = 1.05

    def _throttle(self) -> None:
        elapsed = time.monotonic() - self._last_request_at
        if elapsed < self._min_interval:
            time.sleep(self._min_interval - elapsed)
        self._last_request_at = time.monotonic()

    def _get(self, path: str, params: dict | None = None) -> dict | list | None:
        self._throttle()
        query = f"?{urllib.parse.urlencode(params)}" if params else ""
        url = f"{DISCOGS_API}{path}{query}"
        request = urllib.request.Request(
            url,
            headers={
                "Authorization": f"Discogs token={self.token}",
                "User-Agent": USER_AGENT,
                "Accept": "application/json",
            },
        )
        try:
            with urllib.request.urlopen(request, timeout=20, context=self._ssl) as response:
                return json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            if exc.code == 404:
                return None
            body = exc.read().decode("utf-8", errors="replace")
            print(f"  Discogs HTTP {exc.code}: {body[:200]}", file=sys.stderr)
            return None
        except urllib.error.URLError as exc:
            print(f"  Discogs nettverksfeil: {exc.reason}", file=sys.stderr)
            return None

    def search_database(
        self,
        query: str,
        search_type: str,
        *,
        per_page: int = DISCOGS_SEARCH_PER_PAGE,
        artist: str | None = None,
    ) -> list[dict]:
        params: dict[str, str | int] = {
            "type": search_type,
            "per_page": per_page,
            "page": 1,
        }
        if query.strip():
            params["q"] = query.strip()
        if artist:
            params["artist"] = artist

        data = self._get("/database/search", params)
        if not isinstance(data, dict):
            return []
        results = data.get("results") or []
        return [r for r in results if isinstance(r, dict)]

    def marketplace_stats(self, release_id: int) -> dict | None:
        data = self._get(
            f"/marketplace/stats/{release_id}",
            {"curr_abbr": self.currency},
        )
        return data if isinstance(data, dict) else None

    def price_suggestions(self, release_id: int) -> dict | None:
        data = self._get(f"/marketplace/price_suggestions/{release_id}")
        return data if isinstance(data, dict) else None

    def market_value(self, release_id: int) -> tuple[float | None, str | None, str]:
        suggestions = self.price_suggestions(release_id)
        if suggestions:
            values: list[float] = []
            currency: str | None = None
            for entry in suggestions.values():
                if isinstance(entry, dict) and entry.get("value") is not None:
                    values.append(float(entry["value"]))
                    currency = currency or entry.get("currency")
            if values:
                return sum(values) / len(values), currency, "snitt prisforslag (alle tilstander)"

        stats = self.marketplace_stats(release_id)
        if stats:
            lowest = stats.get("lowest_price")
            if isinstance(lowest, dict) and lowest.get("value") is not None:
                return (
                    float(lowest["value"]),
                    lowest.get("currency"),
                    "laveste listepris (ingen prisforslag)",
                )

        return None, None, "ingen prisdata"

    @staticmethod
    def pick_best_result(fragment: str, results: list[dict], label_field: str = "title") -> dict | None:
        if not results:
            return None

        labels = [str(r.get(label_field, "")) for r in results]
        match = process.extractOne(fragment, labels, scorer=fuzz.token_set_ratio)
        if match and match[1] >= DISCOGS_MATCH_THRESHOLD:
            return results[labels.index(match[0])]
        return results[0]

    def search_by_artist_name(
        self, artist_name: str, fragment: str
    ) -> tuple[dict | None, str]:
        """Hent utgivelser for en kjent artist (brukes ved fragment-overrides)."""
        artist_results = self.search_database(artist_name, "artist")
        if artist_results:
            exact = [
                r
                for r in artist_results
                if str(r.get("title", "")).casefold() == artist_name.casefold()
            ]
            if not exact:
                exact = [
                    r
                    for r in artist_results
                    if artist_name.casefold() in str(r.get("title", "")).casefold()
                ]
            if exact:
                artist_results = exact + [
                    r for r in artist_results if r not in exact
                ]

        by_artist = self.search_database("", "release", artist=artist_name)
        if by_artist:
            picked = self.pick_best_result(fragment or artist_name, by_artist)
            if picked:
                return picked, f"artist-override ({artist_name})"

        if artist_results:
            artist_hit = artist_results[0]
            artist_id = artist_hit.get("id")
            if artist_id is not None:
                releases = self.search_database(
                    f"{artist_name}",
                    "release",
                    per_page=DISCOGS_SEARCH_PER_PAGE,
                )
                melissa_releases = [
                    r
                    for r in releases
                    if artist_name.casefold()
                    in str(r.get("title", "")).casefold()
                ]
                if melissa_releases:
                    picked = self.pick_best_result(fragment or artist_name, melissa_releases)
                    if picked:
                        return picked, f"artist-override ({artist_name})"

        return None, f"artist-override ({artist_name}, ingen treff)"

    def search_smart(self, fragment: str) -> tuple[dict | None, str]:
        """Discogs-søk: release → artist → release, med fuzzy valg av beste treff."""
        artist_override = fragment_artist_override(fragment)
        if artist_override:
            return self.search_by_artist_name(artist_override, fragment)

        release_results = self.search_database(fragment, "release")
        if release_results:
            picked = self.pick_best_result(fragment, release_results)
            if picked:
                return picked, "release"

        artist_results = self.search_database(fragment, "artist")
        if artist_results:
            artist_hit = self.pick_best_result(fragment, artist_results)
            if artist_hit:
                artist_name = str(artist_hit.get("title", ""))
                by_artist = self.search_database(
                    fragment,
                    "release",
                    artist=artist_name,
                )
                if by_artist:
                    picked = self.pick_best_result(fragment, by_artist)
                    if picked:
                        return picked, f"artist→release ({artist_name})"

                by_artist_name_only = self.search_database(
                    "",
                    "release",
                    artist=artist_name,
                )
                if by_artist_name_only:
                    picked = self.pick_best_result(fragment, by_artist_name_only)
                    if picked:
                        return picked, f"artist→release ({artist_name})"

        words = fragment.split()
        if len(words) > 2:
            shorter = " ".join(words[:3])
            shorter_results = self.search_database(shorter, "release")
            if shorter_results:
                picked = self.pick_best_result(fragment, shorter_results)
                if picked:
                    return picked, f"release (forkortet: {shorter})"

        # OCR med skrivefeil i etternavn: prøv første ord som artist-søk
        if len(words) >= 2 and len(words[0]) >= 4:
            first_word = words[0]
            artist_results = self.search_database(first_word, "artist")
            if artist_results:
                artist_hit = self.pick_best_result(fragment, artist_results)
                if artist_hit:
                    artist_name = str(artist_hit.get("title", ""))
                    by_artist = self.search_database(
                        "",
                        "release",
                        artist=artist_name,
                    )
                    if by_artist:
                        picked = self.pick_best_result(fragment, by_artist)
                        if picked:
                            return picked, f"første ord→artist ({first_word}→{artist_name})"

        return None, "ingen treff"


def preprocess_for_ocr(image_bgr: np.ndarray) -> np.ndarray:
    gray = cv2.cvtColor(image_bgr, cv2.COLOR_BGR2GRAY)
    denoised = cv2.bilateralFilter(gray, d=9, sigmaColor=75, sigmaSpace=75)
    clahe = cv2.createCLAHE(clipLimit=2.5, tileGridSize=(8, 8))
    contrast = clahe.apply(denoised)
    binary = cv2.adaptiveThreshold(
        contrast,
        255,
        cv2.ADAPTIVE_THRESH_GAUSSIAN_C,
        cv2.THRESH_BINARY,
        31,
        8,
    )
    return cv2.cvtColor(binary, cv2.COLOR_GRAY2BGR)


def rotate_image(image: np.ndarray, angle: int) -> np.ndarray:
    if angle == 0:
        return image
    if angle == 90:
        return cv2.rotate(image, cv2.ROTATE_90_CLOCKWISE)
    if angle == 180:
        return cv2.rotate(image, cv2.ROTATE_180)
    if angle == 270:
        return cv2.rotate(image, cv2.ROTATE_90_COUNTERCLOCKWISE)
    raise ValueError(f"Ugyldig vinkel: {angle}")


@lru_cache(maxsize=1)
def get_reader(langs_key: tuple[str, ...], gpu: bool) -> easyocr.Reader:
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    return easyocr.Reader(
        list(langs_key),
        gpu=gpu,
        verbose=False,
        model_storage_directory=str(MODEL_DIR),
    )


def is_useful_fragment(text: str) -> bool:
    if len(text) < MIN_FRAGMENT_LEN:
        return False
    alnum = sum(ch.isalnum() for ch in text)
    if alnum < 3:
        return False
    if re.fullmatch(r"[\d\W]+", text):
        return False
    return True


def extract_fragments(reader: easyocr.Reader, image_bgr: np.ndarray) -> list[tuple[str, float]]:
    detections = reader.readtext(image_bgr, detail=1, paragraph=False)
    out: list[tuple[str, float]] = []
    for _bbox, text, confidence in detections:
        cleaned = text.strip()
        if confidence >= MIN_OCR_CONFIDENCE and is_useful_fragment(cleaned):
            out.append((cleaned, float(confidence)))
    return out


def collect_unique_fragments(
    image_bgr: np.ndarray, reader: easyocr.Reader
) -> list[tuple[str, float]]:
    processed = preprocess_for_ocr(image_bgr)
    best: dict[str, tuple[str, float]] = {}

    for angle in (0, 90, 180, 270):
        rotated = rotate_image(processed, angle)
        for text, confidence in extract_fragments(reader, rotated):
            key = re.sub(r"\s+", " ", text).casefold()
            if key not in best or confidence > best[key][1]:
                best[key] = (text, confidence)

    ranked = sorted(best.values(), key=lambda item: item[1], reverse=True)
    return ranked


def image_fingerprint(path: Path) -> dict[str, int | str]:
    stat = path.resolve().stat()
    return {
        "mtime": int(stat.st_mtime),
        "size": int(stat.st_size),
    }


def load_ocr_cache() -> dict:
    if not OCR_CACHE_FILE.is_file():
        return {"version": CACHE_VERSION, "images": {}}
    try:
        data = json.loads(OCR_CACHE_FILE.read_text(encoding="utf-8"))
    except (json.JSONDecodeError, OSError) as exc:
        print(f"Kunne ikke lese {OCR_CACHE_FILE.name}: {exc}", file=sys.stderr)
        return {"version": CACHE_VERSION, "images": {}}
    if data.get("version") != CACHE_VERSION:
        return {"version": CACHE_VERSION, "images": {}}
    data.setdefault("images", {})
    return data


def save_ocr_cache(cache: dict) -> None:
    cache["version"] = CACHE_VERSION
    OCR_CACHE_FILE.write_text(
        json.dumps(cache, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def ocr_result_to_cache_entry(result: OcrResult) -> dict:
    return {
        "fragments": [
            {"text": text, "confidence": confidence}
            for text, confidence in result.fragments
        ],
        "raw_by_rotation": [
            {"angle": angle, "text": text}
            for angle, text in result.raw_by_rotation
        ],
    }


def ocr_result_from_cache_entry(entry: dict) -> OcrResult:
    fragments = [
        (item["text"], float(item["confidence"]))
        for item in entry.get("fragments", [])
    ]
    raw_by_rotation = [
        (int(item["angle"]), item["text"])
        for item in entry.get("raw_by_rotation", [])
    ]
    return OcrResult(fragments=fragments, raw_by_rotation=raw_by_rotation)


def get_cached_ocr(cache: dict, path: Path, force: bool) -> OcrResult | None:
    if force:
        return None

    key = str(path.resolve())
    entry = cache.get("images", {}).get(key)
    if not entry:
        return None

    fingerprint = image_fingerprint(path)
    if entry.get("mtime") != fingerprint["mtime"] or entry.get("size") != fingerprint["size"]:
        return None

    return ocr_result_from_cache_entry(entry)


def store_ocr_in_cache(cache: dict, path: Path, result: OcrResult) -> None:
    fingerprint = image_fingerprint(path)
    key = str(path.resolve())
    cache.setdefault("images", {})[key] = {
        **fingerprint,
        "source": path.name,
        "scanned_at": datetime.now(timezone.utc).isoformat(),
        **ocr_result_to_cache_entry(result),
    }


def run_ocr(image_bgr: np.ndarray, reader: easyocr.Reader) -> OcrResult:
    return OcrResult(
        fragments=collect_unique_fragments(image_bgr, reader),
        raw_by_rotation=ocr_all_orientations(image_bgr, reader),
    )


def ocr_all_orientations(
    image_bgr: np.ndarray, reader: easyocr.Reader
) -> list[tuple[int, str]]:
    processed = preprocess_for_ocr(image_bgr)
    results: list[tuple[int, str]] = []

    for angle in (0, 90, 180, 270):
        rotated = rotate_image(processed, angle)
        lines = [text for text, _conf in extract_fragments(reader, rotated)]
        if lines:
            results.append((angle, "\n".join(lines)))

    return results


def fuzzy_match_wishlist(text: str) -> list[dict]:
    if not text.strip():
        return []

    candidates = [text]
    candidates.extend(line.strip() for line in text.splitlines() if line.strip())

    seen: set[tuple[str, str]] = set()
    hits: list[dict] = []

    for fragment in candidates:
        if len(fragment) < MIN_FRAGMENT_LEN:
            continue

        override_artist = fragment_artist_override(fragment)
        if override_artist:
            hits.append(
                {
                    "artist": override_artist,
                    "score": 100.0,
                    "fragment": fragment[:120] + ("…" if len(fragment) > 120 else ""),
                }
            )
            continue

        match = process.extractOne(
            fragment,
            WISHLIST,
            scorer=fuzz.partial_ratio,
        )
        if match is None:
            continue

        artist, score, _ = match
        # Unngå at «Horn» treffer «16 Horsepower» via partial_ratio
        if (
            normalize_fragment_key(fragment) == "horn"
            and artist == "16 Horsepower"
        ):
            continue
        if score < FUZZY_THRESHOLD:
            continue

        key = (artist, fragment[:80])
        if key in seen:
            continue
        seen.add(key)

        hits.append(
            {
                "artist": artist,
                "score": score,
                "fragment": fragment[:120] + ("…" if len(fragment) > 120 else ""),
            }
        )

    hits.sort(key=lambda h: h["score"], reverse=True)
    return hits


def lookup_discogs(
    client: DiscogsClient, fragments: list[tuple[str, float]]
) -> list[DiscogsMatch]:
    matches: list[DiscogsMatch] = []
    seen_ids: set[int] = set()

    for fragment, _confidence in fragments:
        result, method = client.search_smart(fragment)
        if not result:
            continue

        release_id = int(result["id"])
        if release_id in seen_ids:
            continue
        seen_ids.add(release_id)

        title = str(result.get("title", "Ukjent"))
        artist, album = split_discogs_title(title)
        year = result.get("year")
        value, currency, source = client.market_value(release_id)

        matches.append(
            DiscogsMatch(
                fragment=fragment,
                release_id=release_id,
                artist=artist,
                album=album,
                year=str(year) if year else None,
                market_value=value,
                currency=currency,
                value_source=source,
                search_method=method,
            )
        )

    return matches


def format_price_eur(match: DiscogsMatch) -> str:
    if match.market_value is None:
        return ""
    if match.currency and match.currency != "EUR":
        return f"{match.market_value:.2f} {match.currency}"
    return f"{match.market_value:.2f}"


def export_csv(matches: list[DiscogsMatch], scan_date: str, path: Path = CSV_EXPORT_FILE) -> None:
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.DictWriter(handle, fieldnames=CSV_COLUMNS)
        writer.writeheader()
        for match in matches:
            writer.writerow(
                {
                    "Artist": match.artist,
                    "Albumtittel": match.album,
                    "Utgivelsesår": match.year or "",
                    "Markedsverdi (EUR)": format_price_eur(match),
                    "Release-ID": match.release_id,
                    "Dato skannet": scan_date,
                }
            )


def print_discogs_table(matches: list[DiscogsMatch]) -> None:
    print("\n" + "=" * 60)
    print("DISCOGS – album, år og markedsverdi")
    print("=" * 60)

    if not matches:
        print("Ingen Discogs-treff for OCR-fragmentene.")
        return

    header = (
        f"{'OCR-fragment':<22} {'Artist':<24} {'Album':<28} "
        f"{'År':<6} {'EUR':<10} {'ID':<10}"
    )
    print(header)
    print("-" * len(header))

    for item in matches:
        price = format_price_eur(item) or "—"
        album = item.album[:26] + "…" if len(item.album) > 27 else item.album
        artist = item.artist[:22] + "…" if len(item.artist) > 23 else item.artist
        fragment = item.fragment[:20] + "…" if len(item.fragment) > 21 else item.fragment
        print(
            f"{fragment:<22} {artist:<24} {album:<28} "
            f"{(item.year or '—'):<6} {price:<10} {item.release_id:<10}"
        )

    print(f"\n({len(matches)} unike utgivelser)")


def scan_image(
    path: Path,
    reader: easyocr.Reader | None,
    discogs: DiscogsClient | None,
    cache: dict,
    force: bool,
    scan_date: str,
) -> tuple[bool, list[DiscogsMatch]]:
    """Returnerer (om OCR ble kjørt, Discogs-treff)."""
    print("=" * 60)
    print(f"Bilde: {path.name}")
    print("=" * 60)

    ocr_result = get_cached_ocr(cache, path, force=force)
    ran_ocr = False

    if ocr_result is not None:
        print(f"OCR fra cache ({OCR_CACHE_FILE.name}) – hopper over EasyOCR.")
    else:
        if reader is None:
            print("EasyOCR er ikke lastet – kan ikke skanne uten cache.", file=sys.stderr)
            return False, []
        image = cv2.imread(str(path))
        if image is None:
            print(f"Kunne ikke lese bilde: {path}", file=sys.stderr)
            return False, []
        print("Kjører EasyOCR (dette kan ta flere minutter) …", flush=True)
        ocr_result = run_ocr(image, reader)
        store_ocr_in_cache(cache, path, ocr_result)
        ran_ocr = True
        print(f"OCR lagret i {OCR_CACHE_FILE.name}")

    all_fragments = enrich_fragments_from_raw(ocr_result)
    fragments, skipped = filter_fragments_for_discogs(all_fragments)
    ocr_results = ocr_result.raw_by_rotation

    if skipped:
        preview = ", ".join(f"«{s}»" for s in skipped[:12])
        extra = f" … +{len(skipped) - 12}" if len(skipped) > 12 else ""
        print(f"\nFiltrert bort {len(skipped)} støyfragmenter: {preview}{extra}")

    if not ocr_results:
        print("\n[Råtekst] Ingen tekst funnet (alle orienteringer).\n")
        return ran_ocr, []

    all_text_parts: list[str] = []
    all_hits: list[dict] = []

    for angle, raw_text in ocr_results:
        print(f"\n--- Råtekst (rotasjon {angle}°) ---")
        print(raw_text)
        print("--- Slutt råtekst ---")
        all_text_parts.append(raw_text)
        all_hits.extend(fuzzy_match_wishlist(raw_text))

    combined = "\n".join(all_text_parts)
    print("\n" + "=" * 60)
    print("SAMLET RÅTEKST (alle orienteringer)")
    print("=" * 60)
    print(combined if combined else "(tom)")

    print(
        f"\nOCR-fragmenter etter støyfilter: {len(fragments)} "
        f"(av {len(all_fragments)} i cache)"
    )
    for text, confidence in fragments[:15]:
        print(f"  · «{text}» (konfidens {confidence:.2f})")
    if len(fragments) > 15:
        print(f"  … og {len(fragments) - 15} til")

    matches: list[DiscogsMatch] = []
    if discogs and fragments:
        matches = lookup_discogs(discogs, fragments)
        print_discogs_table(matches)

    by_artist: dict[str, dict] = {}
    for hit in all_hits:
        artist = hit["artist"]
        if artist not in by_artist or hit["score"] > by_artist[artist]["score"]:
            by_artist[artist] = hit

    print("\n" + "-" * 60)
    print("Fuzzy-matching mot ønskeliste:", ", ".join(WISHLIST))
    print(f"Terskel: {FUZZY_THRESHOLD}% (partial_ratio)")
    print("-" * 60)

    if not by_artist:
        print("Ingen treff på ønskelisten.")
    else:
        for artist in WISHLIST:
            if artist in by_artist:
                h = by_artist[artist]
                print(f"  ✓ {h['artist']}  (score {h['score']})")
                print(f"    fragment: {h['fragment']}")
            else:
                print(f"  · {artist}  (ikke funnet)")

    return ran_ocr, matches


def collect_image_paths(args_bilder: list[Path]) -> list[Path]:
    paths = list(args_bilder)
    if paths:
        return paths

    default_dir = Path(__file__).parent / "bilder"
    if not default_dir.is_dir():
        return []

    return sorted(
        p
        for p in default_dir.iterdir()
        if p.suffix.lower() in {".jpg", ".jpeg", ".png", ".bmp", ".webp", ".tiff"}
    )


def get_discogs_client() -> DiscogsClient | None:
    import os

    load_dotenv()
    token = os.environ.get("DISCOGS_TOKEN", "").strip()
    if not token:
        print(
            "DISCOGS_TOKEN mangler. Sett den i .env eller miljøvariabel.",
            file=sys.stderr,
        )
        return None

    currency = os.environ.get("DISCOGS_CURRENCY", "EUR").strip().upper()
    return DiscogsClient(token=token, currency=currency)


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Skann CD-rygger: EasyOCR + Discogs + CSV-eksport."
    )
    parser.add_argument(
        "bilder",
        nargs="*",
        type=Path,
        help="Bildefiler (.jpg, .png, …). Uten argument: ./bilder/",
    )
    parser.add_argument(
        "--langs",
        nargs="+",
        default=DEFAULT_LANGS,
        help="EasyOCR-språk (standard: en no)",
    )
    parser.add_argument(
        "--gpu",
        action="store_true",
        help="Bruk GPU hvis tilgjengelig",
    )
    parser.add_argument(
        "--no-discogs",
        action="store_true",
        help="Hopp over Discogs-oppslag",
    )
    parser.add_argument(
        "--force",
        action="store_true",
        help="Ignorer OCR-cache og skann bildet på nytt med EasyOCR",
    )
    args = parser.parse_args()

    paths = collect_image_paths(args.bilder)
    if not paths:
        print(
            "Bruk: python cd_hylle_skanner.py <bilde1> [bilde2 …]\n"
            "Eller legg bilder i mappen ./bilder/",
            file=sys.stderr,
        )
        return 1

    discogs = None if args.no_discogs else get_discogs_client()
    if discogs is None and not args.no_discogs:
        return 1

    scan_date = date.today().isoformat()

    cache = load_ocr_cache()
    needs_ocr = any(
        path.is_file() and get_cached_ocr(cache, path, force=args.force) is None
        for path in paths
    )

    reader: easyocr.Reader | None = None
    if needs_ocr:
        print("Laster EasyOCR-modeller …", flush=True)
        reader = get_reader(tuple(args.langs), args.gpu)
    else:
        print("Alle bilder finnes i OCR-cache – EasyOCR hoppes over.", flush=True)

    cache_updated = False
    all_matches: list[DiscogsMatch] = []

    for path in paths:
        if not path.is_file():
            print(f"Hopper over (finnes ikke): {path}", file=sys.stderr)
            continue
        ran_ocr, matches = scan_image(
            path, reader, discogs, cache, force=args.force, scan_date=scan_date
        )
        if ran_ocr:
            cache_updated = True
        all_matches.extend(matches)

    if cache_updated:
        save_ocr_cache(cache)
        print(f"\nOppdatert {OCR_CACHE_FILE.name}")

    if all_matches and not args.no_discogs:
        export_csv(all_matches, scan_date)
        print(f"\nCSV eksportert: {CSV_EXPORT_FILE.name} ({len(all_matches)} rader)")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
