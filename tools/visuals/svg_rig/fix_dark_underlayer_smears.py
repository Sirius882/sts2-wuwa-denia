"""Surgical cleanup of baked scanline smear & duplicated shoulder/sleeve artifacts hidden
behind standing `arm_r` / `arm_l` in `hair_back.png` and `skirt_front.png`.

Preserves 100% of original image dimensions, bboxes, `dark_rig_spec.json` alignments,
and standing `idle_loop` pixels while preventing stripes from peeking out during
articulated combat animations (`low_health_loop`, `attack`, `hurt`, `die`).
"""

from __future__ import annotations

import json
from pathlib import Path

import cv2
import numpy as np
from PIL import Image

ROOT = Path(r"e:\STS2_mod\myModresources\denia")
DARK_DIR = ROOT / "images" / "code_anim" / "denia_dark"
SPEC = json.load(open(ROOT / "tools/visuals/svg_rig/dark_rig_spec.json", encoding="utf-8"))


def poly_mask(h: int, w: int, bx: float, by: float, pts: list[tuple[float, float]]) -> np.ndarray:
    m = np.zeros((h, w), dtype=np.uint8)
    px_pts = np.array([(int(round((rx - bx) * 2.0)), int(round((ry - by) * 2.0))) for rx, ry in pts], dtype=np.int32)
    cv2.fillPoly(m, [px_pts], 1)
    return m.astype(bool)


def smooth_alpha_mul(rgba: np.ndarray, kill_mask: np.ndarray, feather_px: float = 1.6) -> np.ndarray:
    out = rgba.copy()
    keep = (~kill_mask).astype(np.float32)
    if feather_px > 0.0:
        keep = np.clip(cv2.GaussianBlur(keep, (0, 0), feather_px), 0.0, 1.0)
    out[..., 3] = np.clip(out[..., 3].astype(np.float32) * keep, 0, 255).astype(np.uint8)
    return out


def clean_hair_back() -> None:
    p = SPEC["parts"]["hair_back"]
    bx, by, _, _ = p["bbox"]
    src = np.array(Image.open(DARK_DIR / "hair_back.png").convert("RGBA"))
    h, w, _ = src.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rx = bx + xs / 2.0
    ry = by + ys / 2.0

    # 1. Carve fake hollow smear horseshoe behind `arm_l` on RIGHT (`x >= 72, y in [-905..-742]`),
    #    keeping ONLY true side lock near bun/face & lower curls below y=-740!
    kill_right_smear = poly_mask(h, w, bx, by, [
        (68.0, -902.0), (175.0, -902.0), (175.0, -740.0), (138.0, -740.0), (112.0, -748.0), (76.0, -768.0), (62.0, -835.0)
    ])

    # 2. Carve ALL duplicated chest/corset/sleeve/belt fill inside `hair_back` center
    #    extending smoothly down to bottom hem (`y=-520`) behind torso & skirt_front so NO floating
    #    trapezoid shards can peek out during `attack` leap or `die`!
    kill_center_dup = poly_mask(h, w, bx, by, [
        (-86.0, -900.0), (-42.0, -922.0), (54.0, -924.0), (88.0, -892.0),
        (100.0, -520.0), (-124.0, -520.0), (-118.0, -640.0), (-92.0, -760.0)
    ])

    # 2b. Carve remaining flat dark-blue occlusion wing immediately inside left curls
    #     so only authentic fluffy violet-cyan curls remain cleanly on the left (`x < -140..-195`)
    kill_underarm_block = poly_mask(h, w, bx, by, [
        (-132.0, -764.0), (-78.0, -764.0), (-78.0, -520.0), (-214.0, -520.0),
        (-202.0, -562.0), (-170.0, -636.0), (-142.0, -706.0)
    ])

    # 3. Replace remaining subtle upper horizontal stripes strictly along upper left inner rim
    #    (`avoid painting solid straight bars down below y=-640!`)
    barcode_zone = poly_mask(h, w, bx, by, [
        (-95.0, -860.0), (-74.0, -860.0), (-116.0, -752.0), (-148.0, -660.0),
        (-174.0, -650.0), (-152.0, -715.0), (-112.0, -825.0)
    ])
    alpha_fg = src[..., 3] > 20
    paint_zone = barcode_zone & alpha_fg & (~(kill_center_dup | kill_underarm_block))

    # Vertical deep-lavender-to-shadow hair gradient blending naturally into adjacent left curl colors
    t_y = np.clip((ry + 860.0) / 300.0, 0.0, 1.0)
    top_col = np.array([72.0, 56.0, 114.0], dtype=np.float32)    # deep violet hair under shoulder
    mid_col = np.array([60.0, 48.0, 108.0], dtype=np.float32)    # midnight twilight
    bot_col = np.array([82.0, 108.0, 178.0], dtype=np.float32)   # cool cyan-lavender bottom reflection
    grad = np.where(
        (t_y < 0.55)[:, :, None],
        top_col[None, None, :] * (1.0 - t_y[:, :, None] / 0.55) + mid_col[None, None, :] * (t_y[:, :, None] / 0.55),
        mid_col[None, None, :] * (1.0 - (t_y[:, :, None] - 0.55) / 0.45) + bot_col[None, None, :] * ((t_y[:, :, None] - 0.55) / 0.45),
    )
    # Soft feather mask so painted zone blends cleanly into surrounding real painted curls
    pz_soft = np.clip(cv2.GaussianBlur(paint_zone.astype(np.float32), (0, 0), 4.0), 0.0, 1.0)
    out = src.astype(np.float32)
    out[..., :3] = out[..., :3] * (1.0 - pz_soft[:, :, None]) + grad * pz_soft[:, :, None]
    out_u8 = smooth_alpha_mul(np.clip(out, 0, 255).astype(np.uint8), kill_right_smear | kill_center_dup | kill_underarm_block, 1.6)
    Image.fromarray(out_u8, "RGBA").save(DARK_DIR / "hair_back.png")
    print("Cleaned hair_back.png smears & duplicated shoulder/arm_l!")


def clean_skirt_front() -> None:
    p = SPEC["parts"]["skirt_front"]
    bx, by, _, _ = p["bbox"]
    src = np.array(Image.open(DARK_DIR / "skirt_front.png").convert("RGBA"))
    h, w, _ = src.shape

    # Trim smeared forearm barcode along top-left hip edge (above real waist ribbon & skirt flare):
    kill_left_smear = poly_mask(h, w, bx, by, [
        (-220.0, -780.0), (-82.0, -780.0), (-84.0, -714.0), (-106.0, -686.0), (-98.0, -658.0), (-124.0, -636.0), (-145.0, -618.0), (-220.0, -618.0)
    ])
    # Trim faint stray arm_l edge on top-right (`x >= 112, y <= -692`) keeping lower waist ribbons/corset intact
    kill_right_edge = poly_mask(h, w, bx, by, [
        (114.0, -780.0), (220.0, -780.0), (220.0, -692.0), (114.0, -692.0)
    ])
    out_u8 = smooth_alpha_mul(src, kill_left_smear | kill_right_edge, 1.2)
    Image.fromarray(out_u8, "RGBA").save(DARK_DIR / "skirt_front.png")
    print("Cleaned skirt_front.png left/right arm smears!")


if __name__ == "__main__":
    clean_hair_back()
    clean_skirt_front()
