extends RefCounted
## Look of MUD: the dark wet ground round a puddle, and what the puddle leaves when it has dried.

const Drape = preload("res://scripts/looks/drape.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const SHADER := "res://scripts/looks/earth/mud.gdshader"


static func structure_visual(visual: Node3D, structure: Node3D, kind: String, size: Vector3) -> bool:
	if kind != "mud" or structure.ground.is_empty():
		return false
	var d := Drying.new()
	d.structure = structure
	visual.add_child(d)
	d.mat = add(d, structure, size)
	return true


## The patch itself, as a child of `parent`. Returns its material (grow, dry).
static func add(parent: Node3D, structure: Node3D, size: Vector3) -> ShaderMaterial:
	var at := structure.global_position if structure.is_inside_tree() else structure.transform.origin
	var sd := Drape.seed_of(at)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,
		Drape.arrays(structure.ground, size.x * 0.5, "mud", sd, size.y * 0.5 + 0.03))
	var m := ShaderMaterial.new()
	m.shader = Worn.shader(SHADER)
	m.set_shader_parameter("seed", sd)
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return m


## Dries the patch with the piece's own clock (and faster where wind or fire is at it).
class Drying extends Node3D:
	var structure
	var mat: ShaderMaterial
	var _shown := 0.0

	func _process(delta: float) -> void:
		if not is_instance_valid(structure) or mat == null:
			return
		var own := clampf((structure.age / maxf(structure.lifetime, 0.1) - 0.3) / 0.7, 0.0, 1.0)
		_shown = lerpf(_shown, maxf(own, structure.dry), 1.0 - exp(-7.0 * delta))
		mat.set_shader_parameter("dry", _shown)
