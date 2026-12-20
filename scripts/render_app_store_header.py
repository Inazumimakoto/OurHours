#!/usr/bin/env python3
"""Render OurHours App Store Product Page Header candidates programmatically.

Uses the exact soap-bubble engine (bubble_sprite, BubbleParticle, color_ramp, glow)
from render_app_store_screenshots.py paired with crisp 2x-supersampled flat-geometric
pastel memory vignettes styled after ScreenshotDemo.swift.
"""

from __future__ import annotations

import argparse
import math
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageColor, ImageDraw, ImageFilter

SCRIPTS_DIR = Path(__file__).resolve().parent
if str(SCRIPTS_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPTS_DIR))

from render_app_store_screenshots import (  # noqa: E402
    BICUBIC,
    LANCZOS,
    bubble_sprite,
    bubbles,
    color_ramp,
    glow,
    vertical_ramp,
)

HEADER_WIDTH = 3840
HEADER_HEIGHT = 1646
HEADER_SIZE = (HEADER_WIDTH, HEADER_HEIGHT)
VECTOR_SCALE = 2
DEFAULT_OUT_DIR = Path(__file__).resolve().parents[1] / "AppStoreAssets/header_candidates"


def horizontal_ramp(size: tuple[int, int], stops: tuple[tuple[float, str | tuple[int, ...]], ...]) -> Image.Image:
    rgb_stops = tuple(
        (pos, ImageColor.getrgb(color) if isinstance(color, str) else color)
        for pos, color in stops
    )
    row = Image.new("RGBA", (size[0], 1))
    row.putdata([(*rgb[:3], rgb[3] if len(rgb) == 4 else 255) for rgb in color_ramp(rgb_stops, size[0])])
    return row.resize(size, Image.Resampling.NEAREST)


def smooth_circle_mask(diameter: int, inner_r: float = 0.92, outer_r: float = 0.975) -> Image.Image:
    """Create a smooth radial alpha mask in L mode."""
    mask = Image.new("L", (diameter, diameter), 0)
    px = mask.load()
    c = (diameter - 1) / 2.0
    r = diameter / 2.0
    r_in = inner_r * r
    r_out = outer_r * r
    span = max(1e-6, r_out - r_in)
    for y in range(diameter):
        dy = y - c
        for x in range(diameter):
            d = math.hypot(x - c, dy)
            if d <= r_in:
                px[x, y] = 255
            elif d < r_out:
                t = (r_out - d) / span
                # Smoothstep
                px[x, y] = round(255 * (t * t * (3 - 2 * t)))
    return mask


def apply_bubble_lens_finish(scene_img: Image.Image) -> Image.Image:
    """Give a flat square memory scene soft spherical specular depth inside the bubble."""
    d = scene_img.width
    canvas = scene_img.convert("RGBA")

    # Gentle upper-left atmospheric specular veil + warm center lift
    veil = Image.new("RGBA", (d, d), (255, 255, 255, 0))
    glow(veil, (round(d * 0.34), round(d * 0.28)), (round(d * 0.72), round(d * 0.62)), "#FFFFFF", 62)
    glow(veil, (round(d * 0.54), round(d * 0.56)), (round(d * 0.90), round(d * 0.84)), "#FFF7EE", 28)
    canvas.alpha_composite(veil)

    # Slight soft pastel edge haze inside the soap rim so it sits inside the glass film
    rim_veil = Image.new("RGBA", (d, d), (255, 248, 244, 0))
    px = rim_veil.load()
    c = (d - 1) / 2.0
    r = d / 2.0
    for y in range(d):
        dy = (y - c) / r
        for x in range(d):
            dist = math.hypot((x - c) / r, dy)
            if dist > 0.62:
                t = min(1.0, (dist - 0.62) / 0.38)
                alpha = round(92 * (t * t))
                px[x, y] = (255, 246, 252, alpha)
    canvas.alpha_composite(rim_veil)

    # Mask into clean circle tucked neatly inside the iridescent rainbow rim
    circle_alpha = smooth_circle_mask(d, inner_r=0.875, outer_r=0.938)
    orig_alpha = canvas.getchannel("A")
    combined_alpha = ImageChops.multiply(orig_alpha, circle_alpha)
    canvas.putalpha(combined_alpha)
    return canvas


def draw_4point_star(draw: ImageDraw.ImageDraw, cx: float, cy: float, radius: float, fill: tuple[int, ...]) -> None:
    inner = radius * 0.28
    pts = []
    for i in range(8):
        angle = math.radians(i * 45 - 90)
        rad = radius if i % 2 == 0 else inner
        pts.append((cx + math.cos(angle) * rad, cy + math.sin(angle) * rad))
    draw.polygon(pts, fill=fill)


def draw_heart(draw: ImageDraw.ImageDraw, cx: float, cy: float, size: float, fill: tuple[int, ...]) -> None:
    pts = []
    steps = 64
    for i in range(steps):
        t = (i / steps) * math.tau
        # Smooth parametric heart scaled to width ~2*size
        x = 16 * (math.sin(t) ** 3)
        y = -(13 * math.cos(t) - 5 * math.cos(2 * t) - 2 * math.cos(3 * t) - math.cos(4 * t))
        pts.append((cx + x * (size / 16.0), cy + y * (size / 16.0)))
    draw.polygon(pts, fill=fill)


def draw_sakura_petal(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    length: float,
    width: float,
    angle_deg: float,
    fill: tuple[int, ...],
) -> None:
    rad = math.radians(angle_deg)
    cos_a, sin_a = math.cos(rad), math.sin(rad)

    def rot(px: float, py: float) -> tuple[float, float]:
        return (cx + px * cos_a - py * sin_a, cy + px * sin_a + py * cos_a)

    # Pointed base at bottom, notched cherry petal tip at top
    local_pts = [
        (0.0, length * 0.52),
        (-width * 0.45, length * 0.16),
        (-width * 0.56, -length * 0.24),
        (-width * 0.24, -length * 0.52),
        (0.0, -length * 0.34),  # signature sakura notch
        (width * 0.24, -length * 0.52),
        (width * 0.56, -length * 0.24),
        (width * 0.45, length * 0.16),
    ]
    draw.polygon([rot(px, py) for px, py in local_pts], fill=fill)


def draw_maple_leaf(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    size: float,
    angle_deg: float,
    fill: tuple[int, ...],
) -> None:
    rad = math.radians(angle_deg)
    cos_a, sin_a = math.cos(rad), math.sin(rad)

    def rot(px: float, py: float) -> tuple[float, float]:
        return (cx + px * cos_a - py * sin_a, cy + px * sin_a + py * cos_a)

    local_pts = [
        (0.0, 0.72),
        (-0.07, 0.38),
        (-0.48, 0.42),
        (-0.34, 0.20),
        (-0.82, 0.05),
        (-0.56, -0.14),
        (-0.62, -0.34),
        (-0.24, -0.30),
        (0.0, -0.82),
        (0.24, -0.30),
        (0.62, -0.34),
        (0.56, -0.14),
        (0.82, 0.05),
        (0.34, 0.20),
        (0.48, 0.42),
        (0.07, 0.38),
    ]
    draw.polygon([rot(px * size, py * size) for px, py in local_pts], fill=fill)


def draw_snowflake(
    draw: ImageDraw.ImageDraw,
    cx: float,
    cy: float,
    radius: float,
    stroke_w: int,
    fill: tuple[int, ...],
) -> None:
    for i in range(6):
        a = math.radians(i * 60)
        dx, dy = math.cos(a), math.sin(a)
        draw.line((cx, cy, cx + dx * radius, cy + dy * radius), fill=fill, width=stroke_w)
        # Small chevrons along branch
        bx, by = cx + dx * radius * 0.62, cy + dy * radius * 0.62
        for side in (-38, 38):
            sa = a + math.radians(side)
            draw.line(
                (bx, by, bx + math.cos(sa) * radius * 0.28, by + math.sin(sa) * radius * 0.28),
                fill=fill,
                width=max(2, round(stroke_w * 0.8)),
            )


def draw_pill(draw: ImageDraw.ImageDraw, cx: float, cy: float, w: float, h: float, fill: tuple[int, ...]) -> None:
    x0, y0, x1, y1 = cx - w / 2, cy - h / 2, cx + w / 2, cy + h / 2
    draw.rounded_rectangle((x0, y0, x1, y1), radius=min(w, h) / 2, fill=fill)


def render_memory_scene(kind: str, diameter: int) -> Image.Image:
    """Render a crisp 2x-supersampled flat-geometric OurHours memory vignette."""
    s = diameter * VECTOR_SCALE
    canvas = Image.new("RGBA", (s, s), (0, 0, 0, 0))

    if kind == "ferris":
        # Dreamy twilight harbor with lit Ferris wheel
        bg = vertical_ramp(
            (s, s),
            ((0.0, (70, 86, 158, 255)), (0.58, (148, 128, 198, 255)), (1.0, (247, 178, 198, 255))),
        )
        canvas.alpha_composite(bg)
        hub = (round(s * 0.50), round(s * 0.43))
        glow(canvas, hub, (round(s * 0.78), round(s * 0.78)), "#FFD0EA", 140)
        draw = ImageDraw.Draw(canvas)

        # Distant rounded harbor silhouettes
        horizon_y = round(s * 0.73)
        draw.rectangle((0, horizon_y, s, s), fill=(62, 76, 134, 240))
        for bx, bw, bh in ((0.08, 0.14, 0.14), (0.24, 0.10, 0.10), (0.68, 0.11, 0.13), (0.81, 0.13, 0.09)):
            x0 = round(s * bx)
            y0 = horizon_y - round(s * bh)
            draw.rounded_rectangle((x0, y0, x0 + round(s * bw), horizon_y + 12), radius=round(s * 0.015), fill=(76, 90, 152, 235))

        # Support legs behind wheel rim
        leg_w = max(4, round(s * 0.022))
        draw.line((hub[0], hub[1], round(s * 0.35), horizon_y + 6), fill=(52, 62, 118, 255), width=leg_w)
        draw.line((hub[0], hub[1], round(s * 0.65), horizon_y + 6), fill=(52, 62, 118, 255), width=leg_w)

        # Spokes & rim
        wheel_r = s * 0.275
        spoke_w = max(2, round(s * 0.007))
        for i in range(12):
            ang = math.radians(i * 30 - 90)
            gx = hub[0] + math.cos(ang) * wheel_r
            gy = hub[1] + math.sin(ang) * wheel_r
            draw.line((hub[0], hub[1], gx, gy), fill=(255, 255, 255, 190), width=spoke_w)

        rim_w = max(4, round(s * 0.017))
        draw.ellipse(
            (hub[0] - wheel_r, hub[1] - wheel_r, hub[0] + wheel_r, hub[1] + wheel_r),
            outline=(255, 252, 255, 240),
            width=rim_w,
        )
        inner_r = wheel_r * 0.62
        draw.ellipse(
            (hub[0] - inner_r, hub[1] - inner_r, hub[0] + inner_r, hub[1] + inner_r),
            outline=(255, 245, 255, 170),
            width=max(2, round(s * 0.007)),
        )

        gondola_colors = (
            (255, 182, 210, 250),
            (255, 212, 168, 250),
            (254, 238, 175, 250),
            (168, 230, 224, 250),
            (166, 206, 255, 250),
            (204, 186, 250, 250),
        )
        gr = s * 0.024
        for i in range(12):
            ang = math.radians(i * 30 - 90)
            gx = hub[0] + math.cos(ang) * wheel_r
            gy = hub[1] + math.sin(ang) * wheel_r
            col = gondola_colors[i % len(gondola_colors)]
            draw.ellipse((gx - gr, gy - gr, gx + gr, gy + gr), fill=col, outline=(255, 255, 255, 220), width=max(1, round(s * 0.004)))
        hr = s * 0.025
        draw.ellipse((hub[0] - hr, hub[1] - hr, hub[0] + hr, hub[1] + hr), fill=(255, 235, 245, 255))

        # Calm bay water & pastel shimmer pills
        water = vertical_ramp(
            (s, s - horizon_y),
            ((0.0, (82, 98, 166, 255)), (1.0, (124, 132, 198, 255))),
        )
        canvas.alpha_composite(water, (0, horizon_y))
        draw = ImageDraw.Draw(canvas)
        for rx, ry, rw, rh, op in (
            (0.50, 0.78, 0.30, 0.015, 165),
            (0.46, 0.83, 0.24, 0.013, 130),
            (0.54, 0.88, 0.18, 0.012, 105),
            (0.32, 0.81, 0.12, 0.011, 90),
            (0.68, 0.85, 0.12, 0.011, 90),
        ):
            draw_pill(draw, s * rx, s * ry, s * rw, s * rh, (255, 226, 236, op))

    elif kind == "latte":
        # Warm cream tabletop with cozy porcelain latte cup & heart foam art
        bg = vertical_ramp(
            (s, s),
            ((0.0, (254, 240, 224, 255)), (1.0, (238, 206, 178, 255))),
        )
        canvas.alpha_composite(bg)
        glow(canvas, (round(s * 0.30), round(s * 0.24)), (round(s * 0.85), round(s * 0.85)), "#FFFFFF", 150)
        draw = ImageDraw.Draw(canvas)
        cx, cy = s * 0.48, s * 0.50

        # Soft plate shadow
        shadow = Image.new("RGBA", (s, s), (0, 0, 0, 0))
        sd = ImageDraw.Draw(shadow)
        sr = s * 0.35
        sd.ellipse((cx - sr + s * 0.015, cy - sr + s * 0.025, cx + sr + s * 0.015, cy + sr + s * 0.025), fill=(158, 114, 86, 60))
        canvas.alpha_composite(shadow.filter(ImageFilter.GaussianBlur(round(s * 0.022))))
        draw = ImageDraw.Draw(canvas)

        # Saucer & cup
        draw.ellipse((cx - sr, cy - sr, cx + sr, cy + sr), fill=(255, 251, 247, 235), outline=(242, 224, 206, 255), width=max(2, round(s * 0.008)))
        # Handle
        hr = s * 0.068
        hx, hy = cx + s * 0.265, cy + s * 0.01
        draw.ellipse((hx - hr, hy - hr, hx + hr, hy + hr), outline=(255, 252, 248, 255), width=max(6, round(s * 0.032)))
        # Cup outer rim
        cr = s * 0.255
        draw.ellipse((cx - cr, cy - cr, cx + cr, cy + cr), fill=(255, 252, 249, 255))
        # Latte crema surface
        lr = s * 0.212
        draw.ellipse((cx - lr, cy - lr, cx + lr, cy + lr), fill=(196, 146, 108, 255))
        # Subtle inner foam ring & crisp cream heart latte art
        draw.ellipse((cx - lr * 0.92, cy - lr * 0.92, cx + lr * 0.92, cy + lr * 0.92), outline=(222, 178, 140, 140), width=max(2, round(s * 0.008)))
        draw_heart(draw, cx, cy + s * 0.015, s * 0.118, (255, 246, 236, 255))
        for dx, dy, dr in ((-0.105, -0.095, 0.014), (-0.068, -0.125, 0.010)):
            draw.ellipse((cx + s * (dx - dr), cy + s * (dy - dr), cx + s * (dx + dr), cy + s * (dy + dr)), fill=(255, 246, 236, 230))

    elif kind == "polaroids":
        # Pastel lavender-cream air with two tilted blank photo frames showing sunny beach & sakura park
        bg = vertical_ramp(
            (s, s),
            ((0.0, (240, 234, 255, 255)), (0.55, (252, 236, 245, 255)), (1.0, (255, 242, 226, 255))),
        )
        canvas.alpha_composite(bg)
        glow(canvas, (round(s * 0.50), round(s * 0.48)), (round(s * 0.82), round(s * 0.82)), "#FFFFFF", 130)

        def make_polaroid(variant: str) -> Image.Image:
            pw, ph = round(s * 0.39), round(s * 0.47)
            card = Image.new("RGBA", (pw + 40, ph + 40), (0, 0, 0, 0))
            sh = Image.new("RGBA", card.size, (0, 0, 0, 0))
            shd = ImageDraw.Draw(sh)
            shd.rounded_rectangle((20, 24, 20 + pw, 24 + ph), radius=round(s * 0.018), fill=(138, 118, 168, 72))
            card.alpha_composite(sh.filter(ImageFilter.GaussianBlur(round(s * 0.016))))
            cd = ImageDraw.Draw(card)
            cd.rounded_rectangle((20, 16, 20 + pw, 16 + ph), radius=round(s * 0.018), fill=(255, 254, 252, 255))
            pad = round(pw * 0.09)
            iw, ih = pw - 2 * pad, round(pw * 0.84)
            photo = Image.new("RGBA", (iw, ih), (255, 255, 255, 255))
            if variant == "sea":
                pbg = vertical_ramp((iw, ih), ((0.0, (255, 208, 192, 255)), (0.55, (255, 232, 202, 255)), (1.0, (148, 192, 238, 255))))
                photo.alpha_composite(pbg)
                pd = ImageDraw.Draw(photo)
                sr = round(iw * 0.14)
                pd.ellipse((iw * 0.5 - sr, ih * 0.56 - sr, iw * 0.5 + sr, ih * 0.56 + sr), fill=(255, 246, 204, 245))
                pd.rectangle((0, round(ih * 0.58), iw, ih), fill=(116, 170, 224, 245))
                draw_pill(pd, iw * 0.5, ih * 0.68, iw * 0.34, ih * 0.04, (255, 238, 196, 190))
            else:
                pbg = vertical_ramp((iw, ih), ((0.0, (176, 218, 252, 255)), (1.0, (252, 226, 238, 255))))
                photo.alpha_composite(pbg)
                pd = ImageDraw.Draw(photo)
                pd.rectangle((0, round(ih * 0.72), iw, ih), fill=(176, 222, 186, 255))
                pd.rectangle((round(iw * 0.45), round(ih * 0.46), round(iw * 0.54), round(ih * 0.74)), fill=(134, 108, 98, 255))
                for cx0, cy0, rr, col in (
                    (0.32, 0.38, 0.20, (255, 190, 214, 245)),
                    (0.64, 0.42, 0.22, (255, 206, 226, 245)),
                    (0.49, 0.29, 0.21, (255, 178, 206, 240)),
                ):
                    pd.ellipse((iw * cx0 - iw * rr, ih * cy0 - iw * rr, iw * cx0 + iw * rr, ih * cy0 + iw * rr), fill=col)
            card.alpha_composite(photo, (20 + pad, 16 + pad))
            return card

        left_card = make_polaroid("sea").rotate(11, resample=BICUBIC, expand=True)
        right_card = make_polaroid("sakura").rotate(-10, resample=BICUBIC, expand=True)
        canvas.alpha_composite(left_card, (round(s * 0.14), round(s * 0.25)))
        canvas.alpha_composite(right_card, (round(s * 0.42), round(s * 0.21)))

    elif kind == "fuji_sunset":
        # Coral-peach twilight sky, symmetric Mount Fuji with clean scalloped snow cap, calm golden sea
        bg = vertical_ramp(
            (s, s),
            ((0.0, (255, 192, 188, 255)), (0.52, (255, 228, 192, 255)), (1.0, (176, 208, 244, 255))),
        )
        canvas.alpha_composite(bg)
        glow(canvas, (round(s * 0.68), round(s * 0.42)), (round(s * 0.48), round(s * 0.48)), "#FFF7D6", 200)
        draw = ImageDraw.Draw(canvas)

        # Soft pastel sun
        sr = s * 0.08
        sx, sy = s * 0.70, s * 0.42
        draw.ellipse((sx - sr, sy - sr, sx + sr, sy + sr), fill=(255, 245, 205, 240))

        # Sea band
        sea_y = round(s * 0.69)
        water = vertical_ramp((s, s - sea_y), ((0.0, (124, 172, 226, 255)), (1.0, (94, 138, 202, 255))))
        canvas.alpha_composite(water, (0, sea_y))
        draw = ImageDraw.Draw(canvas)

        # Symmetrical Mount Fuji silhouette (flared concave slopes)
        fuji_pts = [
            (s * 0.06, sea_y + 2),
            (s * 0.24, s * 0.56),
            (s * 0.39, s * 0.34),
            (s * 0.435, s * 0.295),
            (s * 0.565, s * 0.295),
            (s * 0.61, s * 0.34),
            (s * 0.76, s * 0.56),
            (s * 0.94, sea_y + 2),
        ]
        draw.polygon(fuji_pts, fill=(134, 148, 204, 255))

        # Crisp scalloped snow cap
        snow_pts = [
            (s * 0.435, s * 0.295),
            (s * 0.565, s * 0.295),
            (s * 0.625, s * 0.36),
            (s * 0.642, s * 0.395),
            (s * 0.585, s * 0.375),
            (s * 0.545, s * 0.415),
            (s * 0.500, s * 0.382),
            (s * 0.455, s * 0.415),
            (s * 0.415, s * 0.375),
            (s * 0.358, s * 0.395),
            (s * 0.375, s * 0.36),
        ]
        draw.polygon(snow_pts, fill=(255, 250, 254, 252))

        # Puffy pink horizon clouds + water gold ripples
        for cx0, cy0, rx, ry in ((0.22, 0.65, 0.14, 0.065), (0.34, 0.67, 0.12, 0.055), (0.76, 0.66, 0.15, 0.06)):
            draw.ellipse((s * (cx0 - rx), s * (cy0 - ry), s * (cx0 + rx), s * (cy0 + ry)), fill=(255, 234, 240, 210))
        for ry, rw, op in ((0.75, 0.24, 175), (0.80, 0.18, 140), (0.85, 0.12, 110)):
            draw_pill(draw, s * 0.64, s * ry, s * rw, s * 0.015, (255, 238, 188, op))

    elif kind == "sakura_torii":
        # Spring sky, serene lake, crisp minimal vermilion torii gate, layered sakura puffs
        bg = vertical_ramp(
            (s, s),
            ((0.0, (176, 222, 255, 255)), (0.58, (254, 226, 238, 255)), (1.0, (255, 240, 246, 255))),
        )
        canvas.alpha_composite(bg)
        draw = ImageDraw.Draw(canvas)

        # Misty distant hillside & calm turquoise lake
        hill = [
            (0, s * 0.68),
            (s * 0.25, s * 0.56),
            (s * 0.55, s * 0.61),
            (s * 0.85, s * 0.54),
            (s, s * 0.60),
            (s, s * 0.72),
            (0, s * 0.72),
        ]
        draw.polygon(hill, fill=(186, 204, 234, 210))
        lake_y = round(s * 0.66)
        lake = vertical_ramp((s, s - lake_y), ((0.0, (132, 202, 234, 255)), (1.0, (162, 222, 242, 255))))
        canvas.alpha_composite(lake, (0, lake_y))
        draw = ImageDraw.Draw(canvas)

        # Clean vermilion torii gate standing on water's edge
        vermilion = (232, 102, 98, 250)
        tx = s * 0.44
        pillar_w = round(s * 0.028)
        draw_pill(draw, tx - s * 0.085, s * 0.575, pillar_w, s * 0.23, vermilion)
        draw_pill(draw, tx + s * 0.085, s * 0.575, pillar_w, s * 0.23, vermilion)
        # Upper kasagi & lower nuki crossbeams
        draw_pill(draw, tx, s * 0.465, s * 0.30, s * 0.032, vermilion)
        draw_pill(draw, tx, s * 0.448, s * 0.33, s * 0.022, (214, 84, 84, 255))
        draw_pill(draw, tx, s * 0.525, s * 0.23, s * 0.022, vermilion)
        # Water shimmer under torii
        for ry, rw, op in ((0.73, 0.20, 145), (0.78, 0.14, 110)):
            draw_pill(draw, tx, s * ry, s * rw, s * 0.013, (255, 245, 248, op))

        # Lush fluffy sakura cloud puffs framing upper right & subtle left petals
        for cx0, cy0, rr, col in (
            (0.76, 0.22, 0.16, (255, 188, 216, 235)),
            (0.92, 0.30, 0.15, (255, 204, 226, 240)),
            (0.64, 0.16, 0.13, (255, 210, 228, 220)),
            (0.84, 0.36, 0.11, (255, 222, 236, 230)),
            (0.14, 0.22, 0.11, (255, 204, 224, 200)),
        ):
            draw.ellipse((s * (cx0 - rr), s * (cy0 - rr), s * (cx0 + rr), s * (cy0 + rr)), fill=col)
        for px, py, ang in ((0.28, 0.36, -24), (0.64, 0.48, 30), (0.74, 0.58, -15), (0.20, 0.58, 20)):
            draw_sakura_petal(draw, s * px, s * py, s * 0.042, s * 0.028, ang, (255, 198, 222, 225))

    elif kind == "harbor_night":
        # Serene winter starry harbor night with warm glowing building windows & reflection
        bg = vertical_ramp(
            (s, s),
            ((0.0, (66, 80, 148, 255)), (0.58, (118, 128, 196, 255)), (1.0, (176, 178, 228, 255))),
        )
        canvas.alpha_composite(bg)
        glow(canvas, (round(s * 0.50), round(s * 0.62)), (round(s * 0.85), round(s * 0.45)), "#FFF0C8", 75)
        draw = ImageDraw.Draw(canvas)

        for sx, sy, sr in ((0.26, 0.24, 0.018), (0.45, 0.18, 0.022), (0.68, 0.26, 0.016), (0.78, 0.40, 0.014), (0.20, 0.42, 0.014)):
            draw_4point_star(draw, s * sx, s * sy, s * sr, (255, 244, 196, 235))

        horizon_y = round(s * 0.64)
        water = vertical_ramp((s, s - horizon_y), ((0.0, (78, 92, 158, 255)), (1.0, (108, 124, 186, 255))))
        canvas.alpha_composite(water, (0, horizon_y))
        draw = ImageDraw.Draw(canvas)

        buildings = (
            (0.10, 0.13, 0.16),
            (0.24, 0.11, 0.22),
            (0.36, 0.12, 0.14),
            (0.49, 0.14, 0.25),
            (0.64, 0.11, 0.18),
            (0.76, 0.14, 0.13),
        )
        for bx, bw, bh in buildings:
            x0, y0 = round(s * bx), horizon_y - round(s * bh)
            x1 = x0 + round(s * bw)
            draw.rounded_rectangle((x0, y0, x1, horizon_y + 8), radius=round(s * 0.014), fill=(58, 70, 126, 248))
            # Warm illuminated windows
            wy = y0 + round(s * 0.028)
            while wy < horizon_y - round(s * 0.025):
                wx = x0 + round(s * 0.022)
                while wx < x1 - round(s * 0.024):
                    draw_pill(draw, wx + s * 0.008, wy + s * 0.010, s * 0.016, s * 0.022, (255, 228, 156, 215))
                    wx += round(s * 0.032)
                wy += round(s * 0.038)

        for rx, ry, rw, op in (
            (0.30, 0.72, 0.09, 155),
            (0.56, 0.74, 0.11, 165),
            (0.70, 0.79, 0.08, 130),
            (0.40, 0.82, 0.10, 120),
            (0.56, 0.86, 0.07, 100),
        ):
            draw_pill(draw, s * rx, s * ry, s * rw, s * 0.014, (255, 228, 164, op))

    else:
        raise ValueError(f"Unknown scene kind: {kind}")

    downsampled = canvas.resize((diameter, diameter), LANCZOS)
    return apply_bubble_lens_finish(downsampled)


def memory_bubble(canvas: Image.Image, cx: int, cy: int, diameter: int, phase: int, kind: str, inner_opacity: float = 0.88) -> None:
    """Composite a miniature flat-geometric scene suspended inside an exact OurHours bubble."""
    scene = render_memory_scene(kind, diameter)
    if inner_opacity < 1.0:
        scene.putalpha(scene.getchannel("A").point(lambda a: round(a * inner_opacity)))
    canvas.alpha_composite(scene, (cx - diameter // 2, cy - diameter // 2))

    # Overlay exact OurHours iridescent rim, BubbleParticle gloss, and tapered specular highlights
    shell = bubble_sprite(diameter, phase)
    canvas.alpha_composite(shell, (cx - shell.width // 2, cy - shell.height // 2))


def build_sky(scenic: bool) -> Image.Image:
    if scenic:
        stops = (
            (0.00, "#FFD8E8"),  # Spring sakura
            (0.24, "#F7E2EE"),
            (0.38, "#C7E4FF"),  # Summer clear sky
            (0.54, "#FFE7D4"),
            (0.68, "#FFD1AE"),  # Autumn golden peach
            (0.84, "#CBD0FF"),
            (1.00, "#AFB9EC"),  # Winter twilight lavender
        )
        glows = (
            (0.14, 340, 0.42, 1180, "#FFEBF3", 150),
            (0.38, 380, 0.42, 1120, "#FFFFFF", 145),
            (0.56, 1020, 0.48, 1200, "#FFF6DE", 165),
            (0.74, 480, 0.40, 1180, "#FFE4CA", 145),
            (0.92, 420, 0.36, 1120, "#DCE2FF", 130),
        )
    else:
        stops = (
            (0.00, "#FFE5EF"),  # Luminous OurHours pastel sakura
            (0.26, "#FCEAF3"),
            (0.42, "#E2F2FF"),  # Luminous sky blue
            (0.64, "#FFE7D1"),  # Luminous warm peach
            (0.84, "#ECE4FF"),  # Luminous soft lavender
            (1.00, "#DEE3FF"),
        )
        glows = (
            (0.18, 360, 0.48, 1260, "#FFF7EC", 168),
            (0.52, 680, 0.56, 1340, "#FFFFFF", 172),
            (0.82, 420, 0.44, 1260, "#F5ECFF", 148),
            (0.48, 1460, 0.90, 960, "#FFF7EC", 155),
        )

    canvas = horizontal_ramp(HEADER_SIZE, stops)
    # Soft vertical luminous cream lift toward horizon/bottom
    vertical_wash = vertical_ramp(
        HEADER_SIZE,
        ((0.0, (255, 255, 255, 0)), (0.68, (255, 248, 240, 32)), (1.0, (255, 246, 238, 145 if not scenic else 85))),
    )
    canvas.alpha_composite(vertical_wash)
    for x, y, w, h, color, opacity in glows:
        glow(canvas, (round(HEADER_WIDTH * x), y), (round(HEADER_WIDTH * w), h), color, opacity)
    return canvas


def draw_landscape_and_accents(canvas: Image.Image, scenic: bool) -> None:
    """Draw 2x-supersampled geometric seasonal horizon, bay shimmer, stardust ribbon, and minimal particles."""
    w2, h2 = HEADER_WIDTH * VECTOR_SCALE, HEADER_HEIGHT * VECTOR_SCALE

    def smooth_wave(base_y: float, amp1: float, freq1: float, phase1: float, amp2: float, freq2: float, phase2: float) -> list[tuple[float, float]]:
        pts = []
        samples = 160
        for i in range(samples + 1):
            x = i / samples
            y = base_y + amp1 * math.sin(x * math.tau * freq1 + phase1) + amp2 * math.sin(x * math.tau * freq2 + phase2)
            pts.append((x, y))
        return pts

    def hill_layer(
        points_norm: list[tuple[float, float]],
        grad_stops: tuple[tuple[float, str], ...],
        alpha: int,
    ) -> None:
        layer = horizontal_ramp((w2, h2), grad_stops)
        mask = Image.new("L", (w2, h2), 0)
        md = ImageDraw.Draw(mask)
        poly = [(x * w2, y * h2) for x, y in points_norm] + [(w2, h2), (0, h2)]
        md.polygon(poly, fill=alpha)
        layer.putalpha(mask)
        canvas.alpha_composite(layer.resize(HEADER_SIZE, LANCZOS))

    # Smooth silky layered mountain silhouettes shifting gently across seasons
    far_hills = smooth_wave(0.735, 0.024, 3.2, 0.4, 0.012, 6.5, 1.2)
    mid_hills = smooth_wave(0.795, 0.018, 2.7, 2.0, 0.009, 5.4, 0.3)
    if scenic:
        hill_layer(far_hills, ((0.0, "#F1B3D4"), (0.35, "#9BC6EA"), (0.70, "#EAA392"), (1.0, "#9CA7DC")), 195)
        hill_layer(mid_hills, ((0.0, "#E398C2"), (0.35, "#87B3DF"), (0.70, "#DC9084"), (1.0, "#8390CC")), 205)
    else:
        hill_layer(far_hills, ((0.0, "#F7CEE2"), (0.35, "#C8E0F7"), (0.70, "#F6CEBC"), (1.0, "#CDD2F4")), 118)
        hill_layer(mid_hills, ((0.0, "#F0C1D8"), (0.35, "#BCD8F3"), (0.70, "#F0C1B2"), (1.0, "#C1C7EC")), 112)

    # Calm bay water band along lower ~16%
    water_top_y = round(HEADER_HEIGHT * 0.84)
    water_h = HEADER_HEIGHT - water_top_y
    if scenic:
        water = horizontal_ramp(
            (HEADER_WIDTH, water_h),
            ((0.0, "#D8ACCA"), (0.34, "#92C5EB"), (0.68, "#EFB495"), (1.0, "#8C98D4")),
        )
        water_alpha = 215
    else:
        water = horizontal_ramp(
            (HEADER_WIDTH, water_h),
            ((0.0, "#F4DAE7"), (0.34, "#D4E8FA"), (0.68, "#FADCC8"), (1.0, "#D8DDF7")),
        )
        water_alpha = 148
    water.putalpha(Image.new("L", (HEADER_WIDTH, water_h), water_alpha))
    canvas.alpha_composite(water, (0, water_top_y))

    # Supersampled overlay: bay light shimmer bars + sweeping stardust path + crisp seasonal accents
    vec = Image.new("RGBA", (w2, h2), (0, 0, 0, 0))
    vd = ImageDraw.Draw(vec)

    shimmer_alpha = 170 if scenic else 125
    shimmer_color = (255, 248, 232, shimmer_alpha)
    for rx, ry, rw, rh in (
        (0.10, 0.875, 0.08, 0.008), (0.16, 0.905, 0.05, 0.007),
        (0.36, 0.870, 0.09, 0.008), (0.48, 0.890, 0.11, 0.009),
        (0.65, 0.872, 0.13, 0.010), (0.67, 0.902, 0.09, 0.008),
        (0.84, 0.880, 0.08, 0.008), (0.89, 0.910, 0.06, 0.007),
    ):
        draw_pill(vd, w2 * rx, h2 * ry, w2 * rw, h2 * rh, shimmer_color)

    # Gentle sweeping golden stardust path connecting the floating bubbles
    curve_pts = []
    steps = 160
    for i in range(steps + 1):
        t = i / steps
        x = w2 * (0.04 + 0.92 * t)
        y = h2 * (0.50 - 0.11 * math.sin(t * math.pi * 2.1) + 0.04 * math.sin(t * math.pi * 4.2))
        curve_pts.append((x, y))
    vd.line(curve_pts, fill=(255, 242, 206, 145 if scenic else 150), width=round(5.5 * VECTOR_SCALE))
    for idx in range(0, len(curve_pts), 3):
        px, py = curve_pts[idx]
        offset = math.sin(idx * 1.7) * 20 * VECTOR_SCALE
        r_dot = (2.8 + (idx % 3) * 1.3) * VECTOR_SCALE
        vd.ellipse((px - r_dot, py + offset - r_dot, px + r_dot, py + offset + r_dot), fill=(255, 234, 178, 195))

    # Left: Spring sakura petals
    petal_col = (255, 168, 202, 220 if scenic else 200)
    petal_soft = (255, 204, 224, 205)
    for px, py, sz, ang, col in (
        (0.06, 0.22, 42, -22, petal_col),
        (0.11, 0.34, 34, 34, petal_soft),
        (0.08, 0.68, 40, -38, petal_col),
        (0.15, 0.16, 30, 18, petal_soft),
        (0.24, 0.28, 32, -15, petal_soft),
        (0.25, 0.72, 32, 42, petal_col),
    ):
        draw_sakura_petal(vd, w2 * px, h2 * py, sz * VECTOR_SCALE, sz * 0.66 * VECTOR_SCALE, ang, col)

    # Mid-left: Clean minimal thin-line fireworks sparkles (strictly geometric capsules/dots, zero AI noise)
    def minimal_firework(fx: float, fy: float, rad: float, ray_col: tuple[int, ...], rays: int = 12) -> None:
        r0, r1 = rad * 0.28, rad
        sw = max(3, round(3.8 * VECTOR_SCALE))
        for i in range(rays):
            a = math.radians(i * (360 / rays))
            vd.line(
                (fx + math.cos(a) * r0, fy + math.sin(a) * r0, fx + math.cos(a) * r1, fy + math.sin(a) * r1),
                fill=ray_col,
                width=sw,
            )
            dr = 4.5 * VECTOR_SCALE
            dx, dy = fx + math.cos(a) * (r1 + 10 * VECTOR_SCALE), fy + math.sin(a) * (r1 + 10 * VECTOR_SCALE)
            vd.ellipse((dx - dr, dy - dr, dx + dr, dy + dr), fill=ray_col)

    minimal_firework(w2 * 0.295, h2 * 0.22, 86 * VECTOR_SCALE, (255, 250, 238, 210 if scenic else 175), 12)
    minimal_firework(w2 * 0.345, h2 * 0.16, 56 * VECTOR_SCALE, (255, 224, 238, 200 if scenic else 165), 10)

    # Mid-right: Gentle drifting autumn maple leaves
    maple_c1 = (242, 134, 108, 210 if scenic else 185)
    maple_c2 = (250, 174, 114, 210 if scenic else 185)
    for mx, my, sz, ang, col in (
        (0.68, 0.20, 28, -18, maple_c1),
        (0.73, 0.31, 24, 25, maple_c2),
        (0.65, 0.68, 25, -30, maple_c2),
        (0.75, 0.73, 27, 16, maple_c1),
    ):
        draw_maple_leaf(vd, w2 * mx, h2 * my, sz * VECTOR_SCALE, ang, col)

    # Right: Crisp stars, minimal snowflakes, and soft bokeh orbs
    star_col = (255, 242, 186, 230)
    for sx, sy, sr in (
        (0.84, 0.19, 20), (0.91, 0.15, 24), (0.95, 0.32, 17),
        (0.86, 0.69, 18), (0.76, 0.18, 16), (0.48, 0.14, 15),
    ):
        draw_4point_star(vd, w2 * sx, h2 * sy, sr * VECTOR_SCALE, star_col)

    snow_col = (255, 255, 255, 225 if scenic else 200)
    for fx, fy, fr in ((0.89, 0.30, 34), (0.94, 0.56, 30), (0.88, 0.74, 28)):
        draw_snowflake(vd, w2 * fx, h2 * fy, fr * VECTOR_SCALE, round(3.0 * VECTOR_SCALE), snow_col)

    canvas.alpha_composite(vec.resize(HEADER_SIZE, LANCZOS))

    # Gentle bottom cream mist fade so the wide banner melts softly into App Store background
    bottom_mist = vertical_ramp(
        HEADER_SIZE,
        (
            (0.00, (255, 246, 238, 0)),
            (0.84, (255, 246, 238, 0)),
            (0.95, (255, 246, 238, 95)),
            (1.00, (255, 246, 238, 180)),
        ),
    )
    canvas.alpha_composite(bottom_mist)


def render_variant(scenic: bool, out_path: Path) -> None:
    canvas = build_sky(scenic=scenic)
    draw_landscape_and_accents(canvas, scenic=scenic)

    # Background translucent empty soap bubbles (far depth layer)
    far_bubbles = (
        (330, 410, 120, 15),
        (490, 1220, 150, 95),
        (1060, 430, 130, 175),
        (1080, 1210, 145, 255),
        (1660, 1240, 125, 45),
        (2250, 1260, 135, 190),
        (2770, 430, 135, 70),
        (2790, 1210, 150, 310),
        (3410, 410, 125, 135),
        (3460, 1180, 165, 280),
    )
    bubbles(canvas, far_bubbles, opacity=0.58)

    # 6 Memory Bubbles (4 prioritized inside the center safe zone, 2 framing the 21:9 wings)
    memories = (
        (760, 820, 340, 75, "sakura_torii"),
        (1410, 745, 420, 25, "ferris"),
        (1925, 555, 360, 130, "latte"),
        (1995, 1065, 355, 220, "polaroids"),
        (2460, 745, 420, 305, "fuji_sunset"),
        (3090, 815, 340, 185, "harbor_night"),
    )
    inner_op = 0.89 if scenic else 0.85
    for cx, cy, dia, phase, kind in memories:
        memory_bubble(canvas, cx, cy, dia, phase, kind, inner_opacity=inner_op)

    # Crisp OurHours foreground/midground empty soap bubbles (identical aesthetic to the 10 screenshots)
    near_bubbles = (
        (185, 690, 175, 40),
        (460, 280, 92, 120),
        (560, 1080, 108, 210),
        (930, 620, 76, 300),
        (1175, 965, 96, 155),
        (1240, 495, 72, 65),
        (1655, 545, 78, 240),
        (1710, 960, 64, 15),
        (2210, 465, 68, 270),
        (2265, 965, 82, 105),
        (2675, 520, 74, 340),
        (2715, 995, 94, 195),
        (2915, 650, 72, 85),
        (3330, 1050, 112, 325),
        (3590, 640, 190, 235),
        (3660, 1040, 96, 55),
    )
    bubbles(canvas, near_bubbles, opacity=0.92)

    out_path.parent.mkdir(parents=True, exist_ok=True)
    # Flatten strictly to opaque RGB PNG (App Store Creative Asset requirement: no alpha channel)
    opaque_rgb = Image.new("RGB", HEADER_SIZE, (255, 246, 238))
    opaque_rgb.paste(canvas, mask=canvas.split()[3])
    opaque_rgb.save(out_path, format="PNG")
    print(f"Wrote {out_path} ({opaque_rgb.size}, mode={opaque_rgb.mode})")


def main() -> None:
    parser = argparse.ArgumentParser(description="Render OurHours App Store Product Page Header PNGs.")
    parser.add_argument("--out-dir", type=Path, default=DEFAULT_OUT_DIR)
    args = parser.parse_args()

    render_variant(scenic=False, out_path=args.out_dir / "native_pastel.png")
    render_variant(scenic=True, out_path=args.out_dir / "native_scenic.png")


if __name__ == "__main__":
    main()
