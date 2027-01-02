# Elemental Movement Lab

A 3D third-person movement prototype built in Godot 4.8. Five elements, each a full movement kit
that builds or bends the terrain rather than attacking:

- **Earth**: raise pillars and ramparts, slam down for a speed burst
- **Ice**: lay a free-form ice path as you skate, dash, throw up a wall to stop
- **Air**: triple jump, gust dash, glide, updrafts
- **Fire**: jet flight, hover, rocket-jump blast, afterburner
- **Water**: swing and zip on a water tendril, ride a geyser

Elements interact physically: fire melts ice into puddles, ice freezes puddles, earth shatters ice.

The main modes are **1v1** and **2v2**: shoot each other on the move, first to five (a team in 2v2: first to
eight, one score for both). Play them with friends online; alone they are target practice. Everybody has six health
points (three sidearm hits) and a sidearm that never runs out. Better guns lie on the map, most of them
up high or in the air: a repeater, a scatter or a longshot with limited ammunition. Fly
through one to take it. The numbers are in `scripts/weapons/arsenal.gd`, those places in
`scripts/weapons/chests.gd`. PLAY on the home screen asks for the mode: 1v1,
2v2, the time trial, Wake or Wellspring; `-- --mode=1v1`, `--mode=2v2` or `--mode=<id>` picks one directly.

In 2v2 teams fill evenly; the host can move players while the match waits (number keys, or F1). Team mates
cannot hurt each other. Two players in 2v2 play one against one; alone against two, every player you take out
counts double. Whoever finds no place watches, and joins when one is free.

## Run it

Install Godot 4.8 (`winget install GodotEngine.GodotEngine`), then run `play.bat`, or open the
folder in Godot and press Play.

Keys: WASD move, Space jump, Ctrl slide, mouse buttons / Q / E abilities,
Mouse 4 / G fire, middle mouse / B melee, R reload, Mouse 5 / Z zoom (longshot), Backspace restart run, H show controls.
Respawn is in the pause menu (during a time trial: back to the last gate passed, clock still running). The hero picked on the home screen stays the hero; for testing,
`-- --devkeys` lets 1-5 switch element.

**Controller** (Xbox names; works beside keyboard and mouse, prompts follow the one used last):

| Button | Does | Button | Does |
|---|---|---|---|
| Left stick | Move (half tilt walks) | Right stick | Look |
| A or LB | Jump | B | Slide (L3: melee) |
| RT | Ability 1 | LT | Ability 2 |
| RB | Ability 3 | X | Ability 4 (Ice, Earth); reload |
| Y | Ultimate | R3 | Fire; guard (Water's ultimate) |
| D-pad left | Zoom (longshot) | D-pad right | First / third person |
| View | Restart run | Start | Pause menu (also Respawn and Infinite energy) |
| D-pad up | Show controls | D-pad down | Clear builds |

Menus: d-pad or left stick, A select, B back. Rumble is on by default (hard landings, launches,
the ultimate, course gates and the finish). Aim assist (Off / Light / Strong, Light by default,
controller only) moves a near miss onto its target when an ability fires, and slows and gently
draws the right stick near a target: high rock and walls for Water, ice for Fire and Earth,
water for Ice.

With a controller, A on a text field (your name, an address) opens an on-screen keyboard: A types,
X deletes, Y switches capitals, B or DONE closes it. On a real keyboard you just type.

Every button can be changed on the Controls page (CONTROLLER tab, two per action). Look
sensitivity, dead zone, invert, aim assist and vibration (with strength) are in Settings, CONTROLLER tab; every
sensitivity (mouse, controller, zoomed in) is also in the first tab, SENSITIVITY. The default layout
is the table in `scripts/input/pad_table.gd`; turn speeds and the response curve are at the top
of `scripts/player.gd`. `tools/controller_check.gd` tests all of it with made-up controller events.

The game opens on a home screen: pick a hero, a skin and a map, change settings and key
bindings, then Play. Esc in the game opens the pause menu, which also
has **Change map** (M goes straight to the next one); it is greyed out online, where everybody plays
on the host's map, and in the tutorials. Settings are kept in
`user://settings.cfg`. The title card (b) is the default home
screen; `-- --hometheme=a|b|c` tries the three looks (`MENU_ROW` in `scripts/ui/home/home.gd` picks
one of three button layouts for the title card). The first Play offers the tutorial once. direct-launch
flags (`--solo`, `--host`, `--join=`, `--map=`, `--selftest`, `--run=`) skip the home screen.

**Tutorial** on the home screen teaches the chosen hero step by step: do the thing to go on, hold
Tab (View on a controller) to skip a step. It runs on its own small map, the Practice Court
(`scripts/world/training/world.gd`, not in the map list): falling off puts you back at the lesson.
`-- --tutorial` or `-- --tutorial=fire` starts one directly. The words (each hero teaches in their
own voice) and the order of the steps are in `scripts/tutorial/steps.gd`.

## Updates

The game looks for a newer release on this repository's GitHub page when the home screen opens (at most every
30 minutes, never in a game; Settings, GAME turns it off and has CHECK NOW). UPDATE downloads it, checks its
size and SHA-256, closes the game, installs and opens it again; if anything fails the old version stays. Settings
and progress are in `user://` and are not touched. Code: `scripts/update/`. Copies run from the project say
version "dev" and never update.

A release needs an entry in `scripts/update/whatsnew.json` (players read it in the game), then
`tools/build_installer.ps1 -Version X.Y.Z`, then a GitHub release `vX.Y.Z` with the setup, the zip, both under the
names the script gives them, and the text in `release-notes-X.Y.Z.md`.
Checks: `tools/update_check.gd` (finding and downloading, with a stand-in server) and `tools/update_swap_check.ps1`
(installing and putting the old version back).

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

F1 (or Play Together in the pause menu) opens the menu again at any time (leave, stop hosting, see who is in). The game does not
pause while the menu is open: your character keeps falling or sliding, it just takes no input.
If the host leaves, everyone drops back to solo play and keeps what was built; any of them can
host a new game. Everybody plays on the host's map (a guest on another map switches to it
when joining; the map cannot be changed in the middle of a game). Built terrain is shared: what one player builds, everyone can stand on, melt,
freeze or break. Time trials stay personal: each player races their own clock, and restarting
a run only clears your own builds. Two players with the
same name show as "Sam" and "Sam (2)". Play Together is closed while a tutorial is running (F1 says
so): finish or leave the tutorial first. With many players building at once the host keeps the
world at the 220-piece cap by breaking the oldest pieces.

For testing: `-- --host`, `-- --join=IP[:port]`, `--name=X`, `--port=N` (for hosting, and for
joining when the address has no port), `--solo` (skip the menu), `--noupnp`. A bad connection
can be simulated per copy with `--netlag=MS --netjitter=MS --netloss=PERCENT` (applied to
everything that copy sends).

## Status

Early prototype. Art direction is "Line & Wash" (ink outlines over flat colour washes).
Characters are modelled by script in Blender (`tools/*_build.py`).
