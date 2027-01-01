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

The game opens on a home screen: pick a hero, a skin and a map, change settings and key
bindings, then Play. Esc in the game opens the pause menu. Settings are kept in
`user://settings.cfg`. `-- --hometheme=a|b|c` tries the three home screen looks; direct-launch
flags (`--solo`, `--host`, `--join=`, `--map=`, `--selftest`, `--run=`) skip the home screen.

**Tutorial** on the home screen teaches the chosen hero step by step: do the thing to go on, hold
Tab to skip a step. `-- --tutorial` or `-- --tutorial=fire` starts one directly. The words and the
order of the steps are in `scripts/tutorial/steps.gd`.

## Play together (Windows, 2 to 8 players)

One player hosts, the others join. Everyone needs the same version of the game: a player
with a different version is told so and is not let in.

1. **Host:** start the game, type a name, press **Host a game**. The menu then shows the
   addresses to give your friends. Allow the game through Windows Firewall if it asks.
2. **Friends on the same Wi-Fi / network:** start the game. The host's game appears under
   "Games on your network": click it. (Or type the host's local address and press Join.)
3. **Friends over the internet:** type the host's internet address and press Join. This works
   when the host's menu says the port was opened automatically (UPnP). If it says the router
   did not open the port, the host has to forward **UDP port 24565** to their PC in the router
   settings, or everyone can use a virtual LAN tool. There is no relay server.

F1 opens the menu again at any time (leave, stop hosting, see who is in). The game does not
pause while the menu is open: your character keeps falling or sliding, it just takes no input.
If the host leaves, everyone drops back to solo play and keeps what was built; any of them can
host a new game. Everybody plays on the host's map (a guest on another map switches to it
when joining; the map cannot be changed in the middle of a game). Built terrain is shared: what one player builds, everyone can stand on, melt,
freeze or break. Time trials stay personal: each player races their own clock, and restarting
a run only clears your own builds.

For testing: `-- --host`, `-- --join=IP[:port]`, `--name=X`, `--port=N` (for hosting, and for
joining when the address has no port), `--solo` (skip the menu), `--noupnp`. A bad connection
can be simulated per copy with `--netlag=MS --netjitter=MS --netloss=PERCENT` (applied to
everything that copy sends).

## Status

Early prototype. Art direction is "Line & Wash" (ink outlines over flat colour washes).
Characters are modelled by script in Blender (`tools/*_build.py`).
