extends SceneTree
## Bind imported PNG textures & shaders onto denia_pink_rig.tscn, then render real GPU verification previews in Forward+.

const SCENE_PATH := "res://scenes/code_anim/denia_pink_rig.tscn"
const TEXMAP_PATH := "e:/STS2_mod/.cache/pink_rig_texmap.json"
const GLOW_SHADER_PATH := "res://shaders/denia_code_glow.gdshader"
const SPARKLE_SHADER_PATH := "res://shaders/denia_code_sparkle.gdshader"
const PREVIEW_DIR := "e:/STS2_mod/.cache/rig_preview"

var _stage := 0
var _vp: SubViewport
var _vp_close: SubViewport
var _rig: Node2D
var _rig_close: Node2D
var _ap: AnimationPlayer
var _gizmo: Node2D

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
	for node_path in texmap.keys():
		var tex_path: String = texmap[node_path]
		var tex: Texture2D = ResourceLoader.load(tex_path)
		if tex == null:
			push_error("Missing imported texture: " + tex_path)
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
		elif target is Polygon2D:
			target.texture = tex
	var updated := PackedScene.new()
	updated.pack(inst)
	var serr := ResourceSaver.save(updated, SCENE_PATH)
	inst.free()
	print("Bound textures into %s err=%d" % [SCENE_PATH, serr])

	DirAccess.make_dir_recursive_absolute(PREVIEW_DIR)
	_vp = SubViewport.new()
	_vp.size = Vector2i(1100, 1100)
	_vp.transparent_bg = true
	_vp.msaa_2d = Viewport.MSAA_4X
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp)

	var ps2: PackedScene = ResourceLoader.load(SCENE_PATH, "", ResourceLoader.CACHE_MODE_REPLACE)
	_rig = ps2.instantiate()
	_rig.scale = Vector2(0.88, 0.88)
	_rig.position = Vector2(505, 1040)
	_vp.add_child(_rig)
	_ap = _rig.get_node("AnimationPlayer")
	_ap.stop()

	_gizmo = _BoneGizmo.new()
	_gizmo.skel = _rig.get_node("Skeleton2D")
	_gizmo.visible = false
	_vp.add_child(_gizmo)

	# Crisp close-up SubViewport of 3/4 face, chest, hands, plushie & held staff orb
	_vp_close = SubViewport.new()
	_vp_close.size = Vector2i(960, 820)
	_vp_close.transparent_bg = true
	_vp_close.msaa_2d = Viewport.MSAA_4X
	_vp_close.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_vp_close)
	_rig_close = ps2.instantiate()
	_rig_close.scale = Vector2(1.06, 1.06)
	_rig_close.position = Vector2(465, 1215)
	_vp_close.add_child(_rig_close)
	_rig_close.get_node("AnimationPlayer").stop()

	DisplayServer.window_set_position(Vector2i(-32000, -32000))
	DisplayServer.window_set_size(Vector2i(64, 64))
	process_frame.connect(_on_frame)

func _on_frame() -> void:
	_stage += 1
	if _stage == 3:
		_ap.play("idle_loop")
		_ap.seek(0.0, true)
		_ap.pause()
		_rig_close.get_node("AnimationPlayer").play("idle_loop")
		_rig_close.get_node("AnimationPlayer").seek(0.0, true)
		_rig_close.get_node("AnimationPlayer").pause()
	elif _stage == 5:
		_save_composited(_vp, PREVIEW_DIR + "/pink_idle_t0.png")
		_save_composited(_vp_close, PREVIEW_DIR + "/pink_idle_closeup.png")
		var eo := _rig.get_node_or_null("VisualLayers/eyes_open")
		if eo != null:
			eo.visible = false
		_rig.get_node("VisualLayers/eyes_closed").visible = true
		_ap.seek(1.65, true)
	elif _stage == 7:
		_save_composited(_vp, PREVIEW_DIR + "/pink_idle_inhale_blink.png")
		var eo2 := _rig.get_node_or_null("VisualLayers/eyes_open")
		if eo2 != null:
			eo2.visible = true
		_rig.get_node("VisualLayers/eyes_closed").visible = false
		_ap.seek(0.0, true)
		_gizmo.visible = true
		_gizmo.queue_redraw()
	elif _stage == 9:
		_save_composited(_vp, PREVIEW_DIR + "/pink_idle_bones.png")
		_gizmo.visible = false
		_rig.scale = Vector2(-0.88, 0.88)
	elif _stage == 11:
		_save_composited(_vp, PREVIEW_DIR + "/pink_idle_flipped.png")
		print("Saved 5 inspection previews -> " + PREVIEW_DIR)
		quit(0)

func _save_composited(vp: SubViewport, path: String) -> void:
	var fg := vp.get_texture().get_image()
	var bg := Image.create(fg.get_width(), fg.get_height(), false, Image.FORMAT_RGBA8)
	bg.fill(Color(0.11, 0.13, 0.19, 1.0))
	bg.blend_rect(fg, Rect2i(Vector2i.ZERO, fg.get_size()), Vector2i.ZERO)
	bg.save_png(path)

class _BoneGizmo extends Node2D:
	var skel: Skeleton2D
	func _draw() -> void:
		if skel == null:
			return
		var q: Array = []
		for c in skel.get_children():
			if c is Bone2D:
				q.append(c)
		while q.size() > 0:
			var b: Bone2D = q.pop_front()
			var p0: Vector2 = b.global_position
			for c in b.get_children():
				if c is Bone2D:
					draw_line(p0, c.global_position, Color(0.25, 0.92, 1.0, 0.92), 2.0)
					q.append(c)
			draw_circle(p0, 4.0, Color(1.0, 0.85, 0.25, 0.98))
			draw_circle(p0, 2.0, Color(0.1, 0.1, 0.2, 1.0))
