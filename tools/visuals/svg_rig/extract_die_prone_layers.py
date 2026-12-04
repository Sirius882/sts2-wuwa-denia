"""Extract gravity-collapsed, face-down, hair-draped Prone Denia layers for Stage 2 of `die` animation.

Produces 5 clean articulated Stage-2 RGBA layers in `images/code_anim/denia_pink/`:
- `die_prone_legs.png`: relaxed prone legs + black crisscross heeled shoes resting flat along floor
- `die_prone_tail_top.png`: upper hip pink diamond swallowtail pivoted cleanly to droop downward by gravity
- `die_prone_body.png`: collapsed white coat, dark skirt, plushie, far bent arm, bowed face-down head, and right floor curls
  (with chest/coat under foreground arm & upper shoulder cleanly inpainted, and bowed cheek shaded naturally)
- `die_prone_arm_l.png`: isolated foreground left sleeve & empty crimson glove settling cleanly on foreground ground
- `die_prone_hair_drape.png`: flowing back/shoulder cherry-pink-to-lavender curled hair cascading OVER body onto ground

Also saves `die_prone_parts_sheet.png` and `die_prone_composed_check.png` for visual verification.
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

SRC_PATH = Path(r"C:\Users\qhd\.gemini\antigravity\brain\f4a3a47e-0b07-4d38-894e-d3be79de3cef\pink_denia_prone_collapsed_1796290712529.jpg")
TEX_DIR = Path(r"e:\STS2_mod\myModresources\denia\images\code_anim\denia_pink")
SHEET_OUT = Path(r"E:\STS2_mod\.cache\rig_preview\die_prone_parts_sheet.png")
COMPOSED_OUT = Path(r"E:\STS2_mod\.cache\rig_preview\die_prone_composed_check.png")
META_OUT = Path(r"E:\STS2_mod\.cache\die_prone_parts.json")

PRONE_SCALE = 0.88
ORIGIN_SRC_X = 635.0
ORIGIN_SRC_Y = 550.0


def poly_mask(h: int, w: int, pts: list[tuple[float, float]]) -> np.ndarray:
    m = np.zeros((h, w), dtype=np.uint8)
    cv2.fillPoly(m, [np.array([(int(round(x)), int(round(y))) for x, y in pts], dtype=np.int32)], 1)
    return m.astype(bool)


def smooth_alpha(mask: np.ndarray, sig: float = 0.7) -> np.ndarray:
    return np.clip(cv2.GaussianBlur(mask.astype(np.float32), (0, 0), sig), 0.0, 1.0)


def inpaint_hole(rgba: np.ndarray, fill_mask: np.ndarray, valid_src: np.ndarray) -> np.ndarray:
    """Cleanly fill `fill_mask` purely from `valid_src` via Voronoi + gentle blur (never pulling adjacent pink/background pixels)."""
    out = rgba.copy()
    if not np.any(fill_mask) or not np.any(valid_src):
        return out
    _, voronoi_idx = cv2.distanceTransformWithLabels((~valid_src).astype(np.uint8), cv2.DIST_L2, 5, labelType=cv2.DIST_LABEL_PIXEL)
    sy, sx = np.where(valid_src)
    lut = np.column_stack([sy, sx])
    fy, fx = np.where(fill_mask)
    lbls = voronoi_idx[fy, fx] - 1
    ok = (lbls >= 0) & (lbls < len(lut))
    tmp = np.zeros(out[:, :, :3].shape, dtype=np.float32)
    tmp[sy, sx] = out[sy, sx, :3].astype(np.float32)
    tmp[fy[ok], fx[ok]] = out[lut[lbls[ok], 0], lut[lbls[ok], 1], :3].astype(np.float32)
    valid_comb = (valid_src | fill_mask).astype(np.float32)
    blur_num = cv2.GaussianBlur(tmp, (0, 0), 1.6)
    blur_den = np.maximum(cv2.GaussianBlur(valid_comb, (0, 0), 1.6), 1e-4)[:, :, None]
    out[fill_mask, :3] = np.clip((blur_num / blur_den)[fill_mask], 0, 255).astype(np.uint8)
    out[fill_mask, 3] = 255
    return out


def compute_clean_matte(bgr: np.ndarray) -> np.ndarray:
    h, w = bgr.shape[:2]
    gray = cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
    b, g, r = cv2.split(bgr)
    minc = np.minimum(np.minimum(b, g), r)
    sat = np.maximum(np.maximum(b, g), r).astype(np.int16) - minc.astype(np.int16)
    cand = (minc >= 242) & (sat <= 12)
    _, labels, _, _ = cv2.connectedComponentsWithStats(cand.astype(np.uint8))

    border_lbls = set(np.unique(np.concatenate([labels[0, :], labels[-1, :], labels[:, 0], labels[:, -1]])))
    border_lbls.discard(0)
    hole_pts = [(739, 255), (873, 288), (355, 281), (669, 306), (764, 324), (1026, 487), (1319, 525), (1108, 566)]
    for hx, hy in hole_pts:
        lbl = int(labels[hy, hx])
        if lbl > 0:
            border_lbls.add(lbl)

    bg_mask = np.isin(labels, list(border_lbls))
    fg_hard = ~bg_mask
    dist_in = cv2.distanceTransform(fg_hard.astype(np.uint8), cv2.DIST_L2, 3)
    rim = (dist_in > 0) & (dist_in <= 1.8)
    lum = gray.astype(np.float32) / 255.0
    edge_alpha = np.where(rim & (lum > 0.72), np.clip(1.0 - (lum - 0.72) / 0.28, 0.22, 1.0), 1.0)
    alpha = np.where(bg_mask, 0.0, edge_alpha)

    rgb = cv2.cvtColor(bgr, cv2.COLOR_BGR2RGB).astype(np.float32)
    rgb[rim & (lum > 0.78)] *= 0.85

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = np.clip(rgb, 0, 255).astype(np.uint8)
    rgba[:, :, 3] = np.clip(alpha * 255.0, 0, 255).astype(np.uint8)
    return rgba


def enhance_face_down_cheek(rgba: np.ndarray, h: int, w: int) -> np.ndarray:
    out = rgba.copy()
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    in_cheek = (xx >= 992) & (xx <= 1058) & (yy >= 412) & (yy <= 468) & (out[:, :, 3] > 60)
    r, g, b = out[:, :, 0].astype(np.float32), out[:, :, 1].astype(np.float32), out[:, :, 2].astype(np.float32)
    is_skin = in_cheek & (r > 205) & ((r - b) > 18) & ((r - g) > 10)

    blush = np.exp(-(((xx - 1018.0) / 20.0) ** 2 + ((yy - 436.0) / 14.0) ** 2)) * 0.28
    shadow = np.clip((yy - 442.0) / 20.0, 0.0, 1.0) * 0.28
    lash_arc_y = 445.5 - 2.4 * (((xx - 1020.0) / 13.5) ** 2)
    lash_w = np.exp(-((yy - lash_arc_y) / 1.45) ** 2) * np.clip(1.0 - ((xx - 1020.0) / 15.0) ** 2, 0.0, 1.0) * 0.85

    col = out[:, :, :3].astype(np.float32)
    blush_c = np.array([242.0, 168.0, 168.0], dtype=np.float32)
    shad_c = np.array([196.0, 134.0, 138.0], dtype=np.float32)
    lash_c = np.array([86.0, 46.0, 62.0], dtype=np.float32)

    w_b = np.where(is_skin, blush, 0.0)[:, :, None]
    w_s = np.where(is_skin, shadow, 0.0)[:, :, None]
    w_l = np.where(is_skin, lash_w, 0.0)[:, :, None]
    col = col * (1.0 - w_b) + blush_c[None, None, :] * w_b
    col = col * (1.0 - w_s) + shad_c[None, None, :] * w_s
    col = col * (1.0 - w_l) + lash_c[None, None, :] * w_l
    out[:, :, :3] = np.clip(col, 0, 255).astype(np.uint8)
    return out


def crop_save(part_id: str, rgba: np.ndarray, pivot_src: tuple[float, float], pad: int = 8) -> dict:
    ys, xs = np.where(rgba[:, :, 3] > 3)
    if len(xs) == 0:
        raise RuntimeError(f"Empty {part_id}")
    h, w = rgba.shape[:2]
    x0 = max(0, int(xs.min()) - pad)
    y0 = max(0, int(ys.min()) - pad)
    x1 = min(w, int(xs.max()) + 1 + pad)
    y1 = min(h, int(ys.max()) + 1 + pad)
    crop = rgba[y0:y1, x0:x1]
    Image.fromarray(crop, "RGBA").save(TEX_DIR / f"{part_id}.png")
    px, py = pivot_src
    return {
        "id": part_id,
        "png": f"res://images/code_anim/denia_pink/{part_id}.png",
        "size": [x1 - x0, y1 - y0],
        "src_crop": [x0, y0, x1, y1],
        "pivot_src": [px, py],
        "rig_pos": [(px - ORIGIN_SRC_X) * PRONE_SCALE, (py - ORIGIN_SRC_Y) * PRONE_SCALE],
        "sprite_offset": [float(x0) - px, float(y0) - py],
        "sprite_scale": PRONE_SCALE,
    }


def main() -> None:
    bgr = cv2.imread(str(SRC_PATH))
    h, w = bgr.shape[:2]
    rgba = compute_clean_matte(bgr)
    rgba = enhance_face_down_cheek(rgba, h, w)
    fg = rgba[:, :, 3] > 18

    # 1. `die_prone_tail_top`: upper pink diamond swallowtail protruding behind waist (260..540, 225..335)
    tail_poly = poly_mask(h, w, [
        (260, 225), (518, 255), (542, 278), (528, 308), (400, 328), (260, 355)
    ])
    tail_mask = fg & tail_poly
    tail_rgba = rgba.copy()
    tail_rgba[:, :, 3] = np.minimum(tail_rgba[:, :, 3], (smooth_alpha(tail_mask, 0.7) * 255).astype(np.uint8))

    # 2. `die_prone_arm_l`: cleanly isolate near shoulder cuff + flared pink sleeve + empty red glove (no vertical stray clip!)
    arml_poly = poly_mask(h, w, [
        (855, 370), (898, 384), (912, 412), (894, 484), (860, 540), (826, 594),
        (786, 616), (750, 602), (722, 628), (678, 666), (626, 662),
        (676, 582), (722, 570), (748, 550), (794, 504), (832, 456), (848, 412), (845, 386)
    ])
    arml_mask = fg & arml_poly
    arml_rgba = rgba.copy()
    arml_rgba[:, :, 3] = np.minimum(arml_rgba[:, :, 3], (smooth_alpha(arml_mask, 0.7) * 255).astype(np.uint8))

    # 3. `die_prone_hair_drape`: ONLY the flowing back/shoulder hair waterfall + curls covering torso/shoulder (x=595..1105)!
    hair_poly = poly_mask(h, w, [
        (592, 330), (618, 282), (692, 246), (750, 224), (860, 234), (978, 282),
        (1032, 266), (1096, 266), (1105, 326), (1025, 332), (960, 342), (908, 354),
        (864, 374), (840, 388), (805, 405), (786, 388), (775, 360), (745, 352),
        (732, 366), (695, 354), (674, 326), (630, 346)
    ])
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    plush_avoid = ((xx - 762.0) / 30.0) ** 2 + ((yy - 384.0) / 34.0) ** 2 <= 1.0
    fur_avoid = poly_mask(h, w, [(842, 374), (918, 378), (912, 415), (838, 405)])
    hair_mask = fg & hair_poly & (~plush_avoid) & (~fur_avoid)
    hair_rgba = rgba.copy()
    hair_rgba[:, :, 3] = np.minimum(hair_rgba[:, :, 3], (smooth_alpha(hair_mask, 0.8) * 255).astype(np.uint8))

    # 4. `die_prone_legs`: horizontal relaxed legs + black shoes (x=35..538), keeping coat overlap clean behind hip
    legs_poly = poly_mask(h, w, [
        (35, 385), (538, 385), (546, 585), (35, 585)
    ])
    legs_mask = fg & legs_poly & (~tail_mask)
    legs_rgba = rgba.copy()
    legs_rgba[:, :, 3] = np.minimum(legs_rgba[:, :, 3], (smooth_alpha(legs_mask, 0.7) * 255).astype(np.uint8))

    # 5. `die_prone_body`: full collapsed torso + coat + skirt + plushie + bowed head + far arm + right floor curls
    tail_carve = poly_mask(h, w, [(255, 220), (528, 250), (522, 312), (255, 360)])
    # Dilate arml_mask slightly OUTSIDE corset silhouette (keeps sleeve from ghosting on empty air), keep fur collar overlap
    arml_carve = (cv2.dilate(arml_mask.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0) & (~poly_mask(h, w, [(840, 355), (925, 355), (925, 415), (840, 415)]))
    # Carve only high floating tips above coat/hip contour (with 3px extra pad so no outer hair line sliver remains behind curl!)
    waterfall_raw = hair_mask & poly_mask(h, w, [(615, 215), (1040, 215), (1040, 312), (860, 305), (740, 282), (615, 280)])
    waterfall_carve = cv2.dilate(waterfall_raw.astype(np.uint8), np.ones((7, 7), np.uint8)) > 0
    body_mask = fg & (~tail_carve) & (~legs_poly | poly_mask(h, w, [(495, 325), (575, 325), (575, 585), (495, 585)]))
    body_mask = body_mask & (~arml_carve) & (~waterfall_carve)

    # Fill 100% of interior coat/skirt zone under arm_l matching actual white coat hem curve (705,546)->(772,526)->(836,466)
    body_clean_roi = poly_mask(h, w, [(752, 388), (870, 388), (860, 435), (836, 466), (772, 526), (705, 546)])
    coat_patch = arml_carve & body_clean_roi
    lum = (rgba[:, :, 0].astype(np.float32) + rgba[:, :, 1].astype(np.float32) + rgba[:, :, 2].astype(np.float32)) / 3.0
    body_eroded = cv2.erode(body_mask.astype(np.uint8), np.ones((7, 7), np.uint8)) > 0
    coat_src = body_eroded & (lum > 195.0) & poly_mask(h, w, [(680, 380), (865, 380), (825, 485), (680, 515)])
    body_canvas = inpaint_hole(rgba, coat_patch, coat_src)

    d_body = cv2.distanceTransform((~body_mask).astype(np.uint8), cv2.DIST_L2, 5)
    hair_seam_band = waterfall_carve & (d_body <= 10.0) & poly_mask(h, w, [(745, 290), (1030, 295), (1030, 365), (745, 355)])
    shoulder_src = body_eroded & poly_mask(h, w, [(735, 305), (1030, 310), (1030, 405), (735, 405)])
    body_canvas = inpaint_hole(body_canvas, hair_seam_band, shoulder_src)

    body_final_mask = body_mask | coat_patch | hair_seam_band
    body_rgba = body_canvas.copy()
    body_rgba[:, :, 3] = np.minimum(body_rgba[:, :, 3], (smooth_alpha(body_final_mask, 0.75) * 255).astype(np.uint8))

    parts_meta = {}
    parts_meta["die_prone_legs"] = crop_save("die_prone_legs", legs_rgba, (505.0, 475.0))
    parts_meta["die_prone_tail_top"] = crop_save("die_prone_tail_top", tail_rgba, (520.0, 290.0))
    parts_meta["die_prone_body"] = crop_save("die_prone_body", body_rgba, (820.0, 450.0))
    parts_meta["die_prone_arm_l"] = crop_save("die_prone_arm_l", arml_rgba, (868.0, 392.0))
    parts_meta["die_prone_hair_drape"] = crop_save("die_prone_hair_drape", hair_rgba, (1070.0, 296.0))

    META_OUT.write_text(json.dumps(parts_meta, indent=2), encoding="utf-8")

    # Parts contact sheet
    sheet = Image.new("RGBA", (960, 540), (22, 26, 38, 255))
    dr = ImageDraw.Draw(sheet)
    order = ["die_prone_legs", "die_prone_tail_top", "die_prone_body", "die_prone_arm_l", "die_prone_hair_drape"]
    for idx, pid in enumerate(order):
        im = Image.open(TEX_DIR / f"{pid}.png")
        col, row = idx % 3, idx // 3
        x0, y0 = col * 320, row * 270
        dr.rectangle([x0 + 2, y0 + 2, x0 + 317, y0 + 267], outline=(70, 90, 125, 255))
        s = min(296.0 / im.width, 224.0 / im.height)
        nw, nh = max(1, int(im.width * s)), max(1, int(im.height * s))
        sheet.alpha_composite(im.resize((nw, nh), Image.Resampling.LANCZOS), (x0 + (320 - nw) // 2, y0 + 30 + (236 - nh) // 2))
        dr.text((x0 + 8, y0 + 6), f"{pid} ({im.width}x{im.height})", fill=(235, 240, 255, 255))
    sheet.save(SHEET_OUT)

    # Composed gravity-settled mockup!
    comp = Image.new("RGBA", (1400, 760), (22, 26, 38, 255))
    cx0, cy0 = 700, 620

    def paste_rot(pid: str, deg: float, dpos: tuple[float, float] = (0.0, 0.0)) -> None:
        m = parts_meta[pid]
        im = Image.open(TEX_DIR / f"{pid}.png")
        rw, rh = int(im.width * PRONE_SCALE), int(im.height * PRONE_SCALE)
        im_s = im.resize((rw, rh), Image.Resampling.LANCZOS)
        ox, oy = m["sprite_offset"]
        piv_in_x = -ox * PRONE_SCALE
        piv_in_y = -oy * PRONE_SCALE
        pad_c = 400
        tmp = Image.new("RGBA", (rw + pad_c * 2, rh + pad_c * 2), (0, 0, 0, 0))
        tmp.alpha_composite(im_s, (pad_c, pad_c))
        rot = tmp.rotate(-deg, resample=Image.Resampling.BICUBIC, center=(pad_c + piv_in_x, pad_c + piv_in_y))
        px = int(round(cx0 + m["rig_pos"][0] + dpos[0] - (pad_c + piv_in_x)))
        py = int(round(cy0 + m["rig_pos"][1] + dpos[1] - (pad_c + piv_in_y)))
        comp.alpha_composite(rot, (px, py))

    paste_rot("die_prone_legs", 0.0, (0, 10))
    paste_rot("die_prone_body", 0.0, (0, 12))
    paste_rot("die_prone_tail_top", -30.0, (-2, 16))
    paste_rot("die_prone_arm_l", -7.5, (-2, 11))
    paste_rot("die_prone_hair_drape", -4.0, (0, 2))
    cdr = ImageDraw.Draw(comp)
    cdr.line([(80, cy0), (1320, cy0)], fill=(255, 220, 110, 140), width=1)
    cdr.text((90, cy0 + 6), "y_rig = 0.0 floor plane", fill=(255, 220, 110, 220))
    comp.save(COMPOSED_OUT)
    print("Saved cleaned prone parts sheet & composed check!")


if __name__ == "__main__":
    main()
