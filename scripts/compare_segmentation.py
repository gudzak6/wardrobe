#!/usr/bin/env python3
"""Compare clothing cutouts on a few photographs. Not part of the app bundle."""

from pathlib import Path

from PIL import Image, ImageOps
from rembg import new_session, remove

ROOT = Path(__file__).resolve().parents[1]
FILES = [
    ROOT / "wardrobeAI/closet/0DCCC526-68D8-45D9-B893-87FA6B494DBD_1_201_a.jpeg",
    ROOT / "wardrobeAI/closet/3A951C4C-507C-4E86-939A-E9060A04A8A3_1_201_a.jpeg",
    ROOT / "wardrobeAI/closet/6E1CB8EF-E319-4B10-B35F-079E4B1D5A1A_1_201_a.jpeg",
]
OUT = ROOT / "data" / "model_compare"


def prep(path: Path) -> Image.Image:
    image = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
    image.thumbnail((1200, 1200), Image.Resampling.LANCZOS)
    return image


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    print("loading u2net_cloth_seg", flush=True)
    cloth = new_session("u2net_cloth_seg")
    print("loading isnet-general-use", flush=True)
    general = new_session("isnet-general-use")
    for path in FILES:
        image = prep(path)
        stem = path.stem[:8]
        print(f"cloth {stem}", flush=True)
        cloth_cut = remove(image, session=cloth, cloth_category="attire", decontaminate=True)
        cloth_cut.save(OUT / f"{stem}_cloth.png")
        print(f"isnet {stem}", flush=True)
        general_cut = remove(image, session=general, decontaminate=True)
        general_cut.save(OUT / f"{stem}_isnet.png")
        print(f"saved {stem}", flush=True)
    print("done", flush=True)


if __name__ == "__main__":
    main()
