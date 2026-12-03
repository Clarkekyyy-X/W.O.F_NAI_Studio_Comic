#!/usr/bin/env python3
"""
WOF_NAI Comic Workbench Built-in Sticker Library Generator (157 Stickers, 3 Zones).
Produces high-resolution 2x-supersampled transparent PNGs + Flutter-safe SVGs + manifest.json + visual contact sheets.
"""
from __future__ import annotations

import json
import math
import random
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

from sticker_engine import (
    FontManager,
    MangaCanvas,
    cubic_bezier,
    droplet_points,
    heart_points,
    make_feathered_light_bar,
    make_gradient_halftone,
    make_halftone_dot_tile,
    make_line_tone_tile,
    make_mosaic_block,
    make_sand_tone_tile,
    make_soft_blush_oval,
    quad_bezier,
    render_manga_sfx,
    rotate_pts,
    sakura_petal_points,
    sparkle4_points,
    star_points,
    wobble_closed_loop,
)

BASE_DIR = Path(__file__).resolve().parent
FONT_DIR = BASE_DIR / "_fonts"
SVG_ROOT = BASE_DIR / "svg"
PREVIEW_DIR = BASE_DIR / "_previews"

INK = (14, 14, 18, 255)
WHITE = (255, 255, 255, 255)
RED = (232, 46, 58, 255)
PINK = (255, 96, 148, 255)
PINK_SOFT = (255, 165, 194, 255)
CYAN_SWEAT = (112, 206, 255, 255)
YELLOW_GOLD = (255, 214, 54, 255)
ORANGE_FIRE = (255, 118, 38, 255)
BLUE_GLOOM = (62, 86, 138, 255)
PURPLE_AURA = (128, 66, 168, 255)


# ===========================================================================
# Drawing Recipes — Zone 1: General Japanese Manga (01_manga_general)
# ===========================================================================
def draw_focus_lines(
    w: int,
    h: int,
    cx_ratio: float = 0.5,
    cy_ratio: float = 0.5,
    count: int = 120,
    inner_r_ratio: float = 0.30,
    max_width: float = 14.0,
    color: Tuple[int, int, int, int] = INK,
    bg_fill: Optional[Tuple[int, int, int, int]] = None,
    seed: int = 1,
    rough: bool = False,
) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    if bg_fill:
        c.polygon([(0, 0), (w, 0), (w, h), (0, h)], fill=bg_fill)
    cx, cy = w * cx_ratio, h * cy_ratio
    outer_r = math.hypot(w, h) * 0.78
    base_inner = min(w, h) * inner_r_ratio
    for i in range(count):
        ang = (2.0 * math.pi * i / count) + rng.uniform(-0.028, 0.028)
        r_in = base_inner * rng.uniform(0.76, 1.24)
        # Occasionally extend longer needle spikes inward
        if rng.random() < 0.22:
            r_in *= 0.80
        half_base = rng.uniform(max_width * 0.28, max_width)
        if rough and rng.random() < 0.3:
            half_base *= 1.55
        ca, sa = math.cos(ang), math.sin(ang)
        nx, ny = -sa, ca
        tip = (cx + ca * r_in, cy + sa * r_in)
        p_out1 = (cx + ca * outer_r + nx * half_base, cy + sa * outer_r + ny * half_base)
        p_out2 = (cx + ca * outer_r - nx * half_base, cy + sa * outer_r - ny * half_base)
        c.polygon([tip, p_out1, p_out2], fill=color)
    return c.finalize()


def draw_speed_lines(
    w: int,
    h: int,
    angle_deg: float = 0.0,
    count: int = 85,
    max_width: float = 10.0,
    edge_clear: float = 0.0,
    color: Tuple[int, int, int, int] = INK,
    seed: int = 1,
) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    diag = math.hypot(w, h) * 0.68
    cx, cy = w * 0.5, h * 0.5
    rad = math.radians(angle_deg)
    dx, dy = math.cos(rad), math.sin(rad)
    nx, ny = -dy, dx

    for i in range(count):
        offset = ((i / max(1, count - 1)) - 0.5) * diag * 1.65 + rng.uniform(-10, 10)
        if edge_clear > 0 and abs(offset) < min(w, h) * edge_clear * 0.45:
            if rng.random() < 0.82:
                continue
        length = rng.uniform(diag * 0.45, diag * 1.45)
        shift = rng.uniform(-diag * 0.35, diag * 0.35)
        p0 = (cx + nx * offset + dx * (shift - length * 0.5), cy + ny * offset + dy * (shift - length * 0.5))
        p1 = (cx + nx * offset + dx * (shift + length * 0.5), cy + ny * offset + dy * (shift + length * 0.5))
        pts = [(p0[0] + (p1[0] - p0[0]) * t, p0[1] + (p1[1] - p0[1]) * t) for t in (0.0, 0.25, 0.5, 0.75, 1.0)]
        w_line = rng.uniform(max_width * 0.25, max_width)
        profile = rng.choice(["spindle", "comet", "reverse"])
        c.tapered_stroke(pts, w_line, color=color, profile=profile)
    return c.finalize()


def draw_speed_ring(w: int, h: int, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5
    for i in range(96):
        ang = 2 * math.pi * i / 96 + rng.uniform(-0.02, 0.02)
        r1 = w * rng.uniform(0.24, 0.32)
        r2 = w * rng.uniform(0.42, 0.48)
        ca, sa = math.cos(ang), math.sin(ang)
        pts = [(cx + ca * (r1 + (r2 - r1) * t), cy + sa * (r1 + (r2 - r1) * t)) for t in (0, 0.33, 0.66, 1.0)]
        c.tapered_stroke(pts, rng.uniform(4.0, 12.0), color=INK, profile="spindle")
    return c.finalize()


def draw_urchin_flash(
    w: int,
    h: int,
    spikes: int = 56,
    fill_center: Optional[Tuple[int, int, int, int]] = WHITE,
    spike_color: Tuple[int, int, int, int] = INK,
    bg_color: Optional[Tuple[int, int, int, int]] = None,
    seed: int = 1,
) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    if bg_color:
        c.polygon([(0, 0), (w, 0), (w, h), (0, h)], fill=bg_color)
    cx, cy = w * 0.5, h * 0.5
    rx_in, ry_in = w * 0.29, h * 0.27
    rx_out, ry_out = w * 0.47, h * 0.46
    pts = []
    for i in range(spikes * 2):
        th = 2 * math.pi * i / (spikes * 2)
        if i % 2 == 0:
            jitter = rng.uniform(0.84, 1.06)
            pts.append((cx + rx_out * jitter * math.cos(th), cy + ry_out * jitter * math.sin(th)))
        else:
            jitter = rng.uniform(0.85, 1.12)
            pts.append((cx + rx_in * jitter * math.cos(th), cy + ry_in * jitter * math.sin(th)))
    c.polygon(pts, fill=fill_center, outline=spike_color, width=5.5 if fill_center else 0.0)
    if fill_center is None:
        # Pure radiating urchin needle ring
        for i in range(spikes):
            th = 2 * math.pi * i / spikes + rng.uniform(-0.02, 0.02)
            r_in = min(w, h) * rng.uniform(0.24, 0.34)
            r_out = min(w, h) * rng.uniform(0.45, 0.50)
            ca, sa = math.cos(th), math.sin(th)
            nx, ny = -sa, ca
            hw = rng.uniform(4.5, 13.0)
            p1 = (cx + ca * r_in, cy + sa * r_in)
            p2 = (cx + ca * r_out + nx * hw, cy + sa * r_out + ny * hw)
            p3 = (cx + ca * r_out - nx * hw, cy + sa * r_out - ny * hw)
            c.polygon([p1, p2, p3], fill=spike_color)
    return c.finalize()


def draw_speech_bubble(w: int, h: int, style: str = "jagged", seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.48
    rx, ry = w * 0.40, h * 0.36

    if style == "jagged":
        n = 28
        pts = []
        for i in range(n * 2):
            th = 2 * math.pi * i / (n * 2)
            fac = rng.uniform(1.02, 1.16) if i % 2 == 0 else rng.uniform(0.76, 0.88)
            pts.append((cx + rx * fac * math.cos(th), cy + ry * fac * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=7.5)
    elif style == "flower":
        # Fluffy scalloped emotional bubble
        n_lobes = 16
        pts = []
        for i in range(n_lobes * 10):
            th = 2 * math.pi * i / (n_lobes * 10)
            lobe = abs(math.sin(n_lobes * th * 0.5))
            r_mod = 0.86 + 0.14 * (lobe ** 0.55)
            pts.append((cx + rx * r_mod * math.cos(th), cy + ry * r_mod * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=6.5)
    elif style == "thought":
        n_lobes = 12
        pts = []
        for i in range(n_lobes * 12):
            th = 2 * math.pi * i / (n_lobes * 12)
            lobe = abs(math.sin(n_lobes * th * 0.5))
            r_mod = 0.80 + 0.17 * (lobe ** 0.45)
            pts.append((cx + rx * 0.92 * r_mod * math.cos(th), cy - h * 0.05 + ry * 0.82 * r_mod * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=6.0)
        # Trailing thought circles
        c.circle(cx - rx * 0.42, cy + ry * 0.92, 26, fill=WHITE, outline=INK, width=5.5)
        c.circle(cx - rx * 0.56, cy + ry * 1.12, 15, fill=WHITE, outline=INK, width=5.0)
    elif style == "radio":
        # Double-border jagged electronic/radio rectangle
        x0, y0, x1, y1 = w * 0.11, h * 0.16, w * 0.89, h * 0.80
        outer = [(x0, y0), (x1, y0), (x1, y1), (x0, y1)]
        c.polygon(outer, fill=WHITE, outline=INK, width=7.0)
        inner = [(x0 + 18, y0 + 18), (x1 - 18, y0 + 18), (x1 - 18, y1 - 18), (x0 + 18, y1 - 18)]
        c.polygon(inner, fill=None, outline=INK, width=3.5)
        # Lightning radio tail
        tail = [(w * 0.28, y1), (w * 0.22, y1 + 52), (w * 0.29, y1 + 48), (w * 0.20, y1 + 108), (w * 0.36, y1 + 38), (w * 0.30, y1 + 36), (w * 0.36, y1)]
        c.polygon(tail, fill=WHITE, outline=INK, width=6.0)
    elif style == "shout_oval":
        pts = []
        n = 36
        for i in range(n * 2):
            th = 2 * math.pi * i / (n * 2)
            # Sharper spikes on left/right sides
            side_boost = 0.22 * abs(math.cos(th))
            fac = (1.0 + side_boost + rng.uniform(0.0, 0.08)) if i % 2 == 0 else rng.uniform(0.84, 0.92)
            pts.append((cx + rx * fac * math.cos(th), cy + ry * fac * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=6.5)
    elif style == "badge_skew":
        pts = [(w * 0.14, h * 0.24), (w * 0.92, h * 0.18), (w * 0.86, h * 0.76), (w * 0.08, h * 0.82)]
        # Hard offset comic shadow
        sh = [(x + 14, y + 14) for x, y in pts]
        c.polygon(sh, fill=INK)
        c.polygon(pts, fill=WHITE, outline=INK, width=7.0)
    elif style == "sparkle_corner":
        # Decorative corner sparkle frame for shoujo speech bubbles
        pts = [(w * 0.12, h * 0.18), (w * 0.88, h * 0.18), (w * 0.88, h * 0.82), (w * 0.12, h * 0.82)]
        c.polygon(pts, fill=(255, 255, 255, 235), outline=INK, width=4.0)
        for sx, sy, sr in [(w * 0.13, h * 0.20, 62), (w * 0.87, h * 0.80, 68), (w * 0.20, h * 0.15, 28), (w * 0.80, h * 0.85, 30)]:
            c.polygon(sparkle4_points(sx, sy, sr * 0.82, sr, 0.16), fill=YELLOW_GOLD, outline=INK, width=3.5)
    elif style == "rough_oval":
        base = [(cx + rx * math.cos(2 * math.pi * i / 72), cy + ry * math.sin(2 * math.pi * i / 72)) for i in range(72)]
        pts = wobble_closed_loop(base, amp=7.0, freq=9.0, seed=seed)
        c.polygon(pts, fill=WHITE, outline=INK, width=7.5)
        # Double hand-ink accent arc
        arc_pts = pts[4:22]
        c.tapered_stroke([(x + 6, y + 6) for x, y in arc_pts], 4.5, color=INK, profile="spindle")
    elif style == "tremble":
        n = 96
        pts = []
        for i in range(n):
            th = 2 * math.pi * i / n
            vib = 1.0 + (0.045 if i % 2 == 0 else -0.045) + rng.uniform(-0.015, 0.015)
            pts.append((cx + rx * vib * math.cos(th), cy + ry * vib * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=5.5)
    elif style == "spike_shout_mono":
        n = 22
        pts = []
        for i in range(n * 2):
            th = 2 * math.pi * i / (n * 2)
            fac = rng.uniform(1.06, 1.24) if i % 2 == 0 else rng.uniform(0.68, 0.80)
            pts.append((cx + rx * fac * math.cos(th), cy + ry * fac * math.sin(th)))
        c.polygon(pts, fill=WHITE, outline=INK, width=9.0)
        # Inner tension lines
        for i in range(0, n * 2, 4):
            p_in = pts[i + 1]
            dx, dy = cx - p_in[0], cy - p_in[1]
            c.tapered_stroke([p_in, (p_in[0] + dx * 0.16, p_in[1] + dy * 0.16)], 4.0, color=INK, profile="comet")
    elif style == "invert_black":
        n = 30
        pts = []
        for i in range(n * 2):
            th = 2 * math.pi * i / (n * 2)
            fac = rng.uniform(1.02, 1.15) if i % 2 == 0 else rng.uniform(0.84, 0.92)
            pts.append((cx + rx * fac * math.cos(th), cy + ry * fac * math.sin(th)))
        c.polygon(pts, fill=INK, outline=WHITE, width=9.0)
    elif style == "whisper_dash":
        n = 64
        base = [(cx + rx * math.cos(2 * math.pi * i / n), cy + ry * math.sin(2 * math.pi * i / n)) for i in range(n)]
        c.polygon(base, fill=(255, 255, 255, 238))
        for i in range(0, n, 2):
            seg = [base[i], base[(i + 1) % n]]
            c.polyline(seg, color=INK, width=5.5)
    elif style == "narration":
        x0, y0, x1, y1 = w * 0.09, h * 0.16, w * 0.91, h * 0.84
        c.polygon([(x0, y0), (x1, y0), (x1, y1), (x0, y1)], fill=WHITE, outline=INK, width=7.5)
        c.polygon([(x0 + 16, y0 + 16), (x1 - 16, y0 + 16), (x1 - 16, y1 - 16), (x0 + 16, y1 - 16)], fill=None, outline=INK, width=2.8)
    elif style == "frame_crack":
        # Comic panel breaking crack lines at corners
        cracks = [
            [(w * 0.08, h * 0.12), (w * 0.22, h * 0.24), (w * 0.18, h * 0.36), (w * 0.34, h * 0.44)],
            [(w * 0.22, h * 0.24), (w * 0.36, h * 0.19), (w * 0.46, h * 0.27)],
            [(w * 0.92, h * 0.88), (w * 0.78, h * 0.74), (w * 0.82, h * 0.60), (w * 0.66, h * 0.54)],
            [(w * 0.78, h * 0.74), (w * 0.64, h * 0.82), (w * 0.54, h * 0.72)],
        ]
        for path in cracks:
            # White outer backing then crisp black crack
            c.polyline(path, color=WHITE, width=14.0)
            c.tapered_stroke(path, 9.0, color=INK, profile="comet")
        # Debris shards
        for sx, sy, sr in [(w * 0.28, h * 0.32, 18), (w * 0.72, h * 0.66, 22), (w * 0.38, h * 0.28, 12), (w * 0.62, h * 0.74, 14)]:
            poly = [(sx + sr * math.cos(a), sy + sr * math.sin(a)) for a in (0.2, 2.1, 4.3)]
            c.polygon(poly, fill=INK, outline=WHITE, width=3.0)
    elif style == "memory_frame":
        # Soft dark faded memory frame (rendered as PNG)
        c.svg = None
        y, x = np.mgrid[0:h, 0:w].astype(np.float32)
        dx = np.minimum(x, w - 1 - x) / (w * 0.14)
        dy = np.minimum(y, h - 1 - y) / (h * 0.16)
        edge = np.minimum(dx, dy)
        alpha = np.clip(1.0 - edge, 0.0, 1.0) ** 1.4
        rgba = np.zeros((h, w, 4), dtype=np.uint8)
        rgba[..., 0:3] = 14
        rgba[..., 3] = (alpha * 235).astype(np.uint8)
        return Image.fromarray(rgba, "RGBA"), None
    return c.finalize()


def draw_emotion_symbol(w: int, h: int, kind: str) -> Tuple[Image.Image, Optional[str]]:
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    if kind == "sweat_single":
        pts = droplet_points(cx, cy, w * 0.24, h * 0.39)
        c.polygon(pts, fill=CYAN_SWEAT, outline=INK, width=12.0)
        # Juicy white specular crescent
        spec = quad_bezier((cx - w * 0.08, cy + h * 0.04), (cx - w * 0.13, cy + h * 0.17), (cx - w * 0.03, cy + h * 0.24), 16)
        c.tapered_stroke(spec, 16.0, color=WHITE, profile="spindle")
        c.circle(cx - w * 0.05, cy - h * 0.08, 11, fill=WHITE)
    elif kind == "sweat_triple":
        specs = [(cx - 75, cy - 35, 58, 92, -28), (cx + 28, cy + 12, 46, 76, -12), (cx + 112, cy + 72, 34, 58, 8)]
        for x0, y0, rx, ry, ang in specs:
            pts = droplet_points(x0, y0, rx, ry, ang)
            c.polygon(pts, fill=CYAN_SWEAT, outline=INK, width=9.0)
            c.circle(x0 - rx * 0.22, y0 + ry * 0.22, rx * 0.2, fill=WHITE)
    elif kind in ("anger_red", "anger_mono"):
        fill_c = RED if kind == "anger_red" else WHITE
        # Classic 4-quadrant anime cross-vein mark
        arm = w * 0.34
        gap = w * 0.06
        bend = w * 0.13
        quads = [
            [(cx - gap, cy - arm), (cx - bend, cy - bend), (cx - arm, cy - gap)],
            [(cx + gap, cy - arm), (cx + bend, cy - bend), (cx + arm, cy - gap)],
            [(cx - gap, cy + arm), (cx - bend, cy + bend), (cx - arm, cy + gap)],
            [(cx + gap, cy + arm), (cx + bend, cy + bend), (cx + arm, cy + gap)],
        ]
        for q in quads:
            curve = quad_bezier(q[0], q[1], q[2], 24)
            # Thick white sticker halo first, then black ink outline, then inner color
            c.polyline(curve, color=WHITE, width=42.0)
            c.polyline(curve, color=INK, width=28.0)
            if kind == "anger_red":
                c.polyline(curve, color=fill_c, width=14.0)
    elif kind == "excl":
        bar = [(cx - 38, h * 0.10), (cx + 42, h * 0.10), (cx + 22, h * 0.62), (cx - 22, h * 0.62)]
        bar = rotate_pts(bar, cx, cy, 8)
        c.polygon(bar, fill=WHITE, outline=WHITE, width=26.0)
        c.polygon(bar, fill=RED, outline=INK, width=11.0)
        c.circle(cx - 12, h * 0.80, 34, fill=WHITE, outline=WHITE, width=18.0)
        c.circle(cx - 12, h * 0.80, 34, fill=RED, outline=INK, width=11.0)
    elif kind == "double_excl":
        for dx, ang in [(-72, -7), (72, 11)]:
            bar = [(cx + dx - 32, h * 0.12), (cx + dx + 32, h * 0.12), (cx + dx + 18, h * 0.62), (cx + dx - 18, h * 0.62)]
            bar = rotate_pts(bar, cx + dx, cy, ang)
            c.polygon(bar, fill=WHITE, outline=WHITE, width=22.0)
            c.polygon(bar, fill=RED, outline=INK, width=10.0)
            dot_x = cx + dx - math.sin(math.radians(ang)) * h * 0.28
            c.circle(dot_x, h * 0.80, 28, fill=WHITE, outline=WHITE, width=16.0)
            c.circle(dot_x, h * 0.80, 28, fill=RED, outline=INK, width=10.0)
    elif kind == "quest":
        hook = cubic_bezier((cx - 88, h * 0.30), (cx - 70, h * 0.08), (cx + 108, h * 0.08), (cx + 92, h * 0.34), 24)
        hook += cubic_bezier((cx + 92, h * 0.34), (cx + 80, h * 0.48), (cx - 4, h * 0.48), (cx - 4, h * 0.62), 20)[1:]
        c.polyline(hook, color=WHITE, width=68.0)
        c.polyline(hook, color=INK, width=48.0)
        c.polyline(hook, color=YELLOW_GOLD, width=26.0)
        c.circle(cx - 4, h * 0.80, 32, fill=WHITE, outline=WHITE, width=18.0)
        c.circle(cx - 4, h * 0.80, 32, fill=YELLOW_GOLD, outline=INK, width=11.0)
    elif kind == "interrobang":
        # Left "!" and right "?"
        bar = rotate_pts([(cx - 125, h * 0.14), (cx - 65, h * 0.14), (cx - 80, h * 0.62), (cx - 110, h * 0.62)], cx - 95, cy, -6)
        c.polygon(bar, fill=WHITE, outline=WHITE, width=20.0)
        c.polygon(bar, fill=RED, outline=INK, width=10.0)
        c.circle(cx - 88, h * 0.80, 26, fill=RED, outline=INK, width=10.0)
        hook = cubic_bezier((cx + 12, h * 0.30), (cx + 22, h * 0.10), (cx + 160, h * 0.10), (cx + 148, h * 0.35), 20)
        hook += cubic_bezier((cx + 148, h * 0.35), (cx + 138, h * 0.48), (cx + 76, h * 0.48), (cx + 76, h * 0.62), 18)[1:]
        c.polyline(hook, color=WHITE, width=56.0)
        c.polyline(hook, color=INK, width=40.0)
        c.polyline(hook, color=ORANGE_FIRE, width=20.0)
        c.circle(cx + 76, h * 0.80, 26, fill=ORANGE_FIRE, outline=INK, width=10.0)
    elif kind == "bulb":
        # Rays around lightbulb
        for i in range(8):
            th = math.radians(-200 + i * 31.4)
            p0 = (cx + 145 * math.cos(th), cy - 35 + 145 * math.sin(th))
            p1 = (cx + 205 * math.cos(th), cy - 35 + 205 * math.sin(th))
            c.tapered_stroke([p0, p1], 16.0, color=YELLOW_GOLD, profile="spindle")
            c.tapered_stroke([p0, p1], 8.0, color=INK, profile="spindle")
        c.circle(cx, cy - 35, 108, fill=YELLOW_GOLD, outline=INK, width=11.0)
        c.polygon([(cx - 56, cy + 52), (cx + 56, cy + 52), (cx + 42, cy + 125), (cx - 42, cy + 125)], fill=YELLOW_GOLD, outline=INK, width=10.0)
        c.polygon([(cx - 44, cy + 125), (cx + 44, cy + 125), (cx + 36, cy + 178), (cx - 36, cy + 178)], fill=(190, 198, 210, 255), outline=INK, width=10.0)
        # Filament + gloss
        c.polyline([(cx - 28, cy + 100), (cx - 28, cy - 10), (cx - 10, cy - 32), (cx + 10, cy - 10), (cx + 28, cy - 32), (cx + 28, cy + 100)], color=INK, width=7.0)
        c.tapered_stroke(quad_bezier((cx - 72, cy - 60), (cx - 65, cy - 102), (cx - 26, cy - 112), 14), 16.0, color=WHITE, profile="spindle")
    elif kind == "gloom_lines":
        # Vertical gloomy forehead lines
        xs = [w * (0.16 + i * 0.085) for i in range(9)]
        for i, x0 in enumerate(xs):
            top = h * (0.08 + (i % 3) * 0.05)
            bot = h * (0.86 - (i % 2) * 0.14)
            pts = [(x0, top + (bot - top) * t) for t in (0, 0.3, 0.7, 1.0)]
            c.tapered_stroke(pts, 14.0 if i % 2 == 0 else 9.0, color=BLUE_GLOOM if i % 2 == 0 else INK, profile="comet")
    elif kind == "soul":
        # Ectoplasm escaping soul
        body = cubic_bezier((cx, h * 0.10), (cx + 135, h * 0.12), (cx + 120, h * 0.48), (cx + 55, h * 0.62), 24)
        body += cubic_bezier((cx + 55, h * 0.62), (cx + 12, h * 0.72), (cx + 10, h * 0.86), (cx - 20, h * 0.92), 18)[1:]
        body += cubic_bezier((cx - 20, h * 0.92), (cx - 35, h * 0.78), (cx - 75, h * 0.64), (cx - 110, h * 0.44), 20)[1:]
        body += cubic_bezier((cx - 110, h * 0.44), (cx - 125, h * 0.18), (cx - 70, h * 0.10), (cx, h * 0.10), 20)[1:]
        c.polygon(body, fill=(238, 248, 255, 240), outline=INK, width=10.0)
        # Cute vacant face
        c.circle(cx - 32, h * 0.34, 10, fill=INK)
        c.circle(cx + 32, h * 0.34, 10, fill=INK)
        c.ellipse(cx, h * 0.43, 18, 13, fill=INK)
    elif kind == "steam_puff":
        # Angry nose/head puff cloud
        c.tapered_stroke([(w * 0.12, h * 0.78), (w * 0.32, h * 0.60)], 14.0, color=INK, profile="reverse")
        c.tapered_stroke([(w * 0.18, h * 0.86), (w * 0.38, h * 0.68)], 11.0, color=INK, profile="reverse")
        lobes = [(w * 0.56, h * 0.44, 96), (w * 0.72, h * 0.34, 78), (w * 0.44, h * 0.34, 68), (w * 0.68, h * 0.56, 68), (w * 0.46, h * 0.54, 62)]
        for lx, ly, lr in lobes:
            c.circle(lx, ly, lr, fill=INK)
        for lx, ly, lr in lobes:
            c.circle(lx, ly, lr - 11, fill=WHITE)
    elif kind == "silence_dots":
        for i, dx in enumerate([-135, 0, 135]):
            c.circle(cx + dx, cy, 42, fill=WHITE, outline=WHITE, width=14.0)
            c.circle(cx + dx, cy, 34, fill=INK)
    elif kind == "curse_swirl":
        # Tangled angry/gloom scribble ball
        pts = []
        steps = 220
        for i in range(steps):
            t = i / steps * 10.0 * math.pi
            r = (w * 0.32) * (0.35 + 0.65 * abs(math.sin(t * 0.37))) * (0.7 + 0.3 * math.cos(t * 1.13))
            pts.append((cx + r * math.cos(t), cy + r * math.sin(t)))
        c.polyline(pts, color=WHITE, width=22.0)
        c.polyline(pts, color=PURPLE_AURA, width=12.0)
        c.polyline(pts, color=INK, width=6.5)
    return c.finalize()


def draw_sparkle_decor(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    if kind == "sparkle_4pt":
        items = [(cx - 35, cy - 10, 145, 180, YELLOW_GOLD), (cx + 125, cy - 110, 68, 86, WHITE), (cx + 95, cy + 125, 52, 66, YELLOW_GOLD), (cx - 155, cy + 110, 42, 54, WHITE)]
        for x, y, rx, ry, col in items:
            c.polygon(sparkle4_points(x, y, rx, ry, 0.15), fill=col, outline=INK, width=7.0)
    elif kind == "cross_glint":
        for x, y, r in [(cx, cy, 200), (cx - 135, cy - 120, 88), (cx + 140, cy + 105, 96)]:
            c.polygon(sparkle4_points(x, y, r * 0.68, r, 0.08), fill=WHITE, outline=INK, width=4.5)
            c.circle(x, y, r * 0.12, fill=WHITE)
    elif kind == "sakura":
        petals = [(cx - 105, cy - 95, 78, -32), (cx + 95, cy - 65, 68, 42), (cx - 15, cy + 25, 86, 18), (cx + 115, cy + 125, 58, -58), (cx - 125, cy + 115, 54, 72)]
        for x, y, sz, ang in petals:
            pts = sakura_petal_points(x, y, sz, ang)
            c.polygon(pts, fill=PINK_SOFT, outline=(215, 88, 128, 255), width=5.5)
            # Inner soft white vein highlight
            pts_in = sakura_petal_points(x, y, sz * 0.55, ang)
            c.polygon(pts_in, fill=(255, 226, 236, 200))
    elif kind == "rose_petals":
        petals = [(cx - 90, cy - 85, 82, -25), (cx + 95, cy - 40, 74, 48), (cx - 20, cy + 55, 88, 15), (cx + 115, cy + 130, 56, -40)]
        for x, y, sz, ang in petals:
            base = [(x + sz * 0.85 * math.cos(t), y + sz * 0.62 * math.sin(t)) for t in [2 * math.pi * i / 36 for i in range(36)]]
            pts = rotate_pts(wobble_closed_loop(base, sz * 0.12, 3.0, seed=int(x)), x, y, ang)
            c.polygon(pts, fill=(214, 34, 62, 245), outline=(120, 14, 30, 255), width=5.5)
            inner = rotate_pts(wobble_closed_loop([(x + sz * 0.45 * math.cos(t), y + sz * 0.30 * math.sin(t)) for t in [2 * math.pi * i / 24 for i in range(24)]], sz * 0.05, 3.0, seed=int(x)), x, y, ang)
            c.polygon(inner, fill=(248, 92, 118, 170))
    elif kind == "bubbles":
        specs = [(cx - 60, cy - 30, 108), (cx + 108, cy - 95, 68), (cx + 92, cy + 95, 84), (cx - 140, cy + 118, 48), (cx + 15, cy - 155, 36)]
        for x, y, r in specs:
            c.circle(x, y, r, fill=(210, 242, 255, 115), outline=INK, width=5.0)
            c.circle(x - r * 0.34, y - r * 0.34, r * 0.22, fill=WHITE)
            c.circle(x - r * 0.12, y - r * 0.52, r * 0.09, fill=WHITE)
    elif kind == "notes":
        # Double eighth note + single eighth note
        c.polygon([(cx - 88, cy - 125), (cx + 76, cy - 158), (cx + 76, cy - 115), (cx - 88, cy - 82)], fill=PINK, outline=INK, width=8.0)
        for nx, ny in [(cx - 82, cy + 72), (cx + 68, cy + 40)]:
            c.polyline([(nx + 32, ny - 10), (nx + 32, ny - 180)], color=INK, width=16.0)
            c.ellipse(nx, ny, 48, 36, fill=PINK, outline=INK, width=9.0, angle_deg=-22)
        # Small joyful secondary note
        c.polyline([(cx + 164, cy + 125), (cx + 164, cy + 18), (cx + 206, cy + 38)], color=INK, width=12.0)
        c.ellipse(cx + 142, cy + 132, 32, 24, fill=YELLOW_GOLD, outline=INK, width=7.5, angle_deg=-22)
    elif kind == "star_arc":
        arc = quad_bezier((w * 0.08, h * 0.78), (w * 0.44, h * 0.20), (w * 0.90, h * 0.22), 28)
        c.tapered_stroke(arc, 16.0, color=YELLOW_GOLD, profile="spindle")
        for idx in (4, 10, 16, 22, 26):
            px, py = arc[idx]
            sz = 26 + (idx % 3) * 18
            c.polygon(sparkle4_points(px + rng.uniform(-16, 16), py + rng.uniform(-16, 16), sz * 0.75, sz, 0.18), fill=WHITE, outline=INK, width=4.0)
    elif kind == "cute_stars":
        for x, y, ro, ang, col in [(cx - 45, cy - 20, 118, -18, YELLOW_GOLD), (cx + 118, cy - 95, 62, 16, PINK_SOFT), (cx + 95, cy + 112, 74, -8, YELLOW_GOLD), (cx - 135, cy + 115, 48, 28, CYAN_SWEAT)]:
            c.polygon(star_points(x, y, ro, ro * 0.45, 5, -90 + ang), fill=col, outline=INK, width=8.0)
    elif kind == "feather":
        # Graceful floating white feather
        quill = quad_bezier((w * 0.16, h * 0.86), (w * 0.46, h * 0.48), (w * 0.84, h * 0.14), 28)
        outline_l = cubic_bezier((w * 0.22, h * 0.78), (w * 0.26, h * 0.34), (w * 0.56, h * 0.12), (w * 0.84, h * 0.14), 24)
        outline_r = cubic_bezier((w * 0.84, h * 0.14), (w * 0.86, h * 0.44), (w * 0.62, h * 0.76), (w * 0.22, h * 0.78), 24)
        c.polygon(outline_l + outline_r[1:], fill=(252, 253, 255, 245), outline=INK, width=6.5)
        c.tapered_stroke(quill, 7.5, color=INK, profile="comet")
    elif kind == "glow_halo":
        c.svg = None
        y, x = np.mgrid[0:h, 0:w].astype(np.float32)
        rgba = np.zeros((h, w, 4), dtype=np.uint8)
        glow = np.zeros((h, w), dtype=np.float32)
        for gx, gy, gr, gi in [(0.50, 0.50, 0.38, 1.0), (0.28, 0.32, 0.20, 0.65), (0.74, 0.68, 0.22, 0.70), (0.72, 0.28, 0.14, 0.55)]:
            d2 = ((x / w - gx) ** 2 + (y / h - gy) ** 2) / (gr * gr)
            glow += gi * np.exp(-d2 * 2.8)
        glow = np.clip(glow, 0.0, 1.0)
        rgba[..., 0] = 255
        rgba[..., 1] = 252
        rgba[..., 2] = 236
        rgba[..., 3] = (glow * 245).astype(np.uint8)
        return Image.fromarray(rgba, "RGBA"), None
    return c.finalize()


# ===========================================================================
# Drawing Recipes — Zone 2: Monochrome Manga Extras (02_manga_monochrome)
# ===========================================================================
def draw_mono_invert_fx(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    if kind == "white_cross":
        # Pure white radiant impact cross with subtle black thin keyline
        c.polygon(sparkle4_points(cx, cy, w * 0.44, h * 0.46, 0.07), fill=WHITE, outline=(14, 14, 18, 90), width=2.5)
        c.polygon(sparkle4_points(cx, cy, w * 0.28, h * 0.28, 0.10, angle_deg=45), fill=WHITE)
        c.circle(cx, cy, w * 0.075, fill=WHITE)
    elif kind == "white_burst":
        for i in range(44):
            th = 2 * math.pi * i / 44 + rng.uniform(-0.03, 0.03)
            r1 = w * rng.uniform(0.06, 0.14)
            r2 = w * rng.uniform(0.32, 0.48)
            ca, sa = math.cos(th), math.sin(th)
            pts = [(cx + ca * r1, cy + sa * r1), (cx + ca * r2, cy + sa * r2)]
            c.tapered_stroke(pts, rng.uniform(6.0, 18.0), color=WHITE, profile="comet")
    elif kind == "ink_splatter":
        for _ in range(55):
            ang = rng.uniform(0, 2 * math.pi)
            dist = (rng.random() ** 0.7) * w * 0.42
            x = cx + math.cos(ang) * dist
            y = cy + math.sin(ang) * dist
            r = rng.uniform(4.0, 28.0) * (1.15 - dist / (w * 0.5))
            if rng.random() < 0.55:
                c.circle(x, y, max(3.0, r), fill=INK)
            else:
                pts = droplet_points(x, y, max(3.5, r * 0.7), max(6.0, r * 1.4), angle_deg=math.degrees(ang) - 90)
                c.polygon(pts, fill=INK)
    elif kind == "brush_slash":
        # Dramatic katana / impact diagonal dry-brush stroke
        main = quad_bezier((w * 0.08, h * 0.84), (w * 0.48, h * 0.46), (w * 0.92, h * 0.14), 32)
        c.tapered_stroke(main, 52.0, color=INK, profile="spindle")
        for off, mw in [(-24, 14.0), (26, 12.0), (-38, 7.0), (40, 6.0)]:
            sub = [(x + off * 0.7, y + off) for x, y in main[3:-3]]
            c.tapered_stroke(sub, mw, color=INK, profile="spindle")
    elif kind == "forehead_shadow":
        # Dense vertical manga forehead doom shadow gradient
        for i in range(64):
            x0 = w * (0.06 + 0.88 * i / 63.0)
            length = h * rng.uniform(0.52, 0.88)
            pts = [(x0, h * 0.04), (x0, h * 0.04 + length * 0.5), (x0, h * 0.04 + length)]
            c.tapered_stroke(pts, rng.uniform(5.5, 13.0), color=INK, profile="comet")
    elif kind == "lightning_bw":
        bolt = [(w * 0.58, h * 0.06), (w * 0.34, h * 0.44), (w * 0.54, h * 0.44), (w * 0.28, h * 0.94), (w * 0.70, h * 0.48), (w * 0.50, h * 0.48)]
        c.polygon(bolt, fill=WHITE, outline=INK, width=12.0)
    elif kind == "white_sparkle_group":
        for x, y, r in [(cx - 60, cy - 40, 120), (cx + 100, cy - 90, 74), (cx + 80, cy + 95, 86), (cx - 130, cy + 105, 52), (cx + 15, cy + 10, 42)]:
            c.polygon(sparkle4_points(x, y, r * 0.72, r, 0.13), fill=WHITE, outline=(14, 14, 18, 70), width=2.5)
    elif kind == "black_void_brush":
        # Heavy expressive brushed ink blotch for dramatic monochrome background
        for i in range(18):
            y0 = h * (0.14 + 0.72 * i / 17.0)
            x_l = w * rng.uniform(0.06, 0.20)
            x_r = w * rng.uniform(0.80, 0.94)
            pts = [(x_l, y0), ((x_l + x_r) * 0.5, y0 + rng.uniform(-14, 14)), (x_r, y0)]
            c.tapered_stroke(pts, rng.uniform(34.0, 62.0), color=INK, profile="ink")
    return c.finalize()


# ===========================================================================
# Drawing Recipes — Zone 3: Mature Monochrome Doujin Effects (03_mature_effects)
# Strictly compliant abstract manga effects, strokes, droplets, & classic censors
# ===========================================================================
def draw_blush_heat(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    rng = random.Random(seed)
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    if kind in ("slash_l", "slash_r"):
        sign = 1 if kind == "slash_l" else -1
        # Authentic G-pen tapered diagonal cheek blush strokes curving along cheek contour
        n = 9
        for i in range(n):
            t = (i / (n - 1)) - 0.5
            bx = cx + t * w * 0.64
            by = cy + (t * t) * h * 0.18
            length = h * (0.42 - 0.18 * abs(t) + rng.uniform(-0.04, 0.04))
            dx = sign * length * 0.34
            dy = length * 0.88
            p0 = (bx + dx * 0.5, by - dy * 0.5)
            p1 = (bx + sign * 8, by)
            p2 = (bx - dx * 0.5, by + dy * 0.5)
            pts = quad_bezier(p0, p1, p2, 12)
            c.tapered_stroke(pts, rng.uniform(9.0, 14.5), color=INK, profile="spindle")
    elif kind == "cross_heavy":
        # Dense embarrassed cross-hatched manga blush
        for angle_sign in (1, -1):
            n = 11 if angle_sign == 1 else 7
            for i in range(n):
                t = (i / (n - 1)) - 0.5
                bx = cx + t * w * 0.66
                by = cy + (t * t) * h * 0.14
                length = h * (0.44 - 0.22 * abs(t))
                dx = angle_sign * length * 0.38
                dy = length * 0.78
                pts = [(bx + dx * 0.5, by - dy * 0.5), (bx, by), (bx - dx * 0.5, by + dy * 0.5)]
                c.tapered_stroke(pts, 11.0 if angle_sign == 1 else 7.5, color=INK, profile="spindle")
    elif kind == "tone_oval":
        return make_gradient_halftone(w, mode="oval_blush", pitch=12), None
    elif kind == "soft_pink":
        return make_soft_blush_oval(w, (255, 102, 134), max_alpha=185), None
    elif kind == "soft_mono":
        return make_soft_blush_oval(w, (40, 40, 46), max_alpha=145), None
    elif kind == "heat_steam":
        # Three rising wavy heat steam lines
        for x_off, scale_h, amp in [(-115, 0.72, 22), (0, 0.86, 28), (115, 0.68, 20)]:
            pts = []
            for i in range(36):
                t = i / 35.0
                y = h * (0.86 - t * scale_h)
                x = cx + x_off + math.sin(t * math.pi * 3.0 + x_off * 0.02) * amp
                pts.append((x, y))
            c.tapered_stroke(pts, 13.0, color=INK, profile="spindle")
    elif kind == "breath_puff":
        # Classic doujinshi warm breath / sigh puff bubble (translucent white fill + crisp ink outline)
        base = [(cx + 150 * math.cos(2 * math.pi * i / 48), cy - 18 + 102 * math.sin(2 * math.pi * i / 48)) for i in range(48)]
        pts = wobble_closed_loop(base, amp=12.0, freq=5.0, seed=seed)
        c.polygon(pts, fill=(255, 255, 255, 222), outline=INK, width=7.0)
        # Tiny trailing breath puffs
        c.ellipse(cx - 148, cy + 115, 42, 30, fill=(255, 255, 255, 215), outline=INK, width=6.0, angle_deg=-22)
        c.ellipse(cx - 196, cy + 162, 20, 15, fill=(255, 255, 255, 210), outline=INK, width=5.0, angle_deg=-28)
        # Soft inner vapour wisps
        c.tapered_stroke(quad_bezier((cx - 72, cy - 28), (cx - 10, cy - 52), (cx + 68, cy - 22), 14), 5.5, color=(150, 155, 165, 165), profile="spindle")
    return c.finalize()


def draw_mature_heart(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.52

    if kind == "solid_black":
        pts = heart_points(cx, cy, w * 0.36, angle_deg=-8, wobble=0.04, seed=seed)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=20.0)
        c.polygon(pts, fill=INK)
        # Crisp manga white gloss arc
        spec = quad_bezier((cx - 95, cy - 82), (cx - 115, cy - 35), (cx - 82, cy + 5), 14)
        c.tapered_stroke(spec, 14.0, color=WHITE, profile="spindle")
    elif kind == "solid_pink":
        pts = heart_points(cx, cy, w * 0.36, angle_deg=-6, wobble=0.03, seed=seed)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=18.0)
        c.polygon(pts, fill=PINK, outline=INK, width=11.0)
        spec = quad_bezier((cx - 92, cy - 82), (cx - 112, cy - 38), (cx - 78, cy - 2), 14)
        c.tapered_stroke(spec, 16.0, color=WHITE, profile="spindle")
        c.circle(cx - 58, cy - 102, 11, fill=WHITE)
    elif kind == "outline":
        pts = heart_points(cx, cy, w * 0.35, angle_deg=6, wobble=0.05, seed=seed)
        c.polygon(pts, fill=None, outline=WHITE, width=28.0)
        c.polygon(pts, fill=None, outline=INK, width=14.0)
    elif kind == "double":
        p1 = heart_points(cx - 66, cy + 28, w * 0.25, angle_deg=-16, wobble=0.04, seed=seed)
        p2 = heart_points(cx + 76, cy - 42, w * 0.21, angle_deg=14, wobble=0.04, seed=seed + 1)
        c.polygon(p1, fill=WHITE, outline=WHITE, width=22.0)
        c.polygon(p2, fill=WHITE, outline=WHITE, width=22.0)
        c.polygon(p1, fill=INK, outline=INK, width=4.0)
        c.polygon(p2, fill=WHITE, outline=INK, width=11.0)
        c.tapered_stroke(quad_bezier((cx - 120, cy - 18), (cx - 132, cy + 16), (cx - 108, cy + 44), 12), 11.0, color=WHITE, profile="spindle")
    elif kind == "broken":
        pts = heart_points(cx, cy, w * 0.36, angle_deg=0, wobble=0.03, seed=seed)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=20.0)
        c.polygon(pts, fill=INK)
        crack = [(cx + 4, cy - 125), (cx - 26, cy - 48), (cx + 24, cy + 8), (cx - 18, cy + 78), (cx + 6, cy + 160)]
        c.polyline(crack, color=WHITE, width=18.0)
    elif kind == "float_cluster":
        specs = [
            (cx - 88, cy + 56, 78, -18, INK),
            (cx + 72, cy - 68, 66, 15, WHITE),
            (cx + 120, cy + 72, 48, 24, INK),
            (cx - 12, cy - 135, 42, -10, INK),
            (cx - 142, cy - 72, 34, -26, WHITE),
        ]
        for x, y, sc, ang, fc in specs:
            pts = heart_points(x, y, sc, angle_deg=ang, wobble=0.05, seed=int(x))
            c.polygon(pts, fill=WHITE, outline=WHITE, width=16.0)
            c.polygon(pts, fill=fc, outline=INK, width=8.0)
    elif kind == "pulse_ring":
        # Heartbeat pulsing concentric heart + ripple arcs
        for scale, w_line in [(0.42, 7.0), (0.33, 9.0)]:
            pts = heart_points(cx, cy, w * scale, angle_deg=0, steps=72)
            # Draw segmented pulse arcs
            for start in (4, 24, 42, 58):
                seg = pts[start : start + 11]
                c.tapered_stroke(seg, w_line, color=INK, profile="spindle")
        core = heart_points(cx, cy, w * 0.22, angle_deg=0, wobble=0.03, seed=seed)
        c.polygon(core, fill=WHITE, outline=WHITE, width=18.0)
        c.polygon(core, fill=INK)
        c.circle(cx - 32, cy - 28, 10, fill=WHITE)
    elif kind == "dizzy_twin":
        # Tilted dizzy hearts + cute mini sparkles
        p1 = heart_points(cx - 56, cy - 12, 92, angle_deg=-24, wobble=0.05, seed=seed)
        p2 = heart_points(cx + 74, cy + 52, 68, angle_deg=26, wobble=0.05, seed=seed + 2)
        c.polygon(p1, fill=WHITE, outline=WHITE, width=18.0)
        c.polygon(p1, fill=INK)
        c.polygon(p2, fill=WHITE, outline=WHITE, width=16.0)
        c.polygon(p2, fill=WHITE, outline=INK, width=10.0)
        for sx, sy, sr in [(cx + 88, cy - 102, 42), (cx - 128, cy + 108, 34), (cx + 156, cy - 22, 24)]:
            c.polygon(sparkle4_points(sx, sy, sr * 0.72, sr, 0.16), fill=WHITE, outline=INK, width=5.5)
    elif kind == "pupil_glow":
        # Alluring glowing heart pupil highlight overlay (white/pink luminous heart)
        c.svg = None
        base = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        dr = ImageDraw.Draw(base, "RGBA")
        outer = heart_points(cx, cy, w * 0.34, angle_deg=0, steps=80)
        dr.polygon(outer, fill=(255, 110, 175, 220))
        glow = base.filter(ImageFilter.GaussianBlur(radius=22))
        inner = MangaCanvas(w, h, ss=2, record_svg=False)
        inner.polygon(heart_points(cx, cy, w * 0.28, angle_deg=0), fill=(255, 185, 218, 245))
        inner.polygon(heart_points(cx, cy, w * 0.19, angle_deg=0), fill=(255, 255, 255, 255))
        inner.circle(cx - 42, cy - 42, 16, fill=WHITE)
        inner_img, _ = inner.finalize()
        return Image.alpha_composite(glow, inner_img), None
    return c.finalize()


def draw_sweat_gloss(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    def glossy_drop(x, y, rx, ry, ang=0.0, outline_w=9.5):
        pts = droplet_points(x, y, rx, ry, ang)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=outline_w + 8.0)
        c.polygon(pts, fill=(248, 250, 255, 245), outline=INK, width=outline_w)
        # Subtle lower shading crescent + crisp inner wet contour (no stray dark dot)
        rad = math.radians(ang)
        ca, sa = math.cos(rad), math.sin(rad)
        def loc(lx, ly):
            return (x + lx * ca - ly * sa, y + lx * sa + ly * ca)
        sh = quad_bezier(loc(-rx * 0.48, ry * 0.28), loc(0, ry * 0.68), loc(rx * 0.46, ry * 0.24), 14)
        c.tapered_stroke(sh, max(3.5, rx * 0.14), color=(14, 14, 18, 130), profile="spindle")
        # Clean inner highlight reflection stroke on upper-left cheek of droplet
        hi = quad_bezier(loc(-rx * 0.42, ry * 0.05), loc(-rx * 0.36, -ry * 0.20), loc(-rx * 0.16, -ry * 0.38), 12)
        c.tapered_stroke(hi, max(3.0, rx * 0.12), color=(190, 200, 214, 150), profile="spindle")

    if kind == "single_gloss":
        glossy_drop(cx, cy, w * 0.22, h * 0.36, 0.0, 12.0)
    elif kind == "cluster_dense":
        specs = [(cx - 72, cy - 68, 42, 68, -12), (cx + 68, cy - 35, 36, 58, 10), (cx - 18, cy + 52, 48, 76, -4), (cx + 115, cy + 88, 28, 46, 16), (cx - 122, cy + 92, 26, 42, -18), (cx + 22, cy - 135, 22, 36, 6)]
        for x, y, rx, ry, ang in specs:
            glossy_drop(x, y, rx, ry, ang, 7.5)
    elif kind == "splash_arc":
        arc_specs = [(w * 0.18, h * 0.74, 48, 86, 42), (w * 0.38, h * 0.48, 36, 66, 56), (w * 0.60, h * 0.30, 28, 52, 72), (w * 0.80, h * 0.22, 20, 38, 84)]
        for x, y, rx, ry, ang in arc_specs:
            glossy_drop(x, y, rx, ry, ang, 7.0)
        # Dynamic motion trail streak
        trail = quad_bezier((w * 0.12, h * 0.82), (w * 0.42, h * 0.38), (w * 0.86, h * 0.18), 24)
        c.tapered_stroke(trail, 5.5, color=INK, profile="spindle")
    elif kind == "trickle_vert":
        # Vertical elongated sweat trickle line ending in plump bead
        trail = cubic_bezier((cx, h * 0.08), (cx + 18, h * 0.32), (cx - 14, h * 0.56), (cx, h * 0.72), 24)
        c.polyline(trail, color=WHITE, width=20.0)
        c.tapered_stroke(trail, 11.0, color=INK, profile="reverse")
        glossy_drop(cx, h * 0.78, 42, 64, 0.0, 9.5)
    elif kind == "strand_gloss":
        # Abstract fine gossamer liquid highlight strands + glossy beads (pure geometric manga accent)
        s1 = cubic_bezier((w * 0.14, h * 0.24), (w * 0.38, h * 0.48), (w * 0.62, h * 0.52), (w * 0.86, h * 0.76), 28)
        s2 = cubic_bezier((w * 0.18, h * 0.34), (w * 0.44, h * 0.58), (w * 0.64, h * 0.44), (w * 0.82, h * 0.64), 28)
        for s in (s1, s2):
            c.polyline(s, color=WHITE, width=15.0)
            c.tapered_stroke(s, 7.5, color=INK, profile="ink")
            c.tapered_stroke(s, 3.0, color=WHITE, profile="spindle")
        for bx, by, br in [(w * 0.42, h * 0.49, 14), (w * 0.66, h * 0.56, 11), (w * 0.28, h * 0.36, 9)]:
            c.circle(bx, by, br, fill=WHITE, outline=INK, width=4.5)
    elif kind == "mist_spray":
        rng = random.Random(seed)
        for _ in range(28):
            ang = rng.uniform(-0.8, 0.8)
            dist = rng.uniform(40, 210)
            x = cx + math.cos(ang) * dist * 0.9 - 60
            y = cy + math.sin(ang) * dist
            r = rng.uniform(5.0, 17.0)
            c.circle(x, y, r, fill=WHITE, outline=INK, width=4.5)
    elif kind == "gloss_crescent":
        # Pure white manga liquid/skin crescent highlight bar
        arc = quad_bezier((w * 0.18, h * 0.68), (w * 0.44, h * 0.26), (w * 0.82, h * 0.32), 28)
        c.tapered_stroke(arc, 44.0, color=WHITE, profile="spindle")
        c.circle(w * 0.82, h * 0.46, 18, fill=WHITE)
    elif kind == "gloss_dots_pair":
        c.ellipse(cx - 58, cy - 18, 62, 34, fill=WHITE, angle_deg=-26)
        c.ellipse(cx + 68, cy + 44, 34, 20, fill=WHITE, angle_deg=-26)
        c.circle(cx + 118, cy + 68, 12, fill=WHITE)
    return c.finalize()


def draw_tremble_dizzy(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5

    if kind == "arc_short":
        for dx, mw in [(-34, 12.0), (34, 8.5)]:
            pts = []
            for i in range(40):
                t = i / 39.0
                y = h * (0.16 + t * 0.68)
                curve = math.sin(t * math.pi) * 46.0
                wiggle = math.sin(t * math.pi * 6.0) * 11.0
                pts.append((cx + dx - curve + wiggle, y))
            c.tapered_stroke(pts, mw, color=INK, profile="spindle")
    elif kind == "arc_intense":
        # High-frequency intense manga shiver jagged dual lines
        for dx, mw in [(-42, 11.5), (14, 9.0), (62, 6.5)]:
            pts = []
            for i in range(56):
                t = i / 55.0
                y = h * (0.10 + t * 0.80)
                curve = math.sin(t * math.pi) * 38.0
                zig = (16.0 if i % 2 == 0 else -16.0) * math.sin(t * math.pi)
                pts.append((cx + dx - curve + zig, y))
            c.tapered_stroke(pts, mw, color=INK, profile="spindle")
    elif kind == "vert_shiver":
        for dx in (-110, 0, 110):
            pts = []
            for i in range(48):
                t = i / 47.0
                y = h * (0.12 + t * 0.76)
                x = cx + dx + math.sin(t * math.pi * 8.0 + dx) * 16.0
                pts.append((x, y))
            c.tapered_stroke(pts, 11.0, color=INK, profile="spindle")
    elif kind == "dizzy_spiral":
        # Classic manga mosquito-coil spiral (ぐるぐる目/眩晕圈)
        pts = []
        turns = 3.6
        steps = 180
        for i in range(steps):
            t = i / (steps - 1)
            th = t * turns * 2.0 * math.pi
            r = (w * 0.40) * t
            pts.append((cx + r * math.cos(th), cy + r * math.sin(th)))
        c.polyline(pts, color=WHITE, width=28.0)
        c.tapered_stroke(pts, 15.0, color=INK, profile="ink")
    elif kind == "dizzy_heart_ring":
        # Orbiting halo with mini hearts & stars (ecstasy/dizzy effect)
        orbit = [(cx + w * 0.36 * math.cos(2 * math.pi * i / 64), cy + h * 0.16 * math.sin(2 * math.pi * i / 64)) for i in range(64)]
        c.polyline(orbit, color=WHITE, width=16.0)
        c.polyline(orbit, color=INK, width=6.0)
        for ang, is_heart in [(25, True), (145, True), (265, True), (85, False), (205, False), (325, False)]:
            rad = math.radians(ang)
            px = cx + w * 0.36 * math.cos(rad)
            py = cy + h * 0.16 * math.sin(rad)
            if is_heart:
                hp = heart_points(px, py, 34, angle_deg=-10)
                c.polygon(hp, fill=WHITE, outline=WHITE, width=10.0)
                c.polygon(hp, fill=INK)
            else:
                sp = sparkle4_points(px, py, 24, 30, 0.16)
                c.polygon(sp, fill=WHITE, outline=INK, width=5.0)
    elif kind == "soft_wave":
        # Weak melting wavy dashed lines
        for dy in (-75, 0, 75):
            for seg_i in range(3):
                pts = []
                for k in range(12):
                    t = (seg_i * 0.33) + (k / 11.0) * 0.24
                    x = w * (0.10 + t * 0.80)
                    y = cy + dy + math.sin(t * math.pi * 5.0) * 22.0
                    pts.append((x, y))
                c.tapered_stroke(pts, 10.0, color=INK, profile="spindle")
    elif kind == "ecstasy_spark":
        # Pure white radiant star-flash cluster for blank-out / climax panels
        for x, y, r in [(cx, cy, 175), (cx - 120, cy - 95, 76), (cx + 128, cy - 82, 82), (cx - 102, cy + 110, 62), (cx + 108, cy + 105, 68)]:
            c.polygon(sparkle4_points(x, y, r * 0.65, r, 0.09), fill=WHITE, outline=(14, 14, 18, 85), width=3.0)
    return c.finalize()


def draw_censor_overlay(w: int, h: int, kind: str, seed: int = 1) -> Tuple[Image.Image, Optional[str]]:
    if kind == "light_soft":
        return make_feathered_light_bar(w, h, core_ratio=0.38, intensity=0.96), None
    if kind == "light_strong":
        return make_feathered_light_bar(w, h, core_ratio=0.58, intensity=1.0), None
    if kind == "mosaic_fine":
        return make_mosaic_block(w, cell=16, seed=seed), None
    if kind == "mosaic_coarse":
        return make_mosaic_block(w, cell=32, seed=seed + 3), None

    c = MangaCanvas(w, h, ss=2, record_svg=True)
    cx, cy = w * 0.5, h * 0.5
    if kind == "bar_thin":
        c.polygon([(24, h * 0.20), (w - 24, h * 0.20), (w - 24, h * 0.80), (24, h * 0.80)], fill=(8, 8, 10, 255))
    elif kind == "bar_med":
        c.polygon([(24, h * 0.16), (w - 24, h * 0.16), (w - 24, h * 0.84), (24, h * 0.84)], fill=(8, 8, 10, 255))
    elif kind == "bar_thick":
        c.polygon([(24, h * 0.14), (w - 24, h * 0.14), (w - 24, h * 0.86), (24, h * 0.86)], fill=(8, 8, 10, 255))
    elif kind == "bar_multi":
        # Classic 3-bar angled black censor strip group
        bars = [
            (w * 0.50, h * 0.24, w * 0.72, 66, -4),
            (w * 0.48, h * 0.50, w * 0.84, 72, -3),
            (w * 0.52, h * 0.76, w * 0.66, 64, -5),
        ]
        for bx, by, bw, bh, ang in bars:
            rect = [(bx - bw / 2, by - bh / 2), (bx + bw / 2, by - bh / 2), (bx + bw / 2, by + bh / 2), (bx - bw / 2, by + bh / 2)]
            c.polygon(rotate_pts(rect, bx, by, ang), fill=(8, 8, 10, 255))
    elif kind == "heart_patch":
        pts = heart_points(cx, cy + 12, w * 0.40, angle_deg=0)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=20.0)
        c.polygon(pts, fill=INK)
    elif kind == "star_patch":
        pts = star_points(cx, cy + 10, w * 0.44, w * 0.21, 5, -90)
        c.polygon(pts, fill=WHITE, outline=WHITE, width=20.0)
        c.polygon(pts, fill=INK)
    elif kind == "whiteout_blob":
        # Classic hand-brushed manga whiteout correction blob (涂白修正)
        c.svg = None
        base = Image.new("RGBA", (w, h), (0, 0, 0, 0))
        dr = ImageDraw.Draw(base, "RGBA")
        oval = [(cx + w * 0.36 * math.cos(2 * math.pi * i / 48), cy + h * 0.26 * math.sin(2 * math.pi * i / 48)) for i in range(48)]
        pts = wobble_closed_loop(oval, amp=18.0, freq=6.0, seed=seed)
        dr.polygon(pts, fill=(255, 255, 255, 255))
        return base.filter(ImageFilter.GaussianBlur(radius=14)), None
    return c.finalize()


# ===========================================================================
# Master Catalog Builder (157 Stickers across 3 Zones)
# ===========================================================================
def build_catalog(fm: FontManager) -> List[Dict[str, Any]]:
    items: List[Dict[str, Any]] = []

    def add(
        sid: str,
        pack: str,
        category: str,
        category_zh: str,
        name_zh: str,
        name_en: str,
        name_ja: str,
        tags: List[str],
        w: int,
        h: int,
        blend: str,
        tintable: bool,
        tileable: bool,
        is_mature: bool,
        render_fn: Callable[[], Tuple[Image.Image, Optional[str]]],
    ):
        items.append(
            {
                "id": sid,
                "pack": pack,
                "category": category,
                "category_zh": category_zh,
                "name_zh": name_zh,
                "name_en": name_en,
                "name_ja": name_ja,
                "tags": tags,
                "width": w,
                "height": h,
                "default_blend_mode": blend,
                "tintable": tintable,
                "tileable": tileable,
                "is_mature": is_mature,
                "render": render_fn,
            }
        )

    # -----------------------------------------------------------------------
    # ZONE 1: 01_manga_general (50 stickers)
    # -----------------------------------------------------------------------
    P1 = "01_manga_general"

    # 1.1 speed_focus (8)
    add("gen_focus_classic", P1, "speed_focus", "速度线与集中线", "经典四周集中线", "Classic Focus Lines", "集中線（標準）",
        ["集中线", "焦点", "冲击", "focus"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.5, 0.5, 115, 0.31, 13.0, INK, seed=101))
    add("gen_focus_heavy", P1, "speed_focus", "速度线与集中线", "强冲击粗细集中线", "Heavy Impact Focus Lines", "集中線（強インパクト）",
        ["集中线", "强冲击", "爆发", "focus"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.5, 0.5, 145, 0.25, 22.0, INK, seed=102, rough=True))
    add("gen_focus_offset_tl", P1, "speed_focus", "速度线与集中线", "偏心左上聚焦线", "Offset Focus Lines (Top-Left)", "集中線（偏心・左上）",
        ["集中线", "偏心", "特写", "focus"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.34, 0.36, 110, 0.26, 14.0, INK, seed=103))
    add("gen_focus_soft", P1, "speed_focus", "速度线与集中线", "柔和稀疏集中线", "Soft Sparse Focus Lines", "集中線（ソフト）",
        ["集中线", "柔和", "提示", "focus"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.5, 0.5, 68, 0.35, 7.5, INK, seed=104))
    add("gen_speed_horiz", P1, "speed_focus", "速度线与集中线", "水平高速速度线", "Horizontal Speed Lines", "スピード線（横）",
        ["速度线", "横线", "疾走", "speed"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, 0.0, 90, 9.5, 0.45, INK, seed=105))
    add("gen_speed_diag", P1, "speed_focus", "速度线与集中线", "斜向30°疾走速度线", "Diagonal 30° Speed Lines", "スピード線（斜め）",
        ["速度线", "斜线", "冲刺", "speed"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, -28.0, 92, 10.5, 0.38, INK, seed=106))
    add("gen_speed_vert", P1, "speed_focus", "速度线与集中线", "纵向坠落速度线", "Vertical Fall Speed Lines", "スピード線（縦・落下）",
        ["速度线", "纵线", "坠落", "speed"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, 90.0, 88, 9.5, 0.42, INK, seed=107))
    add("gen_speed_ring", P1, "speed_focus", "速度线与集中线", "圆形光环速度爆发", "Radial Burst Ring", "フラッシュリング",
        ["爆发环", "圆环", "速度线", "flash"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_ring(1024, 1024, seed=108))

    # 1.2 bubbles_burst (8)
    add("gen_burst_urchin", P1, "bubbles_burst", "爆发框与对话装饰", "经典海胆刺爆发框", "Urchin Flash Burst Frame", "ウニフラッシュ枠",
        ["海胆闪", "爆发框", "震惊", "bubble"], 1024, 768, "normal", False, False, False,
        lambda: draw_urchin_flash(1024, 768, 52, WHITE, INK, seed=111))
    add("gen_burst_jagged", P1, "bubbles_burst", "爆发框与对话装饰", "震撼锯齿尖刺框", "Jagged Shout Bubble", "ギザギザ爆発フキダシ",
        ["爆发框", "锯齿", "呐喊", "bubble"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "jagged", seed=112))
    add("gen_bubble_flower", P1, "bubbles_burst", "爆发框与对话装饰", "惊呼花瓣云朵框", "Fluffy Scalloped Bubble", "モコモコ感情フキダシ",
        ["对话框", "花瓣框", "可爱", "bubble"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "flower", seed=113))
    add("gen_bubble_thought", P1, "bubbles_burst", "爆发框与对话装饰", "蓬松思考云朵框", "Thought Cloud Bubble", "思考モクモクフキダシ",
        ["思考框", "云朵", "心声", "thought"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "thought", seed=114))
    add("gen_bubble_radio", P1, "bubbles_burst", "爆发框与对话装饰", "双层电波通信框", "Radio Broadcast Bubble", "電波・無線フキダシ",
        ["电波框", "通信", "机械音", "radio"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "radio", seed=115))
    add("gen_bubble_shout_oval", P1, "bubbles_burst", "爆发框与对话装饰", "双边尖角呐喊框", "Spiky Oval Shout Bubble", "叫びトゲ楕円フキダシ",
        ["呐喊框", "尖刺", "对话框", "shout"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "shout_oval", seed=116))
    add("gen_badge_skew", P1, "bubbles_burst", "爆发框与对话装饰", "斜切漫画角标框", "Skewed Manga Label Box", "斜めカットラベル枠",
        ["标签框", "斜切", "旁白", "badge"], 1024, 512, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 512, "badge_skew", seed=117))
    add("gen_bubble_sparkle_corner", P1, "bubbles_burst", "爆发框与对话装饰", "少女漫对话框星光角饰", "Shoujo Sparkle Frame", "キラキラ枠飾り",
        ["星光", "装饰框", "少女漫", "sparkle"], 1024, 768, "normal", False, False, False,
        lambda: draw_speech_bubble(1024, 768, "sparkle_corner", seed=118))

    # 1.3 emotion_symbols (14)
    emo_specs = [
        ("gen_emo_sweat_single", "经典大冷汗滴", "Big Sweat Drop", "冷や汗（大）", ["汗滴", "尴尬", "冷汗", "sweat"], "sweat_single", False),
        ("gen_emo_sweat_triple", "急汗三连飞溅", "Triple Sweat Splash", "焦り汗（3滴）", ["汗滴", "慌张", "急汗", "sweat"], "sweat_triple", False),
        ("gen_emo_anger_vein", "经典红十字青筋", "Red Anger Vein", "怒りマーク（青筋）", ["青筋", "生气", "愤怒", "anger"], "anger_red", False),
        ("gen_emo_anger_black", "黑白漫画青筋", "Monochrome Anger Vein", "怒りマーク（モノクロ）", ["青筋", "黑白", "生气", "anger"], "anger_mono", True),
        ("gen_emo_excl", "粗体冲击感叹号", "Bold Exclamation Mark", "ビックリマーク（！）", ["感叹号", "惊讶", "!", "exclamation"], "excl", False),
        ("gen_emo_quest", "漫画弯钩问号", "Manga Question Mark", "ハテナマーク（？）", ["问号", "疑惑", "?", "question"], "quest", False),
        ("gen_emo_double_excl", "双重震惊感叹号", "Double Exclamation", "衝撃マーク（！！）", ["双感叹号", "震惊", "!!", "shock"], "double_excl", False),
        ("gen_emo_interrobang", "惊疑问叹号", "Interrobang (!?)", "驚愕マーク（！？）", ["问叹号", "惊疑", "!?", "interrobang"], "interrobang", False),
        ("gen_emo_bulb", "灵感闪现灯泡", "Idea Lightbulb", "ひらめき電球", ["灯泡", "灵感", "主意", "idea"], "bulb", False),
        ("gen_emo_gloom_lines", "额头阴沉纵黑线", "Gloom Forehead Lines", "落ち込み縦線（ガーン線）", ["黑线", "阴沉", "无语", "gloom"], "gloom_lines", True),
        ("gen_emo_soul", "灵魂出窍小幽灵", "Escaping Soul Ghost", "魂抜け（エクトプラズム）", ["灵魂出窍", "幽灵", "崩溃", "soul"], "soul", False),
        ("gen_emo_steam_puff", "生气喷气白烟", "Angry Steam Puff", "怒りプンスカ湯気", ["喷气", "生气", "白烟", "puff"], "steam_puff", False),
        ("gen_emo_silence_dots", "无语三连豆豆点", "Silence Ellipsis Dots", "無言点々（…）", ["无语", "省略号", "沉默", "dots"], "silence_dots", True),
        ("gen_emo_curse_swirl", "怨念黑气乱麻团", "Gloomy Frustration Swirl", "モヤモヤ・怨念渦", ["怨念", "黑气", "烦躁", "swirl"], "curse_swirl", False),
    ]
    for sid, zh, en, ja, tags, kind, tint in emo_specs:
        add(sid, P1, "emotion_symbols", "情绪符号", zh, en, ja, tags, 512, 512, "normal", tint, False, False,
            lambda k=kind: draw_emotion_symbol(512, 512, k))

    # 1.4 sparkle_decor (10)
    dec_specs = [
        ("gen_dec_sparkle_4pt", "少女漫四角星闪簇", "4-Point Sparkle Cluster", "キラキラ四芒星", ["闪光", "星星", "少女漫", "sparkle"], "sparkle_4pt", "normal", False),
        ("gen_dec_cross_glint", "十字星芒闪耀群", "Cross Glint Stars", "十字スターフラッシュ", ["十字星", "闪耀", "高光", "glint"], "cross_glint", "normal", False),
        ("gen_dec_sakura_cluster", "樱花瓣飘落群", "Falling Sakura Petals", "桜吹雪・花びら", ["樱花", "花瓣", "浪漫", "sakura"], "sakura", "normal", False),
        ("gen_dec_rose_petals", "浪漫玫瑰花瓣散落", "Scattered Rose Petals", "バラの花びら", ["玫瑰", "花瓣", "唯美", "rose"], "rose_petals", "normal", False),
        ("gen_dec_bubbles", "梦幻透明泡泡群", "Dreamy Soap Bubbles", "ふわふわシャボン玉", ["泡泡", "梦幻", "少女漫", "bubbles"], "bubbles", "normal", False),
        ("gen_dec_notes_happy", "欢快双八分音符组", "Happy Music Notes", "ルンルン音符", ["音符", "开心", "音乐", "notes"], "notes", "normal", False),
        ("gen_dec_star_arc", "闪耀星屑弧光带", "Stardust Glow Arc", "星屑アーク", ["星屑", "光弧", "魔法", "stardust"], "star_arc", "normal", False),
        ("gen_dec_cute_stars", "可爱手绘五角星簇", "Cute Hand-drawn Stars", "ポップ星マーク", ["五角星", "可爱", "星星", "stars"], "cute_stars", "normal", False),
        ("gen_dec_feather", "飘落纯白羽毛", "Floating White Feather", "ふわり羽根", ["羽毛", "纯白", "唯美", "feather"], "feather", "normal", False),
        ("gen_dec_glow_halo", "柔焦高光圣洁光斑", "Soft Radiant Light Bokeh", "ふわっと光ボケ", ["光斑", "柔光", "滤色", "bokeh"], "glow_halo", "screen", False),
    ]
    for idx, (sid, zh, en, ja, tags, kind, blend, tint) in enumerate(dec_specs):
        add(sid, P1, "sparkle_decor", "闪光与装饰", zh, en, ja, tags, 512, 512, blend, tint, False, False,
            lambda k=kind, s=200 + idx: draw_sparkle_decor(512, 512, k, seed=s))

    # 1.5 sfx_general (10)
    sfx_gen_specs = [
        ("gen_sfx_doon", "ドーン!!", "轰!! / 震撼登场", "DOON!! (Impact)", "ドーン!!", ["拟声词", "震撼", "登场", "SFX"], "dela", RED, WHITE, INK, INK, -0.16, -0.05, (1.14, 0.92), 4.0, 10.0, 0.96, True),
        ("gen_sfx_gogogo", "ゴゴゴゴ", "ゴゴゴゴ（威压轰鸣）", "GOGOGO (Menacing)", "ゴゴゴゴ", ["拟声词", "威压", "JOJO风", "SFX"], "dela", PURPLE_AURA, WHITE, INK, INK, -0.14, 0.12, (0.82, 1.18), 6.0, 22.0, 1.02, True),
        ("gen_sfx_gaan", "ガーン", "ガーン（晴天霹雳）", "GAAN (Shocked)", "ガーン", ["拟声词", "打击", "震惊", "SFX"], "yuji", BLUE_GLOOM, WHITE, INK, INK, -0.10, 0.0, (1.12, 0.94), 6.0, 16.0, 0.94, False),
        ("gen_sfx_kirakira", "キラキラ", "キラキラ（闪亮登场）", "KIRAKIRA (Sparkle)", "キラキラ", ["拟声词", "闪亮", "少女漫", "SFX"], "mochiy", YELLOW_GOLD, WHITE, ORANGE_FIRE, None, -0.06, -0.12, (1.0, 1.0), 7.0, 14.0, 0.94, False),
        ("gen_sfx_dokin", "ドキッ", "ドキッ（心动一瞬间）", "DOKI (Heart Skip)", "ドキッ", ["拟声词", "心动", "恋爱", "SFX"], "mochiy", PINK, WHITE, INK, None, -0.10, -0.08, (1.14, 0.88), 6.0, 10.0, 0.92, False),
        ("gen_sfx_pachi", "パチッ", "パチッ（清脆眨眼/拍击）", "PACHI (Snap/Wink)", "パチッ", ["拟声词", "眨眼", "清脆", "SFX"], "potta", ORANGE_FIRE, WHITE, INK, None, -0.12, -0.05, (1.08, 0.90), 6.0, 10.0, 0.92, False),
        ("gen_sfx_zawazawa", "ザワザワ", "ザワザワ（骚动低语）", "ZAWAZAWA (Murmur)", "ザワザワ", ["拟声词", "骚动", "紧张", "SFX"], "yuji", INK, WHITE, None, None, -0.16, 0.05, (0.95, 1.06), 8.0, 16.0, 0.90, False),
        ("gen_sfx_shiin", "シーン…", "シーン…（冷场鸦雀无声）", "SHIIN (Dead Silence)", "シーン…", ["拟声词", "冷场", "沉默", "SFX"], "hachi", BLUE_GLOOM, WHITE, INK, None, -0.04, 0.0, (1.05, 0.85), 2.5, 6.0, 0.95, False),
        ("gen_sfx_cn_hong", "轰!!", "中文拟声：轰!!", "BOOM!! (Chinese SFX)", "ドーン（中国語）", ["拟声词", "中文", "爆炸", "轰"], "cn_bold", RED, WHITE, INK, INK, -0.15, -0.04, (1.15, 0.92), 5.0, 8.0, 0.96, True),
        ("gen_sfx_cn_shan", "闪亮!", "中文拟声：闪亮!", "SPARKLE! (Chinese SFX)", "キラキラ（中国語）", ["拟声词", "中文", "闪亮", "可爱"], "cn_bold", YELLOW_GOLD, WHITE, ORANGE_FIRE, None, -0.08, -0.08, (1.05, 0.96), 6.0, 10.0, 0.96, False),
    ]
    for idx, (sid, txt, zh, en, ja, tags, fstyle, fc, so, si, sh, sl, arc, scp, jdeg, jy, sp, spl) in enumerate(sfx_gen_specs):
        add(sid, P1, "sfx_general", "通用拟声词", zh, en, ja, tags, 1024, 512, "normal", False, False, False,
            lambda t=txt, fs=fstyle, c1=fc, c2=so, c3=si, c4=sh, s1=sl, a1=arc, sc=scp, jd=jdeg, j_y=jy, sr=sp, sp1=spl, sd=300 + idx:
                (render_manga_sfx(fm, t, 1024, 512, fs, c1, c2, c3, c4, s1, a1, sc, jd, j_y, sr, False, sp1, sd), None))

    # -----------------------------------------------------------------------
    # ZONE 2: 02_manga_monochrome (46 stickers)
    # -----------------------------------------------------------------------
    P2 = "02_manga_monochrome"

    # 2.1 screentone_blocks (12)
    tone_specs = [
        ("mono_tone_dot10", "45°圆点网点 10%", "45° Halftone Dot 10%", "網点トーン 10%", ["网点", "10%", "浅灰", "screentone"], True, lambda: (make_halftone_dot_tile(1024, 0.10, 16), None)),
        ("mono_tone_dot25", "45°圆点网点 25%", "45° Halftone Dot 25%", "網点トーン 25%", ["网点", "25%", "标准灰", "screentone"], True, lambda: (make_halftone_dot_tile(1024, 0.25, 16), None)),
        ("mono_tone_dot40", "45°圆点网点 40%", "45° Halftone Dot 40%", "網点トーン 40%", ["网点", "40%", "中灰", "screentone"], True, lambda: (make_halftone_dot_tile(1024, 0.40, 16), None)),
        ("mono_tone_dot60", "45°圆点网点 60%", "45° Halftone Dot 60%", "網点トーン 60%", ["网点", "60%", "深灰", "screentone"], True, lambda: (make_halftone_dot_tile(1024, 0.60, 16), None)),
        ("mono_tone_dot75", "45°浓密圆点网 75%", "45° Dense Halftone 75%", "網点トーン 75%", ["网点", "75%", "暗调", "screentone"], True, lambda: (make_halftone_dot_tile(1024, 0.75, 16), None)),
        ("mono_tone_grad_linear", "线性渐层渐变网点", "Linear Gradient Screentone", "グラデーション網点（縦）", ["网点", "渐变", "渐层", "gradient"], False, lambda: (make_gradient_halftone(1024, "linear", 16), None)),
        ("mono_tone_grad_radial", "径向柔光中心留白网", "Radial Center-Clear Tone", "放射グラデ網点（中央抜き）", ["网点", "径向", "聚光", "radial"], False, lambda: (make_gradient_halftone(1024, "radial_clear", 16), None)),
        ("mono_tone_vignette", "四角压迫暗角网点", "Dark Corner Vignette Tone", "四隅暗角トーン", ["网点", "暗角", "压迫", "vignette"], False, lambda: (make_gradient_halftone(1024, "vignette", 16), None)),
        ("mono_tone_sand", "细腻砂目噪点网点", "Sand-Grain Screentone", "砂目トーン", ["砂目", "颗粒", "网点", "sand"], True, lambda: (make_sand_tone_tile(1024, 0.25, 401), None)),
        ("mono_tone_diag_lines", "45°平行斜线阴影网", "45° Diagonal Line Tone", "斜線トーン", ["斜线", "阴影", "网点", "hatch"], True, lambda: (make_line_tone_tile(1024, 16, 3.4, False), None)),
        ("mono_tone_crosshatch", "手绘交叉排线网点", "Cross-Hatching Tone", "カケアミトーン", ["交叉排线", "カケアミ", "网点", "crosshatch"], True, lambda: (make_line_tone_tile(1024, 16, 3.0, True), None)),
        ("mono_tone_speed_fade", "纵线渐变情绪阴影网", "Vertical Gloom Fade Lines", "縦線グラデ影", ["纵线", "阴郁", "阴影", "gloom"], False, lambda: draw_mono_invert_fx(1024, 1024, "forehead_shadow", seed=402)),
    ]
    for sid, zh, en, ja, tags, tileable, fn in tone_specs:
        add(sid, P2, "screentone_blocks", "黑白网点", zh, en, ja, tags, 1024, 1024, "multiply", True, tileable, False, fn)

    # 2.2 mono_action_lines (8)
    add("mono_line_focus_dense", P2, "mono_action_lines", "黑白动作集中线", "全幅高密锐利黑集中线", "Dense Black Focus Lines", "高密度黒集中線",
        ["集中线", "高密", "黑白", "focus"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.5, 0.5, 180, 0.26, 16.0, INK, seed=410))
    add("mono_line_urchin_black", P2, "mono_action_lines", "黑白动作集中线", "强对比黑刺海胆闪", "Black Urchin Flash", "黒ウニフラッシュ",
        ["海胆闪", "黑刺", "爆发", "urchin"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_urchin_flash(1024, 1024, 68, None, INK, None, seed=411))
    add("mono_line_urchin_invert", P2, "mono_action_lines", "黑白动作集中线", "黑底反白冲击海胆闪", "Inverted White Urchin Flash", "黒ベタ反白ウニフラッシュ",
        ["反白", "黑底", "海胆闪", "invert"], 1024, 1024, "normal", False, False, False,
        lambda: draw_urchin_flash(1024, 1024, 64, None, WHITE, INK, seed=412))
    add("mono_line_focus_rough", P2, "mono_action_lines", "黑白动作集中线", "手绘粗墨偏心集中线", "Rough Ink Offset Focus", "手描き粗墨集中線（偏心）",
        ["粗墨", "集中线", "手绘", "rough"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.62, 0.42, 125, 0.24, 24.0, INK, seed=413, rough=True))
    add("mono_line_speed_h_heavy", P2, "mono_action_lines", "黑白动作集中线", "全幅极速黑横线", "Heavy Horizontal Speed Lines", "極速スピード線（横）",
        ["速度线", "黑白", "极速", "speed"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, 0.0, 130, 14.0, 0.22, INK, seed=414))
    add("mono_line_slash_diag", P2, "mono_action_lines", "黑白动作集中线", "斜向高速斩击线", "Diagonal Slash Action Lines", "斜め斬撃スピード線",
        ["斩击", "斜线", "动作", "slash"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, -40.0, 115, 13.0, 0.30, INK, seed=415))
    add("mono_line_gloom_heavy", P2, "mono_action_lines", "黑白动作集中线", "沉重垂直压迫黑影线", "Heavy Vertical Pressure Lines", "圧迫縦スピード線",
        ["压迫", "纵线", "沉重", "pressure"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_speed_lines(1024, 1024, 90.0, 120, 13.0, 0.28, INK, seed=416))
    add("mono_line_edge_burst", P2, "mono_action_lines", "黑白动作集中线", "分镜边缘短促冲击放射线", "Panel Edge Impact Burst", "コマ縁インパクト放射",
        ["边缘放射", "冲击", "分镜", "burst"], 1024, 1024, "multiply", True, False, False,
        lambda: draw_focus_lines(1024, 1024, 0.5, 0.5, 96, 0.40, 16.0, INK, seed=417))

    # 2.3 mono_bubbles_frames (8)
    mono_bub_specs = [
        ("mono_bub_rough_oval", "墨线手绘微糙椭圆框", "Hand-Inked Rough Oval Bubble", "手描き墨楕円フキダシ", ["对话框", "手绘", "黑白", "oval"], "rough_oval"),
        ("mono_bub_tremble", "紧张高频颤抖锯齿框", "Trembling Nervous Bubble", "震え・緊張フキダシ", ["颤抖框", "紧张", "恐惧", "tremble"], "tremble"),
        ("mono_bub_spike_shout", "锐利尖刺咆哮爆发框", "Sharp Spiky Shout Bubble", "鋭利トゲ叫びフキダシ", ["爆发框", "尖刺", "咆哮", "shout"], "spike_shout_mono"),
        ("mono_bub_invert_black", "纯黑底反白冲击对话框", "Black Inverted Impact Bubble", "黒ベタ反白フキダシ", ["黑底", "反白", "冲击", "invert"], "invert_black"),
        ("mono_bub_whisper_dash", "虚线轻声耳语气泡", "Dashed Whisper Bubble", "破線ささやきフキダシ", ["虚线", "轻声", "耳语", "whisper"], "whisper_dash"),
        ("mono_bub_narration", "锐角双线旁白矩形框", "Double-Line Narration Box", "二重線モノローグ枠", ["旁白框", "双线", "独白", "narration"], "narration"),
        ("mono_frame_crack", "分镜破框碎裂墨纹角饰", "Panel Crack Corner FX", "コマ割れヒビ飾り", ["破框", "裂纹", "冲击", "crack"], "frame_crack"),
        ("mono_frame_memory", "回忆黑边柔焦渐隐框", "Memory Soft-Fade Dark Frame", "回想黒ぼかし枠", ["回忆", "黑边", "柔焦", "memory"], "memory_frame"),
    ]
    for idx, (sid, zh, en, ja, tags, style) in enumerate(mono_bub_specs):
        add(sid, P2, "mono_bubbles_frames", "黑白手绘框与框饰", zh, en, ja, tags, 1024, 768, "normal", False, False, False,
            lambda st=style, sd=420 + idx: draw_speech_bubble(1024, 768, st, seed=sd))

    # 2.4 mono_invert_fx (8)
    mono_fx_specs = [
        ("mono_fx_white_cross", "纯白强光十字星爆", "White Impact Cross Flash", "白抜き十字フラッシュ", ["反白", "十字闪", "强光", "white"], "white_cross", 1024, 1024, "normal", False),
        ("mono_fx_white_burst", "反白冲击放射波纹", "White Radial Impact Rays", "白抜き衝撃放射線", ["反白", "放射", "冲击", "white"], "white_burst", 1024, 1024, "normal", False),
        ("mono_fx_ink_splatter", "黑色墨渍飞溅点阵", "Black Ink Splatter", "黒インク飛沫", ["墨渍", "飞溅", "手绘", "splatter"], "ink_splatter", 1024, 1024, "multiply", True),
        ("mono_fx_brush_slash", "粗毛笔干刷斜劈痕", "Dry-Brush Diagonal Slash", "太筆かすれ斬撃", ["毛笔", "劈砍", "动作", "slash"], "brush_slash", 1024, 1024, "multiply", True),
        ("mono_fx_forehead_shadow", "额头/眼部暗黑渐变阴影条", "Forehead Doom Shadow", "目元・額の縦影", ["阴影", "黑化", "额头", "shadow"], "forehead_shadow", 512, 512, "multiply", True),
        ("mono_fx_lightning_bw", "黑白高反差锯齿闪电", "High-Contrast B&W Lightning", "白黒イナズマ衝撃", ["闪电", "震惊", "黑白", "lightning"], "lightning_bw", 512, 512, "normal", False),
        ("mono_fx_white_sparkle_group", "黑底用纯白星闪群", "White Sparkles for Dark Tone", "黒地用白キラキラ群", ["白闪", "反白", "星光", "sparkle"], "white_sparkle_group", 512, 512, "normal", False),
        ("mono_fx_black_void_brush", "粗糙手绘涂黑压抑色块", "Rough Brushed Black Patch", "粗塗り黒ベタ塊", ["涂黑", "墨块", "压抑", "ink"], "black_void_brush", 1024, 512, "multiply", True),
    ]
    for idx, (sid, zh, en, ja, tags, kind, w, h, blend, tint) in enumerate(mono_fx_specs):
        add(sid, P2, "mono_invert_fx", "反白与墨线冲击", zh, en, ja, tags, w, h, blend, tint, False, False,
            lambda k=kind, ww=w, hh=h, sd=440 + idx: draw_mono_invert_fx(ww, hh, k, seed=sd))

    # 2.5 mono_sfx (10)
    sfx_mono_specs = [
        ("mono_sfx_don", "ドンッ", "ドンッ（沉重撞击）", "DON (Heavy Thud)", "ドンッ", "dela", -0.16, -0.05, (1.14, 0.88), 4.0, 10.0, 0.95, True),
        ("mono_sfx_bashi", "バシッ", "バシッ（干脆拍击）", "BASHI (Sharp Slap)", "バシッ", "reggae", -0.20, -0.06, (1.10, 0.88), 6.0, 12.0, 0.92, True),
        ("mono_sfx_zuba", "ズバッ", "ズバッ（锋利劈斩）", "ZUBA (Clean Slash)", "ズバッ", "reggae", -0.22, -0.08, (1.12, 0.86), 5.0, 10.0, 0.92, True),
        ("mono_sfx_gyu", "ギュッ", "ギュッ（紧握/用力抱紧）", "GYU (Tight Squeeze)", "ギュッ", "yuji", -0.14, 0.04, (1.14, 0.86), 5.5, 10.0, 0.92, False),
        ("mono_sfx_gata", "ガタッ", "ガタッ（震动惊起）", "GATA (Clatter/Jolt)", "ガタッ", "reggae", -0.16, 0.06, (1.06, 0.90), 8.0, 16.0, 0.92, True),
        ("mono_sfx_biku", "ビクッ", "ビクッ（骤然一惊）", "BIKU (Flinch/Startle)", "ビクッ", "reggae", -0.15, -0.06, (1.10, 0.86), 7.5, 14.0, 0.92, False),
        ("mono_sfx_su", "スッ", "スッ（轻悄贴近/滑动）", "SU (Quiet Glide)", "スッ", "hachi", -0.12, -0.04, (1.12, 0.84), 3.0, 6.0, 0.94, False),
        ("mono_sfx_go", "ゴッ", "ゴッ（闷响重击）", "GO (Dull Impact)", "ゴッ", "potta", -0.16, 0.0, (1.16, 0.86), 5.0, 10.0, 0.94, True),
        ("mono_sfx_doki", "ドキッ", "ドキッ（强烈黑白心跳）", "DOKI (Sharp Heartbeat)", "ドキッ", "potta", -0.12, -0.06, (1.14, 0.86), 6.0, 12.0, 0.92, False),
        ("mono_sfx_batan", "バタン", "バタン（重重倒下/摔门）", "BATAN (Slam/Collapse)", "バタン", "dela", -0.14, 0.04, (1.08, 0.94), 5.5, 14.0, 0.96, True),
    ]
    for idx, (sid, txt, zh, en, ja, fstyle, sl, arc, scp, jd, jy, sp, spl) in enumerate(sfx_mono_specs):
        add(sid, P2, "mono_sfx", "黑白高反差拟声词", zh, en, ja, ["黑白拟声词", "本子", "SFX", txt], 1024, 512, "normal", True, False, False,
            lambda t=txt, fs=fstyle, s1=sl, a1=arc, sc=scp, j_d=jd, j_y=jy, sr=sp, sp1=spl, sd=460 + idx:
                (render_manga_sfx(fm, t, 1024, 512, fs, INK, WHITE, None, None, s1, a1, sc, j_d, j_y, sr, False, sp1, sd), None))

    # -----------------------------------------------------------------------
    # ZONE 3: 03_mature_effects (61 stickers — strictly compliant effects/SFX/censors)
    # -----------------------------------------------------------------------
    P3 = "03_mature_effects"

    # 3.1 blush_heat (8)
    blush_specs = [
        ("mat_blush_slash_l", "经典日漫斜线腮红（左颊）", "Classic Manga Cheek Blush (L)", "斜線赤面（左頬）", ["腮红", "害羞", "红晕", "blush"], "slash_l", "multiply", True),
        ("mat_blush_slash_r", "经典日漫斜线腮红（右颊）", "Classic Manga Cheek Blush (R)", "斜線赤面（右頬）", ["腮红", "害羞", "红晕", "blush"], "slash_r", "multiply", True),
        ("mat_blush_cross_heavy", "密集交叉害羞重腮红", "Heavy Cross-Hatch Blush", "濃いカケアミ赤面", ["重腮红", "极度害羞", "本子", "blush"], "cross_heavy", "multiply", True),
        ("mat_blush_tone_oval", "网点渐变害羞颊晕", "Halftone Oval Cheek Blush", "網点ぼかし赤面", ["网点腮红", "黑白红晕", "脸红", "tone"], "tone_oval", "multiply", True),
        ("mat_blush_soft_pink", "柔焦羽化粉红红晕斑", "Soft Feathered Pink Blush", "ふわっとピンク赤面", ["红晕", "粉红腮红", "柔焦", "pink"], "soft_pink", "multiply", False),
        ("mat_blush_soft_mono", "柔焦羽化黑白灰晕斑", "Soft Feathered Mono Blush", "モノクロぼかし赤面", ["黑白红晕", "灰晕", "脸红", "mono"], "soft_mono", "multiply", True),
        ("mat_heat_steam_waves", "升腾热气蒸汽波浪线", "Rising Heat Steam Waves", "もわっと湯気・熱気線", ["热气", "蒸汽", "发烫", "steam"], "heat_steam", "multiply", True),
        ("mat_breath_puff_bubble", "喘息白雾吐息小气泡", "Warm Breath Puff Bubble", "吐息・白い息フキダシ", ["喘息", "吐息", "白雾", "breath"], "breath_puff", "normal", False),
    ]
    for idx, (sid, zh, en, ja, tags, kind, blend, tint) in enumerate(blush_specs):
        add(sid, P3, "blush_heat", "腮红与热气吐息", zh, en, ja, tags, 512, 512, blend, tint, False, True,
            lambda k=kind, sd=500 + idx: draw_blush_heat(512, 512, k, seed=sd))

    # 3.2 heart_pulse (9)
    heart_specs = [
        ("mat_heart_solid_black", "手绘墨边实心黑爱心", "Hand-Drawn Solid Black Heart", "手描き黒ハート", ["爱心", "黑白", "心动", "heart"], "solid_black", "normal", True),
        ("mat_heart_solid_pink", "日漫高光粉红爱心", "Glossy Manga Pink Heart", "つやつやピンクハート", ["爱心", "粉红", "高光", "heart"], "solid_pink", "normal", False),
        ("mat_heart_outline", "手绘笔锋空心轮廓爱心", "Hand-Inked Outline Heart", "手描き白抜きハート", ["空心爱心", "轮廓", "黑白", "heart"], "outline", "normal", True),
        ("mat_heart_double", "双心依偎厚白边贴纸", "Cuddling Double Hearts", "寄り添いダブルハート", ["双心", "贴纸", "心动", "hearts"], "double", "normal", False),
        ("mat_heart_broken", "碎裂/沦陷裂纹爱心", "Cracked / Overwhelmed Heart", "ひび割れハート", ["碎心", "沦陷", "情绪", "broken"], "broken", "normal", True),
        ("mat_heart_float_cluster", "大小错落漂浮爱心群", "Floating Heart Cluster", "ふわふわハート群", ["漂浮爱心", "心群", "氛围", "hearts"], "float_cluster", "normal", False),
        ("mat_heart_pulse_ring", "心跳扩散双环脉冲波", "Heartbeat Pulse Ring", "ドキドキ心拍リング", ["心跳", "脉冲", "波纹", "pulse"], "pulse_ring", "normal", True),
        ("mat_heart_dizzy_twin", "迷离倾斜双心+小星点", "Dizzy Tilted Twin Hearts", "うっとり傾きハート", ["迷离", "双心", "星星", "dizzy"], "dizzy_twin", "normal", False),
        ("mat_heart_pupil_glow", "魅惑发光心形瞳孔装饰", "Glowing Heart Pupil Highlight", "発光ハート瞳ハイライト", ["爱心眼", "瞳孔高光", "发光", "pupil"], "pupil_glow", "screen", False),
    ]
    for idx, (sid, zh, en, ja, tags, kind, blend, tint) in enumerate(heart_specs):
        add(sid, P3, "heart_pulse", "爱心与心跳脉冲", zh, en, ja, tags, 512, 512, blend, tint, False, True,
            lambda k=kind, sd=520 + idx: draw_mature_heart(512, 512, k, seed=sd))

    # 3.3 sweat_drops (8)
    drop_specs = [
        ("mat_drop_single_gloss", "饱满高光大汗珠", "Plump Glossy Sweat Drop", "つやつや大粒汗", ["汗珠", "水滴", "高光", "sweat"], "single_gloss"),
        ("mat_drop_cluster_dense", "密集滚落细汗珠群", "Dense Sweat Droplet Cluster", "びっしり汗粒群", ["汗珠群", "流汗", "紧张", "sweat"], "cluster_dense"),
        ("mat_drop_splash_arc", "弧形动态飞溅水滴轨迹", "Dynamic Splash Droplet Arc", "飛び散る飛沫アーク", ["飞沫", "水滴", "弧线", "splash"], "splash_arc"),
        ("mat_drop_trickle_vert", "垂直细长滴落汗水线", "Vertical Sweat Trickle", "たらり滴る汗筋", ["流汗线", "滴落", "垂直", "trickle"], "trickle_vert"),
        ("mat_drop_strand_gloss", "纤细拉丝水光点缀线", "Fine Glossy Highlight Strands", "つや糸・光沢ライン", ["拉丝", "水光", "光泽", "gloss"], "strand_gloss"),
        ("mat_drop_mist_spray", "细碎微颤飞沫点阵", "Fine Mist Spray Droplets", "細かい飛沫ドット", ["飞沫", "水雾", "点阵", "mist"], "mist_spray"),
        ("mat_gloss_crescent", "漫画弯月涂白水润高光条", "White Crescent Gloss Bar", "白抜き三日月ハイライト", ["涂白", "高光", "水润", "highlight"], "gloss_crescent"),
        ("mat_gloss_dots_pair", "双点水润光泽反光斑", "Dual Watery Gloss Spots", "つや玉ハイライト（2点）", ["高光点", "涂白", "光泽", "gloss"], "gloss_dots_pair"),
    ]
    for idx, (sid, zh, en, ja, tags, kind) in enumerate(drop_specs):
        add(sid, P3, "sweat_drops", "汗珠水滴与高光", zh, en, ja, tags, 512, 512, "normal", False, False, True,
            lambda k=kind, sd=540 + idx: draw_sweat_gloss(512, 512, k, seed=sd))

    # 3.4 tremble_dizzy (7)
    tremble_specs = [
        ("mat_tremble_arc_short", "贴合轮廓短促微颤双弧线", "Subtle Dual Tremor Arcs", "ビクッと微震え線", ["颤抖", "微颤", "双线", "tremble"], "arc_short", "multiply", True),
        ("mat_tremble_arc_intense", "高频剧烈发抖锯齿双线", "Intense High-Freq Shiver Lines", "ガクガク激しい震え線", ["剧烈发抖", "锯齿", "颤抖", "shiver"], "arc_intense", "multiply", True),
        ("mat_tremble_vert_shiver", "纵向全身打颤波浪线", "Vertical Full-Body Shiver", "ぶるぶる縦波線", ["打颤", "波浪线", "纵向", "wave"], "vert_shiver", "multiply", True),
        ("mat_dizzy_spiral_classic", "经典蚊香失神螺旋圈", "Classic Dizzy Swirl Spiral", "ぐるぐる眩暈うずまき", ["蚊香眼", "眩晕", "失神", "spiral"], "dizzy_spiral", "normal", True),
        ("mat_dizzy_heart_ring", "失神旋转爱心星芒晕眩环", "Dizzy Orbiting Heart-Star Halo", "うっとり星ハート眩暈環", ["晕眩环", "爱心星环", "失神", "dizzy"], "dizzy_heart_ring", "normal", False),
        ("mat_dizzy_soft_wave", "发软无力波浪虚线", "Weak Melting Dashed Waves", "ふにゃふにゃ脱力波線", ["发软", "虚线", "脱力", "weak"], "soft_wave", "multiply", True),
        ("mat_ecstasy_spark_burst", "失神放空纯白星芒闪光簇", "Radiant White Flash Cluster", "真っ白フラッシュ星芒", ["放空", "纯白闪光", "星芒", "flash"], "ecstasy_spark", "normal", False),
    ]
    for idx, (sid, zh, en, ja, tags, kind, blend, tint) in enumerate(tremble_specs):
        add(sid, P3, "tremble_dizzy", "颤抖与眩晕特效", zh, en, ja, tags, 512, 512, blend, tint, False, True,
            lambda k=kind, sd=560 + idx: draw_tremble_dizzy(512, 512, k, seed=sd))

    # 3.5 censor_overlays (11)
    censor_specs = [
        ("mat_censor_bar_thin", "经典纯黑细海苔修正条", "Thin Black Censor Bar", "黒海苔修正バー（細）", ["黑条", "海苔", "修正", "遮挡", "censor"], "bar_thin", 1024, 128, "normal", True, False),
        ("mat_censor_bar_med", "经典纯黑中宽海苔修正条", "Medium Black Censor Bar", "黒海苔修正バー（中）", ["黑条", "海苔", "修正", "遮挡", "censor"], "bar_med", 1024, 256, "normal", True, False),
        ("mat_censor_bar_thick", "经典纯黑粗海苔修正条", "Thick Black Censor Bar", "黒海苔修正バー（太）", ["黑条", "海苔", "修正", "遮挡", "censor"], "bar_thick", 1024, 384, "normal", True, False),
        ("mat_censor_bar_multi", "经典三连斜切黑海苔条组", "Triple Angled Censor Bars", "3連斜め黒海苔セット", ["三连黑条", "海苔", "修正", "遮挡"], "bar_multi", 1024, 512, "normal", True, False),
        ("mat_censor_light_soft", "柔边羽化圣光白条", "Soft Feathered Holy Light Bar", "ソフト聖光白ぼかし", ["圣光", "白光", "柔边", "修正", "light"], "light_soft", 1024, 320, "normal", False, False),
        ("mat_censor_light_strong", "强曝光高亮度圣光遮挡束", "Strong Radiant Holy Light Beam", "強発光・聖光ビーム修正", ["强圣光", "白光束", "高曝光", "修正"], "light_strong", 1024, 448, "normal", False, False),
        ("mat_censor_mosaic_fine", "细颗粒经典马赛克像素块", "Fine Manga Mosaic Block", "細かめモザイク（タイル可）", ["马赛克", "细颗粒", "平铺", "修正", "mosaic"], "mosaic_fine", 512, 512, "normal", False, True),
        ("mat_censor_mosaic_coarse", "粗颗粒经典马赛克像素块", "Coarse Manga Mosaic Block", "粗めモザイク（タイル可）", ["马赛克", "粗颗粒", "平铺", "修正", "mosaic"], "mosaic_coarse", 512, 512, "normal", False, True),
        ("mat_censor_heart_patch", "厚白边实心心形遮挡贴纸", "Solid Heart Censor Sticker", "ハート型修正シール", ["心形遮挡", "爱心修正", "遮挡", "heart"], "heart_patch", 512, 512, "normal", True, False),
        ("mat_censor_star_patch", "厚白边五角星形遮挡贴纸", "Solid Star Censor Sticker", "星型修正シール", ["星形遮挡", "星星修正", "遮挡", "star"], "star_patch", 512, 512, "normal", True, False),
        ("mat_censor_whiteout_blob", "手绘柔边涂白修正斑块", "Soft Whiteout Correction Blob", "白塗りぼかし修正パッチ", ["涂白", "白雾遮挡", "修正", "whiteout"], "whiteout_blob", 512, 512, "normal", False, False),
    ]
    for idx, (sid, zh, en, ja, tags, kind, w, h, blend, tint, tile) in enumerate(censor_specs):
        add(sid, P3, "censor_overlays", "经典修正遮挡", zh, en, ja, tags, w, h, blend, tint, tile, True,
            lambda k=kind, ww=w, hh=h, sd=580 + idx: draw_censor_overlay(ww, hh, k, seed=sd))

    # 3.6 mature_sfx (18 authentic Japanese handwritten doujin SFX with thick white manga halo)
    sfx_mat_specs = [
        ("mat_sfx_haa", "はぁ…", "はぁ…（轻叹喘息）", "Haa... (Soft Breath)", "hachi", -0.08, 0.04, (1.06, 0.84), 5.0, 12.0, 0.90, False),
        ("mat_sfx_haahaa", "はぁはぁ", "はぁはぁ（急促喘息）", "Haa-Haa (Heavy Breathing)", "potta", -0.10, 0.06, (1.04, 0.92), 7.5, 16.0, 0.84, False),
        ("mat_sfx_dokidoki", "ドキドキ", "ドキドキ（剧烈心跳）", "Doki-Doki (Heart Pounding)", "mochiy", -0.12, -0.06, (1.10, 0.94), 6.0, 14.0, 0.86, False),
        ("mat_sfx_bikku", "ビクッ", "ビクッ（骤然轻颤）", "Biku! (Sudden Shiver)", "reggae", -0.18, -0.06, (1.12, 0.86), 8.0, 15.0, 0.84, True),
        ("mat_sfx_ann", "あんっ", "あんっ（轻吟惊呼）", "Ann! (Soft Gasp)", "yuji", -0.10, -0.05, (1.08, 0.86), 7.0, 14.0, 0.86, False),
        ("mat_sfx_tsu", "っ…！", "っ…！（屏息忍耐）", "Tsu...! (Holding Breath)", "yuji", -0.12, 0.0, (0.96, 1.12), 6.0, 10.0, 0.88, False),
        ("mat_sfx_jiwa", "じわっ", "じわっ（微热泛红/渗出）", "Jiwa (Warm Spread)", "yuji", -0.08, 0.04, (1.06, 0.88), 5.0, 12.0, 0.88, False),
        ("mat_sfx_fuu", "ふぅ…", "ふぅ…（长呼一口气）", "Fuu... (Long Exhale)", "hachi", -0.06, 0.05, (1.08, 0.82), 4.0, 10.0, 0.90, False),
        ("mat_sfx_gyu", "ギュッ", "ギュッ（紧紧抓住）", "Gyu! (Tight Clench)", "yuji", -0.16, -0.04, (1.16, 0.86), 6.0, 12.0, 0.84, True),
        ("mat_sfx_zoku", "ゾクッ", "ゾクッ（酥麻战栗）", "Zoku! (Spine Chill)", "reggae", -0.20, 0.05, (1.10, 0.86), 8.5, 16.0, 0.84, True),
        ("mat_sfx_pota", "ぽたっ", "ぽたっ（水珠滴落）", "Pota (Droplet Fall)", "mochiy", -0.06, 0.06, (1.06, 0.86), 5.0, 12.0, 0.88, False),
        ("mat_sfx_toro", "とろっ", "とろっ（融化迷离）", "Toro (Melting Softly)", "hachi", -0.08, 0.08, (1.08, 0.86), 6.5, 14.0, 0.88, False),
        ("mat_sfx_dokudoku", "どくどく", "どくどく（脉动跳动）", "Doku-Doku (Throbbing Pulse)", "yuji", -0.12, 0.04, (1.06, 0.94), 6.5, 15.0, 0.84, False),
        ("mat_sfx_funya", "ふにゃ", "ふにゃ（发软绵软）", "Funya (Going Limp/Soft)", "mochiy", -0.05, 0.09, (1.06, 0.90), 8.0, 16.0, 0.88, False),
        ("mat_sfx_kuchu", "クチュ", "クチュ（湿润水声）", "Kuchu (Wet Squish SFX)", "yuji", -0.14, 0.05, (1.08, 0.92), 7.5, 16.0, 0.84, False),
        ("mat_sfx_picha", "ピチャ", "ピチャ（水花轻溅）", "Picha (Wet Splash SFX)", "potta", -0.14, -0.05, (1.08, 0.90), 7.0, 14.0, 0.84, True),
        ("mat_sfx_pikun", "ピクン", "ピクン（细微抽动）", "Pikun (Subtle Twitch)", "mochiy", -0.14, -0.06, (1.08, 0.90), 7.5, 14.0, 0.86, False),
        ("mat_sfx_mowa", "もわっ", "もわっ（热气蒸腾）", "Mowa (Steamy Heat)", "potta", -0.06, 0.06, (1.08, 0.86), 6.0, 14.0, 0.88, False),
    ]
    for idx, (sid, txt, zh, en, fstyle, sl, arc, scp, jd, jy, sp, spl) in enumerate(sfx_mat_specs):
        add(sid, P3, "mature_sfx", "本子手写风拟声词", zh, en, txt, ["本子拟声词", "手写风", "黑白SFX", txt], 1024, 512, "normal", True, False, True,
            lambda t=txt, fs=fstyle, s1=sl, a1=arc, sc=scp, j_d=jd, j_y=jy, sr=sp, sp1=spl, sd=600 + idx:
                (render_manga_sfx(fm, t, 1024, 512, fs, INK, WHITE, None, None, s1, a1, sc, j_d, j_y, sr, False, sp1, sd), None))

    return items


# ===========================================================================
# Contact Sheet Visual Verification Builder
# ===========================================================================
def build_contact_sheet(entries: List[Dict[str, Any]], out_path: Path, title: str) -> None:
    cols = 8
    cell_w, cell_h = 220, 210
    header_h = 56
    rows = math.ceil(len(entries) / cols)
    sheet = Image.new("RGBA", (cols * cell_w, header_h + rows * cell_h), (236, 238, 244, 255))
    dr = ImageDraw.Draw(sheet)

    # Checkerboard backdrop inside preview area so both white & black stickers show clearly!
    sq = 16
    for y in range(header_h, sheet.height, sq):
        for x in range(0, sheet.width, sq):
            col = (212, 216, 224, 255) if ((x // sq + y // sq) % 2 == 0) else (188, 194, 206, 255)
            dr.rectangle((x, y, x + sq - 1, y + sq - 1), fill=col)

    dr.rectangle((0, 0, sheet.width, header_h), fill=(26, 28, 36, 255))
    dr.text((18, 16), f"{title} ({len(entries)} items)", fill=(255, 255, 255, 255))

    for i, entry in enumerate(entries):
        r, col_i = divmod(i, cols)
        x0 = col_i * cell_w
        y0 = header_h + r * cell_h
        img_path = BASE_DIR / entry["file"]
        im = Image.open(img_path).convert("RGBA")
        im.thumbnail((cell_w - 20, cell_h - 46), Image.Resampling.LANCZOS)
        px = x0 + (cell_w - im.width) // 2
        py = y0 + (cell_h - 32 - im.height) // 2
        sheet.alpha_composite(im, (px, py))
        dr.rectangle((x0, y0, x0 + cell_w - 1, y0 + cell_h - 1), outline=(90, 96, 110, 180), width=1)
        dr.rectangle((x0 + 1, y0 + cell_h - 30, x0 + cell_w - 2, y0 + cell_h - 2), fill=(28, 30, 38, 220))
        label = entry["id"]
        if len(label) > 26:
            label = label[:24] + ".."
        dr.text((x0 + 6, y0 + cell_h - 24), label, fill=(240, 244, 255, 255))

    out_path.parent.mkdir(parents=True, exist_ok=True)
    sheet.convert("RGB").save(out_path, "PNG", optimize=True)


# ===========================================================================
# Main Runner & QA Verifier
# ===========================================================================
def main() -> None:
    fm = FontManager(FONT_DIR)
    catalog = build_catalog(fm)
    print(f"Generating {len(catalog)} manga stickers into: {BASE_DIR}")

    manifest_items: List[Dict[str, Any]] = []
    svg_count = 0
    qa_errors: List[str] = []

    for idx, spec in enumerate(catalog, 1):
        img, svg_str = spec["render"]()
        rel_png = f'{spec["pack"]}/{spec["category"]}/{spec["id"]}.png'
        out_png = BASE_DIR / rel_png
        out_png.parent.mkdir(parents=True, exist_ok=True)
        img.save(out_png, "PNG", optimize=True)

        rel_svg: Optional[str] = None
        if svg_str:
            rel_svg = f'svg/{spec["pack"]}/{spec["category"]}/{spec["id"]}.svg'
            out_svg = BASE_DIR / rel_svg
            out_svg.parent.mkdir(parents=True, exist_ok=True)
            out_svg.write_text(svg_str, encoding="utf-8")
            svg_count += 1

        # QA Check: dimensions, RGBA, non-empty alpha
        arr = np.array(img)
        if img.mode != "RGBA" or img.size != (spec["width"], spec["height"]):
            qa_errors.append(f'{spec["id"]}: invalid mode/size {img.mode} {img.size}')
        non_zero_alpha = float(np.count_nonzero(arr[..., 3] > 8)) / (spec["width"] * spec["height"])
        if non_zero_alpha < 0.004:
            qa_errors.append(f'{spec["id"]}: nearly empty alpha ({non_zero_alpha:.4%})')

        record: Dict[str, Any] = {
            "id": spec["id"],
            "pack": spec["pack"],
            "category": spec["category"],
            "category_zh": spec["category_zh"],
            "name_zh": spec["name_zh"],
            "name_en": spec["name_en"],
            "name_ja": spec["name_ja"],
            "tags": spec["tags"],
            "file": rel_png,
            "format": "png",
            "width": spec["width"],
            "height": spec["height"],
            "default_blend_mode": spec["default_blend_mode"],
            "tintable": spec["tintable"],
            "tileable": spec["tileable"],
            "is_mature": spec["is_mature"],
            "license": "CC0-1.0",
        }
        if rel_svg:
            record["svg_file"] = rel_svg
        manifest_items.append(record)

    manifest = {
        "schema_version": 1,
        "pack_id": "wof_comic_stickers_builtin",
        "pack_version": "1.0.0",
        "total_count": len(manifest_items),
        "svg_count": svg_count,
        "packs": [
            {
                "id": "01_manga_general",
                "name_zh": "普通日漫通用",
                "name_en": "General Japanese Manga",
                "name_ja": "一般漫画汎用",
                "is_mature": False,
                "order": 1,
                "count": sum(1 for x in manifest_items if x["pack"] == "01_manga_general"),
            },
            {
                "id": "02_manga_monochrome",
                "name_zh": "黑白本子专用",
                "name_en": "Monochrome Manga & Doujin",
                "name_ja": "モノクロ漫画・同人",
                "is_mature": False,
                "order": 2,
                "count": sum(1 for x in manifest_items if x["pack"] == "02_manga_monochrome"),
            },
            {
                "id": "03_mature_effects",
                "name_zh": "成人向特效与修正",
                "name_en": "Mature Monochrome FX & Censors",
                "name_ja": "大人向け演出・擬音・修正",
                "is_mature": True,
                "order": 3,
                "count": sum(1 for x in manifest_items if x["pack"] == "03_mature_effects"),
            },
        ],
        "items": manifest_items,
    }

    manifest_path = BASE_DIR / "manifest.json"
    manifest_path.write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")

    # Build 3 visual QA contact sheets
    for pack_id, title in [
        ("01_manga_general", "Zone 1: General Japanese Manga"),
        ("02_manga_monochrome", "Zone 2: Monochrome Manga & Screentones"),
        ("03_mature_effects", "Zone 3: Mature Doujin FX, SFX & Censors"),
    ]:
        subset = [x for x in manifest_items if x["pack"] == pack_id]
        build_contact_sheet(subset, PREVIEW_DIR / f"contact_{pack_id}.png", title)

    print(f"DONE! Total PNG: {len(manifest_items)}, Companion SVG: {svg_count}")
    for p in manifest["packs"]:
        print(f"  - {p['id']} ({p['name_zh']}): {p['count']} items")
    if qa_errors:
        print("QA WARNINGS:", qa_errors)
    else:
        print("QA PASS: All 157 PNGs verified (valid RGBA, exact target dimensions, non-empty transparent channels).")


if __name__ == "__main__":
    main()
