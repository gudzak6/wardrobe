#!/usr/bin/env python3
"""Build the wardrobe from clothing photographs already in the project.

The script is safe to run more than once. A photograph is skipped when its
file hash has already been processed successfully. Clothing IDs stay tied to
the original filename, and fields listed in userEditedFields are left alone.

Put GEMINI_API_KEY or GOOGLE_API_KEY in the project .env file. The key is
read only by this script. It is never written into the repository or the
iOS bundle.
"""

from __future__ import annotations

import argparse
import base64
import hashlib
import io
import json
import os
import sys
import threading
import time
import traceback
import urllib.error
import urllib.request
import uuid
from datetime import datetime, timezone
from pathlib import Path

import certifi
import imagehash
import numpy as np
import ssl
from PIL import Image, ImageOps
from scipy import ndimage

SSL_CONTEXT = ssl.create_default_context(cafile=certifi.where())

ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = ROOT / "wardrobeAI" / "closet"
RESOURCE_DIR = ROOT / "wardrobeAI" / "Resources" / "Wardrobe"
INVENTORY_PATH = RESOURCE_DIR / "wardrobe_inventory.json"
DATA_DIR = ROOT / "data"
MANIFEST_PATH = DATA_DIR / "discovery_manifest.json"
STATE_PATH = DATA_DIR / "processing_state.json"
LOG_PATH = DATA_DIR / "processing_log.jsonl"
USER_EDITS_PATH = DATA_DIR / "user_edits.json"
CACHE_DIR = DATA_DIR / "gemini_cache"

ID_NAMESPACE = uuid.UUID("6f1e2d3c-4b5a-6978-8a9b-0c1d2e3f4a5b")
IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".heic", ".heif"}
EXCLUDED_PARTS = {"assets.xcassets", "appicon.appiconset", "preview content", "accentcolor.colorset"}
THUMB_SIZE = (600, 750)
THUMB_BACKGROUND = (244, 241, 236, 255)
MAX_WORKING_SIDE = 1400


def load_local_env() -> None:
    for path in (ROOT / ".env", ROOT / "wardrobeAI" / ".env"):
        if not path.is_file():
            continue
        for line in path.read_text(encoding="utf-8").splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or "=" not in stripped:
                continue
            name, value = stripped.split("=", 1)
            name = name.strip()
            value = value.strip().strip('"').strip("'")
            if name and name not in os.environ:
                os.environ[name] = value


load_local_env()
GEMINI_MODEL = "gemini-3.1-flash-lite"
MIN_REQUEST_INTERVAL = float(os.environ.get("GEMINI_MIN_INTERVAL", "0.4"))
GEMINI_MAX_SIDE = 1024
GEMINI_JPEG_QUALITY = 85
PACE_LOCK = threading.Lock()
INVENTORY_LOCK = threading.Lock()

CATEGORIES = ["Tops", "Bottoms", "Outerwear", "Dresses", "Footwear", "Accessories", "Other"]
PRIMARY_COLORS = [
    "Black", "White", "Grey", "Charcoal", "Heather Grey", "Navy", "Blue", "Light Blue",
    "Heather Blue-Grey", "Brown", "Tan", "Beige", "Cream", "Ivory", "Olive", "Green",
    "Teal", "Burgundy", "Red", "Yellow", "Orange", "Pink", "Purple", "Multi",
]
COLOR_FAMILIES = {
    "Black": "Black", "White": "White", "Grey": "Grey", "Charcoal": "Grey",
    "Heather Grey": "Grey", "Heather Blue-Grey": "Blue", "Navy": "Navy",
    "Blue": "Blue", "Light Blue": "Blue", "Brown": "Brown", "Tan": "Brown",
    "Beige": "Beige", "Cream": "Beige", "Ivory": "Beige", "Olive": "Green",
    "Green": "Green", "Teal": "Green", "Burgundy": "Red", "Red": "Red",
    "Yellow": "Yellow", "Orange": "Yellow", "Pink": "Red", "Purple": "Purple",
    "Multi": "Multi",
}
SUBCATEGORIES = [
    "Polo", "T-Shirt", "Button-Down", "Oxford", "Henley", "Sweater", "Cardigan",
    "Sweatshirt", "Hoodie", "Trousers", "Chinos", "Jeans", "Shorts", "Blazer",
    "Jacket", "Coat", "Overshirt", "Dress", "Other",
]
PATTERNS = ["Solid", "Heathered", "Stripe", "Plaid", "Check", "Graphic", "Textured"]
FORMALITY = ["Casual", "Smart Casual", "Business Casual", "Formal"]
SEASONS = ["Spring", "Summer", "Fall", "Winter"]
WARMTH = ["Lightweight", "Mild", "Warm", "Heavy"]
LAYERING = ["Base layer", "Mid layer", "Outer layer", "Bottom"]
FITS = ["Slim Fit", "Classic Fit", "Relaxed Fit", "Oversized", "Tailored", "Straight"]
SLEEVES = ["Sleeveless", "Short sleeve", "Three-quarter", "Long sleeve"]
STYLES = ["Classic", "Preppy", "Relaxed", "Minimal", "Tailored", "Rugged", "Sporty", "Smart"]
OCCASIONS = ["Everyday", "Weekend", "Office", "Dinner", "Travel", "Workout"]
USER_EDITABLE = {
    "name", "brand", "category", "subcategory", "size", "fit", "primaryColor",
    "secondaryColors", "colorFamily", "colorHex", "pattern", "texture", "material",
    "sleeveLength", "collarType", "neckline", "silhouette", "visibleBranding",
    "styleClassifications", "formality", "seasons", "warmth", "layeringRole",
    "occasions", "compatibleColors", "stylingDescription", "isActive",
}

ALIAS = {
    "top": "Tops", "tops": "Tops", "bottom": "Bottoms", "bottoms": "Bottoms",
    "outerwear": "Outerwear", "dress": "Dresses", "dresses": "Dresses",
    "shoes": "Footwear", "footwear": "Footwear", "accessory": "Accessories",
    "accessories": "Accessories", "other": "Other",
    "t-shirt": "T-Shirt", "tshirt": "T-Shirt", "tee": "T-Shirt", "t shirt": "T-Shirt",
    "button-down": "Button-Down", "button down": "Button-Down", "shirt": "Button-Down",
    "oxford": "Oxford", "polo": "Polo", "henley": "Henley", "sweater": "Sweater",
    "jumper": "Sweater", "cardigan": "Cardigan", "sweatshirt": "Sweatshirt",
    "hoodie": "Hoodie", "trousers": "Trousers", "trousers": "Trousers",
    "pants": "Trousers", "slacks": "Trousers", "chinos": "Chinos", "jeans": "Jeans",
    "denim": "Jeans", "shorts": "Shorts", "blazer": "Blazer", "sport coat": "Blazer",
    "jacket": "Jacket", "coat": "Coat", "overcoat": "Coat", "overshirt": "Overshirt",
    "shacket": "Overshirt",
    "gray": "Grey", "grey": "Grey", "heather gray": "Heather Grey",
    "heather grey": "Heather Grey", "charcoal": "Charcoal", "navy": "Navy",
    "light blue": "Light Blue", "powder blue": "Light Blue",
    "heather blue": "Heather Blue-Grey", "heather blue-grey": "Heather Blue-Grey",
    "heather blue grey": "Heather Blue-Grey", "blue-grey": "Heather Blue-Grey",
    "blue grey": "Heather Blue-Grey", "off-white": "Cream", "off white": "Cream",
    "ivory": "Ivory", "cream": "Cream", "beige": "Beige", "khaki": "Beige",
    "tan": "Tan", "camel": "Tan", "olive": "Olive", "burgundy": "Burgundy",
    "maroon": "Burgundy", "wine": "Burgundy", "multicolor": "Multi",
    "multi": "Multi", "striped": "Stripe", "stripe": "Stripe", "stripes": "Stripe",
    "plaid": "Plaid", "check": "Check", "checked": "Check", "gingham": "Check",
    "graphic": "Graphic", "heathered": "Heathered", "solid": "Solid",
    "smart casual": "Smart Casual", "smart-casual": "Smart Casual",
    "business casual": "Business Casual", "business": "Business Casual",
    "office": "Business Casual", "casual": "Casual", "formal": "Formal",
    "elevated": "Formal", "autumn": "Fall", "fall": "Fall",
    "light": "Lightweight", "lightweight": "Lightweight", "mild": "Mild",
    "warm": "Warm", "heavy": "Heavy",
    "base": "Base layer", "base layer": "Base layer", "mid": "Mid layer",
    "mid layer": "Mid layer", "midlayer": "Mid layer", "outer": "Outer layer",
    "outer layer": "Outer layer", "outerwear layer": "Outer layer",
    "bottom": "Bottom",
    "slim": "Slim Fit", "slim fit": "Slim Fit", "classic": "Classic Fit",
    "classic fit": "Classic Fit", "regular fit": "Classic Fit",
    "relaxed": "Relaxed Fit", "relaxed fit": "Relaxed Fit",
    "oversized": "Oversized", "tailored": "Tailored", "straight": "Straight",
    "short": "Short sleeve", "short sleeve": "Short sleeve",
    "shortsleeve": "Short sleeve", "long": "Long sleeve",
    "long sleeve": "Long sleeve", "longsleeve": "Long sleeve",
    "sleeveless": "Sleeveless", "three-quarter": "Three-quarter",
    "3/4": "Three-quarter",
    "preppy": "Preppy", "minimal": "Minimal", "rugged": "Rugged",
    "sporty": "Sporty", "smart": "Smart", "weekend": "Weekend",
    "everyday": "Everyday", "dinner": "Dinner", "travel": "Travel",
    "workout": "Workout",
}


def now_iso() -> str:
    return datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def log_event(event: dict) -> None:
    DATA_DIR.mkdir(parents=True, exist_ok=True)
    event.setdefault("at", now_iso())
    with LOG_PATH.open("a", encoding="utf-8") as handle:
        handle.write(json.dumps(event, ensure_ascii=False) + "\n")


def load_json(path: Path, fallback):
    if not path.exists():
        return fallback
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        return fallback


def save_json(path: Path, payload) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(payload, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")


def file_sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def clothing_id(relative_path: str) -> str:
    return str(uuid.uuid5(ID_NAMESPACE, relative_path))


def discover_images() -> list[Path]:
    if not SOURCE_DIR.exists():
        return []
    found = []
    for path in SOURCE_DIR.rglob("*"):
        if not path.is_file():
            continue
        if path.suffix.lower() not in IMAGE_EXTENSIONS:
            continue
        lowered_parts = {part.lower() for part in path.parts}
        if lowered_parts & EXCLUDED_PARTS:
            continue
        if path.name.lower().startswith("appicon"):
            continue
        found.append(path)
    return sorted(found, key=lambda item: item.name.lower())


def write_discovery_manifest(images: list[Path]) -> None:
    records = []
    for path in images:
        records.append({
            "path": f"closet/{path.name}",
            "filename": path.name,
            "bytes": path.stat().st_size,
            "extension": path.suffix.lower(),
        })
    save_json(MANIFEST_PATH, {
        "discoveredAt": now_iso(),
        "source": "wardrobeAI/closet",
        "count": len(records),
        "images": records,
    })


def open_oriented(path: Path) -> Image.Image:
    image = Image.open(path)
    image = ImageOps.exif_transpose(image)
    if image.mode not in ("RGB", "RGBA"):
        image = image.convert("RGB")
    return image


def limit_side(image: Image.Image, max_side: int) -> Image.Image:
    working = image.copy()
    working.thumbnail((max_side, max_side), Image.Resampling.LANCZOS)
    return working


def largest_components(image: Image.Image) -> Image.Image:
    alpha = np.array(image.getchannel("A"))
    foreground = alpha > 16
    labeled, count = ndimage.label(foreground)
    if count <= 1:
        return image
    sizes = ndimage.sum(foreground, labeled, range(1, count + 1))
    threshold = float(np.max(sizes)) * 0.05
    keep = [index + 1 for index, size in enumerate(sizes) if size >= threshold]
    mask = np.isin(labeled, keep)
    alpha = alpha.copy()
    alpha[~mask] = 0
    updated = image.copy()
    updated.putalpha(Image.fromarray(alpha))
    return updated


def remove_saturated_hanger(image: Image.Image) -> tuple[Image.Image, bool]:
    """Drop a brightly colored plastic hanger sitting above a less saturated garment."""
    rgba = np.array(image.convert("RGBA"))
    alpha = rgba[:, :, 3]
    foreground = alpha > 16
    rows = np.where(foreground.any(axis=1))[0]
    if len(rows) == 0:
        return image, False
    top = int(rows[0])
    height = int(rows[-1] - top + 1)
    band_end = top + max(int(height * 0.30), 8)
    rgb = rgba[:, :, :3].astype(np.float32) / 255.0
    maximum = rgb.max(axis=2)
    minimum = rgb.min(axis=2)
    saturation = np.where(maximum > 0.05, (maximum - minimum) / np.maximum(maximum, 1e-6), 0)
    top_foreground = foreground.copy()
    top_foreground[band_end:, :] = False
    body_foreground = foreground.copy()
    body_foreground[:band_end, :] = False
    if int(top_foreground.sum()) < 40 or int(body_foreground.sum()) < 40:
        return image, False
    if float(saturation[top_foreground].mean()) < 0.28 or float(saturation[body_foreground].mean()) > 0.25:
        return image, False
    remove = top_foreground & (saturation > 0.34)
    if int(remove.sum()) < 25:
        return image, False
    alpha = alpha.copy()
    alpha[remove] = 0
    updated = image.copy()
    updated.putalpha(Image.fromarray(alpha))
    return updated, True


def trim_hanger(image: Image.Image) -> tuple[Image.Image, bool]:
    """Drop a thin hook above the shoulders when the mask still includes a hanger."""
    alpha = np.array(image.getchannel("A"))
    foreground = alpha > 16
    height, width = foreground.shape
    row_widths = foreground.sum(axis=1)
    if row_widths.max() < 10:
        return image, False
    max_width = float(row_widths.max())
    content_rows = np.where(row_widths > max_width * 0.02)[0]
    wide_rows = np.where(row_widths > max_width * 0.38)[0]
    if len(content_rows) == 0 or len(wide_rows) == 0:
        return image, False
    shoulder = int(wide_rows[0])
    top = int(content_rows[0])
    hook_height = shoulder - top
    if hook_height < height * 0.035 or hook_height > height * 0.28:
        return image, False
    hook_widths = row_widths[top:shoulder]
    if hook_widths.size == 0 or float(np.median(hook_widths)) >= max_width * 0.18:
        return image, False
    cut = max(shoulder - max(int(height * 0.008), 2), 0)
    alpha[:cut, :] = 0
    updated = image.copy()
    updated.putalpha(Image.fromarray(alpha))
    return updated, True


def crop_and_center(image: Image.Image, pad_ratio: float = 0.055) -> Image.Image:
    alpha = np.array(image.getchannel("A"))
    ys, xs = np.where(alpha > 12)
    if len(xs) == 0:
        return image
    left, right = int(xs.min()), int(xs.max())
    top, bottom = int(ys.min()), int(ys.max())
    cropped = image.crop((left, top, right + 1, bottom + 1))
    pad_x = max(int(cropped.width * pad_ratio), 12)
    pad_y = max(int(cropped.height * pad_ratio), 12)
    canvas = Image.new("RGBA", (cropped.width + pad_x * 2, cropped.height + pad_y * 2), (0, 0, 0, 0))
    canvas.paste(cropped, (pad_x, pad_y), cropped)
    return canvas


def mask_is_usable(image: Image.Image) -> bool:
    alpha = np.array(image.getchannel("A"))
    foreground = alpha > 16
    fraction = float(foreground.mean())
    if fraction < 0.05 or fraction > 0.93:
        return False
    edges = [
        float(foreground[:4, :].mean()),
        float(foreground[-4:, :].mean()),
        float(foreground[:, :4].mean()),
        float(foreground[:, -4:].mean()),
    ]
    if sum(edge > 0.55 for edge in edges) >= 3:
        return False
    return True


def segment(image: Image.Image, cloth_session, general_session_box: list) -> tuple[Image.Image | None, str]:
    from rembg import new_session, remove

    cloth = remove(
        image,
        session=cloth_session,
        cloth_category="attire",
        decontaminate=True,
    )
    cloth = largest_components(cloth.convert("RGBA"))
    if mask_is_usable(cloth):
        return cloth, "u2net_cloth_seg"
    if general_session_box[0] is None:
        print("Cloth mask was unusable. Loading the general segmenter.", flush=True)
        general_session_box[0] = new_session("isnet-general-use")
    general = remove(image, session=general_session_box[0], decontaminate=True)
    general = largest_components(general.convert("RGBA"))
    if mask_is_usable(general):
        return general, "isnet-general-use"
    return None, "failed"


def make_thumbnail(image: Image.Image) -> Image.Image:
    canvas = Image.new("RGB", THUMB_SIZE, THUMB_BACKGROUND[:3])
    fitted = image.convert("RGBA")
    max_width = int(THUMB_SIZE[0] * 0.86)
    max_height = int(THUMB_SIZE[1] * 0.88)
    fitted.thumbnail((max_width, max_height), Image.Resampling.LANCZOS)
    x = (THUMB_SIZE[0] - fitted.width) // 2
    y = (THUMB_SIZE[1] - fitted.height) // 2
    canvas.paste(fitted, (x, y), fitted)
    return canvas


def perceptual_hash(image: Image.Image) -> str:
    rgb = Image.new("RGB", image.size, THUMB_BACKGROUND[:3])
    rgba = image.convert("RGBA")
    rgb.paste(rgba, mask=rgba.getchannel("A"))
    return str(imagehash.phash(rgb))


def blank_attributes() -> dict:
    return {
        "name": "Pending analysis",
        "brand": None,
        "category": "Other",
        "subcategory": None,
        "size": None,
        "fit": None,
        "primaryColor": "Unknown",
        "secondaryColors": [],
        "colorFamily": None,
        "colorHex": None,
        "pattern": None,
        "texture": None,
        "material": None,
        "sleeveLength": None,
        "collarType": None,
        "neckline": None,
        "silhouette": None,
        "visibleBranding": None,
        "styleClassifications": [],
        "formality": None,
        "seasons": [],
        "warmth": None,
        "layeringRole": None,
        "occasions": [],
        "compatibleColors": [],
        "stylingDescription": None,
        "inferredFields": [],
        "analysisConfidence": 0,
        "reviewReasons": ["Analysis has not been run."],
    }


def clean_text(value):
    if value is None:
        return None
    if not isinstance(value, str):
        value = str(value)
    text = value.strip()
    if text.lower() in {"", "null", "none", "unknown", "n/a", "not visible", "unconfirmed"}:
        return None
    return text


def canonicalize(value, allowed: list[str]):
    text = clean_text(value)
    if text is None:
        return None
    candidates = [text]
    mapped = ALIAS.get(text.lower())
    if mapped and mapped not in candidates:
        candidates.append(mapped)
    if text.lower() + "s" not in [item.lower() for item in candidates]:
        candidates.append(text + "s")
    for candidate in candidates:
        for option in allowed:
            if option.lower() == str(candidate).lower():
                return option
    return None


def canonicalize_list(values, allowed: list[str]) -> list[str]:
    if not isinstance(values, list):
        return []
    cleaned = []
    for value in values:
        item = canonicalize(value, allowed)
        if item and item not in cleaned:
            cleaned.append(item)
    return cleaned


def normalize_analysis(raw: dict) -> dict:
    reasons = []
    if isinstance(raw.get("reviewReasons"), list):
        reasons.extend(clean_text(item) for item in raw["reviewReasons"])
    reasons = [reason for reason in reasons if reason]

    category = canonicalize(raw.get("category"), CATEGORIES)
    if category is None:
        category = "Other"
        reasons.append("Category was not recognized and was set to Other.")

    primary = canonicalize(raw.get("primaryColor"), PRIMARY_COLORS)
    if primary is None:
        primary = "Unknown"
        reasons.append("Primary color could not be matched to the wardrobe palette.")

    family = canonicalize(raw.get("colorFamily"), sorted(set(COLOR_FAMILIES.values())))
    if family is None:
        family = COLOR_FAMILIES.get(primary)

    hex_code = clean_text(raw.get("colorHex"))
    if hex_code and not hex_code.startswith("#"):
        hex_code = f"#{hex_code}"
    if hex_code and (len(hex_code) != 7 or any(char not in "0123456789abcdefABCDEF" for char in hex_code[1:])):
        hex_code = None

    inferred = raw.get("inferredFields") if isinstance(raw.get("inferredFields"), list) else []
    inferred = [str(item) for item in inferred if clean_text(str(item))]

    confidence = raw.get("analysisConfidence", 0)
    try:
        confidence = float(confidence)
    except (TypeError, ValueError):
        confidence = 0
    confidence = max(0.0, min(1.0, confidence))

    name = clean_text(raw.get("name")) or "Unidentified garment"
    brand = clean_text(raw.get("brand"))

    record = {
        "name": name,
        "brand": brand,
        "category": category,
        "subcategory": canonicalize(raw.get("subcategory"), SUBCATEGORIES),
        "size": clean_text(raw.get("size")),
        "fit": canonicalize(raw.get("fit"), FITS),
        "primaryColor": primary,
        "secondaryColors": canonicalize_list(raw.get("secondaryColors"), PRIMARY_COLORS),
        "colorFamily": family,
        "colorHex": hex_code,
        "pattern": canonicalize(raw.get("pattern"), PATTERNS),
        "texture": clean_text(raw.get("texture")),
        "material": clean_text(raw.get("material")),
        "sleeveLength": canonicalize(raw.get("sleeveLength"), SLEEVES),
        "collarType": clean_text(raw.get("collarType")),
        "neckline": clean_text(raw.get("neckline")),
        "silhouette": clean_text(raw.get("silhouette")),
        "visibleBranding": clean_text(raw.get("visibleBranding")),
        "styleClassifications": canonicalize_list(raw.get("styleClassifications"), STYLES),
        "formality": canonicalize(raw.get("formality"), FORMALITY),
        "seasons": canonicalize_list(raw.get("seasons"), SEASONS),
        "warmth": canonicalize(raw.get("warmth"), WARMTH),
        "layeringRole": canonicalize(raw.get("layeringRole"), LAYERING),
        "occasions": canonicalize_list(raw.get("occasions"), OCCASIONS),
        "compatibleColors": canonicalize_list(raw.get("compatibleColors"), PRIMARY_COLORS),
        "stylingDescription": clean_text(raw.get("stylingDescription")),
        "inferredFields": inferred,
        "analysisConfidence": round(confidence, 2),
        "reviewReasons": reasons,
    }
    if confidence < 0.6:
        record["reviewReasons"].append("Analysis confidence is below 0.60.")
    if record["material"] is not None and "material" not in record["inferredFields"]:
        record["inferredFields"].append("material")
    return record


def gemini_prompt() -> str:
    return (
        "Catalog the garment in this photograph. Return one JSON object and nothing else. "
        "Use null when a value is not visible. Do not invent a brand, size, or fiber. "
        "Material only when a label states it or the cloth is unmistakable, such as denim. "
        "Keep each string under six words. Do not write a description.\n"
        "Keys: name, brand, category, subcategory, primaryColor, secondaryColors, pattern, "
        "texture, fit, size, material, styleClassifications, formality, seasons, warmth, compatibleColors.\n"
        "category: Tops, Bottoms, Outerwear, Footwear, Accessories, or Other.\n"
        "formality: Casual, Smart Casual, Business Casual, or Formal.\n"
        "seasons: Spring, Summer, Fall, Winter. warmth: Light, Mild, Warm, or Heavy."
    )


def image_bytes(image: Image.Image, kind: str) -> tuple[bytes, str]:
    buffer = io.BytesIO()
    if kind == "jpeg":
        rgb = image.convert("RGB")
        rgb.save(buffer, "JPEG", quality=82, optimize=True)
        return buffer.getvalue(), "image/jpeg"
    image.save(buffer, "PNG", optimize=True)
    return buffer.getvalue(), "image/png"


LAST_GEMINI_CALL = 0.0


def cache_path(digest: str) -> Path:
    return CACHE_DIR / f"{digest}.json"


def cached_analysis(digest: str) -> dict | None:
    payload = load_json(cache_path(digest), None)
    if not isinstance(payload, dict):
        return None
    analysis = payload.get("analysis")
    if not isinstance(analysis, dict) or not analysis.get("name"):
        return None
    return analysis


def store_cached_analysis(digest: str, analysis: dict) -> None:
    save_json(cache_path(digest), {"model": GEMINI_MODEL, "analysis": analysis})


def pace_requests() -> None:
    global LAST_GEMINI_CALL
    with PACE_LOCK:
        elapsed = time.monotonic() - LAST_GEMINI_CALL if LAST_GEMINI_CALL else MIN_REQUEST_INTERVAL
        if elapsed < MIN_REQUEST_INTERVAL:
            time.sleep(MIN_REQUEST_INTERVAL - elapsed)
        LAST_GEMINI_CALL = time.monotonic()


def catalog_jpeg(image: Image.Image) -> bytes:
    prepared = limit_side(ImageOps.exif_transpose(image).convert("RGB"), GEMINI_MAX_SIDE)
    buffer = io.BytesIO()
    prepared.save(buffer, "JPEG", quality=GEMINI_JPEG_QUALITY, optimize=True)
    return buffer.getvalue()


class CatalogProgress:
    def __init__(self, total: int, completed: int, workers: int) -> None:
        self.total = total
        self.completed = completed
        self.failed = 0
        self.workers = max(1, workers)
        self.api_times: list[float] = []
        self.rate_limits = 0
        self._lock = threading.Lock()

    @property
    def remaining(self) -> int:
        return max(0, self.total - self.completed - self.failed)

    def note_rate_limit(self) -> None:
        with self._lock:
            self.rate_limits += 1
            self._print(None)

    def finish(self, api_seconds: float | None, ok: bool) -> None:
        with self._lock:
            if ok:
                self.completed += 1
            else:
                self.failed += 1
            if api_seconds is not None:
                self.api_times.append(api_seconds)
            self._print(api_seconds)

    def _print(self, api_seconds: float | None) -> None:
        average = sum(self.api_times) / len(self.api_times) if self.api_times else 0
        eta = (average * self.remaining / self.workers) if average else 0
        last = f"{api_seconds:.1f}s" if api_seconds is not None else "-"
        print(
            " ".join([
                f"total {self.total}",
                f"completed {self.completed}",
                f"remaining {self.remaining}",
                f"failed {self.failed}",
                f"avg {average:.1f}s",
                f"api {last}",
                f"rate_limits {self.rate_limits}",
                f"eta {eta:.0f}s",
            ]),
            flush=True,
        )


def gemini_analyze(original: Image.Image, processed: Image.Image, digest: str, progress: CatalogProgress | None = None) -> dict:
    cached = cached_analysis(digest)
    if cached is not None:
        if not str(cached.get("analysisSource", "")).startswith("gemini:"):
            cached = dict(cached)
            cached["analysisSource"] = f"gemini:{GEMINI_MODEL}"
        return cached

    key = os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY")
    if not key:
        raise RuntimeError("Add GEMINI_API_KEY to the project .env file before analysis.")

    jpeg = catalog_jpeg(original)
    omit_thinking = False
    last_error = None
    delay = 2.0
    for attempt in range(6):
        generation = {
            "temperature": 0.2,
            "responseMimeType": "application/json",
            "maxOutputTokens": 400,
        }
        if not omit_thinking:
            generation["thinkingConfig"] = {"thinkingBudget": 0}
        body = {
            "contents": [{
                "role": "user",
                "parts": [
                    {"text": gemini_prompt()},
                    {"inline_data": {"mime_type": "image/jpeg", "data": base64.b64encode(jpeg).decode("ascii")}},
                ],
            }],
            "generationConfig": generation,
        }
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{GEMINI_MODEL}:generateContent"
        request = urllib.request.Request(
            url,
            data=json.dumps(body).encode("utf-8"),
            headers={"Content-Type": "application/json", "x-goog-api-key": key},
            method="POST",
        )
        pace_requests()
        started = time.monotonic()
        try:
            with urllib.request.urlopen(request, timeout=30, context=SSL_CONTEXT) as response:
                parsed = json.loads(response.read().decode("utf-8"))
            text = parsed["candidates"][0]["content"]["parts"][0]["text"]
            analysis = normalize_analysis(json.loads(text))
            analysis["analysisSource"] = f"gemini:{GEMINI_MODEL}"
            analysis["apiSeconds"] = round(time.monotonic() - started, 2)
            store_cached_analysis(digest, analysis)
            return analysis
        except (urllib.error.HTTPError, urllib.error.URLError, KeyError, json.JSONDecodeError, TimeoutError) as error:
            last_error = error
            retry = True
            if isinstance(error, urllib.error.HTTPError):
                detail = error.read().decode("utf-8", errors="replace")[:500]
                last_error = RuntimeError(f"Gemini HTTP {error.code}: {detail}")
                if error.code == 400 and not omit_thinking:
                    omit_thinking = True
                    continue
                retry = error.code in {408, 429, 500, 502, 503, 504}
                if error.code == 429 and progress is not None:
                    progress.note_rate_limit()
                retry_after = error.headers.get("Retry-After") if error.headers else None
                if retry_after and retry_after.replace(".", "", 1).isdigit():
                    delay = max(delay, float(retry_after))
            if not retry or attempt == 5:
                break
            reason = str(last_error).split(":", 1)[0][:120]
            print(f"  retrying in {delay:.0f}s after {reason}", flush=True)
            time.sleep(delay)
            delay = min(delay * 2, 60)
    raise RuntimeError(f"Gemini analysis failed: {last_error}")


def apply_preserved_fields(updated: dict, previous: dict | None, sidecar: dict | None) -> dict:
    if previous is None and sidecar is None:
        updated["userEditedFields"] = []
        return updated
    edited = set()
    if previous:
        edited.update(previous.get("userEditedFields") or [])
        updated["id"] = previous.get("id", updated["id"])
        updated["dateAdded"] = previous.get("dateAdded", updated["dateAdded"])
        if "isActive" not in edited:
            updated["isActive"] = previous.get("isActive", updated["isActive"])
    if sidecar:
        edited.update(sidecar.get("userEditedFields") or [])
    for field in edited:
        if field not in USER_EDITABLE:
            continue
        if sidecar and field in sidecar:
            updated[field] = sidecar[field]
        elif previous and field in previous:
            updated[field] = previous[field]
    updated["userEditedFields"] = sorted(edited)
    return updated


def flag_duplicates(items: list[dict]) -> None:
    hashes = []
    for item in items:
        item["potentialDuplicateIds"] = []
        value = item.get("perceptualHash")
        if value:
            hashes.append((item, imagehash.hex_to_hash(value)))
    for index, (left_item, left_hash) in enumerate(hashes):
        for right_item, right_hash in hashes[index + 1:]:
            distance = left_hash - right_hash
            if distance > 5:
                continue
            left_item["potentialDuplicateIds"].append(right_item["id"])
            right_item["potentialDuplicateIds"].append(left_item["id"])
            note = "Potential duplicate photograph."
            for item in (left_item, right_item):
                reasons = item.setdefault("reviewReasons", [])
                if note not in reasons:
                    reasons.append(note)
                item["reviewStatus"] = "needsReview"


def review_status(item: dict) -> str:
    if item.get("reviewReasons"):
        return "needsReview"
    if not item.get("backgroundRemovalSucceeded", True):
        return "needsReview"
    return "clear"


def assemble_record(base: dict, analysis: dict) -> dict:
    record = dict(base)
    record.update(analysis)
    record["imageFilename"] = base.get("processedImage")
    record["reviewReasons"] = list(dict.fromkeys(analysis.get("reviewReasons") or []))
    if not record.get("backgroundRemovalSucceeded"):
        note = "Background removal was unsuccessful. The original photograph was kept."
        if note not in record["reviewReasons"]:
            record["reviewReasons"].append(note)
    record["reviewStatus"] = review_status(record)
    record["isActive"] = True
    record["userEditedFields"] = []
    record["potentialDuplicateIds"] = []
    return record


def process_image(path: Path, cloth_session, general_session_box: list) -> tuple[dict, Image.Image, Image.Image]:
    original = open_oriented(path)
    working = limit_side(original, MAX_WORKING_SIDE)
    cutout, model_name = segment(working, cloth_session, general_session_box)
    hanger_trimmed = False
    succeeded = cutout is not None
    if cutout is None:
        processed = working.convert("RGBA")
    else:
        without_hanger, color_trimmed = remove_saturated_hanger(cutout)
        processed, shape_trimmed = trim_hanger(without_hanger)
        hanger_trimmed = color_trimmed or shape_trimmed
        processed = crop_and_center(processed)
    relative = f"closet/{path.name}"
    item_id = clothing_id(relative)
    processed_name = f"processed-{item_id}.png"
    thumb_name = f"thumb-{item_id}.jpg"
    processed_path = RESOURCE_DIR / "processed" / processed_name
    thumb_path = RESOURCE_DIR / "thumbnails" / thumb_name
    processed_path.parent.mkdir(parents=True, exist_ok=True)
    thumb_path.parent.mkdir(parents=True, exist_ok=True)
    processed.save(processed_path, "PNG", optimize=True)
    make_thumbnail(processed).save(thumb_path, "JPEG", quality=82, optimize=True)
    meta = {
        "id": item_id,
        "originalImage": relative,
        "processedImage": processed_name,
        "thumbnailImage": thumb_name,
        "sourceHash": file_sha256(path),
        "perceptualHash": perceptual_hash(processed),
        "backgroundRemovalSucceeded": succeeded,
        "segmentationModel": model_name,
        "hangerTrimmed": hanger_trimmed,
        "dateAdded": now_iso(),
    }
    return meta, original, processed


def persist_inventory(items_by_id: dict) -> None:
    items = sorted(items_by_id.values(), key=lambda item: ((item.get("category") or ""), (item.get("name") or "")))
    flag_duplicates(items)
    save_json(INVENTORY_PATH, {
        "version": 1,
        "generatedAt": now_iso(),
        "source": "wardrobeAI/closet",
        "count": len(items),
        "items": items,
    })


def run_parallel_analysis(selected: list[Path], workers: int) -> int:
    from concurrent.futures import ThreadPoolExecutor, as_completed

    state = load_json(STATE_PATH, {"version": 1, "items": {}})
    previous_inventory = load_json(INVENTORY_PATH, {"version": 1, "items": []})
    previous_by_id = {item["id"]: item for item in previous_inventory.get("items", []) if item.get("id")}
    sidecar = load_json(USER_EDITS_PATH, {})
    jobs = []
    already = 0
    for path in selected:
        relative = f"closet/{path.name}"
        digest = file_sha256(path)
        item_id = clothing_id(relative)
        previous = previous_by_id.get(item_id)
        if previous is None:
            print(f"skip {path.name}: no processed record", flush=True)
            continue
        if str(previous.get("analysisSource", "")).startswith("gemini:"):
            already += 1
            continue
        jobs.append((path, relative, digest, item_id, previous))

    progress = CatalogProgress(total=len(selected), completed=already, workers=workers)
    print(
        f"Catalog {len(selected)} photographs. {already} already analyzed. "
        f"{len(jobs)} left. {workers} workers on {GEMINI_MODEL}.",
        flush=True,
    )
    progress._print(None)
    if not jobs:
        print(f"Inventory has {len(previous_by_id)} items. Nothing left to analyze.", flush=True)
        return 0

    def analyze_one(job):
        path, _relative, digest, _item_id, _previous = job
        original = open_oriented(path)
        started = time.monotonic()
        analysis = gemini_analyze(original, original, digest, progress)
        api_seconds = analysis.pop("apiSeconds", None)
        if api_seconds is None:
            api_seconds = time.monotonic() - started
        return analysis, api_seconds

    failures = 0
    with ThreadPoolExecutor(max_workers=max(1, workers)) as pool:
        future_map = {pool.submit(analyze_one, job): job for job in jobs}
        for future in as_completed(future_map):
            path, relative, digest, item_id, previous = future_map[future]
            try:
                analysis, api_seconds = future.result()
                meta = {key: previous.get(key) for key in (
                    "id", "originalImage", "processedImage", "thumbnailImage", "sourceHash",
                    "perceptualHash", "backgroundRemovalSucceeded", "segmentationModel",
                    "hangerTrimmed", "dateAdded",
                )}
                record = apply_preserved_fields(assemble_record(meta, analysis), previous, sidecar.get(item_id))
                with INVENTORY_LOCK:
                    previous_by_id[record["id"]] = record
                    state["items"][relative] = {
                        "id": item_id,
                        "hash": digest,
                        "imageStatus": "ok",
                        "analysisStatus": "ok",
                        "analysisModel": analysis.get("analysisSource", GEMINI_MODEL).split(":", 1)[-1],
                        "updatedAt": now_iso(),
                    }
                    save_json(STATE_PATH, state)
                    persist_inventory(previous_by_id)
                progress.finish(api_seconds, ok=True)
                print(f"saved {path.name}", flush=True)
            except Exception as error:
                failures += 1
                with INVENTORY_LOCK:
                    state["items"][relative] = {
                        "id": item_id,
                        "hash": digest,
                        "imageStatus": "ok",
                        "analysisStatus": "error",
                        "updatedAt": now_iso(),
                    }
                    save_json(STATE_PATH, state)
                progress.finish(None, ok=False)
                print(f"failed {path.name}: {error}", flush=True)

    print(f"Inventory has {len(previous_by_id)} items. Failures this run: {failures}", flush=True)
    return 0 if failures == 0 else 2


def sessions():
    from rembg import new_session

    print("Loading clothing segmentation model", flush=True)
    return new_session("u2net_cloth_seg"), [None]


def main() -> int:
    parser = argparse.ArgumentParser(description="Initialize the wardrobe from closet photographs.")
    parser.add_argument("--limit", type=int, default=0, help="Process only the first N photographs after discovery.")
    parser.add_argument("--images-only", action="store_true", help="Clean images and skip Gemini.")
    parser.add_argument("--analyze-only", action="store_true", help="Run Gemini for items that already have images.")
    parser.add_argument("--retry-failed", action="store_true", help="Retry photographs that previously failed.")
    parser.add_argument("--force", action="store_true", help="Reprocess even when the hash matches.")
    parser.add_argument("--workers", type=int, default=3, help="How many Gemini requests to run at once.")
    parser.add_argument("--model", default="gemini-3.1-flash-lite", help="Gemini model for catalog analysis.")
    args = parser.parse_args()

    images = discover_images()
    print(f"Discovered {len(images)} clothing photographs in wardrobeAI/closet", flush=True)
    write_discovery_manifest(images)
    print(f"Wrote discovery manifest with {len(images)} images before processing", flush=True)
    if not images:
        print("No clothing photographs found.", file=sys.stderr)
        return 1
    if not args.images_only and not (os.environ.get("GEMINI_API_KEY") or os.environ.get("GOOGLE_API_KEY")):
        print("Add GEMINI_API_KEY to .env or wardrobeAI/.env, then run this script again.", file=sys.stderr)
        return 1

    global GEMINI_MODEL
    GEMINI_MODEL = args.model
    selected = images[: args.limit] if args.limit else images
    if args.analyze_only:
        return run_parallel_analysis(selected, max(1, args.workers))
    state = load_json(STATE_PATH, {"version": 1, "items": {}})
    previous_inventory = load_json(INVENTORY_PATH, {"version": 1, "items": []})
    previous_by_id = {item["id"]: item for item in previous_inventory.get("items", []) if item.get("id")}
    sidecar = load_json(USER_EDITS_PATH, {})
    cloth_session = general_session = None
    if not args.analyze_only:
        cloth_session, general_session = sessions()

    processed_records = []
    failures = 0
    for index, path in enumerate(selected, start=1):
        relative = f"closet/{path.name}"
        digest = file_sha256(path)
        prior = state["items"].get(relative, {})
        item_id = prior.get("id") or clothing_id(relative)
        image_done = (
            prior.get("hash") == digest
            and prior.get("imageStatus") == "ok"
            and (RESOURCE_DIR / "processed" / f"processed-{item_id}.png").exists()
        )
        previous = previous_by_id.get(item_id)
        analysis_done = (
            prior.get("analysisStatus") == "ok"
            and prior.get("analysisModel") == GEMINI_MODEL
            and prior.get("hash") == digest
            and previous is not None
            and str(previous.get("analysisSource", "")).startswith("gemini:")
        )
        if image_done and not args.force and not (args.retry_failed and prior.get("imageStatus") == "error"):
            if args.images_only or (analysis_done and not args.retry_failed and not args.force):
                print(f"[{index}/{len(selected)}] skip {path.name}", flush=True)
                if item_id in previous_by_id:
                    processed_records.append(previous_by_id[item_id])
                continue
        print(f"[{index}/{len(selected)}] {path.name}", flush=True)
        try:
            if args.analyze_only:
                if item_id not in previous_by_id:
                    raise RuntimeError("No processed record exists yet.")
                meta = {key: previous_by_id[item_id].get(key) for key in (
                    "id", "originalImage", "processedImage", "thumbnailImage", "sourceHash",
                    "perceptualHash", "backgroundRemovalSucceeded", "segmentationModel",
                    "hangerTrimmed", "dateAdded",
                )}
                original = open_oriented(path)
                processed = Image.open(RESOURCE_DIR / "processed" / meta["processedImage"])
            else:
                meta, original, processed = process_image(path, cloth_session, general_session)
                item_id = meta["id"]
            if args.images_only:
                analysis = blank_attributes()
                analysis_status = "pending"
            else:
                try:
                    analysis = gemini_analyze(original, processed, digest)
                    analysis_status = "ok"
                except Exception as error:
                    failures += 1
                    log_event({"level": "error", "file": path.name, "stage": "analysis", "error": str(error)})
                    print(f"  failed: {error}", flush=True)
                    if previous is not None:
                        processed_records.append(previous)
                    state["items"][relative] = {
                        "id": item_id,
                        "hash": digest,
                        "imageStatus": "ok" if image_done else prior.get("imageStatus", "pending"),
                        "analysisStatus": "error",
                        "analysisModel": prior.get("analysisModel"),
                        "updatedAt": now_iso(),
                    }
                    save_json(STATE_PATH, state)
                    continue
            record = assemble_record(meta, analysis)
            record = apply_preserved_fields(record, previous_by_id.get(item_id), sidecar.get(item_id))
            processed_records.append(record)
            state["items"][relative] = {
                "id": item_id,
                "hash": digest,
                "imageStatus": "ok",
                "analysisStatus": analysis_status,
                "analysisModel": GEMINI_MODEL if analysis_status == "ok" else prior.get("analysisModel"),
                "updatedAt": now_iso(),
            }
            save_json(STATE_PATH, state)
        except Exception as error:
            failures += 1
            state["items"][relative] = {
                "id": item_id,
                "hash": digest,
                "imageStatus": "error",
                "analysisStatus": prior.get("analysisStatus", "pending"),
                "error": str(error),
                "updatedAt": now_iso(),
            }
            save_json(STATE_PATH, state)
            log_event({
                "level": "error",
                "file": path.name,
                "stage": "image",
                "error": str(error),
                "trace": traceback.format_exc(limit=4),
            })
            print(f"  failed: {error}", flush=True)

    merged = dict(previous_by_id)
    for record in processed_records:
        merged[record["id"]] = record
    items = sorted(merged.values(), key=lambda item: ((item.get("category") or ""), (item.get("name") or "")))
    flag_duplicates(items)
    save_json(INVENTORY_PATH, {
        "version": 1,
        "generatedAt": now_iso(),
        "source": "wardrobeAI/closet",
        "count": len(items),
        "items": items,
    })
    print(f"Inventory has {len(items)} items at {INVENTORY_PATH}", flush=True)
    print(f"Failures this run: {failures}", flush=True)
    return 0 if failures == 0 else 2


if __name__ == "__main__":
    raise SystemExit(main())
