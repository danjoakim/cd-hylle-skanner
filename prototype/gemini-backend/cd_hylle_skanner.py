#!/usr/bin/env python3
"""
CD-hylle-skanner – FastAPI-backend med Gemini Vision.

Kjør API:
  uvicorn cd_hylle_skanner:app --host 0.0.0.0 --port 8000 --reload

Eller:
  python cd_hylle_skanner.py
"""

from __future__ import annotations

import argparse
import json
import os
import sys
from io import BytesIO
from pathlib import Path
from typing import Any

from dotenv import load_dotenv
from fastapi import FastAPI, File, HTTPException, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from google import genai
from google.genai import types
from PIL import Image

ROOT = Path(__file__).parent
DEFAULT_IMAGE = ROOT / "bilder" / "hylletest.jpeg"
DEFAULT_MODEL = "gemini-1.5-pro"
FALLBACK_MODEL = "gemini-2.5-pro"  # 1.5-pro er avviklet på Gemini API (404)

ALLOWED_IMAGE_TYPES = {
    "image/jpeg",
    "image/jpg",
    "image/png",
    "image/webp",
    "image/bmp",
    "image/tiff",
    "image/heic",
    "image/heif",
}

SYSTEM_INSTRUCTION = (
    "Du er en musikkekspert med avansert maskinsyn. Analyser bildet av CD-bunken. "
    "Identifiser artist og album basert KUN på det du faktisk klarer å lese visuelt "
    "eller utlede med 100% sikkerhet fra rygger og logoer. Du skal være dødsærlig: "
    "Hvis du visuelt ser færre enn 34 rygger på bildet, skal du IKKE dikte opp "
    "fiktive tynne covere, tomme linjer eller skygger for å tvinge tallet opp til 34. "
    "Visuell sannhet trumfer alt."
)

USER_PROMPT = """Analyser dette bildet av en CD-bunke (ryggene står i en rad).

Oppgave:
1. Tell og identifiser hver fysisk CD-rygg fra venstre mot høyre.
2. For hver rygg: fyll inn artist og album KUN når du kan lese eller se det med sikkerhet.
3. Tekst kan stå opp-ned eller rotert – snu den mentalt før du tolker.
4. Ved uleselig rygg: sett artist til "Ukjent" og album til en kort beskrivelse
   (f.eks. "Ukjent rygg #N – gjennomsiktig plast, helt til høyre").
5. Bruk feltet kommentar for orientering, usikkerhet eller ekstra visuelle notater
   (kan være tom streng "").
6. Ikke fyll listen opp til et bestemt antall. Returner nøyaktig ett JSON-objekt per
   fysisk rygg du faktisk ser – ingen fiktive plater.

Returner KUN en JSON-array med dette formatet:
[{"nr": 1, "artist": "...", "album": "...", "kommentar": "..."}, ...]
"""

RESPONSE_JSON_SCHEMA = {
    "type": "array",
    "items": {
        "type": "object",
        "properties": {
            "nr": {"type": "integer", "description": "Posisjon venstre til høyre, starter på 1"},
            "artist": {"type": "string"},
            "album": {"type": "string"},
            "kommentar": {"type": "string"},
        },
        "required": ["nr", "artist", "album", "kommentar"],
    },
}

load_dotenv(ROOT / ".env")

_genai_client: genai.Client | None = None


def get_genai_client() -> genai.Client:
    global _genai_client
    if _genai_client is None:
        _genai_client = genai.Client()
    return _genai_client


def get_model_name() -> str:
    return os.environ.get("GEMINI_MODEL", DEFAULT_MODEL)


def load_image_from_bytes(data: bytes) -> Image.Image:
    image = Image.open(BytesIO(data))
    if image.mode not in ("RGB", "RGBA"):
        image = image.convert("RGB")
    return image


def load_image_from_path(path: Path) -> Image.Image:
    image = Image.open(path)
    if image.mode not in ("RGB", "RGBA"):
        image = image.convert("RGB")
    return image


def _generate_json_plates(
    client: genai.Client,
    image: Image.Image,
    model: str,
) -> str:
    response = client.models.generate_content(
        model=model,
        contents=[USER_PROMPT, image],
        config=types.GenerateContentConfig(
            system_instruction=SYSTEM_INSTRUCTION,
            response_mime_type="application/json",
            response_json_schema=RESPONSE_JSON_SCHEMA,
            temperature=0.1,
        ),
    )
    raw = (response.text or "").strip()
    if not raw:
        raise RuntimeError("Tomt svar fra Gemini")
    return raw


def scan_shelf_with_gemini(
    client: genai.Client,
    image: Image.Image,
    model: str,
) -> tuple[list[dict[str, Any]], str]:
    """Returnerer (plater, modell som faktisk ble brukt)."""
    models_to_try = [model]
    if model == DEFAULT_MODEL and FALLBACK_MODEL not in models_to_try:
        models_to_try.append(FALLBACK_MODEL)

    last_error: Exception | None = None
    for attempt_model in models_to_try:
        try:
            raw = _generate_json_plates(client, image, attempt_model)
            data = json.loads(raw)
            if not isinstance(data, list):
                raise RuntimeError(f"Forventet JSON-array, fikk: {type(data).__name__}")
            return data, attempt_model
        except Exception as exc:
            last_error = exc
            message = str(exc).casefold()
            if "404" in message or "not found" in message:
                continue
            raise
    raise last_error or RuntimeError("Gemini-kall feilet uten detaljer")


def normalize_plates(plates: list[dict[str, Any]]) -> list[dict[str, Any]]:
    normalized: list[dict[str, Any]] = []
    for index, item in enumerate(plates, start=1):
        if not isinstance(item, dict):
            continue
        nr = item.get("nr", index)
        try:
            nr = int(nr)
        except (TypeError, ValueError):
            nr = index
        normalized.append(
            {
                "nr": nr,
                "artist": str(item.get("artist", "Ukjent")).strip() or "Ukjent",
                "album": str(item.get("album", "")).strip(),
                "kommentar": str(item.get("kommentar", "")).strip(),
            }
        )
    normalized.sort(key=lambda row: row["nr"])
    return normalized


def scan_image(image: Image.Image, model: str | None = None) -> tuple[list[dict[str, Any]], str]:
    client = get_genai_client()
    model_name = model or get_model_name()
    raw_plates, used_model = scan_shelf_with_gemini(client, image, model_name)
    return normalize_plates(raw_plates), used_model


def _cors_origins() -> list[str]:
    raw = os.environ.get("CORS_ORIGINS", "*").strip()
    if raw == "*":
        return ["*"]
    return [origin.strip() for origin in raw.split(",") if origin.strip()]


app = FastAPI(
    title="CD-hylle-skanner API",
    description="Vision-basert skanning av CD-rygger via Gemini.",
    version="1.0.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=_cors_origins(),
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


@app.get("/health")
def health() -> dict[str, str]:
    return {"status": "ok"}


@app.post("/scan")
async def scan(file: UploadFile = File(...)) -> list[dict[str, Any]]:
    if not file.content_type or (
        file.content_type not in ALLOWED_IMAGE_TYPES
        and not file.content_type.startswith("image/")
    ):
        raise HTTPException(
            status_code=400,
            detail=f"Ugyldig filtype: {file.content_type or 'ukjent'}. Last opp et bilde.",
        )

    try:
        data = await file.read()
    except Exception as exc:
        raise HTTPException(status_code=400, detail=f"Kunne ikke lese fil: {exc}") from exc

    if not data:
        raise HTTPException(status_code=400, detail="Tom fil.")

    try:
        image = load_image_from_bytes(data)
        plates, used_model = scan_image(image)
    except json.JSONDecodeError as exc:
        raise HTTPException(
            status_code=502,
            detail=f"Ugyldig JSON fra Gemini: {exc}",
        ) from exc
    except HTTPException:
        raise
    except Exception as exc:
        raise HTTPException(
            status_code=502,
            detail=f"Skanning feilet: {exc}",
        ) from exc

    return plates


def print_plate_list(plates: list[dict[str, Any]], image_name: str) -> None:
    print("\n" + "=" * 72)
    print(f"GEMINI VISION – {image_name}")
    print("=" * 72)
    if not plates:
        print("Ingen plater returnert.")
        return

    width = max(len(str(row["nr"])) for row in plates)
    for row in plates:
        line = f"Plate {row['nr']:>{width}}: {row['artist']} – {row['album']}"
        if row["kommentar"]:
            line += f"  ({row['kommentar']})"
        print(line)

    identified = sum(
        1
        for row in plates
        if row["artist"].casefold() != "ukjent"
        and not row["album"].casefold().startswith("ukjent")
    )
    unknown = len(plates) - identified
    print("\n" + "-" * 72)
    print(f"OPPSUMMERING: {len(plates)} fysiske rygger identifisert på bildet")
    print(f"OPPSUMMERING: {identified} med tydelig artist/album, {unknown} ukjent/delvis")


def run_cli(bilder: list[Path], model: str) -> int:
    paths = bilder if bilder else ([DEFAULT_IMAGE] if DEFAULT_IMAGE.is_file() else [])
    if not paths:
        print("Fant ingen bilder. Legg filer i ./bilder/ eller oppgi sti.", file=sys.stderr)
        return 1

    try:
        get_genai_client()
    except Exception as exc:
        print(
            "Kunne ikke opprette Gemini-klient. Sjekk GEMINI_API_KEY i .env.",
            file=sys.stderr,
        )
        print(exc, file=sys.stderr)
        return 1

    ok = False
    for path in paths:
        if not path.is_file():
            print(f"Hopper over (finnes ikke): {path}", file=sys.stderr)
            continue

        print(f"Analyserer {path.name} med {model} …", flush=True)
        try:
            image = load_image_from_path(path)
            plates, used_model = scan_image(image, model)
            if used_model != model:
                print(f"Modell i bruk: {used_model}", flush=True)
        except json.JSONDecodeError as exc:
            print(f"Ugyldig JSON fra modellen: {exc}", file=sys.stderr)
            continue
        except Exception as exc:
            print(f"Feil under skanning av {path.name}: {exc}", file=sys.stderr)
            continue

        ok = True
        print_plate_list(plates, path.name)
        print(json.dumps(plates, ensure_ascii=False, indent=4))

    return 0 if ok else 1


def main() -> int:
    parser = argparse.ArgumentParser(description="CD-hylle-skanner API / CLI.")
    parser.add_argument(
        "--cli",
        action="store_true",
        help="Skann lokale bilder i terminalen (ikke start API-server)",
    )
    parser.add_argument("bilder", nargs="*", type=Path, help="Bildefiler (kun med --cli)")
    parser.add_argument("--model", default=None, help="Gemini-modell")
    parser.add_argument("--host", default="0.0.0.0", help="API-host (standard: 0.0.0.0)")
    parser.add_argument("--port", type=int, default=8000, help="API-port (standard: 8000)")
    args = parser.parse_args()

    if args.cli:
        model = args.model or get_model_name()
        return run_cli(args.bilder, model)

    import uvicorn

    uvicorn.run(
        "cd_hylle_skanner:app",
        host=args.host,
        port=args.port,
        reload=os.environ.get("API_RELOAD", "").lower() in {"1", "true", "yes"},
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
