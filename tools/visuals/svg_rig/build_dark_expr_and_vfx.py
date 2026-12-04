"""Generate 2x expression overlays (`eyes_focus`, `eyes_low`, `eyes_hurt`)
and custom cosmic CombatVFX plates (`vfx_dark_slash`, `vfx_dark_cast_ring`) for
Dark Form Denia (`images/code_anim/denia_dark/`), subpixel-aligned onto
`head_main.png` (`bbox=[-112,-1119,237,254]`, Head bone `(0, -937)`).
"""

from pathlib import Path
import json
import math
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(r"e:\STS2_mod\myModresources\denia")
DARK_DIR = ROOT / "images" / "code_anim" / "denia_dark"
SPEC = json.load(open(ROOT / "tools/visuals/svg_rig/dark_rig_spec.json", encoding="utf-8"))
CACHE = Path(r"e:\STS2_mod\.cache")


def load_head() -> tuple[np.ndarray, float, float]:
    p = SPEC["parts"]["head_main"]
    bx, by, _, _ = p["bbox"]
    im = Image.open(DARK_DIR / "head_main.png").convert("RGBA")
    return np.array(im), float(bx), float(by)


def front_bangs_mask(head_rgba: np.ndarray, xx: np.ndarray, yy: np.ndarray) -> np.ndarray:
    """Detect lavender/violet/indigo front bangs overlapping brow & eye corners so
    all generated eyelids & furrowed brows stay cleanly tucked BEHIND front hair!
    """
    r = head_rgba[..., 0].astype(np.float32)
    g = head_rgba[..., 1].astype(np.float32)
    b = head_rgba[..., 2].astype(np.float32)
    a = head_rgba[..., 3].astype(np.float32)

    # Front violet bangs: distinct blue/violet bias (b > g + 14 and b > r * 0.88), distinct from warm skin blush
    raw = (a > 40) & (b > g + 14.0) & (b > r * 0.86) & (r > 55.0)
    # Exclude eye irises themselves (located inside tight clear zones around eye centers)
    in_far_clear = (np.hypot((xx + 7.5) / 14.0, (yy + 965.0) / 8.5) <= 1.0)
    in_near_clear = (np.hypot((xx - 51.0) / 11.5, (yy + 971.0) / 8.0) <= 1.0)
    # Exclude sclera/mouth/dark lash
    raw = raw & (~in_far_clear) & (~in_near_clear)
    # Keep components connected to upper brow/hair area (`yy < -978`)
    num, labels, stats, _ = cv2.connectedComponentsWithStats(raw.astype(np.uint8))
    out = np.zeros_like(raw, dtype=bool)
    seed_mask = yy < -976.0
    for idx in range(1, num):
        if stats[idx, cv2.CC_STAT_AREA] < 30:
            continue
        comp = (labels == idx)
        if np.any(comp & seed_mask):
            out |= comp
    return out


def save_overlay_rgba(name: str, rgba: np.ndarray, bx: float, by: float) -> dict:
    ys, xs = np.nonzero(rgba[..., 3] > 3)
    h, w, _ = rgba.shape
    pad = 12  # 2x pixels (6 rig px)
    x0 = max(0, ((int(xs.min()) - pad) // 2) * 2)
    y0 = max(0, ((int(ys.min()) - pad) // 2) * 2)
    x1 = min(w, ((int(xs.max()) + 1 + pad + 1) // 2) * 2)
    y1 = min(h, ((int(ys.max()) + 1 + pad + 1) // 2) * 2)
    crop = Image.fromarray(rgba[y0:y1, x0:x1], mode="RGBA")
    crop.save(DARK_DIR / f"{name}.png")
    bbox = [round(bx + x0 / 2.0, 2), round(by + y0 / 2.0, 2), round((x1 - x0) / 2.0, 2), round((y1 - y0) / 2.0, 2)]
    return {"id": name, "png": f"res://images/code_anim/denia_dark/{name}.png", "bbox": bbox, "size": list(crop.size)}


def make_eyes_focus(head: np.ndarray, xx: np.ndarray, yy: np.ndarray, bangs: np.ndarray) -> np.ndarray:
    """Imperious sharp narrowed combat glare (`attack` & `cast`): heavier dark-indigo
    upper lash press, subtle narrowed upper lid lowering ~18%, vivid cyan-magenta
    pupil sparkle highlight, tightened determined brow crease & composed mouth line.
    """
    h, w, _ = head.shape
    canvas = np.zeros((h, w, 4), dtype=np.float32)

    eyes = [
        {"cx": -7.5, "cy": -966.5, "rx": 24.5, "ry": 13.5, "tilt": -2.2, "drop": 0.42},
        {"cx": 51.0, "cy": -972.5, "rx": 17.0, "ry": 12.5, "tilt": -2.0, "drop": 0.42},
    ]
    for sp in eyes:
        cx, cy, rx, ry = sp["cx"], sp["cy"], sp["rx"], sp["ry"]
        ang = math.radians(sp["tilt"])
        dx, dy = xx - cx, yy - cy
        ux = dx * math.cos(ang) + dy * math.sin(ang)
        uy = -dx * math.sin(ang) + dy * math.cos(ang)

        inside = ((ux / rx) ** 2 + (uy / ry) ** 2) <= 1.0
        # Narrow top lid downward smoothly down to `uy <= -ry*0.08`
        lid_cut = -ry * 0.14 + 2.2 * (ux / rx) ** 2
        cover = inside & (uy <= lid_cut) & (uy >= -ry * 0.92) & (~bangs)

        # Pale warm skin upper lid tinted subtly with cool violet shadow near lash
        skin_top = np.array([248.0, 214.0, 206.0], dtype=np.float32)
        skin_shd = np.array([224.0, 178.0, 186.0], dtype=np.float32)
        t_v = np.clip((uy + ry * 0.85) / (ry * 0.80), 0.0, 1.0)
        lid_col = skin_top[None, None, :] * (1.0 - t_v[:, :, None]) + skin_shd[None, None, :] * t_v[:, :, None]

        # Sharp dark plum-indigo lash edge along `lid_cut`
        d_lash = np.abs(uy - lid_cut)
        lash_thick = 1.9 * np.clip(1.0 - 0.55 * (ux / rx) ** 2, 0.25, 1.0)
        lash_w = np.where(np.abs(ux) <= rx * 0.96, np.clip(1.0 - np.maximum(0.0, d_lash - lash_thick * 0.45) / 1.1, 0.0, 1.0), 0.0)
        # Wing accent outer corner
        if cx < 10:
            wing = np.exp(-(((ux + rx * 0.90) / 2.8) ** 2 + ((uy - lid_cut + 1.2) / 1.4) ** 2)) * 0.88
        else:
            wing = np.exp(-(((ux - rx * 0.88) / 2.2) ** 2 + ((uy - lid_cut + 1.1) / 1.4) ** 2)) * 0.80
        lash_w = np.clip(np.maximum(lash_w, wing), 0.0, 1.0)

        col = lid_col * (1.0 - lash_w[:, :, None]) + np.array([44.0, 22.0, 48.0], dtype=np.float32)[None, None, :] * lash_w[:, :, None]
        soft_a = np.where(inside & (~bangs), np.maximum(lash_w * 0.96, np.clip((lid_cut + 1.4 - uy) / 1.8, 0.0, 1.0) * np.clip((ry * 0.92 + uy) / 2.2, 0.0, 1.0)), 0.0)
        canvas[cover | (lash_w > 0.08)] = np.dstack([col, soft_a * 255.0])[cover | (lash_w > 0.08)]

        # Subtle bright cyan-white pupil catchlight glinting under the narrowed lid (`additive spark in iris center`)
        glint = np.exp(-(((ux - rx * 0.14) / 2.2) ** 2 + ((uy - 1.2) / 2.2) ** 2)) * (~bangs)
        m_g = glint > 0.15
        canvas[m_g, :3] = np.clip(canvas[m_g, :3] * (1.0 - glint[m_g, None]) + np.array([150.0, 240.0, 255.0])[None, :] * glint[m_g, None], 0, 255)
        canvas[m_g, 3] = np.maximum(canvas[m_g, 3], glint[m_g] * 210.0)

    # Determined slanted dark-purple brow accents peeking subtly at inner brows
    for (bx0, by0, bx1, by1) in [(-24.0, -982.0, 4.0, -977.5), (36.0, -979.0, 62.0, -984.5)]:
        t_proj = np.clip(((xx - bx0) * (bx1 - bx0) + (yy - by0) * (by1 - by0)) / max(1.0, (bx1 - bx0) ** 2 + (by1 - by0) ** 2), 0.0, 1.0)
        px = bx0 + t_proj * (bx1 - bx0)
        py = by0 + t_proj * (by1 - by0)
        d = np.hypot(xx - px, yy - py)
        bw = np.exp(-(d / 1.05) ** 2) * (1.0 - bangs.astype(np.float32))
        m_b = bw > 0.12
        canvas[m_b, :3] = np.array([62.0, 32.0, 74.0])
        canvas[m_b, 3] = np.maximum(canvas[m_b, 3], bw[m_b] * 225.0)

    return np.clip(canvas, 0, 255).astype(np.uint8)


def make_eyes_low(head: np.ndarray, xx: np.ndarray, yy: np.ndarray, bangs: np.ndarray) -> np.ndarray:
    """Heavy-lidded fatigued gaze (`low_health_loop`): smooth drooped upper eyelids
    with weary violet under-eye hollow & subdued, slightly parted quiet mouth.
    """
    h, w, _ = head.shape
    canvas = np.zeros((h, w, 4), dtype=np.float32)

    eyes = [
        {"cx": -7.5, "cy": -966.5, "rx": 25.0, "ry": 14.0, "tilt": 1.2},
        {"cx": 51.0, "cy": -972.5, "rx": 17.5, "ry": 13.0, "tilt": 0.8},
    ]
    for sp in eyes:
        cx, cy, rx, ry = sp["cx"], sp["cy"], sp["rx"], sp["ry"]
        ang = math.radians(sp["tilt"])
        dx, dy = xx - cx, yy - cy
        ux = dx * math.cos(ang) + dy * math.sin(ang)
        uy = -dx * math.sin(ang) + dy * math.cos(ang)

        inside = ((ux / rx) ** 2 + (uy / ry) ** 2) <= 1.0
        # Weary drooping upper lid (~38% down over iris, curving gently up at outer corner for languid exhaustion)
        lid_cut = ry * 0.02 + 2.4 * (ux / rx) ** 2
        cover = inside & (uy <= lid_cut) & (uy >= -ry * 0.94) & (~bangs)

        skin_top = np.array([247.0, 214.0, 206.0], dtype=np.float32)
        skin_muted = np.array([220.0, 186.0, 194.0], dtype=np.float32)
        t_v = np.clip((uy + ry * 0.9) / (ry * 0.95), 0.0, 1.0)
        lid_col = skin_top[None, None, :] * (1.0 - t_v[:, :, None]) + skin_muted[None, None, :] * t_v[:, :, None]

        d_lash = np.abs(uy - lid_cut)
        lash_w = np.where(np.abs(ux) <= rx * 0.92, np.clip(1.0 - np.maximum(0.0, d_lash - 0.85) / 1.1, 0.0, 1.0), 0.0)
        col = lid_col * (1.0 - lash_w[:, :, None]) + np.array([58.0, 34.0, 56.0], dtype=np.float32)[None, None, :] * lash_w[:, :, None]
        soft_a = np.where(inside & (~bangs), np.maximum(lash_w * 0.92, np.clip((lid_cut + 1.2 - uy) / 1.8, 0.0, 1.0) * np.clip((ry * 0.92 + uy) / 2.2, 0.0, 1.0)), 0.0)
        m = (soft_a > 0.04) & (cover | (lash_w > 0.08))
        canvas[m] = np.dstack([col, soft_a * 255.0])[m]

    # Soft weary raised inner-upward brow hint
    for (bx0, by0, bx1, by1) in [(-24.0, -979.0, 4.0, -983.5), (36.0, -984.5, 62.0, -981.0)]:
        t_proj = np.clip(((xx - bx0) * (bx1 - bx0) + (yy - by0) * (by1 - by0)) / max(1.0, (bx1 - bx0) ** 2 + (by1 - by0) ** 2), 0.0, 1.0)
        px, py = bx0 + t_proj * (bx1 - bx0), by0 + t_proj * (by1 - by0)
        bw = np.exp(-(np.hypot(xx - px, yy - py) / 0.95) ** 2) * (1.0 - bangs.astype(np.float32)) * 0.85
        m_b = bw > 0.12
        canvas[m_b, :3] = np.array([76.0, 44.0, 82.0])
        canvas[m_b, 3] = np.maximum(canvas[m_b, 3], bw[m_b] * 210.0)

    # Gentle parted tired mouth (`(32, -935.5)`)
    md = np.hypot((xx - 32.0) / 5.2, (yy + 935.5) / 1.8)
    ma = np.clip(1.0 - md, 0.0, 1.0) * 0.78
    mm = ma > 0.06
    canvas[mm, :3] = np.array([156.0, 86.0, 102.0])
    canvas[mm, 3] = np.maximum(canvas[mm, 3], ma[mm] * 240.0)

    return np.clip(canvas, 0, 255).astype(np.uint8)


def make_eyes_hurt(head: np.ndarray, xx: np.ndarray, yy: np.ndarray, bangs: np.ndarray) -> np.ndarray:
    """Stoic cold glared hurt expression for Dark Denia (`hurt` ONLY — NEVER cartoon `> <`!).
    Keeps her proud icy eyes OPEN with tense furrowed brows, narrowed vigilant lids
    squeezing the iris sharply, contracted bright violet-cyan glare pupils, and a flat
    clenched composed mouth line fitting Dark Form's cold temperament.
    """
    h, w, _ = head.shape
    canvas = np.zeros((h, w, 4), dtype=np.float32)

    eyes = [
        {"cx": -7.5, "cy": -966.5, "rx": 24.5, "ry": 13.5, "tilt": -3.2},
        {"cx": 51.0, "cy": -972.5, "rx": 17.0, "ry": 12.5, "tilt": -3.0},
    ]
    for sp in eyes:
        cx, cy, rx, ry = sp["cx"], sp["cy"], sp["rx"], sp["ry"]
        ang = math.radians(sp["tilt"])
        dx, dy = xx - cx, yy - cy
        ux = dx * math.cos(ang) + dy * math.sin(ang)
        uy = -dx * math.sin(ang) + dy * math.cos(ang)
        inside = ((ux / rx) ** 2 + (uy / ry) ** 2) <= 1.0

        # Upper lid drops sharply (`cold glare`), AND lower lid tenses up slightly (`uy >= +0.52*ry`)
        lid_top = -ry * 0.20 + 2.0 * (ux / rx) ** 2
        lid_bot = ry * 0.56 - 1.2 * (ux / rx) ** 2
        cover_top = inside & (uy <= lid_top) & (uy >= -ry * 0.92) & (~bangs)
        cover_bot = inside & (uy >= lid_bot) & (uy <= ry * 0.96) & (~bangs)

        skin_top = np.array([248.0, 214.0, 206.0], dtype=np.float32)
        skin_shd = np.array([220.0, 174.0, 184.0], dtype=np.float32)
        t_v = np.clip((uy + ry * 0.85) / (ry * 0.72), 0.0, 1.0)
        lid_col = skin_top[None, None, :] * (1.0 - t_v[:, :, None]) + skin_shd[None, None, :] * t_v[:, :, None]

        # Crisp dark plum-indigo lash on upper lid & fine tense under-rim
        lash_w = np.where(np.abs(ux) <= rx * 0.96, np.clip(1.0 - np.maximum(0.0, np.abs(uy - lid_top) - 0.85) / 1.05, 0.0, 1.0), 0.0)
        under_w = np.where(np.abs(ux) <= rx * 0.88, np.clip(1.0 - np.maximum(0.0, np.abs(uy - lid_bot) - 0.35) / 0.85, 0.0, 1.0), 0.0) * 0.72

        m_lid = (cover_top | (lash_w > 0.08)) & (~bangs)
        col_top = lid_col * (1.0 - lash_w[:, :, None]) + np.array([42.0, 18.0, 46.0])[None, None, :] * lash_w[:, :, None]
        a_top = np.where(inside & (~bangs), np.maximum(lash_w * 0.96, np.clip((lid_top + 1.2 - uy) / 1.8, 0.0, 1.0) * np.clip((ry * 0.92 + uy) / 2.2, 0.0, 1.0)), 0.0)
        canvas[m_lid] = np.dstack([col_top, a_top * 255.0])[m_lid]

        m_bot = (cover_bot | (under_w > 0.08)) & (~bangs)
        col_bot = np.array([244.0, 202.0, 198.0])[None, None, :] * (1.0 - under_w[:, :, None]) + np.array([86.0, 52.0, 74.0])[None, None, :] * under_w[:, :, None]
        a_bot = np.where(inside & (~bangs), np.maximum(under_w * 0.86, np.clip((uy - (lid_bot - 1.0)) / 1.8, 0.0, 1.0) * np.clip((ry * 0.96 - uy) / 2.0, 0.0, 1.0)), 0.0)
        canvas[m_bot] = np.dstack([col_bot, a_bot * 255.0])[m_bot]

        # Sharp contracted piercing pupil highlight (tense alert iris shift looking directly forward)
        p_x = ux - (1.8 if cx < 10 else 0.8)
        p_y = uy - 1.0
        pupil_core = np.exp(-((p_x / 3.2) ** 2 + (p_y / 3.2) ** 2)) * (~bangs)
        pupil_ring = np.exp(-((np.hypot(p_x, p_y) - 4.6) / 1.4) ** 2) * (~bangs) * 0.72
        m_p = (pupil_core > 0.14) & (uy > lid_top + 0.5) & (uy < lid_bot - 0.5)
        canvas[m_p, :3] = np.clip(np.array([20.0, 10.0, 38.0]) * (1.0 - pupil_ring[m_p, None]) + np.array([150.0, 225.0, 255.0]) * pupil_core[m_p, None], 0, 255)
        canvas[m_p, 3] = np.maximum(canvas[m_p, 3], np.maximum(pupil_core, pupil_ring)[m_p] * 215.0)
        # Ice-white sharp glint dot on upper-right iris rim
        glint = np.exp(-(((ux - rx * 0.22) / 1.7) ** 2 + ((uy - 0.6) / 1.7) ** 2)) * (~bangs)
        mg = (glint > 0.16) & (uy > lid_top + 0.4) & (uy < lid_bot - 0.4)
        canvas[mg, :3] = np.array([232.0, 248.0, 255.0])
        canvas[mg, 3] = np.maximum(canvas[mg, 3], glint[mg] * 240.0)

    # Sharp knitted inner-slanted brows (cool annoyed dignity)
    for (bx0, by0, bx1, by1) in [(-24.0, -983.5, 4.0, -975.0), (35.5, -976.5, 61.5, -985.5)]:
        t_proj = np.clip(((xx - bx0) * (bx1 - bx0) + (yy - by0) * (by1 - by0)) / max(1.0, (bx1 - bx0) ** 2 + (by1 - by0) ** 2), 0.0, 1.0)
        d = np.hypot(xx - (bx0 + t_proj * (bx1 - bx0)), yy - (by0 + t_proj * (by1 - by0)))
        bw = np.exp(-(d / 1.15) ** 2) * (1.0 - bangs.astype(np.float32))
        mb = bw > 0.12
        canvas[mb, :3] = np.array([48.0, 22.0, 56.0])
        canvas[mb, 3] = np.maximum(canvas[mb, 3], bw[mb] * 240.0)

    # Tight restrained composed line mouth at (32, -935.5) — zero comical bend
    cover_m = np.exp(-(((xx - 32.0) / 11.0) ** 2 + ((yy + 935.8) / 4.2) ** 2))
    mc = cover_m > 0.35
    canvas[mc, :3] = np.array([249.0, 212.0, 204.0])
    canvas[mc, 3] = np.maximum(canvas[mc, 3], np.clip(cover_m[mc] * 1.4, 0, 1) * 255.0)
    vx, vy = 15.0, -1.6
    tp = np.clip(((xx - 24.5) * vx + (yy + 934.8) * vy) / (vx * vx + vy * vy), 0.0, 1.0)
    dm = np.hypot(xx - (24.5 + tp * vx), yy - (-934.8 + tp * vy))
    mw = np.clip((1.10 - dm) / 0.65, 0.0, 1.0)
    mm = mw > 0.10
    canvas[mm, :3] = np.array([78.0, 36.0, 54.0])
    canvas[mm, 3] = np.maximum(canvas[mm, 3], mw[mm] * 235.0)

    return np.clip(canvas, 0, 255).astype(np.uint8)


def make_dark_slash_vfx() -> dict:
    """2x 680x340 ferocious twin-claw cosmic rift arc (electric cyan #3BE6FF + neon violet
    #E058FF + pitch-black void streak + 4-point star shards) for `attack` impact!
    """
    w, h = 680, 340
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    cx, cy = 220.0, 175.0
    # Sweeping perspective oval claw-tear arc opening right (+X)
    ux = (xx - cx) / 290.0
    uy = (yy - cy) / 96.0
    ang = np.arctan2(uy, ux)
    r = np.hypot(ux, uy)

    # Primary outer claw arc & trailing secondary claw arc (`r ~ 1.0` and `r ~ 0.80`)
    taper = np.clip(1.0 - np.abs(ang + 0.10) / 1.35, 0.0, 1.0) ** 0.75 * np.where(ux > -0.18, 1.0, 0.0)
    arc1 = np.exp(-((r - 0.96) / 0.085) ** 2) * taper
    arc2 = np.exp(-((r - 0.78) / 0.055) ** 2) * taper * 0.82
    arc3 = np.exp(-((r - 1.12) / 0.040) ** 2) * taper * 0.55

    # Diagonal comic slash speed streaks & void crack core
    core = np.clip(arc1 * 1.15 + arc2 * 0.75, 0.0, 1.0)
    magenta_rim = np.clip(arc1 * 0.9 + arc3 * 1.1, 0.0, 1.0)
    cyan_hot = np.clip(arc1 ** 1.8 * 1.3 + arc2 ** 1.5, 0.0, 1.0)

    rgb = np.zeros((h, w, 3), dtype=np.float32)
    rgb += magenta_rim[:, :, None] * np.array([218.0, 68.0, 255.0])
    rgb += core[:, :, None] * np.array([58.0, 224.0, 255.0])
    rgb += cyan_hot[:, :, None] * np.array([235.0, 250.0, 255.0])

    # Crisp 4-point star bursts along claw sweep tip
    stars = [(472.0, 142.0, 26.0), (496.0, 196.0, 22.0), (392.0, 102.0, 18.0), (410.0, 242.0, 16.0)]
    star_a = np.zeros((h, w), dtype=np.float32)
    for sx, sy, sr in stars:
        st = np.clip(1.0 - ((np.abs(xx - sx) / sr) ** 0.45 + (np.abs(yy - sy) / sr) ** 0.45), 0.0, 1.0) ** 1.1
        star_a = np.maximum(star_a, st)
        rgb += st[:, :, None] * np.array([210.0, 248.0, 255.0])

    alpha = np.clip(np.maximum(np.maximum(core, magenta_rim * 0.85), star_a), 0.0, 1.0) * np.clip((w - xx) / 30.0, 0, 1) * np.clip(xx / 30.0, 0, 1)
    rgba = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), np.clip(alpha * 255.0, 0, 255).astype(np.uint8)])
    Image.fromarray(rgba, "RGBA").save(DARK_DIR / "vfx_dark_slash.png")
    bw, bh = w / 2.0, h / 2.0
    return {"id": "vfx_dark_slash", "png": "res://images/code_anim/denia_dark/vfx_dark_slash.png", "bbox": [-bw * 0.5, -bh * 0.5, bw, bh], "size": [w, h]}


def make_dark_cast_ring_vfx() -> dict:
    """2x 480x480 Abyssal Black-Hole & Cosmic Sigil Halo Ring for `cast` (`CastRing`)."""
    size = 480
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cx = cy = (size - 1) * 0.5
    dx, dy = xx - cx, yy - cy
    r = np.hypot(dx, dy)
    ang = np.arctan2(dy, dx)

    ring_outer = np.exp(-((r - 196.0) / 5.5) ** 2)
    ring_mid = np.exp(-((r - 156.0) / 3.5) ** 2) * (0.68 + 0.32 * np.cos(8.0 * ang))
    ring_inner = np.exp(-((r - 102.0) / 3.2) ** 2)
    spoke_a = np.exp(-((np.abs(np.sin(2.0 * ang)) * r) / 4.2) ** 2) * np.clip(1.0 - r / 206.0, 0, 1) * np.clip((r - 42.0) / 28.0, 0, 1) * 0.72

    # 8 small orbiting diamond sigil motes on ring_outer
    motes = np.zeros_like(r)
    for i in range(8):
        a0 = i * (math.pi / 4.0)
        mx, my = cx + 196.0 * math.cos(a0), cy + 196.0 * math.sin(a0)
        d_m = np.hypot(xx - mx, yy - my) / 14.0
        motes = np.maximum(motes, np.clip(1.0 - d_m, 0, 1) ** 1.4)

    cyan_w = np.clip(ring_outer + ring_inner * 0.8 + motes, 0.0, 1.0)
    vio_w = np.clip(ring_mid + spoke_a, 0.0, 1.0)
    rgb = cyan_w[:, :, None] * np.array([78.0, 232.0, 255.0]) + vio_w[:, :, None] * np.array([194.0, 96.0, 255.0])
    rgb += (motes * 0.7 + ring_outer * 0.35)[:, :, None] * np.array([240.0, 252.0, 255.0])
    alpha = np.clip(np.maximum(cyan_w, vio_w) * np.clip((232.0 - r) / 18.0, 0, 1), 0.0, 1.0)

    rgba = np.dstack([np.clip(rgb, 0, 255).astype(np.uint8), np.clip(alpha * 255.0, 0, 255).astype(np.uint8)])
    Image.fromarray(rgba, "RGBA").save(DARK_DIR / "vfx_dark_cast_ring.png")
    bw = size / 2.0
    return {"id": "vfx_dark_cast_ring", "png": "res://images/code_anim/denia_dark/vfx_dark_cast_ring.png", "bbox": [-bw * 0.5, -bw * 0.5, bw, bw], "size": [size, size]}


def main() -> None:
    head, bx, by = load_head()
    h, w, _ = head.shape
    ys, xs = np.mgrid[0:h, 0:w]
    xx = bx + xs / 2.0
    yy = by + ys / 2.0
    bangs = front_bangs_mask(head, xx, yy)

    meta = {}
    meta["eyes_focus"] = save_overlay_rgba("eyes_focus", make_eyes_focus(head, xx, yy, bangs), bx, by)
    meta["eyes_low"] = save_overlay_rgba("eyes_low", make_eyes_low(head, xx, yy, bangs), bx, by)
    meta["eyes_hurt"] = save_overlay_rgba("eyes_hurt", make_eyes_hurt(head, xx, yy, bangs), bx, by)
    meta["vfx_dark_slash"] = make_dark_slash_vfx()
    meta["vfx_dark_cast_ring"] = make_dark_cast_ring_vfx()

    (CACHE / "dark_expr_and_vfx.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print("Generated Dark expressions + CombatVFX ->", CACHE / "dark_expr_and_vfx.json")

    # Visual verification sheet: compose expressions right onto head_main + show VFX!
    head_im = Image.fromarray(head, "RGBA")
    sheet = Image.new("RGBA", (520 * 5, 520), (18, 22, 34, 255))
    for i, eid in enumerate(["eyes_focus", "eyes_low", "eyes_hurt"]):
        tile = Image.new("RGBA", (520, 520), (18, 22, 34, 255))
        comp = head_im.copy()
        ov = Image.open(DARK_DIR / f"{eid}.png").convert("RGBA")
        ox = int(round((meta[eid]["bbox"][0] - bx) * 2.0))
        oy = int(round((meta[eid]["bbox"][1] - by) * 2.0))
        comp.alpha_composite(ov, (ox, oy))
        tile.alpha_composite(comp, (22, 6))
        ImageDraw.Draw(tile).text((12, 10), eid, fill=(180, 240, 255, 255))
        sheet.alpha_composite(tile, (i * 520, 0))

    for j, vid in enumerate(["vfx_dark_slash", "vfx_dark_cast_ring"]):
        tile = Image.new("RGBA", (520, 520), (12, 14, 24, 255))
        vim = Image.open(DARK_DIR / f"{vid}.png").convert("RGBA")
        sc = min(480 / vim.width, 460 / vim.height)
        r_vim = vim.resize((int(vim.width * sc), int(vim.height * sc)), Image.Resampling.LANCZOS)
        tile.alpha_composite(r_vim, ((520 - r_vim.width) // 2, (520 - r_vim.height) // 2 + 12))
        ImageDraw.Draw(tile).text((12, 10), vid, fill=(210, 180, 255, 255))
        sheet.alpha_composite(tile, ((3 + j) * 520, 0))

    sheet.save(CACHE / "rig_preview" / "dark_expr_vfx_sheet.png")
    print("Saved sheet ->", CACHE / "rig_preview" / "dark_expr_vfx_sheet.png")


if __name__ == "__main__":
    main()
