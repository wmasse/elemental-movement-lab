extends RefCounted
## What a gun does to the things players build, and what those things do to a shot. Asked only on the
## shooter's machine (the one that judges a shot); the pieces tell the others themselves (net/hook.gd).
##
##   rock   stops every shot. A piece of earth's (240) takes 32 points of damage: sixteen sidearm shots,
##          eight of the longshot; a blow (inkshot.gd) does as much as five shots. Whoever built it cannot build for a moment after it breaks (earth.gd).
##   ice    a wall (100) takes 10 points: five sidearm shots. A piece of road breaks at the first shot.
##          A fire hero's shots are hot: they count double on ice, and bite a hole in a rink.
##          Your own shots pass through your own road, so you can fire down from it. A wall stops
##          everybody's: cover you can shoot out of but not into would win every fight.
##   air    an updraft stops shots only while it is fresh: it cannot be broken, so it must not last.
##   water  a geyser stops them as long as it stands (under a second).

const NetHook = preload("res://scripts/net/hook.gd")

const ROCK_CHIP := 7.5           # taken from rock for each point of damage
const ICE_CHIP := 10.0           # ... and from an ice wall
const HOT := 2.0                 # a fire hero's shots on ice
const RINK_BITE := 1.6           # m: the hole a hot shot melts in a rink
const DRAFT_LIFE := 8.0          # s an updraft lasts (updraft.gd)
const DRAFT_SHELTER := 2.0       # s of that in which it stops shots


## A shot of `damage` points lands on `piece` at `at`. For a blast of pellets call it once per pellet,
## or once with the sum. `shooter` is the body that fired.
static func wear(piece, at: Vector3, damage: int, shooter) -> void:
	if not is_instance_valid(piece) or piece.dying or damage <= 0:
		return
	if piece.element == "earth":
		piece.hit(ROCK_CHIP * damage, "slam")
		return
	if piece.element != "ice":
		return
	var hot: bool = is_instance_valid(shooter) and shooter.el_name == "fire"
	if piece.kind == "sheet":
		if hot:
			piece.heat(at, at, RINK_BITE, 1.2 * damage)
		return
	if piece.kind != "path":
		piece.hp -= ICE_CHIP * damage * (HOT if hot else 1.0)
		if piece.hp > 0.0:
			NetHook.damaged(piece)
			return
	piece.hit(1.0, "fire" if hot else "slam")


## Does `shooter`'s shot pass through this piece? Only their own ice road. Alone every piece is yours.
static func lets_through(piece, shooter) -> bool:
	if not is_instance_valid(piece) or not is_instance_valid(shooter) or shooter.remote:
		return false
	return piece.is_in_group("ice") and piece.kind == "path" and not NetHook.keeps(piece)


## Does this column (a node of the group "wind" or "spout") stop a shot right now?
static func stops_shots(column) -> bool:
	if not is_instance_valid(column) or column.is_queued_for_deletion():
		return false
	if "life" in column:
		return column.life > DRAFT_LIFE - DRAFT_SHELTER
	return true
