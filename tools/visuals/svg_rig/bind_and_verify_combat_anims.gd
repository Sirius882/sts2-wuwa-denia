extends SceneTree
## Bind all PNG textures & Combat/Ambient VFX shaders onto `denia_pink_rig.tscn` and render
## multi-frame keyframe contact sheets for ALL 7 combat animations in Forward+ Vulkan.

const SCENE_PATH := "res://scenes/code_anim/denia_pink_rig.tscn"
const TEXMAP_PATH := "e:/STS2_mod/.cache/pink_rig_texmap.json"
const GLOW_SHADER_PATH := "res://shaders/denia_code_glow.gdshader"
const SPARKLE_SHADER_PATH := "res://shaders/denia_code_sparkle.gdshader"
const SLASH_SHADER_PATH := "res://shaders/denia_code_slash.gdshader"
const RING_SHADER_PATH := "res://shaders/denia_code_magic_ring.gdshader"
const PREVIEW_DIR := "e:/STS2_mod/.cache/rig_preview"

var _jobs := [
	["attack", 0.00, "attack_00"],
	["attack", 0.11, "attack_windup"],
	["attack", 0.20, "attack_impact"],
	["attack", 0.30, "attack_slash_sweep"],
	["attack", 0.58, "attack_recover"],
	["cast", 0.08, "cast_rise"],
	["cast", 0.22, "cast_peak"],
	["cast", 0.52, "cast_channel"],
	["cast", 0.86, "cast_settle"],
	["hurt", 0.04, "hurt_hit"],
	["hurt", 0.16, "hurt_recoil"],
	["hurt", 0.45, "hurt_recover"],
	["low_health_loop", 0.00, "low_hp_0"],
	["low_health_loop", 1.00, "low_hp_1"],
	["relaxed_loop", 1.50, "relaxed_sway_l"],
	["relaxed_loop", 4.50, "relaxed_sway_r"],
	["die", 0.18, "die_stagger"],
	["die", 0.65, "die_drop"],
	["die", 1.50, "die_rest"],
	["idle_loop", 0.00, "idle_0"],
]

var _job_idx := 0
var _frame_wait := 0
var _vp: SubViewport
var _rig: Node2D
var _ap: AnimationPlayer

func _init() -> void:
	var txt := FileAccess.get_file_as_string(TEXMAP_PATH)
	var texmap: Dictionary = JSON.parse_string(txt)
	var ps: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	if ps == null:
		push_error("Cannot load " + SCENE_PATH)
		quit(1)
		return
	var inst: Node2D = ps.instantiate()
	var sh_glow: Shader = ResourceLoader.load(GLOW_SHADER_PATH)
	var sh_sparkle: Shader = ResourceLoader.load(SPARKLE_SHADER_PATH)
	var sh_slash: Shader = ResourceLoader.load(SLASH_SHADER_PATH)
	var sh_ring: Shader = ResourceLoader.load(RING_SHADER_PATH)

	for node_path in texmap.keys():
		var tex_path: String = texmap[node_path]
		var tex: Texture2D = ResourceLoader.load(tex_path)
		if tex == null:
			push_error("Missing imported texture: " + tex_path + " for " + node_path)
			quit(1)
			return
		var target := inst.get_node_or_null(node_path)
		if target is Sprite2D:
			target.texture = tex
			if sh_glow != null and node_path == "AmbientVFX/StaffOrbBloom/Sprite":
				var mat := ShaderMaterial.new()
				mat.shader = sh_glow
				mat.set_shader_parameter("pulse", 0.85)
				mat.set_shader_parameter("tint", Color(1.0, 0.80, 1.0, 0.88))
				target.material = mat
			elif sh_sparkle != null and node_path.begins_with("AmbientVFX/Spark"):
				var smat := ShaderMaterial.new()
				smat.shader = sh_sparkle
				smat.set_shader_parameter("pulse", 1.15)
				smat.set_shader_parameter("tint", Color(1.0, 0.94, 1.0, 0.96))
				target.material = smat
			elif sh_slash != null and node_path == "CombatVFX/AttackSlash/Sprite":
				var slmat := ShaderMaterial.new()
				slmat.shader = sh_slash
				slmat.set_shader_parameter("progress", 0.65)
				slmat.set_shader_parameter("trail_span", 0.72)
				slmat.set_shader_parameter("intensity", 1.85)
				target.material = slmat
			elif sh_ring != null and node_path == "CombatVFX/CastRing/Sprite":
				var rmat := ShaderMaterial.new()
				rmat.shader = sh_ring
				rmat.set_shader_parameter("progress", 0.5)
				rmat.set_shader_parameter("spin_radians", 1.65)
				rmat.set_shader_parameter("intensity", 1.65)
				target.material = rmat
		elif target is Polygon2D:
			target.texture = tex

	var updated := PackedScene.new()
	updated.pack(inst)
	var serr := ResourceSaver.save(updated, SCENE_PATH)
	inst.free()
	print("Bound all combat textures & VFX shaders -> %s err=%d" % [SCENE_PATH, serr])

	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	_vp = SubViewport.new()
	_vp.size = Vector2i(960, 960)
	_vp.transparent_bg = true
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var ps2: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	_rig = ps2.instantiate()
	_rig.scale = Vector2(0.72, 0.72)
	_rig.position = Vector2(400, 880)
	_vp.add_child(_rig)
	_ap = _rig.get_node("AnimationPlayer")
	_ap.stop()

	DisplayServer.window_set_position(Vector2i(-32000, -32000))
	DisplayServer.window_set_size(Vector2i(64, 64))
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _job_idx >= _jobs.size():
		print("Rendered %d keyframe previews -> %s" % [_jobs.size(), PREVIEW_DIR])
		quit(0)
		return
	if _frame_wait == 0:
		var job: Array = _jobs[_job_idx]
		var anim_name: String = job[0]
		var t_sec: float = job[1]
		_ap.stop(true)
		_ap.play(anim_name, 0.0)
		_ap.seek(t_sec, true)
		_ap.advance(0.0)
		_ap.pause()
		_frame_wait = 1
	elif _frame_wait == 1:
		_frame_wait = 2
	else:
		var tag: String = _jobs[_job_idx][2]
		_save_composited(_vp, "%s/combat_%s.png" % [PREVIEW_DIR, tag])
		_job_idx += 1
		_frame_wait = 0


func _save_composited(vp: SubViewport, path: String) -> void:
	var fg := vp.get_texture().get_image()
	var bg := Image.create(fg.get_width(), fg.get_height(), false, Image.FORMAT_RGBA8)
	bg.fill(Color(0.10, 0.12, 0.18, 1.0))
	bg.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), Vector2i.ZERO)
	bg.save_png(path)
