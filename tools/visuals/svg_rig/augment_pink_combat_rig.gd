extends SceneTree
## Augment `denia_pink_rig.tscn` with expression overlays, additive shader CombatVFX nodes,
## and all 7 vanilla-standard combat animations (`idle_loop`, `low_health_loop`, `relaxed_loop`,
## `attack`, `cast`, `hurt`, `die`) with full reset-safe tracks and blend times.

const SCENE_PATH := "res://scenes/code_anim/denia_pink_rig.tscn"
const SPEC_PATH := "e:/STS2_mod/myModresources/denia/tools/visuals/svg_rig/pink_rig_spec.json"
const TEXMAP_PATH := "e:/STS2_mod/.cache/pink_rig_texmap.json"

var _rest_pos: Dictionary = {}
var _rest_rot: Dictionary = {}
var _rest_scl: Dictionary = {}

func _init() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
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
	var orb_bone: Bone2D = root.get_node("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")

	# Compute Head rig-local rest transform so expression overlays share Head pivot accurately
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

	# 1. Ensure expression overlay nodes (`eyes_hurt`, `eyes_low`, `eyes_focus`) exist cleanly on Head pivot
	for expr_id in ["eyes_hurt", "eyes_low", "eyes_focus"]:
		var part: Dictionary = spec["parts"][expr_id]
		var holder := vis.get_node_or_null(expr_id) as Node2D
		if holder == null:
			holder = Node2D.new()
			holder.name = expr_id
			vis.add_child(holder)
			holder.owner = root
		# Keep right after eyes_closed in draw order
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
		sp.offset = (Vector2(float(bb[0]), float(bb[1])) - head_world_pos).rotated(-head_world_rot) * 2.0
		sp.scale = Vector2(0.5, 0.5)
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

	# 1b. Ensure articulated Stage-1 fall limbs (`DieFallLegs`, `DieFallArmR`), Stage-2 prone layers (`DieProne`), & low-HP extended arm (`LowHpArmL`) exist cleanly
	_ensure_die_layers(root, skel, vis, texmap, float(spec.get("oversample", 2.0)))
	_ensure_low_hp_arm_layers(root, skel, vis, texmap, float(spec.get("oversample", 2.0)))

	# 2. Ensure CombatVFX container & animated AttackSlash + CastRing nodes exist
	var cvfx := root.get_node_or_null("CombatVFX") as Node2D
	if cvfx == null:
		cvfx = Node2D.new()
		cvfx.name = "CombatVFX"
		root.add_child(cvfx)
		cvfx.owner = root
		# Render in front of VisualLayers
		root.move_child(cvfx, amb.get_index())

	var slash_part: Dictionary = spec["parts"]["vfx_attack_slash"]
	var slash_holder := _ensure_sprite_holder(root, cvfx, "AttackSlash", slash_part, Vector2(280.0, -525.0), texmap, "CombatVFX/AttackSlash/Sprite")
	slash_holder.visible = false
	slash_holder.rotation = -0.18

	var ring_part: Dictionary = spec["parts"]["vfx_cast_ring"]
	var ring_holder := _ensure_sprite_holder(root, cvfx, "CastRing", ring_part, Vector2.ZERO, texmap, "CombatVFX/CastRing/Sprite")
	ring_holder.visible = false
	# Bind CastRing directly onto StaffOrbFloat via RemoteTransform2D so it orbits the raised crescent staff!
	var rt_ring := orb_bone.get_node_or_null("RT_cast_ring") as RemoteTransform2D
	if rt_ring == null:
		rt_ring = RemoteTransform2D.new()
		rt_ring.name = "RT_cast_ring"
		orb_bone.add_child(rt_ring)
		rt_ring.owner = root
	rt_ring.remote_path = rt_ring.get_path_to(ring_holder)
	rt_ring.update_position = true
	rt_ring.update_rotation = false
	rt_ring.update_scale = false

	# Ensure AmbientVFX nodes have clean baseline rest properties before capturing
	_record_rest_poses(root, skel)

	# 3. Preserve `idle_loop` seamlessly, inject reset tracks on `idle_loop` so transitions back never leak!
	var lib: AnimationLibrary = ap.get_animation_library("")
	if lib == null:
		lib = AnimationLibrary.new()
		ap.add_animation_library("", lib)

	var idle_anim: Animation = lib.get_animation("idle_loop")
	if idle_anim == null:
		push_error("Missing base idle_loop animation in denia_pink_rig.tscn!")
		quit(1)
		return
	_inject_common_reset_tracks(root, idle_anim, 4.0, "open", Color.WHITE)

	# 4. Author the 6 vanilla-parity combat animations
	_replace_anim(lib, "low_health_loop", _build_low_health_loop(root))
	_replace_anim(lib, "relaxed_loop", _build_relaxed_loop(root))
	_replace_anim(lib, "attack", _build_attack(root))
	_replace_anim(lib, "cast", _build_cast(root))
	_replace_anim(lib, "hurt", _build_hurt(root))
	_replace_anim(lib, "die", _build_die(root))

	ap.autoplay = "idle_loop"
	_configure_blend_times(ap)

	# Save augmented scene + updated texmap
	var out_ps := PackedScene.new()
	var perr := out_ps.pack(root)
	if perr != OK:
		push_error("Failed to pack augmented denia_pink_rig: %d" % perr)
		quit(1)
		return
	var serr := ResourceSaver.save(out_ps, SCENE_PATH)
	var mf := FileAccess.open(TEXMAP_PATH, FileAccess.WRITE)
	mf.store_string(JSON.stringify(texmap, "\t"))
	mf.close()
	root.free()
	print("Augmented denia_pink_rig with 7 animations + CombatVFX + expressions err=%d" % serr)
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
	var s1_path := "e:/STS2_mod/.cache/die_stage1_parts.json"
	var s2_path := "e:/STS2_mod/.cache/die_prone_parts.json"
	if not FileAccess.file_exists(s1_path) or not FileAccess.file_exists(s2_path):
		push_error("Missing die parts metadata JSONs in .cache!")
		return
	var s1: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(s1_path))
	var s2: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(s2_path))

	var root_bone: Bone2D = skel.get_node("Root")
	var hip_bone: Bone2D = root_bone.get_node("Hip")
	var armr_bone: Bone2D = hip_bone.get_node("Spine/Chest/ShoulderR/ArmR")

	# Stage-1 exact anatomical knee & elbow bones (hidden in non-die animations)
	var d_thigh_r := _ensure_bone(hip_bone, "DieThighR", Vector2(-18.0, 70.0), 152.0, root)
	var d_calf_r := _ensure_bone(d_thigh_r, "DieCalfR", Vector2(4.0, 152.0), 336.0, root)
	var d_thigh_l := _ensure_bone(hip_bone, "DieThighL", Vector2(42.0, 70.0), 152.0, root)
	var d_calf_l := _ensure_bone(d_thigh_l, "DieCalfL", Vector2(-4.0, 152.0), 336.0, root)
	var d_elbow_r := _ensure_bone(armr_bone, "DieElbowR", Vector2(-48.0, 111.0), 215.0, root)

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
		["die_calf_r", d_calf_r, Vector2(-14.0, -338.0)],
		["die_thigh_l", d_thigh_l, Vector2(42.0, -490.0)],
		["die_calf_l", d_calf_l, Vector2(38.0, -338.0)],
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
		["die_upper_arm_r", armr_bone, Vector2(-80.0, -833.0)],
		["die_forearm_r", d_elbow_r, Vector2(-128.0, -722.0)],
	]
	for item in arm_binds:
		var pid: String = item[0]
		var info: Dictionary = s1[pid]
		var bb: Array = info["bbox"]
		var bwpos: Vector2 = item[2]
		_attach_rigged_part(root, arm_group, pid, item[1], bwpos, String(info["png"]), (Vector2(float(bb[0]), float(bb[1])) - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/DieFallArmR")

	# Stage-2 Gravity-Collapsed Face-Down Prone Hierarchy (placed cleanly right before foreground `staff_body`!)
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
	var staff_node := vis.get_node_or_null("staff_body")
	if staff_node != null:
		vis.move_child(prone_group, staff_node.get_index())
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


func _ensure_low_hp_arm_layers(root: Node2D, skel: Skeleton2D, vis: Node2D, texmap: Dictionary, oversample: float) -> void:
	# 3-piece articulated left arm (`ShoulderL -> LowHpUpperArmL -> LowHpForearmL` + `HandL` palm) for natural open-elbow cane pose
	var shl_bone := skel.get_node("Root/Hip/Spine/Chest/ShoulderL") as Bone2D
	var handl_bone := shl_bone.get_node("ArmL/HandL") as Bone2D
	var lhp_upper := _ensure_bone(shl_bone, "LowHpUpperArmL", Vector2.ZERO, 75.0, root)
	var lhp_fore := _ensure_bone(lhp_upper, "LowHpForearmL", Vector2(24.0, 71.0), 146.0, root)

	var arm_group := vis.get_node_or_null("LowHpArmL") as Node2D
	if arm_group == null:
		arm_group = Node2D.new()
		arm_group.name = "LowHpArmL"
		vis.add_child(arm_group)
		arm_group.owner = root
	var al_node := vis.get_node_or_null("arm_l")
	if al_node != null:
		vis.move_child(arm_group, al_node.get_index() + 1)
	arm_group.visible = false

	# Draw order inside LowHpArmL: upper arm -> shoulder puff cap -> red glove palm -> sleeve/ruffle (all behind `staff_body` and `hand_l_fingers`)
	var specs := [
		["low_hp_upper_arm_l", lhp_upper, Vector2(98.0, -831.0), Vector2(67.0, -825.5), "res://images/code_anim/denia_pink/low_hp_upper_arm_l.png"],
		["low_hp_shoulder_l", shl_bone, Vector2(98.0, -831.0), Vector2(66.0, -854.0), "res://images/code_anim/denia_pink/low_hp_shoulder_l.png"],
		["low_hp_hand_l_palm", handl_bone, Vector2(266.0, -741.0), Vector2(200.0, -756.0), "res://images/code_anim/denia_pink/low_hp_hand_l_palm.png"],
		["low_hp_forearm_l", lhp_fore, Vector2(122.0, -760.0), Vector2(95.0, -789.0), "res://images/code_anim/denia_pink/low_hp_forearm_l.png"],
	]
	for item in specs:
		var pid: String = item[0]
		var bnode: Bone2D = item[1]
		var bwpos: Vector2 = item[2]
		var bbo: Vector2 = item[3]
		var png_path: String = item[4]
		_attach_rigged_part(root, arm_group, pid, bnode, bwpos, png_path, (bbo - bwpos) * oversample, Vector2.ONE / oversample, texmap, "VisualLayers/LowHpArmL")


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
	# Mirror STS2 SpineAnimationMix smoothness
	var loops := ["idle_loop", "low_health_loop", "relaxed_loop"]
	var actions := ["attack", "cast", "hurt"]
	for l in loops:
		for l2 in loops:
			if l != l2:
				ap.set_blend_time(l, l2, 0.28)
		for a in actions:
			var tin := 0.06 if a == "hurt" else 0.10
			var tout := 0.22
			ap.set_blend_time(l, a, tin)
			ap.set_blend_time(a, l, tout)
		ap.set_blend_time(l, "die", 0.12)
		ap.set_blend_time("die", l, 0.25)
	for a1 in actions:
		for a2 in actions:
			if a1 != a2:
				ap.set_blend_time(a1, a2, 0.08)
		ap.set_blend_time(a1, "die", 0.10)


func _bp(rel: String) -> String:
	return "Skeleton2D/Root" + ("" if rel == "" else "/" + rel)


func _k(anim: Animation, path: String, keys: Array, interp := Animation.INTERPOLATION_CUBIC, discrete := false) -> void:
	# Remove existing identical track if injecting onto idle_loop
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
	# Reset expressions, CombatVFX, detached staff, shadow, and AmbientVFX fade cleanly at t=0
	_k(anim, "VisualLayers/eyes_hurt:visible", [[0.0, expr_mode == "hurt"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/eyes_low:visible", [[0.0, expr_mode == "low"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/eyes_focus:visible", [[0.0, expr_mode == "focus"]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "CombatVFX/AttackSlash/Sprite:rotation", [[0.0, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "AmbientVFX:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers:modulate", [[0.0, body_mod], [dur, body_mod]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/ground_shadow:position", [[0.0, _rest_pos.get("VisualLayers/ground_shadow", Vector2.ZERO)], [dur, _rest_pos.get("VisualLayers/ground_shadow", Vector2.ZERO)]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/ground_shadow:scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]], Animation.INTERPOLATION_LINEAR)
	var staff_path := _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot")
	_k(anim, staff_path + ":position", [[0.0, _rest_pos.get(staff_path, Vector2.ZERO)], [dur, _rest_pos.get(staff_path, Vector2.ZERO)]], Animation.INTERPOLATION_LINEAR)
	var handl_path := _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL")
	_k(anim, "VisualLayers/hand_l_fingers:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	# Ensure core structural rest resets if missing from idle_loop (LegsBase / Neck / ShoulderL / ShoulderR / SkirtFront)
	var ensure_defaults := [
		["Skeleton2D/Root/LegsBase:position", Vector2.ZERO],
		["Skeleton2D/Root/LegsBase:rotation", 0.0],
		["Skeleton2D/Root/LegsBase:scale", Vector2.ONE],
		["Skeleton2D/Root/Hip/SkirtFront:rotation", 0.0],
		["Skeleton2D/Root/Hip/SkirtFront:scale", Vector2.ONE],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL:position", _rest_pos.get(_bp("Hip/Spine/Chest/ShoulderL"), Vector2(76.0, -96.0))],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderL:rotation", 0.0],
		["Skeleton2D/Root/Hip/Spine/Chest/ShoulderR:rotation", 0.0],
		["Skeleton2D/Root/Hip/Spine/Chest/Neck:rotation", 0.0],
		[handl_path + ":position", _rest_pos.get(handl_path, Vector2(168.0, 90.0))],
		[handl_path + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL/LowHpForearmL") + ":rotation", 0.0],
		[_bp("Hip/DieThighR") + ":rotation", 0.0],
		[_bp("Hip/DieThighR/DieCalfR") + ":rotation", 0.0],
		[_bp("Hip/DieThighL") + ":rotation", 0.0],
		[_bp("Hip/DieThighL/DieCalfL") + ":rotation", 0.0],
		[_bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", 0.0],
		[_bp("DieProneRoot/DieProneBody") + ":position", _rest_pos.get(_bp("DieProneRoot/DieProneBody"), Vector2(162.8, -88.0))],
		[_bp("DieProneRoot/DieProneBody") + ":rotation", 0.0],
		[_bp("DieProneRoot/DieProneBody") + ":scale", Vector2.ONE],
		[_bp("DieProneRoot/DieProneBody/DieProneLegs") + ":rotation", 0.0],
		[_bp("DieProneRoot/DieProneBody/DieProneTailTop") + ":rotation", 0.0],
		[_bp("DieProneRoot/DieProneBody/DieProneArmL") + ":rotation", 0.0],
		[_bp("DieProneRoot/DieProneBody/DieProneHairDrape") + ":rotation", 0.0],
	]
	if expr_mode != "low":
		_k(anim, "VisualLayers/arm_l:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
		_k(anim, "VisualLayers/LowHpArmL:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/legs_base:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/arm_r:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallLegs:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallLegs:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/DieFallArmR:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallArmR:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(anim, "VisualLayers/DieProne:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieProne:modulate", [[0.0, Color(1, 1, 1, 0)], [dur, Color(1, 1, 1, 0)]], Animation.INTERPOLATION_LINEAR)
	for st_id in ["cape_tail_l", "cape_tail_r", "hair_back", "torso", "skirt_front", "arm_l", "head_main", "eyes_closed", "ahoge", "staff_orb"]:
		_k(anim, "VisualLayers/%s:modulate" % st_id, [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	for pair in ensure_defaults:
		var p: String = pair[0]
		var found := false
		for i in range(anim.get_track_count()):
			if String(anim.track_get_path(i)) == p:
				found = true
				break
		if not found:
			_k(anim, p, [[0.0, pair[1]], [dur, pair[1]]], Animation.INTERPOLATION_LINEAR)


func _apply_neutral_baseline(anim: Animation, dur: float, include_limbs := true) -> void:
	# Helper to put neutral end/start keys for tracks when building new animations
	_k(anim, "VisualLayers/eyes_closed:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/legs_base:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/arm_r:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/arm_l:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/LowHpArmL:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallLegs:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieFallArmR:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieProne:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(anim, "VisualLayers/DieProne:modulate", [[0.0, Color(1, 1, 1, 0)], [dur, Color(1, 1, 1, 0)]], Animation.INTERPOLATION_LINEAR)
	for st_id in ["cape_tail_l", "cape_tail_r", "hair_back", "torso", "skirt_front", "arm_l", "head_main", "eyes_closed", "ahoge", "staff_orb"]:
		_k(anim, "VisualLayers/%s:modulate" % st_id, [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	if include_limbs:
		_k(anim, _bp("LegsBase") + ":position", [[0.0, Vector2.ZERO], [dur, Vector2.ZERO]])
		_k(anim, _bp("LegsBase") + ":rotation", [[0.0, 0.0], [dur, 0.0]])
		_k(anim, _bp("LegsBase") + ":scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]])
		_k(anim, _bp("Hip/SkirtFront") + ":rotation", [[0.0, 0.0], [dur, 0.0]])
		_k(anim, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]])
	var handl_path := _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL")
	_k(anim, handl_path + ":position", [[0.0, _rest_pos.get(handl_path, Vector2(168.0, 90.0))], [dur, _rest_pos.get(handl_path, Vector2(168.0, 90.0))]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL/LowHpForearmL") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/DieThighR") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/DieThighR/DieCalfR") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/DieThighL") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/DieThighL/DieCalfL") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)
	_k(anim, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", [[0.0, 0.0], [dur, 0.0]], Animation.INTERPOLATION_LINEAR)


func _build_low_health_loop(root: Node2D) -> Animation:
	var a := Animation.new()
	var dur := 4.0
	a.length = dur
	a.loop_mode = Animation.LOOP_LINEAR
	var ts := [0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0, 3.5, 4.0]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var spine_rest: Vector2 = _rest_pos[_bp("Hip/Spine")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var shl_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL")]
	var handl_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]

	# Fatigued grounded stance: feet planted motionless while leaning outward with an OPEN, extended left arm onto an IMMOVABLE cane!
	var legs_pos := Vector2(-2.0, 1.0)
	_k(a, _bp("LegsBase") + ":position", [[0.0, legs_pos], [dur, legs_pos]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("LegsBase") + ":rotation", [[0.0, -0.010], [dur, -0.010]], Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("LegsBase") + ":scale", [
		[0.0, Vector2(1.016, 0.972)],
		[1.0, Vector2(1.018, 0.969)],
		[2.0, Vector2(1.016, 0.972)],
		[3.0, Vector2(1.018, 0.969)],
		[4.0, Vector2(1.016, 0.972)],
	])

	# Swap rigid bent `arm_l` to articulated 3-piece `LowHpArmL` so elbow opens naturally!
	_k(a, "VisualLayers/arm_l:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/LowHpArmL:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)

	# Dense 2-bone Law-of-Cosines arm-IK + inverse-FK StaffRoot pin (Shoulder stays anchored at shl_rest; Staff tip & hand NEVER slip!)
	var staff_world_rot := -0.160  # Clean near-vertical (+2.6 deg) cane well outside torso & face!
	var tip_local := Vector2(-131.8, 629.5)
	var tip_world_x := 246.0
	var tip_world_y := 1.5
	var grip_world := Vector2(tip_world_x, tip_world_y) - tip_local.rotated(staff_world_rot)
	var xf_staff_planted := Transform2D(staff_world_rot, grip_world)

	var l1_vec := Vector2(24.0, 71.0)
	var l2_vec := handl_rest - l1_vec
	var l1 := l1_vec.length()
	var l2 := l2_vec.length()
	var a1_rest := l1_vec.angle()
	var a2_rest := l2_vec.angle()
	var handl_rest_ang := handl_rest.angle()
	var target_hand_world_rot := staff_world_rot  # Keep palm + fingers wrapping flush along the planted staff shaft

	var n_dense := 32
	var hip_p_k: Array = []
	var hip_r_k: Array = []
	var spine_r_k: Array = []
	var chest_p_k: Array = []
	var chest_r_k: Array = []
	var breath_s_k: Array = []
	var shl_p_k: Array = []
	var shl_r_k: Array = []
	var uparm_r_k: Array = []
	var forearm_r_k: Array = []
	var arml_r_k: Array = []
	var handl_p_k: Array = []
	var handl_r_k: Array = []
	var staff_p_k: Array = []
	var staff_r_k: Array = []

	for idx in range(n_dense + 1):
		var t := (float(idx) / float(n_dense)) * dur
		var ph := (t / dur) * TAU * 2.0
		var br := 0.5 * (1.0 - cos(ph))
		var sw := sin(ph * 0.5)

		var hp := hip_rest + Vector2(6.0 + 0.6 * sw, 28.0 + 2.2 * br)
		var hr := 0.022 + 0.004 * cos(ph)
		var sr := 0.036 + 0.008 * cos(ph - 0.15)
		var cp := chest_rest + Vector2(1.0, 1.8 * br)
		var cr := 0.034 + 0.008 * cos(ph - 0.25)
		var bs := Vector2(1.004 + 0.014 * br, 1.004 + 0.016 * br)

		var xf_chest := Transform2D(hr, hp) * Transform2D(sr, spine_rest) * Transform2D(cr, cp)
		var s_world := xf_chest * shl_rest
		var shl_r_local := -0.02
		var world_rot_shl := hr + sr + cr + shl_r_local

		var v_sg := grip_world - s_world
		var dist_sg := v_sg.length()
		var d_clamped := clampf(dist_sg, absf(l1 - l2) + 2.0, l1 + l2 - 0.5)
		var ang_sg := v_sg.angle()

		var cos_alpha := clampf((l1 * l1 + d_clamped * d_clamped - l2 * l2) / (2.0 * l1 * d_clamped), -1.0, 1.0)
		var alpha := acos(cos_alpha)
		var cos_elbow := clampf((l1 * l1 + l2 * l2 - d_clamped * d_clamped) / (2.0 * l1 * l2), -1.0, 1.0)
		var elbow_inner := acos(cos_elbow)

		var upper_world_ang := ang_sg + alpha
		var fore_world_ang := upper_world_ang - (PI - elbow_inner)
		var up_world_rot := upper_world_ang - a1_rest
		var up_r_local := wrapf(up_world_rot - world_rot_shl, -PI, PI)
		var fore_world_rot := fore_world_ang - a2_rest
		var fore_r_local := wrapf(fore_world_rot - up_world_rot, -PI, PI)

		var world_rot_arml := ang_sg - handl_rest_ang
		var arml_r_local := wrapf(world_rot_arml - world_rot_shl, -PI, PI)
		var handl_pos_local := handl_rest.normalized() * dist_sg
		var handl_r_local := wrapf(target_hand_world_rot - world_rot_arml, -PI, PI)

		var xf_hand := xf_chest * Transform2D(shl_r_local, shl_rest) * Transform2D(arml_r_local, Vector2.ZERO) * Transform2D(handl_r_local, handl_pos_local)
		var xf_staff_local := xf_hand.affine_inverse() * xf_staff_planted

		hip_p_k.append([t, hp])
		hip_r_k.append([t, hr])
		spine_r_k.append([t, sr])
		chest_p_k.append([t, cp])
		chest_r_k.append([t, cr])
		breath_s_k.append([t, bs])
		shl_p_k.append([t, shl_rest])
		shl_r_k.append([t, shl_r_local])
		uparm_r_k.append([t, up_r_local])
		forearm_r_k.append([t, fore_r_local])
		arml_r_k.append([t, arml_r_local])
		handl_p_k.append([t, handl_pos_local])
		handl_r_k.append([t, handl_r_local])
		staff_p_k.append([t, xf_staff_local.origin])
		staff_r_k.append([t, xf_staff_local.get_rotation()])

	_k(a, _bp("Hip") + ":position", hip_p_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip") + ":rotation", hip_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine") + ":rotation", spine_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest") + ":position", chest_p_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", chest_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", breath_s_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":position", shl_p_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", shl_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL") + ":rotation", uparm_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/LowHpUpperArmL/LowHpForearmL") + ":rotation", forearm_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", arml_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":position", handl_p_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", handl_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":position", staff_p_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", staff_r_k, Animation.INTERPOLATION_LINEAR)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", _vec_wave(ts, orb_rest + Vector2(0, 2.0), 0.4, 1.4, 0.0, 0.5, 2.0, dur))

	# Head droops slightly with gentle exhausted nod & slow tired free right arm sway
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", _cos_wave(ts, 0.007, 0.012, -0.4, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _cos_wave(ts, 0.015, 0.026, -0.5, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", _cos_wave(ts, 0.030, 0.024, -0.9, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", _cos_wave(ts, 0.008, -0.010, 0.2, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _cos_wave(ts, 0.014, -0.014, -0.3, 2.0, dur))

	# Trailing hair, cape & ribbons hang softly (staff ribbons keep very calm draft since staff is planted stationary!)
	_k(a, _bp("Hip/SkirtFront") + ":rotation", _cos_wave(ts, 0.007, 0.008, -0.3, 2.0, dur))
	_k(a, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2(1.005, 0.995)], [2.0, Vector2(1.008, 0.992)], [4.0, Vector2(1.005, 0.995)]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _cos_wave(ts, 0.012, -0.025, -0.7, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _cos_wave(ts, 0.022, 0.032, -1.1, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", _cos_wave(ts, 0.026, 0.038, -1.5, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _cos_wave(ts, 0.015, 0.020, -0.8, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", _cos_wave(ts, 0.020, 0.028, -1.2, 2.0, dur))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", _cos_wave(ts, 0.014, 0.022, -0.6, 2.0, dur))
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", _cos_wave(ts, 0.020, 0.028, -1.0, 2.0, dur))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", _cos_wave(ts, 0.014, 0.055, -0.6, 2.0, dur))
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", _cos_wave(ts, 0.019, -0.025, -1.0, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", _cos_wave(ts, 0.012, -0.04, -0.6, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", _cos_wave(ts, 0.016, -0.02, -1.1, 2.0, dur))

	# Dimmer flickering orb glow
	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", [[0.0, Vector2(0.58, 0.58)], [1.0, Vector2(0.76, 0.76)], [2.0, Vector2(0.56, 0.56)], [3.0, Vector2(0.74, 0.74)], [4.0, Vector2(0.58, 0.58)]])
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color(0.82, 0.78, 0.94, 0.65)], [1.0, Color(0.86, 0.80, 0.98, 0.80)], [4.0, Color(0.82, 0.78, 0.94, 0.65)]])

	_inject_common_reset_tracks(root, a, dur, "low", Color(0.92, 0.91, 0.97, 1.0))
	return a


func _build_relaxed_loop(root: Node2D) -> Animation:
	var a := Animation.new()
	var dur := 6.0
	a.length = dur
	a.loop_mode = Animation.LOOP_LINEAR
	var ts := [0.0, 0.75, 1.5, 2.25, 3.0, 3.75, 4.5, 5.25, 6.0]
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]

	_apply_neutral_baseline(a, dur, false)
	_k(a, _bp("LegsBase") + ":position", _vec_wave(ts, Vector2.ZERO, 1.0, 0.0, 0.0, 0.0, 1.0, dur))
	_k(a, _bp("LegsBase") + ":rotation", _sin_wave(ts, 0.006, 0.0, 0.0, 1.0, dur))
	_k(a, _bp("LegsBase") + ":scale", _vec_wave(ts, Vector2.ONE, 0.003, 0.004, 0.0, 0.3, 2.0, dur))

	# Serene relaxed poise: subtle torso shift following gentle arm swing & loose staff
	_k(a, _bp("Hip") + ":position", _vec_wave(ts, hip_rest + Vector2(0.0, -1.5), 2.2, 1.8, 0.0, 0.2, 1.0, dur))
	_k(a, _bp("Hip") + ":rotation", _sin_wave(ts, 0.008, -0.002, 0.1, 1.0, dur))
	_k(a, _bp("Hip/Spine") + ":rotation", _sin_wave(ts, 0.010, -0.005, -0.2, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest") + ":position", _vec_wave(ts, chest_rest, 0.7, 1.2, 0.0, 0.4, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _sin_wave(ts, 0.011, -0.006, -0.35, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", _vec_wave(ts, Vector2(1.003, 1.003), 0.007, 0.008, 0.0, 0.0, 2.0, dur))

	# Head & ahoge pleasant light tilt
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", _cos_wave(ts, 0.008, -0.004, -0.4, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _cos_wave(ts, 0.018, -0.008, -0.5, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", _cos_wave(ts, 0.042, -0.015, -1.0, 2.0, dur))

	# Relaxed loose staff grip & expressive free arm sway
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", _sin_wave(ts, 0.020, -0.015, -0.3, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _sin_wave(ts, 0.042, -0.025, -0.45, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", _cos_wave(ts, 0.032, -0.015, -0.6, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", _sin_wave(ts, 0.050, -0.030, -0.5, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", _vec_wave(ts, orb_rest + Vector2(0, -3.5), 1.8, 4.0, 0.2, 0.0, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", _cos_wave(ts, 0.022, 0.015, -0.2, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _sin_wave(ts, 0.075, 0.018, -0.6, 1.0, dur))

	_k(a, _bp("Hip/SkirtFront") + ":rotation", _sin_wave(ts, 0.012, 0.0, -0.4, 1.0, dur))
	_k(a, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2.ONE], [3.0, Vector2(1.005, 1.002)], [6.0, Vector2.ONE]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _sin_wave(ts, 0.025, 0.005, -0.8, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _sin_wave(ts, 0.032, 0.005, -1.2, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", _sin_wave(ts, 0.040, 0.005, -1.6, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _cos_wave(ts, 0.022, -0.005, -0.8, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", _cos_wave(ts, 0.030, -0.005, -1.3, 1.0, dur))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", _sin_wave(ts, 0.022, 0.005, -0.7, 1.0, dur))
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", _sin_wave(ts, 0.030, 0.005, -1.1, 1.0, dur))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", _sin_wave(ts, 0.020, -0.005, -0.7, 1.0, dur))
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", _sin_wave(ts, 0.028, -0.005, -1.1, 1.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", _sin_wave(ts, 0.040, 0.012, -0.6, 2.0, dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", _sin_wave(ts, 0.056, 0.018, -1.2, 2.0, dur))

	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", _vec_wave(ts, Vector2(0.95, 0.95), 0.14, 0.14, 0.0, 0.0, 2.0, dur))
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]])

	_inject_common_reset_tracks(root, a, dur, "open", Color.WHITE)
	return a


func _build_attack(root: Node2D) -> Animation:
	# 0.96s crisp RPG strike synced to Denia.AttackAnimDelay = 0.20s!
	var a := Animation.new()
	var dur := 0.96
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]

	_apply_neutral_baseline(a, dur, false)

	# Anticipation (0.12) -> Impact (0.20) -> Overshoot (0.28) -> Recoil settle (0.58) -> Rest (0.96)
	# Legs & feet provide crisp anchored weight transfer; torso stays compact & naturally follows arms!
	_k(a, _bp("LegsBase") + ":position", [[0.0, Vector2.ZERO], [0.11, Vector2(-5, 2)], [0.20, Vector2(9, 1)], [0.28, Vector2(10, 2)], [0.58, Vector2(2, 0)], [0.96, Vector2.ZERO]])
	_k(a, _bp("LegsBase") + ":rotation", [[0.0, 0.0], [0.11, -0.025], [0.20, 0.036], [0.28, 0.042], [0.58, 0.008], [0.96, 0.0]])
	_k(a, _bp("LegsBase") + ":scale", [[0.0, Vector2.ONE], [0.11, Vector2(1.028, 0.948)], [0.20, Vector2(1.016, 0.972)], [0.28, Vector2(1.020, 0.966)], [0.58, Vector2(0.998, 1.003)], [0.96, Vector2.ONE]])

	_k(a, _bp("Hip") + ":position", [[0.0, hip_rest], [0.11, hip_rest + Vector2(-10, 8)], [0.20, hip_rest + Vector2(16, 5)], [0.28, hip_rest + Vector2(18, 6)], [0.58, hip_rest + Vector2(2, -1)], [0.96, hip_rest]])
	_k(a, _bp("Hip") + ":rotation", [[0.0, 0.0], [0.11, -0.026], [0.20, 0.036], [0.28, 0.042], [0.58, 0.004], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine") + ":rotation", [[0.0, 0.0], [0.11, -0.042], [0.20, 0.058], [0.28, 0.066], [0.58, -0.006], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest") + ":position", [[0.0, chest_rest], [0.11, chest_rest + Vector2(-1.5, 1.5)], [0.20, chest_rest + Vector2(3.0, 1.0)], [0.58, chest_rest], [0.96, chest_rest]])
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", [[0.0, 0.0], [0.11, -0.050], [0.20, 0.070], [0.28, 0.080], [0.58, -0.008], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", [[0.0, Vector2.ONE], [0.11, Vector2(1.015, 0.990)], [0.22, Vector2(1.020, 1.015)], [0.96, Vector2.ONE]])

	# Focused head & reactive ahoge
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", [[0.0, 0.0], [0.11, 0.022], [0.20, -0.030], [0.58, 0.008], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", [[0.0, 0.0], [0.11, -0.030], [0.20, -0.052], [0.30, -0.038], [0.60, 0.008], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", [[0.0, 0.0], [0.13, 0.14], [0.25, -0.22], [0.46, 0.10], [0.72, -0.04], [0.96, 0.0]])

	# HORIZONTAL SWEEP ATTACK: coil orb cleanly beside shoulder -> whip horizontally across front (+X)!
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", [[0.0, 0.0], [0.11, -0.16], [0.20, 0.18], [0.28, 0.22], [0.58, -0.02], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", [[0.0, 0.0], [0.11, -0.36], [0.20, 0.20], [0.28, 0.26], [0.58, -0.04], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", [[0.0, 0.0], [0.11, -0.18], [0.20, 0.28], [0.28, 0.34], [0.58, -0.03], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", [[0.0, 0.0], [0.11, -0.46], [0.20, 0.90], [0.28, 1.04], [0.56, -0.08], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", [[0.0, orb_rest], [0.12, orb_rest + Vector2(-8, -4)], [0.20, orb_rest + Vector2(18, 2)], [0.45, orb_rest + Vector2(3, -2)], [0.96, orb_rest]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", [[0.0, 0.0], [0.11, 0.16], [0.20, -0.24], [0.58, 0.02], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", [[0.0, 0.0], [0.11, 0.34], [0.20, -0.50], [0.28, -0.56], [0.58, 0.05], [0.96, 0.0]])

	# Skirt flare & secondary whip trails across hair, cape swallowtails, and staff ribbon
	_k(a, _bp("Hip/SkirtFront") + ":rotation", [[0.0, 0.0], [0.12, 0.04], [0.22, -0.05], [0.34, -0.04], [0.60, 0.02], [0.96, 0.0]])
	_k(a, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2.ONE], [0.22, Vector2(1.03, 0.99)], [0.58, Vector2(0.995, 1.005)], [0.96, Vector2.ONE]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", [[0.0, 0.0], [0.14, 0.09], [0.26, -0.15], [0.46, 0.08], [0.72, -0.02], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", [[0.0, 0.0], [0.16, 0.13], [0.30, -0.20], [0.52, 0.12], [0.78, -0.04], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", [[0.0, 0.0], [0.18, 0.16], [0.34, -0.24], [0.56, 0.15], [0.82, -0.05], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", [[0.0, 0.0], [0.14, -0.08], [0.28, 0.14], [0.52, -0.07], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", [[0.0, 0.0], [0.16, -0.13], [0.32, 0.20], [0.56, -0.10], [0.96, 0.0]])
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", [[0.0, 0.0], [0.15, 0.10], [0.28, -0.16], [0.54, 0.07], [0.96, 0.0]])
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", [[0.0, 0.0], [0.17, 0.14], [0.32, -0.21], [0.58, 0.09], [0.96, 0.0]])
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", [[0.0, 0.0], [0.15, -0.09], [0.28, 0.15], [0.54, -0.06], [0.96, 0.0]])
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", [[0.0, 0.0], [0.17, -0.13], [0.32, 0.20], [0.58, -0.08], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", [[0.0, 0.0], [0.14, 0.24], [0.26, -0.38], [0.46, 0.22], [0.72, -0.06], [0.96, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", [[0.0, 0.0], [0.16, 0.34], [0.30, -0.50], [0.52, 0.28], [0.78, -0.09], [0.96, 0.0]])

	# Orb burst + Horizontal foreshortened Crescent Slash VFX sweeping left-to-right at chest height!
	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", [[0.0, Vector2(0.9, 0.9)], [0.14, Vector2(1.3, 1.3)], [0.22, Vector2(2.15, 2.15)], [0.48, Vector2(1.05, 1.05)], [0.96, Vector2(0.9, 0.9)]])
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color.WHITE], [0.20, Color(1.25, 1.15, 1.35, 1.0)], [0.55, Color.WHITE], [0.96, Color.WHITE]])

	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, true], [0.48, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]])

	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false], [0.13, true], [0.46, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash/Sprite:rotation", [[0.0, 1.48], [dur, 1.48]], Animation.INTERPOLATION_LINEAR)
	_k(a, "CombatVFX/AttackSlash:position", [[0.13, Vector2(245, -730)], [0.22, Vector2(345, -700)], [0.45, Vector2(405, -685)]])
	_k(a, "CombatVFX/AttackSlash:rotation", [[0.13, -0.05], [0.24, 0.03], [0.45, 0.09]])
	_k(a, "CombatVFX/AttackSlash:scale", [[0.13, Vector2(1.40, 0.52)], [0.22, Vector2(2.45, 0.72)], [0.45, Vector2(2.65, 0.66)]])
	_k(a, "CombatVFX/AttackSlash/Sprite:material:shader_parameter/progress", [[0.13, -0.05], [0.22, 0.72], [0.45, 1.42]], Animation.INTERPOLATION_LINEAR)
	_k(a, "CombatVFX/AttackSlash/Sprite:material:shader_parameter/intensity", [[0.13, 1.5], [0.22, 2.65], [0.45, 0.45]], Animation.INTERPOLATION_LINEAR)
	return a


func _build_cast(root: Node2D) -> Animation:
	# 1.26s harmonic spell channel: extend staff diagonally FORWARD & UPWARD (+X, -Y) toward enemies!
	var a := Animation.new()
	var dur := 1.26
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]

	_apply_neutral_baseline(a, dur, false)

	# Light tiptoe stance stretch while feet remain grounded near shadow!
	_k(a, _bp("LegsBase") + ":position", [[0.0, Vector2.ZERO], [0.20, Vector2(0, -4)], [0.58, Vector2(0, -5)], [0.98, Vector2(0, -1)], [1.26, Vector2.ZERO]])
	_k(a, _bp("LegsBase") + ":rotation", [[0.0, 0.0], [0.22, -0.010], [0.62, -0.012], [1.26, 0.0]])
	_k(a, _bp("LegsBase") + ":scale", [[0.0, Vector2.ONE], [0.20, Vector2(0.992, 1.016)], [0.58, Vector2(0.990, 1.020)], [1.02, Vector2(1.005, 0.995)], [1.26, Vector2.ONE]])

	# Modest natural chest rise following the forward-extended casting arm
	_k(a, _bp("Hip") + ":position", [[0.0, hip_rest], [0.20, hip_rest + Vector2(3, -10)], [0.55, hip_rest + Vector2(4, -12)], [0.95, hip_rest + Vector2(1, 2)], [1.26, hip_rest]])
	_k(a, _bp("Hip") + ":rotation", [[0.0, 0.0], [0.22, 0.008], [0.58, 0.012], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine") + ":rotation", [[0.0, 0.0], [0.22, -0.018], [0.58, -0.022], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest") + ":position", [[0.0, chest_rest], [0.22, chest_rest + Vector2(1, -2)], [0.58, chest_rest + Vector2(1.5, -3)], [1.26, chest_rest]])
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", [[0.0, 0.0], [0.22, -0.022], [0.58, -0.028], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", [[0.0, Vector2.ONE], [0.24, Vector2(1.018, 1.020)], [0.62, Vector2(1.022, 1.022)], [1.26, Vector2.ONE]])

	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", [[0.0, 0.0], [0.22, -0.010], [0.60, -0.015], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", [[0.0, 0.0], [0.22, -0.032], [0.60, -0.042], [1.0, 0.010], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", [[0.0, 0.0], [0.24, -0.14], [0.62, 0.10], [0.95, -0.04], [1.26, 0.0]])

	# Thrust crescent staff FORWARD & UPWARD (+X, -Y) toward enemy front!
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", [[0.0, 0.0], [0.20, -0.20], [0.56, -0.24], [1.0, 0.03], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", [[0.0, 0.0], [0.20, -0.46], [0.56, -0.52], [1.0, 0.05], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", [[0.0, 0.0], [0.20, 0.24], [0.56, 0.28], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", [[0.0, 0.0], [0.20, 0.96], [0.56, 1.12], [1.0, 0.06], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", [[0.0, orb_rest], [0.22, orb_rest + Vector2(6, -12)], [0.58, orb_rest + Vector2(8, -14)], [1.02, orb_rest + Vector2(0, 3)], [1.26, orb_rest]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", [[0.0, 0.0], [0.20, 0.18], [0.56, 0.24], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", [[0.0, 0.0], [0.20, 0.48], [0.56, 0.56], [1.0, -0.05], [1.26, 0.0]])

	# Gentle skirt/hair/ribbon float wave
	_k(a, _bp("Hip/SkirtFront") + ":rotation", [[0.0, 0.0], [0.24, -0.02], [0.62, 0.015], [1.26, 0.0]])
	_k(a, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2.ONE], [0.24, Vector2(1.032, 0.985)], [0.64, Vector2(1.040, 0.980)], [1.05, Vector2(0.995, 1.005)], [1.26, Vector2.ONE]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", [[0.0, 0.0], [0.26, 0.09], [0.68, -0.07], [1.02, 0.03], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", [[0.0, 0.0], [0.30, 0.13], [0.74, -0.10], [1.06, 0.04], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", [[0.0, 0.0], [0.34, 0.16], [0.80, -0.12], [1.10, 0.04], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", [[0.0, 0.0], [0.26, -0.09], [0.68, 0.07], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", [[0.0, 0.0], [0.30, -0.13], [0.74, 0.11], [1.26, 0.0]])
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", [[0.0, 0.0], [0.28, 0.09], [0.70, -0.06], [1.26, 0.0]])
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", [[0.0, 0.0], [0.32, 0.13], [0.76, -0.09], [1.26, 0.0]])
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", [[0.0, 0.0], [0.28, -0.09], [0.70, 0.06], [1.26, 0.0]])
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", [[0.0, 0.0], [0.32, -0.13], [0.76, 0.09], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", [[0.0, 0.0], [0.26, 0.20], [0.64, -0.16], [0.98, 0.07], [1.26, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", [[0.0, 0.0], [0.32, 0.26], [0.70, -0.24], [1.04, 0.10], [1.26, 0.0]])

	# Expanding rotating Harmonic Magic Circle around StaffOrbFloat + orb bloom flare!
	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", [[0.0, Vector2(0.9, 0.9)], [0.22, Vector2(2.35, 2.35)], [0.62, Vector2(1.95, 1.95)], [1.10, Vector2(1.0, 1.0)], [1.26, Vector2(0.9, 0.9)]])
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color.WHITE], [0.28, Color(1.15, 1.20, 1.40, 1.0)], [0.95, Color.WHITE], [1.26, Color.WHITE]])

	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false], [0.12, true], [0.96, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:scale", [[0.12, Vector2(0.30, 0.30)], [0.28, Vector2(1.18, 1.18)], [0.66, Vector2(1.42, 1.42)], [0.95, Vector2(1.65, 1.65)]])
	_k(a, "CombatVFX/CastRing/Sprite:material:shader_parameter/progress", [[0.12, 0.0], [0.95, 1.0]], Animation.INTERPOLATION_LINEAR)
	_k(a, "CombatVFX/CastRing/Sprite:material:shader_parameter/intensity", [[0.12, 1.2], [0.32, 2.05], [0.95, 0.4]], Animation.INTERPOLATION_LINEAR)

	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]])
	return a


func _build_hurt(root: Node2D) -> Animation:
	# 0.76s immediate zero-windup impact flinch -> compact torso recoil -> guard restore
	var a := Animation.new()
	var dur := 0.76
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]

	_apply_neutral_baseline(a, dur, false)

	# Quick knee bend brace under hit
	_k(a, _bp("LegsBase") + ":position", [[0.0, Vector2(-5, 2)], [0.09, Vector2(-8, 3)], [0.30, Vector2(-3, 1)], [0.76, Vector2.ZERO]])
	_k(a, _bp("LegsBase") + ":rotation", [[0.0, -0.022], [0.09, -0.032], [0.30, -0.010], [0.76, 0.0]])
	_k(a, _bp("LegsBase") + ":scale", [[0.0, Vector2(1.028, 0.942)], [0.09, Vector2(1.036, 0.928)], [0.34, Vector2(1.012, 0.980)], [0.76, Vector2.ONE]])

	# Restrained torso recoil following shoulder/arm impact (down from -42/+26 throw!)
	_k(a, _bp("Hip") + ":position", [[0.0, hip_rest + Vector2(-10, 7)], [0.08, hip_rest + Vector2(-15, 10)], [0.22, hip_rest + Vector2(-7, 5)], [0.46, hip_rest + Vector2(2, -1)], [0.76, hip_rest]])
	_k(a, _bp("Hip") + ":rotation", [[0.0, -0.030], [0.08, -0.042], [0.24, -0.018], [0.48, 0.008], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine") + ":rotation", [[0.0, -0.040], [0.08, -0.058], [0.26, -0.018], [0.48, 0.012], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest") + ":position", [[0.0, chest_rest + Vector2(-1.5, 1.5)], [0.09, chest_rest + Vector2(-2.5, 2.5)], [0.76, chest_rest]])
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", [[0.0, -0.038], [0.08, -0.055], [0.28, -0.012], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", [[0.0, Vector2(0.98, 1.015)], [0.14, Vector2(1.015, 0.99)], [0.76, Vector2.ONE]])

	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", [[0.0, 0.022], [0.10, 0.038], [0.34, -0.015], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", [[0.0, 0.042], [0.10, 0.068], [0.34, -0.020], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", [[0.0, 0.18], [0.13, 0.28], [0.34, -0.15], [0.56, 0.07], [0.76, 0.0]])

	# Sharp defensive arm & staff recoil
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", [[0.0, -0.14], [0.09, -0.22], [0.32, 0.05], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", [[0.0, 0.24], [0.09, 0.40], [0.32, -0.06], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", [[0.0, 0.16], [0.09, 0.28], [0.32, -0.05], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", [[0.0, 0.26], [0.10, 0.44], [0.34, -0.08], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", [[0.0, orb_rest + Vector2(6, 9)], [0.18, orb_rest + Vector2(-3, -6)], [0.76, orb_rest]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", [[0.0, -0.18], [0.09, -0.28], [0.34, 0.05], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", [[0.0, -0.34], [0.09, -0.52], [0.36, 0.12], [0.76, 0.0]])

	# Secondary hair/cape/ribbon flutter
	_k(a, _bp("Hip/SkirtFront") + ":rotation", [[0.0, -0.03], [0.12, 0.04], [0.36, -0.015], [0.76, 0.0]])
	_k(a, _bp("Hip/SkirtFront") + ":scale", [[0.0, Vector2(1.02, 0.985)], [0.76, Vector2.ONE]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", [[0.0, 0.09], [0.14, 0.16], [0.38, -0.08], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", [[0.0, 0.12], [0.17, 0.21], [0.42, -0.10], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", [[0.0, 0.14], [0.20, 0.25], [0.46, -0.12], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", [[0.0, -0.08], [0.14, -0.15], [0.40, 0.07], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", [[0.0, -0.11], [0.18, -0.20], [0.44, 0.09], [0.76, 0.0]])
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", [[0.0, 0.09], [0.15, 0.15], [0.40, -0.06], [0.76, 0.0]])
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", [[0.0, 0.11], [0.18, 0.19], [0.44, -0.09], [0.76, 0.0]])
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", [[0.0, -0.08], [0.15, -0.14], [0.40, 0.05], [0.76, 0.0]])
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", [[0.0, -0.11], [0.18, -0.18], [0.44, 0.08], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", [[0.0, 0.16], [0.15, 0.28], [0.40, -0.14], [0.76, 0.0]])
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", [[0.0, 0.22], [0.19, 0.36], [0.45, -0.20], [0.76, 0.0]])

	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", [[0.0, Vector2(0.70, 0.70)], [0.22, Vector2(0.85, 0.85)], [0.76, Vector2(0.90, 0.90)]])
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color(0.9, 0.75, 0.85, 0.7)], [0.35, Color.WHITE], [0.76, Color.WHITE]])
	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE], [dur, Color.WHITE]], Animation.INTERPOLATION_LINEAR)

	# Brief red-pink hit tint flash + wincing > < face!
	_k(a, "VisualLayers:modulate", [[0.0, Color(1.42, 0.74, 0.82, 1.0)], [0.10, Color(1.22, 0.84, 0.90, 1.0)], [0.28, Color.WHITE], [0.76, Color.WHITE]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, true], [0.54, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	return a


func _build_die(root: Node2D) -> Animation:
	# 1.80s two-stage articulated collapse:
	# - Stage 1 (0.00 -> 0.56s): knee-buckle crouch drop (feet grounded!) -> forward pitch with gravity-sagging skirt/cape/hair -> elbow-bent right arm bracing + detached falling staff
	# - Stage 2 (0.44 -> 1.80s): seamless impact hand-off onto gravity-collapsed face-down prone pose (`DieProne`), trailing hair draping OVER body & floor + top swallowtail/arm settle + foreground staff landing flat!
	var a := Animation.new()
	var dur := 1.80
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	var hip_rest: Vector2 = _rest_pos[_bp("Hip")]
	var spine_rest: Vector2 = _rest_pos[_bp("Hip/Spine")]
	var chest_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest")]
	var shl_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL")]
	var arml_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL")]
	var handl_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL")]
	var staff_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot")]
	var orb_rest: Vector2 = _rest_pos[_bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat")]
	var dp_body_rest: Vector2 = _rest_pos[_bp("DieProneRoot/DieProneBody")]

	# Toggle articulated legs/arm_r for Stage 1 and snap-swap cleanly at impact (0.48s -> 0.51s)
	_k(a, "VisualLayers/legs_base:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, true], [0.52, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, true], [0.52, false]], Animation.INTERPOLATION_LINEAR, true)

	# Solved biomechanical knee-drop keeping knees, shins, and skirt strictly above y=0 floor and aligned with DieProneBody at t=0.48s!
	var t_die := [0.0, 0.12, 0.24, 0.34, 0.42, 0.48, 0.65, 1.80]
	var hip_pos_keys := [
		hip_rest,
		Vector2(-9.0, -521.3),
		Vector2(-20.0, -395.0),
		Vector2(-32.0, -270.0),
		Vector2(-42.0, -155.0),
		Vector2(-48.0, -108.0),
		Vector2(-48.0, -108.0),
		Vector2(-48.0, -108.0),
	]
	var hip_rot_keys := [0.0, -0.03, 0.14, 0.56, 1.16, 1.48, 1.48, 1.48]
	var spine_rot_keys := [0.0, -0.04, 0.04, 0.08, 0.07, 0.06, 0.06, 0.06]
	var chest_pos_keys := [
		chest_rest,
		chest_rest + Vector2(-1, 2),
		chest_rest + Vector2(1, 2),
		chest_rest + Vector2(2, 2),
		chest_rest + Vector2(2, 2),
		chest_rest + Vector2(2, 2),
		chest_rest + Vector2(2, 2),
		chest_rest + Vector2(2, 2),
	]
	var chest_rot_keys := [0.0, -0.03, 0.06, 0.08, 0.08, 0.08, 0.08, 0.08]
	var shl_rot_keys := [0.0, -0.14, 0.08, 0.18, 0.04, -0.12, -0.12, -0.12]
	var arml_rot_keys := [0.0, 0.20, 0.42, 0.56, 0.30, 0.12, 0.10, 0.10]
	var handl_rot_keys := [0.0, 0.10, 0.18, 0.12, 0.04, 0.00, 0.00, 0.00]

	var make_kv := func(vals: Array) -> Array:
		var out: Array = []
		for i in range(t_die.size()):
			out.append([t_die[i], vals[i]])
		return out

	_k(a, _bp("Hip") + ":position", make_kv.call(hip_pos_keys))
	_k(a, _bp("Hip") + ":rotation", make_kv.call(hip_rot_keys))
	_k(a, _bp("Hip/Spine") + ":rotation", make_kv.call(spine_rot_keys))
	_k(a, _bp("Hip/Spine/Chest") + ":position", make_kv.call(chest_pos_keys))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", make_kv.call(chest_rot_keys))
	_k(a, _bp("Hip/Spine/Chest/ChestBreathing") + ":scale", [[0.0, Vector2.ONE], [0.54, Vector2(0.992, 0.992)], [1.80, Vector2(0.99, 0.99)]])

	# Knee-bending thigh & calf tracks: knees bend onto ground around 0.24-0.34, then legs sweep horizontally back onto floor by 0.42-0.48 (zero underground dip!)
	var thigh_l_k := [0.0, -0.28, -0.58, -0.84, 0.16, 0.02, 0.02, 0.02]
	var calf_l_k := [0.0, 0.58, 1.24, 1.72, 0.24, 0.04, 0.04, 0.04]
	var thigh_r_k := [0.0, -0.24, -0.52, -0.78, 0.18, 0.04, 0.04, 0.04]
	var calf_r_k := [0.0, 0.52, 1.16, 1.64, 0.20, 0.02, 0.02, 0.02]
	_k(a, _bp("Hip/DieThighL") + ":rotation", make_kv.call(thigh_l_k))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", make_kv.call(calf_l_k))
	_k(a, _bp("Hip/DieThighR") + ":rotation", make_kv.call(thigh_r_k))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", make_kv.call(calf_r_k))

	# Head turns face-down toward floor matching DieProne head cleanly
	_k(a, _bp("Hip/Spine/Chest/Neck") + ":rotation", make_kv.call([0.0, 0.05, 0.14, 0.20, 0.06, -0.05, -0.05, -0.05]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", make_kv.call([0.0, 0.08, 0.18, 0.22, 0.10, 0.05, 0.05, 0.05]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", [[0.0, 0.0], [0.16, 0.18], [0.46, -0.24], [0.65, 0.06], [1.80, 0.06]])

	# Elbow-articulated arms
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":rotation", make_kv.call(shl_rot_keys))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", make_kv.call(arml_rot_keys))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", make_kv.call(handl_rot_keys))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR") + ":rotation", make_kv.call([0.0, -0.06, -0.14, -0.24, -0.32, -0.35, -0.35, -0.35]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", make_kv.call([0.0, -0.16, -0.56, -0.94, -1.16, -1.25, -1.25, -1.25]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", make_kv.call([0.0, 0.26, 0.80, 1.12, 1.28, 1.35, 1.35, 1.35]))

	# Gravity-obedient Stage-1 skirt, cape swallowtails & hair (kept cleanly above floor line during crouch & pitch!)
	_k(a, _bp("Hip/SkirtFront") + ":rotation", make_kv.call([0.0, 0.03, -0.14, -0.48, -0.96, -1.16, -1.16, -1.16]))
	_k(a, _bp("Hip/SkirtFront") + ":scale", make_kv.call([Vector2.ONE, Vector2(1.01, 0.99), Vector2(1.02, 0.92), Vector2(1.02, 0.82), Vector2(1.03, 0.72), Vector2(1.03, 0.72), Vector2(1.03, 0.72), Vector2(1.03, 0.72)]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", make_kv.call([0.0, 0.08, -0.14, -0.48, -0.84, -0.98, -0.98, -0.98]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", make_kv.call([0.0, 0.10, -0.12, -0.36, -0.60, -0.72, -0.72, -0.72]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3") + ":rotation", make_kv.call([0.0, 0.12, -0.08, -0.28, -0.48, -0.56, -0.56, -0.56]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", make_kv.call([0.0, -0.06, -0.16, -0.50, -0.86, -0.98, -0.98, -0.98]))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2") + ":rotation", make_kv.call([0.0, -0.08, -0.14, -0.40, -0.66, -0.76, -0.76, -0.76]))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", make_kv.call([0.0, 0.06, -0.16, -0.58, -1.12, -1.32, -1.32, -1.32]))
	_k(a, _bp("Hip/CapeBackL1") + ":scale", make_kv.call([Vector2.ONE, Vector2.ONE, Vector2(1.0, 0.92), Vector2(1.0, 0.80), Vector2(1.0, 0.72), Vector2(1.0, 0.72), Vector2(1.0, 0.72), Vector2(1.0, 0.72)]))
	_k(a, _bp("Hip/CapeBackL1/CapeBackL2") + ":rotation", make_kv.call([0.0, 0.08, -0.12, -0.32, -0.52, -0.56, -0.56, -0.56]))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", make_kv.call([0.0, -0.06, -0.18, -0.62, -1.16, -1.34, -1.34, -1.34]))
	_k(a, _bp("Hip/CapeBackR1") + ":scale", make_kv.call([Vector2.ONE, Vector2.ONE, Vector2(1.0, 0.92), Vector2(1.0, 0.80), Vector2(1.0, 0.72), Vector2(1.0, 0.72), Vector2(1.0, 0.72), Vector2(1.0, 0.72)]))
	_k(a, _bp("Hip/CapeBackR1/CapeBackR2") + ":rotation", make_kv.call([0.0, -0.08, -0.14, -0.34, -0.54, -0.58, -0.58, -0.58]))

	# Crisp ground-slam swap (`0.45 -> 0.48s`) onto perfectly overlaid Stage-2 `DieProne`!
	var stage1_fade := [[0.0, Color.WHITE], [0.45, Color.WHITE], [0.48, Color(1, 1, 1, 0)], [1.80, Color(1, 1, 1, 0)]]
	_k(a, "VisualLayers/DieFallLegs:modulate", stage1_fade, Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/DieFallArmR:modulate", stage1_fade, Animation.INTERPOLATION_LINEAR)
	for st_id in ["cape_tail_l", "cape_tail_r", "hair_back", "torso", "skirt_front", "arm_l", "head_main", "eyes_closed", "ahoge"]:
		_k(a, "VisualLayers/%s:modulate" % st_id, stage1_fade, Animation.INTERPOLATION_LINEAR)

	_k(a, "VisualLayers/DieProne:visible", [[0.0, false], [0.445, true], [1.80, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieProne:modulate", [[0.0, Color(1, 1, 1, 0)], [0.45, Color(1, 1, 1, 0)], [0.48, Color.WHITE], [1.80, Color.WHITE]], Animation.INTERPOLATION_LINEAR)

	# DieProne floor impact cushion & gravity settle seated neatly on y=0 ground plane
	_k(a, _bp("DieProneRoot/DieProneBody") + ":position", [
		[0.0, dp_body_rest + Vector2(-8, -34)],
		[0.45, dp_body_rest + Vector2(-6, -30)],
		[0.53, dp_body_rest + Vector2(-4, -14)],
		[0.64, dp_body_rest + Vector2(-3, -19)],
		[0.80, dp_body_rest + Vector2(-2, -15)],
		[1.80, dp_body_rest + Vector2(-2, -15)],
	])
	_k(a, _bp("DieProneRoot/DieProneBody") + ":rotation", [
		[0.0, -0.025], [0.45, -0.025], [0.53, 0.015], [0.72, 0.0], [1.80, 0.0]
	])
	_k(a, _bp("DieProneRoot/DieProneBody") + ":scale", [
		[0.0, Vector2(0.99, 1.01)], [0.45, Vector2(0.99, 1.01)], [0.55, Vector2(1.02, 0.96)], [0.76, Vector2(1.00, 1.00)], [1.80, Vector2.ONE]
	])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneLegs") + ":rotation", [
		[0.0, -0.02], [0.45, -0.02], [0.57, 0.02], [0.78, 0.0], [1.80, 0.0]
	])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneTailTop") + ":rotation", [
		[0.0, -0.10], [0.45, -0.10], [0.62, -0.58], [0.82, -0.48], [1.02, -0.52], [1.80, -0.52]
	])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneArmL") + ":rotation", [
		[0.0, 0.06], [0.45, 0.06], [0.60, -0.24], [0.76, -0.16], [0.94, -0.18], [1.80, -0.18]
	])
	_k(a, _bp("DieProneRoot/DieProneBody/DieProneHairDrape") + ":rotation", [
		[0.0, 0.14], [0.45, 0.12], [0.62, -0.04], [0.80, -0.11], [1.00, -0.078], [1.80, -0.078]
	])

	# Detached StaffRoot: rot=1.39 compensates base +0.16 artwork angle so shaft sits nearly true horizontal (`pos=(145, 22)` -> orb=(356, 2), bot=(-485, 28)), BELOW her body & inside frame!
	var staff_desired_world := [
		null,  # 0.00 still gripped
		null,  # 0.12 slipping forward
		{"pos": Vector2(248, -420), "rot": 0.60},  # 0.24 freefall
		{"pos": Vector2(182, -195), "rot": 0.98},  # 0.34 spinning forward cleanly above floor
		{"pos": Vector2(148, 12),   "rot": 1.42},  # 0.42 initial foreground floor hit
		{"pos": Vector2(143, 4),    "rot": 1.36},  # 0.48 floor bounce
		{"pos": Vector2(145, 22),   "rot": 1.39},  # 0.65 rests horizontally along lower foreground floor
		{"pos": Vector2(145, 22),   "rot": 1.39},  # 1.80 hold still
	]
	var staff_pos_keys: Array = []
	var staff_rot_keys: Array = []
	for idx in range(t_die.size()):
		var ti: float = t_die[idx]
		var target_w = staff_desired_world[idx]
		if target_w == null:
			staff_pos_keys.append([ti, staff_rest])
			staff_rot_keys.append([ti, 0.22 if idx == 1 else 0.0])
		else:
			var xf_hand := Transform2D(hip_rot_keys[idx], hip_pos_keys[idx])
			xf_hand = xf_hand * Transform2D(spine_rot_keys[idx], spine_rest)
			xf_hand = xf_hand * Transform2D(chest_rot_keys[idx], chest_pos_keys[idx])
			xf_hand = xf_hand * Transform2D(shl_rot_keys[idx], shl_rest)
			xf_hand = xf_hand * Transform2D(arml_rot_keys[idx], arml_rest)
			xf_hand = xf_hand * Transform2D(handl_rot_keys[idx], handl_rest)
			var xf_world := Transform2D(float(target_w["rot"]), target_w["pos"])
			var xf_local := xf_hand.affine_inverse() * xf_world
			staff_pos_keys.append([ti, xf_local.origin])
			staff_rot_keys.append([ti, xf_local.get_rotation()])

	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":position", staff_pos_keys)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot") + ":rotation", staff_rot_keys)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat") + ":position", [[0.0, orb_rest], [0.65, orb_rest + Vector2(2, 6)], [1.80, orb_rest + Vector2(2, 6)]])
	_k(a, "VisualLayers/staff_orb:modulate", [[0.0, Color.WHITE], [0.40, Color.WHITE], [0.90, Color(0.58, 0.54, 0.70, 1.0)], [1.80, Color(0.58, 0.54, 0.70, 1.0)]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/hand_l_fingers:modulate", [[0.0, Color.WHITE], [0.12, Color.WHITE], [0.24, Color(1, 1, 1, 0)], [1.80, Color(1, 1, 1, 0)]], Animation.INTERPOLATION_LINEAR)

	# Staff bow ribbons: stream upward during fall (0.24->0.34), then rest gently along lower side of horizontal shaft on floor (+0.22 / -0.04)!
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1") + ":rotation", make_kv.call([0.0, -0.04, 0.16, 0.24, 0.26, 0.18, 0.22, 0.22]))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2") + ":rotation", make_kv.call([0.0, -0.02, 0.14, 0.20, 0.06, -0.06, -0.04, -0.04]))

	# Expand shadow cleanly across prone body + dropped staff
	_k(a, "VisualLayers/ground_shadow:position", [[0.0, Vector2.ZERO], [0.34, Vector2(-10, 0)], [0.58, Vector2(-18, 2)], [1.80, Vector2(-18, 2)]])
	_k(a, "VisualLayers/ground_shadow:scale", [[0.0, Vector2.ONE], [0.34, Vector2(1.55, 1.02)], [0.68, Vector2(2.55, 1.05)], [1.80, Vector2(2.55, 1.05)]])

	# Dim orb glow & AmbientVFX cleanly to 0
	_k(a, "AmbientVFX/StaffOrbBloom/Sprite:scale", [[0.0, Vector2(0.9, 0.9)], [0.46, Vector2(0.45, 0.45)], [1.20, Vector2(0.08, 0.08)], [1.80, Vector2(0.05, 0.05)]])
	_k(a, "AmbientVFX/StaffOrbBloom:modulate", [[0.0, Color.WHITE], [0.55, Color(0.6, 0.6, 0.75, 0.35)], [1.05, Color(0.4, 0.4, 0.5, 0.0)], [1.80, Color(0.4, 0.4, 0.5, 0.0)]])
	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE], [0.30, Color(0.9, 0.9, 1.0, 0.45)], [0.70, Color(0.7, 0.7, 0.85, 0.0)], [1.80, Color(0.7, 0.7, 0.85, 0.0)]], Animation.INTERPOLATION_LINEAR)

	_k(a, "VisualLayers:modulate", [[0.0, Color(1.30, 0.80, 0.86, 1.0)], [0.20, Color.WHITE], [1.00, Color(0.78, 0.74, 0.86, 1.0)], [1.80, Color(0.72, 0.68, 0.80, 1.0)]], Animation.INTERPOLATION_LINEAR)
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, true], [0.28, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false], [0.28, true], [0.58, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	return a
