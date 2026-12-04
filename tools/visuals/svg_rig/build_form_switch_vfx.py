"""Pure-code procedural & asset-derived VFX textures for Denia's exaggerated
Brainstorm-A ("Abyssal Mirror") Dual-Direction Form Switch animations:
  - Pink -> Dark ("渊镜吞光 · 裂爪拖拽沉渊 · 黑洞破浪降临", 1.48s)
  - Dark -> Pink ("溺入柔泡幻梦 · 红手套倒影牵手调换 · 彩泡喷泉跃出", 1.42s)

v2 Quality Upgrade:
  - Separates horizontal perspective FOAM COLLAR from upward-traveling BALLISTIC SPLASH JETS
    so water never squashes downward like a rubber accordion.
  - Replaces dense dark bubble wad with clean luminous flanking pearlescent bubble streams
    that keep character faces completely clear and glowing.
  - Adds dynamic water-veil slash trails onto BreachClawR/L cuffs.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(r"e:\STS2_mod\myModresources\denia")
DARK_DIR = ROOT / "images" / "code_anim" / "denia_dark"
OUT_DIR = ROOT / "images" / "code_anim" / "denia_switch"
CACHE = Path(r"e:\STS2_mod\.cache")
PREV_DIR = CACHE / "rig_preview"


def _save_part(im: Image.Image, pid: str, anchor_xy: tuple[float, float], display_w: float, meta: dict) -> tuple[str, Image.Image]:
    path = OUT_DIR / f"{pid}.png"
    im.save(path)
    display_h = display_w * (im.height / max(1, im.width))
    meta[pid] = {
        "id": pid,
        "png": f"res://images/code_anim/denia_switch/{pid}.png",
        "size": [im.width, im.height],
        "display_size": [round(display_w, 2), round(display_h, 2)],
        "anchor": [anchor_xy[0], anchor_xy[1]],
    }
    return pid, im


def make_mirror_pool(mode: str) -> Image.Image:
    """Elliptical luminous dimensional mirror surface (1160x380)."""
    w, h = 1160, 380
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    nx = (xs - w * 0.5) / (w * 0.48)
    ny = (ys - h * 0.5) / (h * 0.46)
    r = np.sqrt(nx * nx + ny * ny)
    ang = np.arctan2(ny, nx)

    rgba = np.zeros((h, w, 4), dtype=np.float32)
    inside = np.clip(1.0 - (r - 0.85) / 0.14, 0.0, 1.0)
    inside = inside * inside * (3.0 - 2.0 * inside)

    spiral = np.sin(r * 22.0 - ang * 3.0) * 0.5 + 0.5
    rings = np.power(np.clip(np.sin(r * 32.0) * 0.5 + 0.5, 0.0, 1.0), 3.0)
    event_rim = np.exp(-((r - 0.84) ** 2) / 0.0024)
    inner_ring = np.exp(-((r - 0.58) ** 2) / 0.0036) * 0.60
    core_disc = np.exp(-(r * r) / 0.16)

    if mode == "void":
        base = np.array([10.0, 7.0, 28.0], dtype=np.float32)
        swirl_c = np.array([92.0, 42.0, 188.0], dtype=np.float32)
        rim_c = np.array([122.0, 238.0, 255.0], dtype=np.float32)
        mid_c = np.array([224.0, 96.0, 255.0], dtype=np.float32)
        rgb = (
            base[None, None, :]
            + swirl_c[None, None, :] * (0.40 * spiral + 0.34 * rings)[:, :, None]
            + mid_c[None, None, :] * (0.50 * inner_ring + 0.25 * event_rim)[:, :, None]
            + rim_c[None, None, :] * (0.98 * event_rim + 0.18 * core_disc)[:, :, None]
        )
        alpha = np.clip((0.38 * np.clip(1.0 - r * 0.22, 0.32, 1.0) + 0.62 * event_rim + 0.24 * inner_ring) * inside, 0.0, 0.94)
    else:
        base = np.array([58.0, 40.0, 108.0], dtype=np.float32)
        sakura_c = np.array([255.0, 162.0, 230.0], dtype=np.float32)
        aqua_c = np.array([138.0, 246.0, 255.0], dtype=np.float32)
        gold_c = np.array([255.0, 240.0, 198.0], dtype=np.float32)
        rgb = (
            base[None, None, :]
            + sakura_c[None, None, :] * (0.50 * spiral + 0.46 * inner_ring + 0.38 * core_disc)[:, :, None]
            + aqua_c[None, None, :] * (0.76 * event_rim + 0.42 * rings)[:, :, None]
            + gold_c[None, None, :] * (0.36 * event_rim)[:, :, None]
        )
        alpha = np.clip((0.32 + 0.62 * event_rim + 0.20 * inner_ring) * inside, 0.0, 0.92)

    rng = np.random.default_rng(707 if mode == "void" else 909)
    for _ in range(95):
        rr = rng.uniform(0.08, 0.88)
        aa = rng.uniform(0, math.tau)
        px = int(w * 0.5 + rr * math.cos(aa) * w * 0.46)
        py = int(h * 0.5 + rr * math.sin(aa) * h * 0.42)
        rad = rng.integers(1, 3)
        cv2.circle(rgb, (px, py), int(rad), (242.0, 250.0, 255.0), -1, cv2.LINE_AA)

    rgba[..., :3] = np.clip(rgb, 0, 255)
    rgba[..., 3] = np.clip(alpha * 255.0, 0, 255)
    return Image.fromarray(rgba.astype(np.uint8), "RGBA")


def make_mirror_cracks() -> Image.Image:
    """Razor-sharp radial Aleph-1 void glass fractures across mirror (1160x380)."""
    w, h = 1160, 380
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dr = ImageDraw.Draw(canvas)
    dr_g = ImageDraw.Draw(glow)
    rng = np.random.default_rng(42)

    cx, cy = w * 0.5, h * 0.5
    for k in range(16):
        ang = (k / 16.0) * math.tau + rng.uniform(-0.12, 0.12)
        pts = [(cx + math.cos(ang) * 28.0, cy + math.sin(ang) * 10.0)]
        cur_r = 32.0
        max_r = rng.uniform(0.68, 0.96)
        for seg in range(5):
            cur_r += (max_r - 0.08) / 5.0
            a_j = ang + rng.uniform(-0.18, 0.18)
            px = cx + math.cos(a_j) * cur_r * w * 0.47
            py = cy + math.sin(a_j) * cur_r * h * 0.44
            pts.append((px, py))
            if seg == 2 and k % 2 == 0:
                b_ang = a_j + rng.choice([-0.42, 0.42])
                b_pts = [(px, py), (px + math.cos(b_ang) * 110.0, py + math.sin(b_ang) * 38.0)]
                dr_g.line(b_pts, fill=(190, 95, 255, 220), width=6)
                dr.line(b_pts, fill=(185, 248, 255, 255), width=2)
        dr_g.line(pts, fill=(105, 220, 255, 235), width=9)
        dr.line(pts, fill=(242, 252, 255, 255), width=3)

    for ring_s in [0.34, 0.62]:
        poly = []
        for k in range(12):
            a = (k / 12.0) * math.tau + ring_s
            poly.append((cx + math.cos(a) * w * 0.45 * ring_s, cy + math.sin(a) * h * 0.42 * ring_s))
        poly.append(poly[0])
        dr_g.line(poly, fill=(210, 90, 255, 190), width=6)
        dr.line(poly, fill=(235, 248, 255, 240), width=2)

    glow_blur = glow.filter(ImageFilter.GaussianBlur(5.0))
    merged = Image.alpha_composite(glow_blur, canvas)
    arr = np.array(merged).astype(np.float32)
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    nx = (xs - w * 0.5) / (w * 0.48)
    ny = (ys - h * 0.5) / (h * 0.46)
    r = np.sqrt(nx * nx + ny * ny)
    ell_fade = np.clip(1.0 - (r - 0.65) / 0.30, 0.0, 1.0)
    arr[..., 3] *= (ell_fade * ell_fade)
    return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), "RGBA")


def make_foam_collar(mode: str) -> Image.Image:
    """Painterly luminous splash surf ring & outward water tongues (1160x320, soft translucent gradients)."""
    S = 2
    W, H = 1160 * S, 320 * S
    base = np.zeros((H, W, 4), dtype=np.uint8)
    aura = np.zeros((H, W, 4), dtype=np.uint8)
    rng = np.random.default_rng(301 if mode == "void" else 302)

    cx, cy = W * 0.5, H * 0.58
    if mode == "void":
        body = (42, 24, 108, 120)
        mid = (165, 68, 248, 195)
        hi = (128, 244, 255, 225)
        foam = (240, 248, 255, 245)
    else:
        body = (212, 160, 255, 115)
        mid = (255, 182, 236, 185)
        hi = (162, 250, 255, 220)
        foam = (255, 252, 255, 240)

    # Soft multi-ring watercolor glow crest (zero hard outline cartoon border!)
    for rad_m, wid, col in [(1.00, 18, body), (0.94, 11, mid), (0.98, 5, hi)]:
        pts = []
        for i in range(73):
            ang = (i / 72.0) * math.tau
            sc = 1.0 + 0.08 * math.sin(ang * 7.0 + 0.4) + 0.05 * math.cos(ang * 11.0)
            px = cx + math.cos(ang) * 415 * S * rad_m * sc
            py = cy + math.sin(ang) * 102 * S * rad_m * sc - 14 * S * max(0.0, math.sin(ang))
            pts.append((px, py))
        cv2.polylines(aura if wid > 8 else base, [np.array(pts, dtype=np.int32)], True, col, int(wid * S), cv2.LINE_AA)

    # Delicate tapered radial splash wisps fading cleanly toward outer edge
    for k in range(24):
        ang = (k / 24.0) * math.tau + rng.uniform(-0.07, 0.07)
        r0 = rng.uniform(295, 345) * S
        r1 = rng.uniform(415, 525) * S
        lift = rng.uniform(18, 62) * S
        p0 = (cx + math.cos(ang) * r0, cy + math.sin(ang) * r0 * 0.23)
        p1 = (cx + math.cos(ang) * ((r0 + r1) * 0.55), cy + math.sin(ang) * r0 * 0.17 - lift * 0.72)
        p2 = (cx + math.cos(ang) * r1, cy + math.sin(ang) * r1 * 0.21 - lift)
        cv2.polylines(aura, [np.array([p0, p1], dtype=np.int32)], False, mid, int(7 * S), cv2.LINE_AA)
        cv2.polylines(base, [np.array([p0, p1, p2], dtype=np.int32)], False, foam if k % 2 == 0 else hi, int(2.6 * S), cv2.LINE_AA)

    for _ in range(52):
        ang = rng.uniform(0, math.tau)
        rr = rng.uniform(270, 535) * S
        px = int(cx + math.cos(ang) * rr)
        py = int(cy + math.sin(ang) * rr * 0.23 - rng.uniform(8, 92) * S)
        rad = int(rng.uniform(3, 8) * S)
        cv2.ellipse(base, (px, py), (rad, max(2, rad // 2)), math.degrees(ang) * 0.2, 0, 360, hi if _ % 2 == 0 else foam, -1, cv2.LINE_AA)

    merged = Image.alpha_composite(Image.fromarray(aura, "RGBA").filter(ImageFilter.GaussianBlur(11 * S)), Image.fromarray(base, "RGBA"))
    m_arr = np.array(merged).astype(np.float32)
    ys_c, xs_c = np.mgrid[0:H, 0:W].astype(np.float32)
    r_ell = np.sqrt(((xs_c - cx) / (255 * S)) ** 2 + ((ys_c - cy) / (65 * S)) ** 2)
    outer_ell = np.sqrt(((xs_c - cx) / (535 * S)) ** 2 + ((ys_c - cy) / (155 * S)) ** 2)
    m_arr[..., 3] *= np.clip((r_ell - 0.68) / 0.45, 0.0, 1.0) * np.clip(1.0 - (outer_ell - 0.85) / 0.20, 0.0, 1.0)
    return Image.fromarray(np.clip(m_arr, 0, 255).astype(np.uint8), "RGBA").resize((1160, 320), Image.Resampling.LANCZOS)


def make_water_plume(mode: str) -> Image.Image:
    """Asymmetric curling fluid water whips & airborne spray (960x780, bottom-center anchored).
    Designed to TRANSLATE UPWARD and spread outward rather than accordion-squashing vertically."""
    S = 2
    W, H = 960 * S, 780 * S
    base = np.zeros((H, W, 4), dtype=np.uint8)
    aura = np.zeros((H, W, 4), dtype=np.uint8)
    rng = np.random.default_rng(2026 if mode == "void" else 1337)

    cx = W * 0.5
    by = H - 36 * S

    if mode == "void":
        body_col = (24, 14, 62, 224)
        mid_col = (160, 66, 245, 232)
        hi_col = (122, 242, 255, 255)
        edge_col = (245, 250, 255, 255)
    else:
        body_col = (192, 140, 248, 198)
        mid_col = (255, 174, 228, 222)
        hi_col = (150, 248, 255, 248)
        edge_col = (255, 252, 255, 255)

    # Open asymmetric curling liquid ribbons (wider U-channel in center so character torso gleams clearly!)
    waves = [
        (-168, 72, -210, -210, -340, -430, -435, -365, 32),
        ( 168, 72,  210, -210,  340, -430,  435, -365, 32),
        (-112, 62, -135, -320, -225, -575, -318, -555, 26),
        ( 126, 58,  155, -295,  245, -535,  330, -515, 25),
        (-215, 56, -285, -125, -400, -205, -455, -135, 22),
        ( 215, 56,  285, -125,  400, -205,  455, -135, 22),
    ]
    for xb, hwb, c1x, c1y, c2x, c2y, xt, yt, hwm in waves:
        pts_l, pts_r = [], []
        steps = 34
        for i in range(steps + 1):
            t = i / steps
            u = 1.0 - t
            px = (u**3) * (cx + xb * S) + 3 * (u**2) * t * (cx + c1x * S) + 3 * u * (t**2) * (cx + c2x * S) + (t**3) * (cx + xt * S)
            py = (u**3) * by + 3 * (u**2) * t * (by + c1y * S) + 3 * u * (t**2) * (by + c2y * S) + (t**3) * (by + yt * S)
            w_cur = (hwb * (u**1.4) + hwm * math.sin(t * math.pi)) * S + 1.2 * S * u
            ang_w = math.atan2(c1y, (xt - xb))
            nx_p, ny_p = -math.sin(ang_w) * 0.24 + 0.92, math.cos(ang_w) * 0.14
            pts_l.append((px - w_cur * nx_p, py - w_cur * ny_p * 0.35))
            pts_r.append((px + w_cur * nx_p, py + w_cur * ny_p * 0.35))
        poly = np.array(pts_l + list(reversed(pts_r)), dtype=np.int32)
        cv2.fillPoly(base, [poly], body_col, cv2.LINE_AA)
        pts_mid = [((a[0] * 0.6 + b[0] * 0.4), (a[1] * 0.6 + b[1] * 0.4)) for a, b in zip(pts_l, pts_r)]
        cv2.polylines(aura, [np.array(pts_mid[:-3], dtype=np.int32)], False, mid_col, int(18 * S), cv2.LINE_AA)
        cv2.polylines(base, [np.array(pts_l[:-2], dtype=np.int32)], False, hi_col, int(5.0 * S), cv2.LINE_AA)
        cv2.polylines(base, [np.array(pts_l[2:-5], dtype=np.int32)], False, edge_col, int(2.4 * S), cv2.LINE_AA)

    # Flying spray beads breaking cleanly off tips (open window in center!)
    for _ in range(58):
        side = -1.0 if rng.random() < 0.5 else 1.0
        dx = side * rng.uniform(115, 455) * S
        dy = -rng.uniform(140, 720) * S
        rad = rng.uniform(5, 14) * S
        pt = (int(cx + dx), int(by + dy))
        col_d = hi_col if rng.random() < 0.55 else mid_col
        cv2.ellipse(base, pt, (int(rad * 0.58), int(rad * 1.45)), float(dx / (13 * S)), 0, 360, col_d, -1, cv2.LINE_AA)
        if mode == "bubble":
            cv2.circle(base, (int(pt[0] - rad * 0.2), int(pt[1] - rad * 0.3)), int(max(2, rad * 0.35)), edge_col, -1, cv2.LINE_AA)

    aura_pil = Image.fromarray(aura, "RGBA").filter(ImageFilter.GaussianBlur(7.0 * S))
    base_pil = Image.fromarray(base, "RGBA")
    merged = Image.alpha_composite(aura_pil, base_pil)
    # Tall deep bottom feather (`210px` soft gradient) so wave roots dissolve effortlessly into mirror surface
    m_arr = np.array(merged).astype(np.float32)
    ys_m, xs_m = np.mgrid[0:H, 0:W].astype(np.float32)
    bowl_curve = (H - 8 * S) - 24 * S * (1.0 - np.clip(((xs_m - cx) / (280 * S)) ** 2, 0.0, 1.0))
    fade_y = np.clip((bowl_curve - ys_m) / (215 * S), 0.0, 1.0)
    m_arr[..., 3] *= (fade_y ** 1.35)
    return Image.fromarray(np.clip(m_arr, 0, 255).astype(np.uint8), "RGBA").resize((960, 780), Image.Resampling.LANCZOS)


def make_droplet_spray(mode: str) -> Image.Image:
    """Pure airborne glistening droplets & speed-wisps (`ZERO flat bottom cutline` — travels upward cleanly into sky!)."""
    w, h = 920, 760
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dr = ImageDraw.Draw(im)
    dr_g = ImageDraw.Draw(glow)
    rng = np.random.default_rng(404 if mode == "void" else 505)

    c_hi = (145, 248, 255, 245)
    c_mid = (205, 110, 255, 225) if mode == "void" else (255, 168, 232, 230)
    c_core = (245, 252, 255, 255)

    for i in range(62):
        side = -1.0 if i % 2 == 0 else 1.0
        x = w * 0.5 + side * rng.uniform(135, 420)
        y = rng.uniform(85, h - 105)
        len_y = rng.uniform(16, 46)
        rad = rng.uniform(3.0, 9.5)
        tilt = side * rng.uniform(4, 18)
        col = c_hi if i % 3 != 0 else c_mid
        dr_g.ellipse([x - rad * 1.6, y - len_y * 0.65, x + rad * 1.6, y + len_y * 0.65], fill=(col[0], col[1], col[2], 145))
        dr.polygon([(x - rad * 0.5, y), (x + tilt * 0.6, y - len_y * 0.65), (x + rad * 0.5, y), (x - tilt * 0.2, y + len_y * 0.35)], fill=col)
        dr.ellipse([x - rad * 0.35, y - len_y * 0.25, x + rad * 0.35, y + len_y * 0.15], fill=c_core)

    return Image.alpha_composite(glow.filter(ImageFilter.GaussianBlur(5.0)), im)


def make_breach_claws(meta: dict) -> list[tuple[str, Image.Image]]:
    """Derive gripping Voidmatter breach claws with luminous cyan-violet trailing wake streaks."""
    src = Image.open(DARK_DIR / "dark_claw_l.png").convert("RGBA")
    sub = src.crop((520, 0, src.width, 1650))
    arr = np.array(sub).astype(np.float32)
    h, w, _ = arr.shape
    ys, xs = np.mgrid[0:h, 0:w]
    arr[(xs < 275) & (ys > 920), 3] = 0.0
    arr[..., 3] *= np.clip((1580.0 - ys) / 140.0, 0.0, 1.0)
    sub_clean = Image.fromarray(arr.astype(np.uint8), "RGBA")
    sub_rot = sub_clean.rotate(19.0, resample=Image.Resampling.BICUBIC, expand=True)

    rarr = np.array(sub_rot)
    rys, rxs = np.nonzero(rarr[..., 3] > 6)
    x0, y0 = max(0, int(rxs.min()) - 14), max(0, int(rys.min()) - 14)
    x1, y1 = min(sub_rot.width, int(rxs.max()) + 15), min(sub_rot.height, int(rys.max()) + 15)
    claw_r = Image.fromarray(rarr[y0:y1, x0:x1], "RGBA")

    # Add fluid curved S-wisp neon speed curves hugging the cuff -> stalk (`zero rigid straight ruler lines!`)
    streak = Image.new("RGBA", claw_r.size, (0, 0, 0, 0))
    dr = ImageDraw.Draw(streak)
    cw, ch = claw_r.size
    for sx_frac, amp, col in [(0.45, 22, (115, 242, 255, 160)), (0.58, -18, (215, 108, 255, 145))]:
        wpts = []
        for s in range(18):
            tf = s / 17.0
            y = ch * (0.44 + 0.44 * tf)
            x = cw * sx_frac + math.sin(tf * math.pi * 1.4) * amp + tf * 28.0
            wpts.append((x, y))
        dr.line(wpts, fill=col, width=5)
    claw_r = Image.alpha_composite(streak.filter(ImageFilter.GaussianBlur(4.0)), claw_r)
    claw_l = claw_r.transpose(Image.Transpose.FLIP_LEFT_RIGHT)

    return [
        _save_part(claw_r, "breach_grab_claw_r", (0.50, 0.86), 440.0, meta),
        _save_part(claw_l, "breach_grab_claw_l", (0.50, 0.86), 440.0, meta),
    ]


def make_impact_cutin() -> Image.Image:
    """Blinding dimensional horizon tear beam + sharp cyan/magenta diamond flare (1280x520)."""
    w, h = 1280, 520
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dr = ImageDraw.Draw(canvas)
    dr_g = ImageDraw.Draw(glow)

    cx, cy = w * 0.5, h * 0.5
    beam_outer = [(20, cy), (cx - 120, cy - 28), (cx, cy - 86), (cx + 120, cy - 28), (w - 20, cy),
                  (cx + 120, cy + 28), (cx, cy + 86), (cx - 120, cy + 28)]
    dr_g.polygon(beam_outer, fill=(140, 232, 255, 225))
    dr_g.polygon([(cx - 18, cy - 230), (cx + 18, cy), (cx, cy + 230), (cx - 18, cy)], fill=(215, 85, 255, 235))
    dr_g.ellipse([cx - 135, cy - 125, cx + 135, cy + 125], fill=(200, 120, 255, 200))

    beam_core = [(65, cy), (cx - 80, cy - 9), (cx, cy - 38), (cx + 80, cy - 9), (w - 65, cy),
                 (cx + 80, cy + 9), (cx, cy + 38), (cx - 80, cy + 9)]
    dr.polygon(beam_core, fill=(248, 252, 255, 255))
    dr.polygon([(cx - 12, cy - 170), (cx + 12, cy), (cx, cy + 170), (cx - 12, cy)], fill=(245, 252, 255, 255))

    rng = np.random.default_rng(77)
    for ang_deg in [-24, -10, 12, 26, 155, 168, -155, -170]:
        a = math.radians(ang_deg)
        pts = [(cx, cy)]
        for s in range(1, 5):
            r = s * 115 + rng.uniform(-15, 15)
            aj = a + rng.uniform(-0.14, 0.14)
            pts.append((cx + math.cos(aj) * r, cy + math.sin(aj) * r))
        dr_g.line(pts, fill=(95, 240, 255, 235), width=7)
        dr.line(pts, fill=(14, 10, 32, 255), width=3)

    return Image.alpha_composite(glow.filter(ImageFilter.GaussianBlur(14.0)), canvas)


def make_shards_cluster() -> Image.Image:
    """Geometric Aleph-1 void prisms & fractured mirror glass shards (512x512)."""
    w, h = 512, 512
    canvas = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    glow = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    dr = ImageDraw.Draw(canvas)
    dr_g = ImageDraw.Draw(glow)
    rng = np.random.default_rng(314)

    for i in range(28):
        a = (i / 28.0) * math.tau + rng.uniform(-0.2, 0.2)
        rad = rng.uniform(76, 228)
        px = w * 0.5 + math.cos(a) * rad
        py = h * 0.5 + math.sin(a) * rad
        sz = rng.uniform(15, 36)
        rot = a + rng.uniform(-0.6, 0.6)
        pts = []
        for v in range(4):
            va = rot + v * math.pi * 0.5 + (0.22 if v % 2 else -0.1)
            vr = sz * (1.28 if v % 2 == 0 else 0.52)
            pts.append((px + math.cos(va) * vr, py + math.sin(va) * vr))
        dr_g.polygon(pts, fill=(175, 78, 255, 225) if i % 2 == 0 else (95, 236, 255, 225))
        dr.polygon(pts, fill=(45, 26, 98, 242) if i % 2 == 0 else (28, 52, 118, 242),
                   outline=(165, 248, 255, 255) if i % 2 else (240, 145, 255, 255), width=2)

    return Image.alpha_composite(glow.filter(ImageFilter.GaussianBlur(6.0)), canvas)


def make_bubble_stream() -> Image.Image:
    """Delicate radiant holographic soap-bubble ribbon (`NO muddy gray center!`) for flanking ascending arcs (380x680)."""
    w, h = 380, 680
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    rng = np.random.default_rng(818)
    palettes = [
        ((255, 168, 232), (145, 248, 255)),
        ((155, 246, 255), (255, 205, 245)),
        ((216, 178, 255), (255, 246, 198)),
    ]

    # S-curve graceful rising bubble trail + 4-point fairy sparkle glints
    for i in range(14):
        t = i / 13.0
        cx = w * 0.5 + math.sin(t * math.tau * 0.85) * 95.0 + rng.uniform(-24, 24)
        cy = h * (0.86 - 0.72 * t) + rng.uniform(-16, 16)
        r = rng.uniform(11, 29) * (1.05 - 0.25 * t)
        c1, c2 = palettes[i % len(palettes)]

        bub = Image.new("RGBA", (int(r * 2 + 24), int(r * 2 + 24)), (0, 0, 0, 0))
        bw = bub.width
        ys, xs = np.mgrid[0:bw, 0:bw].astype(np.float32)
        dx = (xs - bw * 0.5) / r
        dy = (ys - bw * 0.5) / r
        rr = np.sqrt(dx * dx + dy * dy)
        inside = np.clip((1.0 - rr) * 5.5, 0.0, 1.0)
        halo = np.exp(-((rr - 0.96) ** 2) / 0.018) * 0.45
        fresnel = np.power(np.clip(rr, 0.0, 1.0), 3.2)
        spec = np.exp(-((dx + 0.42) ** 2 + (dy + 0.42) ** 2) / 0.055)
        spec2 = np.exp(-((dx - 0.36) ** 2 + (dy - 0.36) ** 2) / 0.03) * 0.55

        arr = np.zeros((bw, bw, 4), dtype=np.float32)
        mix_t = np.clip((dx + dy) * 0.5 + 0.5, 0.0, 1.0)
        rim_rgb = np.array(c1, dtype=np.float32)[None, None, :] * (1.0 - mix_t[:, :, None]) + np.array(c2, dtype=np.float32)[None, None, :] * mix_t[:, :, None]
        bright_rgb = np.clip(rim_rgb * 1.15 + 45.0, 0, 255)
        # Keep interior crystalline clear (no murky gray shadow film!) and rim brightly glowing!
        arr[..., :3] = np.clip(bright_rgb + 255.0 * (spec + spec2)[:, :, None], 0, 255)
        arr[..., 3] = np.clip((0.76 * fresnel * inside + 0.95 * (spec + spec2) * inside + halo * (1.0 - inside * 0.4)) * 240.0, 0, 255)
        im.alpha_composite(Image.fromarray(arr.astype(np.uint8), "RGBA"), (int(cx - bw * 0.5), int(cy - bw * 0.5)))

    # Add tiny bright 4-point star sparkles along the trail
    dr = ImageDraw.Draw(im)
    for k in range(12):
        sx = int(w * 0.5 + rng.uniform(-130, 130))
        sy = int(rng.uniform(70, h - 70))
        s = rng.uniform(7, 14)
        col = (255, 245, 255, 245) if k % 2 == 0 else (175, 250, 255, 245)
        dr.polygon([(sx, sy - s), (sx + s * 0.24, sy - s * 0.24), (sx + s, sy), (sx + s * 0.24, sy + s * 0.24),
                    (sx, sy + s), (sx - s * 0.24, sy + s * 0.24), (sx - s, sy), (sx - s * 0.24, sy - s * 0.24)], fill=col)

    return im


def make_wand_spin_arc() -> Image.Image:
    """Golden-pink crescent motion-trail aura for catching spinning Star-Wand (440x440)."""
    w, h = 440, 440
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    dx = (xs - w * 0.5) / (w * 0.44)
    dy = (ys - h * 0.5) / (h * 0.44)
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dy, dx)

    ring1 = np.exp(-((r - 0.76) ** 2) / 0.008)
    ring2 = np.exp(-((r - 0.58) ** 2) / 0.012) * 0.65
    arc_fade = np.clip(0.55 + 0.45 * np.sin(ang * 2.0 + 0.6), 0.12, 1.0)

    arr = np.zeros((h, w, 4), dtype=np.float32)
    pink = np.array([255.0, 145.0, 224.0], dtype=np.float32)
    gold = np.array([255.0, 238.0, 175.0], dtype=np.float32)
    cyan = np.array([132.0, 244.0, 255.0], dtype=np.float32)

    arr[..., :3] = np.clip(pink[None, None, :] * ring1[:, :, None] + gold[None, None, :] * ring2[:, :, None] + cyan[None, None, :] * (0.4 * ring1 * (1.0 - arc_fade))[:, :, None], 0, 255)
    arr[..., 3] = np.clip((ring1 + ring2) * arc_fade * 245.0, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_reflect_mask() -> Image.Image:
    """Smooth opaque white ellipse (1160x380) used with CanvasItem.CLIP_CHILDREN_ONLY for planar mirror clipping."""
    w, h = 1160, 380
    ys, xs = np.mgrid[0:h, 0:w].astype(np.float32)
    nx = (xs - w * 0.5) / (w * 0.46)
    ny = (ys - h * 0.5) / (h * 0.43)
    r = np.sqrt(nx * nx + ny * ny)
    inside = np.clip(1.0 - (r - 0.86) / 0.12, 0.0, 1.0)
    inside = inside * inside * (3.0 - 2.0 * inside)
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    arr[..., :3] = 255
    arr[..., 3] = np.clip(inside * 255.0, 0, 255).astype(np.uint8)
    return Image.fromarray(arr, "RGBA")


def main() -> None:
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    PREV_DIR.mkdir(parents=True, exist_ok=True)
    meta: dict[str, dict] = {}
    panels: list[tuple[str, Image.Image]] = []

    panels.append(_save_part(make_mirror_pool("void"), "void_mirror_pool", (0.5, 0.5), 1160.0, meta))
    panels.append(_save_part(make_mirror_pool("pink"), "pink_mirror_pool", (0.5, 0.5), 1160.0, meta))
    panels.append(_save_part(make_mirror_cracks(), "mirror_crack_ring", (0.5, 0.5), 1160.0, meta))
    panels.append(_save_part(make_foam_collar("void"), "foam_collar_void", (0.5, 0.58), 1160.0, meta))
    panels.append(_save_part(make_foam_collar("pink"), "foam_collar_pink", (0.5, 0.58), 1160.0, meta))
    panels.append(_save_part(make_water_plume("void"), "void_water_plume", (0.5, 0.96), 960.0, meta))
    panels.append(_save_part(make_water_plume("bubble"), "bubble_water_plume", (0.5, 0.96), 960.0, meta))
    panels.append(_save_part(make_droplet_spray("void"), "void_droplet_spray", (0.5, 0.92), 920.0, meta))
    panels.append(_save_part(make_droplet_spray("bubble"), "bubble_droplet_spray", (0.5, 0.92), 920.0, meta))
    panels.extend(make_breach_claws(meta))
    panels.append(_save_part(make_impact_cutin(), "impact_cutin_slash", (0.5, 0.5), 1280.0, meta))
    panels.append(_save_part(make_shards_cluster(), "void_shards_cluster", (0.5, 0.5), 512.0, meta))
    bub_stream = make_bubble_stream()
    panels.append(_save_part(bub_stream, "rainbow_bubble_cluster", (0.5, 0.5), 380.0, meta))
    panels.append(_save_part(make_wand_spin_arc(), "wand_spin_arc", (0.5, 0.5), 440.0, meta))
    panels.append(_save_part(make_reflect_mask(), "mirror_reflect_mask", (0.5, 0.5), 1160.0, meta))

    (CACHE / "form_switch_vfx.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print(f"Generated {len(panels)} Form Switch VFX v2 textures -> {OUT_DIR}")

    cols = 4
    rows = (len(panels) + cols - 1) // cols
    cw, ch = 360, 280
    sheet = Image.new("RGBA", (cols * cw, rows * ch), (18, 22, 34, 255))
    dr = ImageDraw.Draw(sheet)
    for i, (pid, im) in enumerate(panels):
        x0, y0 = (i % cols) * cw, (i // cols) * ch
        sc = min((cw - 24) / im.width, (ch - 52) / im.height)
        rim = im.resize((max(1, int(im.width * sc)), max(1, int(im.height * sc))), Image.Resampling.LANCZOS)
        sheet.alpha_composite(rim, (x0 + (cw - rim.width) // 2, y0 + 38 + (ch - 44 - rim.height) // 2))
        dr.rectangle([x0, y0, x0 + cw - 1, y0 + ch - 1], outline=(55, 72, 105, 255), width=2)
        dr.text((x0 + 10, y0 + 8), f"{pid} ({im.width}x{im.height})", fill=(210, 240, 255, 255))
    sheet.save(PREV_DIR / "form_switch_vfx_sheet.png")
    print("Saved audit sheet ->", PREV_DIR / "form_switch_vfx_sheet.png")


if __name__ == "__main__":
    main()
