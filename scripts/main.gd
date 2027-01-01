extends Node3D
## Builds the whole test arena in code: sky, light, grey-box geometry, player, HUD.

const PlayerScript = preload("res://scripts/player.gd")
const HudScript = preload("res://scripts/hud.gd")

var player
var grid_tex: ImageTexture
var world   # res://scripts/world/world.gd instance, if it exists
var mode    # res://scripts/modes/time_trial.gd instance, if it exists
var dev := false
var net     # res://scripts/net/net.gd: multiplayer (hosting, joining, remote players, shared builds)


func _enter_tree() -> void:
	_setup_input()


func _ready() -> void:
	var run_script := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--run="):
			run_script = a.substr(6)
		if a.begins_with("--run=") or a == "--selftest" or a == "--playtest":
			dev = true

	# Warm-up hook (performance pass): compiles every hero, kit and effect script and parses
	# the hero models in the background, so a first use does not stall a frame. Starts behind
	# the home screen. Guarded: without that file nothing changes.
	if ResourceLoader.exists("res://scripts/warmup.gd"):
		add_child(load("res://scripts/warmup.gd").new())

	# Home screen hook (front-end agent): scripts/ui/home/boot.gd opens the home screen
	# INSTEAD of the game on a normal launch; Play reloads this scene into the game. Never
	# for automated runs or direct-launch flags (see that file). Guarded: without it nothing changes.
	var home_boot = load("res://scripts/ui/home/boot.gd") if ResourceLoader.exists("res://scripts/ui/home/boot.gd") else null
	if home_boot != null and home_boot.open_home(self, run_script):
		return

	# Tutorial hook: the element to teach in this game, or "" for a normal one (scripts/tutorial/).
	var teach := ""
	if ResourceLoader.exists("res://scripts/tutorial/launch.gd"):
		teach = load("res://scripts/tutorial/launch.gd").take()

	# The map: a Node3D script that builds sky, light and all level geometry in _ready().
	# Optional: func spawn_point() -> Vector3.
	var world_path := "res://scripts/world/world.gd"
	# Map selection hook (maps agent): scripts/world/maps.gd is the registry. It picks the map
	# from Maps.select(id) or `-- --map=<id>` (default Sunwash Basin) and, as a node, lets M
	# cycle maps by reloading the scene. Guarded: without that file nothing changes.
	var maps_path := "res://scripts/world/maps.gd"
	if ResourceLoader.exists(maps_path):
		var maps_script = load(maps_path)
		world_path = maps_script.world_path()
		var map_switch = maps_script.new()
		map_switch.name = "Maps"
		map_switch.set("main", self)
		add_child(map_switch)
	if ResourceLoader.exists(world_path) and not "--greybox" in OS.get_cmdline_user_args():
		world = load(world_path).new()
		world.name = "World"
		add_child(world)
	else:
		_build_environment()
		_build_arena()
	var structures := Node3D.new()
	structures.name = "Structures"
	add_child(structures)

	player = PlayerScript.new()
	player.name = "Player"
	player.structures_root = structures
	player.position = Vector3(0, 2, 0)
	if world and world.has_method("spawn_point"):
		player.position = world.spawn_point()
	player.dev_mode = dev
	add_child(player)

	# Screen-space look (outlines etc).
	var style_path := "res://scripts/style/style.gd"
	if ResourceLoader.exists(style_path):
		load(style_path).setup(self)

	var hud = HudScript.new()
	hud.player = player
	add_child(hud)

	# Game mode. A Node script with `player` and `world` properties.
	var mode_path := "res://scripts/modes/time_trial.gd"
	if ResourceLoader.exists(mode_path) and teach == "" and not "--nomode" in OS.get_cmdline_user_args():
		mode = load(mode_path).new()
		mode.set("player", player)
		mode.set("world", world)
		add_child(mode)

	# Multiplayer. Stays out of the way (and changes nothing) until a game is hosted or joined.
	var net_path := "res://scripts/net/net.gd"
	if ResourceLoader.exists(net_path):
		net = load(net_path).new()
		net.name = "Net"
		net.main = self
		add_child(net)

	# Sound hook (audio agent): one node that makes every sound in the game. It only watches
	# the player, built pieces, the game mode and the menus. Guarded: without that file
	# nothing changes.
	var audio_path := "res://scripts/audio/audio.gd"
	if ResourceLoader.exists(audio_path):
		var audio = load(audio_path).new()
		audio.name = "Audio"
		audio.main = self
		add_child(audio)

	# Home screen hook, second half: the game is built. Applies the player's settings, key
	# bindings, chosen hero and skin, and adds the Esc pause menu (skins only in automated runs).
	if home_boot != null:
		home_boot.game_ready(self)

	if teach != "":
		var tutorial = load("res://scripts/tutorial/tutorial.gd").new()
		tutorial.name = "Tutorial"
		tutorial.main = self
		tutorial.element = teach
		add_child(tutorial)

	# Dev: -- --run=res://tools/my_script.gd  runs a capture / test script (see scripts/dev/capture.gd).
	if run_script != "":
		var n = load(run_script).new()
		n.set("main", self)
		add_child(n)

	if "--selftest" in OS.get_cmdline_user_args():
		_selftest()
	if "--playtest" in OS.get_cmdline_user_args():
		add_child(load("res://scripts/playtest.gd").new())


# ---------------------------------------------------------------- input

static var _input_ready := false


func _setup_input() -> void:
	# Defaults go in once per launch: a map reload must not stack duplicate
	# events or put a default key back after the player rebound it.
	if _input_ready:
		return
	_input_ready = true
	_key("move_forward", KEY_W)
	_key("move_back", KEY_S)
	_key("move_left", KEY_A)
	_key("move_right", KEY_D)
	_key("jump", KEY_SPACE)
	_key("slide", KEY_CTRL)
	_key("slide", KEY_C)
	_mouse("ability_1", MOUSE_BUTTON_LEFT)
	_mouse("ability_2", MOUSE_BUTTON_RIGHT)
	_key("ability_3", KEY_Q)
	_key("ability_3", KEY_SHIFT)
	_key("ability_4", KEY_E)
	_key("el_1", KEY_1)
	_key("el_2", KEY_2)
	_key("el_3", KEY_3)
	_key("el_4", KEY_4)
	_key("el_5", KEY_5)
	_key("toggle_energy", KEY_F)
	_key("respawn", KEY_R)
	_key("clear_builds", KEY_T)


func _key(action: String, keycode: Key) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventKey.new()
	ev.physical_keycode = keycode
	InputMap.action_add_event(action, ev)


func _mouse(action: String, button: MouseButton) -> void:
	if not InputMap.has_action(action):
		InputMap.add_action(action)
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	InputMap.action_add_event(action, ev)


# ---------------------------------------------------------------- world

func _build_environment() -> void:
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.25, 0.45, 0.8)
	sky_mat.sky_horizon_color = Color(0.75, 0.82, 0.9)
	sky_mat.ground_bottom_color = Color(0.3, 0.32, 0.36)
	sky_mat.ground_horizon_color = Color(0.75, 0.82, 0.9)
	var sky := Sky.new()
	sky.sky_material = sky_mat
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -35, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 160.0
	add_child(sun)

	# Grid texture so speed and distance are easy to read on grey boxes.
	var img := Image.create(64, 64, false, Image.FORMAT_RGB8)
	img.fill(Color(0.92, 0.92, 0.92))
	for i in 64:
		for t in 2:
			img.set_pixel(i, t, Color(0.55, 0.55, 0.55))
			img.set_pixel(t, i, Color(0.55, 0.55, 0.55))
	img.generate_mipmaps()
	grid_tex = ImageTexture.create_from_image(img)


func _box(pos: Vector3, size: Vector3, rot_deg := Vector3.ZERO, color := Color(0.8, 0.8, 0.82)) -> StaticBody3D:
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	var mi := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	mi.mesh = mesh
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.albedo_texture = grid_tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3(0.25, 0.25, 0.25)
	mi.material_override = m
	body.add_child(mi)
	body.position = pos
	body.rotation_degrees = rot_deg
	add_child(body)
	return body


func _build_arena() -> void:
	var grey := Color(0.78, 0.8, 0.83)
	var dark := Color(0.5, 0.53, 0.6)
	var warm := Color(0.85, 0.75, 0.62)

	_box(Vector3(0, -0.5, 0), Vector3(300, 1, 300), Vector3.ZERO, grey)

	# Launch ramps straight ahead of spawn.
	_box(Vector3(0, 2.2, -24), Vector3(8, 0.6, 14), Vector3(20, 0, 0), warm)
	_box(Vector3(14, 3.4, -30), Vector3(8, 0.6, 16), Vector3(28, 0, 0), warm)
	# A long downhill to build slide / skate speed.
	_box(Vector3(55, 5.0, 60), Vector3(22, 1, 44), Vector3(-14, 0, 0), warm)

	# Tall towers: swing points for water, targets for wall pillars.
	var towers := [
		[30, -30, 30], [-35, -25, 36], [42, 22, 24], [-30, 42, 40],
		[0, -70, 46], [65, -62, 32], [-75, -10, 30], [-70, -70, 50],
		[80, 10, 38], [10, 75, 34],
	]
	for t in towers:
		_box(Vector3(t[0], t[2] * 0.5, t[1]), Vector3(6, t[2], 6), Vector3.ZERO, dark)

	# High beams between towers (overhangs to swing under).
	_box(Vector3(15, 31, -50), Vector3(46, 1.5, 3), Vector3(0, 53, 0), dark)
	_box(Vector3(-32, 37, 8), Vector3(3, 1.5, 62), Vector3(0, -4, 0), dark)
	_box(Vector3(47, 33, -46), Vector3(3, 1.5, 44), Vector3(0, -48, 0), dark)

	# Rising spiral of floating platforms.
	for i in 10:
		var a := i * TAU / 10.0
		_box(Vector3(cos(a) * 48, 6 + i * 2.6, sin(a) * 48), Vector3(7, 1, 7), Vector3.ZERO, grey)

	# A canyon: two tall parallel walls.
	_box(Vector3(-58, 9, 50), Vector3(2, 18, 60), Vector3.ZERO, dark)
	_box(Vector3(-72, 9, 50), Vector3(2, 18, 60), Vector3.ZERO, dark)

	# Low cover / obstacle blocks near spawn.
	_box(Vector3(-12, 1.5, -10), Vector3(4, 3, 4), Vector3.ZERO, grey)
	_box(Vector3(-20, 3, -18), Vector3(5, 6, 5), Vector3.ZERO, grey)
	_box(Vector3(-28, 5, -8), Vector3(5, 10, 5), Vector3.ZERO, grey)
	_box(Vector3(12, 1, 12), Vector3(10, 2, 3), Vector3.ZERO, grey)


# ---------------------------------------------------------------- self test

func _wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _tap(action: String, hold: float) -> void:
	Input.action_press(action)
	await _wait(hold)
	Input.action_release(action)
	await _wait(0.15)


func _reset_for_test() -> void:
	for c in player.structures_root.get_children():
		c.queue_free()
	player.respawn()
	player.yaw = 0.0
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _selftest() -> void:
	var shot := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--shot="):
			shot = a.substr(7)
	await _wait(0.5)
	for el_name in ["earth", "ice", "air", "fire", "water"]:
		_reset_for_test()
		player.set_element(el_name)
		player.infinite_energy = true
		player.pitch = -0.45
		await _wait(0.3)
		for act in ["ability_1", "ability_2", "ability_3"]:
			await _tap(act, 0.5)
			print("  ", el_name, " ", act, " pos=", player.global_position, " vel=", player.velocity)
		await _tap("jump", 0.1)
		await _tap("jump", 0.1)
		player.pitch = 0.5
		Input.action_press("move_forward")
		await _tap("ability_1", 0.6)
		await _tap("ability_3", 0.3)
		await _tap("ability_2", 0.5)
		await _tap("slide", 0.4)
		Input.action_release("move_forward")
		await _wait(0.8)
		print("SELFTEST ", el_name, " pos=", player.global_position, " vel=", player.velocity,
			" builds=", player.structures_root.get_child_count())
	if shot != "":
		_reset_for_test()
		player.set_element("ice")
		player.pitch = -0.25
		Input.action_press("ability_1")
		await _wait(1.2)
		Input.action_release("ability_1")
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(shot)
	print("SELFTEST DONE")
	get_tree().quit()
