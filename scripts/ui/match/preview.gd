extends Control
## The settings page's sample of the match colours: the score bar over the tones of the three maps, and under
## it a shot, an ink mark and a name tag of each side. Draws what schemes.gd holds now; queue_redraw() after a change.

const Kit = preload("res://scripts/ui/match/kit.gd")
const Icons = preload("res://scripts/ui/match/icons.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")
const STROKE := preload("res://assets/ui/match/stroke.png")
const BLOT := preload("res://assets/ui/match/blot.png")
const SPLASH := preload("res://assets/ui/match/splash.png")
const HEIGHT := 88.0
const GROUNDS := [Color(0.90, 0.78, 0.58), Color(0.84, 0.86, 0.90), Color(0.38, 0.38, 0.50)]      # sand, cloud, dusk
const ZOOM := 0.84

var k := Kit.new()
var s := 1.0


func setup(scale_now: float, width: float) -> void:
	s = scale_now
	size = Vector2(width, HEIGHT) * s
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	clip_contents = true
	Kit.fonts()


func _draw() -> void:
	Kit.sync()
	var w := size.x / s
	k.use(self, s)
	for i in 3:
		k.poly(PackedVector2Array([Vector2(w * i / 3.0, 0), Vector2(w * (i + 1) / 3.0, 0), Vector2(w * (i + 1) / 3.0, HEIGHT), Vector2(w * i / 3.0, HEIGHT)]), GROUNDS[i], false)
	# the bar, as look_b.gd draws it; 0 is its middle
	k.use(self, s * ZOOM, Vector2(size.x * 0.5, 5.0 * s))
	for i in 2:
		var d := 1.0 if i == 1 else -1.0
		var r := Rect2(30.0 if i == 1 else -274.0, 2.0, 244.0, 40.0)
		k.pic(STROKE, Rect2(r.position + Vector2(2.0 * d, 3.0), r.size), Kit.INK, i == 0)
		k.pic(STROKE, r, Schemes.side(i, 0), i == 0)
		k.text(Vector2(d * 74.0, 34.0), "3" if i == 0 else "2", 34.0, Kit.INK, 1, Kit.num)
		var m := Vector2(d * 128.0, 24.0)
		k.disc(m, 22.0, Kit.INK)
		k.disc(m, 20.6, Kit.PAPER)
		Icons.draw(k, "ice" if i == 0 else "fire", m, 12.0, Kit.INK)
		k.text(Vector2(d * 158.0, 28.5), _who(i), Kit.M, Kit.INK, 2 if i == 0 else 0)
	k.pic(BLOT, Rect2(-43.0, -20.0, 86.0, 86.0), Kit.INK)
	k.digits(Vector2(0, 31.0), "2:10", 26.0, Kit.PAPER)
	# in the world
	k.use(self, s)
	var y := 69.0
	for i in 2:
		var d := 1.0 if i == 1 else -1.0
		var c := Schemes.side(i, 0)
		var mid := w * 0.5
		k.line(Vector2(mid + d * 60.0, y), Vector2(mid + d * 150.0, y), Color(c.r * 0.55, c.g * 0.55, c.b * 0.55, 0.65), 1.5)
		k.line(Vector2(mid + d * 85.0, y), Vector2(mid + d * 140.0, y), c.lerp(Color(1.0, 0.97, 0.88), 0.45), 3.0)
		k.pic(SPLASH, Rect2(mid + d * 172.0 - 15.0, y - 15.0, 30.0, 30.0), Kit.INK.lerp(c, 0.45))
		k.disc(Vector2(mid + d * 196.0, y), 6.0, Kit.INK)
		k.disc(Vector2(mid + d * 196.0, y), 4.5, c)
		k.text(Vector2(mid + d * 208.0, y + 4.5), _who(i), Kit.S, c.lerp(Color.WHITE, 0.25), 2 if i == 0 else 0, null, 0.0, 2.2)
	k.disc(Vector2(w * 0.5, y), 11.0, Kit.INK)
	k.disc(Vector2(w * 0.5, y), 9.0, Kit.GOLD)
	Icons.draw(k, "chest", Vector2(w * 0.5, y), 5.5, Kit.INK)


## Whose colour it is: the player's, or only a side's.
func _who(i: int) -> String:
	return ["You", "Rival"][i] if Schemes.own else Schemes.word(i, 0).capitalize()
