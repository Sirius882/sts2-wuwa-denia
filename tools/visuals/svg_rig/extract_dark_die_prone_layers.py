"""Extract gravity-collapsed, face-down, hair-draped Prone Dark Denia layers for Stage 2 of `die` animation.

Produces 5 clean articulated Stage-2 RGBA layers in `images/code_anim/denia_dark/`:
- `die_prone_legs.png`: relaxed prone cosmic-tights legs + crisscross dark shoes resting flat along floor
- `die_prone_tail_top.png`: upper hip dark diamond swallowtail pivoted cleanly to droop downward by gravity
- `die_prone_body.png`: collapsed dark corset dress, chain, bow, red gem, skirt ruffles, far bent arm, face-down bowed head, and floor curls
  (with shoulder/corset behind near arm cleanly inpainted and bowed cheek shaded naturally)
- `die_prone_arm_l.png`: isolated near foreground left bare shoulder + cross armband + cyan starry forearm settling cleanly onto floor
- `die_prone_hair_drape.png`: cascading twilight-violet/cyan shoulder & back hair waterfall draping OVER back/torso onto ground

Also saves `dark_die_prone_parts_sheet.png` and `dark_die_prone_composed_check.png` for visual verification.
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

SRC_PATH = Path(r"C:\Users\qhd\.gemini\antigravity\brain\f4a3a47e-0b07-4d38-894e-d3be79de3cef\dark_denia_prone_master_v2_1796296281773.jpg")
TEX_DIR = Path(r"e:\STS2_mod\myModresources\denia\images\code_anim\denia_dark")
SHEET_OUT = Path(r"E:\STS2_mod\.cache\rig_preview\dark_die_prone_parts_sheet.png")
COMPOSED_OUT = Path(r"E:\STS2_mod\.cache\rig_preview\dark_die_prone_composed_check.png")
META_OUT = Path(r"E:\STS2_mod\.cache\dark_die_prone_parts.json")

PRONE_SCALE = 0.88
ORIGIN_SRC_X = 720.0
ORIGIN_SRC_Y = 582.0


def poly_mask(h: int, w: int, pts: list[tuple[float, float]]) -> np.ndarray:
    m = np.zeros((h, w), dtype=np.uint8)
    cv2.fillPoly(m, [np.array([(int(round(x)), int(round(y))) for x, y in pts], dtype=np.int32)], 1)
    return m.astype(bool)


def smooth_alpha(mask: np.ndarray, sig: float = 0.7) -> np.ndarray:
    return np.clip(cv2.GaussianBlur(mask.astype(np.float32), (0, 0), sig), 0.0, 1.0)


def inpaint_hole(rgba: np.ndarray, fill_mask: np.ndarray, valid_src: np.ndarray) -> np.ndarray:
    """Cleanly fill `fill_mask` purely from `valid_src` via Voronoi + gentle blur."""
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
    # Verified enclosed background/hair/swallowtail holes ONLY (never chest bow or white dress ruffles!)
    hole_pts = [
        (745, 250), (872, 288), (355, 281), (605, 297),
        (669, 309), (765, 324), (785, 357), (1319, 525),
        (1108, 566), (423, 567),
    ]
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
    """Gentle warm shadow along bowed cheek resting against far forearm."""
    out = rgba.copy()
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    in_cheek = (xx >= 975) & (xx <= 1055) & (yy >= 445) & (yy <= 505) & (out[:, :, 3] > 60)
    r, g, b = out[:, :, 0].astype(np.float32), out[:, :, 1].astype(np.float32), out[:, :, 2].astype(np.float32)
    is_skin = in_cheek & (r > 205) & ((r - b) > 15) & ((r - g) > 8)

    shadow = np.clip((yy - 468.0) / 20.0, 0.0, 1.0) * 0.26
    col = out[:, :, :3].astype(np.float32)
    shad_c = np.array([196.0, 134.0, 146.0], dtype=np.float32)
    w_s = np.where(is_skin, shadow, 0.0)[:, :, None]
    col = col * (1.0 - w_s) + shad_c[None, None, :] * w_s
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
        "png": f"res://images/code_anim/denia_dark/{part_id}.png",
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

    # 1. `die_prone_tail_top`: upper hip dark swallowtail (`x=268..524, y=240..338`)
    tail_poly = poly_mask(h, w, [
        (265, 238), (524, 258), (526, 294), (410, 315), (275, 340)
    ])
    tail_mask = fg & tail_poly
    tail_rgba = rgba.copy()
    tail_rgba[:, :, 3] = np.minimum(tail_rgba[:, :, 3], (smooth_alpha(tail_mask, 0.7) * 255).astype(np.uint8))

    # 2. `die_prone_arm_l`: verified surgical polygon from `zoom_dark_prone_arm.png`!
    # Hugs bare shoulder (`875, 376`..`944, 386`) -> cross armband -> elbow (`804, 520`) -> forearm (`846, 514`..`1084, 582`),
    # completely clear of far blue hand (`935..1030, 476..525`), chest red gem (`890, 502`), and white bow (`818, 475`)!
    arml_poly = poly_mask(h, w, [
        (868, 378), (944, 382), (942, 410), (914, 444), (882, 478),
        (850, 514), (898, 524), (952, 538), (1004, 546), (1054, 558),
        (1086, 582), (1082, 598), (996, 594), (918, 578), (838, 558),
        (798, 532), (802, 504), (822, 452), (848, 405)
    ])
    arml_mask = fg & arml_poly
    arml_rgba = rgba.copy()
    arml_rgba[:, :, 3] = np.minimum(arml_rgba[:, :, 3], (smooth_alpha(arml_mask, 0.7) * 255).astype(np.uint8))

    # 3. `die_prone_hair_drape`: violet-cyan back/shoulder hair waterfall draping over upper torso (`x=580..1125, y=220..365`)
    hair_poly = poly_mask(h, w, [
        (580, 325), (610, 255), (690, 225), (815, 222), (955, 275),
        (1045, 258), (1120, 272), (1115, 340), (1020, 345), (955, 355),
        (892, 376), (845, 386), (765, 368), (695, 352), (620, 340)
    ])
    hair_mask = fg & hair_poly
    hair_rgba = rgba.copy()
    hair_rgba[:, :, 3] = np.minimum(hair_rgba[:, :, 3], (smooth_alpha(hair_mask, 0.8) * 255).astype(np.uint8))

    # 4. `die_prone_legs`: horizontal cosmic-tights legs + shoes + bottom swallowtails (`x=35..575, y=408..602`), cleanly tucked behind body skirt
    legs_poly = poly_mask(h, w, [
        (35, 408), (578, 408), (578, 602), (35, 602)
    ])
    legs_mask = fg & legs_poly & (~tail_mask)
    legs_rgba = rgba.copy()
    legs_rgba[:, :, 3] = np.minimum(legs_rgba[:, :, 3], (smooth_alpha(legs_mask, 0.7) * 255).astype(np.uint8))

    # 5. `die_prone_body`: full dress, ruffles, chains, gem, bow, head, far arm, floor curls!
    # Keep overlap with `legs` cleanly behind ruffles (`x >= 505`, NEVER leaving stray floor tail strips at x < 505!).
    tail_carve = poly_mask(h, w, [(262, 234), (518, 254), (518, 302), (262, 346)])
    far_hand_protect = poly_mask(h, w, [
        (916, 468), (1040, 468), (1040, 518), (956, 522), (928, 534), (912, 526)
    ])
    # Carve STRICTLY deep interior of `arml_mask` below y=418 so `body` cleanly tucks UNDER `arm_l` seams with ZERO void!
    arml_carve = (cv2.erode(arml_mask.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0) & (~far_hand_protect) & poly_mask(h, w, [
        (782, 418), (1110, 418), (1110, 612), (782, 612)
    ])
    waterfall_raw = hair_mask & poly_mask(h, w, [(578, 215), (1055, 215), (1055, 296), (880, 296), (745, 286), (578, 295)])
    waterfall_carve = cv2.dilate(waterfall_raw.astype(np.uint8), np.ones((7, 7), np.uint8)) > 0

    body_mask = fg & (~tail_carve) & (~legs_poly | poly_mask(h, w, [(505, 330), (600, 330), (600, 605), (505, 605)]))
    body_mask = body_mask & (~arml_carve) & (~waterfall_carve)

    # Gentle hair edge fill behind carved waterfall crest (`y=270..320`)
    body_eroded = cv2.erode(body_mask.astype(np.uint8), np.ones((7, 7), np.uint8)) > 0
    d_body = cv2.distanceTransform((~body_mask).astype(np.uint8), cv2.DIST_L2, 5)
    hair_seam_band = waterfall_carve & (d_body <= 8.0) & poly_mask(h, w, [(745, 268), (1050, 274), (1050, 332), (745, 326)])
    shoulder_src = body_eroded & poly_mask(h, w, [(735, 285), (1050, 290), (1050, 390), (735, 390)])
    body_canvas = inpaint_hole(rgba, hair_seam_band, shoulder_src)

    body_final_mask = body_mask | hair_seam_band
    # Drop stray <=18px alpha islands (e.g. tiny outline speck under lower forearm/floor)
    _, cc_lbl, cc_st, _ = cv2.connectedComponentsWithStats(body_final_mask.astype(np.uint8))
    keep_cc = np.where(cc_st[:, cv2.CC_STAT_AREA] >= 35)[0]
    body_final_mask = body_final_mask & np.isin(cc_lbl, keep_cc)
    body_rgba = body_canvas.copy()
    body_rgba[:, :, 3] = np.minimum(body_rgba[:, :, 3], (smooth_alpha(body_final_mask, 0.75) * 255).astype(np.uint8))

    parts_meta = {}
    parts_meta["die_prone_legs"] = crop_save("die_prone_legs", legs_rgba, (525.0, 485.0))
    parts_meta["die_prone_tail_top"] = crop_save("die_prone_tail_top", tail_rgba, (515.0, 278.0))
    parts_meta["die_prone_body"] = crop_save("die_prone_body", body_rgba, (840.0, 470.0))
    parts_meta["die_prone_arm_l"] = crop_save("die_prone_arm_l", arml_rgba, (910.0, 404.0))
    parts_meta["die_prone_hair_drape"] = crop_save("die_prone_hair_drape", hair_rgba, (1088.0, 308.0))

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

    paste_rot("die_prone_legs", 0.0, (0, 12))
    paste_rot("die_prone_body", 0.0, (0, 12))
    paste_rot("die_prone_tail_top", -22.0, (-2, 14))
    paste_rot("die_prone_arm_l", -1.5, (0, 12))
    paste_rot("die_prone_hair_drape", -4.0, (0, 3))
    cdr = ImageDraw.Draw(comp)
    cdr.line([(80, cy0), (1320, cy0)], fill=(255, 220, 110, 140), width=1)
    cdr.text((90, cy0 + 6), "y_rig = 0.0 floor plane", fill=(255, 220, 110, 220))
    comp.save(COMPOSED_OUT)
    print("Saved cleaned Dark prone parts sheet & composed check!")


if __name__ == "__main__":
    main()
