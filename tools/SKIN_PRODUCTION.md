# Building a skin

One skin = one agent = its own files. Nothing shared is edited: a skin is in the game as soon as
`scripts/skins/<element>/<id>/skin.gd` exists. Its line in `scripts/skins/registry.gd` is already there,
in a fixed order (the position is the number players send each other: never reorder, never remove).

**The bar.** A new person, not new colours: new outline, new outfit, new prop, every ability and the
ultimate redrawn, its own sounds, a moving part that reacts, an intro. And still, at 40 m, obviously
the same hero and the same element. `winding_down` (ice) and `totality` (fire) are the two finished
examples: read both folders and both build scripts first, they are the quickest way in.

## Files

| File | What |
|---|---|
| `tools/skin_<id>_build.py` | Blender script: the body parts |
| `tools/skin_<id>_audio.py` | the sounds |
| `assets/skins/<id>/` | `<id>.glb`, sounds, `card_<section>.png`, `clip_<section>.ogv` (all made by tools) |
| `scripts/skins/<element>/<id>/skin.gd` | the skin: what it swaps, colours, hooks, words (extends `scripts/skins/skin.gd`: every field is explained there) |
| `.../rig.gd` | moving extras, one per wearer (extends `scripts/skins/rig.gd`) |
| `.../fx.gd`, `.../*.gdshader` | its effects |

Do not edit: `scripts/characters/`, the hero `.glb` files, `tools/hero_lib.py`, `scripts/looks/`,
`scripts/net/`, the registry, another skin's folder. If a hook is missing, say so in your report.

Commands below use `godot` for the Godot 4.8 console program and `blender` for Blender 5.3.

## Steps

**1. Decide the picture.** From the work list below and the concept sheet, write three lines: the
outline change you can see from behind at 10 m, the one prop that moves, and what each ability becomes.
The player sees the back of the hero all the time: design the back first.

**2. Body.** `blender -b -P tools/skin_<id>_build.py -- <preview folder>` (`--noexport` to only look).
- `import skin_lib as S`, `S.begin("ice", PAL, "xx_")` reads the skeleton out of the hero's own .glb, so
  the parts always fit. `PAL` is the list of materials; give them a two-letter prefix.
- `H.group("torso")` and so on, then `Part(...)` shapes from `tools/hero_lib.py`. Groups: torso, head, arms,
  legs, back, prop, cloth. Extra groups are fine (mythic parts: `headB`, `headC`).
- `S.piece("key", "chest", pivot)`: a loose piece on that bone which the rig script turns.
- `S.finish("<id>")` bakes occlusion, makes the ink hull and the `<Hero>_Shadow` shadow model of YOUR outline,
  and exports. The hero's own shadow model is switched off as soon as a skin model is worn.
- Skin to the hero's bones, hands included: `index_a/b_<R|L>`, `fingers_a/b_<R|L>`, `thumb_a/b_<R|L>` (`H.hand2`
  does it). A face that should act goes on `eye_R/L`, `brow_R/L`, `mouth`, `jaw` where the hero has them
  (`scripts/characters/face.gd` moves them: blinks, effort, joy). Leave them out and the mask is simply still.
- Cloth goes on the hero's own cloth bones, or it will not move.
- Blue in the vertex colours is painted fold shading. Useful material options in `shade`: `gloss`, `gloss_size`,
  `glow`, `rim`, `metal`, `paint_depth`, `ao` (`Style.wash_ex`).
- Budget: at most about 70,000 triangles plus hull, 12 materials, 4 MB.
- Bevel everything, layer it, and look at the previews from behind, at three quarters and at the face.

**3. skin.gd.** `replaces` lists the hero groups that come off. Colours go in by name, nothing is hunted
down in shaders by hand:
- `palette`: shader colour names of the element (`const vec3 C_MINT`, `uniform ... : source_color`), for all its shaders;
  `palette_in["ripple"]`: the same for one shader file.
- `colors`: colour constants of the effect scripts (fire: `COLORS` in `looks/fire/fire_fx.gd` and `looks/ult_fire/phoenix.gd`,
  earth: `INK CREAM SAGE`); `values`: lists (`PALETTE DUST CHIP`, earth).
- `shaders["ice_path"] = ".../ice_path.gdshader"`: your own shader instead. Copy the normal one and keep its uniforms,
  because the effect script goes on setting them. Shader `const`s are linear, `palette` is as you see it.

**4. Effects.** Four kinds of hook, all virtual functions in `skin.gd`:

| Hook | For | Names |
|---|---|---|
| `effect(what, fx, p, args)` return true = I drew it | one-shots | `ice:` frame dash wall sheet broken ult_start ult_end; `fire:` ignite burn blast ult_start ult_apex ult_dive ult_impact; `earth:` cast build slam crumble; `air:` jump dash; `water:` ring |
| `made(what, node)` add children to it | things that last | `earth:pillar earth:ramp ice:path ice:wall ice:sheet water:puddle air:updraft` (pieces), `fire:kit water:kit water:geyser`, `<element>:ult` |
| `mesh(what, size, variant)` | the piece itself | `ice_wall`, `earth_pillar` |
| `ramp_mesh(size, up, base, variant)` | the ramp | |

- `args` are those of the normal function: look it up in `scripts/looks/`. For earth, air and water `p` is null and `fx` is
  the node to add to. In `ramp_mesh`, the collision is the box `size`: stay within it.
- `frame` is called every frame; `made` for a piece can be called dozens of times a second (ice path, ultimates): share
  meshes and materials, no lights, no particles nodes there. An extra node lives and dies with the piece.
- Shared meshes and materials may be static, keyed by the skin's `key`. Never keep a Node in a static variable.
- Sizes, collision, timing and ranges never change.
- Free what you spawn: a one-shot ends itself (see `fx.gd` of both skins).

**5. rig.gd.** `move()` runs after the hero's pose: `speed`, `mode`, `ult`, `charge`, `t` are ready; `turn_piece`, `turn_bone`.
`event(what, args)` gets the casts. `intro_t` runs while the intro plays on the skins page: start from a strange pose, end in the
normal stance. `skin.intro_time`, `skin.intro_sound`.

**6. Sounds.** `python tools/skin_<id>_audio.py` (6 to 12 sounds, `tools/audio_synth.py` building blocks). `sounds["ice_dash"] = {"f": path, "vol": -6.0}`;
names are in `scripts/audio/sound_table.gd`; whatever you leave out is the normal sound. Two takes: `"f": "..._%d.wav", "n": 2`.
`motion` is a loop whose pitch and loudness follow speed.

**7. Look, fix, look.**
```
godot --headless --path . --import
godot --path . --fixed-fps 60 -- --run=res://tools/skin_check.gd --map=sunwash --nopickups --el=<element> --skin=<N> --out=<folder>
      [--only=figure,path,ult] [--cards]
```
N = 3 + the place in the element's list (0 normal, 1-2 dyes, 3-6 legendary, 7 mythic). It photographs the figure, every ability and
the ultimate from the player's camera and from the side. Open every picture. Expect five to ten rounds.
`--cards` at the end writes the pictures for the skins page; list them in `previews`, then run `--import` again.

**7b. Moving pictures.** When the effects are final, one command films every ability and the ultimate for the skins page:
```
godot --path . --fixed-fps 60 -- --run=res://tools/skin_check.gd --map=sunwash --nopickups --el=<element> --skin=<N> --out=<folder> --clips
      [--only=ult]
godot --headless --path . --import
```
- It writes `assets/skins/<id>/clip_<section>.ogv` (Theora, 576x384, 30 pictures a second, no sound, 1 to 4 s, loops). Nothing to add in
  `skin.gd`: the page plays `clip_x.ogv` over `card_x.png`. A skin without clips goes on showing its still pictures.
- It needs `ffmpeg` with libtheora on the PATH (only to make them, not to play them). About a minute and 2 to 2.5 MB a skin.
- The single frames stay in `<folder>/clip_<id>_<section>/`: look through them. Lengths and cameras are in `CLIPS` in `tools/skin_check.gd`;
  an ability that needs another view for one element gets its own line, `"<section>_<element>"`.
- Film again after every change to the look.

**8. Verify.**
```
godot --path . -- --home --run=res://tools/skin_page_check.gd --el=<element> --skin=<N> --out=<folder>
godot --path . -- --run=res://tools/skin_mp_check.gd --map=sunwash --nopickups --noupnp --port=<your port> --out=<folder> --tag=x1 --role=a --el=<element> --skin=<N>
godot ... the same with --role=b --el=fire --skin=3          (start both; once more with --simple, once with --late, each with a new --tag)
godot --path . -- --run=res://tools/skin_crowd_check.gd --map=sunwash --nopickups --noupnp --port=<your port> --els=<element> --skins=0,<N> --out=<folder>
godot --headless --path . -- --selftest --map=<sunwash|duskwater|cloudrest|training>      and  -- --selftest --greybox
```

## Checklist

- [ ] The outline from behind is new, and the "always keeps" line of the hero is still true
- [ ] Every group of the hero is replaced or chosen to stay; no bare piece of the old outfit
- [ ] Feet, hands and neck join without gaps when running, sliding, diving and in the ultimate
- [ ] Every ability AND the ultimate: nothing left in the normal colours (look at the small things: ground ripples, rings, trails, droplets, scorch marks)
- [ ] The element reads at once in the other players' view; dark effects have a bright edge on dark ground
- [ ] Nothing fills the wearer's screen: big effects near the lens fade (`near` in `totality/eclipse.gdshader`), wide back pieces stay under 0.9 m and do not cover the aim point (the camera is 3.8 m behind)
- [ ] Intro starts and ends cleanly; picking another skin halfway leaves nothing behind
- [ ] Built pieces keep the skin on the other machine, also for somebody who joins later (`--late`: compare the two pictures)
- [ ] Clips made last, after the final look; each one plays and loops on the skins page
- [ ] "Simple" shows the body in the skin and the normal effects
- [ ] No errors or warnings in any log; self-tests pass
- [ ] Listened to: no clicks at the ends, loops close, not louder than the normal kit
- [ ] No machine paths or names in any file

**Traps met so far**
- A mesh of the skin is renamed in the tree when the hero has one of the same name: use `rig.parts["Ice_cloth"]`, never the node's name.
- `turn_bone` adds to the hero's pose each frame; do not ask the skeleton for global poses in between (slow).
- The remote copy of a player has no `ult` object: use the rig's `ult`.
- A fresh shader colour that looks washed out is usually a linear / sRGB mix-up.
- The .glb files are read raw by the game. The installer script marks them so; a hand-made export does not and shows no heroes at all.
- Long output paths fail on Windows in the sound writer: `skin_audio.build` already works from inside the folder.
- Air (from Moth Hour): `made("air:updraft", node)` gives the holder; the drawing script with `_hoops` and `_col_mat` is its last child. `made("air:ult", node)` gives the cyclone itself. Exchange a record's mesh, `material_override` and `mat` and the normal script goes on fading and moving it.
- Air: the sails under the arms belong to no group. Exchange `character.mat_membrane` in the rig's `start()` and give it back in `_exit_tree()` (call `super()` there).
- Air: the glide has no effect hook. Its ribbons and wisps come through `shaders` / `palette_in` (`ribbon`); the rest is the rig's (`w_glide`).
- Pieces the rig turns must not be in the baked shadow (it stands still): cut them out of `<Hero>_Shadow` in the build script and let their own mesh cast (`moth_hour/rig.gd` start()).
- `sheet()` with a whole row in one point loses its normal there and a vertex lands at the origin: a black thread from the face to the floor. Start at 10 %.
- Hair-thin teeth and strands turn to solid ink from a few metres away. Model a comb as one plate with a saw edge.
- To film an ultimate from outside as others see it, set `cyclone.own_view = false` first: the wearer's own view is thinned out.

## Mythics

Same files, plus in `skin.gd`:
- `slots = [{"name": "Crown", "choices": ["Mountain", "Temple gate", "Sun disc"]}, ...]`: up to 3 slots, 4 choices.
  `hidden_groups(parts)` returns the groups to hide for a choice (`"headB"`; `"Rig_key"` for a loose piece). Model every choice as its own group.
- `colourways = [{"name": "...", "swatch": [a, b, c]}, ...]`: up to 8. `set_colourway(i)` changes `palette`, `colors`, and `body_colors`
  (`{"mint": Color}`: material names of your .glb). Every colourway is its own skin object, so just overwrite the fields.
- `charge(p, now, delta)` returns the new charge, 0..1, from what the player is doing (`p.velocity`, `p.is_on_floor()`, `p.surface`, `p.el`,
  `p.ult`). It runs on the wearer's machine only; everybody gets it in 16 steps. Read `charge` in the rig and grow, light or add things.
  Notes or counts ("twelve lanterns") are steps of it. For events that are not visible in the player's state, count them in the rig's
  `event()` and leave the number in `player.set_meta("my_count", n)` for `charge` to read.
- The picker on the skins page, saving, and sending parts, colourway and charge are done. Test with `--way=N`
  (2 bits per slot, then the colourway from bit 6: slot 1 second choice and colourway 3 = `1 + (2 << 6)` = 129).

Proven with a stand-in (three colourways, two slots, charge by speed, seen on a second machine). The first real one, White Hart, is
written; its model is built, its code had not been run when this was added. Choices that change effects: `effect` gets `p`, and the parts
are `Worn.parts_of(p.get_meta("skin_parts"))`.

### Recipe for a mythic (from White Hart)

1. **Charge first.** Say in one line what fills it, what keeps it and what loses it, then write `charge()`. The skin object is shared by all
   wearers: memory goes into player metas. Everything else reads `p.get_meta("skin_charge", 0.0)`; on other screens it comes in 16 steps, so
   ease it in the rig. A sudden loss is best seen in the rig as "drawn value far above the charge": that also works for other players.
2. **Model** (`skin_white_hart_build.py`). Always-on groups, then one group per choice (`antA antB antC`), then loose pieces per stage of the
   charge with the pivot where each leaves the one before (scale 0 to 1). The shadow model holds the always-on groups only; the rig switches
   `cast_shadow` on for the chosen ones. Hand choices start with "hand": the first-person arms take those groups along.
3. **Size.** Three choices in three slots came to 5.2 MB. `pack_glb()` in that build script stores colours and weights in 8 bits:
   3.99 MB with the same triangles. Copy it. If that is not enough, thin the Hull meshes of the small pieces.
4. **Rig**: four things at least: the charge, the face (here ears and eyes), a hanging piece, the hands. Lights that follow the charge need
   the wearer's own copy of the material (`_own` in `white_hart/rig.gd`): dressed materials are shared. Particles and sounds only when
   `Worn.of(player) != null`, which is how "Simple" is kept. `player` is null on the home screen: show the full charge there.
5. **Effects**: one idea drawn everywhere (here the hoof and the antler, `hart.gdshaderinc`), and something alive in the dash and the
   ultimate. A crowd is one MultiMesh whose shader does the running (`fx.gd`, `stag.gdshader`). Lasting things hang on the node given to
   `made()`, so they end with it; `ice:ult_end` hands them to a node that frees itself.
6. **Layered sound**: `voices()` in `skin.gd` returns a level per loop every tick. Loops with `"grid": true` start on one shared beat; make them
   the same length. Your own sound names need every key written out (`f vol loop rise out reach far`).
7. **Colourways**: one table with `body` and effect colours; `set_colourway` fills `body_colors`, `palette`, `swatch`, `tint`. No colour
   anywhere else, also not in your shaders (use the palette names).
8. **Test** with `--charge=0`, `0.5`, `1` (holds the charge) and `--way=N` for every colourway and every choice once; then once without
   `--charge`, to see it fill and break.

## Work list

Done: **winding_down**, **totality**. Open: 18 legendaries and 5 mythics. Ids as in `registry.gd`: lower case with underscores.
Suggested first: one per remaining element (Stonebake or Keepwalker, Thousand Folds, Spring Tide), to shake out the earth, air and water hooks,
which have been tested with stand-ins but not yet by a real skin. Then the Night Market set. Mythics last, White Hart first.

Restyling changes looks and sound only. Sizes, collision, timing and ranges stay exactly as they are.

### Odo Karst, earth
Always keeps: square block head, two unequal shoulders, oversized hands, a heavy tool on the back.

**Stonebake** (Night Market, cosy). "The oven has not gone out in thirty years."
- Look: tall cap, loaf shoulders, oven mitts, apron. Crust, flour white, blue check. Prop: bread peel.
- Pillar: stacked loaves. Ramp: one long plank loaf. Slam: flour ring. Stone Tide: a rolling wave of dough that bakes to crust as it passes.
- Sound: crust cracks over the stone hits, an oven-door clank on slam.

**Keepwalker** (heroic). "The last castle standing got tired of waiting and walked."
- Look: turret shoulders with a banner, gatehouse chest, battlement helm. Pale granite, royal blue, gold, red. Prop: drawbridge shield.
- Pillar: round tower with a flag. Ramp: drawbridge dropping on chains. Slam: portcullis crash. Stone Tide: a city wall builds under him and flags run up behind.
- Sound: chains, gate thud, a short horn on the ultimate.

**Old Growth** (wild, quiet). "A forest that learned to walk so it would stop being cut down."
- Look: toadstool cap, carved mask, sapling on one shoulder, leaf skirt, root feet. Bark, leaf green, toadstool red. Prop: log maul.
- Pillar: ringed trunks with shelf mushrooms. Ramp: fallen log. Slam: roots burst in a star. Stone Tide: a wave of roots that leaves a small wood standing.
- Sound: wood creak and crack, birds startled by the ultimate.

**Core Sample** (sci-fi). "Site 9 dug too deep. He volunteered to go and look."
- Look: yellow exo-rig, drill forearm, lamp, helmet visor. Hazard yellow, graphite, cyan, orange. Prop: rack of rock cores.
- Pillar: drilled cores in bright strata bands. Ramp: conveyor plates. Slam: piston drop. Stone Tide: a boring machine breaches and he rides the spoil.
- Sound: servo whine, drill bite, reversing beep when the wave ends.

**MYTHIC: Goldmend.** "The wall he kept rebuilding was himself: shattered stone, mended with gold."
- Parts: crown (mountain / temple gate / sun disc); halo (wall stones / prayer slabs / off); hands and shoulders (whole / cracked / open gold).
- Colourways: celadon and gold; basalt and ember; rose quartz and silver; porcelain and cobalt.
- Reacts: each build adds a gold seam and one stone to the halo. At full halo the seams glow. Standing still lets it crumble.
- Abilities: pillars and ramps rise cracked, and gold runs up the cracks; the slam splits the ground in gold lines.
- Ultimate: a monastery wall assembles in mid-air, rolls with him as the wave, and stays standing with gold joints.
- Sound: a singing-bowl note that climbs with the halo.

### Ilse Varn, ice
Always keeps: tall needle shape, blades, frosted lead hand, other hand behind the back, long split tails.

**Rose Window** (solemn). "The cathedral lake froze over and kept the windows."
- Look: rose-window halo, coat of leaded panes, faceted mask. Cobalt, violet, cyan, a little rose. Prop: the halo.
- Path: a floor of coloured glass. Wall: a row of tall windows. Dash: sliding panes of colour. Rink: one big rose window. Whiteout: the banks rise as a nave.
- Sound: glass harmonica skating tone, a pane ring on the wall.

**Winding Down**: done.

**Perihelion** (Orrery, cosmic). "Once every two hundred years, for one lap."
- Look: comet helmet with a burning tail, wake fins, star-chart legs. Midnight, ice white, cyan, pale gold. Prop: orbit rings on the lead arm.
- Path: a strip of night sky with a bright rail. Wall: a ringed ice moon. Dash: a comet streak. Rink: a star chart. Whiteout: she becomes the comet's head.
- Sound: low sub swell with speed, a fine high shimmer.

**Brain Freeze** (Night Market, silly). "Fastest shaved ice in the canal district. No refunds."
- Look: a dish of syrup ice as a hat, awning skirt, syrup bottles. Strawberry, white, blue, lime. Prop: giant spoon and ice-shaver gauntlet.
- Path: syrup stripes under clear ice. Wall: two ice lollies. Dash: crushed-ice spray. Rink: a dessert dish. Whiteout: a sprinkle storm over a five-flavour run.
- Sound: ice-shaver crank, vendor's bell.

**MYTHIC: White Hart.** "The winter spirit that no hunter ever caught. It was racing them."
- Parts: antlers (crown / swept back / standing thorns); mantle (fur / feather / bare armour); lead hand (thorns / claws / lantern).
- Colourways: first snow; midnight violet; blossom; northern lights.
- Reacts: the antlers grow while on ice, two points at rest, a full crown after ten seconds. A hard stop sheds them as shards.
- Abilities: hoofprints freeze into the path; the wall is a hedge of antlers; the dash is a leaping stag shape.
- Ultimate: a herd of ice stags runs along both banks and leaps past when it ends.
- Sound: hooves under the skating tone, growing from one animal to a herd.

### Wren, air
Always keeps: beaked mask with a crest, tiptoe stance, very long scarf, sails under the arms.

**Thousand Folds** (Paperworks, graceful). "Folded from every letter that was never delivered."
- Look: crane mask, arms that open into paper wings, pleated skirt. Paper white, vermilion, indigo. Prop: kite-tail scarf.
- Jumps: a paper fan snaps open underfoot. Dash: a paper-dart streak. Glide: wings unfold. Updraft: a pinwheel with circling cranes. Eye of the Storm: a flock folds itself out of the wind.
- Sound: crisp folds and flutters.

**Last Order** (Night Market, cheerful). "Still hot or it is free. It has never been free."
- Look: cap and goggles, chopstick crest, red jacket, apron. Red, cream, teal, bamboo. Prop: steamer tower on the back, noodle scarf.
- Jumps: steam puffs. Dash: a noodle whip. Glide: lids open as little parachutes. Updraft: a steamer basket venting. Eye of the Storm: one enormous noodle twister.
- Sound: kettle whistle that rises with height, lid clatter on landing.

**Cloud Corsair** (swashbuckling). "Her ship is out there somewhere. She jumped off it on purpose."
- Look: tricorne with plumes, frock coat, striped breeches, patch. Navy, sailcloth, coral, brass. Prop: spyglass, patched sails as the arm membranes.
- Jumps: cloud splash. Dash: a snapping sail. Glide: sails fill. Updraft: a mast of wind with rings and pennants. Eye of the Storm: a ghost ship's sails circle inside it.
- Sound: canvas snap, rope creak, ship's bell.

**Moth Hour** (soft, nocturnal). "Every lamp in the city leans a little when she passes."
- Look: feathered antennae, fur ruff, four wings with glowing eye spots. Plum, cream, lilac, lamp gold. Prop: the wings.
- Jumps: wing-dust arcs. Dash: a soft blink of gold. Glide: wings spread flat. Updraft: moths spiral round moon rings. Eye of the Storm: wings as wide as the storm.
- Sound: velvet wingbeats, a low hum.

**MYTHIC: Carillon.** "The bell tower blew down in a gale. The music stayed up there."
- Parts: mask (crest / owl ears / bell tower); wings (ribbons / organ pipes / none); bells (brass / glass / paper).
- Colourways: dawn brass; copper and jade; midnight silver; blossom and teal.
- Reacts: every jump or dash without landing lights the next bell and plays the next note. A full ring makes a chord and opens the wings. Landing plays it back down.
- Abilities: ripple rings become struck-bell rings; the updraft hangs with bells.
- Ultimate: three turning rings of great bells strike in time with the jumps.
- Sound: this skin is the sound. Notes stay in one scale so it always sounds good.

### Vesper Flint, fire
Always keeps: horns and a grin, showman's stance, curled toes, cape or tails. Flame keeps an orange-hot edge in every skin.

**Totality**: done.

**Shadow Play** (Paperworks, theatrical). "Cut from hide, lit from behind, and off the strings since Tuesday."
- Look: flat pierced panels riveted at the joints, filigree horns. Amber, oxblood, black. Prop: control rods hanging from the hands.
- Jet and hover: cut-out flames flipping between two frames. Blast: a pierced sunburst. Afterburner: a long fretted tongue. Phoenix: a pierced firebird on rods.
- Sound: hand drum, wood clicks, crowd murmur on the ultimate.

**Flash in the Pan** (Night Market, loud). "Table nine ordered it hot. Table nine has been warned."
- Look: chilli horns, moustached mask, flame-hem apron, headband. Chilli red, cream, green, iron. Prop: wok on the back, lit pan in hand.
- Jet and hover: flare from the pan. Blast: a wok toss with chillies. Afterburner: oil flare. Phoenix: the whole kitchen goes up.
- Sound: sizzle, wok clang, order bell.

**Double Dare** (retro, reckless). "The posters said one night only. The posters are usually wrong."
- Look: crash helmet with exhaust-pipe horns, star jumpsuit, split cape. Red, cream, navy, yellow. Prop: twin rocket pack.
- Jet and hover: striped plumes from the pack. Blast: a ring of stars. Afterburner: nose-cone flare. Phoenix: fired up like a rocket, down with a bang of stars.
- Sound: engine rev, drum roll at the top of the ultimate, cymbal on impact.

**MYTHIC: Grand Parade.** "The festival dragon needs twelve people to carry it. Vesper does it alone."
- Parts: horns (branched / swept ram / torch crown); mane (four tiers / short / flame); tail (lanterns / drums / firecrackers).
- Colourways: festival red; jade and gold; indigo and silver; ghost white.
- Reacts: each ignition adds a lantern to the tail, up to twelve, and the last ones burn. They go dark one by one when the fire stops.
- Abilities: jets breathe from the dragon's mouth; the blast is a string of firecrackers.
- Ultimate: a full lantern dragon coils up, hangs, and dives with them.
- Sound: festival drums that add a layer per three lanterns.

### Sael, water
Always keeps: covered head, calm oval mask, long drop-shaped robe, wide sleeves, sashes, arms that come from the back.

**Spring Tide** (Orrery, serene). "The sea only ever rose because Sael asked it to."
- Look: great crescent behind the hood, moon phases on the tabard, pearl sashes. Midnight, pearl, pale gold, soft blue. Prop: orbiting moons.
- Swing and zip: silver-blue tendrils with moon beads. Geyser: lifts a full moon. Puddle: holds its reflection. Eight Arms: each arm carries a phase, new to full.
- Sound: slow tidal swell, glass chime on attach.

**Long Steep** (Night Market, calm). "Four minutes. Not three. Not five."
- Look: teapot-lid hat, blue-and-white porcelain robe. Porcelain, cobalt, celadon, gold. Prop: kettle on the back pouring over one shoulder.
- Swing and zip: a long pour from the spout. Geyser: a pot boiling over. Puddle: spilled tea with a leaf. Eight Arms: painted porcelain arms, each holding a cup.
- Sound: pouring that rises in pitch, a cup set down on release.

**Last Light** (ghost story). "The lighthouse drowned. The keeper still does the rounds."
- Look: a lit lantern room for a head, oilskins, rope and float. Oilskin yellow, sea green, lamp glow. Prop: anchor and kelp; the lamp turns toward your aim.
- Swing: anchor chain. Zip: kelp line. Geyser: a wave against rock. Puddle: lamp reflection. Eight Arms: chain and kelp arms under a sweeping beam.
- Sound: foghorn on the ultimate, chain run on swing.

**Bloom** (dreamy). "It drifts. It does not hurry. Please do not touch it."
- Look: wide jellyfish bell as a hood, frilled ribbons, glowing threads. Violet, pink, cyan. Prop: the bell, which pulses with each move.
- Swing and zip: frilled ribbon with a bright core. Geyser: a rising bell. Puddle: glows. Eight Arms: eight frilled arms that open and shut as they pull.
- Sound: soft underwater pulses.

**MYTHIC: Inkfathom.** "Something at the bottom of the sea learned to write."
- Parts: mantle (round / finned squid / arm crown); robe (parchment / scales / bare); arms (suckered / ringed / calligraphy).
- Colourways: ink and gold; coral red; albino lilac; kelp and copper.
- Reacts: ink climbs the robe from the hem as you chain swings. At the collar the suckers light gold and the arms leave brush strokes in the air.
- Abilities: tendrils are suckered ink arms; the geyser is an ink burst; puddles are blots.
- Ultimate: eight huge ink arms that grip, curl and haul like an octopus, each grip stamping a mark on the rock. This matches the owner's note that the water ultimate should feel like an octopus, so build it on the reworked ultimate, not the current one.
- Sound: wet grips with a brush-stroke swish.

**Readability risks to test first**
- Red skins on cool heroes (Brain Freeze, Last Order, Thousand Folds). Their effects must stay clearly ice and wind.
- Inkfathom's coral colourway and Keepwalker's blue could read as another element. Effects keep the element's own colour at the edge.
- Totality's dark flames on dark ground.
- Wide pieces (Moth Hour wings, Goldmend halo, Rose Window halo, Brain Freeze dish) may block the view now that the camera is closer. Cap back pieces to a tested width and fade them when the camera is near.

## Lessons from water (Last Light)

The water hooks (`water:kit`, `water:geyser`, `water:ring`, `water:ult`, the palette and own shaders) work as written.
- Mended in `rig.gd`: `mode` was always empty for water (its kit answers in `vis()`, not in `vis_mode`). It is now "swing" / "zip", also on remote players.
- Sael's skeleton faces the other way: front is -y in Blender, +z in the game, and +x is the left hand. Build facing +y like the others:
  `H.turn_around()` right after `S.begin`, again before `S.finish`, and turn the pivots in `S.PIECES` too (`tools/skin_last_light_build.py`).
  In the rig, bowing forward is a positive turn round x, and the right arm goes up sideways with a negative turn round z.
- Another rope instead of the tendril: a child of the kit that reads `tendril.hand / tip / _p1 / _p2 / bez()`. Take the tube away with
  `tendril._tube.mesh = null`, because `_show()` switches `visible` on again every frame. Count links from the far end and they stand still in the world.
- New MultiMesh instances start as all zeros and draw nothing, even when the shader places every vertex itself: set `Transform3D.IDENTITY` on each.
- The mud round a puddle has a `c_sky` too: give it back with `palette_in["mud"]` when the palette changes that name.
- No `top_level` nodes on a moving hero (they run ahead of the drawn body at speed): keep the child and turn only its basis.
- `turn_bone` on an arm carries the sleeve's cloth along stiffly: turn the first cloth bone (`c_tailR_0`) back by the same angle.
- "Simple": moving extras that belong to an ability (light beams, a thrown prop) must look at `Worn.of(player) == null` themselves.
- `skin_check.gd` and the other tools do not make the `--out` folder: create it first.


## Lessons from earth (Keepwalker)
- The pillar hook is also asked for the ultimate's ridge: those come as `earth_pillar` with `size.x` 4.0 (a pillar is 3.2). Draw them as something that joins up; `skin.gd` of `keepwalker` splits the two by size.
- Pillars get a quarter turn at the end of the frame for variety. For a wall that must stay in line, undo it from `made("earth:pillar", node)` with a deferred call (see `made` in `keepwalker/skin.gd`).
- Stone Tide's wave has no mesh hook: in `made("earth:ult", wave)` put your own mesh in `wave._mi.mesh` and name your shader `wave`. Keep the uniforms scroll, amount, crest, wave_len, f_min; rows must divide `wave._period` evenly or the seam shows. Under the hero the top must be exactly `crest`.
- Own pillar, ramp and wall meshes need the vertex data of `looks/earth/earth_mesh.gd` and the instance uniforms build, crumble, rise, wet in your `earth_rock` shader. `keepwalker/mason.gd` is a small builder for it that can be copied.
- The body's outline hull welds points that meet: if the left and right leg touch in the rest pose, a dark sheet appears between them when they move apart. Leave a few millimetres.
- Concave outlines in `H.plate` shade badly once in the game: build badges from rectangles.
- Big parts that travel beside the hero can stand in front of the clip camera: hide them when the lens is within about 4 m.

## Lessons from air (Thousand Folds)

- **Many moving pieces, few draws.** Sixteen loose `S.piece` blades would be 16 x (materials + outline). They are one
  skinned group instead: `H.Rig.bone("blade_R0", at, "forearm_R")` in the build script, and the rig script builds a small
  `Skeleton3D` with those bones and gives the meshes a new `Skin` (`thousand_folds/rig.gd`, `_build_blades`). The
  outline mesh doubles as the shadow caster (`SHADOWS_ONLY`, plain double-sided material).
- **Spread pieces out in the rest pose.** Blades that lie on one another at rest get sewn together by the outline's weld
  (one face turns into a dark square). Build them a few cm apart and put them back in the rig.
- **Cutting pieces out of `<Hero>_Shadow`:** delete the vertices weighted to their bones. Joining the group meshes into a
  new shadow mesh loses its skin on export ("has no skin").
- **A mesh that morphs in the shader:** keep the second position in UV2 (or CUSTOM0), not in NORMAL: normals are stored
  normalised, so a square turns into an octagon.
- **Whole numbers in UVs:** `fract(UV2.x * 0.5) >= 0.5` flickers as speckle, because the number arrives as 0.9999.
  Use `mod(floor(x + 0.5), 2.0)`.
- **Paper look:** `Part(sharp=16)` with real creases, two tones per sheet (lit / in the shade), and a thin outline
  (`line` 0.3) on small folds; at 0.5 the lines run together at 3.8 m.
- **Three strong colours need one owner.** With equal shares the figure looked like a uniform. White took about two
  thirds, and the other two went to edges, hands and tips.
- **Clip cameras per skin:** `CLIPS` in `skin_check.gd` now also looks for `"<section>_<skin id>"`. Use it when the
  usual side view hides what is new (open wings are seen edge-on from the side).
- **Two-copy runs need memory:** each copy takes about 1.6 GB. `Parameter "mem" is null` or `bad_alloc` in the log means
  that the PC ran out, not that the skin is wrong.
