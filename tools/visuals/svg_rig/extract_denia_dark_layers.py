"""Extract 2x HD clean RGBA body/hair/outfit/halo/handprint-limb/blink layers from `master_dark_hd2x.png` (3/4 Right-Facing New-Pose Dark Idle).

Produces:
- 14 layered character/costume/halo/hand/shadow PNGs + 4 ambient VFX PNGs in `images/code_anim/denia_dark/` at 2x resolution (`oversample = 2.0`, 1792x2496 master plate)
- Ornate 2x jewelry-refined cosmic Black-Hole Singularity `halo` layer (`HaloFloat` bone) cleanly floating above ahoge & hair ribbon
- Seamless ball-joint overlap on BOTH `ArmR` (hanging closer arm) and `ArmL -> HandL` (raised chin/collar-side arm articulated cleanly UNDER the unbroken silver bracelet) with zero seam breaks
- Programmatic subpixel-matched `eyes_closed` layer behind front cherry-pink bangs
- Seamless Voronoi hair tuck behind `arm_r`, `arm_l` & `torso` (`near_hb`) and inpainted `torso` shoulder cap & curls
- `dark_rig_spec.json` (`DESIGN_HEIGHT = 1080.0`, `oversample = 2.0`, 32-bone hierarchy)
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ART_GEN_DIR = Path(r"E:\STS2_mod\.cache\dark_art_gen")
RIG_TOOLS_DIR = Path(__file__).resolve().parent
OUT_TEX_DIR = RIG_TOOLS_DIR.parents[2] / "images" / "code_anim" / "denia_dark"
MANIFEST_PATH = RIG_TOOLS_DIR / "dark_rig_spec.json"
CONTACT_SHEET_PATH = Path(r"E:\STS2_mod\.cache\rig_preview\extracted_dark_parts_sheet.png")

ORIGIN_X = 468.0
ORIGIN_Y = 1223.0  # 1175.0 + 48.0 top padding -> matches Pink floor baseline & head height pixel-for-pixel!
DESIGN_HEIGHT = 1080.0
OVERSAMPLE = 2


def load_rgb(name: str) -> np.ndarray:
    return np.array(Image.open(ART_GEN_DIR / f"{name}.png").convert("RGB"))


def poly_mask(shape: tuple[int, int], pts: list[tuple[float, float]], scale: int = OVERSAMPLE) -> np.ndarray:
    m = np.zeros(shape, dtype=np.uint8)
    spts = [(int(round(x * scale)), int(round(y * scale))) for x, y in pts]
    cv2.fillPoly(m, [np.array(spts, dtype=np.int32)], 1)
    return m.astype(bool)


def compute_plate_rgba(
    rgb: np.ndarray,
    hole_seeds: list[tuple[int, int]],
    thresh: float = 21.0,
    scale: int = OVERSAMPLE,
) -> np.ndarray:
    h, w = rgb.shape[:2]
    cs = 24 * scale
    corners = np.vstack([
        rgb[:cs, :cs].reshape(-1, 3),
        rgb[:cs, -cs:].reshape(-1, 3),
        rgb[-cs:, :cs].reshape(-1, 3),
        rgb[-cs:, -cs:].reshape(-1, 3),
    ])
    bg = np.median(corners, axis=0)
    dist = np.linalg.norm(rgb.astype(np.float32) - bg.astype(np.float32), axis=2)

    is_slate = (dist < thresh).astype(np.uint8)
    visited = np.zeros((h + 2, w + 2), dtype=np.uint8)
    flood = is_slate.copy()

    win = 10 * scale
    seeds: list[tuple[int, int]] = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
    for sx_1x, sy_1x in hole_seeds:
        sx, sy = int(round(sx_1x * scale)), int(round(sy_1x * scale))
        if 0 <= sx < w and 0 <= sy < h:
            sub = dist[max(0, sy - win):min(h, sy + win + 1), max(0, sx - win):min(w, sx + win + 1)]
            by, bx = np.unravel_index(np.argmin(sub), sub.shape)
            nsx, nsy = max(0, sx - win) + int(bx), max(0, sy - win) + int(by)
            if flood[nsy, nsx] == 1:
                seeds.append((nsx, nsy))

    for sx, sy in seeds:
        if flood[sy, sx] == 1:
            cv2.floodFill(flood, visited, (sx, sy), 2)

    num, labels, stats, _ = cv2.connectedComponentsWithStats((flood == 1).astype(np.uint8))
    for idx in range(1, num):
        area = stats[idx, cv2.CC_STAT_AREA]
        bw = stats[idx, cv2.CC_STAT_WIDTH]
        bh = stats[idx, cv2.CC_STAT_HEIGHT]
        if area < 45 * (scale * scale) or min(bw, bh) < 4 * scale:
            continue
        comp_mask = (labels == idx)
        if float(np.median(dist[comp_mask])) < 14.5 and float(np.std(dist[comp_mask])) < 5.0:
            flood[comp_mask] = 2

    bg_mask = (flood == 2)
    fg_hard = ~bg_mask

    dist_to_bg = cv2.distanceTransform(fg_hard.astype(np.uint8), cv2.DIST_L2, 5)
    alpha = np.where(fg_hard, 1.0, 0.0).astype(np.float32)
    edge_band = fg_hard & (dist_to_bg <= 1.8 * scale)
    ramp = np.clip((dist - 10.0) / 18.0, 0.0, 1.0)
    alpha = np.where(
        edge_band,
        np.minimum(alpha, np.maximum(ramp, np.clip((dist_to_bg - 0.4 * scale) / (1.5 * scale), 0.0, 1.0))),
        alpha,
    )
    alpha = cv2.GaussianBlur(alpha, (0, 0), 0.45 * scale)
    alpha[bg_mask] = 0.0

    defringe = rgb.astype(np.float32).copy()
    mix_band = (alpha > 0.03) & (alpha < 0.97)
    a3 = np.maximum(alpha[mix_band, None], 0.14)
    defringe[mix_band] = np.clip((defringe[mix_band] - (1.0 - alpha[mix_band, None]) * bg[None, :]) / a3, 0, 255)
    alpha[alpha < 0.04] = 0.0

    return np.dstack([np.clip(defringe, 0, 255).astype(np.uint8), (np.clip(alpha, 0, 1) * 255).astype(np.uint8)])


def keep_largest(mask: np.ndarray, min_area: int = 80) -> np.ndarray:
    min_a = min_area * (OVERSAMPLE * OVERSAMPLE)
    num, labels, stats, _ = cv2.connectedComponentsWithStats(mask.astype(np.uint8))
    if num <= 1:
        return np.zeros_like(mask, dtype=bool)
    areas = stats[1:, cv2.CC_STAT_AREA]
    best = 1 + int(np.argmax(areas))
    if stats[best, cv2.CC_STAT_AREA] < min_a:
        return np.zeros_like(mask, dtype=bool)
    return labels == best


def keep_components(mask: np.ndarray, min_area: int = 80) -> np.ndarray:
    min_a = min_area * (OVERSAMPLE * OVERSAMPLE)
    num, labels, stats, _ = cv2.connectedComponentsWithStats(mask.astype(np.uint8))
    out = np.zeros_like(mask, dtype=bool)
    for idx in range(1, num):
        if stats[idx, cv2.CC_STAT_AREA] >= min_a:
            out[labels == idx] = True
    return out


def smooth_mask(mask: np.ndarray, dilate_px: int = 1, blur_sigma: float = 0.8) -> np.ndarray:
    m = mask.astype(np.float32)
    d = dilate_px * OVERSAMPLE
    if d > 0:
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (d * 2 + 1, d * 2 + 1))
        m = cv2.dilate(m, k)
    elif d < 0:
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, ((-d) * 2 + 1, (-d) * 2 + 1))
        m = cv2.erode(m, k)
    sigma = blur_sigma * (1.5 if OVERSAMPLE == 2 else 1.0)
    if sigma > 0:
        m = cv2.GaussianBlur(m, (0, 0), sigma)
    return np.clip(m, 0.0, 1.0)


def inpaint_rgb_mask(rgb: np.ndarray, hole_mask: np.ndarray, radius: int = 5) -> np.ndarray:
    mask_u8 = (hole_mask.astype(np.uint8)) * 255
    bgr = cv2.cvtColor(rgb, cv2.COLOR_RGB2BGR)
    out_bgr = cv2.inpaint(bgr, mask_u8, radius * OVERSAMPLE, cv2.INPAINT_TELEA)
    return cv2.cvtColor(out_bgr, cv2.COLOR_BGR2RGB)


def dilate_mask(mask: np.ndarray, rad_1x: int) -> np.ndarray:
    k = rad_1x * 2 * OVERSAMPLE + 1
    return cv2.dilate(mask.astype(np.uint8), np.ones((k, k), np.uint8)) > 0


def voronoi_fill(canvas_rgba: np.ndarray, pure_mask: np.ndarray, fill_mask: np.ndarray, erode_px: int = 0) -> None:
    if not np.any(pure_mask) or not np.any(fill_mask):
        return
    src = pure_mask
    ep = erode_px * OVERSAMPLE
    if ep > 0:
        k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (ep * 2 + 1, ep * 2 + 1))
        eroded = cv2.erode(src.astype(np.uint8), k) > 0
        if np.any(eroded):
            src = eroded
    _, voronoi_idx = cv2.distanceTransformWithLabels((~src).astype(np.uint8), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
    pure_ys, pure_xs = np.where(src)
    lbl_to_pos = np.column_stack([pure_ys, pure_xs])
    mask_ys, mask_xs = np.where(fill_mask)
    lbls = voronoi_idx[mask_ys, mask_xs] - 1
    valid = (lbls >= 0) & (lbls < len(lbl_to_pos))
    sy = lbl_to_pos[lbls[valid], 0]
    sx = lbl_to_pos[lbls[valid], 1]
    canvas_rgba[mask_ys[valid], mask_xs[valid], :3] = canvas_rgba[sy, sx, :3]
    canvas_rgba[mask_ys[valid], mask_xs[valid], 3] = 255


def enhance_black_hole_halo_2x(halo_rgba: np.ndarray, yy: np.ndarray, xx: np.ndarray) -> np.ndarray:
    """High-contrast, razor-sharp Cosmic Black-Hole Singularity Halo inspired by 黑色形象-旧1/旧2:
    pitch-black abyssal event horizon, electric cobalt-cyan-violet accretion blades, and crisp needle star.
    """
    out = halo_rgba.copy()
    rgb = out[:, :, :3].astype(np.float32)
    alpha = out[:, :, 3].astype(np.float32) / 255.0

    # Black-hole center on padded plate (cx=452, cy=62 in 1x coords)
    cx, cy = 452.0, 62.0
    dx, dy = xx - cx, yy - cy
    dist = np.hypot(dx, dy)

    # 1. Neutralize any residual warm/pink pixel at the extreme lower rim
    rim_warm = (xx >= 428) & (xx <= 448) & (yy >= 84) & (yy <= 112) & (rgb[:, :, 0] > rgb[:, :, 2] - 4.0) & (~((rgb[:, :, 1] > 180) & (rgb[:, :, 2] > 180))) & (alpha > 0.05)
    if np.any(rim_warm):
        rgb[rim_warm] = np.array([28.0, 118.0, 232.0], dtype=np.float32)

    # 2. High-contrast sharpening & cosmic cobalt/cyan/violet palette boost on accretion disk
    theta = np.deg2rad(-18.3)
    ux = dx * np.cos(theta) + dy * np.sin(theta)
    uy = -dx * np.sin(theta) + dy * np.cos(theta)
    in_front_belt = (np.abs(uy - 12.5 * np.cos(np.clip(ux / 44.0, -1.5, 1.5))) < 5.5) & (dist < 46.0)

    # Boost contrast across the outer accretion structure (deep dark shadows + vivid electric cyan/cobalt)
    lum = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    rgb = np.clip((rgb - 108.0) * 1.42 + 102.0, 0.0, 255.0)
    # Push cool blue/cyan saturation on bright ridges & add crisp violet cosmic accents on outer lensing arcs
    hi_w = np.clip((lum - 130.0) / 110.0, 0.0, 1.0)[:, :, None]
    quad_t = (0.5 + 0.5 * np.sin(2.0 * (np.arctan2(dy, dx) - theta)))[:, :, None]
    ridge_col = np.array([65.0, 228.0, 255.0], dtype=np.float32) * quad_t + np.array([156.0, 88.0, 255.0], dtype=np.float32) * (1.0 - quad_t)
    rgb = rgb * (1.0 - 0.34 * hi_w) + ridge_col * (0.34 * hi_w)

    # 3. Pitch-black abyssal event horizon sphere behind the front belt (r <= 27.5px at 1x)
    in_void = np.clip((28.0 - dist) / 2.0, 0.0, 1.0) * (~in_front_belt).astype(np.float32)
    void_col = np.array([3.0, 5.0, 14.0], dtype=np.float32)[None, None, :]
    rgb = rgb * (1.0 - in_void[:, :, None] * 0.96) + void_col * (in_void[:, :, None] * 0.96)

    # 4. Razor-sharp electric cyan-cobalt photon ring at event horizon edge (r ~ 28..31.5)
    photon_w = np.exp(-((dist - 29.8) / 1.35) ** 2) * (~in_front_belt).astype(np.float32) * np.clip(alpha * 2.0, 0.0, 1.0)
    photon_col = np.array([40.0, 224.0, 255.0], dtype=np.float32) * quad_t + np.array([168.0, 96.0, 255.0], dtype=np.float32) * (1.0 - quad_t)
    rgb = rgb * (1.0 - photon_w[:, :, None] * 0.72) + photon_col * (photon_w[:, :, None] * 0.72)

    # Crisp inner elliptical accretion blade highlight
    r_ell = np.hypot(ux / 82.0, uy / 21.0)
    ell_line = np.exp(-((r_ell - 1.0) / 0.024) ** 2) * np.clip((dist - 24.0) / 8.0, 0.0, 1.0) * np.clip(alpha * 1.9, 0.0, 1.0)
    rgb = rgb * (1.0 - ell_line[:, :, None] * 0.62) + np.array([210.0, 252.0, 255.0], dtype=np.float32)[None, None, :] * (ell_line[:, :, None] * 0.62)

    # 5. Needle-sharp 4-point singularity star inside the pitch-black void (zero blurry white haze!)
    sx, sy = dx, dy + 1.2
    s_ang = np.deg2rad(-9.0)
    rx1 = np.abs(sx * np.cos(s_ang) + sy * np.sin(s_ang))
    ry1 = np.abs(-sx * np.sin(s_ang) + sy * np.cos(s_ang))
    star_core = np.clip(1.0 - ((rx1 / 17.5) ** 0.40 + (ry1 / 17.5) ** 0.40), 0.0, 1.0) ** 0.85
    star_halo = np.clip(1.0 - ((rx1 / 22.0) ** 0.44 + (ry1 / 22.0) ** 0.44), 0.0, 1.0) ** 1.3 * 0.65
    cyan_rim = np.array([32.0, 212.0, 255.0], dtype=np.float32)[None, None, :]
    pure_white = np.array([246.0, 253.0, 255.0], dtype=np.float32)[None, None, :]
    rgb = rgb * (1.0 - star_halo[:, :, None]) + cyan_rim * star_halo[:, :, None]
    rgb = rgb * (1.0 - star_core[:, :, None]) + pure_white * star_core[:, :, None]

    # 6. Crisp small diamond motes orbiting perimeter (restrained, sharp, zero blurry blobs)
    motes = [
        (325.0, 100.0, 2.6, (180, 248, 255)),
        (366.0, 72.0, 3.0, (125, 232, 255)),
        (398.0, 38.0, 3.4, (215, 248, 255)),
        (422.0, 16.0, 2.8, (186, 130, 255)),
        (482.0, 18.0, 3.4, (140, 240, 255)),
        (510.0, 26.0, 2.8, (200, 148, 255)),
        (542.0, 34.0, 3.0, (135, 238, 255)),
        (572.0, 18.0, 2.8, (210, 250, 255)),
    ]
    for mx, my, mr, mcol in motes:
        mdx = np.abs(xx - mx) / (mr * 1.35)
        mdy = np.abs(yy - my) / (mr * 1.35)
        m_star = np.clip(1.0 - (mdx ** 0.48 + mdy ** 0.48), 0.0, 1.0) ** 0.80
        mw = np.clip(m_star, 0.0, 1.0)
        mc = np.array(mcol, dtype=np.float32)
        rgb = np.where(alpha[:, :, None] > 0.02, rgb * (1.0 - mw[:, :, None] * 0.85) + mc[None, None, :] * (mw[:, :, None] * 0.85), mc[None, None, :])
        alpha = np.maximum(alpha, mw * 0.90)

    out[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    out[:, :, 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return out


def keep_bang_components(bang_raw: np.ndarray, top_seed: np.ndarray, min_area: int = 16) -> np.ndarray:
    min_a = min_area * (OVERSAMPLE * OVERSAMPLE)
    num, labels, stats, _ = cv2.connectedComponentsWithStats(bang_raw.astype(np.uint8))
    out = np.zeros_like(bang_raw, dtype=bool)
    for idx in range(1, num):
        if stats[idx, cv2.CC_STAT_AREA] < min_a:
            continue
        comp = (labels == idx)
        if np.any(comp & top_seed):
            out |= comp
    return out


def synthesize_blink_rgba(m_rgba: np.ndarray, yy: np.ndarray, xx: np.ndarray) -> np.ndarray:
    """Create subpixel-matched closed eyelids over L/R right-gazing 3/4 Dark Form eyes behind front bangs."""
    rgb = m_rgba[:, :, :3].astype(np.float32).copy()
    h, w = rgb.shape[:2]

    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    is_pink_bang_col = (b > g + 16.0) & (r > 95.0) & (b > r * 0.90)

    # Measured off master_dark_v2_hd2x (imperious half-lidded eyes, L=(461.0, 256.5), R=(519.0, 250.5))
    eye_specs = [
        {"cx": 461.0, "cy": 256.5, "rx": 26.5, "ry": 14.5, "tilt": -2.2, "lash_y": 3.8, "wing_left": True, "clear_x": (434.0, 480.0)},
        {"cx": 519.0, "cy": 250.5, "rx": 18.5, "ry": 13.5, "tilt": -2.0, "lash_y": 3.5, "wing_left": False, "clear_x": (504.0, 533.0)},
    ]

    full_eye_mask = np.zeros((h, w), dtype=bool)
    canvas = rgb.copy()

    for sp in eye_specs:
        cx, cy, rx, ry = sp["cx"], sp["cy"], sp["rx"], sp["ry"]
        ang = np.deg2rad(sp["tilt"])
        dx = xx - cx
        dy = yy - cy
        ux = dx * np.cos(ang) + dy * np.sin(ang)
        uy = -dx * np.sin(ang) + dy * np.cos(ang)

        inside = ((ux / rx) ** 2 + (uy / ry) ** 2) <= 1.0
        cx_min, cx_max = sp["clear_x"]
        in_clear_center = (xx >= cx_min) & (xx <= cx_max) & (uy > -0.62 * ry)
        bang_raw = is_pink_bang_col & inside & (uy < 0.8) & (~in_clear_center)
        top_seed = inside & (uy < -0.50 * ry)
        bang_clean = keep_bang_components(bang_raw, top_seed, min_area=14)
        bang_soft = smooth_mask(bang_clean, dilate_px=0, blur_sigma=0.35)
        paint_area = inside & (~bang_clean)
        full_eye_mask |= paint_area

        t_v = np.clip((uy + ry) / (2.0 * ry), 0.0, 1.0)
        top_skin = np.array([250.0, 218.0, 208.0], dtype=np.float32)
        bot_blush = np.array([245.0, 202.0, 195.0], dtype=np.float32)
        lid_col = top_skin[None, None, :] * (1.0 - t_v[:, :, None]) + bot_blush[None, None, :] * t_v[:, :, None]

        fold_y = -0.42 * ry + 1.8 * (ux / rx) ** 2
        fold_w = np.exp(-((uy - fold_y) / 1.0) ** 2) * np.clip(1.0 - (ux / (rx * 0.80)) ** 2, 0.0, 1.0) * 0.25
        fold_col = np.array([196.0, 148.0, 148.0], dtype=np.float32)
        lid_col = lid_col * (1.0 - fold_w[:, :, None]) + fold_col[None, None, :] * fold_w[:, :, None]

        lash_arc = sp["lash_y"] - 2.2 * ((ux / rx) ** 2 - 0.35)
        dist_lash = np.abs(uy - lash_arc)
        half_span = rx * 0.88
        t_x = ux / half_span
        in_x = np.abs(t_x) <= 1.0
        lash_thick = np.where(in_x, 1.85 + 0.55 * np.exp(-((t_x + 0.20) / 0.5) ** 2) - 0.72 * (t_x ** 2), 0.0)
        lash_w = np.where(in_x, np.clip(1.0 - np.maximum(0.0, dist_lash - lash_thick * 0.45) / 1.25, 0.0, 1.0), 0.0)
        if sp["wing_left"]:
            wing = np.exp(-(((ux + rx * 0.86) / 2.2) ** 2 + ((uy - (lash_arc - 1.2)) / 1.2) ** 2)) * 0.76
        else:
            wing = np.exp(-(((ux - rx * 0.82) / 1.9) ** 2 + ((uy - (lash_arc - 1.0)) / 1.2) ** 2)) * 0.68
        lash_w = np.clip(np.maximum(lash_w, wing), 0.0, 1.0)

        lash_col = np.array([66.0, 36.0, 52.0], dtype=np.float32)
        under_w = np.where(in_x, np.exp(-((uy - (lash_arc + 2.0)) / 1.7) ** 2) * 0.20, 0.0)
        lid_col = lid_col * (1.0 - under_w[:, :, None]) + fold_col[None, None, :] * under_w[:, :, None]
        eye_final = lid_col * (1.0 - lash_w[:, :, None]) + lash_col[None, None, :] * lash_w[:, :, None]

        core = np.clip((1.03 - np.sqrt((ux / rx) ** 2 + (uy / ry) ** 2)) / 0.11, 0.0, 1.0) * (1.0 - bang_soft)
        canvas = canvas * (1.0 - core[:, :, None]) + eye_final * core[:, :, None]

    out = m_rgba.copy()
    out[:, :, :3] = np.clip(canvas, 0, 255).astype(np.uint8)
    alpha_patch = smooth_mask(full_eye_mask, dilate_px=0, blur_sigma=0.85)
    out[:, :, 3] = np.minimum(out[:, :, 3], (alpha_patch * 255).astype(np.uint8))
    return out


def crop_save(part_id: str, rgba: np.ndarray, pad: int = 8) -> dict:
    ys, xs = np.where(rgba[:, :, 3] > 3)
    if len(xs) == 0:
        raise RuntimeError(f"Part {part_id} is completely empty!")
    h, w = rgba.shape[:2]
    pad_px = pad * OVERSAMPLE
    x0 = max(0, ((int(xs.min()) - pad_px) // OVERSAMPLE) * OVERSAMPLE)
    y0 = max(0, ((int(ys.min()) - pad_px) // OVERSAMPLE) * OVERSAMPLE)
    x1 = min(w, ((int(xs.max()) + 1 + pad_px + OVERSAMPLE - 1) // OVERSAMPLE) * OVERSAMPLE)
    y1 = min(h, ((int(ys.max()) + 1 + pad_px + OVERSAMPLE - 1) // OVERSAMPLE) * OVERSAMPLE)
    crop = rgba[y0:y1, x0:x1]
    Image.fromarray(crop, mode="RGBA").save(OUT_TEX_DIR / f"{part_id}.png")
    bbox_rig = [
        float(x0) / OVERSAMPLE - ORIGIN_X,
        float(y0) / OVERSAMPLE - ORIGIN_Y,
        float(x1 - x0) / OVERSAMPLE,
        float(y1 - y0) / OVERSAMPLE,
    ]
    return {"id": part_id, "png": f"res://images/code_anim/denia_dark/{part_id}.png", "bbox": bbox_rig, "size": [x1 - x0, y1 - y0]}


def make_star4_img(size: int = 64, fill_rgba=(255, 255, 255, 255)) -> Image.Image:
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    dx = np.abs(xx - cx) / (size * 0.45)
    dy = np.abs(yy - cy) / (size * 0.49)
    cross = np.clip(1.0 - (dx ** 0.72 + dy ** 0.72), 0.0, 1.0) ** 0.80
    center_dot = np.clip(1.0 - np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (size * 0.22), 0.0, 1.0) ** 1.05
    rad = np.sqrt(((xx - cx) / (size * 0.47)) ** 2 + ((yy - cy) / (size * 0.47)) ** 2)
    glow = np.clip(1.0 - rad, 0.0, 1.0) ** 1.65 * 0.85
    arr[:, :, 0] = fill_rgba[0]
    arr[:, :, 1] = fill_rgba[1]
    arr[:, :, 2] = fill_rgba[2]
    arr[:, :, 3] = np.clip(np.maximum(np.maximum(cross, center_dot), glow), 0.0, 1.0) * fill_rgba[3]
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_dark_bubble_img(size: int = 56) -> Image.Image:
    """Dark Form hollow abyssal bubble with bright electric-cyan rim (#5EDEFB) and subtle magenta specular."""
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    r = size * 0.40
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r
    inside = dist <= 1.0
    rim = np.exp(-((dist - 0.88) / 0.105) ** 2)
    inner_void = np.clip(1.0 - (dist ** 2), 0.0, 1.0) * 0.24
    hdist = np.sqrt((xx - (cx - r * 0.34)) ** 2 + (yy - (cy - r * 0.34)) ** 2) / (r * 0.32)
    hi = np.clip(1.0 - hdist, 0.0, 1.0) ** 2.0 * 0.92
    mag_dist = np.sqrt((xx - (cx + r * 0.32)) ** 2 + (yy - (cy + r * 0.35)) ** 2) / (r * 0.42)
    mag = np.clip(1.0 - mag_dist, 0.0, 1.0) ** 1.8 * 0.45
    arr[:, :, 0] = np.clip(94 * rim + 14 * inner_void + 230 * hi + 220 * mag, 0, 255)
    arr[:, :, 1] = np.clip(226 * rim + 32 * inner_void + 252 * hi + 75 * mag, 0, 255)
    arr[:, :, 2] = np.clip(255 * rim + 108 * inner_void + 255 * hi + 195 * mag, 0, 255)
    arr[:, :, 3] = np.where(inside, np.clip((rim * 0.92 + inner_void + hi * 0.92 + mag * 0.45) * 255, 0, 255), 0)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_halo_glow_img(w: int = 240, h: int = 120) -> Image.Image:
    """Elliptical electric-cyan, deep-indigo & subtle violet black-hole halo bloom aura for HaloFloat."""
    arr = np.zeros((h, w, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w]
    cx, cy = (w - 1) * 0.5, (h - 1) * 0.5
    rad = np.sqrt(((xx - cx) / (w * 0.47)) ** 2 + ((yy - cy) / (h * 0.45)) ** 2)
    fall = np.clip(1.0 - rad, 0.0, 1.0) ** 2.0
    t = np.clip(rad, 0.0, 1.0)
    arr[:, :, 0] = 155 * (1 - t) + 92 * t
    arr[:, :, 1] = 246 * (1 - t) + 178 * t
    arr[:, :, 2] = 255
    arr[:, :, 3] = np.clip(fall * 210, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_clavicle_glow_img(size: int = 110) -> Image.Image:
    """Soft 4-point cyan virtual-matter starlight bloom over Dark Denia's clavicle anchor."""
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    rad = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (size * 0.46)
    dx = np.abs(xx - cx) / (size * 0.42)
    dy = np.abs(yy - cy) / (size * 0.46)
    star = np.clip(1.0 - (dx ** 0.65 + dy ** 0.65), 0.0, 1.0) ** 1.4
    fall = np.clip(1.0 - rad, 0.0, 1.0) ** 2.2
    arr[:, :, 0] = 105
    arr[:, :, 1] = 235
    arr[:, :, 2] = 255
    arr[:, :, 3] = np.clip((fall * 0.65 + star * 0.55) * 190, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_ground_shadow_img(w: int = 420, h: int = 108) -> Image.Image:
    """Abyssal deep-violet ground shadow with subtle electric-cyan outer edge."""
    arr = np.zeros((h, w, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w]
    cx, cy = w * 0.5, h * 0.5
    r = np.sqrt(((xx - cx) / (w * 0.44)) ** 2 + ((yy - cy) / (h * 0.36)) ** 2)
    core = np.clip(1.0 - r, 0.0, 1.0) ** 1.75
    ring = np.exp(-((r - 0.86) / 0.045) ** 2) * 0.34
    arr[:, :, 0] = np.where(ring > core * 0.4, 90, 16)
    arr[:, :, 1] = np.where(ring > core * 0.4, 215, 18)
    arr[:, :, 2] = np.where(ring > core * 0.4, 252, 54)
    arr[:, :, 3] = np.clip((core * 0.52 + ring) * 255, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def main() -> None:
    OUT_TEX_DIR.mkdir(parents=True, exist_ok=True)
    for old_png in OUT_TEX_DIR.glob("*.png"):
        old_png.unlink()

    print(f"1. Loading master_dark_v2_hd2x plate ({OVERSAMPLE}x HD, twilight hair + imperious gaze) and computing defringed matte...")
    m_rgb = load_rgb("master_dark_v2_hd2x")
    H, W = m_rgb.shape[:2]
    grid_y, grid_x = np.mgrid[0:H, 0:W]
    yy = (grid_y.astype(np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    xx = (grid_x.astype(np.float32) + 0.5) / float(OVERSAMPLE) - 0.5

    # Internal background pockets on cand_posea_v2 + pad_top=48 plate
    hole_seeds = [
        (544, 312), (552, 314), (539, 333),  # gaps between raised hand fingers & neck/hair curl
        (578, 376), (585, 392), (586, 415), (588, 432), (595, 448),  # window between right bodice & raised forearm
        (288, 675),                          # gap between hanging left hand & hair curl
        (231, 878), (681, 886),              # left/right swallowtail diamond cutouts
        (308, 868), (282, 932), (372, 920),  # left coat/skirt pockets
        (628, 888), (648, 922),              # right coat/skirt pockets
        (462, 1085), (452, 1142), (392, 1145),  # ankle/shoe cutouts
    ]
    m_rgba = compute_plate_rgba(m_rgb, hole_seeds, thresh=21.0)
    parts_meta: dict[str, dict] = {}

    # ------------------------------------------------------------------
    # PART 1: ORNATE BLACK-HOLE HALO (Completely separated above head!)
    # ------------------------------------------------------------------
    # Direct 2x transplant of the crisp original reference black-hole halo (黑色形象-旧2.png)
    ref_halo_path = ART_GEN_DIR / "halo_old2_final_2x.png"
    halo_pil = Image.open(ref_halo_path).convert("RGBA")
    halo_pil.save(OUT_TEX_DIR / "halo.png")
    hw_2x, hh_2x = halo_pil.size
    h_bw, h_bh = hw_2x / float(OVERSAMPLE), hh_2x / float(OVERSAMPLE)
    h_cx, h_cy = -14.0, -1196.0
    parts_meta["halo"] = {
        "id": "halo",
        "png": "res://images/code_anim/denia_dark/halo.png",
        "bbox": [round(h_cx - h_bw * 0.5, 2), round(h_cy - h_bh * 0.5, 2), h_bw, h_bh],
        "size": [hw_2x, hh_2x],
    }

    # ------------------------------------------------------------------
    # PART 2: HEAD_MAIN, AHOGE, EYES_CLOSED (extract early so curls_l is exact for ArmR overlap!)
    # ------------------------------------------------------------------
    # Raised hand + COMPLETE intact silver wrist bracelet (padded plate coords y=292..376, x=528..645)
    hand_l_poly = poly_mask((H, W), [
        (528, 290), (645, 290), (645, 376), (528, 376)
    ])
    is_blue_glove = (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 36.0) & (m_rgb[:, :, 0] < 115)
    is_silver_cuff = (xx >= 598) & (yy >= 352) & (yy <= 376) & (m_rgb[:, :, 0] > 90) & (m_rgb[:, :, 2] > 110) & (np.abs(m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float)) < 60.0)
    is_left_curl_gap = (xx < 556) & (yy >= 316) & (~is_blue_glove)
    # Exclude pale neutral/sky-tinted pocket slivers between fingertips left of knuckles (true glove is deep cobalt R < 130)
    is_finger_gap_bg = (xx < 572) & (yy < 348) & (m_rgb[:, :, 0] > 150) & (m_rgb[:, :, 1] > 145)
    hand_l_raw = keep_largest((m_rgba[:, :, 3] > 20) & hand_l_poly & (is_blue_glove | is_silver_cuff | (xx >= 578)) & (~is_left_curl_gap) & (~is_finger_gap_bg), min_area=100)
    # Restore opacity on bright specular highlights inside silver wrist bracelet (~[225,232,240])
    cuff_core = (xx >= 604) & (xx <= 638) & (yy >= 357) & (yy <= 373) & (m_rgb[:, :, 0] > 165) & (m_rgb[:, :, 2] > 175)
    hand_l_fg = keep_largest(hand_l_raw | cuff_core, min_area=100)

    head_poly = poly_mask((H, W), [
        (415, 114), (565, 114), (595, 180), (578, 248), (546, 286),
        (542, 362), (512, 362), (508, 294), (480, 302), (452, 294),
        (450, 378), (394, 378), (382, 304), (366, 248), (378, 165)
    ])
    is_center_neck_chest = (yy > 290) & (xx >= 452) & (xx <= 508)
    # Keep left shoulder pink strand on hair_back cleanly by stopping head_main outer side at xx >= 406 below chin (yy > 306)
    is_outer_sh_skin = (yy > 306) & ((xx < 406) | (xx > 542))
    is_cyan_clavicle = (yy > 294) & (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 24.0)
    is_bodice_under_curls = (yy > 334) & ((xx <= 428) | (xx >= 522)) & (m_rgb[:, :, 0] < 95) & (m_rgb[:, :, 1] < 95)
    head_full = keep_largest(
        (m_rgba[:, :, 3] > 20) & head_poly & (~hand_l_fg) & (~is_center_neck_chest) & (~is_outer_sh_skin) & (~is_cyan_clavicle) & (~is_bodice_under_curls),
        min_area=500,
    )

    ahoge_mask = keep_largest(head_full & (yy <= 152) & (xx >= 425) & (xx <= 454), min_area=14)
    ahoge_rgba = m_rgba.copy()
    ahoge_rgba[:, :, 3] = np.minimum(ahoge_rgba[:, :, 3], (smooth_mask(ahoge_mask, 1, 0.65) * np.clip((152.0 - yy) / 8.0, 0.0, 1.0) * 255).astype(np.uint8))
    parts_meta["ahoge"] = crop_save("ahoge", ahoge_rgba)

    head_mask = keep_largest(head_full & (~(ahoge_mask & (yy < 144))), min_area=500)
    head_rgba = m_rgba.copy()
    head_rgba[:, :, 3] = np.minimum(head_rgba[:, :, 3], (smooth_mask(head_mask, 1, 0.70) * 255).astype(np.uint8))
    parts_meta["head_main"] = crop_save("head_main", head_rgba)

    parts_meta["eyes_closed"] = crop_save("eyes_closed", synthesize_blink_rgba(m_rgba, yy, xx))

    # ------------------------------------------------------------------
    # PART 3: ARMS WITH ZERO-BREAK JOINTS (ArmR + ArmL tucked behind Torso + HandL unbroken bracelet ON TOP!)
    # ------------------------------------------------------------------
    # A) Viewer's left arm (`arm_r`, anatomical right arm): exact shoulder curve (y >= 350) + bicep + armband + hand!
    arm_r_poly = poly_mask((H, W), [
        (380, 362), (394, 350), (414, 350), (414, 388), (410, 425),
        (402, 465), (390, 510), (370, 558), (350, 604), (336, 652),
        (312, 698), (276, 728), (260, 712), (280, 650), (306, 598),
        (326, 552), (344, 502), (356, 452), (366, 410), (374, 374)
    ])
    # Exclude ONLY stray lavender/dark hair outside left outer arm border & dark top shoulder creases above y=368
    arm_left_outer = 374.0 - 0.35 * np.clip(yy - 374.0, 0.0, 250.0)
    is_lavender_hair_ar = (yy < 605) & (xx < arm_left_outer) & (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) < 30.0) & (~((m_rgb[:, :, 0] > 190) & (m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float) > 14.0)))
    is_top_crease_ar = (yy <= 368) & (m_rgb[:, :, 0] < 175)
    curls_l_arm = head_full & poly_mask((H, W), [(404, 305), (425, 305), (425, 382), (404, 382)])
    arm_r_raw = keep_largest((m_rgba[:, :, 3] > 20) & arm_r_poly & (~is_lavender_hair_ar) & (~is_top_crease_ar) & (~curls_l_arm), min_area=300)
    # Fill smooth rounded deltoid shoulder cap underneath curls_l_arm & top crease using strictly pure bright peach skin pixels!
    arm_r_canvas = m_rgba.copy()
    arm_r_cap_fill = arm_r_poly & (curls_l_arm | is_top_crease_ar) & (yy >= 350) & (yy <= 382) & (xx >= 384) & (xx <= 415)
    pure_skin_src = arm_r_raw & (yy >= 352) & (yy <= 394) & (m_rgb[:, :, 0] > 200) & (m_rgb[:, :, 1] > 160)
    voronoi_fill(arm_r_canvas, pure_skin_src, arm_r_cap_fill, erode_px=2)
    arm_r_fg = arm_r_raw | arm_r_cap_fill
    arm_r_rgba = arm_r_canvas.copy()
    arm_r_rgba[:, :, 3] = np.minimum(arm_r_rgba[:, :, 3], (smooth_mask(arm_r_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["arm_r"] = crop_save("arm_r", arm_r_rgba)

    # B) Viewer's right arm (`arm_l`, anatomical left arm): emerges cleanly from y=396 behind bodice, zero bodice strap or window!
    arm_l_poly = poly_mask((H, W), [
        (564, 396), (582, 405), (595, 444), (602, 422), (604, 362),
        (642, 362), (642, 448), (622, 496), (594, 514), (566, 488),
        (560, 428)
    ])
    # Exclude curls below elbow (y >= 496) cleanly; exclude studio window neutral whites inside elbow crook (570..605, 362..448)
    is_curl_below_al = (yy >= 496) & (~((xx >= 605) & (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 25.0)))
    is_window_bg_al = (xx >= 570) & (xx <= 605) & (yy >= 362) & (yy <= 448) & (m_rgb[:, :, 0] > 155) & (m_rgb[:, :, 1] > 155) & (m_rgb[:, :, 2] > 155) & (np.abs(m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float)) < 26.0)
    arm_l_pure = keep_largest((m_rgba[:, :, 3] > 20) & arm_l_poly & (~hand_l_fg) & (~is_curl_below_al) & (~is_window_bg_al), min_area=180)
    # Tightly clipped shoulder tuck behind torso corset edge (y >= 398); wrist_under strictly inside eroded hand_l_fg!
    arm_l_canvas = m_rgba.copy()
    shoulder_tuck = poly_mask((H, W), [(558, 398), (576, 402), (574, 438), (558, 430)]) & (~arm_l_pure)
    voronoi_fill(arm_l_canvas, arm_l_pure & (xx >= 566) & (xx <= 588) & (yy >= 400) & (yy <= 442), shoulder_tuck, erode_px=1)
    k_er = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (3 * OVERSAMPLE, 3 * OVERSAMPLE))
    hand_inner = cv2.erode(hand_l_fg.astype(np.uint8), k_er) > 0
    wrist_under = poly_mask((H, W), [(598, 352), (642, 352), (642, 376), (598, 376)]) & hand_inner
    wrist_src = arm_l_pure & (yy >= 372) & (yy <= 395) & (xx >= 596) & (xx <= 644)
    voronoi_fill(arm_l_canvas, wrist_src, wrist_under, erode_px=1)
    arm_l_fg = arm_l_pure | shoulder_tuck | wrist_under
    arm_l_rgba = arm_l_canvas.copy()
    arm_l_rgba[:, :, 3] = np.minimum(arm_l_rgba[:, :, 3], (smooth_mask(arm_l_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["arm_l"] = crop_save("arm_l", arm_l_rgba)

    # C) Viewer's right hand (`hand_l`): COMPLETE intact metallic silver wrist bracelet + curved cobalt fingers drawn ON TOP of arm_l!
    hand_l_rgba = m_rgba.copy()
    hand_l_rgba[cuff_core & hand_l_fg, 3] = 255
    hand_l_rgba[:, :, 3] = np.minimum(hand_l_rgba[:, :, 3], (smooth_mask(hand_l_fg, 1, 0.60) * 255).astype(np.uint8))
    parts_meta["hand_l"] = crop_save("hand_l", hand_l_rgba)

    # ------------------------------------------------------------------
    # PART 4: HAIR_BACK (24px Voronoi seamless tucks behind BOTH arms & torso!)
    # ------------------------------------------------------------------
    hb_canvas = m_rgba.copy()
    ky = np.array([260.0, 315.0, 385.0, 495.0, 560.0])
    kr = np.array([124.0, 74.0, 44.0, 28.0, 20.0])
    kg = np.array([96.0, 78.0, 62.0, 48.0, 36.0])
    kb = np.array([178.0, 166.0, 154.0, 134.0, 118.0])
    # Strictly inside neck/torso shadow corridor (x=422..508) so NEVER spills opaque rectangle behind right jaw/cheek!
    y0_hb, y1_hb = 260 * OVERSAMPLE, 560 * OVERSAMPLE
    x0_hb, x1_hb = 422 * OVERSAMPLE, 508 * OVERSAMPLE
    y_vec = (np.arange(y0_hb, y1_hb, dtype=np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    g_col = np.stack([np.interp(y_vec, ky, kr), np.interp(y_vec, ky, kg), np.interp(y_vec, ky, kb)], axis=1)
    y_w = np.clip((y_vec - 260.0) / 18.0, 0.0, 1.0)[:, None, None]
    x_arr = (np.arange(x0_hb, x1_hb, dtype=np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    x_w = np.minimum(np.clip((x_arr - 422.0) / 14.0, 0.0, 1.0), np.clip((508.0 - x_arr) / 14.0, 0.0, 1.0))[None, :, None]
    bw = y_w * x_w
    patch_hb = hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, :3].astype(np.float32)
    hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, :3] = np.clip(patch_hb * (1.0 - bw) + g_col[:, None, :] * bw, 0, 255).astype(np.uint8)
    hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, 3] = np.maximum(hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, 3], (bw[:, :, 0] * 255).astype(np.uint8))

    hb_poly = poly_mask((H, W), [
        (362, 145), (565, 145), (605, 290), (656, 480), (656, 615),
        (576, 615), (548, 495), (435, 495), (420, 580), (370, 665),
        (195, 695), (195, 470), (318, 275)
    ])
    arm_excl_pad = dilate_mask(arm_r_fg | arm_l_fg | hand_l_fg, 3)
    hb_pure = (m_rgba[:, :, 3] > 20) & hb_poly & (~arm_excl_pad)
    near_hb = dilate_mask(hb_pure, 26) & arm_excl_pad & hb_poly & (m_rgba[:, :, 3] > 20) & (yy >= 335)
    voronoi_fill(hb_canvas, hb_pure, near_hb, erode_px=3)
    hb_mask = keep_components((hb_canvas[:, :, 3] > 20) & hb_poly & ((~arm_excl_pad) | near_hb), min_area=120)
    hb_rgba = hb_canvas.copy()
    hb_rgba[:, :, 3] = np.minimum(hb_rgba[:, :, 3], (smooth_mask(hb_mask, 1, 0.7) * 255).astype(np.uint8))
    parts_meta["hair_back"] = crop_save("hair_back", hb_rgba)

    # ------------------------------------------------------------------
    # PART 5: TORSO (Clavicle Cyan Star + Corset Bodice + Bow + Chain; cleanly clipped along actual dress borders)
    # ------------------------------------------------------------------
    torso_poly = poly_mask((H, W), [
        (446, 286), (512, 286), (542, 326), (566, 344), (572, 415),
        (574, 498), (478, 505), (394, 498), (396, 372), (416, 322)
    ])
    curls_l = head_full & poly_mask((H, W), [(396, 305), (446, 305), (446, 382), (396, 382)])
    curls_r = head_full & poly_mask((H, W), [(506, 286), (544, 286), (544, 370), (506, 370)])
    arm_l_on_bodice = arm_l_pure & poly_mask((H, W), [(560, 396), (576, 396), (576, 445), (560, 445)])
    arm_r_on_bodice = arm_r_raw & poly_mask((H, W), [(394, 352), (416, 352), (416, 415), (394, 415)])
    torso_pure = (m_rgba[:, :, 3] > 20) & torso_poly & (~curls_l) & (~curls_r) & (~arm_l_on_bodice) & (~arm_r_on_bodice)
    torso_patch_holes = torso_poly & (curls_l | curls_r | arm_l_on_bodice | arm_r_on_bodice)
    torso_canvas = m_rgba.copy()
    voronoi_fill(torso_canvas, torso_pure, ~torso_pure, erode_px=1)
    blended_torso = inpaint_rgb_mask(torso_canvas[:, :, :3], torso_patch_holes, radius=5)
    torso_canvas[:, :, :3] = blended_torso
    torso_canvas[torso_pure, :3] = m_rgba[torso_pure, :3]
    torso_canvas[torso_patch_holes, 3] = 255
    torso_fg = keep_largest(((m_rgba[:, :, 3] > 20) | torso_patch_holes) & torso_poly, min_area=400)
    bot_t_fade = np.clip((502.0 - yy) / 14.0, 0.0, 1.0)
    torso_rgba = torso_canvas.copy()
    torso_rgba[:, :, 3] = np.minimum(torso_rgba[:, :, 3], (smooth_mask(torso_fg, 1, 0.65) * bot_t_fade * 255).astype(np.uint8))
    parts_meta["torso"] = crop_save("torso", torso_rgba)

    # ------------------------------------------------------------------
    # PART 6: SKIRT_FRONT (Navy Flame Skirt + White Lace + Starry Inner Lining; Excl. Legs, Arms & Coat Tails!)
    # ------------------------------------------------------------------
    skirt_poly = poly_mask((H, W), [
        (382, 468), (576, 468), (682, 690), (620, 956), (552, 910),
        (548, 748), (416, 748), (336, 958), (275, 895), (275, 765), (344, 605)
    ])
    is_peach_thigh = poly_mask((H, W), [(416, 725), (496, 725), (496, 910), (416, 910)])
    is_virtual_left_leg = poly_mask((H, W), [(486, 725), (558, 725), (552, 855), (534, 945), (484, 945)])
    is_left_coat = poly_mask((H, W), [(170, 705), (305, 705), (266, 865), (255, 960), (170, 960)])
    is_right_coat = poly_mask((H, W), [(625, 755), (695, 755), (728, 960), (620, 960)])
    skirt_raw = keep_largest(
        (m_rgba[:, :, 3] > 20) & skirt_poly & (~is_peach_thigh) & (~is_virtual_left_leg) & (~is_left_coat) & (~is_right_coat) & (~arm_r_fg) & (~arm_l_fg),
        min_area=500,
    )
    # Tuck skirt edge +12px cleanly under ArmR waist/forearm so inhale swing opens 0 dark gap along waist!
    skirt_canvas = m_rgba.copy()
    skirt_tuck = skirt_poly & dilate_mask(skirt_raw, 12) & arm_r_fg & (yy >= 475) & (yy <= 625)
    voronoi_fill(skirt_canvas, skirt_raw & (yy >= 472) & (yy <= 635), skirt_tuck, erode_px=1)
    skirt_fg = skirt_raw | skirt_tuck
    top_s_fade = np.clip((yy - 472.0) / 14.0, 0.0, 1.0)
    skirt_rgba = skirt_canvas.copy()
    skirt_rgba[:, :, 3] = np.minimum(skirt_rgba[:, :, 3], (smooth_mask(skirt_fg, 1, 0.7) * top_s_fade * 255).astype(np.uint8))
    parts_meta["skirt_front"] = crop_save("skirt_front", skirt_rgba)

    # ------------------------------------------------------------------
    # PART 7 & 8: CAPE_TAIL_L & CAPE_TAIL_R (Coat Swallowtails with Diamond Cutouts, tucked behind ArmR/Skirt!)
    # ------------------------------------------------------------------
    cape_l_poly = poly_mask((H, W), [(265, 675), (318, 675), (288, 785), (255, 956), (172, 948), (195, 815)])
    cape_l_raw = keep_largest((m_rgba[:, :, 3] > 20) & cape_l_poly & (~skirt_fg) & (~arm_r_fg), min_area=200)
    # Fill tiny upper tuck behind ArmR fingertips so coat sway never exposes gap
    cape_l_canvas = m_rgba.copy()
    cape_l_tuck = cape_l_poly & dilate_mask(cape_l_raw, 10) & arm_r_fg & (yy >= 680) & (yy <= 735)
    voronoi_fill(cape_l_canvas, cape_l_raw & (yy >= 710) & (yy <= 765), cape_l_tuck, erode_px=1)
    cape_l_fg = cape_l_raw | cape_l_tuck
    cape_l_rgba = cape_l_canvas.copy()
    cape_l_rgba[:, :, 3] = np.minimum(cape_l_rgba[:, :, 3], (smooth_mask(cape_l_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["cape_tail_l"] = crop_save("cape_tail_l", cape_l_rgba)

    cape_r_poly = poly_mask((H, W), [(625, 745), (678, 745), (705, 835), (722, 958), (620, 958)])
    cape_r_fg = keep_largest((m_rgba[:, :, 3] > 20) & cape_r_poly & (~skirt_fg), min_area=200)
    cape_r_rgba = m_rgba.copy()
    cape_r_rgba[:, :, 3] = np.minimum(cape_r_rgba[:, :, 3], (smooth_mask(cape_r_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["cape_tail_r"] = crop_save("cape_tail_r", cape_r_rgba)

    # ------------------------------------------------------------------
    # PART 9: LEGS_BASE (Full Asymmetrical Virtual-Matter Legs + Black Strap Heels)
    # ------------------------------------------------------------------
    legs_poly = poly_mask((H, W), [
        (414, 725), (556, 725), (554, 845), (538, 925), (542, 1055),
        (558, 1238), (336, 1238), (344, 1015), (398, 905), (414, 785)
    ])
    not_inner_skirt_l = ~((xx < 414) & (yy < 930))
    not_inner_skirt_r = ~((xx > 554) & (yy < 930))
    # Exclude pale grey-lavender cast studio floor shadow under shoes (~RGB 193,195,207; our crisp ground_shadow replaces it!)
    is_floor_shadow = (yy >= 1125) & (m_rgb[:, :, 0] > 125) & (m_rgb[:, :, 1] > 125) & (m_rgb[:, :, 2] > 130) & ((m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float)) < 26.0) & (np.abs(m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 1].astype(float)) < 16.0)
    legs_raw = keep_largest(
        (m_rgba[:, :, 3] > 20) & legs_poly & (~skirt_fg) & not_inner_skirt_l & not_inner_skirt_r & (~cape_l_fg) & (~cape_r_fg) & (~is_floor_shadow),
        min_area=500,
    )
    legs_canvas = m_rgba.copy()
    thigh_up_fill = poly_mask((H, W), [(416, 708), (550, 708), (550, 738), (416, 738)]) & (~legs_raw)
    voronoi_fill(legs_canvas, legs_raw & (yy >= 728) & (yy <= 768), thigh_up_fill, erode_px=1)
    legs_fg = legs_raw | thigh_up_fill
    legs_rgba = legs_canvas.copy()
    legs_rgba[:, :, 3] = np.minimum(legs_rgba[:, :, 3], (smooth_mask(legs_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["legs_base"] = crop_save("legs_base", legs_rgba)

    # ------------------------------------------------------------------
    # PART 10: AMBIENT VFX ASSETS (2x native precision!)
    # ------------------------------------------------------------------
    def save_vfx(pid: str, pil_im: Image.Image) -> None:
        pil_im.save(OUT_TEX_DIR / f"{pid}.png")
        vw, vh = pil_im.size
        bw, bh = vw / float(OVERSAMPLE), vh / float(OVERSAMPLE)
        parts_meta[pid] = {
            "id": pid,
            "png": f"res://images/code_anim/denia_dark/{pid}.png",
            "bbox": [-bw * 0.5, -bh * 0.5, bw, bh],
            "size": [vw, vh],
        }

    save_vfx("ground_shadow", make_ground_shadow_img(420 * OVERSAMPLE, 108 * OVERSAMPLE))
    save_vfx("vfx_halo_glow", make_halo_glow_img(260 * OVERSAMPLE, 130 * OVERSAMPLE))
    save_vfx("vfx_clavicle_glow", make_clavicle_glow_img(110 * OVERSAMPLE))
    save_vfx("vfx_spark_star", make_star4_img(64 * OVERSAMPLE))
    save_vfx("vfx_bubble", make_dark_bubble_img(56 * OVERSAMPLE))

    def save_placed_2x(pid: str, src_path: Path, cx: float, cy: float) -> None:
        im = Image.open(src_path).convert("RGBA")
        im.save(OUT_TEX_DIR / f"{pid}.png")
        pw, ph = im.size
        bw, bh = pw / float(OVERSAMPLE), ph / float(OVERSAMPLE)
        parts_meta[pid] = {
            "id": pid,
            "png": f"res://images/code_anim/denia_dark/{pid}.png",
            "bbox": [round(cx - bw * 0.5, 2), round(cy - bh * 0.5, 2), bw, bh],
            "size": [pw, ph],
        }

    # Twin 2D anime colossal Strike/command whip-claws extending behind Denia's back,
    # directly mirroring her hanging right arm (high shoulder arch -> downward claw)
    # and bent V-upward left arm (low U-sweep -> tall upright halo-height claw)
    save_placed_2x("dark_claw_r", ART_GEN_DIR / "dark_claw_r_final_2x.png", -362.9, -565.0)
    save_placed_2x("dark_claw_l", ART_GEN_DIR / "dark_claw_l_final_2x.png", 371.75, -725.0)

    # ------------------------------------------------------------------
    # RIG MANIFEST (38 Bone2Ds: base 32 + 6 3-bone whip-to-claw Bone2Ds!)
    # ------------------------------------------------------------------
    spec = {
        "layout_height": DESIGN_HEIGHT,
        "oversample": float(OVERSAMPLE),
        "origin_px": [ORIGIN_X, ORIGIN_Y],
        "bones": [
            {"name": "Root", "parent": None, "pos": [0.0, 0.0], "len": 60.0, "rot_deg": 0.0},
            {"name": "LegsBase", "parent": "Root", "pos": [0.0, 0.0], "len": 460.0, "rot_deg": 0.0},
            {"name": "Hip", "parent": "Root", "pos": [0.0, -563.0], "len": 65.0, "rot_deg": 0.0},
            {"name": "ThighL", "parent": "Hip", "pos": [47.0, 20.0], "len": 225.0, "rot_deg": 0.0},
            {"name": "CalfL", "parent": "ThighL", "pos": [3.0, 225.0], "len": 225.0, "rot_deg": 0.0},
            {"name": "FootL", "parent": "CalfL", "pos": [12.0, 225.0], "len": 58.0, "rot_deg": 0.0},
            {"name": "ThighR", "parent": "Hip", "pos": [-30.0, 20.0], "len": 220.0, "rot_deg": 0.0},
            {"name": "CalfR", "parent": "ThighR", "pos": [-20.0, 220.0], "len": 200.0, "rot_deg": 0.0},
            {"name": "FootR", "parent": "CalfR", "pos": [-6.0, 200.0], "len": 56.0, "rot_deg": 0.0},
            {"name": "SkirtFront", "parent": "Hip", "pos": [0.0, -35.0], "len": 220.0, "rot_deg": 0.0},
            {"name": "CapeBackL1", "parent": "Hip", "pos": [-183.0, 105.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "CapeBackL2", "parent": "CapeBackL1", "pos": [-52.0, 108.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "CapeBackR1", "parent": "Hip", "pos": [170.0, 105.0], "len": 120.0, "rot_deg": 0.0},
            {"name": "CapeBackR2", "parent": "CapeBackR1", "pos": [38.0, 108.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "Spine", "parent": "Hip", "pos": [12.0, -65.0], "len": 108.0, "rot_deg": 0.0},
            {"name": "Chest", "parent": "Spine", "pos": [4.0, -108.0], "len": 110.0, "rot_deg": 0.0},
            {"name": "ChestBreathing", "parent": "Chest", "pos": [0.0, 0.0], "len": 90.0, "rot_deg": 0.0},
            {"name": "ClavicleAnchor", "parent": "ChestBreathing", "pos": [-10.0, -131.0], "len": 28.0, "rot_deg": 0.0},
            # Raised right-side arm: ArmL shoulder at (572, 410) tucked cleanly under Chest corset; HandL unbroken silver cuff center (620, 365) ON TOP
            {"name": "ShoulderL", "parent": "Chest", "pos": [88.0, -77.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "ArmL", "parent": "ShoulderL", "pos": [0.0, 0.0], "len": 96.0, "rot_deg": 0.0},
            {"name": "HandL", "parent": "ArmL", "pos": [48.0, -45.0], "len": 78.0, "rot_deg": 0.0},
            # Hanging left-side arm: ArmR rounded shoulder cap tucked cleanly under curls_l / torso
            {"name": "ShoulderR", "parent": "Chest", "pos": [-76.0, -135.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "ArmR", "parent": "ShoulderR", "pos": [0.0, 0.0], "len": 265.0, "rot_deg": 0.0},
            # Synchronized long whip-tailed gigantic phantom claws rooted behind Denia's back (Chest -> ClawTail1 -> ClawTail2 -> ClawHand)
            {"name": "ClawTail1R", "parent": "Chest", "pos": [-56.0, -54.0], "len": 365.0, "rot_deg": 0.0},
            {"name": "ClawTail2R", "parent": "ClawTail1R", "pos": [-310.0, -190.0], "len": 450.0, "rot_deg": 0.0},
            {"name": "ClawHandR", "parent": "ClawTail2R", "pos": [-200.0, 405.0], "len": 445.0, "rot_deg": 0.0},
            {"name": "ClawTail1L", "parent": "Chest", "pos": [24.0, 51.0], "len": 515.0, "rot_deg": 0.0},
            {"name": "ClawTail2L", "parent": "ClawTail1L", "pos": [340.0, 390.0], "len": 435.0, "rot_deg": 0.0},
            {"name": "ClawHandL", "parent": "ClawTail2L", "pos": [165.0, -400.0], "len": 465.0, "rot_deg": 0.0},
            {"name": "Neck", "parent": "Chest", "pos": [-16.0, -151.0], "len": 50.0, "rot_deg": 0.0},
            {"name": "Head", "parent": "Neck", "pos": [0.0, -50.0], "len": 152.0, "rot_deg": 0.0},
            {"name": "Ahoge", "parent": "Head", "pos": [-26.0, -152.0], "len": 45.0, "rot_deg": 0.0},
            {"name": "HaloFloat", "parent": "Chest", "pos": [-30.0, -460.0], "len": 48.0, "rot_deg": 0.0},
            {"name": "HairBack1", "parent": "Head", "pos": [-84.0, -90.0], "len": 170.0, "rot_deg": 0.0},
            {"name": "HairBack2", "parent": "HairBack1", "pos": [-82.0, 170.0], "len": 170.0, "rot_deg": 0.0},
            {"name": "HairBack3", "parent": "HairBack2", "pos": [-40.0, 170.0], "len": 125.0, "rot_deg": 0.0},
            {"name": "HairBackR1", "parent": "Head", "pos": [60.0, -85.0], "len": 165.0, "rot_deg": 0.0},
            {"name": "HairBackR2", "parent": "HairBackR1", "pos": [50.0, 165.0], "len": 135.0, "rot_deg": 0.0},
        ],
        "layers": [
            {"id": "ground_shadow", "bone": "Root", "kind": "sprite", "part": "ground_shadow"},
            {"id": "dark_claw_r", "bone": "ClawHandR", "kind": "path_mesh", "part": "dark_claw_r",
             "chain": ["Root/Hip/Spine/Chest/ClawTail1R", "Root/Hip/Spine/Chest/ClawTail1R/ClawTail2R", "Root/Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR"],
             "spine": [[-40.0, -790.0], [-350.0, -980.0], [-550.0, -575.0]],
             "rigid_y_dir": 1.0},
            {"id": "dark_claw_l", "bone": "ClawHandL", "kind": "path_mesh", "part": "dark_claw_l",
             "chain": ["Root/Hip/Spine/Chest/ClawTail1L", "Root/Hip/Spine/Chest/ClawTail1L/ClawTail2L", "Root/Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL"],
             "spine": [[40.0, -685.0], [380.0, -295.0], [545.0, -695.0]],
             "rigid_y_dir": -1.0},
            {"id": "cape_tail_l", "bone": "CapeBackL1", "kind": "mesh", "part": "cape_tail_l",
             "chain": ["Root/Hip/CapeBackL1", "Root/Hip/CapeBackL1/CapeBackL2"],
             "chain_y": [-525.0, -405.0, -280.0]},
            {"id": "cape_tail_r", "bone": "CapeBackR1", "kind": "mesh", "part": "cape_tail_r",
             "chain": ["Root/Hip/CapeBackR1", "Root/Hip/CapeBackR1/CapeBackR2"],
             "chain_y": [-485.0, -375.0, -275.0]},
            {"id": "hair_back", "bone": "HairBack1", "kind": "dual_hair_mesh", "part": "hair_back",
             "left_chain": ["Head/HairBack1", "Head/HairBack1/HairBack2", "Head/HairBack1/HairBack2/HairBack3"],
             "right_chain": ["Head/HairBackR1", "Head/HairBackR1/HairBackR2"],
             "chain_y": [-1020.0, -850.0, -685.0, -540.0],
             "split_x": 0.0},
            {"id": "legs_base", "bone": "LegsBase", "kind": "sprite", "part": "legs_base"},
            {"id": "arm_l", "bone": "ArmL", "kind": "sprite", "part": "arm_l"},
            {"id": "torso", "bone": "ChestBreathing", "kind": "sprite", "part": "torso"},
            {"id": "skirt_front", "bone": "SkirtFront", "kind": "sprite", "part": "skirt_front"},
            {"id": "arm_r", "bone": "ArmR", "kind": "sprite", "part": "arm_r"},
            {"id": "hand_l", "bone": "HandL", "kind": "sprite", "part": "hand_l"},
            {"id": "head_main", "bone": "Head", "kind": "sprite", "part": "head_main"},
            {"id": "eyes_closed", "bone": "Head", "kind": "sprite", "part": "eyes_closed", "visible": False},
            {"id": "ahoge", "bone": "Ahoge", "kind": "sprite", "part": "ahoge"},
            {"id": "halo", "bone": "HaloFloat", "kind": "sprite", "part": "halo"},
        ],
        "parts": parts_meta,
    }
    MANIFEST_PATH.write_text(json.dumps(spec, indent=2, ensure_ascii=False), encoding="utf-8")
    print(f"Wrote {len(parts_meta)} clean RGBA layers & manifest -> {MANIFEST_PATH}")

    layer_ids = [l["id"] for l in spec["layers"] if l["id"] != "ground_shadow"]
    cols, rows = 4, (len(layer_ids) + 3) // 4
    cw, ch = 260, 310
    sheet = Image.new("RGBA", (cols * cw, rows * ch), (28, 33, 48, 255))
    dr = ImageDraw.Draw(sheet)
    for idx, pid in enumerate(layer_ids):
        im = Image.open(OUT_TEX_DIR / f"{pid}.png")
        col_i, row_i = idx % cols, idx // cols
        x_base, y_base = col_i * cw, row_i * ch
        dr.rectangle([x_base + 2, y_base + 2, x_base + cw - 3, y_base + ch - 3], outline=(75, 90, 120, 255))
        scale = min((cw - 24) / im.width, (ch - 36) / im.height)
        nw, nh = max(1, int(im.width * scale)), max(1, int(im.height * scale))
        resized = im.resize((nw, nh), Image.Resampling.LANCZOS)
        sheet.alpha_composite(resized, (x_base + (cw - nw) // 2, y_base + 26 + (ch - 30 - nh) // 2))
        dr.text((x_base + 8, y_base + 6), f"{pid} ({im.width}x{im.height})", fill=(235, 240, 255, 255))
    CONTACT_SHEET_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(CONTACT_SHEET_PATH)
    print(f"Saved layer inspection sheet -> {CONTACT_SHEET_PATH}")


if __name__ == "__main__":
    main()
