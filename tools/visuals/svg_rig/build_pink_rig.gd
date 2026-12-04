extends SceneTree
## Assemble native Skeleton2D rig scene `denia_pink_rig.tscn` from extracted studio PNG plates.

const SPEC_PATH := "res://tools/visuals/svg_rig/pink_rig_spec.json"
const OUT_TEX_DIR := "res://images/code_anim/denia_pink"
const OUT_SCENE_PATH := "res://scenes/code_anim/denia_pink_rig.tscn"
const GLOW_SHADER_PATH := "res://shaders/denia_code_glow.gdshader"
const SPARKLE_SHADER_PATH := "res://shaders/denia_code_sparkle.gdshader"

func _init() -> void:
	var txt := FileAccess.get_file_as_string(SPEC_PATH)
	if txt.is_empty():
		push_error("Failed to read " + SPEC_PATH)
		quit(1)
		return
	var spec: Dictionary = JSON.parse_string(txt)
	var oversample := float(spec.get("oversample", 1.0))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_TEX_DIR))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://scenes/code_anim"))
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://shaders"))

	# 1. Index pre-extracted RGBA textures
	var textures: Dictionary = {}
	var parts: Dictionary = spec["parts"]
	for pid in parts.keys():
		var info: Dictionary = parts[pid]
		var png_res := String(info.get("png", "%s/%s.png" % [OUT_TEX_DIR, pid]))
		var sz_arr: Array = info.get("size", [0, 0])
		textures[pid] = {
			"res": png_res,
			"size": Vector2i(int(sz_arr[0]), int(sz_arr[1])),
			"bbox": info["bbox"],
		}
	print("Indexed %d PNG layers (oversample=%.1f) -> %s" % [textures.size(), oversample, OUT_TEX_DIR])

	# 2. Ensure additive orb-glow shader & translucent sparkle shader exist
	var shader_code := """shader_type canvas_item;
render_mode blend_add;
uniform float pulse = 1.0;
uniform vec4 tint : source_color = vec4(1.0, 0.85, 1.0, 1.0);
void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	COLOR = vec4(tex.rgb * tint.rgb * pulse, tex.a * tint.a * pulse);
}
"""
	var sf := FileAccess.open(ProjectSettings.globalize_path(GLOW_SHADER_PATH), FileAccess.WRITE)
	sf.store_string(shader_code)
	sf.close()

	var sparkle_code := """shader_type canvas_item;
render_mode blend_mix;
uniform float pulse = 1.0;
uniform vec4 tint : source_color = vec4(1.0, 0.94, 1.0, 1.0);
void fragment() {
	COLOR = vec4(min(COLOR.rgb * tint.rgb * (0.95 + 0.35 * pulse), vec3(1.0)), clamp(COLOR.a * tint.a * min(pulse, 1.15), 0.0, 1.0));
}
"""
	var ssf := FileAccess.open(ProjectSettings.globalize_path(SPARKLE_SHADER_PATH), FileAccess.WRITE)
	ssf.store_string(sparkle_code)
	ssf.close()

	# 3. Build Skeleton2D rig with Pivot Node2D wrappers
	var root := Node2D.new()
	root.name = "DeniaPinkRig"
	root.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	var skel := Skeleton2D.new()
	skel.name = "Skeleton2D"
	root.add_child(skel)
	skel.owner = root

	var layers := Node2D.new()
	layers.name = "VisualLayers"
	root.add_child(layers)
	layers.owner = root

	var bone_nodes: Dictionary = {}
	var bone_rig_world_pos: Dictionary = {}
	var bone_rig_world_rot: Dictionary = {}
	for bspec in spec["bones"]:
		var b := Bone2D.new()
		b.name = bspec["name"]
		b.set_autocalculate_length_and_angle(false)
		b.set_length(float(bspec["len"]))
		var pos_arr: Array = bspec["pos"]
		b.position = Vector2(float(pos_arr[0]), float(pos_arr[1]))
		b.rotation = deg_to_rad(float(bspec.get("rot_deg", 0.0)))
		b.set_rest(b.transform)
		var pname = bspec["parent"]
		var pnode: Node = skel if pname == null else bone_nodes[pname]
		pnode.add_child(b)
		b.owner = root
		bone_nodes[b.name] = b
		if pname == null:
			bone_rig_world_pos[b.name] = b.position
			bone_rig_world_rot[b.name] = b.rotation
		else:
			var pr: float = bone_rig_world_rot[pname]
			var pp: Vector2 = bone_rig_world_pos[pname]
			bone_rig_world_pos[b.name] = pp + b.position.rotated(pr)
			bone_rig_world_rot[b.name] = pr + b.rotation

	var layer_texmap: Dictionary = {}
	for lspec in spec["layers"]:
		var lid: String = lspec["id"]
		var pid: String = lspec["part"]
		var bname: String = lspec["bone"]
		var kind: String = lspec["kind"]
		var tinfo: Dictionary = textures[pid]
		var bbox: Array = tinfo["bbox"]
		var bx0 := float(bbox[0])
		var by0 := float(bbox[1])
		var bw := float(bbox[2])
		var bh := float(bbox[3])

		if kind == "sprite":
			var pivot := Node2D.new()
			pivot.name = lid
			pivot.position = bone_rig_world_pos[bname]
			pivot.rotation = bone_rig_world_rot[bname]
			if not lspec.get("visible", true):
				pivot.visible = false
			layers.add_child(pivot)
			pivot.owner = root

			var spr := Sprite2D.new()
			spr.name = "Sprite"
			spr.centered = false
			spr.scale = Vector2.ONE / oversample
			var bpos: Vector2 = bone_rig_world_pos[bname]
			spr.offset = (Vector2(bx0, by0) - bpos).rotated(-bone_rig_world_rot[bname]) * oversample
			pivot.add_child(spr)
			spr.owner = root
			layer_texmap["VisualLayers/%s/Sprite" % lid] = tinfo["res"]

			var rt := RemoteTransform2D.new()
			rt.name = "RT_" + lid
			rt.use_global_coordinates = true
			bone_nodes[bname].add_child(rt)
			rt.owner = root
			rt.remote_path = rt.get_path_to(pivot)

		elif kind == "mesh" or kind == "dual_hair_mesh":
			var poly := Polygon2D.new()
			poly.name = lid
			var cols := 12 if kind == "dual_hair_mesh" else 10
			var rows := 24
			var pts := PackedVector2Array()
			var uvs := PackedVector2Array()
			for r in range(rows + 1):
				var ty := float(r) / float(rows)
				var ly := by0 + ty * bh
				for c in range(cols + 1):
					var tx := float(c) / float(cols)
					var lx := bx0 + tx * bw
					pts.append(Vector2(lx, ly))
					uvs.append(Vector2(tx * bw * oversample, ty * bh * oversample))

			var polys: Array = []
			for r in range(rows):
				for c in range(cols):
					var i0 := r * (cols + 1) + c
					var i1 := i0 + 1
					var i2 := i0 + (cols + 1) + 1
					var i3 := i0 + (cols + 1)
					polys.append(PackedInt32Array([i0, i1, i2, i3]))

			poly.polygon = pts
			poly.uv = uvs
			poly.polygons = polys
			poly.internal_vertex_count = 0
			layers.add_child(poly)
			poly.owner = root
			poly.skeleton = poly.get_path_to(skel)
			poly.clear_bones()

			if kind == "mesh":
				var chain: Array = lspec["chain"]
				var chain_y: Array = lspec["chain_y"]
				var full_paths: Array = []
				for bshort in chain:
					var leaf: String = String(bshort).split("/")[-1]
					full_paths.append(skel.get_path_to(bone_nodes[leaf]))
				var nseg := full_paths.size()
				var weight_arrays: Array = []
				for _k in range(nseg):
					weight_arrays.append(PackedFloat32Array())
				for v_idx in range(pts.size()):
					var vy := pts[v_idx].y
					var w_list := []
					for _k in range(nseg):
						w_list.append(0.0)
					var t := clampf((vy - float(chain_y[1])) / maxf(1.0, float(chain_y[2]) - float(chain_y[1])), 0.0, 1.0)
					t = t * t * (3.0 - 2.0 * t)
					w_list[0] = 1.0 - t
					w_list[1] = t
					for k in range(nseg):
						weight_arrays[k].append(w_list[k])
				for k in range(nseg):
					poly.add_bone(full_paths[k], weight_arrays[k])
			else:
				# Dual L/R back hair chain + Head crown pin (total weights == 1.0 per vertex)
				var bone_order := ["Head", "HairBack1", "HairBack2", "HairBack3", "HairBackR1", "HairBackR2"]
				var w_cols: Array = []
				for _k in range(bone_order.size()):
					w_cols.append(PackedFloat32Array())
				var cy_arr: Array = lspec["chain_y"]
				var y1 := float(cy_arr[1])
				var y2 := float(cy_arr[2])
				var y3 := float(cy_arr[3])
				var split_x := float(lspec.get("split_x", 0.0))
				for v_idx in range(pts.size()):
					var vx := pts[v_idx].x
					var vy := pts[v_idx].y
					var w_head := 1.0 - clampf((vy - y1) / 70.0, 0.0, 1.0)
					w_head = w_head * w_head * (3.0 - 2.0 * w_head)
					var rem := 1.0 - w_head
					var lr := clampf((vx - (split_x - 45.0)) / 90.0, 0.0, 1.0)
					lr = lr * lr * (3.0 - 2.0 * lr)
					# Left chain 3 weights
					var wl := [0.0, 0.0, 0.0]
					if vy <= y1:
						wl[0] = 1.0
					elif vy <= y2:
						var t12 := clampf((vy - y1) / maxf(1.0, y2 - y1), 0.0, 1.0)
						t12 = t12 * t12 * (3.0 - 2.0 * t12)
						wl[0] = 1.0 - t12
						wl[1] = t12
					else:
						var t23 := clampf((vy - y2) / maxf(1.0, y3 - y2), 0.0, 1.0)
						t23 = t23 * t23 * (3.0 - 2.0 * t23)
						wl[1] = 1.0 - t23
						wl[2] = t23
					# Right chain 2 weights
					var tr := clampf((vy - y1) / maxf(1.0, y2 - y1), 0.0, 1.0)
					tr = tr * tr * (3.0 - 2.0 * tr)
					w_cols[0].append(w_head)
					w_cols[1].append(rem * (1.0 - lr) * wl[0])
					w_cols[2].append(rem * (1.0 - lr) * wl[1])
					w_cols[3].append(rem * (1.0 - lr) * wl[2])
					w_cols[4].append(rem * lr * (1.0 - tr))
					w_cols[5].append(rem * lr * tr)
				for k in range(bone_order.size()):
					poly.add_bone(skel.get_path_to(bone_nodes[bone_order[k]]), w_cols[k])

			layer_texmap["VisualLayers/" + lid] = tinfo["res"]

	# 4. Ambient VFX layer: Orb halo bloom + drifting 4-point sparkles + iridescent dream bubbles
	var vfx_layer := Node2D.new()
	vfx_layer.name = "AmbientVFX"
	root.add_child(vfx_layer)
	vfx_layer.owner = root

	var orb_bloom_pivot := Node2D.new()
	orb_bloom_pivot.name = "StaffOrbBloom"
	orb_bloom_pivot.position = bone_rig_world_pos["StaffOrbFloat"]
	vfx_layer.add_child(orb_bloom_pivot)
	orb_bloom_pivot.owner = root

	var orb_bloom := Sprite2D.new()
	orb_bloom.name = "Sprite"
	var glow_info: Dictionary = textures["vfx_orb_glow"]
	var gbox: Array = glow_info["bbox"]
	orb_bloom.centered = false
	orb_bloom.offset = Vector2(float(gbox[0]), float(gbox[1])) * oversample
	orb_bloom.scale = Vector2.ONE / oversample
	orb_bloom_pivot.add_child(orb_bloom)
	orb_bloom.owner = root
	layer_texmap["AmbientVFX/StaffOrbBloom/Sprite"] = glow_info["res"]

	var rt_glow := RemoteTransform2D.new()
	rt_glow.name = "RT_StaffOrbBloom"
	rt_glow.use_global_coordinates = true
	bone_nodes["StaffOrbFloat"].add_child(rt_glow)
	rt_glow.owner = root
	rt_glow.remote_path = rt_glow.get_path_to(orb_bloom_pivot)

	var spark_specs := [
		{"name": "SparkOrb1", "pos": Vector2(246, -1004), "scale": 0.92, "tint": Color(1.0, 0.86, 1.0, 0.92), "dy": -14.0, "dx": 6.0},
		{"name": "SparkOrb2", "pos": Vector2(360, -914), "scale": 0.70, "tint": Color(0.75, 0.96, 1.0, 0.85), "dy": -14.0, "dx": -5.0},
		{"name": "SparkOrb3", "pos": Vector2(296, -1026), "scale": 0.72, "tint": Color(1.0, 0.94, 0.82, 0.82), "dy": -12.0, "dx": 5.0},
		{"name": "SparkHand1", "pos": Vector2(268, -718), "scale": 0.74, "tint": Color(1.0, 0.90, 1.0, 0.88), "dy": -16.0, "dx": 6.0},
		{"name": "SparkHem1", "pos": Vector2(-210, -320), "scale": 0.76, "tint": Color(0.84, 0.92, 1.0, 0.82), "dy": -18.0, "dx": -6.0},
		{"name": "SparkHem2", "pos": Vector2(185, -340), "scale": 0.64, "tint": Color(1.0, 0.88, 0.96, 0.78), "dy": -16.0, "dx": 6.0},
	]
	for sp in spark_specs:
		var node := Sprite2D.new()
		node.name = sp["name"]
		node.centered = true
		node.position = sp["pos"]
		node.scale = Vector2.ONE * (float(sp["scale"]) / oversample)
		node.modulate = sp["tint"]
		vfx_layer.add_child(node)
		node.owner = root
		layer_texmap["AmbientVFX/" + sp["name"]] = textures["vfx_spark_star"]["res"]

	var bubble_specs := [
		{"name": "Bubble1", "pos": Vector2(215, -595), "scale": 0.70, "tint": Color(1.0, 0.95, 1.0, 0.78), "dy": -24.0, "dx": 8.0},
		{"name": "Bubble2", "pos": Vector2(-195, -420), "scale": 0.60, "tint": Color(0.90, 0.98, 1.0, 0.72), "dy": -26.0, "dx": -6.0},
		{"name": "Bubble3", "pos": Vector2(352, -960), "scale": 0.74, "tint": Color(1.0, 0.92, 1.0, 0.70), "dy": -22.0, "dx": 6.0},
		{"name": "Bubble4", "pos": Vector2(198, -425), "scale": 0.68, "tint": Color(0.92, 0.96, 1.0, 0.70), "dy": -30.0, "dx": 8.0},
	]
	for bp in bubble_specs:
		var bnode := Sprite2D.new()
		bnode.name = bp["name"]
		bnode.centered = true
		bnode.position = bp["pos"]
		bnode.scale = Vector2.ONE * (float(bp["scale"]) / oversample)
		bnode.modulate = bp["tint"]
		vfx_layer.add_child(bnode)
		bnode.owner = root
		layer_texmap["AmbientVFX/" + bp["name"]] = textures["vfx_bubble"]["res"]

	# 5. Build 4.0-second dreamy languid breathing & secondary motion AnimationPlayer ("idle_loop")
	var ap := AnimationPlayer.new()
	ap.name = "AnimationPlayer"
	root.add_child(ap)
	ap.owner = root

	var anim := Animation.new()
	anim.length = 4.0
	anim.loop_mode = Animation.LOOP_LINEAR

	var add_track := func(node_path: String, values: Array, times: Array) -> void:
		var idx := anim.add_track(Animation.TYPE_VALUE)
		anim.track_set_path(idx, node_path)
		anim.track_set_interpolation_type(idx, Animation.INTERPOLATION_CUBIC)
		anim.track_set_interpolation_loop_wrap(idx, true)
		for k in range(times.size()):
			anim.track_insert_key(idx, float(times[k]), values[k])

	var t_breath := [0.0, 0.85, 1.75, 2.85, 4.0]
	var hip_rest: Vector2 = (bone_nodes["Hip"] as Bone2D).position
	add_track.call("Skeleton2D/Root/Hip:position", [
		hip_rest, hip_rest + Vector2(0.15, -0.45), hip_rest + Vector2(0.30, -0.85), hip_rest + Vector2(0.10, -0.30), hip_rest
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.05), deg_to_rad(0.09), deg_to_rad(0.03), deg_to_rad(0.0)
	], t_breath)

	add_track.call("Skeleton2D/Root/Hip/Spine:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.12), deg_to_rad(-0.24), deg_to_rad(-0.06), deg_to_rad(0.0)
	], t_breath)

	var chest_rest: Vector2 = (bone_nodes["Chest"] as Bone2D).position
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest:position", [
		chest_rest, chest_rest + Vector2(0, -0.60), chest_rest + Vector2(0, -1.15), chest_rest + Vector2(0, -0.35), chest_rest
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.16), deg_to_rad(-0.30), deg_to_rad(-0.10), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ChestBreathing:scale", [
		Vector2(1.0, 1.0), Vector2(1.004, 1.003), Vector2(1.008, 1.006), Vector2(1.003, 1.002), Vector2(1.0, 1.0)
	], t_breath)

	# Head remains strictly 1.0x unscaled with serene languid poise tilt
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head:rotation", [
		deg_to_rad(0.12), deg_to_rad(0.35), deg_to_rad(0.48), deg_to_rad(0.06), deg_to_rad(0.12)
	], [0.0, 0.95, 1.9, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/Ahoge:rotation", [
		deg_to_rad(-0.6), deg_to_rad(1.0), deg_to_rad(1.6), deg_to_rad(0.0), deg_to_rad(-0.6)
	], [0.0, 1.1, 2.1, 3.2, 4.0])

	# Soft relaxed arms & physically held Crescent Staff pivoting smoothly in HandL grip
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderR/ArmR:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.45), deg_to_rad(0.85), deg_to_rad(0.28), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.32), deg_to_rad(-0.62), deg_to_rad(-0.20), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.22), deg_to_rad(0.42), deg_to_rad(0.12), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.30), deg_to_rad(0.55), deg_to_rad(0.18), deg_to_rad(0.0)
	], t_breath)

	var orb_rest: Vector2 = (bone_nodes["StaffOrbFloat"] as Bone2D).position
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffOrbFloat:position", [
		orb_rest,
		orb_rest + Vector2(0.8, -1.6),
		orb_rest + Vector2(0.0, -2.6),
		orb_rest + Vector2(-0.8, -1.1),
		orb_rest
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("AmbientVFX/StaffOrbBloom/Sprite:scale", [
		Vector2(0.86, 0.86), Vector2(0.94, 0.94), Vector2(0.89, 0.89), Vector2(0.96, 0.96), Vector2(0.86, 0.86)
	], [0.0, 1.0, 2.0, 3.0, 4.0])

	# Dual L/R phase-lagged wave on hair cascade, swallowtails & staff ribbons
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1:rotation", [
		deg_to_rad(-0.45), deg_to_rad(0.42), deg_to_rad(0.88), deg_to_rad(0.12), deg_to_rad(-0.45)
	], [0.0, 1.0, 1.9, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2:rotation", [
		deg_to_rad(-0.80), deg_to_rad(-0.15), deg_to_rad(1.05), deg_to_rad(0.55), deg_to_rad(-0.80)
	], [0.0, 1.1, 2.1, 3.1, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3:rotation", [
		deg_to_rad(-1.10), deg_to_rad(-0.35), deg_to_rad(1.20), deg_to_rad(0.80), deg_to_rad(-1.10)
	], [0.0, 1.2, 2.3, 3.3, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBackR1:rotation", [
		deg_to_rad(0.42), deg_to_rad(-0.36), deg_to_rad(-0.78), deg_to_rad(-0.12), deg_to_rad(0.42)
	], [0.0, 1.05, 2.0, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2:rotation", [
		deg_to_rad(0.75), deg_to_rad(0.10), deg_to_rad(-1.00), deg_to_rad(-0.50), deg_to_rad(0.75)
	], [0.0, 1.15, 2.2, 3.2, 4.0])

	add_track.call("Skeleton2D/Root/Hip/CapeBackR1:rotation", [
		deg_to_rad(-0.60), deg_to_rad(0.50), deg_to_rad(1.05), deg_to_rad(0.15), deg_to_rad(-0.60)
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackR1/CapeBackR2:rotation", [
		deg_to_rad(-1.00), deg_to_rad(-0.10), deg_to_rad(1.25), deg_to_rad(0.70), deg_to_rad(-1.00)
	], [0.0, 1.15, 2.2, 3.25, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackL1:rotation", [
		deg_to_rad(-0.50), deg_to_rad(0.45), deg_to_rad(0.95), deg_to_rad(0.10), deg_to_rad(-0.50)
	], [0.0, 1.05, 2.05, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackL1/CapeBackL2:rotation", [
		deg_to_rad(-0.90), deg_to_rad(-0.10), deg_to_rad(1.10), deg_to_rad(0.65), deg_to_rad(-0.90)
	], [0.0, 1.2, 2.25, 3.3, 4.0])

	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1:rotation", [
		deg_to_rad(-0.55), deg_to_rad(0.65), deg_to_rad(1.25), deg_to_rad(0.35), deg_to_rad(-0.55)
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot/StaffRibbon1/StaffRibbon2:rotation", [
		deg_to_rad(-1.20), deg_to_rad(-0.10), deg_to_rad(1.40), deg_to_rad(0.65), deg_to_rad(-1.20)
	], [0.0, 1.2, 2.2, 3.25, 4.0])

	for sp in spark_specs:
		var base_p: Vector2 = sp["pos"]
		var dy: float = sp["dy"]
		var dx: float = sp["dx"]
		var s0 := float(sp["scale"]) / oversample
		var col0: Color = sp["tint"]
		add_track.call("AmbientVFX/%s:position" % sp["name"], [
			base_p,
			base_p + Vector2(dx * 0.5, dy * 0.45),
			base_p + Vector2(dx, dy),
			base_p + Vector2(dx * 0.4, dy * 0.55),
			base_p
		], [0.0, 1.0, 2.0, 3.0, 4.0])
		add_track.call("AmbientVFX/%s:scale" % sp["name"], [
			Vector2.ONE * (s0 * 0.80),
			Vector2.ONE * (s0 * 1.18),
			Vector2.ONE * (s0 * 0.72),
			Vector2.ONE * (s0 * 1.12),
			Vector2.ONE * (s0 * 0.80)
		], [0.0, 1.0, 2.0, 3.0, 4.0])
		add_track.call("AmbientVFX/%s:modulate" % sp["name"], [
			Color(col0.r, col0.g, col0.b, col0.a * 0.65),
			Color(col0.r, col0.g, col0.b, col0.a),
			Color(col0.r, col0.g, col0.b, col0.a * 0.45),
			Color(col0.r, col0.g, col0.b, col0.a * 0.95),
			Color(col0.r, col0.g, col0.b, col0.a * 0.65)
		], [0.0, 1.0, 2.0, 3.0, 4.0])

	for bp in bubble_specs:
		var bpos: Vector2 = bp["pos"]
		var bdy: float = bp["dy"]
		var bdx: float = bp["dx"]
		var bs0 := float(bp["scale"]) / oversample
		add_track.call("AmbientVFX/%s:position" % bp["name"], [
			bpos,
			bpos + Vector2(bdx * 0.55, bdy * 0.40),
			bpos + Vector2(bdx, bdy),
			bpos + Vector2(-bdx * 0.35, bdy * 0.60),
			bpos
		], [0.0, 1.0, 2.0, 3.0, 4.0])
		add_track.call("AmbientVFX/%s:scale" % bp["name"], [
			Vector2.ONE * (bs0 * 0.90),
			Vector2.ONE * (bs0 * 1.06),
			Vector2.ONE * (bs0 * 1.0),
			Vector2.ONE * (bs0 * 0.94),
			Vector2.ONE * (bs0 * 0.90)
		], [0.0, 1.0, 2.0, 3.0, 4.0])

	var lib := AnimationLibrary.new()
	lib.add_animation("idle_loop", anim)
	ap.add_animation_library("", lib)
	ap.autoplay = "idle_loop"

	var ps := PackedScene.new()
	var perr := ps.pack(root)
	if perr != OK:
		push_error("pack failed: %d" % perr)
		quit(1)
		return
	var serr := ResourceSaver.save(ps, OUT_SCENE_PATH)
	print("Saved initial skeleton scene:", OUT_SCENE_PATH, " err=", serr)
	var mf := FileAccess.open("e:/STS2_mod/.cache/pink_rig_texmap.json", FileAccess.WRITE)
	mf.store_string(JSON.stringify(layer_texmap, "\t"))
	mf.close()
	root.free()
	quit(0)
