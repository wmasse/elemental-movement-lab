extends Node3D
## The heroes on the home screen: the real in-game character rigs, standing idle.
##
## Each hero is its character script (scripts/characters/<element>_character.gd) built the
## way player.gd builds it (setup(), then animate() every frame with a standing state), so
## what you pick here is exactly what runs in the game. Skins go on through Skins.apply().
##
## Local space: heroes stand on y = 0 and face +Z (towards the home camera). `single` mode
## shows the chosen hero at the origin on a turntable; line-up mode shows all five in a row
## with the chosen one a step forward.

const Style = preload("res://scripts/style/style.gd")
const Skins = preload("res://scripts/skins/skins.gd")
const Hud = preload("res://scripts/hud.gd")
const Roster = preload("res://scripts/ui/home/roster.gd")

const SPACING := 1.45
const IDLE := {
	"velocity": Vector3.ZERO, "on_floor": true, "sliding": false, "surface": "ground", "air_time": 0.0,
	"wish_dir": Vector3.ZERO, "aim": Vector3(0, 0, -1), "energy": 1.0, "mode": "", "since_cast": 99.0,
	"target": Vector3.ZERO,
}

var base := "plinth"          # what the hero stands on: "plinth", "shadow" or "none"
var chosen := "earth"
var lineup := false
var turn := 0.35              # turntable angle of the chosen hero (0 = facing the camera)
var spin := 0.0               # turntable speed, radians per second
var _slots := {}              # element -> {"slot", "turner", "character", "skin"}
var _rescan := 0.0
var _pose_for := 0.0          # s the turntable stands still, facing the camera, for a skin's intro


## Build (once) and return a hero's nodes. A missing or broken character script leaves an
## empty slot rather than stopping the menu.
func _slot(el: String) -> Dictionary:
	if _slots.has(el):
		return _slots[el]
	var slot := Node3D.new()
	slot.name = el
	add_child(slot)
	var turner := Node3D.new()
	slot.add_child(turner)
	var body := Node3D.new()          # stands in for the player body: origin = capsule centre
	body.position = Vector3(0, 0.9, 0)
	turner.add_child(body)
	var character: Node3D = load("res://scripts/characters/%s_character.gd" % el).new()
	body.add_child(character)
	character.setup(body)
	_base(slot, el)
	var e := {"slot": slot, "turner": turner, "character": character, "skin": "default"}
	_slots[el] = e
	return e


func _base(slot: Node3D, el: String) -> void:
	if base == "none":
		return
	var mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	if base == "shadow":
		cyl.top_radius = 0.62
		cyl.bottom_radius = 0.62
		cyl.height = 0.004
		cyl.radial_segments = 40
		mi.mesh = cyl
		mi.material_override = Style.wash_ex(Color(0.17, 0.16, 0.22), {"alpha": 0.16, "shade": 0.0, "variation": 0.0})
		mi.position = Vector3(0, 0.002, 0)
		mi.scale = Vector3(1.0, 1.0, 0.45)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	else:
		# A hexagonal stone plinth in the hero's colour, with a paler top slab.
		cyl.top_radius = 0.95
		cyl.bottom_radius = 0.7
		cyl.height = 0.5
		cyl.radial_segments = 6
		mi.mesh = cyl
		mi.material_override = Style.wash_ex(Hud.EL[el][0].lerp(Hud.INK, 0.25), {"local": true})
		mi.position = Vector3(0, -0.31, 0)
		var top := MeshInstance3D.new()
		var slab := CylinderMesh.new()
		slab.top_radius = 1.02
		slab.bottom_radius = 1.02
		slab.height = 0.06
		slab.radial_segments = 6
		top.mesh = slab
		top.material_override = Style.wash_ex(Hud.PAPER.lerp(Hud.EL[el][0], 0.22), {"local": true})
		top.position = Vector3(0, 0.28, 0)
		mi.add_child(top)
	slot.add_child(mi)


func show_hero(el: String, as_lineup: bool) -> void:
	chosen = el
	lineup = as_lineup
	for i in Roster.ORDER.size():
		var name_i: String = Roster.ORDER[i]
		var on := as_lineup or name_i == el
		if not on and not _slots.has(name_i):
			continue
		var e := _slot(name_i)
		e["slot"].visible = on
		e["slot"].position = Vector3((i - 2) * SPACING, 0, 0.5 if name_i == el else 0.0) if as_lineup else Vector3.ZERO


func set_skin(el: String, id: String, choice := 0) -> void:
	var e := _slot(el)
	e["skin"] = id
	e["choice"] = choice
	if e["character"] != null:
		Skins.apply(e["character"], el, id, choice)


## The skin's intro pose, to the camera (scripts/skins/rig.gd intro()).
func play_intro(el: String, seconds: float) -> void:
	var rig = _slot(el)["character"].get_node_or_null("SkinRig") if _slot(el)["character"] != null else null
	if rig == null:
		return
	turn = 0.3
	_pose_for = seconds
	rig.intro()


func _process(delta: float) -> void:
	_pose_for -= delta
	if _pose_for <= 0.0:
		turn = wrapf(turn + spin * delta, -PI, PI)
	# Characters may add meshes after setup (ribbons, trails): keep them in the skin too.
	_rescan += delta
	var rescan := _rescan >= 0.5
	if rescan:
		_rescan = 0.0
	for el in _slots:
		var e: Dictionary = _slots[el]
		if not e["slot"].visible:
			continue
		var target := turn if el == chosen else 0.0
		e["turner"].rotation.y = lerp_angle(e["turner"].rotation.y, PI + target, minf(1.0, 10.0 * delta))
		if e["character"] != null:
			var st := IDLE.duplicate()
			st["element"] = el
			st["aim"] = -e["turner"].global_transform.basis.z
			e["character"].animate(delta, st)
			if rescan and e["skin"] != "default":
				Skins.apply(e["character"], el, e["skin"], e.get("choice", 0))
