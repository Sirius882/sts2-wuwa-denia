extends SceneTree
## Bind all Dark Form textures & shaders onto `denia_dark_rig.tscn` and render
## multi-frame keyframe contact sheets + 8-frame die strip in Forward+ Vulkan.

const SCENE_PATH := "res://scenes/code_anim/denia_dark_rig.tscn"
const TEXMAP_PATH := "e:/STS2_mod/.cache/dark_rig_texmap.json"
const GLOW_SHADER_PATH := "res://shaders/denia_code_glow.gdshader"
const SPARKLE_SHADER_PATH := "res://shaders/denia_code_sparkle.gdshader"
const HAIR_FLOW_SHADER_PATH := "res://shaders/denia_dark_hair_flow.gdshader"
const SLASH_SHADER_PATH := "res://shaders/denia_code_slash.gdshader"
const RING_SHADER_PATH := "res://shaders/denia_code_magic_ring.gdshader"
const PREVIEW_DIR := "e:/STS2_mod/.cache/rig_preview"

var _jobs := [
	["idle_loop", 0.00, "dark_idle_0"],
	["low_health_loop", 0.00, "dark_low_hp_0"],
	["low_health_loop", 1.00, "dark_low_hp_1"],
	["attack", 0.09, "dark_attack_crouch"],
	["attack", 0.18, "dark_attack_apex"],
	["attack", 0.26, "dark_attack_impact"],
	["attack", 0.38, "dark_attack_sweep"],
	["attack", 0.56, "dark_attack_land"],
	["cast", 0.16, "dark_cast_rise"],
	["cast", 0.34, "dark_cast_peak"],
	["cast", 0.58, "dark_cast_channel"],
	["cast", 0.90, "dark_cast_settle"],
	["hurt", 0.06, "dark_hurt_hit"],
	["hurt", 0.16, "dark_hurt_recoil"],
	["hurt", 0.40, "dark_hurt_recover"],
	["die", 0.00, "dark_die_00"],
	["die", 0.14, "dark_die_014"],
	["die", 0.26, "dark_die_026"],
	["die", 0.38, "dark_die_038"],
	["die", 0.46, "dark_die_046"],
	["die", 0.56, "dark_die_056"],
	["die", 0.76, "dark_die_076"],
	["die", 1.40, "dark_die_140"],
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
	var sh_hair_flow: Shader = ResourceLoader.load(HAIR_FLOW_SHADER_PATH)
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
			if sh_glow != null and node_path == "AmbientVFX/HaloBloom/Sprite":
				var mat := ShaderMaterial.new()
				mat.shader = sh_glow
				mat.set_shader_parameter("pulse", 0.42)
				mat.set_shader_parameter("tint", Color(0.32, 0.86, 1.0, 0.72))
				target.material = mat
			elif sh_glow != null and node_path == "AmbientVFX/ClavicleBloom/Sprite":
				var cmat := ShaderMaterial.new()
				cmat.shader = sh_glow
				cmat.set_shader_parameter("pulse", 0.52)
				cmat.set_shader_parameter("tint", Color(0.42, 0.92, 1.0, 0.72))
				target.material = cmat
			elif sh_sparkle != null and node_path.begins_with("AmbientVFX/Spark"):
				var smat := ShaderMaterial.new()
				smat.shader = sh_sparkle
				smat.set_shader_parameter("pulse", 0.36)
				smat.set_shader_parameter("tint", Color(0.82, 0.92, 1.0, 0.78))
				target.material = smat
			elif sh_slash != null and node_path == "CombatVFX/AttackSlash/Sprite":
				var slmat := ShaderMaterial.new()
				slmat.shader = sh_slash
				slmat.set_shader_parameter("progress", 0.65)
				slmat.set_shader_parameter("trail_span", 0.72)
				slmat.set_shader_parameter("intensity", 2.45)
				target.material = slmat
			elif sh_ring != null and node_path == "CombatVFX/CastRing/Sprite":
				var rmat := ShaderMaterial.new()
				rmat.shader = sh_ring
				rmat.set_shader_parameter("progress", 0.5)
				rmat.set_shader_parameter("spin_radians", 1.65)
				rmat.set_shader_parameter("intensity", 1.95)
				target.material = rmat
		elif target is Polygon2D:
			target.texture = tex
			if sh_hair_flow != null and node_path == "VisualLayers/hair_back":
				var hmat := ShaderMaterial.new()
				hmat.shader = sh_hair_flow
				target.material = hmat

	var updated := PackedScene.new()
	updated.pack(inst)
	var serr := ResourceSaver.save(updated, SCENE_PATH)
	inst.free()
	print("Bound all Dark combat textures & shaders -> %s err=%d" % [SCENE_PATH, serr])

	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	_vp = SubViewport.new()
	_vp.size = Vector2i(1720, 1180)
	_vp.transparent_bg = false
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var bg := ColorRect.new()
	bg.color = Color(0.08, 0.09, 0.14, 1.0)
	bg.size = Vector2(1720, 1180)
	_vp.add_child(bg)
	var floor_line := ColorRect.new()
	floor_line.color = Color(0.45, 0.50, 0.65, 0.45)
	floor_line.position = Vector2(0, 1080)
	floor_line.size = Vector2(1720, 2)
	_vp.add_child(floor_line)
	root.add_child(_vp)

	var ps2: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	_rig = ps2.instantiate()
	_rig.scale = Vector2(0.58, 0.58)
	_rig.position = Vector2(840, 1075)
	_vp.add_child(_rig)
	_ap = _rig.get_node("AnimationPlayer")
	_ap.stop()


func _process(_delta: float) -> bool:
	if _job_idx >= _jobs.size():
		quit(0)
		return true
	if _frame_wait == 0:
		var j: Array = _jobs[_job_idx]
		_ap.stop()
		_ap.play(String(j[0]))
		_ap.seek(float(j[1]), true)
		_ap.pause()
		_frame_wait = 2
		return false
	_frame_wait -= 1
	if _frame_wait > 0:
		return false
	var j: Array = _jobs[_job_idx]
	var img := _vp.get_texture().get_image()
	var out_path := "%s/%s.png" % [PREVIEW_DIR, String(j[2])]
	img.save_png(out_path)
	print("Rendered Dark preview ", String(j[2]))
	_job_idx += 1
	return false
