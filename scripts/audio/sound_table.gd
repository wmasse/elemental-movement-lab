extends RefCounted
## Every sound in the game, in one place. Nothing else names an audio file.
##
## TO SWAP A SOUND: overwrite its file in assets/audio/ (same name), or change `f` on its line
## here. To silence one, delete its line (an unknown sound name is simply not played).
## .wav for short one-shots, .ogg for loops; mono for anything that plays at a place in the
## world. `python tools/audio_check.py <folder>` measures the files after a change.
##
## Per sound:
##   f      file in assets/audio/. With `n`, a pattern: "step_%d.wav", n = 4 -> step_1 .. step_4,
##          played in shuffled order so the same take is never heard twice in a row
##   vol    dB, the level in the mix (0 = as loud as the file is)
##   pitch  random pitch change per play, as a fraction either way (default 0.04 = +-4 %)
##   vary   random volume change per play, dB either way (default 1)
##   bus    "SFX" (default), "UI", "Ambience" or "Music"
##   reach  3D only: metres within which it is at full volume; it falls off beyond (default 16)
##   far    3D only: metres beyond which it is not played at all (default 140)
##   gap    shortest time between two plays of this sound, seconds (default 0.04)
##   prio   when every voice is busy a sound may only cut off one of equal or lower prio (default 1)
##   duck   seconds for which this sound pushes the wind, ambience and music down (default 0)
##   loop   true for sounds that run until stopped; `rise` / `out` are their fade-in and fade-out times in seconds
##   bed    true for the loops that `duck` pushes down

const DIR := "res://assets/audio/"
const TRIM_DB := 3.0             # overall level: added to every sound (the one knob for "everything louder / quieter")
const REMOTE_DB := -5.0          # other players' sounds are this much quieter than your own
const DUCK_DB := -7.0            # how far `duck` pushes the beds down
const VOICES_3D := 20            # one-shot voices placed in the world
const VOICES_2D := 12            # one-shot voices that are not placed (your own body, UI)

const SOUNDS := {
	# ---- moving
	"step_sand": {f = "step_sand_%d.wav", n = 4, vol = -11.0, pitch = 0.08, vary = 2.0, reach = 9.0, far = 60.0, prio = 0},
	"step_stone": {f = "step_stone_%d.wav", n = 4, vol = -12.0, pitch = 0.08, vary = 2.0, reach = 9.0, far = 60.0, prio = 0},
	"step_earth": {f = "step_earth_%d.wav", n = 4, vol = -10.0, pitch = 0.08, vary = 2.0, reach = 9.0, far = 60.0, prio = 0},
	"step_ice": {f = "step_ice_%d.wav", n = 4, vol = -13.0, pitch = 0.08, vary = 2.0, reach = 9.0, far = 60.0, prio = 0},
	"step_water": {f = "step_water_%d.wav", n = 4, vol = -11.0, pitch = 0.08, vary = 2.0, reach = 9.0, far = 60.0, prio = 0},
	"splash": {f = "splash_%d.wav", n = 2, vol = -8.0, pitch = 0.08, reach = 12.0, far = 80.0},
	"wade_loop": {f = "wade_loop.ogg", vol = -12.0, loop = true, rise = 0.12, out = 0.2, reach = 10.0, far = 70.0},
	"jump": {f = "jump_%d.wav", n = 2, vol = -10.0, pitch = 0.06, reach = 10.0, far = 70.0},
	"land_soft": {f = "land_soft_%d.wav", n = 2, vol = -8.0, pitch = 0.06, reach = 10.0, far = 70.0},
	"land_hard": {f = "land_hard_%d.wav", n = 2, vol = -5.0, pitch = 0.05, reach = 14.0, far = 100.0},
	"slide_start": {f = "slide_start.wav", vol = -9.0, pitch = 0.06, reach = 10.0, far = 70.0},
	"slide_loop": {f = "slide_loop.ogg", vol = -10.0, loop = true, out = 0.18, reach = 10.0, far = 70.0},
	"ice_skate_loop": {f = "ice_skate_loop.ogg", vol = -13.0, loop = true, out = 0.25, reach = 10.0, far = 70.0},
	"wind_low_loop": {f = "wind_low_loop.ogg", vol = -3.0, loop = true, bed = true, rise = 0.3, out = 0.5},
	"wind_high_loop": {f = "wind_high_loop.ogg", vol = -8.0, loop = true, bed = true, rise = 0.3, out = 0.5},
	"el_switch": {f = "el_switch.wav", vol = -9.0, pitch = 0.0},
	"respawn": {f = "tt_restart.wav", vol = -9.0, pitch = 0.0, gap = 0.3},

	# ---- thrown up by your own ability (the plain jump is not played for these)
	"launch_earth": {f = "launch_earth.wav", vol = -6.0, pitch = 0.06, reach = 14.0, far = 110.0, gap = 0.3},
	"launch_water": {f = "launch_water.wav", vol = -7.0, pitch = 0.06, reach = 14.0, far = 110.0, gap = 0.3},
	"launch_fire": {f = "launch_fire.wav", vol = -7.0, pitch = 0.06, reach = 14.0, far = 110.0, gap = 0.3},

	# ---- earth
	"earth_build": {f = "earth_build_%d.wav", n = 2, vol = -5.0, pitch = 0.07, gap = 0.06, reach = 18.0},
	"earth_slam_start": {f = "earth_slam_start.wav", vol = -7.0},
	"earth_slam_loop": {f = "earth_slam_loop.ogg", vol = -8.0, loop = true, rise = 0.1, out = 0.08},
	"earth_slam_land": {f = "earth_slam_land.wav", vol = -1.0, prio = 2, duck = 0.5, reach = 26.0, far = 220.0},
	"earth_chip": {f = "earth_chip_%d.wav", n = 3, vol = -8.0, pitch = 0.08, gap = 0.08, prio = 0, reach = 14.0, far = 90.0},
	"earth_crumble": {f = "earth_crumble_%d.wav", n = 2, vol = -8.0, pitch = 0.08, gap = 0.08, reach = 16.0},

	# ---- ice
	"ice_trail_start": {f = "ice_trail_start.wav", vol = -9.0},
	"ice_trail_loop": {f = "ice_trail_loop.ogg", vol = -11.0, loop = true, rise = 0.15, out = 0.25, reach = 12.0, far = 90.0},
	"ice_trail_end": {f = "ice_trail_end.wav", vol = -11.0},
	"ice_dash": {f = "ice_dash.wav", vol = -6.0},
	"ice_wall": {f = "ice_wall.wav", vol = -6.0, reach = 18.0},
	"ice_sheet": {f = "ice_sheet.wav", vol = -7.0, reach = 18.0},
	"ice_shatter": {f = "ice_shatter_%d.wav", n = 2, vol = -7.0, pitch = 0.08, gap = 0.07, reach = 18.0},
	"ice_melt": {f = "ice_melt.wav", vol = -8.0, pitch = 0.08, gap = 0.1, reach = 16.0},
	"ice_freeze": {f = "ice_freeze.wav", vol = -7.0, pitch = 0.06, gap = 0.1, reach = 16.0},
	"ice_fade": {f = "ice_fade.wav", vol = -14.0, pitch = 0.12, gap = 0.22, prio = 0, reach = 10.0, far = 60.0},
	"steam_hiss": {f = "steam_hiss.wav", vol = -8.0, pitch = 0.08, gap = 0.1, reach = 16.0},

	# ---- air
	"air_jump": {f = "air_jump_%d.wav", n = 2, vol = -6.0, pitch = 0.07},
	"air_dash": {f = "air_dash.wav", vol = -5.0},
	"air_glide_start": {f = "air_glide_start.wav", vol = -9.0},
	"air_glide_loop": {f = "air_glide_loop.ogg", vol = -9.0, loop = true, rise = 0.25, out = 0.3, reach = 12.0, far = 90.0},
	"air_glide_end": {f = "air_glide_end.wav", vol = -12.0},
	"air_updraft_cast": {f = "air_updraft_cast.wav", vol = -6.0, reach = 18.0},
	"air_updraft_loop": {f = "air_updraft_loop.ogg", vol = -9.0, loop = true, rise = 0.4, reach = 14.0, far = 80.0},

	# ---- fire
	"fire_jet_start": {f = "fire_jet_start.wav", vol = -6.0, gap = 0.12},
	"fire_jet_loop": {f = "fire_jet_loop.ogg", vol = -7.0, loop = true, rise = 0.08, out = 0.18, reach = 16.0, far = 120.0},
	"fire_jet_end": {f = "fire_jet_end.wav", vol = -11.0, gap = 0.12},
	"fire_hover_loop": {f = "fire_hover_loop.ogg", vol = -8.0, loop = true, rise = 0.1, out = 0.2, reach = 14.0, far = 100.0},
	"fire_burn_start": {f = "fire_burn_start.wav", vol = -4.0, prio = 2},
	"fire_burn_loop": {f = "fire_burn_loop.ogg", vol = -6.0, loop = true, rise = 0.05, out = 0.2, reach = 18.0, far = 140.0},
	"fire_blast": {f = "fire_blast.wav", vol = -2.0, pitch = 0.06, prio = 2, duck = 0.4, reach = 24.0, far = 220.0},

	# ---- water
	"water_cast": {f = "water_cast.wav", vol = -7.0, pitch = 0.07},
	"water_attach": {f = "water_attach.wav", vol = -7.0, pitch = 0.07},
	"water_swing_loop": {f = "water_swing_loop.ogg", vol = -11.0, loop = true, rise = 0.12, out = 0.15, reach = 12.0, far = 90.0},
	"water_zip_loop": {f = "water_zip_loop.ogg", vol = -9.0, loop = true, rise = 0.1, out = 0.15, reach = 12.0, far = 90.0},
	"water_release": {f = "water_release.wav", vol = -8.0, pitch = 0.07},
	"water_geyser": {f = "water_geyser.wav", vol = -4.0, prio = 2, reach = 22.0, far = 180.0},
	"water_puddle": {f = "water_puddle.wav", vol = -9.0, pitch = 0.08, gap = 0.1, reach = 14.0},

	# ---- ultimates
	"ult_ready": {f = "ult_ready.wav", vol = -6.0, pitch = 0.0, prio = 2},
	"ult_start_earth": {f = "ult_start_earth.wav", vol = -1.0, pitch = 0.0, prio = 2, duck = 0.8, reach = 30.0, far = 260.0},
	"ult_start_ice": {f = "ult_start_ice.wav", vol = -1.0, pitch = 0.0, prio = 2, duck = 0.8, reach = 30.0, far = 260.0},
	"ult_start_air": {f = "ult_start_air.wav", vol = -1.0, pitch = 0.0, prio = 2, duck = 0.8, reach = 30.0, far = 260.0},
	"ult_start_fire": {f = "ult_start_fire.wav", vol = -1.0, pitch = 0.0, prio = 2, duck = 0.8, reach = 30.0, far = 260.0},
	"ult_start_water": {f = "ult_start_water.wav", vol = -1.0, pitch = 0.0, prio = 2, duck = 0.8, reach = 30.0, far = 260.0},
	"ult_loop": {f = "ult_loop.ogg", vol = -14.0, loop = true, rise = 0.5, out = 0.4, reach = 20.0, far = 160.0},   # the same drone under all five
	"ult_loop_earth": {f = "ult_loop_earth.ogg", vol = -6.0, loop = true, rise = 0.25, out = 0.5, reach = 26.0, far = 200.0},
	"ult_loop_ice": {f = "ult_loop_ice.ogg", vol = -10.0, loop = true, rise = 0.4, out = 0.6, reach = 20.0, far = 160.0},
	"ult_loop_air": {f = "ult_loop_air.ogg", vol = -8.0, loop = true, rise = 0.5, out = 0.6, reach = 24.0, far = 200.0},
	"ult_loop_fire": {f = "ult_loop_fire.ogg", vol = -8.0, loop = true, rise = 0.15, out = 0.25, reach = 24.0, far = 200.0},
	"ult_loop_water": {f = "ult_loop_water.ogg", vol = -9.0, loop = true, rise = 0.4, out = 0.5, reach = 20.0, far = 160.0},
	"ult_guard": {f = "ult_guard.wav", vol = -6.0, gap = 0.2, reach = 18.0},
	"ult_water_throw": {f = "ult_water_throw.wav", vol = -7.0, pitch = 0.06, reach = 16.0},             # an arm thrown
	"ult_water_latch": {f = "ult_water_latch.wav", vol = -6.5, pitch = 0.05, reach = 20.0, far = 180.0},   # it grips
	"ult_water_haul": {f = "ult_water_haul.ogg", vol = -9.0, loop = true, rise = 0.08, out = 0.18, reach = 16.0, far = 130.0},
	"ult_water_slam": {f = "ult_water_slam.wav", vol = -6.0, pitch = 0.05, gap = 0.15, reach = 22.0, far = 180.0},
	"ult_end": {f = "ult_end.wav", vol = -7.0, pitch = 0.0, reach = 20.0},
	"ult_fire_apex": {f = "ult_fire_apex.wav", vol = -7.0, pitch = 0.0, reach = 24.0, far = 220.0},
	"ult_fire_dive": {f = "ult_fire_dive.wav", vol = -4.0, pitch = 0.0, prio = 2, reach = 24.0, far = 220.0},
	"ult_impact": {f = "ult_impact.wav", vol = 0.0, pitch = 0.0, prio = 2, duck = 1.0, reach = 40.0, far = 400.0},

	# ---- weapons and chests (tools/weapon_audio.py). "_far": the same gun from across the map.
	# A shot has little `pitch`: its takes are different recordings already.
	"wpn_sidearm_fire": {f = "weapons/wpn_sidearm_fire_%d.wav", n = 5, vol = -4.0, pitch = 0.02, vary = 0.6, gap = 0.02, prio = 2, reach = 22.0, far = 200.0},
	"wpn_sidearm_fire_far": {f = "weapons/wpn_sidearm_fire_far_%d.wav", n = 4, vol = -5.0, pitch = 0.03, gap = 0.03, prio = 1, reach = 44.0, far = 400.0},
	"wpn_sidearm_reload": {f = "weapons/wpn_sidearm_reload.wav", vol = -10.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_sidearm_equip": {f = "weapons/wpn_sidearm_equip.wav", vol = -10.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_repeater_fire": {f = "weapons/wpn_repeater_fire_%d.wav", n = 6, vol = -6.5, pitch = 0.025, vary = 0.6, gap = 0.02, prio = 2, reach = 20.0, far = 200.0},
	"wpn_repeater_fire_far": {f = "weapons/wpn_repeater_fire_far_%d.wav", n = 4, vol = -7.5, pitch = 0.03, gap = 0.03, prio = 1, reach = 40.0, far = 400.0},
	"wpn_repeater_reload": {f = "weapons/wpn_repeater_reload.wav", vol = -9.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_repeater_equip": {f = "weapons/wpn_repeater_equip.wav", vol = -7.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_scatter_fire": {f = "weapons/wpn_scatter_fire_%d.wav", n = 5, vol = -3.5, pitch = 0.02, vary = 0.6, gap = 0.02, prio = 2, reach = 26.0, far = 200.0, duck = 0.25},
	"wpn_scatter_fire_far": {f = "weapons/wpn_scatter_fire_far_%d.wav", n = 4, vol = -4.5, pitch = 0.03, gap = 0.03, prio = 1, reach = 52.0, far = 400.0},
	"wpn_scatter_reload": {f = "weapons/wpn_scatter_reload.wav", vol = -9.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_scatter_equip": {f = "weapons/wpn_scatter_equip.wav", vol = -9.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_longshot_fire": {f = "weapons/wpn_longshot_fire_%d.wav", n = 5, vol = -2.5, pitch = 0.015, vary = 0.6, gap = 0.02, prio = 2, reach = 32.0, far = 200.0, duck = 0.35},
	"wpn_longshot_fire_far": {f = "weapons/wpn_longshot_fire_far_%d.wav", n = 4, vol = -3.5, pitch = 0.03, gap = 0.03, prio = 1, reach = 64.0, far = 400.0},
	"wpn_longshot_reload": {f = "weapons/wpn_longshot_reload.wav", vol = -7.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_longshot_equip": {f = "weapons/wpn_longshot_equip.wav", vol = -7.0, pitch = 0.0, reach = 9.0, far = 50.0},
	"wpn_melee": {f = "weapons/wpn_melee_%d.wav", n = 3, vol = -7.0, pitch = 0.05, reach = 12.0, far = 60.0},
	"wpn_melee_hit": {f = "weapons/wpn_melee_hit_%d.wav", n = 3, vol = -3.0, pitch = 0.04, prio = 2, reach = 16.0, far = 90.0},
	"wpn_dry": {f = "weapons/wpn_dry_%d.wav", n = 2, vol = -5.0, reach = 8.0, far = 40.0},
	"wpn_hit": {f = "weapons/wpn_hit_%d.wav", n = 3, vol = -6.0, pitch = 0.02, vary = 0.4, gap = 0.03, prio = 2},
	"wpn_hit_heavy": {f = "weapons/wpn_hit_heavy_%d.wav", n = 2, vol = -9.0, pitch = 0.02, vary = 0.4, prio = 2},
	"wpn_elim": {f = "weapons/wpn_elim.wav", vol = -6.0, pitch = 0.0, vary = 0.0, prio = 3, duck = 0.6},
	"wpn_hurt": {f = "weapons/wpn_hurt_%d.wav", n = 2, vol = -7.0, prio = 3, duck = 0.3},
	"wpn_whiz": {f = "weapons/wpn_whiz_%d.wav", n = 4, vol = -9.0, pitch = 0.08, gap = 0.06, reach = 6.0, far = 30.0},
	"chest_open": {f = "weapons/chest_open.wav", vol = -6.0, pitch = 0.03, prio = 2, reach = 16.0, far = 120.0},
	"chest_hum": {f = "weapons/chest_hum.wav", vol = -15.0, loop = true, rise = 0.5, out = 0.6, reach = 4.0, far = 26.0},

	# ---- time trial
	"tt_start": {f = "tt_start.wav", vol = -6.0, pitch = 0.0, bus = "UI", prio = 2},
	"tt_gate": {f = "tt_gate.wav", vol = -7.0, pitch = 0.0, bus = "UI", prio = 2},
	"tt_split_ahead": {f = "tt_split_ahead.wav", vol = -8.0, pitch = 0.0, bus = "UI"},
	"tt_split_behind": {f = "tt_split_behind.wav", vol = -9.0, pitch = 0.0, bus = "UI"},
	"tt_finish": {f = "tt_finish.wav", vol = -4.0, pitch = 0.0, bus = "UI", prio = 2, duck = 1.2},
	"tt_medal_gold": {f = "tt_medal_gold.wav", vol = -4.0, pitch = 0.0, bus = "UI", prio = 2, duck = 1.2},
	"tt_medal_silver": {f = "tt_medal_silver.wav", vol = -5.0, pitch = 0.0, bus = "UI", prio = 2, duck = 1.0},
	"tt_medal_bronze": {f = "tt_medal_bronze.wav", vol = -6.0, pitch = 0.0, bus = "UI", prio = 2, duck = 0.8},
	"tt_best": {f = "tt_best.wav", vol = -5.0, pitch = 0.0, bus = "UI", prio = 2},
	"tt_restart": {f = "tt_restart.wav", vol = -9.0, pitch = 0.0, bus = "UI", gap = 0.3},

	# ---- menus
	"ui_move": {f = "ui_move.wav", vol = -12.0, pitch = 0.0, vary = 0.0, bus = "UI", gap = 0.05, prio = 0},
	"ui_select": {f = "ui_select.wav", vol = -8.0, pitch = 0.0, vary = 0.0, bus = "UI"},
	"ui_back": {f = "ui_back.wav", vol = -8.0, pitch = 0.0, vary = 0.0, bus = "UI"},

	# ---- the bed under everything
	"amb_sunwash": {f = "amb_sunwash.ogg", vol = -6.0, loop = true, bed = true, bus = "Ambience", rise = 2.0, out = 2.0},
	"amb_duskwater": {f = "amb_duskwater.ogg", vol = -7.0, loop = true, bed = true, bus = "Ambience", rise = 2.0, out = 2.0},
	"amb_cloudrest": {f = "amb_cloudrest.ogg", vol = -7.0, loop = true, bed = true, bus = "Ambience", rise = 2.0, out = 2.0},
}

## Map id (scripts/world/maps.gd) -> ambience loop, and the footstep used on that map's own ground.
## "" is any map not listed (and the grey test level).
const AMBIENCE := {"sunwash": "amb_sunwash", "duskwater": "amb_duskwater", "cloudrest": "amb_cloudrest", "": "amb_sunwash"}
const GROUND_STEP := {"sunwash": "step_sand", "duskwater": "step_stone", "cloudrest": "step_stone", "": "step_stone"}
## Footstep on built surfaces (player.surface).
const SURFACE_STEP := {"earth": "step_earth", "ice": "step_ice", "water": "step_water"}
## Water that belongs to a map (built puddles say so themselves, as player.surface). y: height of
## its surface; at + r: a round pool, without them everywhere on the map that lies below y.
const MAP_WATER := {
	"duskwater": {y = 0.0},
	"sunwash": {y = -0.42, at = Vector2(-55.0, 95.0), r = 19.5},
}
## The music (played by music.gd): which theme of MUSIC below, or "" for none.
const MUSIC_PICK := "B"
## Each theme has a loop for the home screen and one to play under the game's sounds. The files are
## written by tools/music_synth.py; vol as above (the in-game ones sit well below the effects).
## Two more themes, A and C, are kept there as scores only. To use one: render it into
## assets/audio/ (see the top of that script) and give it a line here like B's.
const MUSIC := {
	"B": {home = {f = "music_b_home.ogg", vol = -8.0}, game = {f = "music_b_game.ogg", vol = -13.0}},   # "Downhill": driving synths and drums
}
const MUSIC_RISE := 2.5          # s to fade in, and to fade out, when the song changes
const MUSIC_OUT := 2.5

## What a kit is doing (the "mode" of its vis()), as "<element>:<mode>" -> one-shot when it starts, loop
## while it lasts, one-shot when it ends. Any of the three may be left out.
const MODES := {
	"earth:slam": {start = "earth_slam_start", loop = "earth_slam_loop"},
	"ice:trail": {start = "ice_trail_start", loop = "ice_trail_loop", stop = "ice_trail_end"},
	"air:glide": {start = "air_glide_start", loop = "air_glide_loop", stop = "air_glide_end"},
	"fire:jet": {start = "fire_jet_start", loop = "fire_jet_loop", stop = "fire_jet_end"},
	"fire:hover": {loop = "fire_hover_loop", stop = "fire_jet_end"},
	"fire:burn": {start = "fire_burn_start", loop = "fire_burn_loop", stop = "fire_jet_end"},
	"water:swing": {start = "water_cast", loop = "water_swing_loop", stop = "water_release"},
	"water:zip": {start = "water_attach", loop = "water_zip_loop", stop = "water_release"},
}

## One-shot ability effects (player.fx_event), as "<element>:<what>" -> sound. `at` is the index
## of the argument holding the world position to play it at (without it: at the player).
const FX := {
	"earth:slam": {ev = "earth_slam_land", at = 0},
	"ice:dash": {ev = "ice_dash"},
	"air:jump": {ev = "air_jump"},
	"air:dash": {ev = "air_dash"},
	"fire:blast": {ev = "fire_blast", at = 0},
	"water:geyser": {ev = "water_geyser", at = 0},
	"fire:ult_apex": {ev = "ult_fire_apex"},
	"fire:ult_dive": {ev = "ult_fire_dive"},
	"fire:ult_impact": {ev = "ult_impact", at = 0},
}

## A piece was built, as "<element>:<kind>" -> sound at the piece. (Ice path pieces are left
## out on purpose: there are several a second and the trail loop already covers them.)
const BUILT := {
	"earth:pillar": "earth_build", "earth:ramp": "earth_build", "earth:step": "earth_chip",
	"ice:wall": "ice_wall", "ice:sheet": "ice_sheet",
	"water:puddle": "water_puddle",
	"air:updraft": "air_updraft_cast",
}
## The loop an updraft column makes for as long as it stands.
const UPDRAFT_LOOP := "air_updraft_loop"

## A piece went away, as "<element>:<how>". how: "melt" (fire melted it), "fade" (its time ran
## out) or "break" (anything else: shattered, crumbled, boiled off).
const BROKEN := {
	"ice:melt": "ice_melt", "ice:break": "ice_shatter", "ice:fade": "ice_fade",
	"earth:break": "earth_crumble", "earth:fade": "earth_crumble",
	"water:break": "steam_hiss",
}
## A puddle froze over.
const FROZE := "ice_freeze"

## Thrown upward by your own ability, per element: the accent, and the effect event that must have
## come just before ("" = none needed: earth pillars, slam bounces and the end of Stone Tide).
const LAUNCH := {
	"earth": {ev = "launch_earth", after = ""},
	"water": {ev = "launch_water", after = "geyser"},
	"fire": {ev = "launch_fire", after = "blast"},
}

## Pitch of the shared ultimate loop and the element-switch sound, per element.
const ELEMENT_PITCH := {"earth": 0.8, "ice": 1.26, "air": 1.12, "fire": 1.0, "water": 0.9}
