"""Segment Dark Form's standing legs & hanging right arm into articulated
Stage-1 fall limbs (`die_thigh_r`, `die_calf_r`, `die_thigh_l`, `die_calf_l`,
`die_upper_arm_r`, `die_forearm_r`) with rounded knee/elbow joint caps and trimmed
arm-backing hair slivers for `denia_dark_rig.tscn`'s `die` collapse.
"""

from pathlib import Path
import json
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(r"e:\STS2_mod\myModresources\denia")
DARK_DIR = ROOT / "images" / "code_anim" / "denia_dark"
SPEC = json.load(open(ROOT / "tools/visuals/svg_rig/dark_rig_spec.json", encoding="utf-8"))
CACHE = Path(r"e:\STS2_mod\.cache")


def crop_tight(arr: np.ndarray, bx0: float, by0: float, pad: int = 8) -> tuple[Image.Image, list[float]]:
    ys, xs = np.nonzero(arr[..., 3] > 4)
    h, w = arr.shape[:2]
    x0 = max(0, ((int(xs.min()) - pad) // 2) * 2)
    y0 = max(0, ((int(ys.min()) - pad) // 2) * 2)
    x1 = min(w, ((int(xs.max()) + 1 + pad + 1) // 2) * 2)
    y1 = min(h, ((int(ys.max()) + 1 + pad + 1) // 2) * 2)
    im = Image.fromarray(arr[y0:y1, x0:x1], mode="RGBA")
    return im, [round(bx0 + x0 / 2.0, 2), round(by0 + y0 / 2.0, 2), round((x1 - x0) / 2.0, 2), round((y1 - y0) / 2.0, 2)]


def split_legs(meta: dict) -> list[tuple[str, Image.Image, list[float]]]:
    p = SPEC["parts"]["legs_base"]
    bx, by, _, _ = p["bbox"]
    src = np.array(Image.open(DARK_DIR / "legs_base.png").convert("RGBA"))
    h, w, _ = src.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rx = bx + xs / 2.0
    ry = by + ys / 2.0

    # Inner leg separation seam from grid_dark_legs_base.png + grid_die_calf_r.png:
    # Right thigh (skin thigh) is IN FRONT of Left galaxy thigh down to y=-315;
    # below y=-260 there is a clean dark gap around x=-15..-42 before calf_l's bow at x=-28..-8!
    sep_y = np.array([-530.0, -480.0, -420.0, -370.0, -320.0, -290.0, -240.0, -180.0, -140.0, -80.0, 25.0])
    sep_x = np.array([18.0,    20.0,   34.0,   38.0,   20.0,   6.0,    -14.0,  -40.0,  -42.0,  -38.0, -36.0])
    x_sep = np.interp(ry, sep_y, sep_x)

    # Also trim minor skirt corner protrusion on far-left upper thigh (rx < -48 and ry < -385)
    trim_skirt = (rx < -50.0) & (ry < -385.0)
    a = src[..., 3].astype(np.float32)
    a = np.where(trim_skirt, 0.0, a)

    # Right leg (viewer's left: rx <= x_sep)
    w_r = np.clip((x_sep + 1.5 - rx) / 3.0, 0.0, 1.0)
    # Knee crease for Right leg: (-14, -342)
    y_knee_r = -342.0
    cap_r_th = np.hypot((rx + 18.0) / 24.0, (ry - y_knee_r) / 20.0) <= 1.0
    mask_r_th = np.maximum(np.clip((y_knee_r + 14.0 - ry) / 4.0, 0.0, 1.0), cap_r_th.astype(np.float32))
    mask_r_cf = np.maximum(np.clip((ry - (y_knee_r - 12.0)) / 4.0, 0.0, 1.0), cap_r_th.astype(np.float32))

    # Left leg (viewer's right: rx >= x_sep - overlap under right inner knee!)
    # Under inner knee (ry in [-470..-310]), extend galaxy purple thigh fill -16px LEFT behind right inner thigh
    w_l = np.clip((rx - (x_sep - 2.0)) / 3.0, 0.0, 1.0)
    y_knee_l = -342.0
    cap_l_th = np.hypot((rx - 38.0) / 24.0, (ry - y_knee_l) / 20.0) <= 1.0
    mask_l_th = np.maximum(np.clip((y_knee_l + 14.0 - ry) / 4.0, 0.0, 1.0), cap_l_th.astype(np.float32))
    mask_l_cf = np.maximum(np.clip((ry - (y_knee_l - 12.0)) / 4.0, 0.0, 1.0), cap_l_th.astype(np.float32))

    # Add deep indigo galaxy backing behind Left Thigh inner margin (-5..+38, -480..-310) so knee bend never exposes gap
    left_src = src.copy()
    bg_l = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    bgl_d = ImageDraw.Draw(bg_l)
    x_p0, y_p0 = (2.0 - bx) * 2, (-480.0 - by) * 2
    x_p1, y_p1 = (66.0 - bx) * 2, (-318.0 - by) * 2
    bgl_d.rectangle([x_p0, y_p0, x_p1, y_p1], fill=(58, 42, 128, 255))
    left_comp = np.array(Image.alpha_composite(bg_l, Image.fromarray(left_src)))
    # Restrict galaxy backing strictly within thigh band (ry in [-478..-320] & rx in [4..x_sep+8])
    in_tuck = (ry >= -478.0) & (ry <= -320.0) & (rx >= 6.0) & (rx <= x_sep + 8.0)
    left_base_a = np.where((a > 4.0) & (rx >= x_sep - 2.0), a, np.where(in_tuck, 255.0, 0.0))

    items = [
        ("die_thigh_r", src, a * w_r * mask_r_th),
        ("die_calf_r", src, a * w_r * mask_r_cf),
        ("die_thigh_l", left_comp, left_base_a * mask_l_th),
        ("die_calf_l", src, a * w_l * mask_l_cf),
    ]
    out_panels = []
    for pid, base_arr, m_a in items:
        cur = base_arr.copy()
        cur[..., 3] = np.clip(m_a, 0, 255).astype(np.uint8)
        im_crop, bb = crop_tight(cur, bx, by)
        im_crop.save(DARK_DIR / f"{pid}.png")
        meta[pid] = {"id": pid, "png": f"res://images/code_anim/denia_dark/{pid}.png", "bbox": bb, "size": list(im_crop.size)}
        out_panels.append((pid, im_crop, bb))
    return out_panels


def split_arm_r(meta: dict) -> list[tuple[str, Image.Image, list[float]]]:
    p = SPEC["parts"]["arm_r"]
    bx, by, _, _ = p["bbox"]
    src = np.array(Image.open(DARK_DIR / "arm_r.png").convert("RGBA"))
    h, w, _ = src.shape
    ys, xs = np.mgrid[0:h, 0:w]
    rx = bx + xs / 2.0
    ry = by + ys / 2.0

    # Trim dark hair/skirt/fold slivers cleanly OUTSIDE the real outer bare arm/glove cel outline (`trim_die_upper_arm_r.png` + `trim_die_forearm_r.png`):
    arm_y  = np.array([-878.0, -858.0, -830.0, -805.0, -780.0, -755.0, -730.0, -715.0, -685.0, -650.0, -622.0, -605.0, -585.0, -565.0, -540.0, -500.0])
    arm_xl = np.array([-72.0,  -78.0,  -87.0,  -92.0,  -97.0, -104.0, -114.0, -125.0, -136.0, -149.0, -157.0, -163.0, -173.0, -189.0, -197.0, -210.0])
    arm_xr = np.array([-50.0,  -51.0,  -53.0,  -56.0,  -62.0,  -69.0,  -81.0,  -86.0,  -97.0, -109.0, -120.0, -126.0, -131.0, -135.0, -145.0, -162.0])
    x_left_guard = np.interp(ry, arm_y, arm_xl)
    x_right_guard = np.interp(ry, arm_y, arm_xr)
    kill_bg = (rx < x_left_guard) | (rx > x_right_guard)
    a = np.where(kill_bg, 0.0, src[..., 3].astype(np.float32))

    # Split cleanly at elbow (-95.0, -722.0) with rounded skin elbow cap!
    y_elb = -722.0
    cap_el = np.hypot((rx + 95.0) / 14.0, (ry - y_elb) / 14.0) <= 1.0
    m_up = np.maximum(np.clip((y_elb + 12.0 - ry) / 4.0, 0.0, 1.0), cap_el.astype(np.float32))
    m_fo = np.maximum(np.clip((ry - (y_elb - 10.0)) / 4.0, 0.0, 1.0), cap_el.astype(np.float32))

    # Add solid warm skin circle inside elbow cap (`(-108,-734) .. (-82,-710)`) under forearm so bending elbow leaves zero gap
    bg_u = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    ImageDraw.Draw(bg_u).ellipse([(-108 - bx) * 2, (-734 - by) * 2, (-82 - bx) * 2, (-710 - by) * 2], fill=(244, 206, 200, 255))
    up_comp = np.array(Image.alpha_composite(bg_u, Image.fromarray(src)))

    out_panels = []
    for pid, base_arr, mask_el in [
        ("die_upper_arm_r", up_comp, m_up),
        ("die_forearm_r", src, m_fo),
    ]:
        cur = base_arr.copy()
        allow_a = a if pid == "die_forearm_r" else np.where(cap_el, 255.0, a)
        cur[..., 3] = np.clip(allow_a * mask_el, 0, 255).astype(np.uint8)
        im_crop, bb = crop_tight(cur, bx, by)
        im_crop.save(DARK_DIR / f"{pid}.png")
        meta[pid] = {"id": pid, "png": f"res://images/code_anim/denia_dark/{pid}.png", "bbox": bb, "size": list(im_crop.size)}
        out_panels.append((pid, im_crop, bb))
    return out_panels


def main() -> None:
    meta = {}
    panels = split_legs(meta) + split_arm_r(meta)
    (CACHE / "dark_die_stage1_parts.json").write_text(json.dumps(meta, indent=2), encoding="utf-8")
    print("Wrote", len(meta), "Dark Stage-1 limb parts ->", CACHE / "dark_die_stage1_parts.json")

    cw, ch = 260, 420
    sheet = Image.new("RGBA", (cw * 6, ch), (18, 22, 34, 255))
    for i, (pid, im, _) in enumerate(panels):
        tile = Image.new("RGBA", (cw, ch), (18, 22, 34, 255))
        sc = min((cw - 24) / im.width, (ch - 48) / im.height)
        r_im = im.resize((max(1, int(im.width * sc)), max(1, int(im.height * sc))), Image.Resampling.LANCZOS)
        tile.alpha_composite(r_im, ((cw - r_im.width) // 2, 34 + (ch - 42 - r_im.height) // 2))
        ImageDraw.Draw(tile).text((10, 8), pid, fill=(200, 235, 255, 255))
        sheet.alpha_composite(tile, (i * cw, 0))
    sheet.save(CACHE / "rig_preview" / "dark_die_stage1_parts_sheet.png")
    print("Saved sheet ->", CACHE / "rig_preview" / "dark_die_stage1_parts_sheet.png")


if __name__ == "__main__":
    main()
