extends "res://tools/visual_audit.gd"
## Checks the first-person view: the switch (key, controller, setting, map change), that the ability ray
## is the crosshair in both views for every hero, that the eye stays out of walls, and that the own
## figure is hidden from this camera only. Prints OK / FAIL lines.
##   godot --path . -- --run=res://tools/first_person_check.gd --settings=user://first_person_test.cfg --nopickups --va-out=<folder>
## (the settings file is emptied at the end)

const Settings = preload("res://scripts/ui/settings/settings.gd")
static var turn := 0
var bad := 0


func check(what: String, good: bool, note = "") -> void:
	bad += int(not good)
	print("OK   " if good else "FAIL ", what, "   ", note)


func pad(b: int) -> void:
	for down in [true, false]:
		var e := InputEventJoypadButton.new()
		e.button_index = b as JoyButton
		e.pressed = down
		Input.parse_input_event(e)
		await wait(0.1)


## Largest angle (degrees) between what the crosshair covers and where the ability ray goes, moving hard.
func ray_error() -> float:
	var p = player()
	var worst := 0.0
	var size := get_viewport().get_visible_rect().size
	for i in 40:
		Input.action_press("move_right" if i % 20 < 10 else "move_left")
		if i == 5:
			Input.action_press("jump")
		await get_tree().process_frame
		var d: Vector3 = p.cam.project_ray_normal(size * 0.5)
		worst = maxf(worst, rad_to_deg(d.angle_to(p.cam_forward())))
		var hit: Dictionary = p.aim_ray(80.0)
		if not hit.is_empty():
			var s: Vector2 = p.cam.unproject_position(hit.position)
			worst = maxf(worst, s.distance_to(size * 0.5) / size.y * p.cam.fov)
	release_all()
	return worst


func run() -> void:
	out = arg("--va-out=", out)
	DirAccess.make_dir_recursive_absolute(out)
	await wait(1.5)
	var p = player()
	if turn == 1:
		check("the view survives a scene reload", p.view.on)
		Settings.put("view", "third")
		Settings.apply_player(p)
		check("setting back to third person", not p.view.on and p.cam.cull_mask == 0xFFFFF and absf(p.arm.spring_length - p.cam_arm) < 0.01)
		DirAccess.remove_absolute(ProjectSettings.globalize_path(arg("--settings=", "user://none")))
		print("FIRST PERSON CHECK failed: ", bad)
		finish()
		return
	check("starts in third person", not p.view.on and absf(p.arm.spring_length - p.cam_arm) < 0.01)
	site = _find_site()
	for el in ["earth", "ice", "air", "fire", "water"]:
		p.set_element(el)
		for first in [false, true]:
			p.view.set_on(first)
			await begin(0.3, -0.15)
			var e := await ray_error()
			check("%s %s: crosshair = ability ray" % [el, "first" if first else "third"], e < 0.35, "%.3f degrees at worst" % e)
			if first:
				var seen := 0
				for m in p.character.find_children("*", "VisualInstance3D", true, false):
					seen += int(m.visible and (m.layers & p.cam.cull_mask) != 0)
				check("%s: own figure hidden" % el, seen == 0, "%d pieces seen" % seen)
				check("%s: arms built" % el, p.view.arms.skel != null and p.view.arms.skel.get_child_count() > 0)
	p.view.set_on(false)
	await key(KEY_F5)
	check("F5 turns it on", p.view.on)
	await key(KEY_F5)
	check("F5 turns it off", not p.view.on)
	await pad(JOY_BUTTON_DPAD_RIGHT)
	check("D-pad right turns it on", p.view.on and Settings.val("view") == "first")
	# run at every wall near the spawn: the eye must never be inside anything
	var inside := 0
	var tries := 0
	var ball := SphereShape3D.new()
	ball.radius = 0.06
	for k in 16:
		await place(p.spawn + Vector3.UP * 0.3, k * TAU / 16.0, 0.0, 0.1)
		Input.action_press("move_forward")
		for i in 130:
			await get_tree().physics_frame
			if i % 9 == 0:
				Input.action_press("jump")
			elif i % 9 == 4:
				Input.action_release("jump")
			var q := PhysicsShapeQueryParameters3D.new()
			q.shape = ball
			q.transform = Transform3D(Basis.IDENTITY, p.cam.global_position)
			q.exclude = [p.get_rid()]
			q.collision_mask = p.collision_mask
			tries += 1
			inside += int(not p.get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty())
		release_all()
	check("eye never inside a wall", inside == 0, "%d of %d ticks" % [inside, tries])
	turn = 1
	get_tree().reload_current_scene()


func begin(yaw: float, pitch: float) -> void:
	await place(site + Vector3(0, 1.0, 6.0), yaw, pitch, 0.5)
