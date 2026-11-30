"""Extract 2x HD clean RGBA body/hair/outfit/staff/hand-grip/blink layers from `master_v6_hd2x.png` (3/4 Right-Facing Armed Idle).

Produces:
- 16 layered character/costume/staff/hand-grip/shadow PNGs + 3 ambient VFX PNGs in `images/code_anim/denia_pink/` at 2x resolution (`oversample = 2.0`, 1792x2400 master plate)
- Programmatic subpixel-matched `eyes_closed` layer over 3/4 right-gazing eyes behind front cherry-pink bangs
- Continuous silver-lavender `staff_body` pole bridged behind her red-gloved grip (`HandL`) & bow
- Front `hand_l_fingers` grip layer so fingers clasp seamlessly in front of the staff while sleeve/palm stay behind
- Seamless Voronoi hair tuck behind sleeves (`near_hb`) and inpainted `cape_tail_r` behind the held staff pole
- `pink_rig_spec.json` (`DESIGN_HEIGHT = 1080.0`, `oversample = 2.0`, 34-bone hierarchy with `HandL -> StaffRoot` grip pivot)
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

ART_GEN_DIR = Path(r"E:\STS2_mod\.cache\denia_art_gen")
RIG_TOOLS_DIR = Path(__file__).resolve().parent
OUT_TEX_DIR = RIG_TOOLS_DIR.parents[2] / "images" / "code_anim" / "denia_pink"
MANIFEST_PATH = RIG_TOOLS_DIR / "pink_rig_spec.json"
CONTACT_SHEET_PATH = Path(r"E:\STS2_mod\.cache\rig_preview\extracted_parts_sheet.png")

ORIGIN_X = 468.0
ORIGIN_Y = 1175.0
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
        if area < 70 * (scale * scale) or min(bw, bh) < 4 * scale:
            continue
        comp_mask = (labels == idx)
        if float(np.median(dist[comp_mask])) < 14.0 and float(np.std(dist[comp_mask])) < 4.5:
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
    """Fill `fill_mask` pixels cleanly from nearest interior pixel of `pure_mask` via Euclidean Voronoi."""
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


def keep_bang_components(bang_raw: np.ndarray, top_seed: np.ndarray, min_area: int = 16) -> np.ndarray:
    min_a = min_area * (OVERSAMPLE * OVERSAMPLE)
    num, labels, stats, _ = cv2.connectedComponentsWithStats(bang_raw.astype(np.uint8))
    out = np.zeros_like(bang_raw, dtype=bool)
    for idx in range(1, num):
        if stats[idx, cv2.CC_STAT_AREA] < min_a:
            continue
        comp = (labels == idx)
        # Only keep bang strands that actually extend down from the upper hairline edge!
        if np.any(comp & top_seed):
            out |= comp
    return out


def synthesize_blink_rgba(m_rgba: np.ndarray, yy: np.ndarray, xx: np.ndarray) -> np.ndarray:
    """Create subpixel-matched closed eyelids over L/R right-gazing 3/4 eyes behind front bangs."""
    rgb = m_rgba[:, :, :3].astype(np.float32).copy()
    h, w = rgb.shape[:2]

    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    # Cherry-pink hair has B > G + 6 and R > G + 22, strictly separating bangs from rose skin or iris
    is_pink_bang_col = (r > 190) & ((r - g) > 22.0) & ((r - b) > 10.0) & ((b - g) > 6.0)

    # Measured right off master_v8_hd2x (gentle curved-lid expression + closer eyes, L=(462.0, 209.0), R=(513.0, 199.5))!
    eye_specs = [
        {"cx": 462.0, "cy": 209.0, "rx": 25.5, "ry": 15.4, "tilt": -1.8, "lash_y": 3.4, "wing_left": True, "clear_x": (439.0, 480.0)},
        {"cx": 513.0, "cy": 199.5, "rx": 20.5, "ry": 16.5, "tilt": +2.0, "lash_y": 4.2, "wing_left": False, "clear_x": (500.0, 526.0)},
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
        top_skin = np.array([251.0, 219.0, 207.0], dtype=np.float32)
        bot_blush = np.array([248.0, 204.0, 193.0], dtype=np.float32)
        lid_col = top_skin[None, None, :] * (1.0 - t_v[:, :, None]) + bot_blush[None, None, :] * t_v[:, :, None]

        fold_y = -0.42 * ry + 1.8 * (ux / rx) ** 2
        fold_w = np.exp(-((uy - fold_y) / 1.0) ** 2) * np.clip(1.0 - (ux / (rx * 0.80)) ** 2, 0.0, 1.0) * 0.25
        fold_col = np.array([204.0, 154.0, 150.0], dtype=np.float32)
        lid_col = lid_col * (1.0 - fold_w[:, :, None]) + fold_col[None, None, :] * fold_w[:, :, None]

        lash_arc = sp["lash_y"] - 2.3 * ((ux / rx) ** 2 - 0.35)
        dist_lash = np.abs(uy - lash_arc)
        half_span = rx * 0.88
        t_x = ux / half_span
        in_x = np.abs(t_x) <= 1.0
        lash_thick = np.where(in_x, 1.80 + 0.55 * np.exp(-((t_x + 0.20) / 0.5) ** 2) - 0.72 * (t_x ** 2), 0.0)
        lash_w = np.where(in_x, np.clip(1.0 - np.maximum(0.0, dist_lash - lash_thick * 0.45) / 1.25, 0.0, 1.0), 0.0)
        if sp["wing_left"]:
            wing = np.exp(-(((ux + rx * 0.86) / 2.2) ** 2 + ((uy - (lash_arc - 1.2)) / 1.2) ** 2)) * 0.72
        else:
            wing = np.exp(-(((ux - rx * 0.82) / 1.9) ** 2 + ((uy - (lash_arc - 1.0)) / 1.2) ** 2)) * 0.65
        lash_w = np.clip(np.maximum(lash_w, wing), 0.0, 1.0)

        lash_col = np.array([78.0, 44.0, 56.0], dtype=np.float32)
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
    return {"id": part_id, "png": f"res://images/code_anim/denia_pink/{part_id}.png", "bbox": bbox_rig, "size": [x1 - x0, y1 - y0]}


def make_star4_img(size: int = 64, fill_rgba=(255, 255, 255, 255)) -> Image.Image:
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    dx = np.abs(xx - cx) / (size * 0.44)
    dy = np.abs(yy - cy) / (size * 0.48)
    cross = np.clip(1.0 - (dx ** 0.58 + dy ** 0.58), 0.0, 1.0) ** 0.90
    center_dot = np.clip(1.0 - np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (size * 0.16), 0.0, 1.0) ** 1.3
    rad = np.sqrt(((xx - cx) / (size * 0.46)) ** 2 + ((yy - cy) / (size * 0.46)) ** 2)
    glow = np.clip(1.0 - rad, 0.0, 1.0) ** 1.9 * 0.72
    arr[:, :, 0] = fill_rgba[0]
    arr[:, :, 1] = fill_rgba[1]
    arr[:, :, 2] = fill_rgba[2]
    arr[:, :, 3] = np.clip(np.maximum(np.maximum(cross, center_dot), glow), 0.0, 1.0) * fill_rgba[3]
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_bubble_img(size: int = 56) -> Image.Image:
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    r = size * 0.40
    dist = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / r
    inside = dist <= 1.0
    rim = np.exp(-((dist - 0.88) / 0.11) ** 2)
    body = np.clip(1.0 - (dist ** 2), 0.0, 1.0) * 0.18
    hdist = np.sqrt((xx - (cx - r * 0.35)) ** 2 + (yy - (cy - r * 0.35)) ** 2) / (r * 0.34)
    hi = np.clip(1.0 - hdist, 0.0, 1.0) ** 2.0 * 0.88
    arr[:, :, 0] = np.clip(175 * rim + 245 * body + 255 * hi, 0, 255)
    arr[:, :, 1] = np.clip(235 * rim + 215 * body + 255 * hi, 0, 255)
    arr[:, :, 2] = np.clip(255 * (rim + body + hi), 0, 255)
    arr[:, :, 3] = np.where(inside, np.clip((rim * 0.85 + body + hi * 0.9) * 255, 0, 255), 0)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_orb_glow_img(size: int = 190) -> Image.Image:
    arr = np.zeros((size, size, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:size, 0:size]
    cx = cy = (size - 1) * 0.5
    rad = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) / (size * 0.48)
    fall = np.clip(1.0 - rad, 0.0, 1.0) ** 2.3
    t = np.clip(rad, 0.0, 1.0)
    arr[:, :, 0] = 240 * (1 - t) + 120 * t
    arr[:, :, 1] = 175 * (1 - t) + 210 * t
    arr[:, :, 2] = 255
    arr[:, :, 3] = np.clip(fall * 210, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def make_ground_shadow_img(w: int = 420, h: int = 108) -> Image.Image:
    arr = np.zeros((h, w, 4), dtype=np.float32)
    yy, xx = np.mgrid[0:h, 0:w]
    cx, cy = w * 0.5, h * 0.5
    r = np.sqrt(((xx - cx) / (w * 0.44)) ** 2 + ((yy - cy) / (h * 0.36)) ** 2)
    core = np.clip(1.0 - r, 0.0, 1.0) ** 1.8
    ring = np.exp(-((r - 0.86) / 0.045) ** 2) * 0.30
    arr[:, :, 0] = np.where(ring > core * 0.4, 210, 28)
    arr[:, :, 1] = np.where(ring > core * 0.4, 195, 22)
    arr[:, :, 2] = np.where(ring > core * 0.4, 245, 52)
    arr[:, :, 3] = np.clip((core * 0.46 + ring) * 255, 0, 255)
    return Image.fromarray(arr.astype(np.uint8), "RGBA")


def draw_staff_shaft_bridge(rgba: np.ndarray, yy: np.ndarray, xx: np.ndarray) -> np.ndarray:
    """Bridge continuous silver-lavender pole `(740.5, 396) -> (714.9, 520)` behind hand grip with exact 10.8px width."""
    out = rgba.copy()
    p0 = np.array([740.5, 396.0], dtype=np.float32)
    p1 = np.array([714.9, 520.0], dtype=np.float32)
    v = p1 - p0
    L = float(np.linalg.norm(v))
    u = v / L
    n = np.array([-u[1], u[0]], dtype=np.float32)

    rx = xx - p0[0]
    ry = yy - p0[1]
    along = rx * u[0] + ry * u[1]
    perp = rx * n[0] + ry * n[1]

    in_seg = (along >= 0.0) & (along <= L) & (np.abs(perp) <= 5.6) & (out[:, :, 3] < 245)
    pf = perp[in_seg] / 5.0
    is_outline = np.abs(pf) > 0.74
    shade = np.clip(1.0 - 0.25 * (pf + 0.18) ** 2, 0.56, 1.0)
    r = np.where(is_outline, 72.0, 206.0 * shade + 12.0)
    g = np.where(is_outline, 56.0, 200.0 * shade + 12.0)
    b = np.where(is_outline, 92.0, 232.0 * shade + 10.0)
    a = np.clip((5.5 - np.abs(perp[in_seg])) / 1.0, 0.0, 1.0) * 255.0
    old_a = out[in_seg, 3].astype(np.float32)
    mask_rep = a > old_a
    rows, cols = np.where(in_seg)
    rows_r, cols_r = rows[mask_rep], cols[mask_rep]
    out[rows_r, cols_r, 0] = np.clip(r[mask_rep], 0, 255).astype(np.uint8)
    out[rows_r, cols_r, 1] = np.clip(g[mask_rep], 0, 255).astype(np.uint8)
    out[rows_r, cols_r, 2] = np.clip(b[mask_rep], 0, 255).astype(np.uint8)
    out[rows_r, cols_r, 3] = np.clip(a[mask_rep], 0, 255).astype(np.uint8)
    return out


def main() -> None:
    OUT_TEX_DIR.mkdir(parents=True, exist_ok=True)
    for old_png in OUT_TEX_DIR.glob("*.png"):
        old_png.unlink()

    print(f"1. Loading master_v8_hd2x plate ({OVERSAMPLE}x HD, gentle curved-lid expression + closer eyes + 3/4 right-facing armed idle) and computing defringed matte...")
    m_rgb = load_rgb("master_v8_hd2x")
    H, W = m_rgb.shape[:2]
    grid_y, grid_x = np.mgrid[0:H, 0:W]
    yy = (grid_y.astype(np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    xx = (grid_x.astype(np.float32) + 0.5) / float(OVERSAMPLE) - 0.5

    # Internal background slate pockets (orb crescent, bow gaps, shaft-to-skirt, left hair locks/cuff/cape)
    hole_seeds = [
        (756, 130), (795, 165), (746, 305), (758, 372), (782, 415),
        (768, 520), (775, 650), (698, 415), (672, 495), (680, 625),
        (655, 765), (690, 690), (350, 745), (280, 655), (250, 770),
        (295, 550), (375, 290), (455, 920), (445, 1020), (545, 295),
        (715, 260), (710, 385), (744, 655),
        (336, 315), (342, 314), (336, 326), (328, 345), (316, 342), (292, 378), (272, 422), (392, 435),
    ]
    m_rgba = compute_plate_rgba(m_rgb, hole_seeds, thresh=21.0)
    parts_meta: dict[str, dict] = {}

    # ------------------------------------------------------------------
    # PART 1: EXTENDED FORWARD ARM (ArmL), FRONT HAND GRIP (HandL), & RELAXED ARM (ArmR)
    # ------------------------------------------------------------------
    arm_l_poly = poly_mask((H, W), [
        (540, 326), (595, 326), (620, 392), (726, 405), (735, 445),
        (724, 488), (694, 524), (636, 512), (576, 468), (566, 408), (540, 360)
    ])
    # Extend red glove palm softly only along palm-to-pole edge (xx <= 736) so nothing sticks right past shaft!
    is_red_palm = (m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float) > 25.0) & (m_rgb[:, :, 0] > 95)
    arm_l_raw = keep_largest((m_rgba[:, :, 3] > 20) & arm_l_poly, min_area=350)
    arm_l_canvas = m_rgba.copy()
    arm_l_palm_fill = poly_mask((H, W), [(720, 420), (736, 420), (734, 466), (720, 466)]) & (~arm_l_raw)
    voronoi_fill(arm_l_canvas, arm_l_raw & is_red_palm, arm_l_palm_fill)
    arm_l_fg = arm_l_raw | arm_l_palm_fill
    top_al_fade = np.clip((yy - 324.0) / 8.0, 0.0, 1.0)
    arm_l_rgba = arm_l_canvas.copy()
    arm_l_rgba[:, :, 3] = np.minimum(arm_l_rgba[:, :, 3], (smooth_mask(arm_l_fg, 1, 0.65) * top_al_fade * 255).astype(np.uint8))
    parts_meta["arm_l"] = crop_save("arm_l", arm_l_rgba)

    # Fingers + thumb wrapping IN FRONT of silver staff pole ONLY (crimson glove + attached dark outline — 0 ribbon/shaft chunks!)
    hand_fingers_poly = poly_mask((H, W), [
        (720, 418), (768, 418), (768, 470), (718, 470)
    ])
    crimson_f = (m_rgba[:, :, 3] > 20) & hand_fingers_poly & is_red_palm
    crimson_outline = dilate_mask(crimson_f, 2) & hand_fingers_poly & (m_rgb[:, :, 0] < 135) & (m_rgb[:, :, 2] < 130)
    fingers_fg = keep_components(crimson_f | crimson_outline, min_area=40)
    fingers_rgba = m_rgba.copy()
    fingers_rgba[:, :, 3] = np.minimum(fingers_rgba[:, :, 3], (smooth_mask(fingers_fg, 1, 0.50) * 255).astype(np.uint8))
    parts_meta["hand_l_fingers"] = crop_save("hand_l_fingers", fingers_rgba)

    # Relaxed closer arm (`arm_r`, viewer's left): tight along fur cuff `(356,314)->(328,338)->(316,372)` so 0 back-hair attaches!
    arm_r_poly = poly_mask((H, W), [
        (356, 314), (402, 326), (416, 395), (398, 456), (382, 578),
        (345, 684), (274, 684), (262, 560), (288, 440), (314, 372), (328, 338)
    ])
    is_moon_badge_r = (xx >= 325) & (xx <= 368) & (yy >= 425) & (yy <= 485)
    is_blue_curl_r = (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 18.0) & (~is_moon_badge_r) & (xx < 328) & (yy < 545)
    is_pink_hair_above_fur = (yy < 382) & (xx < 358) & (m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float) > 10.0)
    arm_r_fg = keep_largest((m_rgba[:, :, 3] > 20) & arm_r_poly & (~is_blue_curl_r) & (~is_pink_hair_above_fur), min_area=400)
    top_ar_fade = np.clip((yy - 314.0) / 8.0, 0.0, 1.0)
    arm_r_rgba = m_rgba.copy()
    arm_r_rgba[:, :, 3] = np.minimum(arm_r_rgba[:, :, 3], (smooth_mask(arm_r_fg, 1, 0.65) * top_ar_fade * 255).astype(np.uint8))
    parts_meta["arm_r"] = crop_save("arm_r", arm_r_rgba)

    # ------------------------------------------------------------------
    # PART 2: STAFF_ORB, STAFF_RIBBON, STAFF_BODY (Held by HandL!)
    # ------------------------------------------------------------------
    orb_cx, orb_cy = 768.0, 224.0
    orb_dist = np.sqrt(((xx - orb_cx) / 40.5) ** 2 + ((yy - orb_cy) / 40.5) ** 2)
    is_orb_horn_tip = (yy < 197.0) & (m_rgb[:, :, 0] < 185) & (m_rgb[:, :, 2] < 220)
    orb_fg = keep_largest((m_rgba[:, :, 3] > 20) & (orb_dist <= 1.0) & (~is_orb_horn_tip), min_area=1000)
    orb_soft = smooth_mask(orb_fg, dilate_px=0, blur_sigma=0.75) * np.clip((1.02 - orb_dist) / 0.11, 0.0, 1.0)
    orb_rgba = m_rgba.copy()
    orb_rgba[:, :, 3] = np.minimum(orb_rgba[:, :, 3], (orb_soft * 255).astype(np.uint8))
    parts_meta["staff_orb"] = crop_save("staff_orb", orb_rgba)

    # Staff Bow & Twin Long Ribbons (Bow knot ~(762, 338), hanging cleanly y=312..798)
    rib_poly = poly_mask((H, W), [
        (698, 312), (832, 312), (848, 800), (735, 800), (748, 398), (700, 396)
    ])
    # Exclude cool silver/white crescent hilt peeking at (726..752, 355..395) and (764..778, 305..330)
    is_hilt_silver = ((yy >= 348) & (yy <= 405) & (xx >= 722) & (xx <= 758) & (m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 2.0))
    rib_pure = keep_largest((m_rgba[:, :, 3] > 20) & rib_poly & (~is_hilt_silver) & (~fingers_fg), min_area=300)
    rib_canvas = m_rgba.copy()
    # Fill tiny ~6px fingertip nick at (754..770, 424..446) from nearest pink ribbon
    rib_nick = rib_poly & fingers_fg & (xx >= 752)
    voronoi_fill(rib_canvas, rib_pure, rib_nick)
    rib_fg = rib_pure | rib_nick
    rib_rgba = rib_canvas.copy()
    rib_rgba[:, :, 3] = np.minimum(rib_rgba[:, :, 3], (smooth_mask(rib_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["staff_ribbon"] = crop_save("staff_ribbon", rib_rgba)

    # Staff Body (Crescent Moon + Spearhead + Continuous Silver Pole + Crystal Tail)
    staff_top_poly = poly_mask((H, W), [
        (760, 46), (822, 46), (885, 165), (868, 345), (750, 405),
        (718, 418), (696, 365), (696, 130)
    ])
    staff_pole_poly = poly_mask((H, W), [
        (722, 404), (754, 404), (648, 970), (636, 1096), (602, 1096),
        (606, 960), (710, 465)
    ])
    # Mask top strictly excl. bow, and mask lower pole strictly excl. red hand / cape tails / dress hems
    is_warm_cape_near_pole = (yy >= 720) & (yy <= 945) & (m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float) > 16.0)
    top_fg = keep_components((m_rgba[:, :, 3] > 20) & staff_top_poly & (~rib_fg), min_area=60)
    pole_fg = keep_components((m_rgba[:, :, 3] > 20) & staff_pole_poly & (~fingers_fg) & (~arm_l_fg) & (~is_warm_cape_near_pole) & (~rib_fg), min_area=40)
    staff_mask = top_fg | pole_fg
    staff_body_rgba = m_rgba.copy()
    staff_body_rgba[:, :, 3] = np.minimum(staff_body_rgba[:, :, 3], (smooth_mask(staff_mask, 1, 0.65) * 255).astype(np.uint8))
    # Darken crescent socket behind hovering orb
    socket = (orb_dist < 0.84) & (staff_body_rgba[:, :, 3] > 20)
    t_s = np.clip((0.84 - orb_dist[socket]) / 0.16, 0.0, 1.0)
    orig_s = staff_body_rgba[socket, :3].astype(np.float32)
    dark_sock = np.array([28.0, 22.0, 52.0], dtype=np.float32)
    staff_body_rgba[socket, :3] = np.clip(orig_s * (1 - t_s[:, None]) + dark_sock[None, :] * t_s[:, None], 0, 255).astype(np.uint8)
    staff_body_rgba[socket, 3] = np.clip(staff_body_rgba[socket, 3].astype(np.float32) * (1 - 0.18 * t_s), 0, 255).astype(np.uint8)
    # Seamless cylinder behind gripping fingers & bow knot
    staff_body_rgba = draw_staff_shaft_bridge(staff_body_rgba, yy, xx)
    parts_meta["staff_body"] = crop_save("staff_body", staff_body_rgba)

    # ------------------------------------------------------------------
    # PART 3: HEAD_MAIN, AHOGE, EYES_CLOSED (3/4 right-turned head!)
    # ------------------------------------------------------------------
    head_poly = poly_mask((H, W), [
        (430, 50), (545, 50), (582, 130), (568, 228), (545, 258),
        (542, 328), (512, 328), (508, 250), (482, 260), (452, 252),
        (456, 356), (414, 356), (398, 268), (370, 210), (380, 120)
    ])
    m_gb = m_rgb[:, :, 1].astype(np.float32) - m_rgb[:, :, 2].astype(np.float32)
    is_center_neck_chest = (yy > 250) & (xx >= 452) & (xx <= 512)
    is_outer_sh_skin = (yy > 260) & ((xx < 408) | (xx > 544))
    is_cyan_or_gold_head = (yy > 266) & ((m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float) > 25.0) | (m_gb > 12.0))
    is_choker_band = (yy > 252) & (xx >= 446) & (xx <= 512) & (m_rgb[:, :, 0] < 130) & (m_rgb[:, :, 1] < 130)
    is_strap_under_curls = (yy > 286) & ((xx <= 426) | (xx >= 522)) & (m_rgb[:, :, 0] < 115) & ((m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float)) < 25.0)
    head_full = keep_largest(
        (m_rgba[:, :, 3] > 20) & head_poly & (~is_center_neck_chest) & (~is_outer_sh_skin) & (~is_cyan_or_gold_head) & (~is_choker_band) & (~is_strap_under_curls),
        min_area=500,
    )

    # Top cherry-pink ahoge (left of white two-petal ribbon bun!)
    ahoge_mask = keep_largest(head_full & (yy <= 106) & (xx >= 428) & (xx <= 478), min_area=20)
    ahoge_rgba = m_rgba.copy()
    ahoge_rgba[:, :, 3] = np.minimum(ahoge_rgba[:, :, 3], (smooth_mask(ahoge_mask, 1, 0.65) * np.clip((106.0 - yy) / 8.0, 0.0, 1.0) * 255).astype(np.uint8))
    parts_meta["ahoge"] = crop_save("ahoge", ahoge_rgba)

    head_mask = keep_largest(head_full & (~(ahoge_mask & (yy < 98))), min_area=500)
    head_rgba = m_rgba.copy()
    head_rgba[:, :, 3] = np.minimum(head_rgba[:, :, 3], (smooth_mask(head_mask, 1, 0.70) * 255).astype(np.uint8))
    parts_meta["head_main"] = crop_save("head_main", head_rgba)

    parts_meta["eyes_closed"] = crop_save("eyes_closed", synthesize_blink_rgba(m_rgba, yy, xx))

    # ------------------------------------------------------------------
    # PART 4: HAIR_BACK (Voronoi seamless tucks behind sleeves & center crown)
    # ------------------------------------------------------------------
    hb_canvas = m_rgba.copy()
    ky = np.array([150.0, 215.0, 265.0, 330.0, 440.0])
    kr = np.array([235.0, 175.0, 110.0, 72.0, 54.0])
    kg = np.array([186.0, 146.0, 118.0, 94.0, 80.0])
    kb = np.array([205.0, 194.0, 182.0, 172.0, 154.0])
    y0_hb, y1_hb = 150 * OVERSAMPLE, 440 * OVERSAMPLE
    x0_hb, x1_hb = 395 * OVERSAMPLE, 548 * OVERSAMPLE
    y_vec = (np.arange(y0_hb, y1_hb, dtype=np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    g_col = np.stack([np.interp(y_vec, ky, kr), np.interp(y_vec, ky, kg), np.interp(y_vec, ky, kb)], axis=1)
    y_w = np.clip((y_vec - 150.0) / 20.0, 0.0, 1.0)[:, None, None]
    x_arr = (np.arange(x0_hb, x1_hb, dtype=np.float32) + 0.5) / float(OVERSAMPLE) - 0.5
    x_w = np.minimum(np.clip((x_arr - 395.0) / 18.0, 0.0, 1.0), np.clip((548.0 - x_arr) / 18.0, 0.0, 1.0))[None, :, None]
    bw = y_w * x_w
    patch_hb = hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, :3].astype(np.float32)
    hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, :3] = np.clip(patch_hb * (1.0 - bw) + g_col[:, None, :] * bw, 0, 255).astype(np.uint8)
    hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, 3] = np.maximum(hb_canvas[y0_hb:y1_hb, x0_hb:x1_hb, 3], (bw[:, :, 0] * 255).astype(np.uint8))

    hb_poly = poly_mask((H, W), [
        (372, 110), (558, 110), (602, 235), (654, 415), (642, 608),
        (582, 610), (558, 505), (544, 425), (395, 425), (374, 520),
        (320, 615), (218, 615), (212, 435), (320, 240)
    ])
    # Exclude dilated fur/sleeve outline from hb_pure so dark cuff borders never leak onto hair_back!
    arm_excl_pad = dilate_mask(arm_r_fg | arm_l_fg, 3)
    hb_pure = (m_rgba[:, :, 3] > 20) & hb_poly & (~arm_excl_pad)
    near_hb = dilate_mask(hb_pure, 21) & arm_excl_pad & hb_poly & (yy >= 312)
    voronoi_fill(hb_canvas, hb_pure, near_hb, erode_px=4)
    hb_mask = keep_components((hb_canvas[:, :, 3] > 20) & hb_poly & ((~arm_excl_pad) | near_hb), min_area=120)
    hb_rgba = hb_canvas.copy()
    hb_rgba[:, :, 3] = np.minimum(hb_rgba[:, :, 3], (smooth_mask(hb_mask, 1, 0.7) * 255).astype(np.uint8))
    parts_meta["hair_back"] = crop_save("hair_back", hb_rgba)

    # ------------------------------------------------------------------
    # PART 5: TORSO (Clean 2D Telea inpaint under curls & ArmL; zero plushie/shoulder cut seams!)
    # ------------------------------------------------------------------
    torso_poly = poly_mask((H, W), [
        (444, 246), (512, 246), (536, 290), (568, 304), (580, 355), (566, 476),
        (478, 480), (392, 474), (396, 365), (376, 312), (404, 286)
    ])
    curls_l = head_full & poly_mask((H, W), [(412, 248), (458, 248), (458, 360), (412, 360)])
    curls_r = head_full & poly_mask((H, W), [(508, 238), (542, 238), (542, 330), (508, 330)])
    arm_l_on_bodice = arm_l_fg & poly_mask((H, W), [(535, 345), (566, 345), (566, 474), (535, 474)])
    plush_on_torso = poly_mask((H, W), [(398, 444), (464, 444), (464, 480), (398, 480)])
    # Pure visible torso pixels (excluding curls, arm_l overlap, and plushie overlap)
    torso_pure = (m_rgba[:, :, 3] > 20) & torso_poly & (~curls_l) & (~curls_r) & (~arm_l_on_bodice) & (~plush_on_torso)
    torso_patch_holes = torso_poly & (curls_l | curls_r | arm_l_on_bodice | plush_on_torso)
    # Seed temporary canvas cleanly via Voronoi before smooth Telea blend so 0 external dark/slate background leaks!
    torso_canvas = m_rgba.copy()
    voronoi_fill(torso_canvas, torso_pure, ~torso_pure, erode_px=1)
    blended_torso = inpaint_rgb_mask(torso_canvas[:, :, :3], torso_patch_holes, radius=5)
    torso_canvas[:, :, :3] = blended_torso
    torso_canvas[torso_pure, :3] = m_rgba[torso_pure, :3]
    torso_canvas[torso_patch_holes, 3] = 255
    torso_fg = keep_largest(((m_rgba[:, :, 3] > 20) | torso_patch_holes) & torso_poly, min_area=400)
    bot_t_fade = np.clip((476.0 - yy) / 14.0, 0.0, 1.0)
    torso_rgba = torso_canvas.copy()
    torso_rgba[:, :, 3] = np.minimum(torso_rgba[:, :, 3], (smooth_mask(torso_fg, 1, 0.65) * bot_t_fade * 255).astype(np.uint8))
    parts_meta["torso"] = crop_save("torso", torso_rgba)

    # ------------------------------------------------------------------
    # PART 6: SKIRT_FRONT (Strict thigh-skin exclusion up to x=562 so 0% leg spike/V-notch!)
    # ------------------------------------------------------------------
    skirt_poly = poly_mask((H, W), [
        (388, 425), (568, 428), (682, 625), (674, 718), (620, 912),
        (518, 865), (506, 725), (385, 725), (336, 940), (268, 835),
        (274, 710), (345, 560)
    ])
    is_skin_leg_s = (yy > 698) & (xx >= 384) & (xx <= 562) & (m_rgb[:, :, 0] > 175) & (m_rgb[:, :, 1] > 130) & ((m_rgb[:, :, 0].astype(float) - m_rgb[:, :, 2].astype(float)) > 8.0)
    is_left_cape = (yy >= 712) & (xx <= 300) & (m_rgb[:, :, 0] > 185) & (m_rgb[:, :, 0].astype(float) > m_rgb[:, :, 2].astype(float) + 6)
    is_right_cape = (yy >= 710) & (xx >= 612) & (m_rgb[:, :, 0] > 185) & (m_rgb[:, :, 0].astype(float) > m_rgb[:, :, 2].astype(float) + 6)
    skirt_raw = keep_largest((m_rgba[:, :, 3] > 20) & skirt_poly & (~is_skin_leg_s) & (~is_left_cape) & (~is_right_cape) & (~arm_r_fg) & (~arm_l_fg) & (~pole_fg), min_area=500)
    skirt_canvas = m_rgba.copy()
    skirt_pole_gap = skirt_poly & pole_fg & (yy >= 655) & (yy <= 718) & (xx <= 678)
    voronoi_fill(skirt_canvas, skirt_raw & (yy >= 640) & (yy <= 725), skirt_pole_gap, erode_px=1)
    skirt_fg = skirt_raw | skirt_pole_gap
    is_plush = (xx >= 398) & (xx <= 466) & (yy >= 445) & (yy <= 544)
    top_s_fade = np.where(is_plush, 1.0, np.clip((yy - 436.0) / 14.0, 0.0, 1.0))
    skirt_rgba = skirt_canvas.copy()
    skirt_rgba[:, :, 3] = np.minimum(skirt_rgba[:, :, 3], (smooth_mask(skirt_fg, 1, 0.7) * top_s_fade * 255).astype(np.uint8))
    parts_meta["skirt_front"] = crop_save("skirt_front", skirt_rgba)

    # ------------------------------------------------------------------
    # PART 7 & 8: CAPE_TAIL_L & CAPE_TAIL_R (Clean Voronoi+Telea bridge behind held pole!)
    # ------------------------------------------------------------------
    is_pink_cape = (m_rgb[:, :, 0] > 182) & (m_rgb[:, :, 0].astype(float) > m_rgb[:, :, 2].astype(float) + 6)

    cape_l_poly = poly_mask((H, W), [(258, 705), (305, 705), (275, 815), (262, 922), (176, 918), (195, 810)])
    cape_l_fg = keep_largest((m_rgba[:, :, 3] > 20) & cape_l_poly & is_pink_cape, min_area=200)
    cape_l_rgba = m_rgba.copy()
    cape_l_rgba[:, :, 3] = np.minimum(cape_l_rgba[:, :, 3], (smooth_mask(cape_l_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["cape_tail_l"] = crop_save("cape_tail_l", cape_l_rgba)

    cape_r_poly = poly_mask((H, W), [(610, 710), (696, 710), (702, 815), (728, 955), (608, 955)])
    # Include both pink swallowtail & its adjacent dark plum ink border, excl. the staff pole & ribbon
    cape_r_pink = keep_components((m_rgba[:, :, 3] > 20) & cape_r_poly & is_pink_cape & (~pole_fg) & (~rib_fg), min_area=60)
    cape_r_edge = dilate_mask(cape_r_pink, 2) & (m_rgba[:, :, 3] > 20) & cape_r_poly & (~pole_fg) & (~rib_fg)
    cape_r_pure = cape_r_pink | cape_r_edge
    cape_r_hole = dilate_mask(cape_r_pure, 12)
    # Bridge strictly across pole strip while keeping the inner diamond cutout `(650..666, 858..884)` open!
    diamond_open = poly_mask((H, W), [(650, 868), (659, 856), (667, 870), (658, 884)])
    cape_r_bridge_band = cape_r_hole & cape_r_poly & pole_fg & (yy >= 725) & (yy <= 920) & (~diamond_open)
    cape_r_canvas = m_rgba.copy()
    voronoi_fill(cape_r_canvas, cape_r_pure, ~cape_r_pure, erode_px=1)
    cape_r_canvas[:, :, :3] = inpaint_rgb_mask(cape_r_canvas[:, :, :3], cape_r_bridge_band, radius=5)
    cape_r_canvas[cape_r_pure, :3] = m_rgba[cape_r_pure, :3]
    cape_r_fg = keep_largest(cape_r_pure | cape_r_bridge_band, min_area=250)
    cape_r_rgba = cape_r_canvas.copy()
    cape_r_rgba[:, :, 3] = np.minimum(np.where(cape_r_bridge_band, 255, cape_r_rgba[:, :, 3]), (smooth_mask(cape_r_fg, 1, 0.65) * 255).astype(np.uint8))
    parts_meta["cape_tail_r"] = crop_save("cape_tail_r", cape_r_rgba)

    # ------------------------------------------------------------------
    # PART 9: LEGS_BASE (Full thigh & calf bounds up to x=568; 0% knee clip / V-notch!)
    # ------------------------------------------------------------------
    legs_poly = poly_mask((H, W), [
        (385, 682), (568, 682), (568, 765), (538, 865), (542, 995),
        (560, 1178), (338, 1178), (344, 965), (402, 855), (385, 745)
    ])
    not_skirt_bg = ~((yy < 965) & (yy > 700) & ((m_rgb[:, :, 2].astype(float) - m_rgb[:, :, 0].astype(float)) > 4.0))
    legs_fg = keep_largest((m_rgba[:, :, 3] > 20) & legs_poly & not_skirt_bg & (~cape_l_fg) & (~cape_r_fg), min_area=500)
    legs_rgba = m_rgba.copy()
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
            "png": f"res://images/code_anim/denia_pink/{pid}.png",
            "bbox": [-bw * 0.5, -bh * 0.5, bw, bh],
            "size": [vw, vh],
        }

    save_vfx("ground_shadow", make_ground_shadow_img(420 * OVERSAMPLE, 108 * OVERSAMPLE))
    save_vfx("vfx_orb_glow", make_orb_glow_img(190 * OVERSAMPLE))
    save_vfx("vfx_spark_star", make_star4_img(64 * OVERSAMPLE))
    save_vfx("vfx_bubble", make_bubble_img(56 * OVERSAMPLE))

    # ------------------------------------------------------------------
    # RIG MANIFEST (34 Bone2Ds: StaffRoot attached directly to HandL grip!)
    # ------------------------------------------------------------------
    spec = {
        "layout_height": DESIGN_HEIGHT,
        "oversample": float(OVERSAMPLE),
        "origin_px": [ORIGIN_X, ORIGIN_Y],
        "bones": [
            {"name": "Root", "parent": None, "pos": [0.0, 0.0], "len": 60.0, "rot_deg": 0.0},
            {"name": "LegsBase", "parent": "Root", "pos": [0.0, 0.0], "len": 460.0, "rot_deg": 0.0},
            {"name": "Hip", "parent": "Root", "pos": [0.0, -560.0], "len": 65.0, "rot_deg": 0.0},
            {"name": "ThighL", "parent": "Hip", "pos": [47.0, 20.0], "len": 230.0, "rot_deg": 0.0},
            {"name": "CalfL", "parent": "ThighL", "pos": [3.0, 230.0], "len": 230.0, "rot_deg": 0.0},
            {"name": "FootL", "parent": "CalfL", "pos": [14.0, 230.0], "len": 58.0, "rot_deg": 0.0},
            {"name": "ThighR", "parent": "Hip", "pos": [-33.0, 20.0], "len": 225.0, "rot_deg": 0.0},
            {"name": "CalfR", "parent": "ThighR", "pos": [-23.0, 225.0], "len": 205.0, "rot_deg": 0.0},
            {"name": "FootR", "parent": "CalfR", "pos": [4.0, 205.0], "len": 56.0, "rot_deg": 0.0},
            {"name": "SkirtFront", "parent": "Hip", "pos": [0.0, -35.0], "len": 220.0, "rot_deg": 0.0},
            {"name": "CapeBackL1", "parent": "Hip", "pos": [-178.0, 105.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "CapeBackL2", "parent": "CapeBackL1", "pos": [-62.0, 105.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "CapeBackR1", "parent": "Hip", "pos": [167.0, 95.0], "len": 120.0, "rot_deg": 0.0},
            {"name": "CapeBackR2", "parent": "CapeBackR1", "pos": [33.0, 115.0], "len": 115.0, "rot_deg": 0.0},
            {"name": "Spine", "parent": "Hip", "pos": [16.0, -65.0], "len": 110.0, "rot_deg": 0.0},
            {"name": "Chest", "parent": "Spine", "pos": [6.0, -110.0], "len": 110.0, "rot_deg": 0.0},
            {"name": "ChestBreathing", "parent": "Chest", "pos": [0.0, 0.0], "len": 90.0, "rot_deg": 0.0},
            {"name": "ShoulderL", "parent": "Chest", "pos": [76.0, -96.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "ArmL", "parent": "ShoulderL", "pos": [0.0, 0.0], "len": 165.0, "rot_deg": 0.0},
            {"name": "HandL", "parent": "ArmL", "pos": [168.0, 90.0], "len": 42.0, "rot_deg": 0.0},
            {"name": "StaffRoot", "parent": "HandL", "pos": [0.0, 0.0], "len": 320.0, "rot_deg": 0.0},
            {"name": "StaffOrbFloat", "parent": "StaffRoot", "pos": [34.0, -210.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "StaffRibbon1", "parent": "StaffRoot", "pos": [28.0, -96.0], "len": 215.0, "rot_deg": 0.0},
            {"name": "StaffRibbon2", "parent": "StaffRibbon1", "pos": [23.0, 217.0], "len": 225.0, "rot_deg": 0.0},
            {"name": "ShoulderR", "parent": "Chest", "pos": [-102.0, -98.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "ArmR", "parent": "ShoulderR", "pos": [0.0, 0.0], "len": 260.0, "rot_deg": 0.0},
            {"name": "Neck", "parent": "Chest", "pos": [-14.0, -150.0], "len": 40.0, "rot_deg": 0.0},
            {"name": "Head", "parent": "Neck", "pos": [-2.0, -40.0], "len": 150.0, "rot_deg": 0.0},
            {"name": "Ahoge", "parent": "Head", "pos": [-18.0, -154.0], "len": 45.0, "rot_deg": 0.0},
            {"name": "HairBack1", "parent": "Head", "pos": [-82.0, -95.0], "len": 170.0, "rot_deg": 0.0},
            {"name": "HairBack2", "parent": "HairBack1", "pos": [-77.0, 170.0], "len": 165.0, "rot_deg": 0.0},
            {"name": "HairBack3", "parent": "HairBack2", "pos": [-37.0, 165.0], "len": 125.0, "rot_deg": 0.0},
            {"name": "HairBackR1", "parent": "Head", "pos": [58.0, -85.0], "len": 160.0, "rot_deg": 0.0},
            {"name": "HairBackR2", "parent": "HairBackR1", "pos": [48.0, 160.0], "len": 135.0, "rot_deg": 0.0},
        ],
        "layers": [
            {"id": "ground_shadow", "bone": "Root", "kind": "sprite", "part": "ground_shadow"},
            {"id": "cape_tail_l", "bone": "CapeBackL1", "kind": "mesh", "part": "cape_tail_l",
             "chain": ["Root/Hip/CapeBackL1", "Root/Hip/CapeBackL1/CapeBackL2"],
             "chain_y": [-470.0, -365.0, -250.0]},
            {"id": "cape_tail_r", "bone": "CapeBackR1", "kind": "mesh", "part": "cape_tail_r",
             "chain": ["Root/Hip/CapeBackR1", "Root/Hip/CapeBackR1/CapeBackR2"],
             "chain_y": [-465.0, -350.0, -220.0]},
            {"id": "hair_back", "bone": "HairBack1", "kind": "dual_hair_mesh", "part": "hair_back",
             "left_chain": ["Head/HairBack1", "Head/HairBack1/HairBack2", "Head/HairBack1/HairBack2/HairBack3"],
             "right_chain": ["Head/HairBackR1", "Head/HairBackR1/HairBackR2"],
             "chain_y": [-1020.0, -850.0, -685.0, -560.0],
             "split_x": 0.0},
            {"id": "legs_base", "bone": "LegsBase", "kind": "sprite", "part": "legs_base"},
            {"id": "torso", "bone": "ChestBreathing", "kind": "sprite", "part": "torso"},
            {"id": "skirt_front", "bone": "SkirtFront", "kind": "sprite", "part": "skirt_front"},
            {"id": "arm_r", "bone": "ArmR", "kind": "sprite", "part": "arm_r"},
            {"id": "arm_l", "bone": "ArmL", "kind": "sprite", "part": "arm_l"},
            {"id": "staff_body", "bone": "StaffRoot", "kind": "sprite", "part": "staff_body"},
            {"id": "staff_orb", "bone": "StaffOrbFloat", "kind": "sprite", "part": "staff_orb"},
            {"id": "staff_ribbon", "bone": "StaffRibbon1", "kind": "mesh", "part": "staff_ribbon",
             "chain": ["StaffRoot/StaffRibbon1", "StaffRoot/StaffRibbon1/StaffRibbon2"],
             "chain_y": [-837.0, -620.0, -377.0]},
            {"id": "hand_l_fingers", "bone": "HandL", "kind": "sprite", "part": "hand_l_fingers"},
            {"id": "head_main", "bone": "Head", "kind": "sprite", "part": "head_main"},
            {"id": "eyes_closed", "bone": "Head", "kind": "sprite", "part": "eyes_closed", "visible": False},
            {"id": "ahoge", "bone": "Ahoge", "kind": "sprite", "part": "ahoge"},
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
