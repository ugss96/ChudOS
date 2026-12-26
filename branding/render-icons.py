#!/usr/bin/env python3
"""Render all DopeOS icon sizes from ONE high-resolution master.

Never generate 16/32/48px icons separately — image generators invent mushy
detail at small sizes. Make one simple, bold 1024x1024 (or larger) leaf master,
then downsample it here with Lanczos in integer steps.

Usage:
    # Put your master at branding/logo-master.png (1024x1024+, ideally with alpha)
    python3 branding/render-icons.py

    # Or render from SVG (vector: crispest option, no downscaling at all)
    python3 branding/render-icons.py --master branding/logo.svg

Outputs:
    branding/dopeos-logo-512.png       512x512
    branding/dopeos-logo.png           256x256
    branding/dopeos-icon.ico           16 + 32 + 48 + 256 multi-size ICO
    assets/ and overlay/ copies of the above
"""

import argparse
import subprocess
import sys
import tempfile
from pathlib import Path

from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
BRANDING = ROOT / "branding"
ASSETS = ROOT / "assets"
RICE = ROOT / "overlay/dopeos-theme/dopeos-theme/files/rice"
SYSTEM = ROOT / "overlay/dopeos-theme/dopeos-theme/files/system"


def load_master(path: Path) -> Image.Image:
    if not path.is_file():
        sys.exit(f"fail: master not found: {path}\nput a 1024x1024+ PNG at branding/logo-master.png")
    if path.suffix.lower() == ".svg":
        with tempfile.NamedTemporaryFile(suffix=".png") as tmp:
            subprocess.run(
                ["rsvg-convert", "-w", "1024", "-h", "1024", "-o", tmp.name, str(path)],
                check=True,
            )
            img = Image.open(tmp.name).convert("RGBA")
    else:
        img = Image.open(path).convert("RGBA")
    if min(img.size) < 512:
        sys.exit(f"fail: master is {img.size[0]}x{img.size[1]}; use at least 1024x1024")
    return img


def tint_master(img: Image.Image, hex_color: str) -> Image.Image:
    """Recolor the silhouette while preserving its alpha channel."""
    rgb = tuple(int(hex_color.lstrip("#")[i:i + 2], 16) for i in (0, 2, 4))
    out = Image.new("RGBA", img.size, (*rgb, 0))
    out.putalpha(img.getchannel("A"))
    return out


def resize_stepwise(img: Image.Image, size: int) -> Image.Image:
    """Halve repeatedly with Lanczos; gently sharpen only at <=48px."""
    cur = img
    while cur.width > size * 2 or cur.height > size * 2:
        nw = max(size, cur.width // 2)
        nh = max(size, cur.height // 2)
        cur = cur.resize((nw, nh), Image.Resampling.LANCZOS)
    out = cur.resize((size, size), Image.Resampling.LANCZOS)
    if size <= 48:
        out = out.filter(ImageFilter.UnsharpMask(radius=0.6, percent=90, threshold=2))
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--master", type=Path, default=BRANDING / "logo-master.png")
    ap.add_argument("--ico-sizes", type=int, nargs="+", default=[16, 24, 32, 48, 64, 128, 256])
    ap.add_argument("--tint", default="8bd98b", help="hex tint for the leaf silhouette, or 'none'")
    args = ap.parse_args()

    master = load_master(args.master)
    if args.tint.lower() != "none":
        master = tint_master(master, args.tint)
    print(f"master: {args.master} ({master.width}x{master.height}), tint={args.tint}")

    png512 = resize_stepwise(master, 512)
    png256 = resize_stepwise(master, 256)

    targets_512 = [
        BRANDING / "dopeos-logo-512.png",
        ASSETS / "dopeos-logo-512.png",
        RICE / "fastfetch/dopeos-logo.png",
    ]
    targets_256 = [
        BRANDING / "dopeos-logo.png",
        ASSETS / "dopeos-logo.png",
        SYSTEM / "dopeos-logo.png",
    ]
    for p in targets_512:
        p.parent.mkdir(parents=True, exist_ok=True)
        png512.save(p, "PNG", optimize=True)
    for p in targets_256:
        p.parent.mkdir(parents=True, exist_ok=True)
        png256.save(p, "PNG", optimize=True)

    ico_images = [resize_stepwise(master, s) for s in sorted(args.ico_sizes)]
    # Pillow's ICO writer caps sizes at min(256, base.width), so save from the
    # largest frame with the smaller pre-rendered frames in append_images.
    base = max(ico_images, key=lambda im: im.width)
    for p in (BRANDING / "dopeos-icon.ico", ASSETS / "dopeos-icon.ico"):
        base.save(
            p, "ICO", sizes=[(im.width, im.height) for im in ico_images],
            append_images=[im for im in ico_images if im is not base], optimize=True,
        )

    print("wrote 512/256 PNGs and multi-size ICO:", ", ".join(f"{s}x{s}" for s in sorted(args.ico_sizes)))


if __name__ == "__main__":
    main()
