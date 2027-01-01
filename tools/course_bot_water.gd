extends "res://tools/course_bot.gd"
## WATER on the course: tendril zips, one after another, and the geyser for height.
## Before each cast it looks along a fan of directions toward the gate (the ring itself, the
## rim of the gate's floor, the ground under the route, walls on the way up) and reels to
## whatever leaves it best placed: best of all something solid past the gate on a line through
## the ring, which carries it through; a wall just under a top edge counts as landing on top
## (the zip goes for the edge). The geyser, on the ground or in the air, covers the last few
## metres up. It does not use the swing: that needs an anchor overhead, the zip does not.

const REACH := 46.0
var top := 12.0
var zip_to := Vector3.ZERO
var rest := 0               # ticks before the next cast
var cast := 0               # >0: the crosshair is on the anchor, throw the tendril


func element() -> String:
	return "water"


func _eye() -> Vector3:
	if p.view and p.view.on:      # first person: the ray starts at the eyes
		return p.global_position + Vector3(0, p.view.eye, 0) + Basis(Vector3.UP, p.yaw) * Vector3.FORWARD * p.view.eye_forward
	return p.global_position + Vector3(0, 0.7, 0) + Basis(Vector3.UP, p.yaw) * Basis(Vector3.RIGHT, p.pitch) * Vector3(0.7, 0.3, 0)


## How far a spot is from being through the gate: metres on the map, plus double any height missing.
func _short(a: Vector3) -> float:
	return hdist(a, goal()) + 2.0 * maxf(pass_y[tgt] - a.y, 0.0)


## Where a zip to this ray hit would leave the body: on top, when the hit is a wall just under
## a standable top edge (the kit goes for the edge); otherwise hanging a few metres short of it.
func _arrival(hit: Dictionary, eye: Vector3) -> Vector3:
	var at: Vector3 = hit.position
	if absf(hit.normal.y) < 0.6:
		var out := Vector3(hit.normal.x, 0, hit.normal.z).normalized()
		var over := ray(at - out * 0.5 + Vector3.UP * 3.0, at - out * 0.5)
		if not over.is_empty() and over.normal.y > 0.7:
			return over.position + Vector3.UP * 1.0
	return at + (eye - at).normalized() * 3.5 + Vector3.UP * 0.8


## Edge of the gate's floor on the side the body is on (a point on its side face), for the
## top-edge zip.
func _rim() -> Vector3:
	var st := stand(tgt)
	var at: Vector3 = p.global_position
	var out := Vector3(at.x - st.x, 0, at.z - st.z)
	if out.length() < 1.0:
		return st
	out = out.normalized()
	var fy: float = floor_y[tgt]
	var d := 0.5
	while d < 14.0:
		var q := st + out * d
		if ground_y(q.x, q.z, fy + 1.0) < fy - 1.0:
			return Vector3(q.x, fy - 0.5, q.z) - out * 0.35
		d += 0.5
	return st


func _pick() -> bool:
	var at: Vector3 = p.global_position
	var g := goal()
	var eye := _eye()
	var now := _short(at)
	var dirs: Array = []
	for q in [g, g + Vector3.UP * 1.5, g + Vector3.DOWN * 1.5, _rim(), stand(tgt) + Vector3.DOWN * 0.9]:
		dirs.append((q - eye).normalized())
	var s := route_s()
	for d in [40.0, 32.0, 24.0, 16.0, 10.0]:
		if s + float(d) <= route_len:
			var r := route_at(s + float(d))
			var gy := ground_y(r.x, r.z, r.y + 0.5)
			if gy > -900.0:
				dirs.append((Vector3(r.x, gy, r.z) - eye).normalized())
	var flat := Vector3(g.x - at.x, 0, g.z - at.z)
	flat = flat.normalized() if flat.length() > 0.5 else p.flat_forward()
	for yaw in [0.0, 0.3, -0.3, 0.6, -0.6, 1.0, -1.0]:
		var f := flat.rotated(Vector3.UP, float(yaw))
		for pit in [-0.1, 0.15, 0.4, 0.7, 1.0, 1.3]:
			dirs.append(f * cos(float(pit)) + Vector3.UP * sin(float(pit)))
	var best := 4.0       # a zip has to gain at least this much to be worth the cast
	var found := false
	for d in dirs:
		var hit := ray(eye, eye + d * REACH)
		if hit.is_empty():
			continue
		var h: Vector3 = hit.position
		if h.distance_to(eye) < 7.0:
			continue
		var gain := 0.0
		# through the ring: the line from here to the anchor passes inside it
		var near := Geometry3D.get_closest_point_to_segment(g, eye, h)
		if near.distance_to(g) < 2.2 and near.distance_to(h) > 0.5:
			gain = 1000.0 - near.distance_to(g)
		else:
			var arr := _arrival(hit, eye)
			# not to a spot under the gate from which it cannot be reached
			if hdist(arr, g) < 18.0 and pass_y[tgt] - arr.y > 7.0 and arr.y < at.y + 3.0:
				continue
			gain = now - _short(arr)
		if gain > best:
			best = gain
			zip_to = h
			found = true
	return found


func drive() -> void:
	var at: Vector3 = p.global_position
	var g := goal()
	var kit = p.el
	var flat_left := hdist(at, g)
	var climb: float = pass_y[tgt] - at.y
	rest -= 1
	if kit.mode == 2:
		state = "zip"
		press("ability_2")
		release("slide")
		press("move_forward")
		# the gate this zip was for is behind: let go
		if kit.mode_time > 0.3 and (kit.anchor - at).normalized().dot((g - at).normalized()) < -0.2:
			release("ability_2")
		rest = 10
		return
	if cast > 0:
		cast -= 1
		aim_at(zip_to)
		press("ability_2")
		state = "cast"
		return
	release("ability_2")
	# geyser: the gate (or its floor) is a few metres up and close
	if climb > 1.2 and climb < 8.0 and flat_left < 9.0 and p.velocity.y < 4.0 and p.energy >= 35.0:
		state = "geyser"
		poke("ability_3")
		press("move_forward")
		face(g)
		return
	if rest <= 0 and p.energy >= 30.0 and _pick():
		aim_at(zip_to)
		cast = 2
		rest = 12
		state = "aim"
		return
	state = "run"
	if p.is_on_floor():
		# a gate in the air off an edge near here: run at it and jump
		var leap: bool = air_gate(tgt) and flat_left < 16.0 and climb < 8.0
		ground_drive(top, climb < -1.0 or leap)
		if leap and (edge_ahead() or flat_left < 7.0):
			poke("jump", 12)
	else:
		press("move_forward")
		face(carrot(10.0))
