# Elemental Movement Lab

A 3D third-person movement prototype built in Godot 4.8. Five elements, each a full movement kit
that builds or bends the terrain rather than attacking:

- **Earth**: raise pillars and ramps, slam down for a speed burst
- **Ice**: lay a free-form ice path as you skate, dash, throw up a wall to stop
- **Air**: triple jump, gust dash, glide, updrafts
- **Fire**: jet flight, hover, rocket-jump blast, afterburner
- **Water**: swing and zip on a water tendril, ride a geyser

Elements interact physically: fire melts ice into puddles, ice freezes puddles, earth shatters ice.

The game mode is still undecided. For now there is a time trial on a canyon map, used to tune
how each element feels.

## Run it

Install Godot 4.8 (`winget install GodotEngine.GodotEngine`), then run `play.bat`, or open the
folder in Godot and press Play.

Keys: WASD move, Space jump, Ctrl slide, mouse buttons / Q / E abilities, 1-5 change element,
Backspace restart run, H show controls.

## Status

Early prototype. Art direction is "Line & Wash" (ink outlines over flat colour washes).
Characters are modelled by script in Blender (`tools/*_build.py`). No multiplayer yet.
