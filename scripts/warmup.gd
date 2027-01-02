extends Node
## Takes the one-off costs of "the first time" off the critical path.
##
## The first use of a hero, a kit, an effect or an ultimate used to stall the game while its
## scripts were compiled, its shaders loaded and its model file parsed (85 to 250 ms for a
## change of hero, also when ANOTHER player changed). This node does that work ahead of
## time, a little every frame, starting behind the home screen:
##   1. every script and shader under DIRS is loaded on a background thread and kept (so it
##      is never compiled twice)
##   2. each hero model is parsed once into the cache in scripts/characters/figure.gd
##   3. every look script with a `static func warm_up()` gets it called (shared meshes,
##      noise textures and materials that are otherwise built on the first cast)
##   4. every spatial shader is put on a hidden quad for a moment, so the renderer builds
##      its pipelines now instead of when the first effect that uses it appears
## Main adds one of these on every scene load; after the first it has nothing to do.
## It only holds Resources (never nodes), so nothing outlives the scene tree.

const Figure = preload("res://scripts/characters/figure.gd")
const DIRS := ["res://scripts/characters", "res://scripts/elements", "res://scripts/looks",
	"res://scripts/ultimates", "res://scripts/weapons", "res://scripts/skins"]
const SHADERS_PER_FRAME := 4
static var _keep := {}      # path -> Script or Shader
static var _done := false

var _queue := PackedStringArray()
var _shader_paths := PackedStringArray()
var _models := PackedStringArray()
var _looks: Array[Script] = []
var _shaders: Array[Shader] = []
var _quad := QuadMesh.new()
var _thread: Thread
var _lock := Mutex.new()
var _loaded := []            # [path, Resource] pairs the thread has finished, for the main thread to take
var _stop := false
var _settle := 3             # frames the hidden quads stay before this node frees itself


## True once everything is warm (test tools wait for this before timing a first use).
static func is_done() -> bool:
	return _done


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _done:
		queue_free()
		return
	var dirs := DIRS.duplicate()
	while not dirs.is_empty():
		var d: String = dirs.pop_back()
		for f in ResourceLoader.list_directory(d):
			if f.ends_with("/"):
				dirs.append(d.path_join(f.trim_suffix("/")))
			elif _keep.has(d.path_join(f)):
				pass
			elif f.ends_with(".gdshader"):
				_shader_paths.append(d.path_join(f))
			elif f.ends_with(".gd"):
				_queue.append(d.path_join(f))


func _process(_delta: float) -> void:
	# Shaders first, on the main thread, and kept: a shader loaded on the background thread
	# (directly, or preloaded by a script there) needs the renderer, and if the game quits at
	# that moment _exit_tree would wait on the thread forever. Once they are cached here the
	# thread only ever gets cache hits for them.
	if not _shader_paths.is_empty():
		for i in mini(SHADERS_PER_FRAME, _shader_paths.size()):
			var sp := _shader_paths[-1]
			_shader_paths.remove_at(_shader_paths.size() - 1)
			_took(sp, load(sp))
		return
	if _thread == null and not _queue.is_empty():
		_thread = Thread.new()
		_thread.start(_load_all.bind(_queue))
		_queue = PackedStringArray()
	if _thread != null:
		_lock.lock()
		var got := _loaded
		_loaded = []
		_lock.unlock()
		for pair in got:
			_took(pair[0], pair[1])
		if _thread.is_alive():
			return
		if not _loaded.is_empty():
			return      # the last few arrived between the two checks: next frame
		_thread.wait_to_finish()
		_thread = null
	if not _models.is_empty():
		var model := _models[-1]
		_models.remove_at(_models.size() - 1)
		var scene := Figure.load_glb(model)
		if scene != null:
			scene.free()
		return
	if not _looks.is_empty():
		_looks.pop_back().call("warm_up")
		return
	if not _shaders.is_empty():
		for i in mini(SHADERS_PER_FRAME, _shaders.size()):
			var mat := ShaderMaterial.new()
			mat.shader = _shaders.pop_back()
			var mi := MeshInstance3D.new()
			mi.mesh = _quad
			mi.material_override = mat
			mi.visible = false
			add_child(mi)
		return
	if _settle > 0:
		_settle -= 1
		return
	_done = true
	queue_free()


## Background thread. load() compiles a script (20 to 80 ms each for the big ones) without
## holding up a frame; the main thread simply waits if it needs the same file right now.
func _load_all(paths: PackedStringArray) -> void:
	for path in paths:
		if _stop:
			return
		var res: Resource = load(path)
		_lock.lock()
		_loaded.append([path, res])
		_lock.unlock()


func _exit_tree() -> void:
	if _thread != null:
		_stop = true
		_thread.wait_to_finish()
		_thread = null


func _took(path: String, res: Resource) -> void:
	if res == null:
		return
	_keep[path] = res
	if res is Shader and res.get_mode() == Shader.MODE_SPATIAL:
		_shaders.append(res)
	if not res is Script:
		return
	if path.begins_with("res://scripts/characters/"):
		var glb = res.get_script_constant_map().get("GLB")
		if glb is String:
			_models.append(glb)
	elif path.begins_with("res://scripts/skins/") and path.get_base_dir() != "res://scripts/skins" and path.ends_with("/skin.gd"):
		var body: String = res.new().glb      # a legendary or mythic skin's own model (80 ms the first time)
		if body != "":
			_models.append(body)
	elif path.begins_with("res://scripts/looks/"):
		for m in res.get_script_method_list():
			if m["name"] == "warm_up" and m["flags"] & METHOD_FLAG_STATIC and m["args"].is_empty():
				_looks.append(res)
