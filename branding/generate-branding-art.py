#!/usr/bin/env python3
"""Generate DopeOS branding art from the single leaf master.

Inputs:
    branding/logo-master.png       2048x2048+ leaf silhouette (alpha)
    branding/wallpaper.png         1920x1080 DopeOS wallpaper

Outputs:
    branding/logo.svg              vector-traced leaf mark (light green)
    branding/dopeos-login.png      512x512 SDDM / hyprlock badge
    branding/github-social-preview.png  1280x640 social card
    plus the mirrored copies under assets/ and overlay/dopeos-theme/...

Usage:
    python3 branding/generate-branding-art.py
"""

import math
import subprocess
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
B = ROOT / "branding"
A = ROOT / "assets"
RICE = ROOT / "overlay/dopeos-theme/dopeos-theme/files/rice"
SDDM = ROOT / "overlay/dopeos-theme/dopeos-theme/files/sddm/dopeos-lock"

LEAF = (139, 217, 139)          # bright leaf green, readable on dark and light
LEAF_SOFT = (110, 190, 110)
BADGE = (16, 24, 16, 238)
BADGE_BORDER = (139, 217, 139, 110)
TRACE_SIZE = 512
THRESHOLD = 128.0


def tinted_leaf(size: int, color=LEAF) -> Image.Image:
    """Alpha mask from the master, recolored to `color`, resized to `size`."""
    master = Image.open(B / "logo-master.png").convert("RGBA")
    alpha = master.getchannel("A")
    n = max(master.size)
    if master.size != (n, n):
        sq = Image.new("L", (n, n), 0)
        sq.paste(alpha, ((n - master.width) // 2, (n - master.height) // 2))
        alpha = sq
    alpha = alpha.resize((size, size), Image.Resampling.LANCZOS)
    out = Image.new("RGBA", (size, size), (*color, 0))
    out.putalpha(alpha)
    return out


def marching_squares(alpha: np.ndarray, level: float = THRESHOLD):
    """Extract iso-contours of `alpha` as sub-pixel closed loops."""
    h, w = alpha.shape
    segments = []

    def interp(v0, v1):
        d = v1 - v0
        return (level - v0) / d if abs(d) > 1e-9 else 0.5

    for y in range(h - 1):
        for x in range(w - 1):
            tl = float(alpha[y, x])
            tr = float(alpha[y, x + 1])
            br = float(alpha[y + 1, x + 1])
            bl = float(alpha[y + 1, x])
            idx = (tl >= level) << 3 | (tr >= level) << 2 | (br >= level) << 1 | (bl >= level)
            if idx == 0 or idx == 15:
                continue
            top = (x + interp(tl, tr), float(y))
            right = (float(x + 1), y + interp(tr, br))
            bottom = (x + interp(bl, br), float(y + 1))
            left = (float(x), y + interp(tl, bl))
            if idx in (1, 14):
                segments.append((left, bottom))
            elif idx in (2, 13):
                segments.append((bottom, right))
            elif idx in (3, 12):
                segments.append((left, right))
            elif idx in (4, 11):
                segments.append((top, right))
            elif idx == 5:
                center = (tl + tr + br + bl) / 4.0
                if center >= level:
                    segments.append((top, left))
                    segments.append((bottom, right))
                else:
                    segments.append((top, right))
                    segments.append((bottom, left))
            elif idx in (6, 9):
                segments.append((top, bottom))
            elif idx in (7, 8):
                segments.append((top, left))
            elif idx == 10:
                center = (tl + tr + br + bl) / 4.0
                if center >= level:
                    segments.append((top, right))
                    segments.append((bottom, left))
                else:
                    segments.append((top, left))
                    segments.append((bottom, right))
    return segments


def chain_segments(segments):
    """Join segments into closed loops using quantized endpoint keys."""
    def key(p):
        return (round(p[0] * 1000), round(p[1] * 1000))

    adj = {}
    for a, b in segments:
        ka, kb = key(a), key(b)
        if ka == kb:
            continue
        adj.setdefault(ka, []).append((kb, a, b))
        adj.setdefault(kb, []).append((ka, b, a))

    used = set()
    loops = []
    for start in list(adj):
        for i, (nxt, a, b) in enumerate(adj[start]):
            e = (min(key(a), key(b)), max(key(a), key(b)))
            if e in used:
                continue
            used.add(e)
            pts = [a, b]
            cur = nxt
            while cur != start and cur in adj:
                found = False
                for n2, a2, b2 in adj[cur]:
                    e2 = (min(key(a2), key(b2)), max(key(a2), key(b2)))
                    if e2 in used:
                        continue
                    used.add(e2)
                    pts.append(b2)
                    cur = n2
                    found = True
                    break
                if not found:
                    break
            if cur == start and len(pts) >= 6:
                loops.append(pts[:-1])
    return loops


def rdp(points, eps: float):
    """Ramer-Douglas-Peucker simplification for a closed loop."""
    if len(points) < 4:
        return points
    pts = list(points) + [points[0]]
    keep = [False] * len(pts)
    keep[0] = keep[-1] = True
    stack = [(0, len(pts) - 1)]
    while stack:
        i, j = stack.pop()
        ax, ay = pts[i]
        bx, by = pts[j]
        dx, dy = bx - ax, by - ay
        denom = math.hypot(dx, dy)
        best, best_i = -1.0, None
        for k in range(i + 1, j):
            px, py = pts[k]
            d = abs(dy * px - dx * py + bx * ay - by * ax) / denom if denom > 1e-9 else math.hypot(px - ax, py - ay)
            if d > best:
                best, best_i = d, k
        if best > eps and best_i is not None:
            keep[best_i] = True
            stack.append((i, best_i))
            stack.append((best_i, j))
    return [p for p, k in zip(pts, keep) if k]


def signed_area(pts):
    return 0.5 * sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1]
                     for i in range(len(pts)))


def make_svg(loops, size: int = TRACE_SIZE) -> str:
    paths = []
    for loop in loops:
        area = signed_area(loop)
        if abs(area) < 4.0:
            continue
        simp = rdp(loop, 0.7)
        if len(simp) < 3:
            continue
        d = "M" + " L".join(f"{x:.1f} {y:.1f}" for x, y in simp) + " Z"
        paths.append(d)
    return (
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        f'<svg xmlns="http://www.w3.org/2000/svg" width="512" height="512" viewBox="0 0 {size} {size}">\n'
        f'  <path fill="rgb({LEAF[0]},{LEAF[1]},{LEAF[2]})" fill-rule="evenodd" d="{" ".join(paths)}"/>\n'
        '</svg>\n'
    )


def render_svg(svg_path: Path, out_path: Path, size: int) -> None:
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(out_path), str(svg_path)], check=True)


def generate_svg() -> None:
    alpha = tinted_leaf(TRACE_SIZE).getchannel("A").filter(ImageFilter.GaussianBlur(0.5))
    # Pad with a zero border so contours touching the image edge still close.
    arr = np.pad(np.asarray(alpha, dtype=np.float32), 2, mode="constant")
    loops = [[(x - 2, y - 2) for x, y in loop] for loop in chain_segments(marching_squares(arr))]
    svg = make_svg(loops)
    (B / "logo.svg").write_text(svg, encoding="utf-8")
    (RICE / "wallpapers/dopeos-logo.svg").write_text(svg, encoding="utf-8")
    render_svg(B / "logo.svg", Path("/tmp/opencode/dopeos-logo-check.png"), 512)
    # Compare silhouette overlap against the master to catch broken traces.
    got = np.asarray(Image.open("/tmp/opencode/dopeos-logo-check.png").convert("RGBA").getchannel("A")) > 128
    want = np.asarray(alpha) > 128
    iou = (got & want).sum() / max(1, (got | want).sum())
    print(f"logo.svg: {len(svg)} bytes, {len(loops)} loops, silhouette IoU={iou:.4f}")
    if iou < 0.95:
        raise SystemExit("fail: vector trace does not match leaf master")


def rounded_mask(size: int, radius: int) -> Image.Image:
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return m


def generate_login() -> None:
    size = 512
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    mask = rounded_mask(size, 108)
    badge = Image.new("RGBA", (size, size), BADGE)
    d = ImageDraw.Draw(badge)
    d.rounded_rectangle((2, 2, size - 3, size - 3), radius=108, outline=BADGE_BORDER, width=3)
    img.paste(badge, (0, 0), mask)
    leaf = tinted_leaf(384, LEAF)
    img.alpha_composite(leaf, (64, 64))
    for p in (B / "dopeos-login.png", RICE / "dopeos-login.png"):
        img.save(p, "PNG", optimize=True)
    print("dopeos-login.png: 512x512 badge")


def generate_social() -> None:
    w, h = 1280, 640
    wp = Image.open(B / "wallpaper.png").convert("RGB")
    # Center crop to 2:1
    target_ar = w / h
    sw, sh = wp.size
    if sw / sh > target_ar:
        nw = int(sh * target_ar)
        wp = wp.crop(((sw - nw) // 2, 0, (sw + nw) // 2, sh))
    else:
        nh = int(sw / target_ar)
        wp = wp.crop((0, (sh - nh) // 2, sw, (sh + nh) // 2))
    wp = wp.resize((w, h), Image.Resampling.LANCZOS).convert("RGBA")

    # Subtle left-side scrim so the wordmark pops.
    scrim = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    sd = ImageDraw.Draw(scrim)
    for x in range(w):
        a = int(170 * max(0.0, 1.0 - x / (w * 0.78)) ** 1.4)
        sd.line([(x, 0), (x, h)], fill=(8, 14, 8, a))
    wp.alpha_composite(scrim)

    leaf = tinted_leaf(288, LEAF)
    wp.alpha_composite(leaf, (90, (h - 288) // 2))

    # Pillow here has no FreeType module, so render the wordmark with pycairo
    # (which uses fontconfig and resolves Inter / JetBrains Mono directly).
    import cairo

    tmp = Path("/tmp/opencode/dopeos-social-base.png")
    tmp.parent.mkdir(parents=True, exist_ok=True)
    wp.convert("RGB").save(tmp, "PNG")
    surf = cairo.ImageSurface.create_from_png(str(tmp))
    ctx = cairo.Context(surf)

    def text(x, y, family, size, weight, rgb, label):
        ctx.select_font_face(family, cairo.FONT_SLANT_NORMAL, weight)
        ctx.set_font_size(size)
        ctx.set_source_rgb(*rgb)
        ctx.move_to(x, y)
        ctx.show_text(label)

    text(430, 300, "Inter", 106, cairo.FONT_WEIGHT_BOLD, (0.925, 0.965, 0.925), "DopeOS")
    text(434, 358, "Inter", 30, cairo.FONT_WEIGHT_NORMAL, (0.545, 0.851, 0.545), "Dopamine, not bloat.")
    text(434, 412, "JetBrains Mono", 22, cairo.FONT_WEIGHT_NORMAL, (0.698, 0.769, 0.698),
         "Artix / OpenRC  ·  Hyprland  ·  native Steam")
    surf.write_to_png(str(B / "github-social-preview.png"))
    print("github-social-preview.png: 1280x640")


def main() -> None:
    generate_svg()
    generate_login()
    generate_social()

    # Replace remaining old cobweb copies with leaf art.
    leaf512 = Image.open(B / "dopeos-logo-512.png").convert("RGBA")
    leaf512.save(RICE / "dopeos-logo.png", "PNG", optimize=True)
    for old in (A / "dopeos-cobweb-logo.png", A / "dopeos-cobweb-logo-512.png"):
        if old.exists():
            old.unlink()
            print("removed", old.relative_to(ROOT))



if __name__ == "__main__":
    main()
