"""Generate 2x HD expression overlays (eyes_hurt, eyes_low, eyes_focus) and
high-craft combat VFX textures (vfx_attack_slash, vfx_cast_ring) for Pink Denia.

Updates `pink_rig_spec.json` cleanly while preserving all 19 existing parts/bones.
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

TOOLS_DIR = Path(__file__).resolve().parent
SPEC_PATH = TOOLS_DIR / "pink_rig_spec.json"
OUT_TEX_DIR = TOOLS_DIR.parents[2] / "images" / "code_anim" / "denia_pink"
PREVIEW_DIR = Path(r"E:\STS2_mod\.cache\rig_preview")

OVERSAMPLE = 2.0


def load_head_and_bang_mask():
    head_rgba = np.array(Image.open(OUT_TEX_DIR / "head_main.png").convert("RGBA"))
    ec_rgba = np.array(Image.open(OUT_TEX_DIR / "eyes_closed.png").convert("RGBA"))
    with SPEC_PATH.open("r", encoding="utf-8") as f:
        spec = json.load(f)

    hb = spec["parts"]["head_main"]["bbox"]   # [-108, -1135, 229, 327]
    eb = spec["parts"]["eyes_closed"]["bbox"] # [-41, -1001, 117, 61]
    dx = int(round((eb[0] - hb[0]) * OVERSAMPLE))  # 134
    dy = int(round((eb[1] - hb[1]) * OVERSAMPLE))  # 268
    return head_rgba, ec_rgba, spec, dx, dy


def build_bang_occlusion_mask(head_rgba: np.ndarray) -> np.ndarray:
    """Detect cherry-pink hair strands (bangs & side locks) + dark brow/lash border pixels we should NOT paint over when bangs drape in front of eyes."""
    rgb = head_rgba[:, :, :3].astype(np.float32)
    r, g, b = rgb[:, :, 0], rgb[:, :, 1], rgb[:, :, 2]
    alpha = head_rgba[:, :, 3] > 20
    # Skin is warm peachy: r=220..255, g=170..235, b=165..220 with r-g around 15..55 and b <= g+8
    # Cherry-pink hair has cool rose/lavender hue: b typically >= g - 6, saturation (r - g) moderate/high OR outlined in deep plum above eye socket
    is_pink_hair = alpha & (
        ((r > 185) & (r < 252) & (b >= g - 4.0) & ((r - g) > 16.0))
        | ((r < 170) & (b > g + 8.0) & (r > 105))  # lavender hair underside shadows
    )
    # Remove any false positives inside sclera/iris/blush center by preserving explicit eye/cheek clear zones later
    return is_pink_hair


def smooth_alpha(mask: np.ndarray, blur_sigma: float = 0.9) -> np.ndarray:
    m = mask.astype(np.float32)
    m = cv2.GaussianBlur(m, (0, 0), sigmaX=blur_sigma, sigmaY=blur_sigma)
    return np.clip(m, 0.0, 1.0)


def sample_skin_base(head_rgba: np.ndarray, uy_norm: np.ndarray) -> np.ndarray:
    """Seamless warm peach -> rosy cheek gradient matching head_main.png skin."""
    top_skin = np.array([252.0, 221.0, 209.0], dtype=np.float32)
    mid_skin = np.array([250.0, 211.0, 199.0], dtype=np.float32)
    bot_blush = np.array([247.0, 198.0, 189.0], dtype=np.float32)
    t = np.clip(uy_norm, 0.0, 1.0)[..., None]
    upper = top_skin * (1.0 - t * 2.0) + mid_skin * (t * 2.0)
    lower = mid_skin * (1.0 - (t - 0.5) * 2.0) + bot_blush * ((t - 0.5) * 2.0)
    return np.where(t < 0.5, upper, lower)


def draw_stroke_aa(h: int, w: int, pts: np.ndarray, widths: np.ndarray, softness: float = 1.25) -> np.ndarray:
    """Signed-distance anti-aliased variable-width smooth stroke over (h, w)."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    # Dense polyline distance
    d2_min = np.full((h, w), 1e9, dtype=np.float32)
    w_near = np.zeros((h, w), dtype=np.float32)
    for i in range(len(pts) - 1):
        p0 = pts[i]
        p1 = pts[i + 1]
        v = p1 - p0
        l2 = float(np.dot(v, v)) + 1e-6
        proj = np.clip(((xx - p0[0]) * v[0] + (yy - p0[1]) * v[1]) / l2, 0.0, 1.0)
        qx = p0[0] + proj * v[0]
        qy = p0[1] + proj * v[1]
        d2 = (xx - qx) ** 2 + (yy - qy) ** 2
        wi = widths[i] * (1.0 - proj) + widths[i + 1] * proj
        better = d2 < d2_min
        d2_min = np.where(better, d2, d2_min)
        w_near = np.where(better, wi, w_near)
    dist = np.sqrt(d2_min)
    return np.clip(1.0 - np.maximum(0.0, dist - w_near * 0.5) / softness, 0.0, 1.0)


def make_expression_patches(head_rgba: np.ndarray, ec_rgba: np.ndarray, dx: int, dy: int):
    h, w = head_rgba.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rgb = head_rgba[:, :, :3].astype(np.float32)
    head_alpha = head_rgba[:, :, 3].astype(np.float32) / 255.0

    # Derive clean bang occlusion mask ABOVE eye centers so bangs cleanly overlap eyelashes/brows!
    bang_raw = build_bang_occlusion_mask(head_rgba)
    # Exclude lower iris/cheek where pink blush/irises live
    bang_raw &= (yy < 342.0)
    # Preserve clean center of both eye sockets so skin patch covers existing iris/lash completely
    bang_raw &= ~((xx >= 158) & (xx <= 242) & (yy >= 312))
    bang_raw &= ~((xx >= 274) & (xx <= 332) & (yy >= 294))
    # Keep actual thick dark pink hair outlines near forehead/bang tips
    lum = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    bang_outline = (head_alpha > 0.5) & (yy < 328.0) & (lum < 145.0) & (
        ((xx >= 170) & (xx <= 214) & (yy < 316))
        | ((xx >= 216) & (xx <= 278) & (yy < 332))
        | ((xx >= 278) & (xx <= 318) & (yy < 298))
        | ((xx >= 324) & (xx <= 368) & (yy < 322))
    )
    bang_occ = cv2.GaussianBlur((bang_raw | bang_outline).astype(np.float32), (0, 0), 0.45)

    # Also build existing eyes_closed mask in head coordinates to align cleanly!
    ec_mask = np.zeros((h, w), dtype=np.float32)
    ec_mask[dy:dy + ec_rgba.shape[0], dx:dx + ec_rgba.shape[1]] = ec_rgba[:, :, 3] / 255.0

    # Exact eye socket coordinates measured on inspect_head_face_grid.png (458x654):
    # Left eye center ~(202, 338), rx=49, ry=32
    # Right eye center ~(305, 319), rx=38, ry=30
    # Mouth center ~(274, 396), rx=26, ry=16
    lash_dark = np.array([72.0, 38.0, 54.0], dtype=np.float32)
    brow_col = np.array([154.0, 96.0, 108.0], dtype=np.float32)
    lid_shadow = np.array([216.0, 162.0, 160.0], dtype=np.float32)
    mouth_inner = np.array([152.0, 78.0, 90.0], dtype=np.float32)
    mouth_tongue = np.array([224.0, 132.0, 138.0], dtype=np.float32)

    def eye_socket_patch(cx, cy, rx, ry, tilt_deg):
        ang = np.deg2rad(tilt_deg)
        tx = (xx - cx) * np.cos(ang) + (yy - cy) * np.sin(ang)
        ty = -(xx - cx) * np.sin(ang) + (yy - cy) * np.cos(ang)
        rad = np.sqrt((tx / rx) ** 2 + (ty / ry) ** 2)
        mask = np.clip((1.03 - rad) / 0.13, 0.0, 1.0)
        return tx, ty, mask

    # ------------------------------------------------------------------
    # 1. FACE_HURT: Wincing > < eyes + furrowed brows + tense gasp mouth
    # ------------------------------------------------------------------
    hurt_rgba = np.zeros((h, w, 4), dtype=np.float32)
    hurt_rgb = rgb.copy()
    hurt_mask = np.zeros((h, w), dtype=np.float32)

    for (cx, cy, rx, ry, tilt, is_left) in [
        (202.0, 336.0, 58.0, 36.0, -3.0, True),
        (307.0, 319.0, 50.0, 35.0, +4.0, False),
    ]:
        tx, ty, emask = eye_socket_patch(cx, cy, rx, ry, tilt)
        uv_y = (ty + ry) / (2.0 * ry)
        skin = sample_skin_base(head_rgba, uv_y)
        # Subtle eye-squeeze crease shadow & bright lower cheek puff
        crease = np.exp(-((ty + 3.0) / 8.0) ** 2) * np.clip(1.0 - (tx / (rx * 0.85)) ** 2, 0.0, 1.0) * 0.24
        skin = skin * (1.0 - crease[..., None]) + lid_shadow * crease[..., None]

        # Build > (left) or < (right) chevron wince curve inside socket
        ts = np.linspace(0.0, 1.0, 33)
        if is_left:
            # Apex points right (nose bridge, x~232, y~339), arms sweep back left-up & left-down
            pts_up = np.column_stack([230.0 - 52.0 * ts, 337.0 - 14.0 * (ts ** 0.85)])
            pts_dn = np.column_stack([230.0 - 44.0 * ts, 338.0 + 14.5 * (ts ** 0.85)])
            w_up = 4.6 - 2.2 * np.abs(ts - 0.35)
            w_dn = 4.0 - 2.0 * np.abs(ts - 0.35)
        else:
            # Apex points left (nose bridge, x~276, y~324), arms sweep right-up & right-down
            pts_up = np.column_stack([277.0 + 44.0 * ts, 323.0 - 14.0 * (ts ** 0.85)])
            pts_dn = np.column_stack([277.0 + 38.0 * ts, 324.0 + 13.5 * (ts ** 0.85)])
            w_up = 4.4 - 2.0 * np.abs(ts - 0.35)
            w_dn = 3.8 - 1.8 * np.abs(ts - 0.35)

        stroke = np.maximum(
            draw_stroke_aa(h, w, pts_up, w_up, 1.4),
            draw_stroke_aa(h, w, pts_dn, w_dn, 1.4),
        )
        # Furrowed inner brow above wince
        if is_left:
            b_pts = np.column_stack([168.0 + 60.0 * ts, 300.0 - 8.0 * np.sin(ts * np.pi) + 6.0 * ts])
        else:
            b_pts = np.column_stack([280.0 + 44.0 * ts, 290.0 + 6.0 * (1.0 - ts) - 6.0 * np.sin(ts * np.pi)])
        brow_w = draw_stroke_aa(h, w, b_pts, np.full_like(ts, 2.2), 1.2)

        patch_col = skin * (1.0 - stroke[..., None]) + lash_dark * stroke[..., None]
        patch_col = patch_col * (1.0 - brow_w[..., None] * 0.85) + brow_col * (brow_w[..., None] * 0.85)
        hurt_rgb = hurt_rgb * (1.0 - emask[..., None]) + patch_col * emask[..., None]
        hurt_mask = np.maximum(hurt_mask, emask)

    # Mouth region cover + tense grimace / wince (sample pale chin skin right above lip, not cheek blush!)
    mx, my = 274.0, 396.0
    m_rad = np.sqrt(((xx - mx) / 24.0) ** 2 + ((yy - my) / 14.0) ** 2)
    m_mask = np.clip((1.03 - m_rad) / 0.28, 0.0, 1.0)
    chin_skin = np.array([250.0, 222.0, 211.0], dtype=np.float32) + np.clip((yy - 390.0) / 18.0, -0.5, 0.8)[..., None] * np.array([-3.0, -6.0, -5.0], dtype=np.float32)
    m_skin = np.broadcast_to(chin_skin, (h, w, 3)).copy()
    # Small wavy tense cat/gasp mouth
    ts = np.linspace(-1.0, 1.0, 29)
    m_pts = np.column_stack([272.0 + 13.0 * ts, 396.5 - 3.2 * np.cos(ts * np.pi * 0.5) + 1.5 * np.cos(ts * np.pi * 1.5)])
    m_stroke = draw_stroke_aa(h, w, m_pts, np.full_like(ts, 2.3), 1.1)
    # Soft parted inner lip under stroke
    in_mouth = np.clip(1.0 - (((xx - 272.0) / 8.5) ** 2 + ((yy - 397.5) / 3.8) ** 2), 0.0, 1.0) ** 0.8
    m_col = m_skin * (1.0 - in_mouth[..., None] * 0.8) + mouth_tongue * (in_mouth[..., None] * 0.8)
    m_col = m_col * (1.0 - m_stroke[..., None]) + lash_dark * m_stroke[..., None]
    hurt_rgb = hurt_rgb * (1.0 - m_mask[..., None]) + m_col * m_mask[..., None]
    hurt_mask = np.maximum(hurt_mask, m_mask)

    hurt_alpha = np.clip(hurt_mask * (1.0 - bang_occ) * head_alpha, 0.0, 1.0)
    hurt_rgba[:, :, :3] = np.clip(hurt_rgb, 0, 255)
    hurt_rgba[:, :, 3] = hurt_alpha * 255.0

    # ------------------------------------------------------------------
    # 2. FACE_LOW: Subtle gentle tired/weak variation of normal expression (slight ~15% upper-lid droop + soft weak mouth)
    # ------------------------------------------------------------------
    low_rgba = np.zeros((h, w, 4), dtype=np.float32)
    low_rgb = rgb.copy()
    low_mask = np.zeros((h, w), dtype=np.float32)

    for (cx, cy, rx, ry, lid_y_drop, is_left) in [
        (202.0, 310.0, 52.0, 26.0, 328.0, True),
        (305.0, 294.0, 40.0, 24.0, 311.5, False),
    ]:
        # Cover only slight top lid & brow so full bright iris stays clear, just softened/slightly tired!
        tx, ty, emask = eye_socket_patch(cx, cy, rx, ry, -2.0 if is_left else +2.0)
        lash_curve_y = lid_y_drop - 3.2 * ((tx / rx) ** 2)
        below_lid = yy - lash_curve_y
        top_half = np.clip(1.0 - np.maximum(0.0, below_lid - 1.2) / 2.2, 0.0, 1.0)
        l_area = emask * top_half
        skin = sample_skin_base(head_rgba, np.clip((yy - 285.0) / 70.0, 0.0, 1.0))

        # Very delicate soft eyelid crease
        lid_shade = np.exp(-((yy - (lash_curve_y - 8.0)) / 4.5) ** 2) * 0.14
        skin = skin * (1.0 - lid_shade[..., None]) + lid_shadow * lid_shade[..., None]

        # Gentle slightly lowered upper eyelash line
        ts = np.linspace(-1.0, 1.0, 33)
        if is_left:
            pts = np.column_stack([200.0 + 43.0 * ts, lid_y_drop - 3.6 * (1.0 - ts ** 2) + 1.8 * ts])
            w_arr = 3.5 - 1.3 * np.abs(ts)
            b_pts = np.column_stack([168.0 + 58.0 * (ts * 0.5 + 0.5), 292.0 - 2.5 * ts - 3.0 * (1.0 - ts ** 2)])
        else:
            pts = np.column_stack([305.0 + 33.0 * ts, lid_y_drop - 3.4 * (1.0 - ts ** 2) - 1.5 * ts])
            w_arr = 3.3 - 1.2 * np.abs(ts)
            b_pts = np.column_stack([280.0 + 42.0 * (ts * 0.5 + 0.5), 278.0 + 3.0 * ts - 2.5 * (1.0 - ts ** 2)])

        lash_s = draw_stroke_aa(h, w, pts, w_arr, 1.2)
        brow_s = draw_stroke_aa(h, w, b_pts, np.full_like(ts, 1.7), 1.1)

        under_iris_shadow = np.clip(1.0 - np.abs(below_lid - 2.8) / 4.5, 0.0, 1.0) * np.clip(1.0 - (tx / (rx * 0.8)) ** 2, 0.0, 1.0) * 0.22

        patch_col = skin * (1.0 - lash_s[..., None]) + lash_dark * lash_s[..., None]
        patch_col = patch_col * (1.0 - brow_s[..., None] * 0.72) + brow_col * (brow_s[..., None] * 0.72)

        low_rgb = low_rgb * (1.0 - l_area[..., None]) + patch_col * l_area[..., None]
        low_rgb = low_rgb * (1.0 - under_iris_shadow[..., None]) + (low_rgb * 0.78) * under_iris_shadow[..., None]
        low_mask = np.maximum(low_mask, np.maximum(l_area, under_iris_shadow))

    # Subtle gentle weakened mouth (wider clean cover so head_main smile line never double-lines)
    m_rad2 = np.sqrt(((xx - 274.0) / 23.0) ** 2 + ((yy - 397.5) / 13.0) ** 2)
    m_mask2 = np.clip((1.04 - m_rad2) / 0.28, 0.0, 1.0)
    chin_skin2 = np.array([250.0, 222.0, 211.0], dtype=np.float32) + np.clip((yy - 390.0) / 18.0, -0.5, 0.8)[..., None] * np.array([-3.0, -6.0, -5.0], dtype=np.float32)
    m_skin2 = np.broadcast_to(chin_skin2, (h, w, 3)).copy()
    ts = np.linspace(-1.0, 1.0, 21)
    m_pts2 = np.column_stack([274.0 + 8.5 * ts, 397.5 + 0.5 * np.cos(ts * np.pi * 0.5)])
    ms2 = draw_stroke_aa(h, w, m_pts2, np.full_like(ts, 1.5), 1.0)
    m_col2 = m_skin2 * (1.0 - ms2[..., None]) + lash_dark * ms2[..., None]
    low_rgb = low_rgb * (1.0 - m_mask2[..., None]) + m_col2 * m_mask2[..., None]
    low_mask = np.maximum(low_mask, m_mask2)

    low_alpha = np.clip(low_mask * (1.0 - bang_occ) * head_alpha, 0.0, 1.0)
    low_rgba[:, :, :3] = np.clip(low_rgb, 0, 255)
    low_rgba[:, :, 3] = low_alpha * 255.0

    # ------------------------------------------------------------------
    # 3. EYES_FOCUS: Crisp determined angled brows & narrow top lid for Attack
    # ------------------------------------------------------------------
    foc_rgba = np.zeros((h, w, 4), dtype=np.float32)
    foc_rgb = rgb.copy()
    foc_mask = np.zeros((h, w), dtype=np.float32)
    for (cx, cy, rx, ry, lid_y_drop, is_left) in [
        (202.0, 314.0, 48.0, 20.0, 326.0, True),
        (305.0, 298.0, 37.0, 19.0, 309.0, False),
    ]:
        tx, ty, emask = eye_socket_patch(cx, cy, rx, ry, -4.0 if is_left else +4.0)
        lash_curve_y = lid_y_drop - 3.0 * ((tx / rx) ** 2) + (3.0 * tx / rx if is_left else -3.0 * tx / rx)
        top_half = np.clip(1.0 - np.maximum(0.0, (yy - lash_curve_y) - 1.2) / 2.0, 0.0, 1.0)
        f_area = emask * top_half
        skin = sample_skin_base(head_rgba, np.clip((yy - 285.0) / 60.0, 0.0, 1.0))
        ts = np.linspace(-1.0, 1.0, 31)
        if is_left:
            pts = np.column_stack([200.0 + 44.0 * ts, lid_y_drop - 2.6 * (1.0 - ts ** 2) + 3.2 * ts])
            b_pts = np.column_stack([166.0 + 62.0 * (ts * 0.5 + 0.5), 290.0 + 4.5 * (ts * 0.5 + 0.5)])
        else:
            pts = np.column_stack([305.0 + 34.0 * ts, lid_y_drop - 2.6 * (1.0 - ts ** 2) - 2.8 * ts])
            b_pts = np.column_stack([280.0 + 44.0 * (ts * 0.5 + 0.5), 283.0 - 4.5 * (ts * 0.5 + 0.5)])
        ls = draw_stroke_aa(h, w, pts, np.full_like(ts, 3.6), 1.1)
        bs = draw_stroke_aa(h, w, b_pts, np.full_like(ts, 2.3), 1.1)
        patch_col = skin * (1.0 - ls[..., None]) + lash_dark * ls[..., None]
        patch_col = patch_col * (1.0 - bs[..., None] * 0.9) + brow_col * (bs[..., None] * 0.9)
        foc_rgb = foc_rgb * (1.0 - f_area[..., None]) + patch_col * f_area[..., None]
        foc_mask = np.maximum(foc_mask, f_area)

    foc_alpha = np.clip(foc_mask * (1.0 - bang_occ) * head_alpha, 0.0, 1.0)
    foc_rgba[:, :, :3] = np.clip(foc_rgb, 0, 255)
    foc_rgba[:, :, 3] = foc_alpha * 255.0

    return hurt_rgba, low_rgba, foc_rgba


def make_attack_slash_tex(size: int = 640) -> np.ndarray:
    """High-craft tapered iridescent cherry-pink -> cyan crescent wave slash texture (additive/glow-ready)."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    cx = size * 0.40
    cy = size * 0.52
    dx = xx - cx
    dy = yy - cy
    r = np.sqrt(dx * dx + dy * dy)
    ang = np.arctan2(dy, dx)  # -pi..pi, +x right = 0, up = -pi/2, down = +pi/2

    # Sweeping crescent arc centered around -0.05 rad spanning [-1.35, +1.25] rad
    t_arc = np.clip((ang - (-1.35)) / (1.25 - (-1.35)), 0.0, 1.0)
    in_arc = (ang >= -1.40) & (ang <= 1.30)

    # Outer & inner radius vary across arc -> razor-sharp tapered crescent horns + broad sweeping center blade!
    envelope = np.maximum(0.0, np.sin(np.clip(t_arc, 0.0, 1.0) * np.pi)) ** 0.72
    r_outer = size * (0.43 + 0.025 * np.sin(t_arc * np.pi))
    thickness = size * (0.008 + 0.125 * (envelope ** 1.15))
    r_inner = r_outer - thickness

    # Main blade body + sharp hot white-pink leading crest + trailing energy ribbons
    d_outer = (r_outer - r) / (size * 0.009)
    d_inner = (r - r_inner) / (size * 0.045)
    blade = np.clip(d_outer, 0.0, 1.0) * np.clip(d_inner, 0.0, 1.0)
    blade *= np.where(in_arc, np.maximum(0.0, np.sin(np.clip((ang + 1.40) / 2.70, 0.0, 1.0) * np.pi)) ** 0.45, 0.0)

    # Crisp leading edge highlight ridge
    edge_ridge = np.exp(-((r - (r_outer - size * 0.015)) / (size * 0.011)) ** 2) * (np.maximum(0.0, np.sin(t_arc * np.pi)) ** 0.6)

    # Secondary inner harmonic wake arc + angular velocity streaks
    r_wake = r_outer - thickness * 0.62
    wake = np.exp(-((r - r_wake) / (size * 0.012)) ** 2) * (envelope ** 1.4) * 0.65
    streaks = (0.5 + 0.5 * np.sin(ang * 24.0 + r * 0.04)) * blade * 0.25

    # Sparkling motes embedded along blade wake
    rng = np.random.default_rng(2026)
    sparks = np.zeros((size, size), dtype=np.float32)
    for _ in range(36):
        a_s = rng.uniform(-1.15, 1.10)
        t_s = (a_s + 1.35) / 2.60
        env_s = np.sin(t_s * np.pi) ** 0.72
        rad_s = size * (0.43 - rng.uniform(0.01, 0.14) * env_s)
        sx = cx + np.cos(a_s) * rad_s
        sy = cy + np.sin(a_s) * rad_s
        rad_p = rng.uniform(2.5, 6.5)
        dd = np.sqrt((xx - sx) ** 2 + (yy - sy) ** 2) / rad_p
        star = np.exp(-dd * dd * 2.4)
        sparks = np.maximum(sparks, star * 0.85)

    intensity = np.clip(blade * 0.85 + edge_ridge * 1.1 + wake + streaks + sparks * 0.75, 0.0, 1.0)

    # Color ramp: magenta-violet tail -> cherry pink body -> cyan-lavender edge -> pure white crest
    col_tail = np.array([218.0, 118.0, 238.0], dtype=np.float32)
    col_mid = np.array([255.0, 168.0, 224.0], dtype=np.float32)
    col_cyan = np.array([165.0, 230.0, 255.0], dtype=np.float32)
    col_white = np.array([255.0, 250.0, 255.0], dtype=np.float32)

    radial_u = np.clip((r - r_inner) / np.maximum(thickness, 1.0), 0.0, 1.0)[..., None]
    rgb = col_tail * (1.0 - radial_u) + col_mid * radial_u
    cyan_mix = np.clip((radial_u - 0.62) / 0.38, 0.0, 1.0) * 0.55
    rgb = rgb * (1.0 - cyan_mix) + col_cyan * cyan_mix
    white_mix = np.clip(edge_ridge * 0.82 + sparks * 0.65, 0.0, 1.0)[..., None]
    rgb = rgb * (1.0 - white_mix) + col_white * white_mix

    rgba = np.zeros((size, size, 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = np.clip(intensity * 255.0, 0, 255).astype(np.uint8)
    return rgba


def make_cast_magic_ring_tex(size: int = 640) -> np.ndarray:
    """Delicate iridescent harmonic magic circle / star-prism rune ring for Cast skill animation."""
    yy, xx = np.mgrid[0:size, 0:size].astype(np.float32)
    c = (size - 1) * 0.5
    dx = xx - c
    dy = yy - c
    r = np.sqrt(dx * dx + dy * dy) / (size * 0.5)
    ang = np.arctan2(dy, dx)

    # Outer double ring + sine-modulated harmonic wave ring + inner dashed ring
    ring_outer = np.exp(-((r - 0.86) / 0.015) ** 2)
    ring_outer2 = np.exp(-((r - 0.80) / 0.008) ** 2) * 0.85
    harmonic = np.exp(-((r - (0.64 + 0.045 * np.sin(ang * 8.0))) / 0.011) ** 2) * 0.80
    dash = 0.5 + 0.5 * np.cos(ang * 24.0)
    ring_inner = np.exp(-((r - 0.48) / 0.010) ** 2) * (0.35 + 0.65 * (dash ** 2))
    center_bloom = np.exp(-(r / 0.34) ** 2) * 0.42

    # 8 cardinal/diagonal prism diamonds + ticks between outer rings
    ticks = np.exp(-((r - 0.83) / 0.032) ** 2) * (np.maximum(0.0, np.cos(ang * 8.0)) ** 18) * 0.90
    star4 = np.clip(1.0 - ((np.abs(dx) / (size * 0.45)) ** 0.58 + (np.abs(dy) / (size * 0.45)) ** 0.58), 0.0, 1.0) * 0.65

    # Small star nodes on cardinal points at r=0.86
    nodes = np.zeros_like(r)
    for k in range(8):
        ak = k * np.pi / 4.0
        nx = c + np.cos(ak) * (size * 0.5 * 0.86)
        ny = c + np.sin(ak) * (size * 0.5 * 0.86)
        nd = np.sqrt((xx - nx) ** 2 + (yy - ny) ** 2) / (size * (0.042 if k % 2 == 0 else 0.026))
        nodes = np.maximum(nodes, np.exp(-nd * nd * 2.0))

    val = np.clip(ring_outer + ring_outer2 + harmonic + ring_inner + ticks + nodes + star4 + center_bloom, 0.0, 1.0)
    # Soft outer fade so zero square border
    val *= np.clip((0.98 - r) / 0.08, 0.0, 1.0)

    col_pink = np.array([255.0, 178.0, 232.0], dtype=np.float32)
    col_cyan = np.array([154.0, 224.0, 255.0], dtype=np.float32)
    col_white = np.array([255.0, 250.0, 255.0], dtype=np.float32)
    mix_c = (0.5 + 0.5 * np.sin(ang * 4.0))[..., None]
    rgb = col_pink * (1.0 - mix_c) + col_cyan * mix_c
    bright = np.clip(nodes + ring_outer * 0.6 + star4 * 0.5, 0.0, 1.0)[..., None]
    rgb = rgb * (1.0 - bright) + col_white * bright

    rgba = np.zeros((size, size, 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = np.clip(val * 255.0, 0, 255).astype(np.uint8)
    return rgba


def crop_part_aligned_to_head(part_id: str, rgba: np.ndarray, head_bbox_rig: list[float], pad: int = 4):
    ys, xs = np.where(rgba[:, :, 3] > 3)
    if len(xs) == 0:
        raise RuntimeError(f"Empty {part_id}")
    h, w = rgba.shape[:2]
    pad_px = int(pad * OVERSAMPLE)
    step = int(OVERSAMPLE)
    x0 = max(0, ((int(xs.min()) - pad_px) // step) * step)
    y0 = max(0, ((int(ys.min()) - pad_px) // step) * step)
    x1 = min(w, ((int(xs.max()) + 1 + pad_px + step - 1) // step) * step)
    y1 = min(h, ((int(ys.max()) + 1 + pad_px + step - 1) // step) * step)
    crop = rgba[y0:y1, x0:x1].astype(np.uint8)
    Image.fromarray(crop, "RGBA").save(OUT_TEX_DIR / f"{part_id}.png")
    bbox = [
        head_bbox_rig[0] + float(x0) / OVERSAMPLE,
        head_bbox_rig[1] + float(y0) / OVERSAMPLE,
        float(x1 - x0) / OVERSAMPLE,
        float(y1 - y0) / OVERSAMPLE,
    ]
    return {"id": part_id, "png": f"res://images/code_anim/denia_pink/{part_id}.png", "bbox": bbox, "size": [x1 - x0, y1 - y0]}


def main():
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)
    head_rgba, ec_rgba, spec, dx, dy = load_head_and_bang_mask()
    head_bbox = spec["parts"]["head_main"]["bbox"]

    hurt_rgba, low_rgba, foc_rgba = make_expression_patches(head_rgba, ec_rgba, dx, dy)
    spec["parts"]["eyes_hurt"] = crop_part_aligned_to_head("eyes_hurt", hurt_rgba, head_bbox)
    spec["parts"]["eyes_low"] = crop_part_aligned_to_head("eyes_low", low_rgba, head_bbox)
    spec["parts"]["eyes_focus"] = crop_part_aligned_to_head("eyes_focus", foc_rgba, head_bbox)

    # Ensure layer entries exist in drawing order right after eyes_closed!
    def upsert_layer(layer_id: str, part_id: str):
        for L in spec["layers"]:
            if L["id"] == layer_id:
                L["part"] = part_id
                return
        entry = {"id": layer_id, "bone": "Head", "kind": "sprite", "part": part_id, "visible": False}
        ins_idx = next((i + 1 for i, L in enumerate(spec["layers"]) if L["id"] == "eyes_closed"), len(spec["layers"]))
        spec["layers"].insert(ins_idx, entry)

    upsert_layer("eyes_hurt", "eyes_hurt")
    upsert_layer("eyes_low", "eyes_low")
    upsert_layer("eyes_focus", "eyes_focus")

    # Generate high-res VFX sprites
    slash_rgba = make_attack_slash_tex(640)
    Image.fromarray(slash_rgba, "RGBA").save(OUT_TEX_DIR / "vfx_attack_slash.png")
    spec["parts"]["vfx_attack_slash"] = {
        "id": "vfx_attack_slash",
        "png": "res://images/code_anim/denia_pink/vfx_attack_slash.png",
        "bbox": [-160.0, -160.0, 320.0, 320.0],
        "size": [640, 640],
    }

    ring_rgba = make_cast_magic_ring_tex(640)
    Image.fromarray(ring_rgba, "RGBA").save(OUT_TEX_DIR / "vfx_cast_ring.png")
    spec["parts"]["vfx_cast_ring"] = {
        "id": "vfx_cast_ring",
        "png": "res://images/code_anim/denia_pink/vfx_cast_ring.png",
        "bbox": [-140.0, -140.0, 280.0, 280.0],
        "size": [640, 640],
    }

    with SPEC_PATH.open("w", encoding="utf-8") as f:
        json.dump(spec, f, indent=2)

    # Render expression + VFX verification preview sheet!
    head_pil = Image.fromarray(head_rgba, "RGBA")
    panels = [("eyes_open (base)", head_pil)]
    for label, ov_arr in [("eyes_hurt", hurt_rgba), ("eyes_low", low_rgba), ("eyes_focus", foc_rgba)]:
        comp = head_pil.copy()
        ov = Image.fromarray(ov_arr.astype(np.uint8), "RGBA")
        comp.alpha_composite(ov)
        panels.append((label, comp))
    # Create 4-up face sheet + 2-up VFX on dark navy bg
    sheet_w = head_pil.width * 4
    sheet = Image.new("RGBA", (sheet_w, head_pil.height + 640), (26, 30, 44, 255))
    for i, (_, p) in enumerate(panels):
        sheet.alpha_composite(p, (i * head_pil.width, 0))
    sheet.alpha_composite(Image.fromarray(slash_rgba, "RGBA"), (80, head_pil.height))
    sheet.alpha_composite(Image.fromarray(ring_rgba, "RGBA"), (80 + 760, head_pil.height))
    sheet.save(PREVIEW_DIR / "expr_and_vfx_sheet.png")
    print("Generated eyes_hurt, eyes_low, eyes_focus, vfx_attack_slash, vfx_cast_ring + sheet!")


if __name__ == "__main__":
    main()
