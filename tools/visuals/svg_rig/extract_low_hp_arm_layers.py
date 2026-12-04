"""Extract clean 4-piece articulated Left Arm layers (`low_hp_shoulder_l`,
`low_hp_upper_arm_l`, `low_hp_forearm_l`, `low_hp_hand_l_palm`) from
`arm_l.png` (2x rig oversample) so `low_health_loop` can keep the shoulder
fur collar locked smoothly to the torso while extending the upper arm &
opening the elbow outward to support the planted cane with zero joint notches.
"""

from pathlib import Path
import numpy as np
from PIL import Image, ImageDraw

OUT_DIR = Path(r"e:\STS2_mod\myModresources\denia\images\code_anim\denia_pink")
CACHE_DIR = Path(r"e:\STS2_mod\.cache\rig_preview")
CACHE_DIR.mkdir(parents=True, exist_ok=True)

BBOX_X = 62.0
BBOX_Y = -858.0
OS = 2.0


def rig_to_px(xy: tuple[float, float]) -> tuple[float, float]:
    return ((xy[0] - BBOX_X) * OS, (xy[1] - BBOX_Y) * OS)


def clean_stray_armpit_sliver(rgba: np.ndarray) -> np.ndarray:
    """Remove the polygonal blue/lavender coat/hair cutout sliver below-left of
    the pink sleeve outer ink outline so extending the arm into dark air leaves
    a crisp sleeve contour.
    """
    h, w, _ = rgba.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rx = BBOX_X + xs / OS
    ry = BBOX_Y + ys / OS

    pts_x = np.array([92.0, 102.0, 118.0, 140.0, 168.0, 196.0, 220.0])
    pts_y = np.array([-768.0, -742.0, -722.0, -700.0, -678.0, -658.0, -650.0])
    guard_y = np.interp(rx, pts_x, pts_y)

    r = rgba[..., 0].astype(np.float32)
    b = rgba[..., 2].astype(np.float32)

    below_sleeve_mask = (ry > guard_y - 2.0) & (rx < 175.0)
    cool_sliver = below_sleeve_mask | ((rx < 138.0) & (ry > -742.0) & (b > r + 4.0))

    out = rgba.copy()
    kill = cool_sliver & (ry > -775.0)
    out[kill, 3] = 0
    return out


def crop_tight(rgba: np.ndarray, pad: int = 8) -> tuple[Image.Image, list[float]]:
    alpha = rgba[..., 3]
    ys, xs = np.nonzero(alpha > 4)
    if len(xs) == 0:
        raise RuntimeError("Empty layer crop!")
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(rgba.shape[1], int(xs.max()) + pad + 1)
    y1 = min(rgba.shape[0], int(ys.max()) + pad + 1)
    crop = Image.fromarray(rgba[y0:y1, x0:x1], mode="RGBA")
    bx = BBOX_X + x0 / OS
    by = BBOX_Y + y0 / OS
    bw = (x1 - x0) / OS
    bh = (y1 - y0) / OS
    return crop, [round(bx, 2), round(by, 2), round(bw, 2), round(bh, 2)]


def main() -> None:
    src_im = Image.open(OUT_DIR / "arm_l.png").convert("RGBA")
    src = clean_stray_armpit_sliver(np.array(src_im))
    h, w, _ = src.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rx = BBOX_X + xs / OS
    ry = BBOX_Y + ys / OS
    a_ch = src[..., 3].astype(np.float32)

    # 0. Split ShoulderL white fluff + black bow (`y <= y_sh_cut`) from bare upper arm (`y >= y_sh_cut - 14`)
    # In arm_l_grid.png, bottom border of the white shoulder fluff runs roughly along y = -805 - 0.15 * (rx - 108)
    y_sh_cut = -805.0 - 0.12 * (rx - 108.0)
    sh_mask = np.clip((y_sh_cut + 3.0 - ry) / 4.0, 0.0, 1.0)
    sh_arr = src.copy()
    sh_arr[..., 3] = np.clip(a_ch * sh_mask, 0, 255).astype(np.uint8)
    sh_crop, sh_bbox = crop_tight(sh_arr)

    # 1. Elbow fold line between UpperArmL and ForearmL (pivot = (122, -760))
    y_elbow_fold = -764.0 - 0.78 * (rx - 122.0)

    # UpperArmL keeps bare arm + straps + smooth rounded warm-skin cap under both shoulder fluff (up to -816) and sleeve (down to y_elbow_fold + 22)
    upper_top_mask = np.clip((ry - (y_sh_cut - 14.0)) / 4.0, 0.0, 1.0)
    upper_bot_mask = np.clip((y_elbow_fold + 24.0 - ry) / 4.0, 0.0, 1.0)
    upper_arr = src.copy()
    upper_arr[..., 3] = np.clip(a_ch * upper_top_mask * upper_bot_mask, 0, 255).astype(np.uint8)

    # Add smooth bare-skin under-cap around elbow pivot (122, -760) AND up behind shoulder fluff (-814)
    # No dark ring line inside it so skin seamlessly slides inside cream sleeve fold!
    plug = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    pd = ImageDraw.Draw(plug)
    p0 = rig_to_px((103.0, -778.0))
    p1 = rig_to_px((142.0, -739.0))
    pd.ellipse([p0[0], p0[1], p1[0], p1[1]], fill=(247, 219, 215, 255))
    # Subtle soft outer skin rim matching upper arm shading on outer side
    s0 = rig_to_px((96.0, -818.0))
    s1 = rig_to_px((120.0, -792.0))
    pd.ellipse([s0[0], s0[1], s1[0], s1[1]], fill=(247, 219, 215, 255))

    upper_out = Image.alpha_composite(plug, Image.fromarray(upper_arr, mode="RGBA"))
    up_np = np.array(upper_out)
    dist_el = np.hypot(rx - 122.0, ry + 759.0)
    # Confine elbow cap cleanly inside arm silhouette width (no bulge outside outer strap line)
    allow_el = (dist_el <= 18.0) & (ry >= -777.0) & (ry <= -742.0) & (rx >= 103.0) & (rx <= 139.0)
    allow_sh = (np.hypot((rx - 108.0) / 11.0, (ry + 805.0) / 11.0) <= 1.0)
    up_np[..., 3] = np.where((upper_arr[..., 3] > 2) | allow_el | allow_sh, up_np[..., 3], 0)
    fade_bot = np.clip((y_elbow_fold + 20.0 - ry) / 3.0, 0.0, 1.0)
    up_np[..., 3] = (up_np[..., 3].astype(np.float32) * fade_bot).astype(np.uint8)
    upper_crop, upper_bbox = crop_tight(up_np)

    # 2. ForearmL (cream sleeve + clasp + pink bell sleeve + puffy white ruffle)
    cuff_ry = np.array([-762.0, -750.0, -740.0, -724.0, -706.0, -692.0, -682.0])
    cuff_rx = np.array([244.0,  234.0,  222.0,  214.0,  224.0,  240.0,  252.0])
    ruffle_x_bound = np.interp(ry, cuff_ry, cuff_rx)

    r_ch = src[..., 0].astype(np.float32)
    g_ch = src[..., 1].astype(np.float32)
    b_ch = src[..., 2].astype(np.float32)

    in_glove_v = (ry >= -758.0) & (ry <= -692.0)
    is_deep_crimson = (r_ch > g_ch + 45.0) & (g_ch < 88.0) & (b_ch < 95.0)
    is_white_stitch = (rx >= 216.0) & (rx <= 232.0) & (ry >= -734.0) & (ry <= -705.0) & (r_ch > 185.0)
    is_glove = in_glove_v & (
        ((rx >= ruffle_x_bound) & (a_ch > 20))
        | ((rx >= 216.0) & (is_deep_crimson | is_white_stitch))
    )
    is_staff_stub = (rx >= 242.0) & (ry >= -704.0) & ((b_ch > r_ch - 14.0) | (a_ch < 180.0))
    is_top_staff_block = (rx >= 246.0) & (ry <= -750.0) & (b_ch >= r_ch - 32.0)

    # Keep complete upper dark collar trim + cream sleeve fold cleanly down to ruffle
    elbow_top_keep = np.clip((ry - (y_elbow_fold - 8.0)) / 3.0, 0.0, 1.0)
    fore_alpha = a_ch * elbow_top_keep
    fore_alpha = np.where(is_glove | is_staff_stub, 0.0, fore_alpha)
    fore_arr = src.copy()
    fore_arr[..., 3] = np.clip(fore_alpha, 0, 255).astype(np.uint8)

    cuff_bg = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    cd = ImageDraw.Draw(cuff_bg)
    c0 = rig_to_px((204.0, -750.0))
    c1 = rig_to_px((232.0, -696.0))
    cd.ellipse([c0[0], c0[1], c1[0], c1[1]], fill=(96, 22, 30, 255))
    fore_comp = Image.alpha_composite(cuff_bg, Image.fromarray(fore_arr, mode="RGBA"))
    fnp = np.array(fore_comp)
    allow_cuff_fill = in_glove_v & (rx >= 206.0) & (rx <= ruffle_x_bound - 1.0)
    fnp[..., 3] = np.where((fore_arr[..., 3] > 2) | allow_cuff_fill, fnp[..., 3], 0)
    forearm_crop, forearm_bbox = crop_tight(fnp)

    # 3. HandL Palm (`low_hp_hand_l_palm`)
    hand_arr = np.zeros_like(src)
    clean_crimson_glove = (ry >= -752.0) & (ry <= -695.0) & (rx >= 216.0) & (
        ((r_ch > g_ch + 32.0) & (g_ch < 110.0) & (b_ch < 110.0))
        | ((r_ch < 95.0) & (g_ch < 55.0) & (b_ch < 65.0) & (a_ch > 40.0) & (rx >= 224.0))
        | is_white_stitch
    )
    purple_shaft = (rx >= 254.0) & ((b_ch > r_ch - 20.0) | ((r_ch > 170.0) & (g_ch > 150.0) & (b_ch > 175.0)))
    final_hand_px = clean_crimson_glove & (~is_staff_stub) & (~is_top_staff_block) & (~purple_shaft)
    hand_arr[final_hand_px] = src[final_hand_px]

    h_im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    hd = ImageDraw.Draw(h_im)
    w0 = rig_to_px((204.0, -748.0))
    w1 = rig_to_px((248.0, -706.0))
    hd.ellipse([w0[0], w0[1], w1[0], w1[1]], fill=(138, 24, 34, 255))
    p0 = rig_to_px((224.0, -752.0))
    p1 = rig_to_px((262.0, -704.0))
    hd.ellipse([p0[0], p0[1], p1[0], p1[1]], fill=(144, 24, 34, 255))
    hand_comp = Image.alpha_composite(h_im, Image.fromarray(hand_arr, mode="RGBA"))
    hand_crop, hand_bbox = crop_tight(np.array(hand_comp))

    sh_crop.save(OUT_DIR / "low_hp_shoulder_l.png")
    upper_crop.save(OUT_DIR / "low_hp_upper_arm_l.png")
    forearm_crop.save(OUT_DIR / "low_hp_forearm_l.png")
    hand_crop.save(OUT_DIR / "low_hp_hand_l_palm.png")

    print("low_hp_shoulder_l  bbox:", sh_bbox, "size:", sh_crop.size)
    print("low_hp_upper_arm_l bbox:", upper_bbox, "size:", upper_crop.size)
    print("low_hp_forearm_l   bbox:", forearm_bbox, "size:", forearm_crop.size)
    print("low_hp_hand_l_palm bbox:", hand_bbox, "size:", hand_crop.size)

    cw, ch = 460, 460
    sheet = Image.new("RGBA", (cw * 5, ch), (18, 22, 34, 255))
    for i, (label, im_part, bb) in enumerate([
        ("shoulder_l", sh_crop, sh_bbox),
        ("upper_arm_l", upper_crop, upper_bbox),
        ("forearm_l", forearm_crop, forearm_bbox),
        ("hand_l_palm", hand_crop, hand_bbox),
    ]):
        tile = Image.new("RGBA", (cw, ch), (18, 22, 34, 255))
        px = int((bb[0] - BBOX_X) * OS) + 12
        py = int((bb[1] - BBOX_Y) * OS) + 12
        tile.alpha_composite(im_part, (px, py))
        ImageDraw.Draw(tile).text((12, 10), label, fill=(240, 245, 255, 255))
        sheet.alpha_composite(tile, (i * cw, 0))

    comp = Image.new("RGBA", (cw, ch), (18, 22, 34, 255))
    for im_part, bb in [(upper_crop, upper_bbox), (sh_crop, sh_bbox), (hand_crop, hand_bbox), (forearm_crop, forearm_bbox)]:
        px = int((bb[0] - BBOX_X) * OS) + 12
        py = int((bb[1] - BBOX_Y) * OS) + 12
        comp.alpha_composite(im_part, (px, py))
    ImageDraw.Draw(comp).text((12, 10), "composed_rest_check", fill=(160, 255, 190, 255))
    sheet.alpha_composite(comp, (4 * cw, 0))
    sheet.save(CACHE_DIR / "low_hp_arm_parts_sheet.png")
    print("Saved sheet ->", CACHE_DIR / "low_hp_arm_parts_sheet.png")


if __name__ == "__main__":
    main()
