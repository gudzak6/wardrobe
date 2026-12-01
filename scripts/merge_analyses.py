#!/usr/bin/env python3
"""Merge visual analysis files into wardrobe_inventory.json without new IDs."""

import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / "wardrobeAI" / "Resources" / "Wardrobe" / "wardrobe_inventory.json"
ANALYSES = ROOT / "data" / "analyses"

FIELDS = [
    "name", "brand", "category", "subcategory", "size", "fit", "primaryColor",
    "secondaryColors", "colorFamily", "colorHex", "pattern", "texture", "material",
    "sleeveLength", "collarType", "neckline", "silhouette", "visibleBranding",
    "styleClassifications", "formality", "seasons", "warmth", "layeringRole",
    "occasions", "compatibleColors", "stylingDescription", "inferredFields",
    "analysisConfidence", "reviewReasons",
]


def main() -> None:
    inventory = json.loads(INVENTORY.read_text(encoding="utf-8"))
    by_file = {}
    for path in sorted(ANALYSES.glob("batch*.json")):
        payload = json.loads(path.read_text(encoding="utf-8"))
        rows = payload["items"] if isinstance(payload, dict) else payload
        for row in rows:
            by_file[row["filename"]] = row
    updated = 0
    for item in inventory["items"]:
        filename = Path(item["originalImage"]).name
        row = by_file.get(filename)
        if not row:
            continue
        edited = set(item.get("userEditedFields") or [])
        for field in FIELDS:
            if field in edited or field not in row:
                continue
            item[field] = row[field]
        reasons = list(item.get("reviewReasons") or [])
        reasons = [reason for reason in reasons if reason != "Analysis has not been run."]
        for reason in row.get("reviewReasons") or []:
            if reason not in reasons:
                reasons.append(reason)
        if not item.get("backgroundRemovalSucceeded", True):
            note = "Background removal was unsuccessful. The original photograph was kept."
            if note not in reasons:
                reasons.append(note)
        item["reviewReasons"] = reasons
        item["reviewStatus"] = "needsReview" if reasons else "clear"
        item["analysisSource"] = "Photograph review. Gemini was not called because no API key was set."
        updated += 1
    inventory["count"] = len(inventory["items"])
    INVENTORY.write_text(json.dumps(inventory, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"Updated {updated} of {len(inventory['items'])} items from {len(by_file)} analyses")


if __name__ == "__main__":
    main()
