extends RefCounted
## Aim help while a controller is in use (never for the mouse). Setting "pad_assist": off / light /
## strong. scripts/player.gd calls both halves:
##   snap()  an ability fires: a crosshair that narrowly misses a target is moved onto it
##   look()  near the edge of a target the right stick slows a little and is drawn toward it,
##           only while the stick is moving and never against it
## A target is whatever the element wants to hit: water, something high enough to hang from;
## fire and earth, ice (to melt or shatter); ice, water (to freeze). A crosshair that hits
## nothing at all may also settle on any surface just beside it.

const Settings = preload("res://scripts/ui/settings/settings.gd")
## Angles in degrees; slow = stick speed left near a target; pull = most it is drawn, deg/s.
const LEVELS := {
	"light": {"snap": 4.0, "cone": 6.0, "slow": 0.7, "pull": 12.0},
	"strong": {"snap": 7.0, "cone": 9.0, "slow": 0.5, "pull": 26.0},
}
const ANCHOR_ABOVE := 2.0        # a water anchor is at least this far above you (water.gd's rule)
const AROUND := 12               # rays per ring


static func level() -> Dictionary:
	return LEVELS.get(Settings.val("pad_assist"), {}) if Settings.pad_mode else {}


static func valid(p, hit: Dictionary) -> bool:
	if hit.is_empty():
		return false
	match p.el_name:
		"water":
			return hit.position.y - p.global_position.y >= ANCHOR_ABOVE
		"fire", "earth":
			return hit.collider.is_in_group("ice")
		"ice":
			return hit.collider.is_in_group("water")
	return false


## `hit` is what the crosshair ray from `start` found; returns it, or a better one close by.
static func snap(p, start: Vector3, dist: float, hit: Dictionary) -> Dictionary:
	var lv := level()
	if lv.is_empty() or p.remote or valid(p, hit):
		return hit
	var fwd: Vector3 = p.cam_forward()
	var any := {}
	for ring in [1.0 / 3.0, 2.0 / 3.0, 1.0]:      # inner ring first: the nearest target wins
		for dir in _ring(fwd, float(lv["snap"]) * ring):
			var r: Dictionary = p.ray(start, start + dir * dist)
			if valid(p, r):
				return r
			if any.is_empty():
				any = r
	return any if hit.is_empty() and not any.is_empty() else hit


## {} when there is nothing to help with, else {"slow": share of the stick speed to keep,
## "pull": most radians per second, "toward": Vector2(yaw, pitch) to the target, zero when on it}.
static func look(p) -> Dictionary:
	var lv := level()
	var dist: float = {"water": 48.0, "fire": 5.0, "earth": 35.0, "ice": 32.0}.get(p.el_name, 0.0)
	if lv.is_empty() or dist == 0.0 or (p.ult != null and p.ult.is_active()):
		return {}
	if p.el_name == "water" and p.el.mode != 0:
		return {}       # swinging or zipping: the view steers the flight, leave it alone
	var fwd: Vector3 = p.cam_forward()
	var start: Vector3 = p.cam.global_position + fwd * p.arm.get_hit_length()
	var on := valid(p, p.ray(start, start + fwd * dist))
	var found := Vector3.ZERO
	var hits := 0
	for ring in [0.5, 1.0]:
		for dir in _ring(fwd, float(lv["cone"]) * ring):
			if valid(p, p.ray(start, start + dir * dist)):
				hits += 1
				if found == Vector3.ZERO:
					found = dir
	# Nothing near, or a big wall or rink all round the crosshair: no help (no sticky walls).
	if (not on and hits == 0) or (on and hits == AROUND * 2):
		return {}
	var toward := Vector2.ZERO
	if not on:
		toward = Vector2(wrapf(atan2(-found.x, -found.z) - p.yaw, -PI, PI), asin(clampf(found.y, -1.0, 1.0)) - p.pitch)
	return {"slow": lv["slow"], "pull": deg_to_rad(lv["pull"]), "toward": toward}


## Directions on a cone `deg` degrees off `fwd`.
static func _ring(fwd: Vector3, deg: float) -> Array:
	var right := fwd.cross(Vector3.UP).normalized()
	var up := right.cross(fwd)
	var t := tan(deg_to_rad(deg))
	var out := []
	for i in AROUND:
		var a := TAU * i / AROUND
		out.append((fwd + (right * cos(a) + up * sin(a)) * t).normalized())
	return out
