"""Generate clean articulated Dark Denia left-arm parts (`atk_upper_arm_l`, `atk_forearm_l`)
plus behind-back right & left arm parts (`low_hp_back_arm_r`, `low_hp_back_arm_l`) directly
from verified original Dark Denia art (`die_upper_arm_r.png` & `die_forearm_r.png`).

Because these parts derive pixel-for-pixel from Dark Denia's authentic cel linework,
skin shading gradient, jagged 5-cross upper-arm band, glowing cyan handprint motif,
silver wrist cuff, and starry galaxy gloves, they integrate 100% seamlessly at every angle:
- `low_hp_back_arm_r` / `low_hp_back_arm_l`: behind-torso shoulder/upper-arm segments
  pulling backward behind her waist for `low_health_loop` ("双手背在背后")
- `atk_upper_arm_l` / `atk_forearm_l`: full articulated 2-bone left arm (`ShoulderL`
  -> `AtkElbowL`) matching `DieFallArmR` (`ArmR` -> `DieElbowR`) for wide overhead
  leap & forward-downward dual-arm swing in `attack`.
"""

from __future__ import annotations

import json
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(r"e:\STS2_mod\myModresources\denia")
DARK_DIR = ROOT / "images" / "code_anim" / "denia_dark"
CACHE = Path(r"e:\STS2_mod\.cache")


def crop_tight_pivot(im: Image.Image, pivot_in_im: tuple[float, float], target_world_pivot: tuple[float, float], pid: str, pad: int = 8) -> tuple[Image.Image, dict]:
    arr = np.array(im)
    ys, xs = np.nonzero(arr[..., 3] > 4)
    h, w = arr.shape[:2]
    x0 = max(0, ((int(xs.min()) - pad) // 2) * 2)
    y0 = max(0, ((int(ys.min()) - pad) // 2) * 2)
    x1 = min(w, ((int(xs.max()) + 1 + pad + 1) // 2) * 2)
    y1 = min(h, ((int(ys.max()) + 1 + pad + 1) // 2) * 2)
    crop = Image.fromarray(arr[y0:y1, x0:x1], mode="RGBA")
    crop.save(DARK_DIR / f"{pid}.png")

    # Local bbox relative to `target_world_pivot` at 2x oversample
    px_in_crop = pivot_in_im[0] - x0
    py_in_crop = pivot_in_im[1] - y0
    wx0 = target_world_pivot[0] - px_in_crop / 2.0
    wy0 = target_world_pivot[1] - py_in_crop / 2.0
    bb = [round(wx0, 2), round(wy0, 2), round(crop.width / 2.0, 2), round(crop.height / 2.0, 2)]
    return crop, {
        "id": pid,
        "png": f"res://images/code_anim/denia_dark/{pid}.png",
        "bbox": bb,
        "pivot": [target_world_pivot[0], target_world_pivot[1]],
        "size": [crop.width, crop.height],
    }


def mirror_part(src_pid: str, src_info: dict, src_pivot_world: tuple[float, float]) -> tuple[Image.Image, tuple[float, float]]:
    im = Image.open(DARK_DIR / f"{src_pid}.png").convert("RGBA")
    bb = src_info["bbox"]
    # Pivot pixel coords inside src image (oversample=2.0)
    piv_x = (src_pivot_world[0] - bb[0]) * 2.0
    piv_y = (src_pivot_world[1] - bb[1]) * 2.0
    mir = im.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    new_piv_x = im.width - piv_x
    return mir, (new_piv_x, piv_y)


def main() -> None:
    s1 = json.load(open(CACHE / "dark_die_stage1_parts.json", encoding="utf-8"))
    meta: dict[str, dict] = {}
    panels = []

    # 1. `atk_upper_arm_l`: horizontally mirrored clean `die_upper_arm_r` bound to `ShoulderL (104, -813)`
    # Keep slight inward shoulder tuck (`world pivot=(94, -824)`) matching right corset strap on `torso.png`!
    sh_l_world = (94.0, -824.0)
    el_l_world = (129.0, -675.0)  # Exact mirrored vector `(+35, +149)` matching Right `(-35, +149)`!
    u_mir, u_piv = mirror_part("die_upper_arm_r", s1["die_upper_arm_r"], (-60.0, -871.0))
    crop_ul, info_ul = crop_tight_pivot(u_mir, u_piv, sh_l_world, "atk_upper_arm_l")
    meta["atk_upper_arm_l"] = info_ul
    panels.append(("atk_upper_arm_l", crop_ul))

    # 2. `atk_forearm_l`: horizontally mirrored clean `die_forearm_r` bound to `AtkElbowL (129, -675)`
    f_mir, f_piv = mirror_part("die_forearm_r", s1["die_forearm_r"], (-95.0, -722.0))
    crop_fl, info_fl = crop_tight_pivot(f_mir, f_piv, el_l_world, "atk_forearm_l")
    meta["atk_forearm_l"] = info_fl
    panels.append(("atk_forearm_l", crop_fl))

    # 3. `low_hp_back_arm_r`: clean slightly longer behind-back upper arm (`ShoulderR (-60, -871)`)
    #    extending past elbow bevel (`y=-708`) so when rotated INWARD (-19deg) the wrist tucks 100% behind torso!
    u_r_im = Image.open(DARK_DIR / "die_upper_arm_r.png").convert("RGBA")
    r_bb = s1["die_upper_arm_r"]["bbox"]
    r_piv = ((-60.0 - r_bb[0]) * 2.0, (-871.0 - r_bb[1]) * 2.0)
    u_r_arr = np.array(u_r_im).astype(np.float32)
    h_r, w_r, _ = u_r_arr.shape
    ys_r, xs_r = np.mgrid[0:h_r, 0:w_r]
    rx_r = r_bb[0] + xs_r / 2.0
    ry_r = r_bb[1] + ys_r / 2.0
    # Soft rounded shoulder cap at very top + diagonal bottom feather behind waist
    cap_dist = np.clip((ry_r - (-882.0)) / 8.0, 0.0, 1.0)
    cut_y = -712.0 - np.clip((-rx_r - 85.0) * 0.40, 0.0, 20.0)
    u_r_arr[..., 3] *= np.clip((cut_y - ry_r) / 16.0, 0.0, 1.0) * cap_dist
    crop_br, info_br = crop_tight_pivot(Image.fromarray(u_r_arr.astype(np.uint8), "RGBA"), r_piv, (-60.0, -871.0), "low_hp_back_arm_r")
    meta["low_hp_back_arm_r"] = info_br
    panels.append(("low_hp_back_arm_r", crop_br))

    # 4. `low_hp_back_arm_l`: subtly dimmed far-side upper arm (`low_hp_back_arm_r` mirrored at `ShoulderL (88, -818)`, tucked BEHIND `torso`!)
    bl_im = crop_br.transpose(Image.Transpose.FLIP_LEFT_RIGHT)
    bl_piv = (crop_br.width - (info_br["pivot"][0] - info_br["bbox"][0]) * 2.0, (info_br["pivot"][1] - info_br["bbox"][1]) * 2.0)
    # Softly shade by 9% cooler behind-torso ambient depth
    bl_arr = np.array(bl_im).astype(np.float32)
    bl_arr[..., :3] *= np.array([0.91, 0.90, 0.96])[None, None, :]
    crop_bl, info_bl = crop_tight_pivot(Image.fromarray(np.clip(bl_arr, 0, 255).astype(np.uint8), "RGBA"), bl_piv, (88.0, -818.0), "low_hp_back_arm_l")
    meta["low_hp_back_arm_l"] = info_bl
    panels.append(("low_hp_back_arm_l", crop_bl))

    meta["anchors"] = {
        "atk_shl_world": list(sh_l_world),
        "atk_elbl_world": list(el_l_world),
    }
    (CACHE / "dark_combat_arm_parts.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print("Wrote 4 Dark combat arm parts ->", CACHE / "dark_combat_arm_parts.json")

    cw, ch = 260, 420
    sheet = Image.new("RGBA", (cw * 4, ch), (18, 22, 34, 255))
    for i, (pid, im) in enumerate(panels):
        tile = Image.new("RGBA", (cw, ch), (18, 22, 34, 255))
        sc = min((cw - 24) / im.width, (ch - 56) / im.height)
        rim = im.resize((max(1, int(im.width * sc)), max(1, int(im.height * sc))), Image.Resampling.LANCZOS)
        tile.alpha_composite(rim, ((cw - rim.width) // 2, 42 + (ch - 50 - rim.height) // 2))
        ImageDraw.Draw(tile).text((10, 8), f"{pid}\n{meta[pid]['size']}", fill=(205, 238, 255, 255))
        sheet.alpha_composite(tile, (i * cw, 0))
    sheet.save(CACHE / "rig_preview" / "dark_combat_arms_sheet.png")
    print("Saved sheet ->", CACHE / "rig_preview" / "dark_combat_arms_sheet.png")


if __name__ == "__main__":
    main()
