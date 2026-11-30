extends SceneTree
## Assemble native Skeleton2D rig scene `denia_dark_rig.tscn` from extracted 2x studio PNG plates.

const SPEC_PATH := "res://tools/visuals/svg_rig/dark_rig_spec.json"
const OUT_TEX_DIR := "res://images/code_anim/denia_dark"
const OUT_SCENE_PATH := "res://scenes/code_anim/denia_dark_rig.tscn"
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
	print("Indexed %d Dark Form PNG layers (oversample=%.1f) -> %s" % [textures.size(), oversample, OUT_TEX_DIR])

	# 2. Build Skeleton2D rig with Pivot Node2D wrappers
	var root := Node2D.new()
	root.name = "DeniaDarkRig"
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

		elif kind == "mesh" or kind == "dual_hair_mesh" or kind == "path_mesh":
			var poly := Polygon2D.new()
			poly.name = lid
			var cols := 24 if kind == "path_mesh" else (12 if kind == "dual_hair_mesh" else 10)
			var rows := 24 if kind == "path_mesh" else 24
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

			if kind == "path_mesh":
				var chain: Array = lspec["chain"]
				var spine_arr: Array = lspec["spine"]
				var p0 := Vector2(float(spine_arr[0][0]), float(spine_arr[0][1]))
				var p1 := Vector2(float(spine_arr[1][0]), float(spine_arr[1][1]))
				var p2 := Vector2(float(spine_arr[2][0]), float(spine_arr[2][1]))
				var use_y_lock: bool = lspec.has("rigid_y_dir")
				var rigid_y_dir := float(lspec.get("rigid_y_dir", 1.0))
				var rigid_x_dir := float(lspec.get("rigid_x_dir", 1.0))
				var s0 := p1 - p0
				var s1 := p2 - p1
				var s0_l2 := maxf(1.0, s0.length_squared())
				var s1_l2 := maxf(1.0, s1.length_squared())

				var full_paths: Array = []
				for bshort in chain:
					var leaf: String = String(bshort).split("/")[-1]
					full_paths.append(skel.get_path_to(bone_nodes[leaf]))
				var weight_arrays: Array = [PackedFloat32Array(), PackedFloat32Array(), PackedFloat32Array()]

				for v_idx in range(pts.size()):
					var p := pts[v_idx]
					var w0 := 0.0
					var w1 := 0.0
					var w2 := 0.0
					var t0 := clampf((p - p0).dot(s0) / s0_l2, 0.0, 1.0)
					var d0 := p.distance_to(p0 + s0 * t0)
					var t1 := clampf((p - p1).dot(s1) / s1_l2, 0.0, 1.0)
					var d1 := p.distance_to(p1 + s1 * t1)
					var lock_hand: bool = ((p.y - p2.y) * rigid_y_dir >= -14.0 and d1 <= d0) if use_y_lock else ((p.x - p2.x) * rigid_x_dir >= -12.0)
					if lock_hand:
						# Keep the entire giant claw hand solid past wrist (zero mushy hand distortion)
						w2 = 1.0
					elif d0 <= d1:
						var st0 := t0 * t0 * (3.0 - 2.0 * t0)
						w0 = 1.0 - st0
						w1 = st0
					else:
						var st1 := t1 * t1 * (3.0 - 2.0 * t1)
						w1 = 1.0 - st1
						w2 = st1
					weight_arrays[0].append(w0)
					weight_arrays[1].append(w1)
					weight_arrays[2].append(w2)
				for k in range(3):
					poly.add_bone(full_paths[k], weight_arrays[k])
			elif kind == "mesh":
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

	# 3. Ambient VFX layer: Halo bloom + Clavicle starlight glow + cyan/magenta 4-point stars + hollow abyssal bubbles
	var vfx_layer := Node2D.new()
	vfx_layer.name = "AmbientVFX"
	root.add_child(vfx_layer)
	vfx_layer.owner = root

	var halo_bloom_pivot := Node2D.new()
	halo_bloom_pivot.name = "HaloBloom"
	halo_bloom_pivot.position = bone_rig_world_pos["HaloFloat"]
	vfx_layer.add_child(halo_bloom_pivot)
	halo_bloom_pivot.owner = root

	var halo_bloom := Sprite2D.new()
	halo_bloom.name = "Sprite"
	var hglow_info: Dictionary = textures["vfx_halo_glow"]
	var hbox: Array = hglow_info["bbox"]
	halo_bloom.centered = false
	halo_bloom.offset = Vector2(float(hbox[0]), float(hbox[1])) * oversample
	halo_bloom.scale = Vector2.ONE / oversample
	halo_bloom_pivot.add_child(halo_bloom)
	halo_bloom.owner = root
	layer_texmap["AmbientVFX/HaloBloom/Sprite"] = hglow_info["res"]

	var rt_hglow := RemoteTransform2D.new()
	rt_hglow.name = "RT_HaloBloom"
	rt_hglow.use_global_coordinates = true
	bone_nodes["HaloFloat"].add_child(rt_hglow)
	rt_hglow.owner = root
	rt_hglow.remote_path = rt_hglow.get_path_to(halo_bloom_pivot)

	var clav_pivot := Node2D.new()
	clav_pivot.name = "ClavicleBloom"
	clav_pivot.position = bone_rig_world_pos["ClavicleAnchor"]
	vfx_layer.add_child(clav_pivot)
	clav_pivot.owner = root

	var clav_spr := Sprite2D.new()
	clav_spr.name = "Sprite"
	var cglow_info: Dictionary = textures["vfx_clavicle_glow"]
	var cbox: Array = cglow_info["bbox"]
	clav_spr.centered = false
	clav_spr.offset = Vector2(float(cbox[0]), float(cbox[1])) * oversample
	clav_spr.scale = Vector2.ONE / oversample
	clav_pivot.add_child(clav_spr)
	clav_spr.owner = root
	layer_texmap["AmbientVFX/ClavicleBloom/Sprite"] = cglow_info["res"]

	var rt_cglow := RemoteTransform2D.new()
	rt_cglow.name = "RT_ClavicleBloom"
	rt_cglow.use_global_coordinates = true
	bone_nodes["ClavicleAnchor"].add_child(rt_cglow)
	rt_cglow.owner = root
	rt_cglow.remote_path = rt_cglow.get_path_to(clav_pivot)

	var spark_specs := [
		{"name": "SparkRand1", "pos": Vector2(-178, -1192), "scale": 0.72, "rot_deg": 14.0, "tint": Color(0.76, 0.92, 1.0, 0.68), "dy": -12.0, "dx": -5.0},
		{"name": "SparkRand2", "pos": Vector2(148, -1138), "scale": 0.54, "rot_deg": -22.0, "tint": Color(0.84, 0.72, 1.0, 0.58), "dy": -10.0, "dx": 4.0},
		{"name": "SparkRand3", "pos": Vector2(-88, -1248), "scale": 0.48, "rot_deg": 31.0, "tint": Color(0.62, 0.90, 1.0, 0.56), "dy": -8.0, "dx": 3.0},
		{"name": "SparkRand4", "pos": Vector2(214, -935), "scale": 0.84, "rot_deg": 8.0, "tint": Color(0.70, 0.94, 1.0, 0.70), "dy": -14.0, "dx": 6.0},
		{"name": "SparkRand5", "pos": Vector2(-246, -840), "scale": 0.62, "rot_deg": -16.0, "tint": Color(0.86, 0.76, 1.0, 0.60), "dy": -11.0, "dx": -4.0},
		{"name": "SparkRand6", "pos": Vector2(-152, -578), "scale": 0.92, "rot_deg": 19.0, "tint": Color(0.66, 0.90, 1.0, 0.66), "dy": -15.0, "dx": -5.0},
		{"name": "SparkRand7", "pos": Vector2(184, -672), "scale": 0.52, "rot_deg": -28.0, "tint": Color(0.82, 0.86, 1.0, 0.55), "dy": -10.0, "dx": 4.0},
		{"name": "SparkRand8", "pos": Vector2(-264, -395), "scale": 0.68, "rot_deg": 11.0, "tint": Color(0.72, 0.88, 1.0, 0.62), "dy": -13.0, "dx": -6.0},
		{"name": "SparkRand9", "pos": Vector2(142, -308), "scale": 0.78, "rot_deg": -12.0, "tint": Color(0.88, 0.74, 1.0, 0.62), "dy": -12.0, "dx": 5.0},
	]
	for sp in spark_specs:
		var node := Sprite2D.new()
		node.name = sp["name"]
		node.centered = true
		node.position = sp["pos"]
		node.rotation = deg_to_rad(float(sp.get("rot_deg", 0.0)))
		node.scale = Vector2.ONE * (float(sp["scale"]) / oversample)
		node.modulate = sp["tint"]
		vfx_layer.add_child(node)
		node.owner = root
		layer_texmap["AmbientVFX/" + sp["name"]] = textures["vfx_spark_star"]["res"]

	var bubble_specs := [
		{"name": "Bubble1", "pos": Vector2(198, -940), "scale": 0.84, "tint": Color(0.86, 0.98, 1.0, 0.88), "dy": -34.0, "dx": 8.0},
		{"name": "Bubble2", "pos": Vector2(-218, -625), "scale": 0.72, "tint": Color(0.94, 0.86, 1.0, 0.84), "dy": -32.0, "dx": -8.0},
		{"name": "Bubble3", "pos": Vector2(135, -1135), "scale": 0.72, "tint": Color(0.76, 0.96, 1.0, 0.80), "dy": -28.0, "dx": 8.0},
		{"name": "Bubble4", "pos": Vector2(168, -455), "scale": 0.74, "tint": Color(0.88, 0.90, 1.0, 0.78), "dy": -30.0, "dx": 6.0},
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

	# 4. Build 4.0-second Dark Form poised breathing, floating halo & secondary motion AnimationPlayer ("idle_loop")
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
		hip_rest, hip_rest + Vector2(0.35, -1.2), hip_rest + Vector2(0.85, -2.5), hip_rest + Vector2(0.2, -0.8), hip_rest
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.18), deg_to_rad(0.35), deg_to_rad(0.08), deg_to_rad(0.0)
	], t_breath)

	add_track.call("Skeleton2D/Root/Hip/Spine:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.38), deg_to_rad(-0.78), deg_to_rad(-0.20), deg_to_rad(0.0)
	], t_breath)

	var chest_rest: Vector2 = (bone_nodes["Chest"] as Bone2D).position
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest:position", [
		chest_rest, chest_rest + Vector2(0, -1.5), chest_rest + Vector2(0, -3.1), chest_rest + Vector2(0, -0.9), chest_rest
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.48), deg_to_rad(-0.92), deg_to_rad(-0.28), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ChestBreathing:scale", [
		Vector2(1.0, 1.0), Vector2(1.009, 1.007), Vector2(1.016, 1.012), Vector2(1.005, 1.004), Vector2(1.0, 1.0)
	], t_breath)

	# Head remains strictly 1.0x unscaled with cool composed poise
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head:rotation", [
		deg_to_rad(0.25), deg_to_rad(0.85), deg_to_rad(1.25), deg_to_rad(0.05), deg_to_rad(0.25)
	], [0.0, 0.95, 1.9, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/Ahoge:rotation", [
		deg_to_rad(-1.2), deg_to_rad(2.0), deg_to_rad(3.2), deg_to_rad(0.1), deg_to_rad(-1.2)
	], [0.0, 1.1, 2.1, 3.2, 4.0])

	# Independent floating Star-Eye Halo (hovering + slight levitation tilt out-of-phase with head!)
	var halo_rest: Vector2 = (bone_nodes["HaloFloat"] as Bone2D).position
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/HaloFloat:position", [
		halo_rest,
		halo_rest + Vector2(1.8, -5.2),
		halo_rest + Vector2(0.0, -7.8),
		halo_rest + Vector2(-1.6, -3.2),
		halo_rest
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/HaloFloat:rotation", [
		deg_to_rad(-0.9), deg_to_rad(1.1), deg_to_rad(1.5), deg_to_rad(-0.6), deg_to_rad(-0.9)
	], [0.0, 1.1, 2.2, 3.25, 4.0])
	add_track.call("AmbientVFX/HaloBloom/Sprite:scale", [
		Vector2(0.86, 0.86), Vector2(0.98, 0.98), Vector2(0.90, 0.90), Vector2(1.02, 1.02), Vector2(0.86, 0.86)
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("AmbientVFX/ClavicleBloom/Sprite:scale", [
		Vector2(0.82, 0.82), Vector2(0.96, 0.96), Vector2(0.86, 0.86), Vector2(0.94, 0.94), Vector2(0.82, 0.82)
	], [0.0, 1.0, 2.0, 3.0, 4.0])

	# Graceful poised hanging ArmR + seamless raised ArmL -> HandL (unbroken silver bracelet on top!)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderR/ArmR:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.75), deg_to_rad(1.35), deg_to_rad(0.40), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL:rotation", [
		deg_to_rad(0.0), deg_to_rad(-0.55), deg_to_rad(-1.05), deg_to_rad(-0.35), deg_to_rad(0.0)
	], t_breath)
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ShoulderL/ArmL/HandL:rotation", [
		deg_to_rad(0.0), deg_to_rad(0.45), deg_to_rad(0.90), deg_to_rad(0.25), deg_to_rad(0.0)
	], [0.0, 1.05, 2.05, 3.1, 4.0])

	# Floating long-tailed gigantic phantom claws synchronized in whip wave and conductor reach with ArmR & ArmL->HandL
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1R:rotation", [
		deg_to_rad(-0.8), deg_to_rad(0.9), deg_to_rad(1.6), deg_to_rad(0.3), deg_to_rad(-0.8)
	], [0.0, 1.0, 2.0, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1R/ClawTail2R:rotation", [
		deg_to_rad(-1.3), deg_to_rad(-0.2), deg_to_rad(1.9), deg_to_rad(1.0), deg_to_rad(-1.3)
	], [0.0, 1.15, 2.18, 3.2, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR:rotation", [
		deg_to_rad(-0.6), deg_to_rad(0.8), deg_to_rad(1.5), deg_to_rad(0.4), deg_to_rad(-0.6)
	], [0.0, 1.25, 2.28, 3.3, 4.0])

	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1L:rotation", [
		deg_to_rad(0.6), deg_to_rad(-0.9), deg_to_rad(-1.5), deg_to_rad(-0.3), deg_to_rad(0.6)
	], [0.0, 1.0, 2.0, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1L/ClawTail2L:rotation", [
		deg_to_rad(1.2), deg_to_rad(0.2), deg_to_rad(-1.8), deg_to_rad(-0.9), deg_to_rad(1.2)
	], [0.0, 1.15, 2.18, 3.2, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL:rotation", [
		deg_to_rad(0.4), deg_to_rad(1.1), deg_to_rad(1.9), deg_to_rad(0.5), deg_to_rad(0.4)
	], [0.0, 1.25, 2.28, 3.3, 4.0])

	# Dual L/R phase-lagged wave on hair cascade & coat swallowtails
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1:rotation", [
		deg_to_rad(-0.9), deg_to_rad(0.8), deg_to_rad(1.7), deg_to_rad(0.2), deg_to_rad(-0.9)
	], [0.0, 1.0, 1.9, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2:rotation", [
		deg_to_rad(-1.6), deg_to_rad(-0.3), deg_to_rad(2.1), deg_to_rad(1.1), deg_to_rad(-1.6)
	], [0.0, 1.1, 2.1, 3.1, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2/HairBack3:rotation", [
		deg_to_rad(-2.2), deg_to_rad(-0.7), deg_to_rad(2.4), deg_to_rad(1.6), deg_to_rad(-2.2)
	], [0.0, 1.2, 2.3, 3.3, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBackR1:rotation", [
		deg_to_rad(0.8), deg_to_rad(-0.7), deg_to_rad(-1.5), deg_to_rad(-0.2), deg_to_rad(0.8)
	], [0.0, 1.05, 2.0, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/Spine/Chest/Neck/Head/HairBackR1/HairBackR2:rotation", [
		deg_to_rad(1.5), deg_to_rad(0.2), deg_to_rad(-2.0), deg_to_rad(-1.0), deg_to_rad(1.5)
	], [0.0, 1.15, 2.2, 3.2, 4.0])

	add_track.call("Skeleton2D/Root/Hip/CapeBackR1:rotation", [
		deg_to_rad(-1.2), deg_to_rad(1.0), deg_to_rad(2.1), deg_to_rad(0.3), deg_to_rad(-1.2)
	], [0.0, 1.0, 2.0, 3.0, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackR1/CapeBackR2:rotation", [
		deg_to_rad(-2.0), deg_to_rad(-0.2), deg_to_rad(2.5), deg_to_rad(1.4), deg_to_rad(-2.0)
	], [0.0, 1.15, 2.2, 3.25, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackL1:rotation", [
		deg_to_rad(-1.0), deg_to_rad(0.9), deg_to_rad(1.9), deg_to_rad(0.2), deg_to_rad(-1.0)
	], [0.0, 1.05, 2.05, 3.05, 4.0])
	add_track.call("Skeleton2D/Root/Hip/CapeBackL1/CapeBackL2:rotation", [
		deg_to_rad(-1.8), deg_to_rad(-0.2), deg_to_rad(2.2), deg_to_rad(1.3), deg_to_rad(-1.8)
	], [0.0, 1.2, 2.25, 3.3, 4.0])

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
			Vector2.ONE * (s0 * 0.85),
			Vector2.ONE * (s0 * 1.22),
			Vector2.ONE * (s0 * 0.78),
			Vector2.ONE * (s0 * 1.16),
			Vector2.ONE * (s0 * 0.85)
		], [0.0, 1.0, 2.0, 3.0, 4.0])
		add_track.call("AmbientVFX/%s:modulate" % sp["name"], [
			Color(col0.r, col0.g, col0.b, col0.a * 0.76),
			Color(col0.r, col0.g, col0.b, col0.a),
			Color(col0.r, col0.g, col0.b, col0.a * 0.60),
			Color(col0.r, col0.g, col0.b, col0.a * 0.98),
			Color(col0.r, col0.g, col0.b, col0.a * 0.76)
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
	print("Saved initial Dark skeleton scene:", OUT_SCENE_PATH, " err=", serr)
	var mf := FileAccess.open("e:/STS2_mod/.cache/dark_rig_texmap.json", FileAccess.WRITE)
	mf.store_string(JSON.stringify(layer_texmap, "\t"))
	mf.close()
	root.free()
	quit(0)
