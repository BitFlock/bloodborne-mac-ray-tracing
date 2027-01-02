# bloodborne-mac-ray-tracing

Real-time ray tracing for [bloodborne-mac](https://github.com/bloodborne-native/bloodborne-mac)
(the native macOS port of Bloodborne) on Apple Silicon's Metal ray tracing: shadows from every
lamp, torch and the moon, dim lamps and fires as real light sources, flickering flames, lamp
halos, reflections, and ray-traced water. It started as a fork of
[kairess/bloodborne-mac-rt](https://github.com/kairess/bloodborne-mac-rt) (the ray tracing itself)
and adds fixes and features ported from
[bloodborne-pc-path-tracing](https://github.com/Joaovitor404silva/bloodborne-pc-path-tracing) and
[bloodborne_path_tracing](https://github.com/BigYig/bloodborne_path_tracing) (BigYig).

## Install

You need a Mac with Apple Silicon and macOS 15 or newer, and your own dump of Bloodborne
(CUSA03173) with update 1.09, prepared as in bloodborne-mac's
[Game files](https://github.com/bloodborne-native/bloodborne-mac/blob/main/docs/guide/game-files.md)
guide. No game files are included. Hardware ray tracing starts with M3; on M1 and M2 it runs on
the shader cores, much slower (untested).

1. Download `Bloodborne-RT-…-macos-arm64.zip` from
   [Releases](https://github.com/BitFlock/bloodborne-mac-ray-tracing/releases) and drag
   **Bloodborne RT** to Applications.
2. The app is not signed with an Apple Developer ID. The first time, open it, then allow it in
   System Settings › Privacy & Security › **Open Anyway**. Or in Terminal:
   `xattr -dr com.apple.quarantine "/Applications/Bloodborne RT.app"`.
3. Choose your game folder and press Play. Ray tracing is on.

**Bloodborne RT** is bloodborne-mac v0.10.3 with this repository's renderer in it; everything else
is the official app, unchanged. It shares the official app's settings, profiles and saves, so
don't run both at once. Its update notice is the official app's: ignore it here.

- **F9** switches ray tracing off and on while playing, to compare. The in-game menu (**F1**) has
  a **Ray tracing** switch under Graphics, applied on restart.
- Settings go into the launcher's extra environment variables field (`NAME=value`, separated by
  spaces); all are listed under [Settings](#settings) and in the tables below. A good start for the
  game's own lighting with ray-traced shadows:

  ```
  BB_RT_LOOK=0 BB_RT_LIGHT_CLEAR=0.15 BB_RT_LIGHT_SIZE_MIN=0 BB_RT_LIGHT_SIZE_MAX=0.01 BB_RT_AMBIENT=0.1 BB_RT_AMBIENT_WARM=1 BB_RT_DIR_FILL=0.1 BB_RT_CHECKPOINT_GAIN=2 BB_RT_FILL_LAMP_MIN=6 BB_RT_EMITTER_FLICKER=2.5 BB_RT_EMITTER_STEADY_FLICKER=0.001 BB_RT_EMITTER_SWAY=0.001 BB_RT_FIXED_SWAY=0.001 BB_RT_SHADOW_SCALE=2 BB_RT_GRADE=1.8 BB_RT_GRADE_TINT=0.5 BB_RT_GRADE_VIGNETTE=0.35 BB_RT_AUTO_EXPOSURE=1 BB_RT_REFLECT=1 BB_RT_FOG=1
  ```

- The first minutes of each area stutter while the game's shaders are compiled.

## How it is made

It is a patch for [bloodborne-runtime](https://github.com/bloodborne-native/bloodborne-runtime)
(the runtime that bloodborne-mac v0.10.3 ships, commit `c61d264`):
`patches/0001-metal-ray-tracing.patch` is kairess's ray tracing, unchanged;
`patches/0002-fork.patch` is everything this repository adds. Each addition has its own setting
below, so it can be turned off on its own. `scripts/package.sh` builds the release app (see
[Build](#build)).

## The recommended settings, explained

The string under [Install](#install) gives the game's own lighting with ray-traced shadows and
reflections on top (kairess's settings unless marked *fork*):

| Setting | Value | What it does |
|---|---|---|
| `BB_RT_LOOK` | 0 | The game's own lighting balance; ray tracing only shadows it and adds to it. 1 (default) is kairess's darker "real light" look, where the patch draws the lights itself |
| `BB_RT_LIGHT_CLEAR` | 0.15 | Shadow rays stop this far (m) short of a light, so a lamp is not shadowed by its own glass and cage |
| `BB_RT_LIGHT_SIZE_MIN` / `_MAX` | 0 / 0.01 | Each light's source radius (m), which makes its shadows soft; this small gives sharp, crisp lamp shadows |
| `BB_RT_AMBIENT` | 0.1 | The share of the game's flat ambient light that is kept: low values let the ray-traced shadows read |
| `BB_RT_AMBIENT_WARM` | 1 | *Fork.* The warm part of the game's baked ambient (the glow lamps bake into walls) is kept in full, only the cool part is lowered |
| `BB_RT_DIR_FILL` | 0.1 | The share kept of the fill lights the game adds to its moon light |
| `BB_RT_CHECKPOINT_GAIN` | 2 | *Fork.* The checkpoint lamp twice as bright as other lamps |
| `BB_RT_FILL_LAMP_MIN` | 6 | *Fork.* Dim lamps and fires raised to this brightness, so they light their surroundings and cast shadows |
| `BB_RT_EMITTER_FLICKER` | 2.5 | *Fork.* The game's own flame flicker, amplified |
| `BB_RT_EMITTER_STEADY_FLICKER` / `BB_RT_EMITTER_SWAY` / `BB_RT_FIXED_SWAY` | 0.001 | *Fork.* No flicker added to flames the game keeps steady, and almost no sway: the shadows stay still |
| `BB_RT_SHADOW_SCALE` | 2 | Shadows traced at half resolution (1: full, more costly) |
| `BB_RT_GRADE` / `_TINT` / `_VIGNETTE` | 1.8 / 0.5 / 0.35 | A contrast curve that deepens the darks, a cool tint in them and darkened corners |
| `BB_RT_AUTO_EXPOSURE` | 1 | The exposure follows the scene's brightness |
| `BB_RT_REFLECT` | 1 | Ray-traced reflections on glossy surfaces, and the ray-traced water (off by default with `BB_RT_LOOK=0`) |
| `BB_RT_FOG` | 1 | The moon's light shafts in the game's fog (see [Known limits](#known-limits)) |

## What this repository adds

### Lamps and flames

Most of the game's lamps are dim lights that barely reach past their own glass. Here they become
the light sources they look like, with ray-traced shadows, following bloodborne-pc-path-tracing:

- **Lamp detection and brightness** (`BB_RT_FILL_LAMP_MIN`). Flame-coloured lights are tracked
  from frame to frame. A warm hue, the game's lamp light model or a flicker makes one an
  emitter; lights within 2 m of a still emitter belong to its fixture. Emitters and their
  fixture lights are raised to the floor's brightness, measured from the lamp's brightest level,
  so a lamp the game fades out fades with it. Street and wall lanterns get their own factor
  (`BB_RT_LANTERN_GAIN`).
- **The checkpoint lamp** is found by its small cool glow next to a lamp light, remembered by its
  world position for the session, and brightened on its own (`BB_RT_CHECKPOINT_GAIN`), its gain
  fading in over a second (`BB_RT_CHECKPOINT_FADE`).
- **Carried flames** (the hunter's torch, enemies' torches) are told apart by movement: a light
  that moved over 0.5 m, or is within 1 m of one that did, counts as carried, and stays carried
  while held still. They can be left out of the brightness floor (`BB_RT_RAISE_CARRIED=0`).
- **Flames flicker and sway** (`BB_RT_FLAME_FX`): the game's own flicker amplified
  (`BB_RT_EMITTER_FLICKER`), flicker added to flames the game keeps steady, a sway of the light's
  position, big fires brighter (`BB_RT_EMITTER_BIG_GAIN`), and fire pits lifting their light out of
  the pile so it is not shadowed by the logs (`BB_RT_FIRE_LIFT`).
- **Lamp colour** (`BB_RT_LAMP_HUE`): lamp lights the game tints bluer than a flame take the
  flame's hue at the same brightness.
- **Lamps kept off screen** (`BB_RT_DIRECT_KEEP_OFF`): the game stops drawing a lamp's light when
  it culls the lamp (often while it is still on screen or just behind the camera). A fixed lamp
  stays lit and shadowed for 30 s after its last draw.
- **Glow lamps** (`BB_RT_GLOW`): lamps whose lit glass the game draws without any light of its
  own (post and sewer lamps) get a light, found from the glass the game draws.
- **Lamp halos** (`BB_RT_HALO`): a soft glow in the air round each fixed flame, anchored on the lamp
  glass the game draws and flickering with its light, drawn right after the game's lighting so
  the glass comes over it.

### Shadows

- **Steady shadow edges:** the shadow history is clamped to the current frame's neighbourhood
  (`BB_RT_SHADOW_CLAMP`), so moving shadows do not trail; the moon's soft-shadow sample and the
  point each pixel aims at on a lamp stay fixed from frame to frame (`BB_RT_MOON_SEED_STATIC`,
  `BB_RT_LIGHT_SEED_STATIC`), so soft edges are a still dither instead of boiling.
- **The game's own normal** (`BB_RT_SHADOW_GNORMAL`): light shadows use the G-buffer's normal; the
  normal rebuilt from depth turned at edges and dropped the light.
- **Light through leaves** (`BB_RT_LEAF_THROUGH`, BigYig's `LeafTransmission`): a shadow ray passes
  a leaf with a chance, so shadows under trees and bushes are lighter and dappled. Hair and capes
  always block.
- **Animated models:** distant ones are refitted every 2nd or 4th frame (`BB_RT_DYN_NEAR`,
  `BB_RT_DYN_FAR`, about 1 ms less), except within 3 m of a carried flame (`BB_RT_DYN_FLAME`): a
  torch-bearer's own arm casts its shadow from centimetres, and a stale pose showed.

### The ray-traced scene

bloodborne-pc-path-tracing's acceleration structure cache rules: each copy of a draw repeated in
a frame gets its own structure (`BB_RT_OCCURRENCE_KEY`; animated models drawn twice were rebuilt
in full every frame), periodic rebuilds are spread over frames (`BB_RT_REFIT_STAGGER`), a frame
builds at most `BB_RT_REBUILD_BUDGET` triangles, and the cache has a memory cap (`BB_RT_BLAS_MB`).
Static geometry out of view stays in the scene while the camera is within 40 m of where it was
drawn (`BB_RT_KEEP_DIST`), so a wall behind the camera still casts its shadow.

### Reflections

Glossy surfaces (gloss 0.6 and up: wet stone, metal, polished wood) mirror the scene in place
of the game's image-based shine. A reflection ray takes its light from the last frame's picture
where what it hits was on screen, and lights the hit itself otherwise. Rays pass the cutouts of
alpha-tested surfaces such as leaves and fences (`BB_RT_REFLECT_ALPHA`).

### Water

The game draws its larger water (the sea of the Fishing Hamlet, the sewer channels, flooded
streets) after its lighting, as a layer of its own with a cheap planar reflection. Here it is ray
traced, following bloodborne-pc-path-tracing's water sheets (`BB_RT_WATER_SHEET`):

- **How:** the game's water layer is still drawn, but hidden: its vertex shader stores its
  positions. Right after it, they are built into an acceleration structure of their own, and a
  pass finds the water in each pixel with a camera ray and draws it over the picture. Since this
  uses the same frame's positions, the water does not lag or tilt while the camera turns, and
  it reaches open sea out to the horizon.
- **The mirror:** a reflection ray from the water surface, with Fresnel (F0 0.2): strong looking
  across the water, weak looking down. The lamps are mirrored as soft flames and their halos
  (their flames are sprites, invisible to rays).
- **What lies under it:** the ground shows through, fading out over 1 m of depth
  (`BB_RT_WATER_MURK`), and waves with the surface (refraction, `BB_RT_WATER_REFRACT`). Blood under
  the water keeps its colour, with no mirror over it. Where the ground no longer shows, the water
  has a faint colour of its own (`BB_RT_WATER_SCATTER`).
- **The surface:** five layers of moving noise from 1.6 m to 0.16 m make the waves
  (`BB_RT_WATER_RIPPLE`, `BB_RT_WATER_WAVES`); they fade out in the distance where they would
  shimmer.
- **Fog:** the game's distance and height fog is put over the water (BigYig's formula), as the game
  draws its water after its fog. The far water fades into the mist.
- **Debug views:** `BB_RT_WATER_DEBUG=1` paints the water blue and blood under it red, `2` the
  surface's tilt, `3` where each reflection's light comes from.

### Fog

kairess's moon shafts in the game's fog, with bloodborne-pc-path-tracing's march fixes: march
offsets on a golden-ratio sequence instead of white noise (`BB_RT_FOG_STRATIFIED`), the history
taken from the best-matching neighbour across a depth edge (`BB_RT_FOG_HISTORY_NEAR`), and a sky
pixel taking the light set of the geometry below it (`BB_RT_FOG_SKY_SET`).

### Presets and outputs

Lower MetalFX presets and outputs other than 1920×1080 (1440p, 4K) run all of the ray tracing
with **Advanced › Live resolution changes** on: shadows, lamp light, halos, reflections, water, fog
shafts, auto exposure, the grade and the MetalFX denoiser (`BB_RT_DENOISE=1`), which then also
upscales. At those outputs the denoiser works on the game's tonemapped frame, turned back into
linear light first.

### Logs

The game's log (`~/Library/Application Support/bloodborne_mac/logs/last.log`) times each ray
tracing pass separately, reports frame pacing and each feature's activity every 300 frames,
and writes a `slow at` line for each stretch under 20 FPS.

### Fixes

- Black screen at exactly 1920×1080 with Native AA, also in stock bloodborne-mac: the upscaler's
  scene colour had no storage usage.
- Hangs with `BB_RT_SHADOWS=0` and where the game draws a water mirror; GPU resources freed or
  overwritten while the GPU still used them (replaced objects are now kept 16 frames, 8 frames
  in flight).
- A torch held still could cast its shadows the wrong way (it stopped counting as carried).
- Shadows of alpha-tested objects (grass, lamp cages, cloth) blinked on and off: a draw whose
  textures were bound from the memoized set lost its alpha texture for that frame.
- Lower presets were black or lost the lamp light and shadows; stones looked faceted when the
  light's normal was of another size.
- Reflections were black: the light pass never set their brightness clamp (0), so glossy
  surfaces only lost the game's own shine.
- Reflections stopped for long stretches, and the light turned faceted: a water mirror's
  half-size light pass took the light's normal away, and a check refused the normal whenever
  the game had drawn it into its first G-buffer target.
- What surfaces and the water mirrored got the grade (`BB_RT_GRADE`) twice: the image they take
  it from was stored after the grade.

### All settings this fork adds

| Variable | Default | Effect |
|---|---|---|
| `BB_RT_FILL_LAMP_MIN` | 2 | Colour sum dim lamps are raised to (from the lamp's brightest level, so a lamp the game fades out fades too). 0: off |
| `BB_RT_LANTERN_GAIN` | 1 | Extra factor for raised wall and street lanterns |
| `BB_RT_CHECKPOINT_GAIN` | 1 | Factor for the checkpoint lamp, on top of the floor |
| `BB_RT_CHECKPOINT_FADE` | 60 | Frames over which that factor fades in |
| `BB_RT_RAISE_CARRIED` | 1 | Raise carried torches too. 0: fixtures only |
| `BB_RT_FLAME_FX` | 1 | Flicker, sway, big-fire gain and fire lift. 0: off |
| `BB_RT_EMITTER_FLICKER` | 2.5 | Gain on the game's own flame flicker |
| `BB_RT_EMITTER_STEADY_FLICKER` | 0.35 | Flicker added to flames the game keeps steady |
| `BB_RT_EMITTER_SWAY` | 0.15 | Sway of carried flames and big fires (m) |
| `BB_RT_FIXED_SWAY` | 0.015 | Sway of fixed flames (m) |
| `BB_RT_EMITTER_BIG_GAIN` | 1.5 | Brightness of big fires |
| `BB_RT_FIRE_LIFT` | 0.5 | How far fire pits lift their light (m) |
| `BB_RT_FIRE_LIFT_RMIN` | 10 | Smallest range of a fire that counts as a fire pit (m) |
| `BB_RT_DYN_NEAR` / `BB_RT_DYN_FAR` | 10 / 25 | Distances (m) beyond which animated models refit every 2nd / 4th frame. 0: off |
| `BB_RT_DYN_FLAME` | 3 | Animated models within this (m) of a carried flame (a torch-bearer's arm) are updated every frame at any distance: their shadow is cast from centimetres. 0: off |
| `BB_RT_OCCURRENCE_KEY` | 1 | A draw repeated in a frame gets its own BLAS per copy. 0: copies share one |
| `BB_RT_REFIT_STAGGER` | 1 | Spread animated models' periodic rebuilds over `BB_RT_DYN_REBUILD` frames. 0: off |
| `BB_RT_REBUILD_BUDGET` | 1048576 | Triangles of full BLAS builds a frame; the rest wait a frame. 0: no limit |
| `BB_RT_BLAS_MB` | 4096 | BLAS cache size (MiB); over it the least recently drawn entries go. 0: no cap |
| `BB_RT_LAMP_HUE` | 1 | Warm lamp lights bluer than a flame take the flame's hue at the same brightness (with `BB_RT_LOOK=0`: the share the lamp floor adds). 0: the game's colour |
| `BB_RT_AMBIENT_WARM` | 0 | Share of the warm part of the game's baked ambient kept (baked lamp glow), when above `BB_RT_AMBIENT`; the cool part keeps `BB_RT_AMBIENT`. 0: off |
| `BB_RT_KEEP_DIST` | 40 | Static geometry out of view stays in the ray-traced scene while the camera is within this many metres of where it was drawn, however long ago. 0: 10 s (`BB_RT_KEEP`) |
| `BB_RT_REFLECT_ALPHA` | 1 | Reflection rays pass the cutouts of alpha-tested surfaces (leaves, fences, lamp cages; bloodborne-pc-path-tracing's alpha test). 0: every surface solid |
| `BB_RT_FOG_STRATIFIED` | 1 | Fog march offsets on the golden-ratio sequence per pixel instead of white noise (bloodborne-pc-path-tracing's `StepOffset`). 0: white noise |
| `BB_RT_FOG_HISTORY_NEAR` | 1 | Fog history from the best-matching neighbour across a depth edge, blended 0.1 (its fog history). 0: restart at edges, 0.125 |
| `BB_RT_FOG_SKY_SET` | 1 | A sky pixel's fog takes the light set of the first geometry below it (its `SetIdAt`). 0: its own |
| `BB_RT_LEAF_THROUGH` | 3 | Light through leaves (BigYig's `LeafTransmission`): a lamp or moon shadow ray passes a leaf with the chance 0.12 x this, so shadows under foliage are lighter and dappled. Hair and capes always block. 0: leaves block |
| `BB_RT_HALO` | 0.005 | Lamp halos on the lamp glass the game draws (bloodborne-pc-path-tracing's `HaloGlow`, `BuildHalos`), right after the light composite; strength, 0: off |
| `BB_RT_HALO_RADIUS` / `BB_RT_HALO_CORE` | 0.12 / 0.1 | The halo's Gaussian width and hot core (m) |
| `BB_RT_HALO_MATCH` | 2 | A glow lamp takes its halo's colour and flicker from the nearest fixed flame light within this (m); none: no halo |
| `BB_RT_GLOW` | 1 | Glow lamps: a light for each lit lamp glass the game draws without a light of its own (post and sewer lamps), up to `BB_RT_GLOW_MAX` (8) within `BB_RT_GLOW_DIST`. 0: off |
| `BB_RT_GLOW_STRENGTH` / `BB_RT_GLOW_RADIUS` / `BB_RT_GLOW_RANGE` / `BB_RT_GLOW_FLAME` | 1.2 / 5 / 1.8 / 1 | Their brightness, game-style radius (m), reach (x radius) and flame size (m) |
| `BB_RT_GLOW_SKIP` / `BB_RT_GLOW_MERGE` | 1.5 / 2.5 | No glow lamp where a game light is within this (m); glow spots within this (m) share one |
| `BB_RT_DIRECT_KEEP_OFF` | 1800 | A fixed lamp the game stops drawing (its own culling) stays lit, shadowed and a halo's light for this many frames after its last draw; no glow lamp there either. 0: off |
| `BB_RT_GLOW_PS` | 5e224cb6 | Pixel shaders of the lit lamp glass whose vertices mark the glow lamps |
| `BB_RT_GLOW_MIN_HITS` / `BB_RT_GLOW_MAX_DRIFT` / `BB_RT_GLOW_WARM_MAX` | 30 / 0.1 / 0.8 | A glow lamp counts once seen this often, drifting at most this far (m), with blue at most this share of red |
| `BB_RT_GLOW_KEEP` / `BB_RT_GLOW_DIST` | 1800 / 40 | Glow lamps kept this many frames unseen, used within this distance (m) |
| `BB_RT_SHADOW_CLAMP` | 1 | Light and moon shadow history clamped to the current frame's neighbourhood: edges stay steady, moving shadows do not trail. 0: plain history |
| `BB_RT_MOON_SEED_STATIC` | 1 | The moon's soft-shadow sample fixed per pixel instead of new each frame. 0: new each frame |
| `BB_RT_LIGHT_SEED_STATIC` | 1 | Each shadow pixel aims at the same point on each lamp every frame: the soft edge of a lamp shadow is a still dither instead of boiling at half resolution. 0: a new point each frame |
| `BB_RT_WATER_SHEET` | 1 | The game's water layer ray traced (bloodborne-pc-path-tracing's water sheets): the layer hidden (its vertex shader still stores its positions), a structure of its own built from them right after it, and the water drawn over its pixels. 0: the game's water |
| `BB_RT_WATER_LAYER` / `BB_RT_FX_SHEETS` | 0 / 0 | 1: the game's water layer / the mist sheet under it (`a28d2a7a`) drawn too |
| `BB_RT_WATER_SHEET_DEPTH` / `BB_RT_WATER_RAISE` | 0.03 / 0 | The water counts this far (m) in front of the surface; its plane this far (m) above the game's sheet (the reference's 0.1) |
| `BB_RT_WATER_ROUGH` / `BB_RT_WATER_SHEET_F0` | 0.05 / 0.2 | The mirror's roughness and reflectance (Schlick F0; the reference's 0.5); the ground under it shows through with real water's 0.02 |
| `BB_RT_WATER_MURK` | 1 | The ground shows through 1 - depth / this (m) of the water (the reference's 5) |
| `BB_RT_WATER_SCATTER` | 0.04 | The water's own colour: this share of the game's ambient light there, where the ground does not show through |
| `BB_RT_WATER_BODY` | 0 | The murky water's own scattered light (the reference's body lobe; its default 1, noisy) |
| `BB_RT_WATER_RIPPLE` / `BB_RT_WATER_WAVES` | 0.1 / 1 | The waves' slope; 1: five layers of moving noise (1.6 to 0.16 m), 0: the reference's six sine waves |
| `BB_RT_WATER_REFRACT` | 1 | What lies under the water waves: shifted by the waves' tilt x this (m), up to 2 m deep. 0: off |
| `BB_RT_WATER_FOG` | 1 | The game's distance and height fog over the water (BigYig's formula), in the class of what lies under it. 0: off |
| `BB_RT_WATER_DEBUG` | 0 | 1: the water blue, blood under it red; 2: its surface's tilt (grey: level); 3: where its reflection's light comes from (last frame's image green, our light red, the sky blue) |
| `BB_RT_SHADOW_GNORMAL` | 1 | Light shadows use the G-buffer normal with `BB_RT_LOOK=0` too. 0: the normal rebuilt from depth |
| `BB_METAL_QUEUE_DEPTH` | 1024 | Command buffers Metal's queue may hold |

The flicker and sway defaults come from bloodborne-pc-path-tracing, whose soft light sources and
GI hide much of them. With small light sources and `BB_RT_LOOK=0`, smaller values look better:
`BB_RT_EMITTER_FLICKER=1 BB_RT_EMITTER_STEADY_FLICKER=0.15 BB_RT_EMITTER_SWAY=0.03 BB_RT_FIXED_SWAY=0.005`.

## bloodborne-pc-path-tracing: ported, open, not portable

What has been taken from
[bloodborne-pc-path-tracing](https://github.com/Joaovitor404silva/bloodborne-pc-path-tracing)
(names as in its `PATH_TRACING.md`).

**Ported**

- In kairess's patch: its slices 1 and 2 (the scene from the frame's draws, one bounce of light),
  the cached BLAS of slice 3, light shadows from the game's light pass, and the alpha test of
  shadow rays.
- In this fork:
  - `LampFloor` (dim lamps raised to lamp brightness), emitter flicker, sway, big-fire gain and
    fire lift (`FlickerScale`, `FlameNoise`, `FlameSway`).
  - The BLAS cache rules: the occurrence in the draw key, the refit stagger (`RefitPhase`), the
    rebuild budget and a memory cap.
  - Log lines written in one piece ("Hitches").
  - Traced reflections from roughness 0.4 down, and 4 steps per fog march.
  - A fixed moon sample per pixel (`BB_RT_MOON_SEED=static`) and a clamped shadow history. The
    clamp is to the current frame's neighbourhood rather than the reference's per-pixel rule,
    which smooths nothing with near point lights (every pixel fully lit or fully shadowed).
  - Lamp lights in the flame's hue (`LAMP_HUE`, `TintLampLights`).
  - The baked ambient's cool part split from its warm part (`CutAmbient`), as
    `BB_RT_AMBIENT_WARM`.
  - Static geometry kept by distance instead of for 10 s (`KEEP_DIST`, `KEEP_UNUSED`).
  - Lamp halos: the capture of the lamp glass the game draws (`CaptureGlow`, `AddGlows`, the
    steady glow lamps), `BuildHalos` and `HaloGlow`, drawn right after the light composite.
  - Glow lamps (`AddGlowLights`): lights for the lamp glass the game draws without a light.
  - Lamps kept where the game stops drawing them (`KeepOffscreenLight`, fixed emitters).
  - The alpha test on reflection rays (`AlphaTestPasses`).
  - Its fog march fixes in kairess's fog shafts: `StepOffset`, the history's neighbour search, `SetIdAt`.
  - Water sheets: the game's water layer (`WaterLayerShader`) with its position store
    (`motion_store`), hidden, and its sheet water shading (`WaterFind`, the raised plane, the GGX
    mirror of the sheet F0, linear clarity, the body lobe, the lamp images `FlameImage` and
    `MirrorHalos`, the blood decals `WaterDecalCover`, the water's scatter); drawn after the layer
    rather than in the light pass.

**Open**

- With either look: the backlit leaves of `THIN_TRANSMIT` (BigYig's light through leaves is
  ported instead), and the held torch told by its fire effect.
- Reflections (`BB_RT_REFLECT`, also with `BB_RT_LOOK=0`): the
  sky's colour by direction and the learned sky image on misses, and puddles and backed mirrors.
- With `BB_RT_LOOK=1` (its own lighting): the visibility of each light kept apart instead of one
  share per pixel, warm fills and pulsing lights in its light classes, the fill-light visibility
  test, the rest of its off-screen light keep, the flame-size light model, skipping the game's
  light draws, the moon's position from the sky, exposure that lifts dark geometry, and
  see-through glass. (With `BB_RT_LOOK=0` the flame classes already follow its rules.)
- GI (`BB_RT_GI`): the alpha test on GI rays, fill lights as sky on misses, GI dimmed by the
  game's fog, a GI denoise, GI for the scaled upscaler presets, a second bounce, ReSTIR GI and the
  SHaRC radiance cache.

**Not portable (no Metal equivalent)**

- DLSS Ray Reconstruction (NVIDIA only).
- Shader Execution Reordering for the GI pass (no thread reordering in Metal).
- The partitioned TLAS (`VK_NV_partitioned_acceleration_structure`).
- Opacity micromaps; alpha-tested triangles are tested in the ray query instead.

Also left out because the reference itself measured no gain or keeps them off: ReSTIR DI, BLAS
compaction, far and tiny instance culling, mist, and traced fog in place of the game's.

## bloodborne_path_tracing (BigYig): ported, open

**Ported**

- Light through leaves (`LeafTransmission`, `BB_RT_LEAF_THROUGH`).
- Over the ray-traced water: the game's distance and height fog with the combine's formulas, as
  its water pass applies them; and, on its suggestion for the game's own lighting, what lies
  under the water read from the picture before the water, shifted by the waves (refraction).

**Open**

- Its volumetric fog (a froxel grid lit by the moon and the lamps, with self-shadowing and far
  haze, in place of the game's fog): next.
- The hip lantern's light position (`LampPosition`), its lamp edits and sky by direction in
  reflections.
- Not portable on top of the game's lighting: its path tracer (radiance cache, sky map), and its
  forward water replacing the game's water shader.

## What the ray tracing adds (kairess's patch)

![Ray tracing off and on in Forsaken Castle Cainhurst](docs/rt-off-on.jpg)

*A hall of Forsaken Castle Cainhurst, same camera, ray tracing off (left) and on (right), from the
upstream project. With it on, the moonlight through the window lights the hunter, shafts of light
hang in the air, and the window's frame throws its shadow on the floor.*

**Video** (upstream): [Bloodborne Real-Time Ray Tracing + DLSS 5 Neural Rendering (Mac Studio M5 Max)](https://www.youtube.com/watch?v=sspk2KfWaSQ)
compares the original, ray tracing, and ray tracing with neural rendering at several places. The
neural rendering in it is offline post-processing with
[MLX-DLSS](https://github.com/iamwavecut/MLX-DLSS) and is not part of this patch.

Its design follows bloodborne-pc-path-tracing by Joaovitor404silva (Vulkan ray tracing for the
Windows port), whose first slices and alpha test were ported to Metal. Everything else (the game's
loading, the save format, the launcher's settings) stays as bloodborne-runtime makes it. All of
it runs inside the frame, before MetalFX, at 60 FPS on an M5 Max at 1080p (upstream's
measurement).

- **Shadows from the game's own lights.** The game's local lights are read from its light pass:
  candles, lanterns, street lamps, fires and the pyre. Each one gets ray-traced soft shadows, with
  its light shaded as a real source (inverse square, the source's size). The game has shadow maps
  for only about 22 of them.
- **Moon shadows** traced per pixel on top of the game's moon shadow map. Ray tracing only ever
  darkens the game's moonlight, never brightens it.
- **One bounce of light (GI)** at half resolution, including from geometry off screen that is
  still in the scene.
- **Reflections** on glossy surfaces (wet stone, metal) in place of the game's image-based
  specular.
- **Volumetric light:** moon shafts and the haze around fire-coloured lamps, with shadow rays.
- **Auto exposure,** since the scene gets darker without the game's flat ambient.
- Alpha-tested foliage, fences and cloth in shadow rays. A per-draw acceleration structure cache
  is refitted for skinned characters (about 2.4 ms of build and refit a frame).

`BB_RT_LOOK=0` (or `rt_look=0`) keeps the shadows and the game's own lighting balance and drops
the darker "real light" look.

## Build

To build it yourself instead of installing the release, you need what bloodborne-runtime needs:
Xcode's command line tools and
`brew install bash pkgconf glslang nasm cmake ninja spirv-tools clang-format`.

```bash
git clone https://github.com/BitFlock/bloodborne-mac-ray-tracing.git
cd bloodborne-mac-ray-tracing
bash scripts/setup.sh
```

`scripts/setup.sh` clones bloodborne-runtime into `runtime/` at `c61d264`, applies the patches in
`patches/` in order and runs the runtime's `build.sh`. Run it again after pulling: it applies only
what is new, and if a patch changed it puts `runtime/`'s sources back and applies the patches
again (the build output and dependencies stay). The first build also
builds the runtime's dependencies (`runtime/deps/`), which takes about an hour on smaller Macs.

### Run the build

```bash
BB_GAME_DIR=/path/to/CUSA03173 bash runtime/run.sh
```

- `run.sh` is bloodborne-runtime's own. It keeps its saves in `runtime/user/` and its settings
  in `runtime/bbport.ini`, apart from the bloodborne-mac app's. To play your app saves, copy the
  app's `~/Library/Application Support/bloodborne_mac/user/savedata` into `runtime/user/`. Keep
  a backup, and don't run the app and this build on the same folder at once.
- Ray tracing is on at start unless `bbport.ini` says `ray_tracing=0` (or the environment
  `BB_RT=0`). It also turns on MetalFX and object motion for every draw, which ray tracing
  builds its scene from.
- **F9** switches ray tracing off and on while playing, for comparing.
- The in-game menu (**F1**) has a **Ray tracing** switch under Graphics, applied on restart.
- The first start after building recompiles the game's shaders, so expect stutter for the first
  minutes of each area.

### Package the app

```bash
bash scripts/package.sh rt1
```

builds, downloads bloodborne-mac v0.10.3's app (checked by its SHA-256), puts the build's
`bb-probe` and `libbbgpu.dylib` in it as **Bloodborne RT** and writes
`dist/Bloodborne-RT-v0.10.3-rt1-macos-arm64.zip` with `dist/SHA256SUMS.txt`. Every other file of
the app stays the official download's.

## Settings

Every ray tracing setting is an environment variable `BB_RT_<NAME>`: in the app, put it in the
launcher's extra environment variables field (the launcher drops `rt_*` keys from `bbport.ini`).
With `run.sh` it can also be given in `bbport.ini` as `rt_<name>=<value>`; a variable already set
in the environment wins.

| `bbport.ini` | Default | What it does |
| --- | --- | --- |
| `ray_tracing` | 1 | Ray tracing on at start (0: off; `BB_RT` in the environment wins) |
| `rt_look` | 1 | The "real light" look: direct light, GI, reflections, fog and auto exposure on, the game's ambient lowered. 0: shadows only, the game's balance |
| `rt_direct` | 1 | The game's local lights shaded as real sources with ray-traced shadows |
| `rt_shadow_rays` | 32 | Shadow rays per pixel (at half resolution) |
| `rt_gi` | 1 | One bounce of light |
| `rt_gi_strength` | 0.7 | Its strength |
| `rt_reflect` | 1 | Reflections on glossy surfaces |
| `rt_fog` | 1 | Moon shafts and lamp haze |
| `rt_auto_exposure` | 1 | Auto exposure |
| `rt_ambient` | 0.05 | The game's flat ambient light that is kept (1: all of it) |
| `rt_drama` | 1 | The darker variant of the look (ambient 0.05 rather than 0.15) |
| `rt_player_light` | 0.15 | The hunter's own fill light that is kept |
| `rt_moon_max` | 1 | How much ray tracing may brighten the game's moon light (1: it only darkens) |
| `rt_debug` | 0 | Debug views (hit distance, light terms, ...; see the source) |

The source has about 120 more settings, read by `bbnr_rt.mm`, `bbport_metalfx.mm` and the
rasterizer. Search the patch for `BB_RT_`.

## Known limits

- **What the scene holds:** the ray-traced scene is the frame's own draws, plus static
  geometry drawn within 40 m of the camera's current position (`BB_RT_KEEP_DIST`), up to the
  BLAS memory cap. A shadow or bounce from something the game
  never drew (a roof far behind the camera) is missing.
- **Rare GPU hang:** a GPU hang was seen twice in a menu that renders a small character
  preview. It has not been reproduced.
- **Tested setup:** the MoltenVK renderer (`BB_METAL_FRAME=0`) and upscalers other than MetalFX
  don't run ray tracing. Lower MetalFX presets (Quality and below) and outputs other than
  1920×1080 (1440p, 4K) run all of it only with **Advanced › Live resolution changes** on; without
  it they keep the shadows, reflections and halos but lose the fog shafts, auto exposure and the
  denoiser. At those outputs the denoiser (`BB_RT_DENOISE=1`) works on the game's tonemapped
  frame turned back into linear light; it costs more there (about 8-10 ms at 4K).
- **Fog shafts while moving:** each fog pixel marches 4 moon rays a frame; standing still the
  history averages them, moving (notably in the Fishing Hamlet, full of masts and nets) the
  pattern boils. `BB_RT_FOG_STEPS=16` makes it much calmer at some cost.
- **Water:** the ray-traced water needs MetalFX on (the upscaler records the draws' positions)
  and reflections on (`BB_RT_REFLECT=1` with `BB_RT_LOOK=0`); without them the game's water is
  drawn. Indirect water draws stay the game's.
- **Light table:** `gpu/shim/bbnr_rt_lights.inc` lists where the game's 80 light shaders keep
  their lights. `tools/rt_light_table.py` rebuilds it from a run with `BBNR_DUMP_SPIRV=<dir>`.

## How it works, briefly

The runtime already records every draw's vertex positions for object motion vectors. After the
G-buffer pass, each draw becomes a Metal primitive acceleration structure, cached by its index
buffer and refitted when it is skinned, under one instance structure per frame. The game's
light pass is snapshotted to read its lights per draw. Then, before MetalFX, a compute pass
traces shadows, GI, reflections and fog from the depth buffer and composites them into the
HDR scene colour, with temporal accumulation along the motion vectors. The game's water layer is
hidden, its positions built into a structure of their own right after it, and the water drawn
over its pixels by its own pass. The F9 switch and the
settings go through the runtime's own `bbport.ini` and menu.

## Credits

- [bloodborne-mac-rt](https://github.com/kairess/bloodborne-mac-rt) by kairess: the Metal ray
  tracing patch this repository is built on (`patches/0001-metal-ray-tracing.patch`).
- [bloodborne-runtime](https://github.com/bloodborne-native/bloodborne-runtime),
  [bloodborne-mac](https://github.com/bloodborne-native/bloodborne-mac) and
  [bloodborne-launcher](https://github.com/bloodborne-native/bloodborne-launcher) by
  bloodborne-native: the runtime this patches, its Metal renderer, object motion and MetalFX
  path. Their own credits (shadPS4 and others) are in the runtime's `docs/CREDITS.md`.
- [bloodborne-pc-path-tracing](https://github.com/Joaovitor404silva/bloodborne-pc-path-tracing)
  by Joaovitor404silva: the path tracing design and look guide this follows, its slices 1 and 2,
  its alpha test, its lamps and flames, halos and water sheets, ported to Metal.
- [bloodborne_path_tracing](https://github.com/BigYig/bloodborne_path_tracing) by BigYig: light
  through leaves and its water's fog, ported to Metal.

## License

GPL-2.0-or-later, as bloodborne-runtime and bloodborne-pc-path-tracing (`LICENSE`). The release
app is bloodborne-mac's (GPL), with the components and licences its own release lists; its source
is bloodborne-mac v0.10.3 and bloodborne-runtime `c61d264` with this repository's `patches/`.

This is an unofficial fan project, not affiliated with Sony Interactive Entertainment,
FromSoftware or Apple. *Bloodborne* is a trademark of Sony Interactive Entertainment.
