extends RefCounted
## Puts a skin's body parts on a hero and takes them off again (called by Skins.apply).
##
## The hero stays what it is: its own skeleton, its own animation script. The skin's .glb
## brings meshes named <Hero>_<group> and <Hero>_<group>Hull that are skinned to bones with the
## hero's names; they are moved under the hero's live Skeleton3D and bound to it by name, so every
## pose the character script makes moves them too. Groups listed in skin.replaces are hidden.
##
## A mesh called "Rig_<name>__<bone>" (and ...Hull) in the .glb is not skinned: it hangs on that bone as a
## piece of its own which the skin's rig script may turn, scale or swing (a key, a corona).

const Figure = preload("res://scripts/characters/figure.gd")
const Worn = preload("res://scripts/skins/worn.gd")

static var _skins := {}        # "glb path|its bones" -> Skin bound to the hero's bones by name


static func skeleton(character: Node) -> Skeleton3D:
	var s = character.get("skel")
	if s is Skeleton3D:
		return s
	var found := character.find_children("*", "Skeleton3D", true, false)
	return found[0] if not found.is_empty() else null


## "Ice_torsoHull" -> "torso"; "" for anything else.
static func group_of(mesh_name: String) -> String:
	var i := mesh_name.find("_")
	return "" if i < 0 else mesh_name.substr(i + 1).trim_suffix("Hull")


static func put_on(character: Node3D, skin) -> void:
	take_off(character)
	var skel := skeleton(character)
	if skel == null:
		return                                # the capsule stand-in: nothing to dress
	var hidden := []
	var extra := []
	if skin.glb != "":
		var scene := Figure.load_glb(skin.glb)
		if scene == null:
			push_warning("skin %s: could not load %s" % [skin.key, skin.glb])
			return                            # the hero keeps its own clothes
		for c in skel.get_children():
			if not c is MeshInstance3D:
				continue
			if group_of(c.name) in skin.replaces or group_of(c.name) == "Shadow":
				c.visible = false
				hidden.append(c)
			elif not String(c.name).ends_with("Hull"):
				# a hero with a shadow stand-in casts through that alone; it is the whole hero, so it
				# goes, and the clothes that stay on cast for themselves
				c.set_meta("skin_cast", c.cast_shadow)
				c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		if not skin.body_colors.is_empty():
			_dip(scene, skin.body_colors)
		Figure.dress(scene, skin.shade, skin.shade_base)
		Figure.apply(scene, skin.figure)
		for n in scene.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n
			if String(mi.name).begins_with("Rig_"):
				_hang(mi, skel, extra)
			else:
				mi.set_meta("part", String(mi.name))      # (the hero has a node of that name too: it is renamed)
				_bind(mi, skel, skin)
				extra.append(mi)
		scene.free()
	var rig = null
	if skin.rig != "":
		rig = load(skin.rig).new()
		rig.name = "SkinRig"
		rig.skin = skin
		rig.character = character
		rig.skel = skel
		for e in extra:
			if e is BoneAttachment3D:
				rig.pieces[String(e.name)] = e.get_child(0)
			else:
				rig.parts[String(e.get_meta("part"))] = e
		character.add_child(rig)
		extra.append(rig)
		rig.setup()
	character.set_meta("skin_hidden", hidden)
	character.set_meta("skin_extra", extra)


static func take_off(character: Node) -> void:
	for n in character.get_meta("skin_extra", []):
		if is_instance_valid(n):
			n.get_parent().remove_child(n)
			n.queue_free()
	for n in character.get_meta("skin_hidden", []):
		if is_instance_valid(n):
			n.visible = true
	var skel := skeleton(character)
	if skel != null:
		for c in skel.get_children():
			if c.has_meta("skin_cast"):
				c.cast_shadow = c.get_meta("skin_cast")
				c.remove_meta("skin_cast")
	character.set_meta("skin_extra", [])
	character.set_meta("skin_hidden", [])


## Mythic part choices: show only the groups that belong to them.
static func choose(character: Node, skin, parts: Array) -> void:
	var off: Array = skin.hidden_groups(parts)
	for n in character.get_meta("skin_extra", []):
		if n is MeshInstance3D:
			n.visible = not group_of(n.get_meta("part")) in off
		elif n is BoneAttachment3D:
			n.visible = not ("Rig_" + String(n.name)) in off


## Other colours for the materials of the skin's own model, by name (the longest piece wins).
static func _dip(scene: Node, colors: Dictionary) -> void:
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src = mi.mesh.surface_get_material(i)
			if not src is BaseMaterial3D:
				continue
			var nm: String = src.resource_name.to_lower()
			var best := ""
			for k in colors:
				if nm.contains(k) and String(k).length() > best.length():
					best = k
			if best != "":
				var m: BaseMaterial3D = src.duplicate()
				m.albedo_color = colors[best]
				mi.set_surface_override_material(i, m)


static func _bind(mi: MeshInstance3D, skel: Skeleton3D, skin) -> void:
	# one Skin for all parts with the same bones: every Skin is a skeleton of its own to the renderer
	var k: String = skin.glb
	if mi.skin != null:
		for i in mi.skin.get_bind_count():
			k += "|%s%d" % [mi.skin.get_bind_name(i), mi.skin.get_bind_bone(i)]
	var bound: Skin = _skins.get(k)
	if bound == null:
		var old := mi.get_node_or_null(mi.skeleton) as Skeleton3D
		bound = Skin.new()
		if mi.skin != null and old != null:
			for i in mi.skin.get_bind_count():
				var bone := String(mi.skin.get_bind_name(i))
				if bone == "":
					bone = old.get_bone_name(mi.skin.get_bind_bone(i))
				var b := skel.find_bone(bone)
				var up := old.find_bone(bone)
				while b < 0 and up >= 0:        # a bone this hero does not have: its parent carries the part
					up = old.get_bone_parent(up)
					if up >= 0:
						b = skel.find_bone(old.get_bone_name(up))
				if b < 0:
					push_warning("skin %s: %s has no bone %s" % [skin.key, mi.name, bone])
					b = 0
				# the hero's own rest pose, so a small change to the hero's skeleton is followed
				bound.add_named_bind(skel.get_bone_name(b), skel.get_bone_global_rest(b).affine_inverse())
		_skins[k] = bound
	mi.get_parent().remove_child(mi)
	mi.owner = null
	skel.add_child(mi)
	mi.transform = Transform3D.IDENTITY
	mi.skin = bound
	mi.skeleton = NodePath("..")


static func _hang(mi: MeshInstance3D, skel: Skeleton3D, extra: Array) -> void:
	var nm := String(mi.name)
	var hull := nm.ends_with("Hull")
	var bits := nm.trim_prefix("Rig_").trim_suffix("Hull").split("__")
	var holder: BoneAttachment3D = null
	for e in extra:
		if e is BoneAttachment3D and String(e.name) == bits[0]:
			holder = e
	var xf := mi.transform
	mi.get_parent().remove_child(mi)
	mi.owner = null
	if holder == null:
		var b := skel.find_bone(bits[1] if bits.size() > 1 else "")
		if b < 0:
			push_warning("skin piece %s: no such bone" % nm)
			mi.queue_free()
			return
		holder = BoneAttachment3D.new()
		holder.name = bits[0]
		holder.bone_name = skel.get_bone_name(b)
		skel.add_child(holder)
		var turner := Node3D.new()          # what the rig script turns: origin = the piece's own origin
		turner.name = "Turn"
		turner.transform = skel.get_bone_global_rest(b).affine_inverse() * xf
		turner.set_meta("rest", turner.transform)
		holder.add_child(turner)
		extra.append(holder)
	holder.get_child(0).add_child(mi)
	mi.transform = Transform3D.IDENTITY
	mi.name = "Hull" if hull else "Mesh"
