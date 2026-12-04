extends SceneTree
## Build & bind Denia's brand-new 2D cel-shaded Rest Site rig (`denia_rest_site_rig.tscn`),
## matching combat Pink Denia's exact art style with subtle directional campfire rim light
## and `overgrowth_loop`, `hive_loop`, `glory_loop`, `light_off`, `light_on` animations.

const SPEC_PATH := "e:/STS2_mod/myModresources/denia/tools/visuals/svg_rig/rest_site_rig_spec.json"
const SCENE_PATH := "res://scenes/code_anim/denia_rest_site_rig.tscn"
const FIRELIGHT_SHADER_PATH := "res://shaders/denia_rest_site_firelight.gdshader"
const GLOW_SHADER_PATH := "res://shaders/denia_code_glow.gdshader"
const SPARKLE_SHADER_PATH := "res://shaders/denia_code_sparkle.gdshader"
const ORB_GLOW_TEX_PATH := "res://images/code_anim/denia_pink/vfx_orb_glow.png"
const SPARK_TEX_PATH := "res://images/code_anim/denia_pink/vfx_spark_star.png"

var _fire_mats: Array = []

func _init() -> void:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SPEC_PATH))
	var sh_fire: Shader = ResourceLoader.load(FIRELIGHT_SHADER_PATH)
	var sh_glow: Shader = ResourceLoader.load(GLOW_SHADER_PATH)
	var sh_sparkle: Shader = ResourceLoader.load(SPARKLE_SHADER_PATH)
	var orb_glow_tex: Texture2D = ResourceLoader.load(ORB_GLOW_TEX_PATH)
	var spark_tex: Texture2D = ResourceLoader.load(SPARK_TEX_PATH)

	var ox := float(spec["origin"][0])  # 485.0
	var oy := float(spec["origin"][1])  # 932.0

	var root := Node2D.new()
	root.name = "DeniaRestSiteRig"

	var skel := Skeleton2D.new()
	skel.name = "Skeleton2D"
	root.add_child(skel)
	skel.owner = root

	var vis := Node2D.new()
	vis.name = "VisualLayers"
	root.add_child(vis)
	vis.owner = root

	var amb := Node2D.new()
	amb.name = "AmbientVFX"
	root.add_child(amb)
	amb.owner = root

	# Skeleton hierarchy rooted cleanly at floor anchor (0, 0)
	var b_root := _bone(skel, root, "Root", Vector2.ZERO, 40.0)
	var b_hip := _bone(b_root, root, "Hip", Vector2(455.0 - ox, 575.0 - oy), 60.0)
	var b_tail := _bone(b_hip, root, "CoatTailBack", Vector2(210.0 - 455.0, 760.0 - 575.0), 150.0)
	var b_body := _bone(b_hip, root, "BodySeat", Vector2.ZERO, 160.0)
	var b_hair := _bone(b_body, root, "HairBack", Vector2(360.0 - 455.0, 300.0 - 575.0), 210.0)
	var b_rib := _bone(b_body, root, "StaffRibbons", Vector2(268.0 - 455.0, 295.0 - 575.0), 260.0)
	var b_head := _bone(b_body, root, "Head", Vector2(465.0 - 455.0, 286.0 - 575.0), 120.0)
	var b_ahoge := _bone(b_head, root, "Ahoge", Vector2(422.0 - 465.0, 108.0 - 286.0), 34.0)

	# Bind clean articulated layers in strict back-to-front draw order!
	_bind_part(root, vis, spec, b_root, "ground_shadow", Vector2.ZERO, null, false)
	_bind_part(root, vis, spec, b_tail, "coat_tail_back", Vector2(210.0 - ox, 760.0 - oy), sh_fire, true)
	_bind_part(root, vis, spec, b_hair, "hair_back", Vector2(360.0 - ox, 300.0 - oy), sh_fire, true)
	_bind_part(root, vis, spec, b_body, "body_seat", Vector2(455.0 - ox, 575.0 - oy), sh_fire, true)
	_bind_part(root, vis, spec, b_rib, "staff_ribbons", Vector2(268.0 - ox, 295.0 - oy), sh_fire, true)
	_bind_part(root, vis, spec, b_head, "head_main", Vector2(465.0 - ox, 286.0 - oy), sh_fire, true)
	var eyes_node := _bind_part(root, vis, spec, b_head, "eyes_closed", Vector2(465.0 - ox, 286.0 - oy), sh_fire, false)
	eyes_node.visible = false
	_bind_part(root, vis, spec, b_ahoge, "ahoge", Vector2(422.0 - ox, 108.0 - oy), sh_fire, true)

	# Subtle staff orb shimmer & warm campfire motes around seat
	if orb_glow_tex != null:
		var og := Sprite2D.new()
		og.name = "StaffOrbBloom"
		og.texture = orb_glow_tex
		og.position = Vector2(204.0 - ox, 175.0 - oy)
		og.scale = Vector2(0.32, 0.32)
		if sh_glow != null:
			var gm := ShaderMaterial.new()
			gm.shader = sh_glow
			gm.set_shader_parameter("pulse", 0.72)
			gm.set_shader_parameter("tint", Color(0.95, 0.80, 1.0, 0.55))
			og.material = gm
		amb.add_child(og)
		og.owner = root

	if spark_tex != null:
		var mote_specs := [
			["Mote1", Vector2(245.0, -340.0), 0.30],
			["Mote2", Vector2(-310.0, -280.0), 0.26],
			["Mote3", Vector2(-240.0, -640.0), 0.26],
		]
		for ms in mote_specs:
			var sp := Sprite2D.new()
			sp.name = ms[0]
			sp.texture = spark_tex
			sp.position = ms[1]
			var s: float = ms[2]
			sp.scale = Vector2(s, s)
			if sh_sparkle != null:
				var sm := ShaderMaterial.new()
				sm.shader = sh_sparkle
				sm.set_shader_parameter("pulse", 0.85)
				sm.set_shader_parameter("tint", Color(1.0, 0.90, 0.98, 0.65))
				sp.material = sm
			amb.add_child(sp)
			sp.owner = root

	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.owner = root

	var lib := AnimationLibrary.new()
	lib.add_animation("overgrowth_loop", _build_rest_loop(b_hip, "overgrowth"))
	lib.add_animation("hive_loop", _build_rest_loop(b_hip, "hive"))
	lib.add_animation("glory_loop", _build_rest_loop(b_hip, "glory"))
	lib.add_animation("light_off", _build_light_anim(false))
	lib.add_animation("light_on", _build_light_anim(true))
	ap.add_animation_library("", lib)
	ap.autoplay = "overgrowth_loop"

	var ps := PackedScene.new()
	var perr := ps.pack(root)
	if perr != OK:
		push_error("Pack failed for denia_rest_site_rig: %d" % perr)
		quit(1)
		return
	var serr := ResourceSaver.save(ps, SCENE_PATH)
	root.free()
	print("Built & bound cel denia_rest_site_rig -> %s err=%d" % [SCENE_PATH, serr])
	quit(0)


func _bone(parent: Node, root: Node, bname: String, pos: Vector2, len: float) -> Bone2D:
	var b := Bone2D.new()
	b.name = bname
	b.position = pos
	b.rest = Transform2D(0.0, pos)
	b.auto_calculate_length_and_angle = false
	b.length = len
	b.bone_angle = 0.0
	parent.add_child(b)
	b.owner = root
	return b


func _bind_part(root: Node, vis: Node2D, spec: Dictionary, bone: Bone2D, part_id: String, pivot_rig: Vector2, sh_fire: Shader, use_mask: bool) -> Node2D:
	var p: Dictionary = spec["parts"][part_id]
	var holder := Node2D.new()
	holder.name = part_id
	holder.position = pivot_rig
	vis.add_child(holder)
	holder.owner = root

	var sp := Sprite2D.new()
	sp.name = "Sprite"
	sp.centered = false
	var bb: Array = p["bbox"]
	sp.position = Vector2(float(bb[0]), float(bb[1])) - pivot_rig
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	sp.texture = ResourceLoader.load(String(p["png"]))
	if sp.texture == null:
		push_error("Missing rest site tex: " + String(p["png"]))
	if sh_fire != null:
		var mat := ShaderMaterial.new()
		mat.shader = sh_fire
		if use_mask and String(p["firemask"]) != "":
			mat.set_shader_parameter("fire_mask", ResourceLoader.load(String(p["firemask"])))
			mat.set_shader_parameter("fire_intensity", 0.30)
		else:
			mat.set_shader_parameter("fire_intensity", 0.0)
		mat.set_shader_parameter("light_on", 1.0)
		sp.material = mat
		_fire_mats.append(mat)
	holder.add_child(sp)
	sp.owner = root

	var rt := RemoteTransform2D.new()
	rt.name = "RT_" + part_id
	bone.add_child(rt)
	rt.owner = root
	rt.remote_path = rt.get_path_to(holder)
	return holder


func _k(anim: Animation, path: String, keys: Array, discrete := false) -> void:
	var tr := anim.add_track(Animation.TYPE_VALUE)
	anim.track_set_path(tr, NodePath(path))
	anim.track_set_interpolation_type(tr, Animation.INTERPOLATION_LINEAR if discrete else Animation.INTERPOLATION_CUBIC)
	anim.value_track_set_update_mode(tr, Animation.UPDATE_DISCRETE if discrete else Animation.UPDATE_CONTINUOUS)
	for kv in keys:
		anim.track_insert_key(tr, float(kv[0]), kv[1])


func _cos_wave(ts: Array, amp: float, base := 0.0, phase := 0.0, cycles := 1.0, dur := 8.0) -> Array:
	var out: Array = []
	for t in ts:
		out.append([float(t), base + amp * cos((float(t) / dur) * TAU * cycles + phase)])
	return out


func _sin_wave(ts: Array, amp: float, base := 0.0, phase := 0.0, cycles := 1.0, dur := 8.0) -> Array:
	var out: Array = []
	for t in ts:
		out.append([float(t), base + amp * sin((float(t) / dur) * TAU * cycles + phase)])
	return out


func _build_rest_loop(b_hip: Bone2D, act_kind: String) -> Animation:
	var a := Animation.new()
	var dur := 8.0
	a.length = dur
	a.loop_mode = Animation.LOOP_LINEAR
	var ts := [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
	var hip_rest := b_hip.position

	# Delicate grounded breath on hip & torso while hair, ribbons, coat tail & ahoge ripple gently!
	var hip_keys: Array = []
	for t in ts:
		hip_keys.append([float(t), hip_rest + Vector2(0.0, -1.1 * cos((float(t) / dur) * TAU * 2.0))])
	_k(a, "Skeleton2D/Root/Hip:position", hip_keys)
	_k(a, "Skeleton2D/Root/Hip/BodySeat:scale", [
		[0.0, Vector2(1.0, 1.0)], [2.0, Vector2(1.004, 1.005)], [4.0, Vector2(1.0, 1.0)], [6.0, Vector2(1.004, 1.005)], [8.0, Vector2(1.0, 1.0)]
	])
	_k(a, "Skeleton2D/Root/Hip/BodySeat:rotation", _cos_wave(ts, 0.005, 0.0, -0.2, 2.0, dur))
	_k(a, "Skeleton2D/Root/Hip/CoatTailBack:rotation", _sin_wave(ts, 0.022, 0.004, -0.5, 2.0, dur))
	_k(a, "Skeleton2D/Root/Hip/BodySeat/HairBack:rotation", _cos_wave(ts, 0.018, 0.005, -0.8, 2.0, dur))
	_k(a, "Skeleton2D/Root/Hip/BodySeat/StaffRibbons:rotation", _sin_wave(ts, 0.032, 0.008, -0.6, 2.0, dur))
	_k(a, "Skeleton2D/Root/Hip/BodySeat/Head:rotation", _cos_wave(ts, 0.014, 0.005, -0.5, 2.0, dur))
	_k(a, "Skeleton2D/Root/Hip/BodySeat/Head/Ahoge:rotation", _cos_wave(ts, 0.042, 0.0, -1.0, 2.0, dur))

	# Serene restful blinks inside the 8s loop
	_k(a, "VisualLayers/eyes_closed:visible", [
		[0.0, false], [2.40, true], [2.72, false], [5.90, true], [6.25, false], [8.0, false]
	], true)

	# Restrained Act campfire rim palette preserving clean pastel cel colors!
	var fire_col := Color(1.0, 0.58, 0.24, 1.0)
	var amb_col := Color(1.0, 0.97, 0.95, 1.0)
	var fire_int := 0.28
	if act_kind == "hive":
		fire_col = Color(1.0, 0.72, 0.28, 1.0)
		amb_col = Color(1.0, 0.96, 0.90, 1.0)
		fire_int = 0.34
	elif act_kind == "glory":
		fire_col = Color(0.56, 0.84, 1.0, 1.0)
		amb_col = Color(0.95, 0.97, 1.02, 1.0)
		fire_int = 0.26

	for child_name in ["coat_tail_back", "hair_back", "body_seat", "staff_ribbons", "head_main", "eyes_closed", "ahoge"]:
		var sp_path := "VisualLayers/%s/Sprite" % child_name
		_k(a, sp_path + ":material:shader_parameter/fire_tint", [[0.0, fire_col]], true)
		_k(a, sp_path + ":material:shader_parameter/ambient_tint", [[0.0, amb_col]], true)
		_k(a, sp_path + ":material:shader_parameter/fire_intensity", [[0.0, 0.0 if child_name == "eyes_closed" else fire_int]], true)

	_k(a, "AmbientVFX/Mote1:position", [[0.0, Vector2(245, -340)], [4.0, Vector2(260, -372)], [8.0, Vector2(245, -340)]])
	_k(a, "AmbientVFX/Mote2:position", [[0.0, Vector2(-310, -280)], [4.0, Vector2(-296, -310)], [8.0, Vector2(-310, -280)]])
	_k(a, "AmbientVFX/Mote3:position", [[0.0, Vector2(-240, -640)], [4.0, Vector2(-226, -668)], [8.0, Vector2(-240, -640)]])
	return a


func _build_light_anim(is_on: bool) -> Animation:
	var a := Animation.new()
	a.length = 0.25
	a.loop_mode = Animation.LOOP_NONE
	var target_val := 1.0 if is_on else 0.0
	for child_name in ["coat_tail_back", "hair_back", "body_seat", "staff_ribbons", "head_main", "eyes_closed", "ahoge"]:
		var sp_path := "VisualLayers/%s/Sprite" % child_name
		_k(a, sp_path + ":material:shader_parameter/light_on", [[0.0, target_val]], true)
	_k(a, "AmbientVFX:modulate", [[0.0, Color.WHITE if is_on else Color(0.55, 0.58, 0.72, 0.35)]], true)
	return a
