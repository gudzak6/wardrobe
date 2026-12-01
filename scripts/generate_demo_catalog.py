#!/usr/bin/env python3
"""Build the bundled demo catalog from closet photos. No network, no invented brands."""

import json
import uuid
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CLOSET = ROOT / "wardrobeAI" / "closet"
OUT = ROOT / "wardrobeAI" / "Resources" / "Demo" / "catalog.json"
NS = uuid.UUID("8c1a0b7e-5d44-4f1a-9a2e-3b6c7d8e9f10")

def uid(key: str) -> str:
    return str(uuid.uuid5(NS, key))

# name, category, subcategory, color, pattern, material, formality, seasons, warmth, tags, wear, brand, secondary, summary
# seasons is a tuple. None material/brand/secondary stays null.
ITEMS = [
    ("Grey trousers", "bottoms", "trousers", "Grey", "solid", None, "smartCasual", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "smart"), 1, None, None, "Grey straight trousers."),
    ("Brown short-sleeve shirt", "tops", "button-down", "Brown", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "A brown short-sleeve button-down."),
    ("White button-down", "tops", "button-down", "White", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "light", ("classic", "office"), 2, None, None, "A white long-sleeve button-down."),
    ("White short-sleeve shirt", "tops", "button-down", "White", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "A white short-sleeve button-down."),
    ("Blue striped button-down", "tops", "button-down", "Blue", "stripe", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, ["White"], "A blue and white striped button-down."),
    ("Light blue oxford shirt", "tops", "button-down", "Light blue", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "light", ("classic", "office"), 4, "H&M", None, "A light blue oxford button-down."),
    ("Olive quarter-zip", "tops", "sweater", "Olive", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "smart"), 1, None, None, "An olive knit quarter-zip."),
    ("Brown polo", "tops", "polo", "Brown", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, None, "A brown short-sleeve polo."),
    ("Charcoal pleated trousers", "bottoms", "trousers", "Charcoal", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 2, None, None, "Charcoal pleated trousers."),
    ("Olive long-sleeve shirt", "tops", "t-shirt", "Olive", "solid", None, "casual", ("spring", "summer", "autumn"), "mild", ("relaxed", "tonal"), 1, None, None, "An olive long-sleeve shirt."),
    ("Light blue polo", "tops", "polo", "Light blue", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 3, "Polo Ralph Lauren", None, "A light blue short-sleeve polo."),
    ("Blue stripe shirt", "tops", "button-down", "Blue", "stripe", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, ["White"], "A blue and white vertical-stripe shirt."),
    ("Brown plaid shirt", "tops", "button-down", "Brown", "plaid", None, "casual", ("autumn", "winter", "spring"), "mild", ("relaxed", "textured"), 0, None, ["White"], "A brown plaid button-down."),
    ("Navy trousers", "bottoms", "trousers", "Navy", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 1, None, None, "Navy straight trousers."),
    ("Blue jeans", "bottoms", "jeans", "Blue", "solid", "Denim", "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 11, None, None, "Mid-blue jeans."),
    ("Grey v-neck sweater", "tops", "sweater", "Grey", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "smart"), 0, None, ["Black"], "A grey v-neck sweater with dark trim."),
    ("Green long-sleeve polo", "tops", "polo", "Green", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "mild", ("classic", "smart"), 0, None, None, "A green long-sleeve polo."),
    ("Olive long-sleeve tee", "tops", "t-shirt", "Olive", "solid", None, "casual", ("spring", "summer", "autumn"), "mild", ("relaxed", "tonal"), 0, None, None, "An olive long-sleeve tee."),
    ("Light blue zip jacket", "outerwear", "jacket", "Light blue", "solid", None, "smartCasual", ("spring", "autumn"), "mild", ("relaxed", "smart"), 0, None, None, "A light blue zip jacket."),
    ("Burgundy sweater", "tops", "sweater", "Burgundy", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "tonal"), 0, None, None, "A burgundy crewneck sweater."),
    ("Black striped sweater", "tops", "sweater", "Black", "stripe", "Knit", "casual", ("autumn", "winter", "spring"), "warm", ("relaxed", "textured"), 0, None, ["White"], "A black sweater with thin white stripes."),
    ("Navy ringer tee", "tops", "t-shirt", "Navy", "solid", None, "casual", ("spring", "summer"), "light", ("relaxed", "weekend"), 1, None, ["White"], "A navy tee with a white ringer collar."),
    ("Grey long-sleeve shirt", "tops", "t-shirt", "Grey", "solid", None, "casual", ("spring", "autumn", "winter"), "mild", ("relaxed", "weekend"), 2, None, None, "A heather grey long-sleeve shirt."),
    ("Black trousers", "bottoms", "trousers", "Black", "solid", None, "smartCasual", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "smart"), 3, None, None, "Black straight trousers."),
    ("Black overshirt", "outerwear", "jacket", "Black", "solid", None, "smartCasual", ("spring", "autumn"), "mild", ("relaxed", "smart"), 0, None, None, "A black overshirt with chest pockets."),
    ("Grey striped polo", "tops", "polo", "Grey", "stripe", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, ["Navy", "Red"], "A grey polo with a navy and red chest stripe."),
    ("Black long-sleeve tee", "tops", "t-shirt", "Black", "solid", None, "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 2, None, None, "A black long-sleeve tee."),
    ("Olive sweater", "tops", "sweater", "Olive", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "smart"), 1, None, None, "An olive crewneck sweater."),
    ("Grey patterned shirt", "tops", "button-down", "Grey", "check", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, ["White"], "A grey micro-pattern button-down."),
    ("Tan jacket", "outerwear", "jacket", "Tan", "solid", None, "smartCasual", ("spring", "autumn"), "mild", ("classic", "smart"), 1, None, None, "A tan zip jacket."),
    ("Burgundy patterned shirt", "tops", "button-down", "Burgundy", "check", None, "smartCasual", ("autumn", "winter", "spring"), "mild", ("classic", "smart"), 0, None, None, "A burgundy patterned button-down."),
    ("White trousers", "bottoms", "trousers", "White", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "White trousers."),
    ("Light blue jeans", "bottoms", "jeans", "Light blue", "solid", "Denim", "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 4, None, None, "Light blue jeans."),
    ("Teal sweater", "tops", "sweater", "Teal", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "tonal"), 0, None, None, "A teal crewneck sweater."),
    ("White pants", "bottoms", "trousers", "White", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "White straight pants."),
    ("Pale blue jeans", "bottoms", "jeans", "Light blue", "solid", "Denim", "casual", ("spring", "summer"), "mild", ("relaxed", "weekend"), 1, None, None, "A pale wash of blue jeans."),
    ("Brown knit sweater", "tops", "sweater", "Brown", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "textured"), 2, None, None, "A brown crewneck knit."),
    ("Charcoal wide trousers", "bottoms", "trousers", "Charcoal", "solid", None, "smartCasual", ("autumn", "winter", "spring"), "mild", ("classic", "smart"), 0, None, None, "Charcoal wide-leg trousers."),
    ("Black zip jacket", "outerwear", "jacket", "Black", "solid", None, "smartCasual", ("spring", "autumn", "winter"), "mild", ("classic", "smart"), 1, None, None, "A black zip jacket."),
    ("Green striped long-sleeve", "tops", "t-shirt", "Green", "stripe", None, "casual", ("spring", "summer", "autumn"), "mild", ("relaxed", "weekend"), 0, None, ["Navy", "Yellow"], "A green long-sleeve shirt with narrow stripes."),
    ("Cream knit sweater", "tops", "sweater", "Cream", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "classic"), 3, None, None, "A cream crewneck knit."),
    ("Ivory sweater", "tops", "sweater", "Ivory", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "classic"), 0, None, None, "An ivory crewneck sweater."),
    ("Black short-sleeve knit", "tops", "sweater", "Black", "solid", "Knit", "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, None, "A black short-sleeve knit button-up."),
    ("Olive trousers", "bottoms", "trousers", "Olive", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "mild", ("tonal", "smart"), 1, None, None, "Olive trousers."),
    ("Medium blue jeans", "bottoms", "jeans", "Blue", "solid", "Denim", "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 3, None, None, "Medium-blue jeans."),
    ("Brown short-sleeve polo", "tops", "polo", "Brown", "solid", None, "smartCasual", ("spring", "summer"), "light", ("classic", "smart"), 0, None, None, "A brown short-sleeve polo with an open collar."),
    ("Grey textured coat", "outerwear", "coat", "Grey", "solid", None, "elevated", ("autumn", "winter"), "heavy", ("textured", "classic"), 0, None, None, "A grey textured wrap coat."),
    ("Black polo", "tops", "polo", "Black", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 2, "Calvin Klein", None, "A black short-sleeve polo."),
    ("Light grey jeans", "bottoms", "jeans", "Grey", "solid", "Denim", "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 1, None, None, "Light grey jeans."),
    ("Brown crewneck sweater", "tops", "sweater", "Brown", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("tonal", "classic"), 0, None, None, "A brown crewneck sweater."),
    ("Black knit polo", "tops", "polo", "Black", "solid", "Knit", "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, None, "A black short-sleeve knit polo."),
    ("Plaid flannel shirt", "tops", "button-down", "Multi", "plaid", None, "casual", ("autumn", "winter"), "mild", ("relaxed", "textured"), 1, None, ["Red", "Green", "Blue"], "A multicolor plaid flannel."),
    ("Brown blazer", "outerwear", "blazer", "Brown", "solid", None, "office", ("autumn", "winter", "spring"), "mild", ("classic", "office"), 0, None, None, "A brown blazer."),
    ("Grey jeans", "bottoms", "jeans", "Grey", "solid", "Denim", "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 2, None, None, "Grey jeans."),
    ("Navy casual trousers", "bottoms", "trousers", "Navy", "solid", None, "smartCasual", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "smart"), 1, None, None, "Navy casual trousers."),
    ("Brown corduroy jacket", "outerwear", "jacket", "Brown", "solid", "Corduroy", "smartCasual", ("autumn", "winter", "spring"), "warm", ("textured", "smart"), 2, None, None, "A brown corduroy jacket."),
    ("Navy cable-knit sweater", "tops", "sweater", "Navy", "solid", "Knit", "smartCasual", ("autumn", "winter"), "warm", ("classic", "textured"), 1, None, None, "A navy cable-knit sweater."),
    ("Grey half-zip", "tops", "sweater", "Grey", "solid", "Knit", "casual", ("autumn", "winter", "spring"), "warm", ("relaxed", "weekend"), 2, "The North Face", None, "A grey half-zip fleece."),
    ("Navy tailored trousers", "bottoms", "trousers", "Navy", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 1, None, None, "Navy tailored trousers."),
    ("Black straight trousers", "bottoms", "trousers", "Black", "solid", None, "smartCasual", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "smart"), 4, None, None, "Black straight trousers."),
    ("Grey cardigan", "tops", "sweater", "Grey", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "smart"), 0, None, None, "A grey button cardigan."),
    ("Cream cable-knit sweater", "tops", "sweater", "Cream", "solid", "Knit", "smartCasual", ("autumn", "winter"), "warm", ("tonal", "textured"), 1, None, None, "A cream cable-knit sweater."),
    ("Pale yellow shirt", "tops", "button-down", "Yellow", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "A pale yellow button-down."),
    ("Brown short-sleeve button-down", "tops", "button-down", "Brown", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "A brown short-sleeve button-down."),
    ("Navy plaid trousers", "bottoms", "trousers", "Navy", "plaid", None, "smartCasual", ("autumn", "winter", "spring"), "mild", ("classic", "textured"), 0, None, None, "Navy plaid trousers."),
    ("Navy striped polo", "tops", "polo", "Navy", "stripe", None, "smartCasual", ("spring", "summer"), "light", ("classic", "smart"), 1, None, ["White"], "A navy polo with white stripes."),
    ("White T-shirt", "tops", "t-shirt", "White", "solid", None, "casual", ("spring", "summer"), "light", ("relaxed", "weekend"), 8, None, None, "A plain white short-sleeve T-shirt."),
    ("Burgundy long-sleeve", "tops", "t-shirt", "Burgundy", "solid", None, "casual", ("spring", "autumn", "winter"), "mild", ("relaxed", "tonal"), 0, None, None, "A burgundy long-sleeve shirt."),
    ("Grey quarter-zip", "tops", "sweater", "Grey", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "smart"), 1, None, None, "A grey quarter-zip sweater."),
    ("Black long-sleeve shirt", "tops", "t-shirt", "Black", "solid", None, "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 1, None, None, "A black long-sleeve shirt."),
    ("Brown T-shirt", "tops", "t-shirt", "Brown", "solid", None, "casual", ("spring", "summer"), "light", ("relaxed", "weekend"), 2, "Uniqlo", None, "A brown short-sleeve T-shirt."),
    ("Navy polo", "tops", "polo", "Navy", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 3, None, None, "A navy short-sleeve polo."),
    ("Blue check shirt", "tops", "button-down", "Blue", "check", None, "smartCasual", ("spring", "summer", "autumn"), "light", ("classic", "smart"), 0, None, ["White"], "A blue check button-down."),
    ("Taupe short-sleeve shirt", "tops", "button-down", "Taupe", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "A taupe short-sleeve button-down."),
    ("Beige chinos", "bottoms", "chinos", "Beige", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "mild", ("classic", "smart"), 6, None, None, "Beige chinos."),
    ("Blue oxford shirt", "tops", "button-down", "Blue", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "light", ("classic", "office"), 2, None, None, "A blue oxford button-down."),
    ("Black long-sleeve crew", "tops", "t-shirt", "Black", "solid", None, "casual", ("spring", "summer", "autumn", "winter"), "mild", ("relaxed", "weekend"), 1, "Van Heusen", None, "A black long-sleeve crewneck."),
    ("Olive henley", "tops", "henley", "Olive", "solid", None, "casual", ("spring", "summer", "autumn"), "mild", ("relaxed", "tonal"), 1, None, None, "An olive henley."),
    ("Light blue striped shirt", "tops", "button-down", "Light blue", "stripe", None, "smartCasual", ("spring", "summer"), "light", ("classic", "smart"), 0, None, ["White"], "A light blue and white striped shirt."),
    ("Navy flag sweater", "tops", "sweater", "Navy", "graphic", "Knit", "casual", ("autumn", "winter", "spring"), "warm", ("relaxed", "weekend"), 0, None, ["Red", "White"], "A navy sweater with a flag graphic."),
    ("Light grey trousers", "bottoms", "trousers", "Grey", "solid", None, "smartCasual", ("spring", "summer"), "light", ("relaxed", "smart"), 0, None, None, "Light grey trousers."),
    ("Charcoal trousers", "bottoms", "trousers", "Charcoal", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 2, None, None, "Charcoal trousers."),
    ("Black blazer", "outerwear", "blazer", "Black", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 1, None, None, "A black blazer."),
    ("Brown trousers", "bottoms", "trousers", "Brown", "solid", None, "smartCasual", ("autumn", "winter", "spring"), "mild", ("tonal", "smart"), 0, None, None, "Brown trousers."),
    ("Green rugby polo", "tops", "polo", "Green", "solid", None, "smartCasual", ("spring", "summer", "autumn"), "mild", ("classic", "smart"), 2, None, ["White"], "A green long-sleeve rugby polo with a white collar."),
    ("Green striped tee", "tops", "t-shirt", "Green", "stripe", None, "casual", ("spring", "summer"), "light", ("relaxed", "weekend"), 0, None, ["White"], "A green and white striped tee."),
    ("Charcoal cardigan", "tops", "sweater", "Charcoal", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "smart"), 0, None, None, "A charcoal open cardigan."),
    ("Beige overcoat", "outerwear", "coat", "Beige", "solid", None, "elevated", ("autumn", "winter", "spring"), "heavy", ("tonal", "classic"), 1, None, None, "A beige overcoat."),
    ("Grey patterned trousers", "bottoms", "trousers", "Grey", "check", None, "smartCasual", ("spring", "summer", "autumn"), "mild", ("classic", "textured"), 0, None, None, "Grey micro-check trousers."),
    ("Brown button-down", "tops", "button-down", "Brown", "solid", None, "smartCasual", ("autumn", "winter", "spring"), "mild", ("tonal", "smart"), 0, None, None, "A brown long-sleeve button-down."),
    ("Brown shearling-collar jacket", "outerwear", "jacket", "Brown", "solid", None, "smartCasual", ("autumn", "winter"), "warm", ("textured", "smart"), 0, None, ["Cream"], "A brown jacket with a shearling collar."),
    ("Blue pinstripe shirt", "tops", "button-down", "Blue", "stripe", None, "office", ("spring", "summer", "autumn", "winter"), "light", ("classic", "office"), 0, None, ["White"], "A blue pinstripe button-down."),
    ("Blue knit sweater", "tops", "sweater", "Blue", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "tonal"), 0, None, None, "A blue crewneck knit."),
    ("Navy sweater", "tops", "sweater", "Navy", "solid", "Knit", "smartCasual", ("autumn", "winter", "spring"), "warm", ("classic", "tonal"), 1, None, None, "A navy crewneck sweater."),
    ("Cream jacket", "outerwear", "jacket", "Cream", "solid", None, "smartCasual", ("spring", "autumn"), "mild", ("tonal", "smart"), 2, None, None, "A cream zip jacket."),
    ("Navy blazer", "outerwear", "blazer", "Navy", "solid", None, "office", ("spring", "summer", "autumn", "winter"), "mild", ("classic", "office"), 2, None, None, "A navy blazer."),
    ("Grey sweatshirt", "tops", "sweatshirt", "Grey", "graphic", None, "casual", ("spring", "autumn", "winter"), "mild", ("relaxed", "weekend"), 5, "Columbia", None, "A grey sweatshirt with a chest graphic."),
    ("Light blue denim shirt", "tops", "button-down", "Light blue", "solid", "Denim", "smartCasual", ("spring", "summer", "autumn"), "mild", ("relaxed", "smart"), 1, None, None, "A light blue denim button-down."),
]

assert len(ITEMS) == 98, len(ITEMS)

def main() -> None:
    files = sorted(p.name for p in CLOSET.iterdir() if p.suffix.lower() in {".jpg", ".jpeg"})
    if len(files) != len(ITEMS):
        raise SystemExit(f"Expected {len(ITEMS)} photos, found {len(files)}")

    items = []
    for index, (row, filename) in enumerate(zip(ITEMS, files)):
        (name, category, subcategory, color, pattern, material, formality, seasons, warmth, tags, wear, brand, secondary, summary) = row
        items.append({
            "id": uid(f"item:{filename}"),
            "name": name,
            "category": category,
            "subcategory": subcategory,
            "brand": brand,
            "primaryColor": color,
            "secondaryColors": secondary or [],
            "pattern": pattern,
            "material": material,
            "fit": None,
            "styleTags": list(tags),
            "formality": formality,
            "seasons": list(seasons),
            "warmth": warmth,
            "summary": summary,
            "imageFilename": filename,
            "wearCount": wear,
            "sortIndex": index,
        })

    by_index = {i: items[i]["id"] for i in range(len(items))}

    def piece(item_index: int, role: str, order: int, outfit_key: str) -> dict:
        return {
            "id": uid(f"piece:{outfit_key}:{role}:{item_index}"),
            "itemID": by_index[item_index],
            "role": role,
            "order": order,
        }

    outfits = [
        {
            "id": uid("outfit:saturday"),
            "name": "Saturday, simplified",
            "occasion": "weekend",
            "style": "Relaxed",
            "explanation": "The white T-shirt and mid-blue jeans stay in a simple contrast. The shirt has no pattern, so the denim is the only texture.",
            "layering": "No extra layer. The T-shirt is the whole top.",
            "adjustments": "Footwear is not in this wardrobe yet.",
            "pieces": [piece(66, "top", 0, "saturday"), piece(14, "bottom", 1, "saturday")],
        },
        {
            "id": uid("outfit:rugby"),
            "name": "Green rugby, black trousers",
            "occasion": "everyday",
            "style": "Tonal",
            "explanation": "The green rugby shirt uses a white collar to separate it from the black trousers. One strong color sits on a neutral base.",
            "layering": "Wear the rugby on its own. A jacket is optional, not required.",
            "adjustments": "Footwear is not in this wardrobe yet.",
            "pieces": [piece(84, "top", 0, "rugby"), piece(59, "bottom", 1, "rugby")],
        },
        {
            "id": uid("outfit:office"),
            "name": "Navy blazer, light blue",
            "occasion": "office",
            "style": "Tailored",
            "explanation": "The light blue oxford sits cleanly under the navy blazer, and the charcoal pleated trousers hold the formality at an office level. Tuck the shirt so the pleat line stays visible.",
            "layering": "Blazer over the oxford. No extra midlayer.",
            "adjustments": "Footwear is not in this wardrobe yet. A dark or brown shoe would hold this formality.",
            "pieces": [piece(95, "outerwear", 0, "office"), piece(5, "top", 1, "office"), piece(8, "bottom", 2, "office")],
        },
        {
            "id": uid("outfit:cream"),
            "name": "Cream and beige",
            "occasion": "dinner",
            "style": "Tonal",
            "explanation": "The cream knit and beige chinos share a warm neutral range. The beige overcoat lengthens the line without introducing a new color.",
            "layering": "Overcoat over the knit. Leave the coat open.",
            "adjustments": "Footwear is not in this wardrobe yet.",
            "pieces": [piece(87, "outerwear", 0, "cream"), piece(40, "top", 1, "cream"), piece(74, "bottom", 2, "cream")],
        },
        {
            "id": uid("outfit:weekend-layer"),
            "name": "Cream jacket, grey sweatshirt",
            "occasion": "weekend",
            "style": "Layered",
            "explanation": "The grey sweatshirt keeps the cream jacket from feeling formal. Light blue jeans bring the outfit back to a weekend register.",
            "layering": "Jacket over the sweatshirt. No second knit.",
            "adjustments": "Footwear is not in this wardrobe yet.",
            "pieces": [piece(94, "outerwear", 0, "weekend-layer"), piece(96, "top", 1, "weekend-layer"), piece(32, "bottom", 2, "weekend-layer")],
        },
        {
            "id": uid("outfit:corduroy"),
            "name": "Brown corduroy",
            "occasion": "smartCasual",
            "style": "Textured",
            "explanation": "The brown knit and the corduroy jacket repeat a warm brown at two textures. Beige chinos open the combination so the jacket does not dominate.",
            "layering": "Jacket over the sweater. The sweater is the only midlayer.",
            "adjustments": "Footwear is not in this wardrobe yet.",
            "pieces": [piece(55, "outerwear", 0, "corduroy"), piece(36, "top", 1, "corduroy"), piece(74, "bottom", 2, "corduroy")],
        },
    ]

    item_ids = {item["id"] for item in items}
    for outfit in outfits:
        for piece_row in outfit["pieces"]:
            if piece_row["itemID"] not in item_ids:
                raise SystemExit(f"Missing item for {outfit['name']}")

    OUT.parent.mkdir(parents=True, exist_ok=True)
    payload = {"items": items, "outfits": outfits}
    OUT.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
    print(f"Wrote {len(items)} items and {len(outfits)} outfits to {OUT}")

if __name__ == "__main__":
    main()
