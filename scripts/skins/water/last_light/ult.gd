extends RefCounted
## "Last Light" on the water ultimate. Everything this skin does to it is here (and the light beam,
## which is part of the figure: rig.gd); the colours come from skin.gd's `palette`. When the ultimate
## is redesigned, this and ult_rope.gd are the only files to redo.

## Four of the idle arms are kelp instead of water, and an arm he throws is the anchor on its chain.
static func dress(arms: Node3D) -> void:
	if not "_arms" in arms:
		return
	var i := 0
	for a in arms._arms:
		if i % 4 in [1, 2]:
			a.mat.set_shader_parameter("c_deep", Color(0.04, 0.20, 0.15))
			a.mat.set_shader_parameter("c_mid", Color(0.13, 0.46, 0.30))
			a.mat.set_shader_parameter("c_light", Color(0.55, 0.80, 0.42))
			a.mat.set_shader_parameter("c_belly", Color(0.93, 0.84, 0.52))
		i += 1
	var chain = load("res://scripts/skins/water/last_light/ult_rope.gd").new()
	chain.arms = arms
	arms.add_child(chain)
