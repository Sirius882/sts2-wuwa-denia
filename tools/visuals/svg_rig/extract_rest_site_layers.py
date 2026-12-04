"""Segment the brand-new 2D cel-shaded `denia_rest_site.png` (901x958) into clean articulated layers +
gentle directional campfire rim masks matching combat Pink Denia's exact art style.
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

TOOLS_DIR = Path(__file__).resolve().parent
SRC_PNG = TOOLS_DIR.parents[2] / "images" / "packed" / "character_select" / "denia_rest_site.png"
OUT_DIR = TOOLS_DIR.parents[2] / "images" / "code_anim" / "denia_rest_site"
SPEC_PATH = TOOLS_DIR / "rest_site_rig_spec.json"
PREVIEW_DIR = Path(r"E:\STS2_mod\.cache\rig_preview")

ORIGIN_X = 485.0
ORIGIN_Y = 932.0


def poly_mask(shape: tuple[int, int], pts: list[tuple[float, float]]) -> np.ndarray:
    m = np.zeros(shape, dtype=np.uint8)
    cv2.fillPoly(m, [np.array([(int(round(x)), int(round(y))) for x, y in pts], dtype=np.int32)], 1)
    return m.astype(bool)


def smooth_mask(mask: np.ndarray, blur: float = 0.8) -> np.ndarray:
    m = mask.astype(np.float32)
    if blur > 0:
        m = cv2.GaussianBlur(m, (0, 0), blur)
    return np.clip(m, 0.0, 1.0)


def inpaint_within_domain(src_rgba: np.ndarray, valid_mask: np.ndarray, fill_mask: np.ndarray) -> np.ndarray:
    """Inpaint `fill_mask` smoothly ONLY using clean opaque pixels inside `valid_mask`."""
    domain = valid_mask | fill_mask
    out = np.zeros_like(src_rgba)
    out[valid_mask] = src_rgba[valid_mask]
    if not np.any(fill_mask):
        return out

    pure_seed = valid_mask & (src_rgba[:, :, 3] >= 220)
    if not np.any(pure_seed):
        pure_seed = valid_mask

    seeded = np.zeros((src_rgba.shape[0], src_rgba.shape[1], 3), dtype=np.float32)
    seeded[pure_seed] = src_rgba[pure_seed, :3].astype(np.float32)
    wt = pure_seed.astype(np.float32)
    cur_rgb = seeded.copy()
    cur_w = wt.copy()
    for _ in range(44):
        b_rgb = cv2.GaussianBlur(cur_rgb, (13, 13), 4.2)
        b_w = cv2.GaussianBlur(cur_w, (13, 13), 4.2)
        upd = (cur_w < 0.05) & (b_w > 1e-4)
        cur_rgb[upd] = b_rgb[upd] / b_w[upd, None]
        cur_w[upd] = 0.65
        if np.all(cur_w[fill_mask] > 0.05):
            break
    smooth_fill = cv2.GaussianBlur(cur_rgb, (15, 15), 5.0)
    out[fill_mask, :3] = np.clip(smooth_fill[fill_mask], 0, 255).astype(np.uint8)
    out[domain, 3] = 255
    dom_alpha = smooth_mask(domain, 0.9) * 255.0
    out[:, :, 3] = np.where(valid_mask, src_rgba[:, :, 3], np.minimum(out[:, :, 3], dom_alpha)).astype(np.uint8)
    return out


def compute_firelight_mask(rgba: np.ndarray) -> np.ndarray:
    """Gentle directional +X campfire rim highlight grayscale PNG preserving soft pastel cel style."""
    alpha = rgba[:, :, 3].astype(np.float32) / 255.0
    fg = (alpha > 0.25).astype(np.float32)
    blurred = cv2.GaussianBlur(fg, (0, 0), 12.0)
    gx = cv2.Sobel(blurred, cv2.CV_32F, 1, 0, ksize=5)
    gy = cv2.Sobel(blurred, cv2.CV_32F, 0, 1, ksize=5)
    right_facing = np.clip(-gx * 1.15 - gy * 0.22, 0.0, 1.0)

    fg_sharp = cv2.GaussianBlur(fg, (0, 0), 2.5)
    gx_s = cv2.Sobel(fg_sharp, cv2.CV_32F, 1, 0, ksize=3)
    thin_rim = np.clip(-gx_s * 0.75, 0.0, 1.0)

    rgb = rgba[:, :, :3].astype(np.float32) / 255.0
    lum = 0.299 * rgb[:, :, 0] + 0.587 * rgb[:, :, 1] + 0.114 * rgb[:, :, 2]
    mask = np.clip(thin_rim * 0.85 + right_facing * 0.52 + lum * 0.08, 0.0, 1.0) * alpha
    val_u8 = np.clip(mask * 255.0, 0, 255).astype(np.uint8)
    return np.stack([val_u8, val_u8, val_u8, rgba[:, :, 3]], axis=2)


def make_rest_site_closed_eye(rs_rgba: np.ndarray, head_mask: np.ndarray) -> np.ndarray:
    """Match BOTH 3/4 view eyes cleanly at L(452, 224) & R(494, 217) with warm cel skin & curved sleep lashes."""
    h, w = rs_rgba.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rgb = rs_rgba[:, :, :3].astype(np.float32)

    # Preserve cherry-pink bangs draping over upper eyelashes ONLY (stricter color threshold so peach upper lid is covered cleanly!)
    is_bang = (
        ((rgb[:, :, 0] > 195) & (rgb[:, :, 2] >= rgb[:, :, 1] - 4.0) & ((rgb[:, :, 0] - rgb[:, :, 1]) > 22.0))
    ) & (yy < 216.0)
    bang_occ = cv2.GaussianBlur(is_bang.astype(np.float32), (0, 0), 0.45)

    lash_col = np.array([74.0, 40.0, 56.0], dtype=np.float32)
    out = np.zeros((h, w, 4), dtype=np.float32)
    total_mask = np.zeros((h, w), dtype=np.float32)
    comb_rgb = rgb.copy()

    # Measure cheek skin just under left eye (`x=445..465, y=236..248`)
    patch = rs_rgba[236:248, 444:464, :3]
    med_skin = np.median(patch.reshape(-1, 3), axis=0).astype(np.float32)
    top_skin = np.clip(med_skin + np.array([4.0, 4.0, 4.0]), 0, 255)
    bot_skin = np.clip(med_skin - np.array([3.0, 5.0, 4.0]), 0, 255)

    for (ecx, ecy, erx, ery, tilt) in [
        (448.5, 224.0, 28.0, 19.5, -3.0),
        (495.5, 219.0, 21.5, 16.5, +4.0),
    ]:
        ang = np.deg2rad(tilt)
        tx = (xx - ecx) * np.cos(ang) + (yy - ecy) * np.sin(ang)
        ty = -(xx - ecx) * np.sin(ang) + (yy - ecy) * np.cos(ang)
        rad = np.sqrt((tx / erx) ** 2 + (ty / ery) ** 2)
        emask = np.clip((1.05 - rad) / 0.22, 0.0, 1.0)

        tv = np.clip((ty + ery) / (2.0 * ery), 0.0, 1.0)[..., None]
        skin = top_skin * (1.0 - tv) + bot_skin * tv

        ux = tx / (erx * 0.78)
        lash_y = 5.0 - 2.6 * (ux ** 2)
        in_x = np.abs(ux) <= 1.02
        dist = np.abs(ty - lash_y)
        lash_w = np.where(in_x, np.clip(1.0 - np.maximum(0.0, dist - 0.9) / 0.95, 0.0, 1.0), 0.0)

        patch_col = skin * (1.0 - lash_w[..., None]) + lash_col * lash_w[..., None]
        comb_rgb = comb_rgb * (1.0 - emask[..., None]) + patch_col * emask[..., None]
        total_mask = np.maximum(total_mask, emask)

    final_m = np.clip(total_mask * head_mask.astype(np.float32) * (1.0 - bang_occ), 0.0, 1.0)
    out[:, :, :3] = np.clip(comb_rgb, 0, 255)
    out[:, :, 3] = final_m * rs_rgba[:, :, 3].astype(np.float32)
    return out.astype(np.uint8)


def make_ground_shadow(w: int = 620, h: int = 110) -> np.ndarray:
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    rx, ry = w * 0.48, h * 0.45
    r = np.sqrt(((xx - w * 0.5) / rx) ** 2 + ((yy - h * 0.5) / ry) ** 2)
    a = np.clip(1.0 - r, 0.0, 1.0) ** 1.85 * 140.0
    arr = np.zeros((h, w, 4), dtype=np.uint8)
    arr[:, :, 0] = 20
    arr[:, :, 1] = 18
    arr[:, :, 2] = 40
    arr[:, :, 3] = a.astype(np.uint8)
    return arr


def crop_save_rs(part_id: str, rgba: np.ndarray, generate_firemask: bool = True, pad: int = 6) -> dict:
    ys, xs = np.where(rgba[:, :, 3] > 3)
    if len(xs) == 0:
        raise RuntimeError(f"Empty rest-site part {part_id}!")
    h, w = rgba.shape[:2]
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(w, int(xs.max()) + 1 + pad)
    y1 = min(h, int(ys.max()) + 1 + pad)
    crop = rgba[y0:y1, x0:x1]
    Image.fromarray(crop, "RGBA").save(OUT_DIR / f"{part_id}.png")
    if generate_firemask:
        fmask = compute_firelight_mask(crop)
        Image.fromarray(fmask, "RGBA").save(OUT_DIR / f"{part_id}_firemask.png")
    return {
        "id": part_id,
        "png": f"res://images/code_anim/denia_rest_site/{part_id}.png",
        "firemask": f"res://images/code_anim/denia_rest_site/{part_id}_firemask.png" if generate_firemask else "",
        "bbox": [float(x0) - ORIGIN_X, float(y0) - ORIGIN_Y, float(x1 - x0), float(y1 - y0)],
        "size": [x1 - x0, y1 - y0],
    }


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    PREVIEW_DIR.mkdir(parents=True, exist_ok=True)

    # Clear any leftover PNGs from previous character design
    for p in OUT_DIR.glob("*.png"):
        p.unlink()

    rs = np.array(Image.open(SRC_PNG).convert("RGBA"))
    h, w = rs.shape[:2]
    alpha_fg = rs[:, :, 3] > 8
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)

    rgb = rs[:, :, :3].astype(np.float32)

    # 1. AHOGE (full ink curl + stem strictly left of silver hair-bow leaf at x=442!)
    m_ahoge = poly_mask((h, w), [(394, 50), (441, 50), (441, 108), (420, 112), (394, 92)]) & alpha_fg

    # 2. HEAD_MAIN (clean jaw/neck cut along choker collar `(425,288)-(520,285)` keeping crescent staff clear on left!)
    m_head_zone = poly_mask((h, w), [
        (372, 48), (570, 48), (578, 290), (508, 286), (450, 292), (382, 282), (358, 210), (362, 120),
    ])
    m_head = (m_head_zone & alpha_fg) & (~m_ahoge) & (~((xx < 362) & (yy < 160)))

    # 3. STAFF_RIBBONS (two main long ribbons, keeping only large connected components >= 500px so ZERO detached sleeve specks!)
    m_rib_left = poly_mask((h, w), [
        (250, 315), (270, 315), (262, 455), (255, 635), (252, 748), (195, 742), (198, 560), (218, 395),
    ])
    m_rib_right = poly_mask((h, w), [
        (264, 312), (280, 315), (318, 495), (352, 690), (395, 906), (344, 902), (305, 735), (270, 485),
    ])
    is_pink_rib = (rgb[:, :, 0] > rgb[:, :, 2] + 20.0) & (rgb[:, :, 0] > rgb[:, :, 1] + 12.0) & (rgb[:, :, 0] > 145)
    m_rib_raw = (m_rib_left | m_rib_right) & alpha_fg & is_pink_rib & (~((xx > 292) & (yy < 360)))
    n_rc, r_lbls, r_stats, _ = cv2.connectedComponentsWithStats(m_rib_raw.astype(np.uint8))
    m_ribbons = np.zeros_like(m_rib_raw)
    for rl in range(1, n_rc):
        if r_stats[rl, cv2.CC_STAT_AREA] >= 500:
            m_ribbons |= (r_lbls == rl)

    # 4. COAT_TAIL_BACK (strictly pink swallowtail + bottom cosmic dark-blue skirt tip x=10..270, y=748..905)
    m_tail_zone = poly_mask((h, w), [
        (0, 748), (274, 748), (274, 862), (165, 908), (0, 908),
    ])
    m_coat_tail = (m_tail_zone & alpha_fg) & (~m_ribbons)

    # 5. HAIR_BACK (flowing lavender/cherry back curls strictly behind/left of staff bow `(x < 355)` above coat tail)
    m_hair_zone = poly_mask((h, w), [
        (366, 260), (392, 290), (345, 510), (260, 700), (110, 725), (105, 450), (198, 325), (298, 305),
    ])
    m_hair = (m_hair_zone & alpha_fg) & (~m_head) & (~m_ribbons) & (~m_coat_tail)
    # Exclude staff bow/shaft above y=355 around x=205..310 and white fur puff
    m_hair &= ~((xx >= 200) & (xx <= 315) & (yy <= 355))
    m_hair &= ~((xx > 325) & (yy > 350) & (rgb[:, :, 0] > 210) & (rgb[:, :, 1] > 200) & (rgb[:, :, 2] > 200))

    # 6. BODY_SEAT (everything else: seated body, dress, plushie, arms, crossed legs/shoes, crescent staff!)
    m_body = alpha_fg & (~m_head) & (~m_ahoge) & (~m_ribbons) & (~m_coat_tail) & (~m_hair)

    # Seamless overlap inpaints so animated layers NEVER leave gaps when breathing/swaying!
    hair_pad = (cv2.dilate(m_hair.astype(np.uint8), np.ones((33, 33), np.uint8)).astype(bool)) & (m_ribbons | m_body)
    hair_rgba = inpaint_within_domain(rs, m_hair, hair_pad)

    tail_pad = (cv2.dilate(m_coat_tail.astype(np.uint8), np.ones((25, 25), np.uint8)).astype(bool)) & (m_ribbons | m_body)
    tail_rgba = inpaint_within_domain(rs, m_coat_tail, tail_pad)

    body_pad_neck = (cv2.dilate(m_body.astype(np.uint8), np.ones((15, 15), np.uint8)).astype(bool)) & m_head & (yy >= 260)
    body_pad_rib = (cv2.dilate(m_body.astype(np.uint8), np.ones((25, 25), np.uint8)).astype(bool)) & m_ribbons & (xx >= 255) & (yy <= 800)
    body_rgba = inpaint_within_domain(rs, m_body, body_pad_neck | body_pad_rib)

    head_pad = (cv2.dilate(m_head.astype(np.uint8), np.ones((11, 11), np.uint8)).astype(bool)) & m_ahoge
    head_rgba = inpaint_within_domain(rs, m_head, head_pad)

    ahoge_rgba = np.zeros_like(rs); ahoge_rgba[m_ahoge] = rs[m_ahoge]
    ribbons_rgba = np.zeros_like(rs); ribbons_rgba[m_ribbons] = rs[m_ribbons]
    eyes_closed_rgba = make_rest_site_closed_eye(rs, m_head)

    gshadow = make_ground_shadow(620, 110)
    Image.fromarray(gshadow, "RGBA").save(OUT_DIR / "ground_shadow.png")

    part_specs = {
        "ground_shadow": {
            "id": "ground_shadow",
            "png": "res://images/code_anim/denia_rest_site/ground_shadow.png",
            "firemask": "",
            "bbox": [-260.0, -55.0, 620.0, 110.0],
            "size": [620, 110],
        },
        "coat_tail_back": crop_save_rs("coat_tail_back", tail_rgba),
        "hair_back": crop_save_rs("hair_back", hair_rgba),
        "body_seat": crop_save_rs("body_seat", body_rgba),
        "staff_ribbons": crop_save_rs("staff_ribbons", ribbons_rgba),
        "head_main": crop_save_rs("head_main", head_rgba),
        "eyes_closed": crop_save_rs("eyes_closed", eyes_closed_rgba, generate_firemask=False),
        "ahoge": crop_save_rs("ahoge", ahoge_rgba),
    }

    spec = {"origin": [ORIGIN_X, ORIGIN_Y], "size": [w, h], "parts": part_specs}
    with SPEC_PATH.open("w", encoding="utf-8") as f:
        json.dump(spec, f, indent=2)

    # Save visual verification sheet + reassembled pose + blink zoom!
    cols = 4
    cell_w, cell_h = 340, 340
    names = ["coat_tail_back", "hair_back", "body_seat", "staff_ribbons", "head_main", "ahoge"]
    sheet = Image.new("RGBA", (cols * cell_w, 3 * cell_h), (24, 28, 42, 255))
    dr = ImageDraw.Draw(sheet)
    for idx, nm in enumerate(names):
        im = Image.open(OUT_DIR / f"{nm}.png").convert("RGBA")
        im.thumbnail((cell_w - 24, cell_h - 36), Image.Resampling.LANCZOS)
        r_i, c_i = divmod(idx, cols)
        sheet.alpha_composite(im, (c_i * cell_w + (cell_w - im.width) // 2, r_i * cell_h + 26))
        dr.text((c_i * cell_w + 10, r_i * cell_h + 6), nm, fill=(255, 240, 180, 255))

    head_open = Image.fromarray(rs[90:290, 370:560], "RGBA").resize((260, 270), Image.Resampling.LANCZOS)
    blended = Image.alpha_composite(Image.fromarray(rs, "RGBA"), Image.fromarray(eyes_closed_rgba, "RGBA"))
    head_blink = Image.fromarray(np.array(blended)[90:290, 370:560], "RGBA").resize((260, 270), Image.Resampling.LANCZOS)
    sheet.alpha_composite(head_open, (20, 2 * cell_h + 36))
    dr.text((20, 2 * cell_h + 10), "eyes_open_cel", fill=(180, 245, 255, 255))
    sheet.alpha_composite(head_blink, (cell_w + 20, 2 * cell_h + 36))
    dr.text((cell_w + 20, 2 * cell_h + 10), "eyes_closed_cel", fill=(180, 245, 255, 255))

    f_body = Image.open(OUT_DIR / "body_seat_firemask.png").convert("RGBA")
    f_body.thumbnail((cell_w - 24, cell_h - 36), Image.Resampling.LANCZOS)
    sheet.alpha_composite(f_body, (2 * cell_w + 20, 2 * cell_h + 30))
    dr.text((2 * cell_w + 12, 2 * cell_h + 8), "body_firemask", fill=(255, 200, 140, 255))

    recomp = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    for layer_arr in [tail_rgba, hair_rgba, body_rgba, ribbons_rgba, head_rgba, ahoge_rgba]:
        recomp.alpha_composite(Image.fromarray(layer_arr, "RGBA"))
    recomp.thumbnail((cell_w - 24, cell_h - 36), Image.Resampling.LANCZOS)
    sheet.alpha_composite(recomp, (3 * cell_w + (cell_w - recomp.width) // 2, 2 * cell_h + 26))
    dr.text((3 * cell_w + 12, 2 * cell_h + 8), "reassembled_layers", fill=(180, 255, 190, 255))

    sheet.save(PREVIEW_DIR / "rest_site_parts_sheet.png")
    print("Cleanly extracted 8 cel rest_site parts + firemasks ->", SPEC_PATH)


if __name__ == "__main__":
    main()
