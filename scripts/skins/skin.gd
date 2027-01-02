extends RefCounted
## Base class of a legendary or mythic skin. One skin = one folder with a skin.gd that extends
## this and fills the variables in _init(). Everything has a default: what a skin leaves alone
## looks and sounds like the normal hero. How to build one: tools/SKIN_PRODUCTION.md.
##
## A skin object holds no node and no player: the same one is shared by everybody who wears it
## (one per colourway). Anything that moves lives in the `rig` script, one node per wearer.

# ---- filled in by the loader (skins.gd) ----
var id := ""
var element := ""
var key := ""                 # "ice/winding_down", with "#2" added for the third colourway
var index := 0                # position in Skins.list(element): the number the network carries
var tier := "legendary"
var title := ""
var colourway := 0

# ---- words and swatch for the home screen ----
var note := ""                # one line under the name
var swatch: Array = []        # three Colors

# ---- the body ----
var glb := ""                 # res://assets/skins/<id>/<id>.glb: meshes <Hero>_<group> + <Hero>_<group>Hull,
                              # skinned to bones with the hero's own names and bind pose
var replaces: Array = []      # hero groups that are taken off: "torso", "head", "arms", "legs", "back", "prop", "cloth"
var shade := {}               # material table for Figure.dress (piece of a material name -> wash options)
var shade_base := {}
var body_colors := {}         # piece of a material name of the .glb -> Color: for a mythic's colourways
var figure := {}              # options for Figure.apply
var recolour := {}            # for hero groups that stay on: {"colors": {...}, "shift": [h, s, v]}, as in a dye
var rig := ""                 # script (extends rig.gd) of the moving extras: one node per wearer

# ---- effects ----
var palette := {}             # shader colour name ("C_CYAN", "c_deep", "ink") -> Color (as you see it, sRGB)
var palette_in := {}          # shader file name without ending -> {colour name: Color}, wins over `palette`
var colors := {}              # colour constants in the effect scripts ("PLASMA_A", "HALO") -> Color
var values := {}              # other constants in the effect scripts: "PALETTE", "DUST", "CHIP" (earth) -> the same kind of value
var shaders := {}             # shader file name without ending -> path of this skin's own shader
var tint := Color.WHITE       # the skin's main effect colour (HUD accents, previews)

# ---- sound ----
var sounds := {}              # sound name of sound_table.gd -> dictionary like the ones there
                              # (f = full res:// path; missing keys come from the normal sound)
var motion := {}              # a loop that plays while the wearer moves:
                              # {f, vol, from = m/s, full = m/s, slow = pitch at from, fast = pitch at full, ult = pitch in the ult}

# ---- home screen ----
var previews: Array = []      # [[label, res:// path of a picture], ...]: abilities and the ultimate
var intro_sound := ""         # a sound of `sounds` played with the intro
var intro_time := 2.6         # s of the intro the rig plays when the skin is picked (rig.gd: intro())

# ---- mythics ----
var slots: Array = []         # [{"name": "Mask", "choices": ["Plain", "Cracked", "Full"]}, ...] (up to 3 slots, 4 choices)
var colourways: Array = []    # [{"name": "...", "swatch": [Color, Color, Color]}, ...] (up to 8)


## Called once after _init() with `colourway` set: change palette / shade for it here.
func set_colourway(_i: int) -> void:
	pass


## Mythics: which skin groups to show for the chosen parts (`parts`: one number per slot).
## Return the names of the groups to HIDE: "headB" for the mesh Ice_headB, "Rig_key" for a hanging piece.
func hidden_groups(_parts: Array) -> Array:
	return []


## Mythics: the charge (0..1) after another `delta` seconds of play. Runs on the wearer's own
## machine only; everybody else gets the number. `p` is the player body.
func charge(_p, now: float, _delta: float) -> float:
	return now


## More loops under this skin's movement, mixed every tick: {sound name: [level 0..1, pitch], ...}. Always return
## all of them, silent ones with level 0. The names are your own entries in `sounds` with "loop": true (everything they
## need written out); with "grid": true they all start on one shared beat, so layers of one rhythm stay together
## (same length, pitch 1). `speed` m/s, `now` the wearer's charge. Called for every wearer, on every machine.
func voices(_p, _on_ice: bool, _speed: float, _now: float, _in_ult: bool) -> Dictionary:
	return {}


## Instead of the normal mesh of an effect ("ice_wall", "earth_pillar", ...), or null for the normal one.
func mesh(_what: String, _size: Vector3, _variant: int) -> Mesh:
	return null


## The normal ramp is made to measure: it reaches down to the ground under it. `up` = world up in the
## ramp's own (tilted) space, `base` = how far below the ramp's foot it must reach. null = the normal one.
func ramp_mesh(_size: Vector3, _up: Vector3, _base: float, _variant: int) -> ArrayMesh:
	return null


## An effect that lasts has just been built: hang extra meshes or a script of your own on `node`, or
## change what is there. They live and die with it. `what`:
##   "earth:pillar" "earth:ramp" "ice:path" "ice:wall" "ice:sheet" "water:puddle" "air:updraft"   a built piece:
##        node = its visible part (origin = centre of the piece), node.get_parent() = the piece itself
##   "fire:kit" "water:kit"                 the kit's flames / tendril (fire_fx.gd, water/kit_fx.gd), until the element changes
##   "water:geyser"                         one geyser
##   "<element>:ult"                        the ultimate (wave.gd, whiteout_fx.gd, cyclone.gd, phoenix.gd, arms.gd)
func made(_what: String, _node: Node3D) -> void:
	pass


## A one-shot effect is about to be drawn. `what` is "<element>:<name>" ("ice:dash", "fire:blast"),
## `fx` the effect node that would draw it, `args` what it was called with. Return true when this
## skin has drawn it and the normal one must be left out; draw extras and return false to add to it.
func effect(_what: String, _fx, _p, _args: Array) -> bool:
	return false
