extends RefCounted
## The small signs that one element is at work on another: steam and drops off melting ice, steam
## off boiling water, spray and wind strokes off water that is blown dry. Called a few times a
## second by structure.gd on every machine that shows the piece. Uses the kits' own effects.

const IceFx = preload("res://scripts/looks/ice/ice_fx.gd")
const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const AirFx = preload("res://scripts/looks/air/air_fx.gd")

static var _last := {}           # sound name -> when it last played (ms)


static func puff(root: Node, piece, at: Vector3, spread: float) -> void:
	var fx = IceFx.get_inst()
	if piece.element == "ice":
		for i in 5:
			var off := Vector3(randf_range(-1, 1), 0.1, randf_range(-1, 1)) * spread
			off.y = randf_range(0.0, 0.3) * (1.0 if piece.kind != "wall" else 6.0)
			if i < 2:
				fx.emit(fx.PUFF, at + off, Vector3.UP * randf_range(1.2, 2.6), randf_range(0.5, 0.9),
					0.2, randf_range(0.6, 1.1), 0.0, 1.0, randf_range(-1.5, 1.5), Vector3.ZERO, 1.0)
			elif i < 3:
				fx.emit(fx.WISP, at + off + Vector3.UP * 0.4, Vector3.UP * randf_range(1.5, 3.0), randf_range(0.5, 0.8),
					0.2, 0.4, 0.0, 0.8, 0.0, Vector3.UP * randf_range(0.5, 0.9))
			else:
				fx.emit(fx.DROP, at + off + Vector3.UP * 0.2, Vector3(randf_range(-1.5, 1.5), randf_range(0.5, 2.0), randf_range(-1.5, 1.5)),
					randf_range(0.4, 0.7), randf_range(0.09, 0.15), 0.07, 13.0)
		_sound(root, "ice_melt", at, 0.45, -8.0)
	elif piece.blown:
		for i in 7:
			var ang := randf() * TAU
			var out := Vector3(cos(ang), 0.0, sin(ang))
			fx.emit(fx.DROP, at + out * spread * randf_range(0.4, 1.0) + Vector3.UP * 0.1,
				out * randf_range(2.0, 4.5) + Vector3.UP * randf_range(1.0, 3.0), randf_range(0.35, 0.6), randf_range(0.08, 0.14), 0.05, 12.0)
		var a := randf() * TAU
		AirFx.wisp(root, at + Vector3.UP * 0.35 + Vector3(cos(a), 0, sin(a)) * spread * 0.6,
			Vector3(-sin(a), 0.1, cos(a)), randf_range(1.6, 2.4), 0.1, 0.9, 0.5, a)
	else:
		# boiling water, or wet earth and mud baked dry
		WaterFx.steam(root, at, maxf(spread, 0.8))
		_sound(root, "steam_hiss", at, 0.4, -8.0)


static func _sound(root: Node, what: String, at: Vector3, every: float, db: float) -> void:
	var now := Time.get_ticks_msec()
	if now - int(_last.get(what, -100000)) < every * 1000.0:
		return
	_last[what] = now
	var audio = root.get_node_or_null("Audio")
	if audio != null:
		audio.play(what, at, db)
