extends Node
## Pictures the match HUD takes by itself, from the real models, so they never go out of date: every
## hero's head and shoulders (in the skin they wear) and the four guns from the side.
##
##     face(el, skin_index, parts) -> Texture2D or null      null until it is taken (a few frames); ask again
##     gun(id) -> Texture2D or null                          looks to the right, in flat tones of paper
##
## One picture is taken at a time, in a small viewport with a world of its own that is thrown away
## afterwards: nothing here costs anything while playing. Kept for the whole run of the game.

const Skins = preload("res://scripts/skins/skins.gd")
const Stage = preload("res://scripts/ui/home/stage.gd")
const VIEW := "res://scripts/looks/weapons/weapon_view.gd"
const FACE := Vector2i(512, 512)
const GUN := Vector2i(1024, 400)
## m from the top of the figure to the middle of the picture, and how many m the picture shows.
const FRAME := {"earth": [0.30, 0.92], "ice": [0.30, 0.86], "air": [0.30, 0.86], "fire": [0.30, 0.86], "water": [0.30, 0.86]}
## How light each of a gun's materials is drawn: [word in its name, grey].
const TONES := [["gunmetal", 0.62], ["steel", 1.0], ["polymer", 0.48], ["grip", 0.42], ["brass", 0.92], ["bone", 0.95],
	["frame", 0.66], ["dark", 0.30], ["lens", 0.35], ["glass", 0.88]]

static var _done := {}             # key -> Texture2D

static var _tries := {}

var _wanted: Array = []
var _busy := false
var _headless := DisplayServer.get_name() == "headless"


func face(el: String, skin: int, parts: int) -> Texture2D:
	return _ask(["face", el, skin, parts])


func gun(id: String) -> Texture2D:
	return _ask(["gun", id])


func _ask(key: Array) -> Texture2D:
	if _done.has(key):
		return _done[key]
	if not key in _wanted and not _headless:
		_wanted.append(key)
	return null


func _process(_d: float) -> void:
	if _busy or _wanted.is_empty():
		return
	_busy = true
	var key: Array = _wanted[0]
	await _take(key)
	_wanted.erase(key)
	_busy = false


func _take(key: Array) -> void:
	var view := SubViewport.new()
	view.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF      # or the camera is still on its way from 0,0,0
	view.size = FACE if key[0] == "face" else GUN
	view.own_world_3d = true
	view.transparent_bg = true
	view.msaa_3d = Viewport.MSAA_4X
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(view)
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.near = 0.02
	cam.far = 12.0
	view.add_child(cam)
	if key[0] == "face":
		await _pose(view, cam, key[1], key[2], key[3])
	else:
		_lay(view, cam, key[1])
	cam.make_current()
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	for i in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var img := view.get_texture().get_image()
	view.queue_free()
	var bare := img == null or img.is_empty() or img.get_used_rect().get_area() < img.get_width() * img.get_height() * 0.1
	if bare:                       # nothing in it: again, and after a few times without (the element's mark is shown)
		_tries[key] = _tries.get(key, 0) + 1
		if _tries[key] >= 4:
			_done[key] = null
		return
	img.convert(Image.FORMAT_RGBA8)
	img.fix_alpha_edges()
	img.generate_mipmaps()
	_done[key] = ImageTexture.create_from_image(img)


func _pose(view: SubViewport, cam: Camera3D, el: String, skin: int, parts: int) -> void:
	var sun := DirectionalLight3D.new()
	sun.rotation = Vector3(-0.75, PI + 0.75, 0)
	sun.light_energy = 1.1
	view.add_child(sun)
	var stand := Node3D.new()
	stand.position = Vector3(0, 0.9, 0)
	view.add_child(stand)
	var path := "res://scripts/characters/%s_character.gd" % el
	if not ResourceLoader.exists(path):
		return
	var hero: Node3D = load(path).new()
	stand.add_child(hero)
	hero.setup(stand)
	Skins.apply(hero, el, Skins.id_at(el, skin), parts)
	var st: Dictionary = Stage.IDLE.duplicate()
	st["element"] = el
	for i in 40:
		hero.animate(0.03, st)
		if i % 20 == 19:
			await get_tree().process_frame
	var top := 1.75
	var skel: Skeleton3D = hero.get("skel")
	if skel != null and skel.find_bone("head") >= 0:
		top = (skel.global_transform * skel.get_bone_global_pose(skel.find_bone("head"))).origin.y + 0.26
	var f: Array = FRAME.get(el, [0.3, 0.9])
	cam.size = f[1]
	var mid := Vector3(0, top - float(f[0]), 0)
	cam.position = mid + Vector3(0.55, 0.12, -1.0).normalized() * 4.0      # a hero looks along -z
	cam.look_at(mid, Vector3.UP)


func _lay(view: SubViewport, cam: Camera3D, id: String) -> void:
	if not ResourceLoader.exists(VIEW):
		return
	var model: Node3D = load(VIEW).make(id, Color.WHITE)
	view.add_child(model)
	var box := AABB()
	var first := true
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.mesh == null or String(mi.name).ends_with("Hull") or String(mi.name).to_lower().contains("shell"):
			mi.visible = false
			continue
		mi.material_override = null
		for i in mi.mesh.get_surface_count():
			var src := mi.mesh.surface_get_material(i)
			var nm := src.resource_name.to_lower() if src != null else ""
			var tone := 0.7
			for row in TONES:
				if nm.contains(row[0]):
					tone = row[1]
					break
			var flat := StandardMaterial3D.new()
			flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			flat.albedo_color = Color(tone, tone, tone)
			flat.cull_mode = BaseMaterial3D.CULL_DISABLED
			mi.set_surface_override_material(i, flat)
		var b := mi.global_transform * mi.get_aabb()
		box = b if first else box.merge(b)
		first = false
	model.process_mode = Node.PROCESS_MODE_DISABLED
	cam.size = maxf(box.size.y, box.size.z * GUN.y / GUN.x) * 1.04
	cam.position = box.get_center() + Vector3.RIGHT * 4.0
	cam.look_at(box.get_center(), Vector3.UP)
