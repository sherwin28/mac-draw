#!/usr/bin/env python3
"""
Generates the MacDraw app icon.

Design: a rounded-square macOS-style app tile with a blue gradient, a
white annotation stroke drawn across it, and a pen nib. Rendered at
1024x1024 then downsampled for each size in the .iconset.

The icon is drawn at 4x supersampling and downsampled with LANCZOS so
the curves stay clean at small sizes.
"""
import os
import sys
import math
import subprocess

from PIL import Image, ImageDraw, ImageFilter

OUT_DIR = sys.argv[1] if len(sys.argv) > 1 else "Resources"
ICONSET = os.path.join(OUT_DIR, "AppIcon.iconset")
os.makedirs(ICONSET, exist_ok=True)

# Canvas is rendered at 4x for clean edges.
BASE = 1024
SS = 4
S = BASE * SS


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def vertical_gradient(size, top, bottom):
    """Create a vertical gradient image."""
    grad = Image.new("RGB", (1, size))
    pixels = grad.load()
    for y in range(size):
        pixels[0, y] = lerp(top, bottom, y / max(1, size - 1))
    return grad.resize((size, size), Image.BILINEAR)


def rounded_mask(size, radius):
    """Anti-aliased rounded-rect mask."""
    mask = Image.new("L", (size * 4, size * 4), 0)
    d = ImageDraw.Draw(mask)
    d.rounded_rectangle(
        (0, 0, size * 4 - 1, size * 4 - 1),
        radius=radius * 4,
        fill=255,
    )
    return mask.resize((size, size), Image.LANCZOS)


def main():
    # --- Base tile ---
    tile = Image.new("RGBA", (S, S), (0, 0, 0, 0))

    # macOS icons inset the art with some margin.
    inset = int(S * 0.094)
    tile_size = S - inset * 2
    corner = int(tile_size * 0.2237)  # macOS squircle-ish radius

    grad = vertical_gradient(tile_size, (86, 141, 255), (36, 74, 190)).convert("RGBA")

    # Subtle inner highlight along the top edge for depth.
    highlight = Image.new("RGBA", (tile_size, tile_size), (0, 0, 0, 0))
    hd = ImageDraw.Draw(highlight)
    hd.ellipse(
        (-tile_size * 0.5, -tile_size * 1.25, tile_size * 1.5, tile_size * 0.75),
        fill=(255, 255, 255, 40),
    )
    highlight = highlight.filter(ImageFilter.GaussianBlur(tile_size * 0.06))
    grad = Image.alpha_composite(grad, highlight)

    mask = rounded_mask(tile_size, corner)
    tile.paste(grad, (inset, inset), mask)

    # --- Annotation stroke ---
    # A hand-drawn-looking wave crossing the tile, echoing the app's purpose.
    stroke_layer = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    sd = ImageDraw.Draw(stroke_layer)

    def wave_points():
        pts = []
        x0 = S * 0.22
        x1 = S * 0.78
        y_mid = S * 0.60
        amp = S * 0.085
        steps = 160
        for i in range(steps + 1):
            t = i / steps
            x = x0 + (x1 - x0) * t
            # Two blended sine waves give an organic, non-mechanical curve.
            y = (
                y_mid
                - amp * math.sin(t * math.pi * 2.1)
                - amp * 0.35 * math.sin(t * math.pi * 4.3 + 0.6)
            )
            pts.append((x, y))
        return pts

    pts = wave_points()

    # Soft shadow under the stroke.
    shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(shadow).line(pts, fill=(14, 36, 96, 70), width=int(S * 0.078), joint="curve")
    shadow = shadow.filter(ImageFilter.GaussianBlur(S * 0.018))
    tile = Image.alpha_composite(tile, shadow)

    # The stroke itself, tapering from thick to thin.
    width = int(S * 0.062)
    for i in range(len(pts) - 1):
        t = i / (len(pts) - 1)
        # Taper: thick at the start, thin at the end. Keep a decent floor so
        # the stroke still reads as a pen line rather than a hair.
        w = max(int(width * (1.0 - 0.40 * t)), int(S * 0.026))
        sd.line([pts[i], pts[i + 1]], fill=(255, 255, 255, 255), width=w)
        # Round the leading edge.
        r = w / 2
        sd.ellipse(
            (pts[i][0] - r, pts[i][1] - r, pts[i][0] + r, pts[i][1] + r),
            fill=(255, 255, 255, 255),
        )

    tile = Image.alpha_composite(tile, stroke_layer)

    # --- Pen nib ---
    # A classic fountain-pen nib shape at the stroke's end.
    nib = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    nd = ImageDraw.Draw(nib)

    tip_x, tip_y = pts[-1]
    nib_len = S * 0.30
    nib_w = S * 0.115

    # Nib body (a tapered quad, wider at the top).
    body = [
        (tip_x, tip_y),
        (tip_x - nib_w * 0.5, tip_y - nib_len * 0.55),
        (tip_x - nib_w * 0.42, tip_y - nib_len),
        (tip_x + nib_w * 0.42, tip_y - nib_len),
        (tip_x + nib_w * 0.5, tip_y - nib_len * 0.55),
    ]
    nd.polygon(body, fill=(245, 247, 252, 255))

    # Nib slit down the middle.
    nd.line(
        [(tip_x, tip_y), (tip_x, tip_y - nib_len * 0.72)],
        fill=(120, 140, 190, 255),
        width=max(int(S * 0.012), 2),
    )

    # Breather hole.
    hole_r = S * 0.022
    hole_y = tip_y - nib_len * 0.60
    nd.ellipse(
        (tip_x - hole_r, hole_y - hole_r, tip_x + hole_r, hole_y + hole_r),
        fill=(120, 140, 190, 255),
    )

    # Highlight along one edge of the nib for dimension.
    nd.line(
        [(tip_x - nib_w * 0.40, tip_y - nib_len * 0.92), (tip_x - nib_w * 0.44, tip_y - nib_len * 0.58)],
        fill=(255, 255, 255, 230),
        width=max(int(S * 0.012), 2),
    )

    # Drop shadow beneath the nib. The silhouette is blurred and offset
    # rather than copied, which avoids a hard-edged shadow leaking out
    # from under the nib's right side.
    nib_shadow = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(nib_shadow).polygon(
        [(x + S * 0.006, y + S * 0.010) for (x, y) in body],
        fill=(14, 36, 96, 70),
    )
    nib_shadow = nib_shadow.filter(ImageFilter.GaussianBlur(S * 0.022))
    tile = Image.alpha_composite(tile, nib_shadow)
    tile = Image.alpha_composite(tile, nib)

    # --- Downsample ---
    base = tile.resize((BASE, BASE), Image.LANCZOS)

    sizes = {
        "icon_16x16": 16,
        "icon_16x16@2x": 32,
        "icon_32x32": 32,
        "icon_32x32@2x": 64,
        "icon_128x128": 128,
        "icon_128x128@2x": 256,
        "icon_256x256": 256,
        "icon_256x256@2x": 512,
        "icon_512x512": 512,
        "icon_512x512@2x": 1024,
    }
    for name, size in sizes.items():
        img = base.resize((size, size), Image.LANCZOS)
        img.save(os.path.join(ICONSET, f"{name}.png"))

    # A 1024 master for reference.
    base.save(os.path.join(OUT_DIR, "AppIcon-1024.png"))

    print(f"iconset written to {ICONSET}")


if __name__ == "__main__":
    main()
