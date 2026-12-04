"""Build articulated Stage-1 fall limb parts + check seam quality for `die` animation.

Extracts clean `die_leg_r_thigh`, `die_leg_r_calf`, `die_leg_l_thigh`, `die_leg_l_calf`,
and trimmed `die_upper_arm_r`, `die_forearm_r` from existing 2x HD RGBA layers in `denia_pink/`
WITHOUT touching or regressing any of the standing/combat sprites used by the other 6 animations.
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image, ImageDraw

SPEC_PATH = Path(r"e:\STS2_mod\myModresources\denia\tools\visuals\svg_rig\pink_rig_spec.json")
TEX_DIR = Path(r"e:\STS2_mod\myModresources\denia\images\code_anim\denia_pink")
PREVIEW_OUT = Path(r"E:\STS2_mod\.cache\rig_preview\die_stage1_parts_sheet.png")


def poly_rig(w: int, h: int, bx: float, by: float, ov: float, pts: list[tuple[float, float]]) -> np.ndarray:
    m = np.zeros((h, w), dtype=np.uint8)
    spts = [(int(round((rx - bx) * ov)), int(round((ry - by) * ov))) for rx, ry in pts]
    cv2.fillPoly(m, [np.array(spts, dtype=np.int32)], 1)
    return m.astype(bool)


def crop_part(part_id: str, rgba: np.ndarray, src_bbox: list[float], ov: float, pad: int = 4) -> dict:
    ys, xs = np.where(rgba[:, :, 3] > 3)
    if len(xs) == 0:
        raise RuntimeError(f"Empty {part_id}")
    h, w = rgba.shape[:2]
    p = pad * int(ov)
    x0 = max(0, ((int(xs.min()) - p) // int(ov)) * int(ov))
    y0 = max(0, ((int(ys.min()) - p) // int(ov)) * int(ov))
    x1 = min(w, ((int(xs.max()) + 1 + p + int(ov) - 1) // int(ov)) * int(ov))
    y1 = min(h, ((int(ys.max()) + 1 + p + int(ov) - 1) // int(ov)) * int(ov))
    crop = rgba[y0:y1, x0:x1]
    Image.fromarray(crop, "RGBA").save(TEX_DIR / f"{part_id}.png")
    bbox = [
        src_bbox[0] + float(x0) / ov,
        src_bbox[1] + float(y0) / ov,
        float(x1 - x0) / ov,
        float(y1 - y0) / ov,
    ]
    return {"id": part_id, "png": f"res://images/code_anim/denia_pink/{part_id}.png", "bbox": bbox, "size": [x1 - x0, y1 - y0]}


def soft_edge(mask: np.ndarray, blur_sig: float = 0.7) -> np.ndarray:
    return cv2.GaussianBlur(mask.astype(np.float32), (0, 0), blur_sig)


def keep_largest(mask: np.ndarray, min_area: int = 80) -> np.ndarray:
    num, labels, stats, _ = cv2.connectedComponentsWithStats(mask.astype(np.uint8))
    if num <= 1:
        return np.zeros_like(mask, dtype=bool)
    areas = stats[1:, cv2.CC_STAT_AREA]
    best = 1 + int(np.argmax(areas))
    if stats[best, cv2.CC_STAT_AREA] < min_area:
        return np.zeros_like(mask, dtype=bool)
    return labels == best


def main() -> None:
    spec = json.loads(SPEC_PATH.read_text(encoding="utf-8"))
    ov = float(spec["oversample"])

    # 1. Load `legs_base.png`
    lb_info = spec["parts"]["legs_base"]
    bx, by, bw, bh = lb_info["bbox"]
    lb_arr = np.array(Image.open(TEX_DIR / "legs_base.png").convert("RGBA"))
    lh, lw = lb_arr.shape[:2]
    gy, gx = np.mgrid[0:lh, 0:lw]
    ry = by + (gy.astype(np.float32) + 0.5) / ov
    rx = bx + (gx.astype(np.float32) + 0.5) / ov
    lb_fg = lb_arr[:, :, 3] > 20

    # Exact measured dark inner crease separating viewer-left leg (LegR) and front leg (LegL):
    # y=-455:41.2, y=-420:41.0, y=-390:39.8, y=-365:39.2, y=-340:35.5, y=-310:15.8, y=-280:1.0, y=-250:-9.0, y=-220:-16.0
    seam_poly_r = poly_rig(lw, lh, bx, by, ov, [
        (-145, -510), (41.5, -510), (41.0, -455), (41.0, -420), (39.8, -390), (39.2, -365),
        (35.0, -340), (15.0, -310), (0.8, -280), (-9.0, -250), (-16.0, -220), (-35.0, -160), (-45.0, 10), (-145, 10)
    ])
    legr_mask = lb_fg & seam_poly_r
    legl_mask = lb_fg & (~seam_poly_r)

    # Knee pivots: R=(-14, -338), L=(+38, -338) with circular overlap caps for gap-free bending
    dr_knee = np.sqrt((rx - (-14.0)) ** 2 + (ry - (-338.0)) ** 2)
    legr_thigh_mask = keep_largest(legr_mask & ((ry <= -332.0) | (dr_knee <= 29.0)) & (ry >= -472.0))
    legr_calf_mask = keep_largest(legr_mask & ((ry >= -346.0) | (dr_knee <= 29.0)))

    dl_knee = np.sqrt((rx - 38.0) ** 2 + (ry - (-338.0)) ** 2)
    legl_thigh_mask = keep_largest(legl_mask & ((ry <= -332.0) | (dl_knee <= 30.0)) & (ry >= -472.0))
    legl_calf_mask = keep_largest(legl_mask & ((ry >= -346.0) | (dl_knee <= 30.0)))

    def masked_rgba(src: np.ndarray, m: np.ndarray) -> np.ndarray:
        out = src.copy()
        w_m = np.clip(soft_edge(m, 0.8), 0.0, 1.0)
        out[:, :, 3] = np.clip(out[:, :, 3].astype(np.float32) * w_m, 0, 255).astype(np.uint8)
        return out

    new_parts = {}
    new_parts["die_thigh_r"] = crop_part("die_thigh_r", masked_rgba(lb_arr, legr_thigh_mask), lb_info["bbox"], ov)
    new_parts["die_calf_r"] = crop_part("die_calf_r", masked_rgba(lb_arr, legr_calf_mask), lb_info["bbox"], ov)
    new_parts["die_thigh_l"] = crop_part("die_thigh_l", masked_rgba(lb_arr, legl_thigh_mask), lb_info["bbox"], ov)
    new_parts["die_calf_l"] = crop_part("die_calf_l", masked_rgba(lb_arr, legl_calf_mask), lb_info["bbox"], ov)

    # 2. Load `arm_r.png` and strictly remove diagonal coat hem sliver below sleeve cuff & back hair shadow!
    ar_info = spec["parts"]["arm_r"]
    abx, aby, abw, abh = ar_info["bbox"]
    ar_arr = np.array(Image.open(TEX_DIR / "arm_r.png").convert("RGBA"))
    ah, aw = ar_arr.shape[:2]
    agy, agx = np.mgrid[0:ah, 0:aw]
    ary = aby + (agy.astype(np.float32) + 0.5) / ov
    arx = abx + (agx.astype(np.float32) + 0.5) / ov
    ar_fg = ar_arr[:, :, 3] > 20

    is_red_glove = (ar_arr[:, :, 0].astype(np.float32) - ar_arr[:, :, 2].astype(np.float32) > 22.0) & (ar_arr[:, :, 0] > 75)
    is_glove_border = cv2.dilate(is_red_glove.astype(np.uint8), np.ones((9, 9), np.uint8)) > 0
    in_hand_zone = (ary > -576.0)
    clean_armr_poly = ar_fg & poly_rig(aw, ah, abx, aby, ov, [
        (-125, -862), (-70, -862), (-68, -735), (-82, -610), (-118, -572),
        (-136, -558), (-150, -488), (-200, -488), (-212, -595), (-186, -685), (-145, -765), (-135, -810)
    ]) & ((~in_hand_zone) | is_glove_border)
    clean_armr_poly = keep_largest(clean_armr_poly)

    # Split at elbow pivot (-128, -722) with smooth 22px overlap cap!
    d_elbow = np.sqrt((arx - (-128.0)) ** 2 + (ary - (-722.0)) ** 2)
    upper_mask = keep_largest(clean_armr_poly & ((ary <= -715.0) | (d_elbow <= 22.0)))
    fore_mask = keep_largest(clean_armr_poly & ((ary >= -730.0) | (d_elbow <= 22.0)))
    new_parts["die_upper_arm_r"] = crop_part("die_upper_arm_r", masked_rgba(ar_arr, upper_mask), ar_info["bbox"], ov)
    new_parts["die_forearm_r"] = crop_part("die_forearm_r", masked_rgba(ar_arr, fore_mask), ar_info["bbox"], ov)

    # Save visual contact sheet of extracted Stage-1 die limbs
    sheet = Image.new("RGBA", (960, 480), (22, 26, 38, 255))
    dr = ImageDraw.Draw(sheet)
    items = ["die_thigh_r", "die_calf_r", "die_thigh_l", "die_calf_l", "die_upper_arm_r", "die_forearm_r"]
    for idx, pid in enumerate(items):
        im = Image.open(TEX_DIR / f"{pid}.png")
        col, row = idx % 3, idx // 3
        x0, y0 = col * 320, row * 240
        dr.rectangle([x0 + 2, y0 + 2, x0 + 317, y0 + 237], outline=(70, 90, 125, 255))
        s = min(290.0 / im.width, 196.0 / im.height)
        nw, nh = max(1, int(im.width * s)), max(1, int(im.height * s))
        sheet.alpha_composite(im.resize((nw, nh), Image.Resampling.LANCZOS), (x0 + (320 - nw) // 2, y0 + 28 + (210 - nh) // 2))
        dr.text((x0 + 8, y0 + 6), f"{pid} ({im.width}x{im.height})", fill=(235, 240, 255, 255))
    sheet.save(PREVIEW_OUT)

    # Also store metadata in e:/STS2_mod/.cache/die_extra_parts.json (does not mutate pink_rig_spec until ready)
    Path(r"E:\STS2_mod\.cache\die_stage1_parts.json").write_text(json.dumps(new_parts, indent=2), encoding="utf-8")
    print("Extracted 6 Stage-1 die limb parts ->", PREVIEW_OUT)


if __name__ == "__main__":
    main()
