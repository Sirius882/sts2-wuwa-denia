extends SceneTree
## Render keyframe previews of `denia_rest_site_rig.tscn` (Overgrowth, Hive, Glory, Light Off, Blink, Flipped Right-Seat) in Forward+ Vulkan.

const SCENE_PATH := "res://scenes/code_anim/denia_rest_site_rig.tscn"
const PREVIEW_DIR := "e:/STS2_mod/.cache/rig_preview"

var _jobs := [
	["overgrowth_loop", 0.00, 1.0, false, "rs_overgrowth"],
	["hive_loop", 1.50, 1.0, false, "rs_hive"],
	["glory_loop", 2.55, 1.0, false, "rs_glory_blink"],
	["overgrowth_loop", 0.00, 0.0, false, "rs_light_off"],
	["overgrowth_loop", 0.00, 1.0, true, "rs_flipped"],
]

var _idx := 0
var _wait := 0
var _vp: SubViewport
var _rig: Node2D
var _ap: AnimationPlayer

func _init() -> void:
	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	_vp = SubViewport.new()
	_vp.size = Vector2i(720, 860)
	_vp.transparent_bg = true
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var ps: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	_rig = ps.instantiate()
	_rig.position = Vector2(360, 810)
	_rig.scale = Vector2(0.72, 0.72)
	_vp.add_child(_rig)
	_ap = _rig.get_node("AnimationPlayer")
	_ap.stop()

	DisplayServer.window_set_position(Vector2i(-32000, -32000))
	DisplayServer.window_set_size(Vector2i(64, 64))
	process_frame.connect(_on_frame)


func _on_frame() -> void:
	if _idx >= _jobs.size():
		print("Rendered %d rest_site previews!" % _jobs.size())
		quit(0)
		return
	if _wait == 0:
		var job: Array = _jobs[_idx]
		var anim_name: String = job[0]
		var t: float = job[1]
		var light_val: float = job[2]
		var flip_x: bool = job[3]
		_rig.scale = Vector2(-0.72 if flip_x else 0.72, 0.72)
		_ap.stop(true)
		_ap.play(anim_name, 0.0)
		_ap.seek(t, true)
		_ap.advance(0.0)
		_ap.pause()
		# Apply Track-1 light_on uniform orthogonally just like runtime!
		var vis := _rig.get_node("VisualLayers")
		for c in vis.get_children():
			var sp := c.get_node_or_null("Sprite") as Sprite2D
			if sp != null and sp.material is ShaderMaterial:
				(sp.material as ShaderMaterial).set_shader_parameter("light_on", light_val)
		_rig.get_node("AmbientVFX").modulate = Color.WHITE if light_val > 0.5 else Color(0.55, 0.58, 0.72, 0.35)
		_wait = 1
	elif _wait == 1:
		_wait = 2
	else:
		var tag: String = _jobs[_idx][4]
		var fg := _vp.get_texture().get_image()
		var bg := Image.create(fg.get_width(), fg.get_height(), false, Image.FORMAT_RGBA8)
		bg.fill(Color(0.09, 0.11, 0.16, 1.0))
		bg.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), Vector2i.ZERO)
		bg.save_png("%s/%s.png" % [PREVIEW_DIR, tag])
		_idx += 1
		_wait = 0
