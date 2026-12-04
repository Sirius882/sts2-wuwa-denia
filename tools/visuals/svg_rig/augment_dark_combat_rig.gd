extends SceneTree
## Augment `denia_dark_rig.tscn` with expression overlays, additive CombatVFX nodes,
## Stage-1 articulated knees/arms (`DieFallLegs`, `DieFallArmR`), behind-back `LowHpBackArms`,
## full articulated left arm `AtkArmL`, Stage-2 `DieProne`, and 6 character-faithful Dark combat animations:
## - `idle_loop`: 4.00s composed breathing & claw hover
## - `low_health_loop`: 4.00s hands clasped behind back + both giant whip-claws hanging limp low on both sides
## - `attack`: 1.04s exaggerated high airborne jump + both arms overhead-to-forward wide cleave + both claws slapping forward
## - `cast`: 1.28s stoic unmoving main body + front claw UP-FORWARD / back claw DOWN-BACKWARD outstretched with nervous tremor
## - `hurt`: 0.78s unified whole-body recoil + cold glared open eyes (`NO ><`) + both claws curling inward IN FRONT to shield Denia
## - `die`: 1.80s knee-elbow collapse + both claws violently snapping UP-OUTWARD diagonally on both sides, trembling & dissolving into prone

const SCENE_PATH := "res://scenes/code_anim/denia_dark_rig.tscn"
const SPEC_PATH := "e:/STS2_mod/myModresources/denia/tools/visuals/svg_rig/dark_rig_spec.json"
const EXPR_PATH := "e:/STS2_mod/.cache/dark_expr_and_vfx.json"
const S1_PATH := "e:/STS2_mod/.cache/dark_die_stage1_parts.json"
const S2_PATH := "e:/STS2_mod/.cache/dark_die_prone_parts.json"
const ARMS_PATH := "e:/STS2_mod/.cache/dark_combat_arm_parts.json"
const TEXMAP_PATH := "e:/STS2_mod/.cache/dark_rig_texmap.json"

var _rest_pos: Dictionary = {}
var _rest_rot: Dictionary = {}
var _rest_scl: Dictionary = {}

func _init() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
	var expr_vfx: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(EXPR_PATH))
	var texmap: Dictionary = {}
	if FileAccess.file_exists(TEXMAP_PATH):
		var parsed = JSON.parse_string(FileAccess.get_file_as_string(TEXMAP_PATH))
		if parsed is Dictionary:
			texmap = parsed

	var ps: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	if ps == null:
		push_error("Cannot load base scene: " + SCENE_PATH)
		quit(1)
		return

	var root: Node2D = ps.instantiate()
	var skel: Skeleton2D = root.get_node("Skeleton2D")
	var vis: Node2D = root.get_node("VisualLayers")
	var amb: Node2D = root.get_node("AmbientVFX")
	var ap: AnimationPlayer = root.get_node("AnimationPlayer")
	var head_bone: Bone2D = root.get_node("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head")
	var halo_bone: Bone2D = root.get_node("Skeleton2D/Root/Hip/Spine/Chest/HaloFloat")
	var oversample := float(spec.get("oversample", 2.0))

	# Head world rest transform
	var head_xf := Transform2D.IDENTITY
	var hchain: Array[Bone2D] = []
	var hcur: Node = head_bone
	while hcur is Bone2D:
		hchain.push_front(hcur as Bone2D)
		hcur = hcur.get_parent()
	for hb in hchain:
		head_xf = head_xf * hb.rest
	var head_world_pos := head_xf.origin
	var head_world_rot := head_xf.get_rotation()

	# 1. Attach expression overlays onto Head
	for expr_id in ["eyes_hurt", "eyes_low", "eyes_focus"]:
		var part: Dictionary = expr_vfx[expr_id]
		var holder := vis.get_node_or_null(expr_id) as Node2D
		if holder == null:
			holder = Node2D.new()
			holder.name = expr_id
			vis.add_child(holder)
			holder.owner = root
		var ec_node := vis.get_node_or_null("eyes_closed")
		if ec_node != null:
			vis.move_child(holder, ec_node.get_index() + 1)
		holder.position = head_world_pos
		holder.rotation = head_world_rot
		holder.scale = Vector2.ONE
		holder.visible = false
		var sp := holder.get_node_or_null("Sprite") as Sprite2D
		if sp == null:
			sp = Sprite2D.new()
			sp.name = "Sprite"
			holder.add_child(sp)
			sp.owner = root
		sp.centered = false
		sp.position = Vector2.ZERO
		sp.rotation = 0.0
		var bb: Array = part["bbox"]
		sp.offset = (Vector2(float(bb[0]), float(bb[1])) - head_world_pos).rotated(-head_world_rot) * oversample
		sp.scale = Vector2.ONE / oversample
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		texmap["VisualLayers/%s/Sprite" % expr_id] = String(part["png"])

		var rt_name := "RT_%s" % expr_id
		var rt := head_bone.get_node_or_null(rt_name) as RemoteTransform2D
		if rt == null:
			rt = RemoteTransform2D.new()
			rt.name = rt_name
			head_bone.add_child(rt)
			rt.owner = root
		rt.use_global_coordinates = true
		rt.remote_path = rt.get_path_to(holder)
		rt.update_position = true
		rt.update_rotation = true
		rt.update_scale = true

	# 1b. Attach Stage-1 knees/arms (`DieFallLegs`, `DieFallArmR`), `LowHpBackArms`, `AtkArmL`, & Stage-2 `DieProne`
	_ensure_die_layers(root, skel, vis, texmap, oversample)
	_ensure_combat_arm_layers(root, skel, vis, texmap, oversample)

	# 2. Ensure CombatVFX container & animated AttackSlash + CastRing nodes
	var cvfx := root.get_node_or_null("CombatVFX") as Node2D
	if cvfx == null:
		cvfx = Node2D.new()
		cvfx.name = "CombatVFX"
		root.add_child(cvfx)
		cvfx.owner = root
		root.move_child(cvfx, amb.get_index())

	var slash_part: Dictionary = expr_vfx["vfx_dark_slash"]
	var slash_holder := _ensure_sprite_holder(root, cvfx, "AttackSlash", slash_part, Vector2(360.0, -640.0), texmap, "CombatVFX/AttackSlash/Sprite")
	slash_holder.visible = false
	slash_holder.rotation = 0.0

	var ring_part: Dictionary = expr_vfx["vfx_dark_cast_ring"]
	var ring_holder := _ensure_sprite_holder(root, cvfx, "CastRing", ring_part, Vector2(-14.0, -1196.0), texmap, "CombatVFX/CastRing/Sprite")
	ring_holder.visible = false
	var rt_ring := halo_bone.get_node_or_null("RT_cast_ring") as RemoteTransform2D
	var ring_mount := halo_bone.get_node_or_null("CastRingMount") as Node2D
	if ring_mount == null:
		ring_mount = Node2D.new()
		ring_mount.name = "CastRingMount"
		halo_bone.add_child(ring_mount)
		ring_mount.owner = root
	ring_mount.position = Vector2(0.0, -48.0)
	if rt_ring != null and rt_ring.get_parent() != ring_mount:
		rt_ring.get_parent().remove_child(rt_ring)
		ring_mount.add_child(rt_ring)
		rt_ring.owner = root
	if rt_ring == null:
		rt_ring = RemoteTransform2D.new()
		rt_ring.name = "RT_cast_ring"
		ring_mount.add_child(rt_ring)
		rt_ring.owner = root
	rt_ring.use_global_coordinates = true
	rt_ring.remote_path = rt_ring.get_path_to(ring_holder)
	rt_ring.update_position = true
	rt_ring.update_rotation = false
	rt_ring.update_scale = false

	_record_rest_poses(root, skel)

	# 3. Preserve base `idle_loop`, inject full reset-safe tracks
	var lib: AnimationLibrary = ap.get_animation_library("")
	if lib == null:
		lib = AnimationLibrary.new()
		ap.add_animation_library("", lib)

	var idle_anim: Animation = lib.get_animation("idle_loop")
	if idle_anim == null:
		push_error("Missing base idle_loop in denia_dark_rig.tscn!")
		quit(1)
		return
	_inject_common_reset_tracks(root, idle_anim, 4.0, "open", Color.WHITE)

	# 4. Author the 5 redesigned Dark Form combat animations (combat-only)
	_replace_anim(lib, "low_health_loop", _build_low_health_loop(root))
	_replace_anim(lib, "attack", _build_attack(root))
	_replace_anim(lib, "cast", _build_cast(root))
	_replace_anim(lib, "hurt", _build_hurt(root))
	_replace_anim(lib, "die", _build_die(root))

	ap.autoplay = "idle_loop"
	_configure_blend_times(ap)

	var out_ps := PackedScene.new()
	var perr := out_ps.pack(root)
	if perr != OK:
		push_error("Failed to pack denia_dark_rig: %d" % perr)
		quit(1)
		return
	var serr := ResourceSaver.save(out_ps, SCENE_PATH)
	var mf := FileAccess.open(TEXMAP_PATH, FileAccess.WRITE)
	mf.store_string(JSON.stringify(texmap, "\t"))
	mf.close()
	root.free()
	print("Augmented denia_dark_rig with redesigned 6 combat animations err=%d" % serr)
	quit(0)


func _ensure_sprite_holder(root: Node2D, parent: Node2D, holder_name: String, part: Dictionary, pos: Vector2, texmap: Dictionary, tm_key: String) -> Node2D:
	var holder := parent.get_node_or_null(holder_name) as Node2D
	if holder == null:
		holder = Node2D.new()
		holder.name = holder_name
		parent.add_child(holder)
		holder.owner = root
	holder.position = pos
	var sp := holder.get_node_or_null("Sprite") as Sprite2D
	if sp == null:
		sp = Sprite2D.new()
		sp.name = "Sprite"
		holder.add_child(sp)
		sp.owner = root
	sp.centered = true
	var sz: Array = part["size"]
	var bb: Array = part["bbox"]
	var target_w := float(bb[2])
	var tex_w := float(sz[0])
	var s := target_w / maxf(1.0, tex_w)
	sp.scale = Vector2(s, s)
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texmap[tm_key] = String(part["png"])
	return holder


func _ensure_bone(parent: Node, bname: String, pos: Vector2, blen: float, root: Node2D) -> Bone2D:
	var b := parent.get_node_or_null(bname) as Bone2D
	if b == null:
		b = Bone2D.new()
		b.name = bname
		parent.add_child(b)
		b.owner = root
	b.set_autocalculate_length_and_angle(false)
	b.set_length(blen)
	b.position = pos
	b.rotation = 0.0
	b.scale = Vector2.ONE
	b.set_rest(b.transform)
	return b


func _attach_rigged_part(root: Node2D, parent_group: Node2D, part_id: String, bone: Bone2D, bone_world_pos: Vector2, tex_path: String, sp_offset: Vector2, sp_scale: Vector2, texmap: Dictionary, tm_prefix: String) -> void:
	var piv := parent_group.get_node_or_null(part_id) as Node2D
	if piv == null:
		piv = Node2D.new()
		piv.name = part_id
		parent_group.add_child(piv)
		piv.owner = root
	piv.position = bone_world_pos
	piv.rotation = 0.0
	piv.scale = Vector2.ONE
	var sp := piv.get_node_or_null("Sprite") as Sprite2D
	if sp == null:
		sp = Sprite2D.new()
		sp.name = "Sprite"
		piv.add_child(sp)
		sp.owner = root
	sp.centered = false
	sp.position = Vector2.ZERO
	sp.rotation = 0.0
	sp.offset = sp_offset
	sp.scale = sp_scale
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texmap["%s/%s/Sprite" % [tm_prefix, part_id]] = tex_path

	var rt_name := "RT_" + part_id
	var rt := bone.get_node_or_null(rt_name) as RemoteTransform2D
	if rt == null:
		rt = RemoteTransform2D.new()
		rt.name = rt_name
		bone.add_child(rt)
		rt.owner = root
	rt.use_global_coordinates = true
	rt.remote_path = rt.get_path_to(piv)
	rt.update_position = true
	rt.update_rotation = true
	rt.update_scale = true


func _ensure_die_layers(root: Node2D, skel: Skeleton2D, vis: Node2D, texmap: Dictionary, oversample: float) -> void:
	if not FileAccess.file_exists(S1_PATH) or not FileAccess.file_exists(S2_PATH):
		push_error("Missing Dark die metadata JSONs in .cache!")
		return
	var s1: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(S1_PATH))
	var s2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(S2_PATH))

	var root_bone: Bone2D = skel.get_node("Root")
	var hip_bone: Bone2D = root_bone.get_node("Hip")
	var armr_bone: Bone2D = hip_bone.get_node("Spine/Chest/ShoulderR/ArmR")

	var d_thigh_r := _ensure_bone(hip_bone, "DieThighR", Vector2(-18.0, 73.0), 148.0, root)
	var d_calf_r := _ensure_bone(d_thigh_r, "DieCalfR", Vector2(4.0, 148.0), 342.0, root)
	var d_thigh_l := _ensure_bone(hip_bone, "DieThighL", Vector2(42.0, 73.0), 148.0, root)
	var d_calf_l := _ensure_bone(d_thigh_l, "DieCalfL", Vector2(-4.0, 148.0), 342.0, root)
	var d_elbow_r := _ensure_bone(armr_bone, "DieElbowR", Vector2(-35.0, 149.0), 215.0, root)

	var leg_group := vis.get_node_or_null("DieFallLegs") as Node2D
	if leg_group == null:
		leg_group = Node2D.new()
		leg_group.name = "DieFallLegs"
		vis.add_child(leg_group)
		leg_group.owner = root
	var lb_node := vis.get_node_or_null("legs_base")
	if lb_node != null:
		vis.move_child(leg_group, lb_node.get_index() + 1)
	leg_group.visible = false

	var s1_binds := [
		["die_thigh_r", d_thigh_r, Vector2(-18.0, -490.0)],
		["die_calf_r", d_calf_r, Vector2(-14.0, -342.0)],
		["die_thigh_l", d_thigh_l, Vector2(42.0, -490.0)],
		["die_calf_l", d_calf_l, Vector2(38.0, -342.0)],
	]
	for item in s1_binds:
		var pid: String = item[0]
		var info: Dictionary = s1[pid]
		var bb: Array = info["bbox"]
		var bwpos: Vector2 = item[2]
		_attach_rigged_part(root, leg_group, pid, item[1], bwpos, String(info["png"]), (Vector2(float(bb[0]), float(bb[1])) - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/DieFallLegs")

	var arm_group := vis.get_node_or_null("DieFallArmR") as Node2D
	if arm_group == null:
		arm_group = Node2D.new()
		arm_group.name = "DieFallArmR"
		vis.add_child(arm_group)
		arm_group.owner = root
	var ar_node := vis.get_node_or_null("arm_r")
	if ar_node != null:
		vis.move_child(arm_group, ar_node.get_index() + 1)
	arm_group.visible = false

	var arm_binds := [
		["die_upper_arm_r", armr_bone, Vector2(-60.0, -871.0)],
		["die_forearm_r", d_elbow_r, Vector2(-95.0, -722.0)],
	]
	for item in arm_binds:
		var pid: String = item[0]
		var info: Dictionary = s1[pid]
		var bb: Array = info["bbox"]
		var bwpos: Vector2 = item[2]
		_attach_rigged_part(root, arm_group, pid, item[1], bwpos, String(info["png"]), (Vector2(float(bb[0]), float(bb[1])) - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/DieFallArmR")

	# Stage-2 Prone
	var dp_root := _ensure_bone(root_bone, "DieProneRoot", Vector2.ZERO, 60.0, root)
	var binfo: Dictionary = s2["die_prone_body"]
	var b_pos := Vector2(float(binfo["rig_pos"][0]), float(binfo["rig_pos"][1]))
	var dp_body := _ensure_bone(dp_root, "DieProneBody", b_pos, 180.0, root)

	var prone_group := vis.get_node_or_null("DieProne") as Node2D
	if prone_group == null:
		prone_group = Node2D.new()
		prone_group.name = "DieProne"
		vis.add_child(prone_group)
		prone_group.owner = root
	prone_group.visible = false
	prone_group.modulate = Color(1, 1, 1, 0)

	var prone_spec := [
		["die_prone_legs", "DieProneLegs", 220.0],
		["die_prone_body", "DieProneBody", 180.0],
		["die_prone_tail_top", "DieProneTailTop", 150.0],
		["die_prone_arm_l", "DieProneArmL", 160.0],
		["die_prone_hair_drape", "DieProneHairDrape", 220.0],
	]
	for pitem in prone_spec:
		var pid: String = pitem[0]
		var bname: String = pitem[1]
		var blen: float = pitem[2]
		var info: Dictionary = s2[pid]
		var wpos := Vector2(float(info["rig_pos"][0]), float(info["rig_pos"][1]))
		var off := Vector2(float(info["sprite_offset"][0]), float(info["sprite_offset"][1]))
		var sc := float(info["sprite_scale"])
		var bnode: Bone2D = dp_body if bname == "DieProneBody" else _ensure_bone(dp_body, bname, wpos - b_pos, blen, root)
		_attach_rigged_part(root, prone_group, pid, bnode, wpos, String(info["png"]), off, Vector2(sc, sc), texmap, "VisualLayers/DieProne")


func _ensure_combat_arm_layers(root: Node2D, skel: Skeleton2D, vis: Node2D, texmap: Dictionary, oversample: float) -> void:
	if not FileAccess.file_exists(ARMS_PATH):
		push_error("Missing dark_combat_arm_parts.json in .cache!")
		return
	var ap_meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ARMS_PATH))
	var chest_bone: Bone2D = skel.get_node("Root/Hip/Spine/Chest")
	var shl_bone: Bone2D = chest_bone.get_node("ShoulderL")
	var shr_bone: Bone2D = chest_bone.get_node("ShoulderR")
	var torso_node := vis.get_node_or_null("torso")

	# Articulated left attack arm (`ShoulderL (104,-813)` -> `AtkUpperArmL (94,-824)` -> `AtkElbowL (129,-675)`)
	var atk_u_l := _ensure_bone(shl_bone, "AtkUpperArmL", Vector2(-10.0, -11.0), 153.0, root)
	var atk_e_l := _ensure_bone(atk_u_l, "AtkElbowL", Vector2(35.0, 149.0), 215.0, root)
	var atk_l_grp := vis.get_node_or_null("AtkArmL") as Node2D
	if atk_l_grp == null:
		atk_l_grp = Node2D.new()
		atk_l_grp.name = "AtkArmL"
		vis.add_child(atk_l_grp)
		atk_l_grp.owner = root
	# Place right before torso (or over shoulder edge seamlessly without overlapping front chest bow!)
	if torso_node != null:
		vis.move_child(atk_l_grp, torso_node.get_index())
	atk_l_grp.visible = false

	for item in [
		["atk_upper_arm_l", atk_u_l, Vector2(94.0, -824.0)],
		["atk_forearm_l", atk_e_l, Vector2(129.0, -675.0)],
	]:
		var pid: String = item[0]
		var info: Dictionary = ap_meta[pid]
		var bb: Array = info["bbox"]
		var bwpos: Vector2 = item[2]
		_attach_rigged_part(root, atk_l_grp, pid, item[1], bwpos, String(info["png"]), (Vector2(float(bb[0]), float(bb[1])) - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/AtkArmL")

	# Behind-back arms for `low_health_loop` (`LowHpBackArmR` on ShoulderR, `LowHpBackArmL` on ShoulderL, tucked behind waist/hair!)
	var bk_r := _ensure_bone(shr_bone, "LowHpBackArmR", Vector2.ZERO, 150.0, root)
	var bk_l := _ensure_bone(shl_bone, "LowHpBackArmL", Vector2(-16.0, -5.0), 150.0, root)
	var back_grp := vis.get_node_or_null("LowHpBackArms") as Node2D
	if back_grp == null:
		back_grp = Node2D.new()
		back_grp.name = "LowHpBackArms"
		vis.add_child(back_grp)
		back_grp.owner = root
	# Drawn right ABOVE `hair_back` and BEHIND `torso` & `skirt_front`, so upper arms curve cleanly behind corset/waist!
	var hb_node := vis.get_node_or_null("hair_back")
	if hb_node != null:
		vis.move_child(back_grp, hb_node.get_index() + 1)
	back_grp.visible = false

	for bitem in [
		["low_hp_back_arm_l", bk_l, Vector2(88.0, -818.0)],
		["low_hp_back_arm_r", bk_r, Vector2(-60.0, -871.0)],
	]:
		var pid: String = bitem[0]
		var info: Dictionary = ap_meta[pid]
		var bb: Array = info["bbox"]
		var bwpos: Vector2 = bitem[2]
		_attach_rigged_part(root, back_grp, pid, bitem[1], bwpos, String(info["png"]), (Vector2(float(bb[0]), float(bb[1])) - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/LowHpBackArms")


func _record_rest_poses(root: Node2D, n: Node) -> void:
	if n is Bone2D or n.name in ["VisualLayers", "AttackSlash", "CastRing"]:
		var p := String(root.get_path_to(n))
		var n2 := n as Node2D
		_rest_pos[p] = n2.position
		_rest_rot[p] = n2.rotation
		_rest_scl[p] = n2.scale
	for c in n.get_children():
		_record_rest_poses(root, c)


func _replace_anim(lib: AnimationLibrary, name: String, anim: Animation) -> void:
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, anim)


func _configure_blend_times(ap: AnimationPlayer) -> void:
	var loops := ["idle_loop", "low_health_loop"]
	var actions := ["attack", "cast", "hurt"]
	for l in loops:
		for l2 in loops:
			if l != l2:
				ap.set_blend_time(l, l2, 0.25)
		for a in actions:
			var tin := 0.04 if a == "hurt" else 0.06
			var tout := 0.18
			ap.set_blend_time(l, a, tin)
			ap.set_blend_time(a, l, tout)
		ap.set_blend_time(l, "die", 0.08)
		ap.set_blend_time("die", l, 0.22)
	for a1 in actions:
		for a2 in actions:
			if a1 != a2:
				ap.set_blend_time(a1, a2, 0.06)
		ap.set_blend_time(a1, "die", 0.08)


func _bp(rel: String) -> String:
	return "Skeleton2D/Root" + ("" if rel == "" else "/" + rel)


func _k(anim: Animation, path: String, keys: Array, interp := Animation.INTERPOLATION_CUBIC, discrete := false) -> void:
	for i in range(anim.get_track_count()):
		if String(anim.track_get_path(i)) == path:
			anim.remove_track(i)
			break
	var tr := anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(tr, NodePath(path))
	anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR if discrete else interp)
	anim.value_track_set_update_mode(tr, Animation.UPDATE_DISCRETE if discrete else Animation.UPDATE_CONTINUOUS)
	for kv in keys:
		anim.track_insert_key(tr, float(kv[0]), kv[1])


func _cos_wave(t_arr: Array, amp: float, base := 0.0, phase := 0.0, cycles := 1.0, dur := 4.0) -> Array:
	var out: Array = []
	for t in t_arr:
		var ang := (float(t) / dur) * TAU * cycles + phase
		out.append([float(t), base + amp * cos(ang)])
	return out


func _sin_wave(t_arr: Array, amp: float, base := 0.0, phase := 0.0, cycles := 1.0, dur := 4.0) -> Array:
	var out: Array = []
	for t in t_arr:
		var ang := (float(t) / dur) * TAU * cycles + phase
		out.append([float(t), base + amp * sin(ang)])
	return out


func _vec_wave(t_arr: Array, base: Vector2, dx: float, dy: float, phase_x := 0.0, phase_y := 0.0, cycles := 1.0, dur := 4.0) -> Array:
	var out: Array = []
	for t in t_arr:
		var u := (float(t) / dur) * TAU * cycles
		out.append([float(t), base + Vector2(dx * cos(u + phase_x), dy * cos(u + phase_y))])
	return out


func _inject_common_reset_tracks(root: Node2D, anim: Animation, dur: float, expr_mode: String, body_mod: Color) -> void:
	_k(anim, "VisualLayers/eyes_hurt:visible", [[0.0, expr_mode == "hurt"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/eyes_low:visible", [[0.0, expr_mode == "low"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/eyes_focus:visible", [[0.0, expr_mode == "focus"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/eyes_closed:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "CombatVFX/AttackSlash/Sprite:rotation", [[0.0, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "AmbientVFX:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "AmbientVFX/HaloBloom:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "AmbientVFX/ClavicleBloom:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers:modulate", [[0.0, body_mod], [dur, body_mod]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/ground_shadow:position", [[0.0, _rest_pos.get("VisualLayers/ground_shadow", Vector2.ZERO)], [dur, _rest_pos.get("VisualLayers/ground_shadow", Vector2.ZERO)]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/ground_shadow:scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/ground_shadow:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)

	var halo_path := _bp("Hip/Spine/Chest/HaloFloat")
	_k(anim, halo_path + ":scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/halo:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/dark_claw_r:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/dark_claw_l:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/dark_claw_r:z_index", [[0.0, 0], [dur, 0]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/dark_claw_l:z_index", [[0.0, 0], [dur, 0]], Animation.INTERPOLATION_LINEAR, true)

	var ensure_defaults := [
		["Skeleton2D/Root:position", Vector2.ZERO],
		["Skeleton2D/Root:rotation", 0.0],
		["Skeleton2D/Root/LegsBase:position", Vector2.ZERO],
		["Skeleton2D/Root/LegsBase:rotation", 0.0],
		["Skeleton2D/Root/LegsBase:scale", Vector2.ONE],
		["Skeleton2D/Root/Hip/SkirtFront:rotation", 0.0],
		["Skeleton2D/Root/Hip/SkirtFront:scale", Vector2.ONE],
		[_bp("Hip/CapeBackL1") + ":position", _rest_pos.get(_bp("Hip/CapeBackL1"), Vector2(-183.0, 105.0))],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL:position", _rest_pos.get(_bp("Hip/Spine/Chest/ShoulderL"), Vector2(88.0, -77.0))],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL:rotation", 0.0],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderR:rotation", 0.0],
		["Skeleton2D/Root/Hip/Spine/Chest/Neck:rotation", 0.0],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL:position", _rest_pos.get(_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL"), Vector2(48.0, -45.0))],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL:rotation", 0.0],
		[_bp("Hip/DieThighR") + ":rotation", 0.0],
		[_bp("Hip/DieThighR/DieCalfR") + ":rotation", 0.0],
		[_bp("Hip/DieThighL") + ":rotation", 0.0],
		[_bp("Hip/DieThighL/DieCalfL") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL/AtkElbowL") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderR/LowHpBackArmR") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderL/LowHpBackArmL") + ":rotation", 0.0],
	]
	for d in ensure_defaults:
		_k(anim, d[0], [[0.0, d[1]], [dur, d[1]]], Animation.INTERPOLATION_LINEAR)

	var standing_layers := [
		"legs_base", "arm_r", "arm_l", "hand_l", "torso", "skirt_front",
		"cape_tail_l", "cape_tail_r", "hair_back", "head_main", "ahoge", "halo",
		"dark_claw_r", "dark_claw_l",
	]
	for lid in standing_layers:
		_k(anim, "VisualLayers/%s:visible" % lid, [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
		_k(anim, "VisualLayers/%s:modulate" % lid, [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/DieFallLegs:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallArmR:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/AtkArmL:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/LowHpBackArms:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieProne:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)


# =========================================================================
# 1. LOW HEALTH LOOP (4.00s): Hands clasped behind back (`LowHpBackArms`),
#    both giant whip-claws hanging/drooping low on both left & right sides!
# =========================================================================
func _build_low_health_loop(root: Node2D) -> Animation:
	var dur := 4.0
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_LINEAR
	var t := [0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var halo_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/HaloFloat")]

	_inject_common_reset_tracks(root, a, dur, "low", Color(0.86, 0.87, 0.96, 1.0))

	# Replace resting front arms with behind-back upper arms tucked neatly behind corset/waist!
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_l:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/hand_l:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/LowHpBackArms:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/LowHpBackArms:modulate", [[0.0, Color(0.92, 0.90, 0.98, 1.0)], [dur, Color(0.92, 0.90, 0.98, 1.0)]], Animation.INTERPOLATION_LINEAR)

	# Both arms pulled cleanly INWARD behind her waist (`CCW -18deg` on right -> swings right; `CW +20deg` on left -> swings left behind corset!):
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/LowHpBackArmR") + ":rotation", _cos_wave(t, deg_to_rad(1.0), deg_to_rad(-18.0), 0.2, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/LowHpBackArmL") + ":rotation", _cos_wave(t, deg_to_rad(1.0), deg_to_rad(20.0), 0.3, 2.0, dur))

	# Weary restrained posture (shallow heavy breathing, slight chin drop)
	_k(a, _bp("Hip") + ":position", _vec_wave(t, hip_rest + Vector2(0.0, 6.0), 0.4, 2.4, 0.2, 0.0, 2.0, dur))
	_k(a, _bp("Hip") + ":rotation", _cos_wave(t, deg_to_rad(0.20), deg_to_rad(0.5), 0.1, 2.0, dur))
	_k(a, _bp("Hip/Spine") + ":rotation", _cos_wave(t, deg_to_rad(-0.45), deg_to_rad(1.2), 0.2, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest") + ":position", _vec_wave(t, chest_rest + Vector2(0.5, 2.0), 0.15, 2.0, 0.0, 0.3, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _cos_wave(t, deg_to_rad(-0.65), deg_to_rad(1.6), 0.35, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", [
		[0.0, Vector2(1.0, 1.0)], [1.0, Vector2(1.018, 1.013)], [2.0, Vector2(0.996, 0.997)], [3.0, Vector2(1.016, 1.011)], [4.0, Vector2(1.0, 1.0)]
	])
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", _cos_wave(t, deg_to_rad(0.4), deg_to_rad(1.0), 0.4, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _cos_wave(t, deg_to_rad(0.6), deg_to_rad(2.2), 0.5, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", _sin_wave(t, deg_to_rad(1.8), deg_to_rad(-2.8), 0.6, 2.0, dur))

	# BOTH GIANT WHIP-CLAWS DROOPING SYMMETRICALLY DOWNWARD ON BOTH SIDES:
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", _cos_wave(t, deg_to_rad(1.2), deg_to_rad(-16.0), 0.1, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", _sin_wave(t, deg_to_rad(1.6), deg_to_rad(6.0), 0.3, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", _cos_wave(t, deg_to_rad(1.4), deg_to_rad(12.0), 0.5, 2.0, dur))

	# Right claw (`dark_claw_l`): smooth outward droop hanging cleanly above ground beside right thigh/calf
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", _cos_wave(t, deg_to_rad(1.2), deg_to_rad(-36.0), 0.2, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", _sin_wave(t, deg_to_rad(1.6), deg_to_rad(118.0), 0.4, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", _cos_wave(t, deg_to_rad(1.5), deg_to_rad(36.0), 0.6, 2.0, dur))

	# Gravity-balanced hair & swallowtails
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _cos_wave(t, deg_to_rad(0.7), deg_to_rad(-2.8), 0.3, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _sin_wave(t, deg_to_rad(1.0), deg_to_rad(-1.8), 0.5, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", _sin_wave(t, deg_to_rad(1.2), deg_to_rad(-1.0), 0.8, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _cos_wave(t, deg_to_rad(0.7), deg_to_rad(-2.4), 0.3, 2.0, dur))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", _cos_wave(t, deg_to_rad(0.9), deg_to_rad(-1.4), 0.2, 2.0, dur))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", _cos_wave(t, deg_to_rad(0.9), deg_to_rad(-1.4), 0.2, 2.0, dur))

	# Dimmed flickering halo & muted astral sparks
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", _vec_wave(t, halo_rest + Vector2(0.0, 9.0), 1.8, 4.5, 0.0, 0.2, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":rotation", _sin_wave(t, deg_to_rad(1.8), deg_to_rad(1.5), 0.1, 2.0, dur))
	_k(a, "AmbientVFX/HaloBloom/Sprite:scale", [[0.0, Vector2(0.68, 0.68)], [1.0, Vector2(0.52, 0.52)], [2.0, Vector2(0.70, 0.70)], [3.0, Vector2(0.50, 0.50)], [4.0, Vector2(0.68, 0.68)]])
	_k(a, "AmbientVFX/ClavicleBloom/Sprite:scale", [[0.0, Vector2(0.64, 0.64)], [1.5, Vector2(0.50, 0.50)], [3.0, Vector2(0.66, 0.66)], [4.0, Vector2(0.64, 0.64)]])
	_k(a, "AmbientVFX/HaloBloom:modulate", [[0.0, Color(0.70, 0.76, 1.0, 0.58)], [1.5, Color(0.58, 0.66, 0.92, 0.38)], [3.0, Color(0.72, 0.78, 1.0, 0.60)], [4.0, Color(0.70, 0.76, 1.0, 0.58)]])
	_k(a, "AmbientVFX:modulate", [[0.0, Color(0.76, 0.80, 0.94, 0.62)], [2.0, Color(0.66, 0.72, 0.88, 0.45)], [4.0, Color(0.76, 0.80, 0.94, 0.62)]], Animation.INTERPOLATION_LINEAR)
	return a


# =========================================================================
# 2. ATTACK (1.04s): EXAGGERATED SKYWARD JUMP + HUGE DUAL-ARM OVERHEAD->FORWARD CLEAVE
#                    + SYNCHRONIZED DUAL GIANT CLAWS SLAPPING/SLAMMING FORWARD!
# Hit Peak t=0.22..0.32s synced with `Denia.AttackAnimDelay = 0.2f`
# =========================================================================
func _build_attack(root: Node2D) -> Animation:
	var a := Animation.new()
	a.length = 1.04
	a.loop_mode = Animation.LOOP_NONE
	#       start  crouch  leapApex  slamPeak  followThru  landCushion  recover
	var t := [0.00, 0.09,   0.18,    0.26,     0.38,       0.56,        1.04]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var halo_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/HaloFloat")]
	var make_kv := func(vals: Array) -> Array:
		var res: Array = []
		for i in range(t.size()):
			res.append([t[i], vals[i]])
		return res

	_inject_common_reset_tracks(root, a, 1.04, "focus", Color.WHITE)

	# Swap cleanly to full articulated 2-bone legs & BOTH 2-bone outstretched arms during leap-slam!
	_k(a, "VisualLayers/legs_base:visible", [[0.0, false], [0.98, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, true], [0.98, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false], [0.98, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, true], [0.98, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_l:visible", [[0.0, false], [0.98, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/hand_l:visible", [[0.0, false], [0.98, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/AtkArmL:visible", [[0.0, true], [0.98, false]], Animation.INTERPOLATION_LINEAR, true)

	# Elevate `dark_claw_r` & `dark_claw_l` IN FRONT during forward smash (`z_index=20/21`) so BOTH claws slap cleanly in front!
	_k(a, "VisualLayers/dark_claw_r:z_index", [[0.0, 0], [0.20, 20], [0.76, 0], [1.04, 0]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_l:z_index", [[0.0, 0], [0.20, 21], [0.76, 0], [1.04, 0]], Animation.INTERPOLATION_LINEAR, true)

	# EXAGGERATED SKYWARD LEAP -> EXPLOSIVE FORWARD DIVE-SLAM -> KNEE-ABSORBED LANDING!
	_k(a, _bp("Hip") + ":position", make_kv.call([
		hip_rest,
		hip_rest + Vector2(-18.0, 52.0),     # 0.09 deep launch crouch
		hip_rest + Vector2(36.0, -176.0),    # 0.18 soaring HIGH mid-air apex!
		hip_rest + Vector2(96.0, -110.0),    # 0.26 crashing forward-down in double slam!
		hip_rest + Vector2(82.0, -34.0),     # 0.38 wide outstretched follow-through
		hip_rest + Vector2(18.0, 26.0),      # 0.56 resilient landing bend
		hip_rest,
	]))
	_k(a, _bp("Hip") + ":rotation", make_kv.call([0.0, 0.08, -0.14, 0.18, 0.14, 0.05, 0.0]))
	_k(a, _bp("Hip/Spine") + ":rotation", make_kv.call([0.0, 0.12, -0.18, 0.20, 0.16, 0.06, 0.0]))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", make_kv.call([0.0, 0.14, -0.16, 0.18, 0.14, 0.05, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", make_kv.call([0.0, -0.18, 0.16, -0.20, -0.12, -0.04, 0.0]))
	_k(a, _bp("Hip/SkirtFront") + ":rotation", make_kv.call([0.0, -0.08, 0.10, -0.16, -0.10, -0.04, 0.0]))

	# Dynamic airborne knee-bend trajectory matching jump physics!
	_k(a, _bp("Hip/DieThighR") + ":rotation", make_kv.call([0.0, -0.68, -0.94, -0.35, -0.18, -0.44, 0.0]))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", make_kv.call([0.0, 1.05, 1.26, 0.36, 0.22, 0.68, 0.0]))
	_k(a, _bp("Hip/DieThighL") + ":rotation", make_kv.call([0.0, -0.74, -0.60, -0.15, -0.12, -0.46, 0.0]))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", make_kv.call([0.0, 1.12, 0.90, 0.20, 0.16, 0.72, 0.0]))

	# Floor shadow tracks horizontally & shrinks while airborne!
	_k(a, "VisualLayers/ground_shadow:position", make_kv.call([Vector2.ZERO, Vector2(-18, 0), Vector2(36, 0), Vector2(96, 0), Vector2(82, 0), Vector2(18, 0), Vector2.ZERO]))
	_k(a, "VisualLayers/ground_shadow:scale", make_kv.call([Vector2.ONE, Vector2(1.16, 1.0), Vector2(0.54, 0.82), Vector2(0.75, 0.90), Vector2(0.95, 1.0), Vector2(1.15, 1.0), Vector2.ONE]))
	_k(a, "VisualLayers/ground_shadow:modulate", make_kv.call([Color.WHITE, Color.WHITE, Color(1,1,1,0.52), Color(1,1,1,0.72), Color(1,1,1,0.92), Color.WHITE, Color.WHITE]))

	# HUGE STAGGERED DUAL-ARM CLEAVE (`双手大幅前挥`, clearly separated so both arms read dramatically!):
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", make_kv.call([0.0, -0.35, -3.25, -1.78, -0.98, -0.30, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", make_kv.call([0.0, -0.32, 0.26, -0.16, -0.12, -0.08, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL") + ":rotation", make_kv.call([0.0, -0.25, -2.75, -0.82, -0.28, -0.14, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL/AtkElbowL") + ":rotation", make_kv.call([0.0, -0.28, 0.20, -0.30, -0.14, -0.06, 0.0]))

	# SYNCHRONIZED DUAL CLAWS (`0.26 SLAM`: BOTH giant claws whip forward at chest/waist height CLEAR BELOW her glowing eyes!):
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", make_kv.call([0.0, -0.22, -0.58, -1.52, -1.60, -0.52, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", make_kv.call([0.0, 0.22, -0.18, -0.96, -1.04, -0.30, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", make_kv.call([0.0, 0.16, 0.12, -0.10, -0.12, -0.04, 0.0]))

	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", make_kv.call([0.0, -0.16, -0.28, -0.44, -0.28, -0.08, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", make_kv.call([0.0, -0.18, -0.42, 0.72, 0.78, 0.22, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", make_kv.call([0.0, -0.16, -0.22, 0.46, 0.52, 0.14, 0.0]))

	# Whipping hair, swallowtails & blazing halo trail
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", make_kv.call([halo_rest, halo_rest + Vector2(0, 14), halo_rest + Vector2(-12, -24), halo_rest + Vector2(22, -10), halo_rest + Vector2(14, -4), halo_rest + Vector2(4, 4), halo_rest]))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":scale", make_kv.call([Vector2.ONE, Vector2(0.95, 0.95), Vector2(1.18, 1.18), Vector2(1.34, 1.34), Vector2(1.15, 1.15), Vector2(1.04, 1.04), Vector2.ONE]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", make_kv.call([0.0, 0.14, 0.28, -0.24, -0.20, -0.06, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", make_kv.call([0.0, 0.18, 0.34, -0.30, -0.24, -0.08, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", make_kv.call([0.0, 0.22, 0.38, -0.34, -0.28, -0.10, 0.0]))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", make_kv.call([0.0, 0.08, 0.14, -0.18, -0.12, -0.04, 0.0]))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", make_kv.call([0.0, 0.06, 0.12, -0.14, -0.10, -0.04, 0.0]))

	# Huge twin-claw cosmic rift smash arc ahead of her slapping claws (`pos=(580, -610) -> (760, -500)`)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false], [0.20, true], [0.52, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:position", [
		[0.20, Vector2(450.0, -760.0)], [0.27, Vector2(585.0, -610.0)], [0.38, Vector2(695.0, -545.0)], [0.52, Vector2(760.0, -505.0)]
	])
	_k(a, "CombatVFX/AttackSlash:rotation", [
		[0.20, -0.40], [0.27, 0.12], [0.38, 0.32], [0.52, 0.42]
	])
	_k(a, "CombatVFX/AttackSlash:scale", [
		[0.20, Vector2(2.20, 2.40)], [0.27, Vector2(5.90, 4.95)], [0.38, Vector2(6.10, 3.60)], [0.52, Vector2(6.00, 1.50)]
	])
	_k(a, "CombatVFX/AttackSlash:modulate", [
		[0.20, Color(1.0, 1.0, 1.0, 0.0)], [0.24, Color(1.68, 1.58, 1.82, 1.0)], [0.36, Color(1.42, 1.32, 1.68, 0.94)], [0.52, Color(0.85, 0.85, 1.25, 0.0)]
	], Animation.INTERPOLATION_LINEAR)
	_k(a, "AmbientVFX/HaloBloom/Sprite:scale", make_kv.call([Vector2(0.88, 0.88), Vector2(0.75, 0.75), Vector2(1.38, 1.38), Vector2(1.68, 1.68), Vector2(1.30, 1.30), Vector2(0.96, 0.96), Vector2(0.86, 0.86)]))
	_k(a, "AmbientVFX/ClavicleBloom/Sprite:scale", make_kv.call([Vector2(0.84, 0.84), Vector2(0.76, 0.76), Vector2(1.26, 1.26), Vector2(1.56, 1.56), Vector2(1.20, 1.20), Vector2(0.92, 0.92), Vector2(0.82, 0.82)]))
	return a


# =========================================================================
# 3. CAST (1.28s): Main body LOCKED STILL; Front claw thrusts UP-FORWARD,
#    Back claw thrusts DOWN-BACKWARD, tightly trembling like an aroused weapon!
# =========================================================================
func _build_cast(root: Node2D) -> Animation:
	var a := Animation.new()
	a.length = 1.28
	a.loop_mode = Animation.LOOP_NONE
	var halo_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/HaloFloat")]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]

	_inject_common_reset_tracks(root, a, 1.28, "focus", Color.WHITE)

	# Main character body stays ROCK-STEADY & composed ("技能动画人物主体不动")
	_k(a, _bp("Hip") + ":position", [[0.0, hip_rest], [1.28, hip_rest]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip") + ":rotation", [[0.0, 0.0], [1.28, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine") + ":rotation", [[0.0, 0.0], [1.28, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", [[0.0, 0.0], [1.28, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", [[0.0, 0.0], [0.22, -0.015], [0.92, -0.015], [1.28, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", [[0.0, 0.0], [1.28, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", [[0.0, 0.0], [1.28, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", [[0.0, 0.0], [0.24, -0.04], [0.85, -0.05], [1.28, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", [[0.0, 0.0], [0.24, 0.07], [0.85, 0.09], [1.28, 0.0]])
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", [[0.0, 0.0], [0.24, -0.07], [0.88, -0.08], [1.28, 0.0]])
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", [[0.0, 0.0], [0.24, 0.06], [0.88, 0.07], [1.28, 0.0]])

	# Dense agitated high-frequency electric tremble on outstretched opposite-diagonal claws!
	var k_t1l := [[0.0, 0.0]]
	var k_t2l := [[0.0, 0.0]]
	var k_hl  := [[0.0, 0.0]]
	var k_t1r := [[0.0, 0.0]]
	var k_t2r := [[0.0, 0.0]]
	var k_hr  := [[0.0, 0.0]]
	var halo_pos := [[0.0, halo_rest]]

	# Dense key sequence over `0.08 .. 1.02` (`28 steps`) creating sharp electric spasming tremor
	var steps := 28
	for i in range(steps + 1):
		var u := float(i) / float(steps)
		var ti := 0.08 + u * 0.94
		var env := sin(minf(u / 0.14, 1.0) * PI * 0.5) * (1.0 if u < 0.80 else maxf(0.0, (1.0 - u) / 0.20))
		var jit := sin(float(i) * 2.55) * 0.085 * env
		var jit2 := cos(float(i) * 3.15) * 0.115 * env
		# Front claw (`dark_claw_l`): crisp taut diagonal UP-FORWARD (`ClawTail1L -0.98, ClawTail2L +1.42`) + sharp tremor!
		k_t1l.append([ti, -0.98 * env + jit * 0.70])
		k_t2l.append([ti,  1.42 * env + jit2 * 0.95])
		k_hl.append([ti,   0.04 * env - jit * 1.15])
		# Back claw (`dark_claw_r`): taut diagonal DOWN-BACKWARD (`ClawTail1R -1.16, ClawTail2R +1.68`) + tremor!
		k_t1r.append([ti, -1.16 * env - jit * 0.70])
		k_t2r.append([ti,  1.68 * env + jit2 * 0.95])
		k_hr.append([ti,   0.08 * env + jit * 1.15])
		halo_pos.append([ti, halo_rest + Vector2(jit * 20.0, -14.0 * env + jit2 * 14.0)])

	for arr in [k_t1l, k_t2l, k_hl, k_t1r, k_t2r, k_hr]:
		arr.append([1.28, 0.0])
	halo_pos.append([1.28, halo_rest])

	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", k_t1l, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", k_t2l, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", k_hl, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", k_t1r, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", k_t2r, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", k_hr, Animation.INTERPOLATION_LINEAR)

	# Intense glowing astral charge along both claws & halo ritual ring
	_k(a, "VisualLayers/dark_claw_l:modulate", [[0.0, Color.WHITE], [0.16, Color(1.24, 1.18, 1.42, 1.0)], [0.92, Color(1.18, 1.14, 1.36, 1.0)], [1.28, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/dark_claw_r:modulate", [[0.0, Color.WHITE], [0.16, Color(1.24, 1.18, 1.42, 1.0)], [0.92, Color(1.18, 1.14, 1.36, 1.0)], [1.28, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", halo_pos, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":scale", [[0.0, Vector2.ONE], [0.20, Vector2(1.24, 1.24)], [0.94, Vector2(1.18, 1.18)], [1.28, Vector2.ONE]])

	_k(a, "CombatVFX/CastRing:visible", [[0.0, false], [0.08, true], [1.08, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:rotation", [[0.08, 0.0], [0.58, 2.40], [1.08, 4.80]], Animation.INTERPOLATION_LINEAR)
	_k(a, "CombatVFX/CastRing:scale", [[0.08, Vector2(0.30, 0.30)], [0.22, Vector2(1.16, 1.16)], [0.80, Vector2(1.22, 1.22)], [1.08, Vector2(0.36, 0.36)]])
	_k(a, "CombatVFX/CastRing:modulate", [[0.08, Color(1,1,1,0)], [0.20, Color(1.50, 1.56, 1.68, 1.0)], [0.85, Color(1.28, 1.38, 1.55, 0.94)], [1.08, Color(0.85, 0.90, 1.20, 0.0)]], Animation.INTERPOLATION_LINEAR)
	_k(a, "AmbientVFX/HaloBloom/Sprite:scale", [[0.0, Vector2(0.88, 0.88)], [0.22, Vector2(1.88, 1.88)], [0.90, Vector2(1.66, 1.66)], [1.28, Vector2(0.86, 0.86)]])
	_k(a, "AmbientVFX/ClavicleBloom/Sprite:scale", [[0.0, Vector2(0.84, 0.84)], [0.22, Vector2(1.52, 1.52)], [0.90, Vector2(1.36, 1.36)], [1.28, Vector2(0.82, 0.82)]])
	return a


# =========================================================================
# 4. HURT (0.78s): UNIFIED WHOLE-BODY RECOIL (`Root` slides back together, tiny tilt),
#    COLD STOIC GLARE EYES (`eyes_hurt`), & BOTH GIANT CLAWS SURGE FORWARD TO SHIELD MASTER!
# =========================================================================
func _build_hurt(root: Node2D) -> Animation:
	var a := Animation.new()
	a.length = 0.78
	a.loop_mode = Animation.LOOP_NONE
	var t := [0.00, 0.06, 0.16, 0.36, 0.56, 0.78]
	var halo_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/HaloFloat")]
	var make_kv := func(vals: Array) -> Array:
		var res: Array = []
		for i in range(t.size()):
			res.append([t[i], vals[i]])
		return res

	_inject_common_reset_tracks(root, a, 0.78, "hurt", Color.WHITE)

	# Bring BOTH guarding claws IN FRONT (`z_index=20/21`) so they wall off the strike in front of her body!
	_k(a, "VisualLayers/dark_claw_r:z_index", [[0.0, 20], [0.58, 0], [0.78, 0]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_l:z_index", [[0.0, 21], [0.58, 0], [0.78, 0]], Animation.INTERPOLATION_LINEAR, true)

	# WHOLE-BODY unified recoil: Root (`feet + legs + hips + torso + head`) recoils back together as ONE cohesive person!
	_k(a, "Skeleton2D/Root:position", make_kv.call([
		Vector2(-28, 2), Vector2(-56, 5), Vector2(-42, 3), Vector2(-18, 1), Vector2(-5, 0), Vector2.ZERO
	]))
	_k(a, "Skeleton2D/Root:rotation", make_kv.call([-0.018, -0.032, -0.022, -0.010, -0.003, 0.0]))
	_k(a, _bp("Hip/Spine") + ":rotation", make_kv.call([-0.01, -0.020, -0.014, -0.004, 0.0, 0.0]))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", make_kv.call([-0.012, -0.024, -0.016, -0.005, 0.0, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", make_kv.call([-0.012, -0.024, -0.016, -0.006, 0.0, 0.0]))

	# Composed tight guard gesture on her own arms
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", make_kv.call([0.08, 0.14, 0.10, 0.04, 0.01, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", make_kv.call([-0.06, -0.10, -0.08, -0.03, 0.0, 0.0]))

	# GUARDING CLAWS (`爪子要护主，而不是跟着一起倒`):
	# Back claw (`dark_claw_r`): sweeps IN FRONT across waist/belly forming lower horizontal shield (`leaving face 100% clear!`)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", make_kv.call([-0.38, -0.62, -0.66, -0.44, -0.16, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", make_kv.call([-0.64, -1.00, -1.06, -0.74, -0.25, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", make_kv.call([0.14, 0.22, 0.24, 0.16, 0.05, 0.0]))

	# Front claw (`dark_claw_l`): tilted cleanly diagonally LEFT across collarbone/chest (`below chin! ZERO overlap on eyes/nose/lips!`)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", make_kv.call([0.20, 0.34, 0.36, 0.24, 0.08, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", make_kv.call([-0.48, -0.78, -0.82, -0.56, -0.20, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", make_kv.call([-0.44, -0.72, -0.76, -0.52, -0.18, 0.0]))

	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", make_kv.call([halo_rest + Vector2(-4, -3), halo_rest + Vector2(-10, -8), halo_rest + Vector2(6, 2), halo_rest, halo_rest, halo_rest]))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":rotation", make_kv.call([-0.08, -0.16, 0.08, -0.02, 0.0, 0.0]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", make_kv.call([0.05, 0.10, 0.08, 0.03, 0.0, 0.0]))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", make_kv.call([0.05, 0.10, 0.08, 0.03, 0.0, 0.0]))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", make_kv.call([0.05, 0.10, 0.08, 0.03, 0.0, 0.0]))

	# Subtle crisp cool-crimson edge glint (`0.00->0.10s`, NOT a pink cartoon flash!)
	_k(a, "VisualLayers:modulate", [
		[0.0, Color(1.24, 0.90, 1.12, 1.0)], [0.09, Color(1.28, 0.92, 1.16, 1.0)], [0.22, Color(1.04, 0.98, 1.04, 1.0)], [0.78, Color.WHITE]
	], Animation.INTERPOLATION_LINEAR)
	return a


# =========================================================================
# 5. DIE (1.80s): Stage-1 Knees & Elbow Collapse while BOTH CLAWS VIOLENTLY SNAP
#    DIAGONALLY UP-OUTWARD ON BOTH SIDES, TREMBLE & DISSOLVE -> Stage-2 Face-Down Prone!
# =========================================================================
func _build_die(root: Node2D) -> Animation:
	var a := Animation.new()
	a.length = 1.80
	a.loop_mode = Animation.LOOP_NONE
	var t_die := [0.00, 0.12, 0.24, 0.34, 0.42, 0.48, 0.65, 1.80]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var halo_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/HaloFloat")]
	var dp_body_rest: Vector2 = _rest_pos[_bp("DieProneRoot/DieProneBody")]

	var make_kv := func(vals: Array) -> Array:
		var res: Array = []
		for i in range(t_die.size()):
			res.append([t_die[i], vals[i]])
		return res

	_inject_common_reset_tracks(root, a, 1.80, "open", Color.WHITE)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, true], [0.50, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, true], [0.50, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/legs_base:visible", [[0.0, false], [1.80, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false], [1.80, false]], Animation.INTERPOLATION_LINEAR, true)

	var hip_pos_keys := [
		hip_rest,
		hip_rest + Vector2(10, 42),
		hip_rest + Vector2(36, 155),
		hip_rest + Vector2(68, 295),
		hip_rest + Vector2(96, 408),
		hip_rest + Vector2(106, 446),
		hip_rest + Vector2(110, 464),
		hip_rest + Vector2(110, 464),
	]
	var hip_rot_keys := [0.0, 0.08, 0.26, 0.56, 0.90, 1.15, 1.24, 1.24]
	var spine_rot_keys := [0.0, 0.04, 0.11, 0.16, 0.12, 0.04, 0.00, 0.00]
	var chest_rot_keys := [0.0, 0.05, 0.13, 0.20, 0.14, 0.04, 0.00, 0.00]

	_k(a, _bp("Hip") + ":position", make_kv.call(hip_pos_keys))
	_k(a, _bp("Hip") + ":rotation", make_kv.call(hip_rot_keys))
	_k(a, _bp("Hip/Spine") + ":rotation", make_kv.call(spine_rot_keys))
	_k(a, _bp("Hip/Spine/Chest") + ":position", make_kv.call([chest_rest, chest_rest, chest_rest, chest_rest, chest_rest, chest_rest, chest_rest, chest_rest]))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", make_kv.call(chest_rot_keys))
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", make_kv.call([0.0, 0.04, 0.09, 0.14, 0.16, 0.14, 0.12, 0.12]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", make_kv.call([0.0, 0.05, 0.12, 0.20, 0.24, 0.22, 0.20, 0.20]))
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", make_kv.call([Vector2.ONE, Vector2.ONE, Vector2.ONE, Vector2(1.0, 0.97), Vector2(1.0, 0.96), Vector2(1.0, 0.95), Vector2(1.0, 0.95), Vector2(1.0, 0.95)]))

	_k(a, _bp("Hip/DieThighR") + ":rotation", make_kv.call([0.0, -0.36, -0.82, -1.30, -1.62, -1.78, -1.82, -1.82]))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", make_kv.call([0.0, 0.60, 1.18, 1.38, 1.05, 0.72, 0.56, 0.56]))
	_k(a, _bp("Hip/DieThighL") + ":rotation", make_kv.call([0.0, -0.40, -0.88, -1.36, -1.68, -1.84, -1.88, -1.88]))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", make_kv.call([0.0, 0.64, 1.24, 1.44, 1.10, 0.76, 0.60, 0.60]))
	_k(a, _bp("Hip/SkirtFront") + ":rotation", make_kv.call([0.0, -0.08, -0.24, -0.56, -0.88, -1.08, -1.16, -1.16]))

	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", make_kv.call([0.0, -0.22, -0.60, -0.96, -1.16, -1.24, -1.26, -1.26]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", make_kv.call([0.0, -0.14, -0.36, -0.50, -0.38, -0.22, -0.14, -0.14]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", make_kv.call([0.0, 0.16, 0.42, 0.70, 0.92, 1.04, 1.08, 1.08]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", make_kv.call([0.0, 0.08, 0.18, 0.28, 0.24, 0.16, 0.12, 0.12]))

	# NEW DEATH CLAW BEHAVIOR ("倒地时双爪也要向两侧斜向上受刺激状伸直、颤抖再消失"):
	# Counter-compensate Chest forward pitch (`hip+spine+chest` ~ 0.17 at 0.12 -> 0.50 at 0.24 -> 0.92 at 0.34 -> 1.16 at 0.42)
	# so BOTH whip-claws stay thrusting STRAIGHT DIAGONALLY UP-LEFT & UP-RIGHT (`0.00 -> 0.50s`) with dense electric tremor!
	var k_dt1r := [[0.0, 0.0]]
	var k_dt2r := [[0.0, 0.0]]
	var k_dhr  := [[0.0, 0.0]]
	var k_dt1l := [[0.0, 0.0]]
	var k_dt2l := [[0.0, 0.0]]
	var k_dhl  := [[0.0, 0.0]]
	var d_steps := 16
	for i in range(1, d_steps + 1):
		var u := float(i) / float(d_steps)
		var ti := u * 0.50
		# Approximate world pitch of Chest at ti cleanly for counter-compensation
		var chest_w := 0.0
		if ti <= 0.12:
			chest_w = lerpf(0.0, 0.17, ti / 0.12)
		elif ti <= 0.24:
			chest_w = lerpf(0.17, 0.50, (ti - 0.12) / 0.12)
		elif ti <= 0.34:
			chest_w = lerpf(0.50, 0.92, (ti - 0.24) / 0.10)
		elif ti <= 0.42:
			chest_w = lerpf(0.92, 1.16, (ti - 0.34) / 0.08)
		else:
			chest_w = lerpf(1.16, 1.24, (ti - 0.42) / 0.08)

		var extend := minf(ti / 0.14, 1.0)
		var tremble := sin(float(i) * 2.65) * 0.085 * extend
		var tremble2 := cos(float(i) * 3.05) * 0.105 * extend

		# Right Claw (left side): snap STRAIGHT DIAGONALLY UP-LEFT (`V-shape`, clean arch, dense tremor!)
		k_dt1r.append([ti, -chest_w + 0.14 * extend + tremble * 0.65])
		k_dt2r.append([ti,  1.46 * extend + tremble2])
		k_dhr.append([ti,   0.22 * extend - tremble * 1.1])

		# Left Claw (right side): net -1.18 + 1.70 = +0.52 rad -> seg2 at -37.6deg (symmetrical V ~40deg DIAGONAL UP-RIGHT!)
		k_dt1l.append([ti, -chest_w - 1.18 * extend - tremble * 0.65])
		k_dt2l.append([ti,  1.70 * extend + tremble2])
		k_dhl.append([ti,   0.06 * extend + tremble * 1.1])

	for arr in [k_dt1r, k_dt2r, k_dhr, k_dt1l, k_dt2l, k_dhl]:
		arr.append([1.80, arr[-1][1]])

	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", k_dt1r, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", k_dt2r, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", k_dhr, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", k_dt1l, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", k_dt2l, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", k_dhl, Animation.INTERPOLATION_LINEAR)

	# Outstretched spasming claws glow briefly electric cyan-violet then shatter/dissolve by 0.50s
	var claws_fade := [
		[0.0, Color(1.22, 1.18, 1.48, 1.0)],
		[0.24, Color(1.32, 1.26, 1.56, 0.92)],
		[0.42, Color(0.82, 0.85, 1.25, 0.42)],
		[0.52, Color(0.50, 0.52, 0.85, 0.0)],
		[1.80, Color(0.50, 0.52, 0.85, 0.0)],
	]
	_k(a, "VisualLayers/dark_claw_r:modulate", claws_fade, Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/dark_claw_l:modulate", claws_fade, Animation.INTERPOLATION_LINEAR)

	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", make_kv.call([halo_rest, halo_rest + Vector2(0, 14), halo_rest + Vector2(0, 42), halo_rest + Vector2(0, 82), halo_rest + Vector2(0, 110), halo_rest + Vector2(0, 120), halo_rest + Vector2(0, 120), halo_rest + Vector2(0, 120)]))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":scale", [[0.0, Vector2.ONE], [0.12, Vector2(0.88, 0.88)], [0.34, Vector2(0.32, 0.32)], [0.46, Vector2(0.05, 0.05)], [1.80, Vector2(0.05, 0.05)]])
	_k(a, "VisualLayers/halo:modulate", [[0.0, Color.WHITE], [0.18, Color(0.76, 0.80, 1.0, 0.70)], [0.44, Color(0.5, 0.5, 0.8, 0.0)], [1.80, Color(0.5, 0.5, 0.8, 0.0)]], Animation.INTERPOLATION_LINEAR)

	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", make_kv.call([0.0, -0.08, -0.22, -0.48, -0.78, -0.92, -0.92, -0.92]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", make_kv.call([0.0, -0.10, -0.20, -0.30, -0.35, -0.38, -0.38, -0.38]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", make_kv.call([0.0, -0.14, -0.36, -0.68, -0.96, -1.10, -1.10, -1.10]))
	var cape_l_rest: Vector2 = _rest_pos.get(_bp("Hip/CapeBackL1"), Vector2(-183.0, 105.0))
	_k(a, _bp("Hip/CapeBackL1") + ":position", make_kv.call([
		cape_l_rest, cape_l_rest + Vector2(8, -4), cape_l_rest + Vector2(22, -12),
		cape_l_rest + Vector2(36, -18), cape_l_rest + Vector2(44, -22), cape_l_rest + Vector2(46, -24),
		cape_l_rest + Vector2(46, -24), cape_l_rest + Vector2(46, -24),
	]))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", make_kv.call([0.0, 0.04, 0.14, 0.24, 0.16, 0.04, 0.0, 0.0]))
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", make_kv.call([0.0, -0.02, -0.06, -0.12, -0.20, -0.26, -0.28, -0.28]))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", make_kv.call([0.0, -0.08, -0.22, -0.64, -1.18, -1.36, -1.36, -1.36]))
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", make_kv.call([0.0, -0.08, -0.14, -0.34, -0.54, -0.58, -0.58, -0.58]))

	var stage1_fade := [[0.0, Color.WHITE], [0.435, Color.WHITE], [0.455, Color(1, 1, 1, 0)], [1.80, Color(1, 1, 1, 0)]]
	_k(a, "VisualLayers/DieFallLegs:modulate", stage1_fade, Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/DieFallArmR:modulate", stage1_fade, Animation.INTERPOLATION_LINEAR)
	for st_id in ["cape_tail_l", "cape_tail_r", "hair_back", "torso", "skirt_front", "arm_l", "hand_l", "head_main", "eyes_closed", "ahoge"]:
		_k(a, "VisualLayers/%s:modulate" % st_id, stage1_fade, Animation.INTERPOLATION_LINEAR)

	_k(a, "VisualLayers/DieProne:visible", [[0.0, false], [0.435, true], [1.80, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieProne:modulate", [[0.0, Color(1, 1, 1, 0)], [0.435, Color(1, 1, 1, 0)], [0.455, Color.WHITE], [1.80, Color.WHITE]], Animation.INTERPOLATION_LINEAR)

	_k(a, _bp("DieProneRoot/DieProneBody") + ":position", [
		[0.0, dp_body_rest + Vector2(-4, -22)],
		[0.45, dp_body_rest + Vector2(-2, -18)],
		[0.53, dp_body_rest + Vector2(0, 14)],
		[0.64, dp_body_rest + Vector2(0, 8)],
		[0.80, dp_body_rest + Vector2(0, 12)],
		[1.80, dp_body_rest + Vector2(0, 12)],
	])
	_k(a, _bp("DieProneRoot/DieProneBody") + ":rotation", [[0.0, -0.025], [0.45, -0.025], [0.53, 0.014], [0.72, 0.0], [1.80, 0.0]])
	_k(a, _bp("DieProneRoot/DieProneBody") + ":scale", [[0.0, Vector2(0.99, 1.01)], [0.45, Vector2(0.99, 1.01)], [0.55, Vector2(1.02, 0.96)], [0.76, Vector2.ONE], [1.80, Vector2.ONE]])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneLegs") + ":rotation", [[0.0, -0.02], [0.45, -0.02], [0.57, 0.015], [0.78, 0.0], [1.80, 0.0]])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneTailTop") + ":rotation", [[0.0, -0.06], [0.45, -0.06], [0.62, -0.44], [0.82, -0.35], [1.00, -0.384], [1.80, -0.384]])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneArmL") + ":rotation", [[0.0, 0.04], [0.45, 0.04], [0.60, -0.045], [0.78, -0.022], [0.96, -0.026], [1.80, -0.026]])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneHairDrape") + ":rotation", [[0.0, 0.12], [0.45, 0.10], [0.62, -0.03], [0.80, -0.095], [1.00, -0.070], [1.80, -0.070]])

	_k(a, "VisualLayers/ground_shadow:position", [[0.0, Vector2.ZERO], [0.34, Vector2(18, 0)], [0.58, Vector2(30, 4)], [1.80, Vector2(30, 4)]])
	_k(a, "VisualLayers/ground_shadow:scale", [[0.0, Vector2.ONE], [0.34, Vector2(1.65, 1.02)], [0.68, Vector2(2.65, 1.05)], [1.80, Vector2(2.65, 1.05)]])
	_k(a, "AmbientVFX/HaloBloom/Sprite:scale", [[0.0, Vector2(0.86, 0.86)], [0.22, Vector2(0.40, 0.40)], [0.46, Vector2(0.05, 0.05)], [1.80, Vector2(0.05, 0.05)]])
	_k(a, "AmbientVFX/HaloBloom:modulate", [[0.0, Color.WHITE], [0.22, Color(0.6, 0.65, 0.85, 0.35)], [0.46, Color(0.4, 0.4, 0.6, 0.0)], [1.80, Color(0.4, 0.4, 0.6, 0.0)]])
	_k(a, "AmbientVFX/ClavicleBloom:modulate", [[0.0, Color.WHITE], [0.30, Color(0.6, 0.7, 0.9, 0.25)], [0.55, Color(0.4, 0.4, 0.6, 0.0)], [1.80, Color(0.4, 0.4, 0.6, 0.0)]])
	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE], [0.28, Color(0.85, 0.88, 1.0, 0.40)], [0.68, Color(0.65, 0.68, 0.85, 0.0)], [1.80, Color(0.65, 0.68, 0.85, 0.0)]], Animation.INTERPOLATION_LINEAR)

	_k(a, "VisualLayers:modulate", [[0.0, Color(1.16, 0.96, 1.12, 1.0)], [0.18, Color.WHITE], [1.00, Color(0.80, 0.80, 0.92, 1.0)], [1.80, Color(0.75, 0.76, 0.88, 1.0)]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, true], [0.22, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false], [0.22, true], [0.56, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	return a
