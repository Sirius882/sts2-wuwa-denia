extends SceneTree
## Non-destructively augment BOTH `denia_pink_rig.tscn` and `denia_dark_rig.tscn` with
## v2 SAKUGA-GRADE Dual-Direction Form Switch animations:
##   - `switch_to_dark` (1.48s) & `switch_reflect_dark` (1.48s)
##   - `switch_to_pink` (1.42s) & `switch_reflect_pink` (1.42s)
##
## Quality architecture:
##   1. Piecewise analytical easing (out / in / inout / lin) baked to ~48 dense ~30ms keyframes
##      using INTERPOLATION_LINEAR -> zero Catmull-Rom wobbles, crisp anticipation/ballistics/hang-time.
##   2. Sequential overlapping whip lag (`Spine -> Chest -> Head -> Hair1 -> Hair2`, `Tail1 -> Tail2 -> Claw`).
##   3. Zero limb-swap pop: `DieFallLegs`/`DieFallArmR`/`AtkArmL` converge to exact 0.0° rest BEFORE swapping.
##   4. Clean exterior Star-Wand sky arc catch (`dark_to_pink`) -> never intersects Pink's head/torso.
##   5. Continuous idle breathing settle through final 0.25s -> zero frozen statue plateau frames.

const PINK_SCENE := "res://scenes/code_anim/denia_pink_rig.tscn"
const DARK_SCENE := "res://scenes/code_anim/denia_dark_rig.tscn"

const DUR_P2D := 1.48
const DUR_D2P := 1.42

var _rest_pos: Dictionary = {}


func _init() -> void:
	_augment_pink()
	_augment_dark()
	print("Augmented BOTH Pink & Dark rigs with v2 dense eased Form Switch animations!")
	quit(0)


func _bp(rel: String) -> String:
	return "Skeleton2D/Root" + ("" if rel == "" else "/" + rel)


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
		"smoother":
			return u * u * u * (u * (u * 6.0 - 15.0) + 10.0)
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


## Sample piecewise timeline: nodes = [[t0, val0, ease_to_next], [t1, val1, ease_to_next], ..., [tn, valn]]
func _bake(nodes: Array, dur: float, step := 0.030, lag := 0.0, clamp_t := true) -> Array:
	var n := int(ceil(dur / step))
	var out: Array = []
	for i in range(n + 1):
		var ti := minf(dur, float(i) * step)
		if i == n:
			ti = dur
		var eval_t := ti - lag
		if clamp_t:
			eval_t = clampf(eval_t, 0.0, dur)
		var val: Variant = nodes[nodes.size() - 1][1]
		if eval_t <= float(nodes[0][0]):
			val = nodes[0][1]
		elif eval_t >= float(nodes[nodes.size() - 1][0]):
			val = nodes[nodes.size() - 1][1]
		else:
			for s in range(nodes.size() - 1):
				var t0 := float(nodes[s][0])
				var t1 := float(nodes[s + 1][0])
				if eval_t >= t0 and eval_t <= t1:
					var span := maxf(0.0001, t1 - t0)
					var u := (eval_t - t0) / span
					var emode := String(nodes[s][2]) if nodes[s].size() >= 3 else "inout"
					val = _lerp_val(nodes[s][1], nodes[s + 1][1], _ease(u, emode))
					break
		out.append([ti, val])
	return out


func _record_rest(root: Node2D, n: Node) -> void:
	if n is Bone2D or n.name in ["VisualLayers", "AmbientVFX", "CombatVFX", "AttackSlash", "CastRing"]:
		var p := String(root.get_path_to(n))
		if n is Node2D:
			_rest_pos[p] = (n as Node2D).position
	for c in n.get_children():
		_record_rest(root, c)


func _replace_anim(lib: AnimationLibrary, name: String, anim: Animation) -> void:
	if lib.has_animation(name):
		lib.remove_animation(name)
	lib.add_animation(name, anim)


func _ensure_track(anim: Animation, path: String, default_val: Variant, dur: float, discrete := false) -> void:
	for i in range(anim.get_track_count()):
		if String(anim.track_get_path(i)) == path:
			return
	_k(anim, path, [[0.0, default_val]] if discrete else [[0.0, default_val], [dur, default_val]], Animation.INTERPOLATION_LINEAR, discrete)


# =========================================================================
# PINK RIG AUGMENTATION (`denia_pink_rig.tscn`)
# =========================================================================
func _augment_pink() -> void:
	var ps: PackedScene = ResourceLoader.load(PINK_SCENE, "", ResourceLoader.CACHE_MODE_REPLACE)
	var root: Node2D = ps.instantiate()
	_rest_pos.clear()
	_record_rest(root, root.get_node("Skeleton2D"))
	var ap: AnimationPlayer = root.get_node("AnimationPlayer")
	var lib: AnimationLibrary = ap.get_animation_library("")

	var staff_path := _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL/StaffRoot")
	var staff_rest: Vector2 = _rest_pos.get(staff_path, Vector2.ZERO)
	for existing in ["idle_loop", "low_health_loop", "relaxed_loop", "attack", "cast", "hurt", "die"]:
		if not lib.has_animation(existing):
			continue
		var ea := lib.get_animation(existing)
		var d := ea.length
		_ensure_track(ea, "Skeleton2D/Root:position", Vector2.ZERO, d)
		_ensure_track(ea, "Skeleton2D/Root:rotation", 0.0, d)
		_ensure_track(ea, "Skeleton2D/Root:scale", Vector2.ONE, d)
		_ensure_track(ea, staff_path + ":rotation", 0.0, d)
		_ensure_track(ea, staff_path + ":scale", Vector2.ONE, d)
		_ensure_track(ea, "VisualLayers/staff_body:visible", true, d, true)
		_ensure_track(ea, "VisualLayers/staff_ribbon:visible", true, d, true)
		_ensure_track(ea, "VisualLayers/staff_orb:visible", true, d, true)
		_ensure_track(ea, "VisualLayers/staff_body:modulate", Color.WHITE, d)
		_ensure_track(ea, "VisualLayers/staff_ribbon:modulate", Color.WHITE, d)
		_ensure_track(ea, "VisualLayers/DieFallLegs:scale", Vector2.ONE, d)

	_replace_anim(lib, "switch_to_dark", _build_pink_to_dark(staff_path, staff_rest))
	_replace_anim(lib, "switch_to_pink", _build_pink_from_dark_eruption(staff_path, staff_rest))
	_replace_anim(lib, "switch_reflect_pink", _build_pink_reflect(staff_path, staff_rest))

	var out := PackedScene.new()
	out.pack(root)
	var err := ResourceSaver.save(out, PINK_SCENE)
	root.free()
	if err != OK:
		push_error("Failed saving %s: %d" % [PINK_SCENE, err])
		quit(1)


func _pink_neutral_resets(a: Animation, dur: float, staff_path: String, staff_rest: Vector2) -> void:
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieProne:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/LowHpArmL:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_l:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/ground_shadow:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, _bp("Hip/Spine/Chest/ShoulderL") + ":position", [[0.0, _rest_pos.get(_bp("Hip/Spine/Chest/ShoulderL"), Vector2(76, -96))], [dur, _rest_pos.get(_bp("Hip/Spine/Chest/ShoulderL"), Vector2(76, -96))]], Animation.INTERPOLATION_LINEAR)
	_k(a, staff_path + ":position", [[0.0, staff_rest], [dur, staff_rest]], Animation.INTERPOLATION_LINEAR)
	_k(a, "Skeleton2D/Root:scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]])
	_k(a, "VisualLayers/staff_body:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_ribbon:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_orb:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)


func _build_pink_to_dark(staff_path: String, staff_rest: Vector2) -> Animation:
	## 1.48s: Startled heel-drop anticipation -> clasped by sweeping twin claws while Star-Wand
	## knocks free into upper sky -> kicking drag downward into Abyssal Mirror by 0.65s!
	var dur := DUR_P2D
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_pink_neutral_resets(a, dur, staff_path, staff_rest)

	# Swap cleanly at `0.10s` while DieFallLegs/DieFallArmR are still near 0.0 -> zero swap pop!
	_k(a, "VisualLayers/legs_base:visible", [[0.0, true], [0.10, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, false], [0.10, true], [0.68, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, true], [0.10, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, false], [0.10, true], [0.68, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false], [0.04, true], [0.68, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers:visible", [[0.0, true], [0.66, false], [dur, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, true], [0.58, false], [dur, false]], Animation.INTERPOLATION_LINEAR, true)

	# Smooth eased vertical/horizontal balance shift -> sharp yank -> accelerating plunge
	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2.ZERO, "inout"],
		[0.10, Vector2(-10, 14), "out"],
		[0.24, Vector2(-22, -48), "inout"],
		[0.36, Vector2(-14, 96), "in"],
		[0.50, Vector2(-4, 520), "in"],
		[0.64, Vector2(0, 1180), "lin"],
		[dur, Vector2(0, 1180)],
	], dur))
	_k(a, "Skeleton2D/Root:rotation", _bake([
		[0.00, 0.0, "inout"], [0.10, 0.05, "out"], [0.24, -0.07, "inout"],
		[0.40, -0.14, "inout"], [0.62, -0.22, "lin"], [dur, -0.22]
	], dur))

	var spine_keys := _bake([
		[0.00, 0.0, "inout"], [0.11, 0.10, "out"], [0.26, -0.10, "inout"],
		[0.44, -0.16, "inout"], [0.64, -0.18, "lin"], [dur, -0.18]
	], dur)
	_k(a, _bp("Hip/Spine") + ":rotation", spine_keys)
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.12, 0.12, "out"], [0.28, -0.11, "inout"],
		[0.46, -0.16, "inout"], [0.64, -0.18, "lin"], [dur, -0.18]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.10, 0.16, "out"], [0.26, -0.16, "inout"],
		[0.46, -0.22, "inout"], [0.64, -0.20, "lin"], [dur, -0.20]
	], dur))

	# Asymmetrical frantic kicking legs (`right/left legs bicycle naturally as claws drag her!`)
	_k(a, _bp("Hip/DieThighR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, -0.06, "out"], [0.22, -0.74, "inout"],
		[0.36, -0.22, "inout"], [0.48, -0.56, "inout"], [0.64, -0.12, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, 0.10, "out"], [0.24, 1.12, "inout"],
		[0.38, 0.36, "inout"], [0.50, 0.88, "inout"], [0.64, 0.20, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, -0.04, "out"], [0.26, -0.34, "inout"],
		[0.38, -0.72, "inout"], [0.52, -0.18, "inout"], [0.64, -0.08, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, 0.06, "out"], [0.28, 0.56, "inout"],
		[0.40, 1.08, "inout"], [0.54, 0.28, "inout"], [0.64, 0.14, "lin"], [dur, 0.0]
	], dur))

	# Frantic reaching arms as ground gives way (`stay clear outside face!`)
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.12, -0.42, "out"], [0.26, -2.05, "inout"],
		[0.46, -2.65, "inout"], [0.64, -2.85, "lin"], [dur, -2.85]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.12, -0.45, "out"], [0.26, 0.20, "inout"],
		[0.50, 0.12, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.12, 0.24, "out"], [0.26, -1.72, "inout"],
		[0.48, -2.38, "inout"], [0.64, -2.55, "lin"], [dur, -2.55]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.14, 0.14, "inout"], [0.30, -0.42, "inout"], [dur, -0.45]
	], dur))

	# Secondary hair & cloak drag trailing cleanly behind vertical drop speed
	var hair_lag := [
		[0.00, 0.0, "inout"], [0.14, 0.14, "out"], [0.30, 0.42, "inout"],
		[0.48, 0.84, "inout"], [0.64, 0.98, "lin"], [dur, 0.98]
	]
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _bake(hair_lag, dur, 0.03, 0.03))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _bake(hair_lag, dur, 0.03, 0.065))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.14, -0.14, "out"], [0.32, -0.45, "inout"], [0.54, -0.95, "lin"], [dur, -0.95]
	], dur, 0.03, 0.03))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", _bake(hair_lag, dur, 0.03, 0.04))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.14, -0.12, "out"], [0.32, -0.42, "inout"], [0.54, -0.92, "lin"], [dur, -0.92]
	], dur, 0.03, 0.04))

	# Star-Wand slips UP-RIGHT into open sky (`never cuts face`) spinning fast as stardust swallows it!
	_k(a, staff_path + ":position", _bake([
		[0.00, staff_rest, "lin"], [0.14, staff_rest, "out"],
		[0.30, staff_rest + Vector2(145, -210), "out"],
		[0.48, staff_rest + Vector2(260, -295), "in"],
		[0.58, staff_rest + Vector2(280, -220), "lin"], [dur, staff_rest]
	], dur))
	_k(a, staff_path + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.14, 0.10, "out"], [0.34, -1.65, "inout"], [0.54, -3.40, "lin"], [dur, 0.0]
	], dur))
	_k(a, staff_path + ":scale", _bake([
		[0.00, Vector2.ONE, "lin"], [0.34, Vector2.ONE, "in"], [0.54, Vector2(0.08, 0.08), "lin"], [dur, Vector2.ONE]
	], dur))
	var staff_fade := _bake([
		[0.00, Color.WHITE, "lin"], [0.30, Color(1.25, 0.85, 1.55, 1.0), "in"],
		[0.52, Color(0.55, 0.4, 1.2, 0.0), "lin"], [dur, Color.WHITE]
	], dur)
	_k(a, "VisualLayers/staff_body:modulate", staff_fade)
	_k(a, "VisualLayers/staff_ribbon:modulate", staff_fade)
	_k(a, "VisualLayers/staff_orb:modulate", staff_fade)

	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color.WHITE, "lin"], [0.36, Color(0.95, 0.90, 1.08, 1.0), "inout"],
		[0.50, Color(0.42, 0.30, 0.78, 1.0), "in"], [0.64, Color(0.05, 0.02, 0.14, 0.0), "lin"], [dur, Color.WHITE]
	], dur))
	_k(a, "AmbientVFX:modulate", _bake([
		[0.00, Color.WHITE, "lin"], [0.32, Color(0.9, 0.7, 1.3, 0.7), "in"], [0.52, Color(0.4, 0.2, 0.8, 0.0), "lin"], [dur, Color.WHITE]
	], dur))
	return a


func _build_pink_from_dark_eruption(staff_path: String, staff_rest: Vector2) -> Animation:
	## 1.42s (`Dark -> Pink`): Wait underwater (`0..0.64`), true ballistic launch (`out` to `-142px` apex at `0.90s`),
	## clean UPPER-RIGHT exterior sky Star-Wand drop into outstretched HandL (`ZERO face intersection!`),
	## zero-pop limb swap at `1.20s` when DieFallLegs/ArmR rest at 0.0°, plus breathing settle to `1.42s`!
	var dur := DUR_D2P
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_pink_neutral_resets(a, dur, staff_path, staff_rest)

	_k(a, "VisualLayers:visible", [[0.0, false], [0.65, true], [dur, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, false], [0.70, true], [dur, true]], Animation.INTERPOLATION_LINEAR, true)
	# Swap ONLY after DieThigh/DieCalf/DieElbow have returned cleanly to exact 0.0° at 1.20s!
	_k(a, "VisualLayers/legs_base:visible", [[0.0, false], [1.20, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, true], [1.20, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false], [1.20, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, true], [1.20, false]], Animation.INTERPOLATION_LINEAR, true)

	# Hide staff cleanly until 0.68s when it spirals in cleanly from upper-right sky!
	_k(a, "VisualLayers/staff_body:visible", [[0.0, false], [0.68, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_ribbon:visible", [[0.0, false], [0.68, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_orb:visible", [[0.0, false], [0.68, true]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false], [1.14, true], [1.26, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2(0, 1080), "lin"],
		[0.65, Vector2(0, 520), "out"],
		[0.75, Vector2(0, 4), "out"],
		[0.90, Vector2(0, -142), "in"],
		[1.06, Vector2(0, 20), "out"],
		[1.20, Vector2(0, -4), "inout"],
		[1.32, Vector2(0, 2), "inout"],
		[dur, Vector2.ZERO],
	], dur))
	_k(a, "Skeleton2D/Root:rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, -0.05, "out"], [0.88, 0.03, "inout"],
		[1.06, 0.01, "inout"], [1.24, -0.015, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, -0.07, "out"], [0.90, 0.05, "inout"],
		[1.08, 0.03, "inout"], [1.26, -0.015, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, -0.08, "out"], [0.90, 0.05, "inout"],
		[1.10, 0.035, "inout"], [1.28, -0.02, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.68, -0.09, "out"], [0.90, 0.06, "inout"],
		[1.10, 0.05, "inout"], [1.24, -0.08, "inout"], [dur, 0.0]
	], dur, 0.03, 0.02))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/Ahoge") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.74, 0.28, "inout"], [0.92, -0.22, "inout"],
		[1.10, 0.30, "inout"], [1.28, -0.14, "inout"], [dur, 0.0]
	], dur, 0.03, 0.04))

	# Legs tuck smoothly at zenith -> land softly -> settle to EXACT 0.0 at 1.20s!
	_k(a, _bp("Hip/DieThighR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, -0.14, "out"], [0.88, -0.78, "inout"],
		[1.06, -0.34, "inout"], [1.20, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, 0.20, "out"], [0.88, 1.18, "inout"],
		[1.06, 0.56, "inout"], [1.20, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, -0.10, "out"], [0.88, -0.52, "inout"],
		[1.06, -0.36, "inout"], [1.20, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.66, 0.14, "out"], [0.88, 0.82, "inout"],
		[1.06, 0.58, "inout"], [1.20, 0.0, "lin"], [dur, 0.0]
	], dur))

	# Open arms cleanly reach out to open air -> ArmL lowers seamlessly onto rest while gripping Star-Wand!
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.68, -0.38, "out"], [0.88, -1.72, "inout"],
		[1.06, -0.22, "inout"], [1.20, 0.0, "lin"], [1.32, 0.04, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.68, -0.16, "out"], [0.88, 0.16, "inout"],
		[1.06, -0.10, "inout"], [1.20, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.68, -0.45, "out"], [0.86, -1.18, "inout"],
		[1.04, -0.24, "inout"], [1.20, 0.02, "inout"], [1.34, -0.02, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL/HandL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.68, -0.15, "out"], [0.88, 0.18, "inout"],
		[1.04, 0.08, "inout"], [1.20, -0.02, "inout"], [dur, 0.0]
	], dur))

	# Overlapping Hair & Cape wave all the way to 1.42s!
	var hair_bounce := [
		[0.00, 0.0, "lin"], [0.70, 0.14, "out"], [0.92, -0.30, "inout"],
		[1.10, 0.18, "inout"], [1.26, -0.06, "inout"], [dur, 0.0]
	]
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _bake(hair_bounce, dur, 0.03, 0.025))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _bake(hair_bounce, dur, 0.03, 0.055))
	var hair_r := [
		[0.00, 0.0, "lin"], [0.70, -0.14, "out"], [0.92, 0.28, "inout"],
		[1.10, -0.16, "inout"], [1.26, 0.05, "inout"], [dur, 0.0]
	]
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _bake(hair_r, dur, 0.03, 0.025))
	_k(a, _bp("Hip/CapeBackL1") + ":rotation", _bake(hair_bounce, dur, 0.03, 0.03))
	_k(a, _bp("Hip/CapeBackR1") + ":rotation", _bake(hair_r, dur, 0.03, 0.03))

	# FIXED EXTERIOR STAR-WAND SKY CATCH (`0.68..0.90`): stays cleanly OUTSIDE right of HandL in open sky (`ZERO head overlap!`)
	_k(a, staff_path + ":position", _bake([
		[0.00, staff_rest, "lin"],
		[0.68, staff_rest + Vector2(210, -180), "out"],
		[0.79, staff_rest + Vector2(115, -130), "in"],
		[0.90, staff_rest, "lin"],
		[dur, staff_rest],
	], dur))
	_k(a, staff_path + ":rotation", _bake([
		[0.00, 0.0, "lin"],
		[0.68, 1.55, "out"],
		[0.79, 0.65, "inout"],
		[0.90, 0.06, "inout"],
		[1.06, -0.07, "inout"],
		[1.24, 0.02, "inout"],
		[dur, 0.0],
	], dur))
	_k(a, staff_path + ":scale", _bake([
		[0.00, Vector2(0.01, 0.01), "lin"],
		[0.68, Vector2(0.45, 0.45), "out"],
		[0.84, Vector2.ONE, "lin"],
		[dur, Vector2.ONE],
	], dur))
	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color(1, 1, 1, 0), "lin"], [0.65, Color(1.15, 0.95, 1.25, 0.0), "out"],
		[0.72, Color(1.22, 1.12, 1.32, 1.0), "inout"], [0.96, Color.WHITE, "lin"], [dur, Color.WHITE]
	], dur))
	_k(a, "AmbientVFX:modulate", _bake([
		[0.00, Color(1, 1, 1, 0), "lin"], [0.68, Color(1, 1, 1, 0), "inout"], [0.88, Color.WHITE, "lin"], [dur, Color.WHITE]
	], dur))
	return a


func _build_pink_reflect(staff_path: String, staff_rest: Vector2) -> Animation:
	## 1.42s: Upside-down smiling Pink drifts calmly up inside mirror, extending her bright
	## RED-GLOVED RIGHT ARM (`ArmR`) directly under Dark's descending fingertip at `x ≈ 0, t = 0.50s`!
	var dur := DUR_D2P
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_pink_neutral_resets(a, dur, staff_path, staff_rest)

	_k(a, "VisualLayers/staff_body:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_ribbon:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/staff_orb:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color(1.0, 0.92, 1.15, 0.0), "out"],
		[0.14, Color(1.25, 1.06, 1.35, 0.92), "inout"],
		[0.50, Color(1.45, 1.24, 1.50, 0.98), "in"],
		[0.68, Color(1.18, 1.0, 1.28, 0.0), "lin"],
		[dur, Color(1, 1, 1, 0)],
	], dur))

	# Shift slightly left (-66) so raised crimson ArmR centers cleanly at screen x ≈ 0 right under Dark's palm!
	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2(-58, 370), "out"],
		[0.26, Vector2(-64, 475), "inout"],
		[0.50, Vector2(-68, 515), "in"],
		[0.68, Vector2(-56, 400), "lin"],
		[dur, Vector2(-56, 370)],
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, -1.65, "out"], [0.26, -2.38, "inout"], [0.50, -2.68, "inout"], [0.68, -2.15, "lin"], [dur, -1.65]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _bake([
		[0.00, -0.45, "out"], [0.28, -0.95, "inout"], [0.52, -1.18, "lin"], [dur, -0.45]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _bake([
		[0.00, 0.08, "inout"], [0.48, 0.02, "inout"], [dur, 0.08]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _bake([
		[0.00, 0.05, "inout"], [0.35, -0.22, "inout"], [0.65, -0.10, "lin"], [dur, 0.05]
	], dur))
	return a


# =========================================================================
# DARK RIG AUGMENTATION (`denia_dark_rig.tscn`)
# =========================================================================
func _augment_dark() -> void:
	var ps: PackedScene = ResourceLoader.load(DARK_SCENE, "", ResourceLoader.CACHE_MODE_REPLACE)
	var root: Node2D = ps.instantiate()
	_rest_pos.clear()
	_record_rest(root, root.get_node("Skeleton2D"))
	var ap: AnimationPlayer = root.get_node("AnimationPlayer")
	var lib: AnimationLibrary = ap.get_animation_library("")

	for existing in ["idle_loop", "low_health_loop", "attack", "cast", "hurt", "die"]:
		if not lib.has_animation(existing):
			continue
		var ea := lib.get_animation(existing)
		var d := ea.length
		_ensure_track(ea, "Skeleton2D/Root:scale", Vector2.ONE, d)
		_ensure_track(ea, "VisualLayers:visible", true, d, true)
		_ensure_track(ea, "AmbientVFX:visible", true, d, true)
		_ensure_track(ea, "VisualLayers/ground_shadow:visible", true, d, true)

	_replace_anim(lib, "switch_to_dark", _build_dark_eruption())
	_replace_anim(lib, "switch_to_pink", _build_dark_to_pink())
	_replace_anim(lib, "switch_reflect_dark", _build_dark_reflect())

	var out := PackedScene.new()
	out.pack(root)
	var err := ResourceSaver.save(out, DARK_SCENE)
	root.free()
	if err != OK:
		push_error("Failed saving %s: %d" % [DARK_SCENE, err])
		quit(1)


func _dark_neutral_resets(a: Animation, dur: float) -> void:
	_k(a, "VisualLayers/eyes_hurt:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_low:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/AttackSlash:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "CombatVFX/CastRing:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/LowHpBackArms:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieProne:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/ground_shadow:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_r:z_index", [[0.0, 0], [dur, 0]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_l:z_index", [[0.0, 0], [dur, 0]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_r:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/dark_claw_l:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "Skeleton2D/Root:scale", [[0.0, Vector2.ONE], [dur, Vector2.ONE]])


func _build_dark_eruption() -> Animation:
	## 1.48s (`Pink -> Dark`): Concealed under mirror (`0..0.68s`), true ballistic rocket launch
	## peaking at `-132px` (`0.92s`), overlapping whip-open giant claws, damped knee-bend cushion,
	## zero-pop swap to idle limbs at `1.28s`, and continuous breathing follow-through through `1.48s`!
	var dur := DUR_P2D
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_dark_neutral_resets(a, dur)

	_k(a, "VisualLayers:visible", [[0.0, false], [0.69, true], [dur, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, false], [0.72, true], [dur, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	# Swap cleanly at `1.28s` AFTER DieFallLegs / DieFallArmR / AtkArmL settle to 0.0°!
	_k(a, "VisualLayers/legs_base:visible", [[0.0, false], [1.28, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, true], [1.28, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, false], [1.28, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, true], [1.28, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_l:visible", [[0.0, false], [1.28, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/hand_l:visible", [[0.0, false], [1.28, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/AtkArmL:visible", [[0.0, true], [1.28, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2(0, 1140), "lin"],
		[0.69, Vector2(0, 520), "out"],
		[0.78, Vector2(0, -14), "out"],
		[0.92, Vector2(0, -134), "in"],
		[1.14, Vector2(0, 22), "out"],
		[1.28, Vector2(0, -4), "inout"],
		[1.38, Vector2(0, 2), "inout"],
		[dur, Vector2.ZERO],
	], dur))
	_k(a, "Skeleton2D/Root:rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.08, "out"], [0.92, -0.06, "inout"],
		[1.14, 0.04, "inout"], [1.30, -0.015, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.14, "out"], [0.92, -0.10, "inout"],
		[1.14, 0.05, "inout"], [1.30, -0.02, "inout"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.16, "out"], [0.92, -0.13, "inout"],
		[1.14, 0.06, "inout"], [1.32, -0.02, "inout"], [dur, 0.0]
	], dur, 0.03, 0.02))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, -0.18, "out"], [0.92, 0.10, "inout"],
		[1.14, -0.05, "inout"], [1.32, 0.02, "inout"], [dur, 0.0]
	], dur, 0.03, 0.035))

	# Dynamic leg thrust -> cushioned landing squat -> EXACT 0.0° before 1.28s swap!
	_k(a, _bp("Hip/DieThighR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, -0.16, "out"], [0.92, -0.74, "inout"],
		[1.14, -0.48, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.24, "out"], [0.92, 1.15, "inout"],
		[1.14, 0.78, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, -0.10, "out"], [0.92, -0.34, "inout"],
		[1.14, -0.44, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.15, "out"], [0.92, 0.52, "inout"],
		[1.14, 0.72, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))

	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.18, "out"], [0.90, -2.25, "inout"],
		[1.14, -0.32, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR/DieElbowR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, -0.20, "out"], [0.90, 0.22, "inout"],
		[1.14, -0.08, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, 0.16, "out"], [0.90, -2.15, "inout"],
		[1.14, -0.28, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/AtkUpperArmL/AtkElbowL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.70, -0.18, "out"], [0.90, 0.20, "inout"],
		[1.14, -0.06, "inout"], [1.28, 0.0, "lin"], [dur, 0.0]
	], dur))

	# Overlapping WHIP-WAVE GIANT CLAWS (`Tail1 -> Tail2 -> Hand delayed 0.03s/0.06s`, settling gracefully through 1.48s!)
	var cr_t1 := [[0.00, 0.0, "lin"], [0.70, -0.38, "out"], [0.90, 0.24, "inout"], [1.14, 0.08, "inout"], [1.34, -0.04, "inout"], [dur, 0.0]]
	var cr_t2 := [[0.00, 0.0, "lin"], [0.70, 0.45, "out"], [0.90, 1.32, "inout"], [1.14, 0.34, "inout"], [1.34, -0.08, "inout"], [dur, 0.0]]
	var cr_h := [[0.00, 0.0, "lin"], [0.70, 0.18, "out"], [0.90, 0.28, "inout"], [1.14, 0.10, "inout"], [1.34, -0.04, "inout"], [dur, 0.0]]
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", _bake(cr_t1, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", _bake(cr_t2, dur, 0.03, 0.03))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R/ClawHandR") + ":rotation", _bake(cr_h, dur, 0.03, 0.055))

	var cl_t1 := [[0.00, 0.0, "lin"], [0.70, -0.28, "out"], [0.90, -0.76, "inout"], [1.14, -0.24, "inout"], [1.34, 0.05, "inout"], [dur, 0.0]]
	var cl_t2 := [[0.00, 0.0, "lin"], [0.70, 0.28, "out"], [0.90, 1.28, "inout"], [1.14, 0.34, "inout"], [1.34, -0.08, "inout"], [dur, 0.0]]
	var cl_h := [[0.00, 0.0, "lin"], [0.70, 0.10, "out"], [0.90, 0.30, "inout"], [1.14, 0.10, "inout"], [1.34, -0.04, "inout"], [dur, 0.0]]
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", _bake(cl_t1, dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", _bake(cl_t2, dur, 0.03, 0.03))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L/ClawHandL") + ":rotation", _bake(cl_h, dur, 0.03, 0.055))

	var halo_rest: Vector2 = _rest_pos.get(_bp("Hip/Spine/Chest/HaloFloat"), Vector2(-30, -460))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", _bake([
		[0.00, halo_rest, "lin"], [0.70, halo_rest + Vector2(0, 20), "out"],
		[0.92, halo_rest + Vector2(0, -32), "inout"], [1.14, halo_rest + Vector2(0, 10), "inout"],
		[1.32, halo_rest + Vector2(0, -4), "inout"], [dur, halo_rest]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":scale", _bake([
		[0.00, Vector2(0.15, 0.15), "lin"], [0.70, Vector2(0.48, 0.48), "out"],
		[0.92, Vector2(1.52, 1.52), "inout"], [1.14, Vector2(1.06, 1.06), "inout"],
		[1.30, Vector2(0.96, 0.96), "inout"], [dur, Vector2.ONE]
	], dur))

	var dh_lag := [[0.00, 0.0, "lin"], [0.72, 0.24, "out"], [0.94, -0.34, "inout"], [1.16, 0.16, "inout"], [1.34, -0.05, "inout"], [dur, 0.0]]
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _bake(dh_lag, dur, 0.03, 0.025))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _bake(dh_lag, dur, 0.03, 0.055))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBackR1") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.72, -0.22, "out"], [0.94, 0.30, "inout"], [1.16, -0.14, "inout"], [1.34, 0.04, "inout"], [dur, 0.0]
	], dur, 0.03, 0.025))

	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color(0.1, 0.08, 0.25, 0.0), "lin"], [0.68, Color(0.1, 0.08, 0.25, 0.0), "out"],
		[0.74, Color(1.38, 1.24, 1.56, 1.0), "inout"], [0.96, Color.WHITE, "lin"], [dur, Color.WHITE]
	], dur))
	_k(a, "AmbientVFX:modulate", _bake([
		[0.00, Color(1, 1, 1, 0), "lin"], [0.71, Color(1, 1, 1, 0), "inout"], [0.88, Color(1.35, 1.35, 1.55, 1.0), "inout"], [1.12, Color.WHITE, "lin"], [dur, Color.WHITE]
	], dur))
	return a


func _build_dark_to_pink() -> Animation:
	## 1.42s (`Dark -> Pink`): Soft plie exhale -> giant claws uncoil skyward & fade smoothly as luminous flanking bubbles rise ->
	## smooth arcing backwards dive touching reflected Pink's red glove at `0.50s`!
	var dur := DUR_D2P
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_dark_neutral_resets(a, dur)

	_k(a, "VisualLayers/eyes_closed:visible", [[0.0, false], [0.05, true]], Animation.INTERPOLATION_LINEAR, true)
	# Swap cleanly at `0.10s` while articulated knees/arms are near 0.0°!
	_k(a, "VisualLayers/legs_base:visible", [[0.0, true], [0.10, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallLegs:visible", [[0.0, false], [0.10, true], [0.68, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/arm_r:visible", [[0.0, true], [0.10, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers/DieFallArmR:visible", [[0.0, false], [0.10, true], [0.68, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "VisualLayers:visible", [[0.0, true], [0.67, false], [dur, false]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, true], [0.46, false], [dur, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2.ZERO, "inout"],
		[0.18, Vector2(-8, 16), "inout"],
		[0.34, Vector2(-28, 155), "in"],
		[0.50, Vector2(-24, 510), "in"],
		[0.65, Vector2(-8, 1080), "lin"],
		[dur, Vector2(-8, 1080)],
	], dur))
	_k(a, "Skeleton2D/Root:rotation", _bake([
		[0.00, 0.0, "inout"], [0.18, -0.07, "inout"], [0.36, -0.28, "inout"],
		[0.52, -0.46, "inout"], [0.66, -0.54, "lin"], [dur, -0.54]
	], dur))
	_k(a, _bp("Hip/Spine") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.18, -0.05, "inout"], [0.40, -0.15, "inout"], [0.64, -0.20, "lin"], [dur, -0.20]
	], dur))
	_k(a, _bp("Hip/Spine/Chest") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.18, -0.06, "inout"], [0.42, -0.17, "inout"], [0.64, -0.22, "lin"], [dur, -0.22]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.16, 0.09, "inout"], [0.38, -0.12, "inout"], [0.62, -0.22, "lin"], [dur, -0.22]
	], dur, 0.03, 0.025))

	_k(a, _bp("Hip/DieThighR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, -0.05, "inout"], [0.22, -0.32, "inout"], [0.44, -0.38, "inout"], [0.64, -0.12, "lin"], [dur, -0.12]
	], dur))
	_k(a, _bp("Hip/DieThighR/DieCalfR") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, 0.08, "inout"], [0.22, 0.56, "inout"], [0.44, 0.64, "inout"], [0.64, 0.16, "lin"], [dur, 0.16]
	], dur))
	_k(a, _bp("Hip/DieThighL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, -0.04, "inout"], [0.22, -0.26, "inout"], [0.44, -0.30, "inout"], [0.64, -0.10, "lin"], [dur, -0.10]
	], dur))
	_k(a, _bp("Hip/DieThighL/DieCalfL") + ":rotation", _bake([
		[0.00, 0.0, "lin"], [0.10, 0.06, "inout"], [0.22, 0.46, "inout"], [0.44, 0.52, "inout"], [0.64, 0.14, "lin"], [dur, 0.14]
	], dur))

	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.18, -0.28, "inout"], [0.48, -1.95, "inout"], [0.64, -2.35, "lin"], [dur, -2.35]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.18, -0.36, "inout"], [0.48, -1.62, "inout"], [0.64, -2.12, "lin"], [dur, -2.12]
	], dur))

	# Giant claws uncoil smoothly upward & fade cleanly into rainbow mist (`0.04..0.28s`)!
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.14, -0.32, "inout"], [0.34, -0.68, "lin"], [dur, -0.68]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.14, -0.45, "inout"], [0.34, -0.98, "lin"], [dur, -0.98]
	], dur))
	var claw_fade := _bake([
		[0.00, Color.WHITE, "inout"], [0.12, Color(1.30, 1.12, 1.52, 0.86), "out"],
		[0.30, Color(1.45, 1.18, 1.65, 0.0), "lin"], [dur, Color(1, 1, 1, 0)]
	], dur)
	_k(a, "VisualLayers/dark_claw_r:modulate", claw_fade)
	_k(a, "VisualLayers/dark_claw_l:modulate", claw_fade)

	var halo_rest: Vector2 = _rest_pos.get(_bp("Hip/Spine/Chest/HaloFloat"), Vector2(-30, -460))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":position", _bake([
		[0.00, halo_rest, "inout"], [0.18, halo_rest + Vector2(0, 18), "inout"],
		[0.44, halo_rest + Vector2(58, 145), "lin"], [dur, halo_rest]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/HaloFloat") + ":scale", _bake([
		[0.00, Vector2.ONE, "inout"], [0.22, Vector2(0.75, 0.75), "in"], [0.42, Vector2(0.08, 0.08), "lin"], [dur, Vector2.ONE]
	], dur))
	_k(a, "VisualLayers/halo:modulate", _bake([
		[0.00, Color.WHITE, "inout"], [0.22, Color(1.0, 0.85, 1.2, 0.6), "in"], [0.40, Color(1, 0.9, 1.2, 0.0), "lin"], [dur, Color.WHITE]
	], dur))

	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.20, 0.14, "inout"], [0.48, 0.65, "inout"], [0.65, 0.88, "lin"], [dur, 0.88]
	], dur, 0.03, 0.025))
	_k(a, _bp("Hip/Spine/Chest/Neck/Head/HairBack1/HairBack2") + ":rotation", _bake([
		[0.00, 0.0, "inout"], [0.20, 0.18, "inout"], [0.48, 0.72, "inout"], [0.65, 0.92, "lin"], [dur, 0.92]
	], dur, 0.03, 0.05))
	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color.WHITE, "lin"], [0.36, Color(1.08, 0.98, 1.25, 0.96), "inout"],
		[0.54, Color(1.28, 1.18, 1.42, 0.72), "in"], [0.66, Color(1, 1, 1, 0.0), "lin"], [dur, Color(1, 1, 1, 0)]
	], dur))
	_k(a, "AmbientVFX:modulate", _bake([
		[0.00, Color.WHITE, "inout"], [0.24, Color(1, 0.9, 1.2, 0.5), "in"], [0.44, Color(1, 0.9, 1.2, 0.0), "lin"], [dur, Color.WHITE]
	], dur))
	return a


func _build_dark_reflect() -> Animation:
	## 1.48s (`Pink -> Dark`): Dark reflection awakens violet glowing eyes beneath waterline
	## & rakes both reflected giant claws upward right beneath Pink's ankles!
	var dur := DUR_P2D
	var a := Animation.new()
	a.length = dur
	a.loop_mode = Animation.LOOP_NONE
	_dark_neutral_resets(a, dur)
	_k(a, "VisualLayers/eyes_focus:visible", [[0.0, true]], Animation.INTERPOLATION_LINEAR, true)
	_k(a, "AmbientVFX:visible", [[0.0, false]], Animation.INTERPOLATION_LINEAR, true)

	_k(a, "VisualLayers:modulate", _bake([
		[0.00, Color(0.65, 0.45, 1.25, 0.0), "out"],
		[0.10, Color(1.18, 0.88, 1.78, 0.94), "inout"],
		[0.26, Color(1.48, 1.12, 1.98, 1.0), "in"],
		[0.40, Color(0.95, 0.65, 1.55, 0.0), "lin"],
		[dur, Color(0.5, 0.3, 1.0, 0.0)],
	], dur))

	_k(a, "Skeleton2D/Root:position", _bake([
		[0.00, Vector2(0, 390), "out"], [0.18, Vector2(0, 480), "inout"],
		[0.32, Vector2(0, 525), "in"], [0.44, Vector2(0, 390), "lin"], [dur, Vector2(0, 390)]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R") + ":rotation", _bake([
		[0.00, -0.25, "out"], [0.24, 0.45, "inout"], [0.40, 0.56, "lin"], [dur, -0.25]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1R/ClawTail2R") + ":rotation", _bake([
		[0.00, 0.60, "out"], [0.24, 1.52, "inout"], [0.40, 1.65, "lin"], [dur, 0.60]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L") + ":rotation", _bake([
		[0.00, -0.50, "out"], [0.24, -1.12, "inout"], [0.40, -1.25, "lin"], [dur, -0.50]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ClawTail1L/ClawTail2L") + ":rotation", _bake([
		[0.00, 0.40, "out"], [0.24, 1.28, "inout"], [0.40, 1.45, "lin"], [dur, 0.40]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderR/ArmR") + ":rotation", _bake([
		[0.00, -0.4, "out"], [0.24, -2.15, "inout"], [dur, -0.4]
	], dur))
	_k(a, _bp("Hip/Spine/Chest/ShoulderL/ArmL") + ":rotation", _bake([
		[0.00, -0.2, "out"], [0.24, -1.45, "inout"], [dur, -0.2]
	], dur))
	return a
