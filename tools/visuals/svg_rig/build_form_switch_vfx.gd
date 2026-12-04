extends SceneTree
## Assemble unified dual-direction Form Switch v2 container scene:
##   `res://scenes/code_anim/denia_form_switch_vfx.tscn`
##
## v2 Quality Improvements:
##   - Dense ~30ms analytically eased tracks (out / in / inout) using INTERPOLATION_LINEAR.
##   - Genuine fluid separation:
##       * `FoamCollarVoid` / `FoamCollarPink`: horizontal water-surface ring collars that expand wide outward on splash entry & eruption.
##       * `BackPlume*` / `FrontPlume*`: open U-channel curling liquid ribbons + spray beads that TRANSLATE UPWARD (`y: +30 -> -210px`)
##         and break apart mid-air instead of squashing vertically back into the ground like rubber accordions!
##   - Flanking radiant pearl bubble streams (`BubbleCluster1`/`2`) positioned cleanly OUTSIDE Left & Right of Denia's face.
##   - Dynamic curved asymmetric BreachClaw arcing trajectories framing Pink without overlapping her face.

const META_PATH := "e:/STS2_mod/.cache/form_switch_vfx.json"
const OUT_SCENE := "res://scenes/code_anim/denia_form_switch_vfx.tscn"
const SHADER_MIRROR := "res://shaders/denia_abyss_mirror.gdshader"
const SHADER_WATER := "res://shaders/denia_switch_water.gdshader"

const DUR_P2D := 1.48
const DUR_D2P := 1.42


func _init() -> void:
	var meta: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(META_PATH))
	var sh_mirror: Shader = ResourceLoader.load(SHADER_MIRROR)
	var sh_water: Shader = ResourceLoader.load(SHADER_WATER)

	var root := Node2D.new()
	root.name = "DeniaFormSwitchRoot"

	var load_tex := func(pid: String) -> Texture2D:
		return ResourceLoader.load(String(meta[pid]["png"]))

	var make_spr := func(parent: Node, nname: String, pid: String, pos: Vector2, anchor_frac := Vector2(0.5, 0.5), z := 0) -> Sprite2D:
		var sp := Sprite2D.new()
		sp.name = nname
		sp.texture = load_tex.call(pid)
		var sz: Array = meta[pid]["size"]
		var dsz: Array = meta[pid]["display_size"]
		sp.centered = false
		sp.offset = -Vector2(float(sz[0]) * anchor_frac.x, float(sz[1]) * anchor_frac.y)
		sp.scale = Vector2(float(dsz[0]) / maxf(1.0, float(sz[0])), float(dsz[1]) / maxf(1.0, float(sz[1])))
		sp.position = pos
		sp.z_index = z
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		parent.add_child(sp)
		sp.owner = root
		return sp

	# 1. Mirror Back Core (z=0 >= 0 so host backgrounds never occlude it)
	var m_back: Sprite2D = make_spr.call(root, "MirrorBackCore", "mirror_reflect_mask", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 0)
	m_back.modulate = Color(0.04, 0.02, 0.10, 0.0)

	# 2. Live Elliptical Reflection Clip Mask (`CLIP_CHILDREN_ONLY`)
	var m_mask: Sprite2D = make_spr.call(root, "MirrorReflectMask", "mirror_reflect_mask", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 1)
	m_mask.clip_children = CanvasItem.CLIP_CHILDREN_ONLY

	var inv_mask_scale := Vector2(1.0 / m_mask.scale.x, 1.0 / m_mask.scale.y)
	var r_pivot := Node2D.new()
	r_pivot.name = "ReflectPivot"
	r_pivot.position = Vector2(0.0, -24.0 * inv_mask_scale.y)
	r_pivot.scale = Vector2(inv_mask_scale.x * 0.94, inv_mask_scale.y * -0.30)
	m_mask.add_child(r_pivot)
	r_pivot.owner = root

	# 3. Shimmering Mirror Pool Surface over reflection
	var m_void: Sprite2D = make_spr.call(root, "MirrorSurfaceVoid", "void_mirror_pool", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 2)
	if sh_mirror != null:
		var mat_v := ShaderMaterial.new()
		mat_v.shader = sh_mirror
		mat_v.set_shader_parameter("rim_tint", Color(0.45, 0.88, 1.0, 1.0))
		mat_v.set_shader_parameter("core_tint", Color(1.0, 1.0, 1.0, 0.72))
		m_void.material = mat_v

	var m_pink: Sprite2D = make_spr.call(root, "MirrorSurfacePink", "pink_mirror_pool", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 2)
	if sh_mirror != null:
		var mat_p := ShaderMaterial.new()
		mat_p.shader = sh_mirror
		mat_p.set_shader_parameter("rim_tint", Color(1.0, 0.72, 0.94, 1.0))
		mat_p.set_shader_parameter("core_tint", Color(1.0, 1.0, 1.0, 0.72))
		m_pink.material = mat_p

	var m_cracks: Sprite2D = make_spr.call(root, "MirrorCracks", "mirror_crack_ring", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 3)
	m_cracks.visible = false

	# 3b. Horizontal perspective surface Foam Collars (z=4 back/rim + 6 front wave skirt)
	var fc_void: Sprite2D = make_spr.call(root, "FoamCollarVoid", "foam_collar_void", Vector2(0.0, 32.0), Vector2(0.5, 0.58), 6)
	fc_void.visible = false
	var fc_pink: Sprite2D = make_spr.call(root, "FoamCollarPink", "foam_collar_pink", Vector2(0.0, 32.0), Vector2(0.5, 0.58), 6)
	fc_pink.visible = false

	# 4. Back Plumes (`behind bodies`, z=4)
	var bp_void: Sprite2D = make_spr.call(root, "BackPlumeVoid", "void_water_plume", Vector2(0.0, 24.0), Vector2(0.5, 0.96), 4)
	bp_void.visible = false
	var bp_pink: Sprite2D = make_spr.call(root, "BackPlumePink", "bubble_water_plume", Vector2(0.0, 24.0), Vector2(0.5, 0.96), 4)
	bp_pink.visible = false

	# 5. SubmergeClip: slices sinking & erupting bodies cleanly along waterline `world y = +26` (`z=5`)
	var s_clip := Control.new()
	s_clip.name = "SubmergeClip"
	s_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s_clip.clip_contents = true
	s_clip.position = Vector2(-1800.0, -2400.0)
	s_clip.size = Vector2(3600.0, 2426.0)
	s_clip.z_index = 5
	root.add_child(s_clip)
	s_clip.owner = root

	var rig_anchor := Node2D.new()
	rig_anchor.name = "RigAnchor"
	rig_anchor.position = Vector2(1800.0, 2400.0)
	s_clip.add_child(rig_anchor)
	rig_anchor.owner = root

	var p_slot := Node2D.new()
	p_slot.name = "SwitchPinkSlot"
	rig_anchor.add_child(p_slot)
	p_slot.owner = root

	var d_slot := Node2D.new()
	d_slot.name = "SwitchDarkSlot"
	rig_anchor.add_child(d_slot)
	d_slot.owner = root

	var claw_r: Sprite2D = make_spr.call(rig_anchor, "BreachClawR", "breach_grab_claw_r", Vector2(-320.0, 620.0), Vector2(0.50, 0.86), 3)
	claw_r.visible = false
	var claw_l: Sprite2D = make_spr.call(rig_anchor, "BreachClawL", "breach_grab_claw_l", Vector2(320.0, 620.0), Vector2(0.50, 0.86), 4)
	claw_l.visible = false

	# 6. Front Plumes (rooted cleanly on mirror waterline!) + Airborne Droplet Spray (travels UP freely!)
	var fp_void: Sprite2D = make_spr.call(root, "FrontPlumeVoid", "void_water_plume", Vector2(0.0, 34.0), Vector2(0.5, 0.96), 6)
	fp_void.visible = false
	if sh_water != null:
		var wm_v := ShaderMaterial.new()
		wm_v.shader = sh_water
		wm_v.set_shader_parameter("rainbow_mix", 0.25)
		wm_v.set_shader_parameter("intensity", 1.25)
		fp_void.material = wm_v

	var fp_pink: Sprite2D = make_spr.call(root, "FrontPlumePink", "bubble_water_plume", Vector2(0.0, 34.0), Vector2(0.5, 0.96), 6)
	fp_pink.visible = false
	if sh_water != null:
		var wm_p := ShaderMaterial.new()
		wm_p.shader = sh_water
		wm_p.set_shader_parameter("rainbow_mix", 0.52)
		wm_p.set_shader_parameter("intensity", 1.22)
		fp_pink.material = wm_p

	var sp_void: Sprite2D = make_spr.call(root, "DropletSprayVoid", "void_droplet_spray", Vector2(0.0, 12.0), Vector2(0.5, 0.92), 6)
	sp_void.visible = false
	var sp_pink: Sprite2D = make_spr.call(root, "DropletSprayPink", "bubble_droplet_spray", Vector2(0.0, 12.0), Vector2(0.5, 0.92), 6)
	sp_pink.visible = false

	# 7. Flanking Bubbles (`clear of faces!`), Shards, Wand Arc, Touch Ring, & Impact Cut-in (`z=7`)
	var fx_layer := Node2D.new()
	fx_layer.name = "SwirlFX"
	fx_layer.z_index = 7
	root.add_child(fx_layer)
	fx_layer.owner = root

	var shards: Sprite2D = make_spr.call(fx_layer, "VoidShards", "void_shards_cluster", Vector2(0.0, -480.0), Vector2(0.5, 0.5), 0)
	shards.visible = false
	var bub1: Sprite2D = make_spr.call(fx_layer, "BubbleCluster1", "rainbow_bubble_cluster", Vector2(-300.0, -460.0), Vector2(0.5, 0.5), 0)
	bub1.visible = false
	var bub2: Sprite2D = make_spr.call(fx_layer, "BubbleCluster2", "rainbow_bubble_cluster", Vector2(300.0, -500.0), Vector2(0.5, 0.5), 0)
	bub2.visible = false
	var wand_arc: Sprite2D = make_spr.call(fx_layer, "WandSpinArc", "wand_spin_arc", Vector2(220.0, -860.0), Vector2(0.5, 0.5), 1)
	wand_arc.visible = false
	var touch_ring: Sprite2D = make_spr.call(fx_layer, "WaterTouchRing", "pink_mirror_pool", Vector2(0.0, 24.0), Vector2(0.5, 0.5), 1)
	touch_ring.visible = false
	var impact: Sprite2D = make_spr.call(fx_layer, "ImpactCutin", "impact_cutin_slash", Vector2(0.0, -140.0), Vector2(0.5, 0.5), 2)
	impact.visible = false

	# 8. Build SwitchAnimationPlayer
	var ap := AnimationPlayer.new()
	ap.name = "SwitchAnimationPlayer"
	root.add_child(ap)
	ap.owner = root
	var lib := AnimationLibrary.new()
	ap.add_animation_library("", lib)
	lib.add_animation("pink_to_dark", _build_vfx_pink_to_dark())
	lib.add_animation("dark_to_pink", _build_vfx_dark_to_pink())

	var out_ps := PackedScene.new()
	out_ps.pack(root)
	var serr := ResourceSaver.save(out_ps, OUT_SCENE)
	root.free()
	print("Built & saved v2 Denia Form Switch VFX scene: %s err=%d" % [OUT_SCENE, serr])
	quit(0 if serr == OK else 1)


func _k(anim: Animation, path: String, keys: Array, interp := Animation.INTERPOLATION_LINEAR, discrete := false) -> void:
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


func _ease(u: float, mode: String) -> float:
	u = clampf(u, 0.0, 1.0)
	match mode:
		"out":
			var inv := 1.0 - u
			return 1.0 - inv * inv * inv
		"quad_out":
			var inv := 1.0 - u
			return 1.0 - inv * inv
		"in":
			return u * u * u
		"quad_in":
			return u * u
		"inout":
			return u * u * (3.0 - 2.0 * u)
		_:
			return u


func _lerp_val(a: Variant, b: Variant, e: float) -> Variant:
	if a is float or a is int:
		return lerpf(float(a), float(b), e)
	if a is Vector2:
		return (a as Vector2).lerp(b as Vector2, e)
	if a is Color:
		return (a as Color).lerp(b as Color, e)
	return b


func _bake(nodes: Array, dur: float, step := 0.030) -> Array:
	var n := int(ceil(dur / step))
	var out: Array = []
	for i in range(n + 1):
		var ti := dur if i == n else minf(dur, float(i) * step)
		var val: Variant = nodes[nodes.size() - 1][1]
		if ti <= float(nodes[0][0]):
			val = nodes[0][1]
		elif ti >= float(nodes[nodes.size() - 1][0]):
			val = nodes[nodes.size() - 1][1]
		else:
			for s in range(nodes.size() - 1):
				var t0 := float(nodes[s][0])
				var t1 := float(nodes[s + 1][0])
				if ti >= t0 and ti <= t1:
					var u := (ti - t0) / maxf(0.0001, t1 - t0)
					var em := String(nodes[s][2]) if nodes[s].size() >= 3 else "inout"
					val = _lerp_val(nodes[s][1], nodes[s + 1][1], _ease(u, em))
					break
		out.append([ti, val])
	return out


func _hide_all_vfx(a: Animation, dur: float) -> void:
	for np in [
		"MirrorSurfaceVoid:visible", "MirrorSurfacePink:visible", "MirrorCracks:visible",
		"FoamCollarVoid:visible", "FoamCollarPink:visible",
		"BackPlumeVoid:visible", "BackPlumePink:visible", "FrontPlumeVoid:visible", "FrontPlumePink:visible",
		"DropletSprayVoid:visible", "DropletSprayPink:visible",
		"SubmergeClip/RigAnchor/BreachClawR:visible", "SubmergeClip/RigAnchor/BreachClawL:visible",
		"SwirlFX/VoidShards:visible", "SwirlFX/BubbleCluster1:visible", "SwirlFX/BubbleCluster2:visible",
		"SwirlFX/WandSpinArc:visible", "SwirlFX/WaterTouchRing:visible", "SwirlFX/ImpactCutin:visible",
	]:
		_k(a, np, [[0.0, false], [dur, false]], Animation.INTERPOLATION_LINEAR, true)


func _build_vfx_pink_to_dark() -> Animation:
	var dur := DUR_P2D
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_hide_all_vfx(a, dur)

	# 1. Abyssal Mirror Pool & Live Reflection bounds
	_k(a, "MirrorBackCore:scale", _bake([
		[0.00, Vector2(0.08, 0.04), "out"], [0.22, Vector2(1.06, 1.06), "inout"],
		[0.54, Vector2(0.92, 0.90), "in"], [0.66, Vector2(0.38, 0.34), "out"],
		[0.80, Vector2(1.26, 1.24), "inout"], [1.22, Vector2(0.88, 0.84), "in"], [dur, Vector2(0.15, 0.08)]
	], dur))
	_k(a, "MirrorBackCore:modulate", _bake([
		[0.00, Color(0.04, 0.02, 0.10, 0.0), "out"], [0.12, Color(0.05, 0.02, 0.14, 0.88), "inout"],
		[1.18, Color(0.05, 0.02, 0.14, 0.72), "in"], [dur, Color(0.04, 0.02, 0.10, 0.0)]
	], dur))

	_k(a, "MirrorReflectMask:scale", _bake([
		[0.00, Vector2(0.08, 0.04), "out"], [0.22, Vector2(1.06, 1.06), "inout"],
		[0.42, Vector2(0.95, 0.95), "lin"], [dur, Vector2(0.20, 0.10)]
	], dur))
	_k(a, "MirrorSurfaceVoid:visible", [[0.0, true], [dur, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "MirrorSurfaceVoid:scale", _bake([
		[0.00, Vector2(0.08, 0.04), "out"], [0.22, Vector2(1.06, 1.06), "inout"],
		[0.54, Vector2(0.92, 0.90), "in"], [0.66, Vector2(0.40, 0.36), "out"],
		[0.80, Vector2(1.26, 1.24), "inout"], [1.22, Vector2(0.88, 0.84), "in"], [dur, Vector2(0.15, 0.08)]
	], dur))
	_k(a, "MirrorSurfaceVoid:modulate", _bake([
		[0.00, Color(1.2, 1.1, 1.4, 0.0), "out"], [0.10, Color(1.18, 1.08, 1.38, 0.58), "inout"],
		[0.36, Color(1.25, 1.12, 1.45, 0.70), "out"], [0.68, Color(1.75, 1.45, 2.0, 0.96), "inout"],
		[1.22, Color(1.05, 1.05, 1.25, 0.62), "in"], [dur, Color(1, 1, 1, 0.0)]
	], dur))
	_k(a, "MirrorSurfaceVoid:material:shader_parameter/time_sec", [[0.0, 0.0], [dur, 3.0]])
	_k(a, "MirrorSurfaceVoid:material:shader_parameter/vortex_twist", _bake([
		[0.00, 0.4, "inout"], [0.24, 1.9, "inout"], [0.54, 4.4, "in"],
		[0.66, 5.8, "out"], [0.80, -1.4, "inout"], [1.24, 0.2, "lin"], [dur, 0.0]
	], dur))

	_k(a, "MirrorCracks:visible", [[0.0, false], [0.06, true], [0.74, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "MirrorCracks:scale", _bake([
		[0.06, Vector2(0.24, 0.18), "out"], [0.24, Vector2(1.08, 1.08), "in"], [0.66, Vector2(0.40, 0.36)]
	], dur))
	_k(a, "MirrorCracks:modulate", _bake([
		[0.06, Color(1,1,1,0), "out"], [0.16, Color(1.6, 1.5, 2.0, 1.0), "inout"],
		[0.48, Color(1.2, 1.0, 1.6, 0.70), "in"], [0.72, Color(1,1,1,0)]
	], dur))

	# 2. Horizontal Perspective FOAM COLLARS (`erupting wide on drag `0.24..0.64` & explosion `0.72..1.32`` -> never rubber vertical spikes!)
	_k(a, "FoamCollarVoid:visible", [[0.0, false], [0.20, true], [1.34, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "FoamCollarVoid:scale", _bake([
		[0.20, Vector2(0.32, 0.26), "out"], [0.34, Vector2(1.06, 1.02), "inout"], [0.58, Vector2(1.28, 1.12), "in"],
		[0.68, Vector2(0.42, 0.36), "out"], [0.84, Vector2(1.38, 1.24), "out"], [1.14, Vector2(1.58, 1.32), "lin"], [1.34, Vector2(1.68, 1.35)]
	], dur))
	_k(a, "FoamCollarVoid:modulate", _bake([
		[0.20, Color(1,1,1,0), "out"], [0.30, Color(1.3, 1.15, 1.5, 0.94), "inout"], [0.62, Color(1,1,1,0.18), "out"],
		[0.74, Color(1.5, 1.3, 1.75, 0.98), "inout"], [1.10, Color(1.1, 1.0, 1.3, 0.45), "in"], [1.34, Color(1,1,1,0)]
	], dur))

	# 3. SWEEPING CURVED BREACH CLAWS (`outward curved arc thrust -> asymmetrical grab hook -> plunge down`)
	_k(a, "SubmergeClip/RigAnchor/BreachClawR:visible", [[0.0, false], [0.18, true], [0.66, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SubmergeClip/RigAnchor/BreachClawL:visible", [[0.0, false], [0.21, true], [0.66, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SubmergeClip/RigAnchor/BreachClawR:position", _bake([
		[0.18, Vector2(-360, 580), "out"], [0.28, Vector2(-285, -185), "out"],
		[0.37, Vector2(-248, -265), "inout"], [0.49, Vector2(-205, 85), "in"],
		[0.64, Vector2(-115, 720), "lin"], [dur, Vector2(-115, 720)]
	], dur))
	_k(a, "SubmergeClip/RigAnchor/BreachClawR:rotation", _bake([
		[0.18, -0.44, "out"], [0.29, -0.22, "inout"], [0.39, -0.06, "inout"], [0.54, -0.10, "lin"], [0.66, -0.04]
	], dur))
	_k(a, "SubmergeClip/RigAnchor/BreachClawR:scale", _bake([
		[0.18, Vector2(0.36, 0.34), "out"], [0.31, Vector2(0.52, 0.56), "inout"], [0.64, Vector2(0.46, 0.50)]
	], dur))

	_k(a, "SubmergeClip/RigAnchor/BreachClawL:position", _bake([
		[0.21, Vector2(360, 580), "out"], [0.31, Vector2(285, -185), "out"],
		[0.40, Vector2(248, -265), "inout"], [0.52, Vector2(205, 110), "in"],
		[0.65, Vector2(115, 720), "lin"], [dur, Vector2(115, 720)]
	], dur))
	_k(a, "SubmergeClip/RigAnchor/BreachClawL:rotation", _bake([
		[0.21, 0.44, "out"], [0.32, 0.22, "inout"], [0.42, 0.06, "inout"], [0.56, 0.10, "lin"], [0.66, 0.04]
	], dur))
	_k(a, "SubmergeClip/RigAnchor/BreachClawL:scale", _bake([
		[0.21, Vector2(0.36, 0.34), "out"], [0.33, Vector2(0.52, 0.56), "inout"], [0.65, Vector2(0.46, 0.50)]
	], dur))

	# 4. WATERLINE-ROOTED WAVE CROWNS (`stay anchored AT mirror y=+28 -> ZERO floating cut edge!`) + SKYBOUND DROPLETS!
	_k(a, "BackPlumeVoid:visible", [[0.0, false], [0.22, true], [1.06, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "FrontPlumeVoid:visible", [[0.0, false], [0.24, true], [1.06, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "BackPlumeVoid:position", [[0.22, Vector2(0, 26)], [1.06, Vector2(0, 26)]])
	_k(a, "BackPlumeVoid:scale", _bake([
		[0.22, Vector2(0.48, 0.20), "out"], [0.34, Vector2(0.95, 0.84), "inout"], [0.58, Vector2(1.12, 0.52), "lin"],
		[0.68, Vector2(0.55, 0.25), "out"], [0.84, Vector2(1.22, 1.12), "inout"], [1.06, Vector2(1.38, 0.72)]
	], dur))
	_k(a, "BackPlumeVoid:modulate", _bake([
		[0.22, Color(0.85, 0.7, 1.25, 0.0), "out"], [0.30, Color(0.95, 0.75, 1.35, 0.86), "in"], [0.58, Color(0.7, 0.5, 1.1, 0.0), "lin"],
		[0.68, Color(0.85, 0.7, 1.25, 0.0), "out"], [0.78, Color(1.25, 0.95, 1.55, 0.94), "in"], [1.06, Color(0.8, 0.6, 1.0, 0.0)]
	], dur))

	_k(a, "FrontPlumeVoid:position", [[0.24, Vector2(0, 34)], [1.06, Vector2(0, 34)]])
	_k(a, "FrontPlumeVoid:scale", _bake([
		[0.24, Vector2(0.45, 0.18), "out"], [0.36, Vector2(0.90, 0.72), "inout"], [0.58, Vector2(1.06, 0.45), "lin"],
		[0.70, Vector2(0.52, 0.22), "out"], [0.86, Vector2(1.16, 1.00), "inout"], [1.06, Vector2(1.32, 0.64)]
	], dur))
	_k(a, "FrontPlumeVoid:modulate", _bake([
		[0.24, Color(1,1,1,0), "out"], [0.32, Color(1.25, 1.15, 1.4, 0.90), "in"], [0.58, Color(1,1,1,0), "lin"],
		[0.70, Color(1,1,1,0), "out"], [0.80, Color(1.48, 1.28, 1.72, 0.92), "in"], [1.06, Color(1,1,1,0)]
	], dur))
	_k(a, "FrontPlumeVoid:material:shader_parameter/time_sec", [[0.24, 0.0], [1.06, 2.0]])

	_k(a, "DropletSprayVoid:visible", [[0.0, false], [0.70, true], [1.26, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "DropletSprayVoid:position", _bake([[0.70, Vector2(0, 40), "out"], [0.90, Vector2(0, -140), "out"], [1.26, Vector2(0, -340)]], dur))
	_k(a, "DropletSprayVoid:scale", _bake([[0.70, Vector2(0.6, 0.5), "out"], [0.92, Vector2(1.12, 1.15), "lin"], [1.26, Vector2(1.32, 1.25)]], dur))
	_k(a, "DropletSprayVoid:modulate", _bake([[0.70, Color(1,1,1,0), "out"], [0.80, Color(1.4, 1.2, 1.6, 0.96), "in"], [1.26, Color(1,1,1,0)]], dur))

	# 5. Shards vortex pull -> radial shatter
	_k(a, "SwirlFX/VoidShards:visible", [[0.0, false], [0.20, true], [1.22, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/VoidShards:position", _bake([
		[0.20, Vector2(0, -480), "inout"], [0.54, Vector2(0, -200), "in"], [0.66, Vector2(0, 10), "out"],
		[0.80, Vector2(0, -340), "out"], [1.02, Vector2(0, -680), "lin"], [1.22, Vector2(0, -820)]
	], dur))
	_k(a, "SwirlFX/VoidShards:rotation", _bake([[0.20, 0.0, "in"], [0.66, 3.6, "out"], [1.22, 5.8]], dur))
	_k(a, "SwirlFX/VoidShards:scale", _bake([
		[0.20, Vector2(1.30, 1.30), "inout"], [0.52, Vector2(0.85, 0.85), "in"], [0.66, Vector2(0.16, 0.16), "out"],
		[0.82, Vector2(1.48, 1.48), "out"], [1.22, Vector2(2.15, 2.15)]
	], dur))
	_k(a, "SwirlFX/VoidShards:modulate", _bake([
		[0.20, Color(1,1,1,0), "out"], [0.32, Color(1.3, 1.2, 1.5, 0.95), "in"], [0.66, Color(1.6, 1.4, 2.0, 0.4), "out"],
		[0.78, Color(1.6, 1.4, 1.9, 1.0), "inout"], [1.22, Color(1,1,1,0)]
	], dur))

	# 6. BLINDING SPACETIME RUPTURE IMPACT CUT-IN (`0.66 .. 0.78s`)
	_k(a, "SwirlFX/ImpactCutin:visible", [[0.0, false], [0.66, true], [0.78, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/ImpactCutin:position", _bake([[0.66, Vector2(0, -110), "out"], [0.71, Vector2(0, -240), "out"], [0.78, Vector2(0, -340)]], dur))
	_k(a, "SwirlFX/ImpactCutin:scale", _bake([[0.66, Vector2(0.35, 0.25), "out"], [0.70, Vector2(2.35, 1.90), "in"], [0.78, Vector2(2.45, 0.18)]], dur))
	_k(a, "SwirlFX/ImpactCutin:modulate", _bake([
		[0.66, Color(2.4, 2.2, 2.6, 0.92), "out"], [0.70, Color(2.7, 2.5, 2.9, 1.0), "in"], [0.78, Color(1.5, 1.2, 2.0, 0.0)]
	], dur))
	return a


func _build_vfx_dark_to_pink() -> Animation:
	var dur := DUR_D2P
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_hide_all_vfx(a, dur)

	# 1. Pearlescent Mirror Pool opening cleanly
	_k(a, "MirrorBackCore:scale", _bake([
		[0.00, Vector2(0.10, 0.05), "out"], [0.24, Vector2(1.06, 1.06), "inout"],
		[0.68, Vector2(1.16, 1.14), "inout"], [1.06, Vector2(1.02, 0.96), "in"], [dur, Vector2(0.16, 0.08)]
	], dur))
	_k(a, "MirrorBackCore:modulate", _bake([
		[0.00, Color(0.16, 0.10, 0.30, 0.0), "out"], [0.16, Color(0.20, 0.12, 0.36, 0.85), "inout"],
		[1.12, Color(0.20, 0.12, 0.36, 0.65), "in"], [dur, Color(0.16, 0.10, 0.30, 0.0)]
	], dur))

	_k(a, "MirrorReflectMask:scale", _bake([
		[0.00, Vector2(0.10, 0.05), "out"], [0.24, Vector2(1.06, 1.06), "inout"],
		[0.70, Vector2(1.02, 1.00), "in"], [dur, Vector2(0.20, 0.10)]
	], dur))
	_k(a, "MirrorSurfacePink:visible", [[0.0, true], [dur, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "MirrorSurfacePink:scale", _bake([
		[0.00, Vector2(0.10, 0.05), "out"], [0.24, Vector2(1.06, 1.06), "inout"],
		[0.70, Vector2(1.22, 1.18), "inout"], [1.10, Vector2(1.00, 0.96), "in"], [dur, Vector2(0.16, 0.08)]
	], dur))
	_k(a, "MirrorSurfacePink:modulate", _bake([
		[0.00, Color(1.2, 1.1, 1.3, 0.0), "out"], [0.14, Color(1.15, 1.08, 1.25, 0.80), "inout"],
		[0.70, Color(1.45, 1.35, 1.60, 0.92), "in"], [1.14, Color(1.15, 1.05, 1.25, 0.58), "in"], [dur, Color(1, 1, 1, 0.0)]
	], dur))
	_k(a, "MirrorSurfacePink:material:shader_parameter/time_sec", [[0.0, 0.0], [dur, 2.6]])
	_k(a, "MirrorSurfacePink:material:shader_parameter/vortex_twist", _bake([
		[0.00, -0.4, "inout"], [0.50, -1.5, "inout"], [0.76, 1.1, "inout"], [1.16, -0.2, "lin"], [dur, 0.0]
	], dur))

	# 2. Fingertip Touch Ripple Nexus (`0.44 .. 0.72s`)
	_k(a, "SwirlFX/WaterTouchRing:visible", [[0.0, false], [0.44, true], [0.72, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/WaterTouchRing:scale", _bake([[0.44, Vector2(0.12, 0.10), "out"], [0.56, Vector2(0.92, 0.80), "out"], [0.72, Vector2(1.42, 1.20)]], dur))
	_k(a, "SwirlFX/WaterTouchRing:modulate", _bake([[0.44, Color(1.6, 1.4, 1.8, 0.0), "out"], [0.51, Color(1.9, 1.7, 2.05, 0.98), "in"], [0.72, Color(1.2, 1.1, 1.4, 0.0)]], dur))

	# 3. Surface-entry & fountain FOAM COLLAR (`gently glowing AFTER 0.54s peak touch so reflected Pink gleams unhindered!`)
	_k(a, "FoamCollarPink:visible", [[0.0, false], [0.48, true], [1.24, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "FoamCollarPink:scale", _bake([
		[0.48, Vector2(0.40, 0.32), "out"], [0.64, Vector2(1.00, 0.92), "out"],
		[0.84, Vector2(1.36, 1.18), "out"], [1.24, Vector2(1.58, 1.26)]
	], dur))
	_k(a, "FoamCollarPink:modulate", _bake([
		[0.48, Color(1,1,1,0), "out"], [0.58, Color(1.25, 1.15, 1.40, 0.72), "inout"],
		[0.78, Color(1.40, 1.25, 1.55, 0.90), "in"], [1.24, Color(1,1,1,0)]
	], dur))

	# 4. WATERLINE-ROOTED BUBBLE CROWNS (`fixed at y=+26/+34 so NO cut-off bottom ever floats!`) + SKYBOUND DROPLET SPRAY
	_k(a, "BackPlumePink:visible", [[0.0, false], [0.64, true], [1.06, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "FrontPlumePink:visible", [[0.0, false], [0.66, true], [1.06, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "BackPlumePink:position", [[0.64, Vector2(0, 26)], [1.06, Vector2(0, 26)]])
	_k(a, "BackPlumePink:scale", _bake([[0.64, Vector2(0.48, 0.22), "out"], [0.84, Vector2(1.18, 1.10), "inout"], [1.06, Vector2(1.36, 0.68)]], dur))
	_k(a, "BackPlumePink:modulate", _bake([
		[0.64, Color(1.2, 1.0, 1.3, 0.0), "out"], [0.74, Color(1.3, 1.15, 1.45, 0.88), "in"], [1.06, Color(1,1,1,0)]
	], dur))

	_k(a, "FrontPlumePink:position", [[0.66, Vector2(0, 34)], [1.06, Vector2(0, 34)]])
	_k(a, "FrontPlumePink:scale", _bake([[0.66, Vector2(0.45, 0.20), "out"], [0.86, Vector2(1.12, 0.98), "inout"], [1.06, Vector2(1.30, 0.60)]], dur))
	_k(a, "FrontPlumePink:modulate", _bake([
		[0.66, Color(1,1,1,0), "out"], [0.76, Color(1.38, 1.25, 1.50, 0.88), "in"], [1.06, Color(1,1,1,0)]
	], dur))
	_k(a, "FrontPlumePink:material:shader_parameter/time_sec", [[0.66, 0.0], [1.06, 1.7]])

	_k(a, "DropletSprayPink:visible", [[0.0, false], [0.66, true], [1.24, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "DropletSprayPink:position", _bake([[0.66, Vector2(0, 30), "out"], [0.88, Vector2(0, -145), "out"], [1.24, Vector2(0, -330)]], dur))
	_k(a, "DropletSprayPink:scale", _bake([[0.66, Vector2(0.6, 0.5), "out"], [0.88, Vector2(1.12, 1.15), "lin"], [1.24, Vector2(1.30, 1.24)]], dur))
	_k(a, "DropletSprayPink:modulate", _bake([[0.66, Color(1,1,1,0), "out"], [0.76, Color(1.35, 1.25, 1.5, 0.95), "in"], [1.24, Color(1,1,1,0)]], dur))

	# 5. FLANKING CRYSTALLINE BUBBLE STREAMS (`strictly left/right exterior arcs x = +-290..390 -> ZERO face smudges!`)
	_k(a, "SwirlFX/BubbleCluster1:visible", [[0.0, false], [0.06, true], [1.26, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/BubbleCluster2:visible", [[0.0, false], [0.10, true], [1.28, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/BubbleCluster1:position", _bake([
		[0.06, Vector2(-280, -340), "out"], [0.38, Vector2(-340, -680), "inout"],
		[0.64, Vector2(-250, -260), "out"], [0.92, Vector2(-320, -740), "lin"], [1.26, Vector2(-360, -1080)]
	], dur))
	_k(a, "SwirlFX/BubbleCluster1:scale", _bake([
		[0.06, Vector2(0.55, 0.55), "out"], [0.38, Vector2(1.02, 1.02), "inout"],
		[0.66, Vector2(0.82, 0.82), "out"], [0.96, Vector2(1.18, 1.18), "lin"], [1.26, Vector2(1.32, 1.32)]
	], dur))
	_k(a, "SwirlFX/BubbleCluster1:rotation", _bake([[0.06, -0.15, "inout"], [0.64, 0.12, "inout"], [1.26, -0.10]], dur))
	_k(a, "SwirlFX/BubbleCluster1:modulate", _bake([
		[0.06, Color(1,1,1,0), "out"], [0.16, Color(1.3, 1.25, 1.4, 0.96), "inout"], [0.56, Color(1.2, 1.15, 1.35, 0.45), "out"],
		[0.74, Color(1.35, 1.28, 1.45, 0.98), "in"], [1.26, Color(1,1,1,0)]
	], dur))

	_k(a, "SwirlFX/BubbleCluster2:position", _bake([
		[0.10, Vector2(280, -360), "out"], [0.42, Vector2(345, -720), "inout"],
		[0.66, Vector2(260, -280), "out"], [0.94, Vector2(335, -780), "lin"], [1.28, Vector2(375, -1100)]
	], dur))
	_k(a, "SwirlFX/BubbleCluster2:scale", _bake([
		[0.10, Vector2(-0.55, 0.55), "out"], [0.42, Vector2(-0.98, 0.98), "inout"],
		[0.66, Vector2(-0.80, 0.80), "out"], [0.96, Vector2(-1.14, 1.14), "lin"], [1.28, Vector2(-1.26, 1.26)]
	], dur))
	_k(a, "SwirlFX/BubbleCluster2:rotation", _bake([[0.10, 0.15, "inout"], [0.66, -0.12, "inout"], [1.28, 0.10]], dur))
	_k(a, "SwirlFX/BubbleCluster2:modulate", _bake([
		[0.10, Color(1,1,1,0), "out"], [0.22, Color(1.3, 1.25, 1.4, 0.96), "inout"], [0.58, Color(1.2, 1.15, 1.35, 0.40), "out"],
		[0.76, Color(1.35, 1.28, 1.45, 0.98), "in"], [1.28, Color(1,1,1,0)]
	], dur))

	# 6. Exterior Sky Wand Catch Crescent Glow (`0.72..0.98s` aligned strictly above HandL outside head!)
	_k(a, "SwirlFX/WandSpinArc:visible", [[0.0, false], [0.72, true], [0.98, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/WandSpinArc:position", _bake([[0.72, Vector2(310, -880), "out"], [0.85, Vector2(260, -820), "in"], [0.98, Vector2(220, -760)]], dur))
	_k(a, "SwirlFX/WandSpinArc:rotation", _bake([[0.72, 0.0, "lin"], [0.98, 4.2]], dur))
	_k(a, "SwirlFX/WandSpinArc:scale", _bake([[0.72, Vector2(0.45, 0.45), "out"], [0.86, Vector2(1.05, 1.05), "in"], [0.98, Vector2(1.25, 1.25)]], dur))
	_k(a, "SwirlFX/WandSpinArc:modulate", _bake([[0.72, Color(1,1,1,0), "out"], [0.80, Color(1.4, 1.25, 1.5, 0.92), "in"], [0.98, Color(1,1,1,0)]], dur))

	# 7. Pearl Star Flash on Water Hand-Touch (`0.46..0.62s`)
	_k(a, "SwirlFX/ImpactCutin:visible", [[0.0, false], [0.46, true], [0.62, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "SwirlFX/ImpactCutin:position", _bake([[0.46, Vector2(0, 18), "lin"], [0.62, Vector2(0, 18)]], dur))
	_k(a, "SwirlFX/ImpactCutin:scale", _bake([[0.46, Vector2(0.22, 0.14), "out"], [0.51, Vector2(1.18, 0.72), "in"], [0.62, Vector2(1.42, 0.10)]], dur))
	_k(a, "SwirlFX/ImpactCutin:modulate", _bake([[0.46, Color(1.85, 1.45, 1.95, 0.88), "out"], [0.52, Color(2.0, 1.7, 2.2, 0.96), "in"], [0.62, Color(1.4, 1.2, 1.6, 0.0)]], dur))
	return a
