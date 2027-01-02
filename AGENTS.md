# AGENTS.md

Notes for coding agents working on this repository. Read this before changing a patch.

## What this repository is

A patch series for [bloodborne-runtime](https://github.com/bloodborne-native/bloodborne-runtime)
at commit `c61d264` (the runtime bloodborne-mac v0.10.3 ships), released as a ready app
(`scripts/package.sh`, see Releases). `scripts/setup.sh` clones the runtime into `runtime/` (git-ignored), applies every patch in
`patches/` in order and runs the runtime's `build.sh`. It records applied patches with their
checksum in `runtime/.git/bb-mac-rt-patches`: a second run applies only new ones, and a patch that
changed resets `runtime/`'s sources and applies everything again.

- `0001-metal-ray-tracing.patch` is the upstream ray tracing patch (kairess). It adds most of the
  code, mainly `gpu/shim/bbnr_rt.mm`. It is never edited.
- `0002-fork.patch` is all of this fork's fixes and additions. It touches only ten files:
  `gpu/shim/bbnr_rt.mm`, `gpu/shim/bbnr_rt.h`, `gpu/shim/bbport_settings.h`,
  `gpu/shadps4/video_core/renderer_vulkan/vk_rasterizer.cpp` and `vk_rasterizer.h`,
  `gpu/shadps4/video_core/renderer_vulkan/vk_pipeline_cache.cpp`,
  `gpu/shadps4/video_core/renderer_metal/mtl_vk_layer.mm`,
  `gpu/shadps4/video_core/renderer_vulkan/vk_temporal_upscaler.cpp` and `vk_temporal_upscaler.h`,
  `gpu/shadps4/video_core/renderer_vulkan/vk_scene_resolution.cpp`.
- `tools/rt_light_table.py` finds the game's light shaders (the light layouts in
  `bbnr_rt_lights.inc`).

## Conventions

- Two patches only: kairess's `0001` and this fork's `0002-fork.patch`. Every change goes into
  `0002-fork.patch`; each behaviour sits behind its own `BB_RT_*` switch, so it can be turned off
  without removing code. The git history of `patches/0002-fork.patch` is the record of changes.
- One commit per change (a fix, a feature or a port), with Conventional Commits: `feat(rt): …`,
  `fix(rt): …`, `perf(rt): …`, `fix(upscaler): …`, `build(setup): …`, `docs(readme): …`. The body
  says what was wrong or what changed, in a few sentences, with numbers when measured. Say only
  what was shown: a change that fixed a measured cause of unproven visible effect says so.
- Every commit made with an agent ends with the trailer
  `Co-Authored-By: Claude <noreply@anthropic.com>` (after a blank line; the author stays the
  user's git identity).
- Commit messages say what changed and why; no status notes such as "not yet seen in game".
- Never push (plain or forced) without the user's explicit OK for that push.
- A diagnostic written for one bug hunt (a log line, a debug switch, a probe) is removed once the
  bug is solved: no leftover diagnostics in the patch.
- Every new setting goes into the README's settings table with its default.
- `README.md` explains each addition in detail: what it does, where it shows and its settings;
  the recommended settings string setting by setting; the fixes with their cause; what is ported
  from the references and what is open. Update it with every feature or fix.

## Making or changing a patch

Change the fork patch in a scratch clone, with `0001` as the base:

```bash
REPO=$PWD                                 # this repository
git clone -q --shared runtime "$TMPDIR/rt"
cd "$TMPDIR/rt" && git checkout -q c61d264
git apply "$REPO"/patches/0001-metal-ray-tracing.patch
git add -A && git commit -qm base        # the fork patch is the diff against this
git apply "$REPO"/patches/0002-fork.patch
# edit, then:
git diff > "$REPO"/patches/0002-fork.patch
```

The Metal kernels are a source string compiled when the game starts, so the build does not check
them. Compile the `kSource` string with `MTLDevice newLibraryWithSource` (a few lines of
Objective-C) before installing.

Build and install from the repository root. `scripts/setup.sh` sees the changed patch, resets
`runtime/`'s sources, applies both patches and builds (ignored files such as the build output,
`deps/` and `bbport.ini` stay).

```bash
bash scripts/setup.sh
bash scripts/package.sh rt0 --no-build        # the app as released, in dist/work/
ditto "dist/work/Bloodborne RT.app" "/Applications/Bloodborne RT.app"
```

Install the packaged app, not a bare copy of `libbbgpu.dylib`: the build's `bb-probe` and
`libbbgpu.dylib` carry rpaths into `runtime/`, so a copied file loaded the build folder's library
instead of the app's. `package.sh` sets the rpaths as in the official app. Check `pgrep -x
bb-probe` first: the game must not be running.

A scratch clone holds one commit per step (`base`, then the work): the fork patch is
`git diff <base>`, so check `git log` for where `base` is before writing it (`HEAD~N` moves with
every commit).

The user's shell is fish: commands for the user to run go in fish syntax.

## Releases

- A release is `dist/Bloodborne-RT-v<app version>-rt<n>-macos-arm64.zip` from
  `bash scripts/package.sh rt<n>`: bloodborne-mac's own app of that version (downloaded, checked
  by the SHA-256 in the script) with this repository's `bb-probe` and `libbbgpu.dylib`, named
  Bloodborne RT, with bloodborne-mac's bundle identifier (settings and saves shared with the
  official app). Every other file stays the official download's.
- Tag `v<app version>-rt<n>` on the commit it was built from, and upload the zip and
  `SHA256SUMS.txt` to the GitHub release. Creating a tag or a release needs the user's OK, as a
  push does. Test the packaged app in game before.
- A new bloodborne-mac version: move the patches to its runtime commit first (`setup.sh`'s
  `RUNTIME_COMMIT`), then `package.sh`'s `APP_VERSION` and `APP_ZIP_SHA256` (GitHub lists the
  asset's digest), and start again at `rt1`.

## How the ray tracing is structured (`bbnr_rt.mm`)

- **Two entry points.** `EndLights` hooks the game's light pass, at any resolution and preset:
  light culling, lamp shadows, moon shadows, reflections, and the composite (`rt_lcomp`).
  `Encode` (from `RunRayTracing`, the upscaler) runs GI, fog shafts, auto exposure, the denoiser
  inputs and the 300-frame stats, with MetalFX and "Live resolution changes" on
  (`live_resolution=1`: the game keeps its 1920×1080 targets, a reduced scene is drawn into
  proxies). A 1920×1080 output runs it in `TemporalUpscaler::Run()` (any preset; the MetalFX
  denoiser upscales), another output in `RunScaledRayTracing()` at the same trigger (the upscale
  itself stays in `RunScaled()`, on the tonemapped frame; the denoiser gets it as linear light
  through `BbRt::TonemapInverse` and `TonemapForward`, the reference's reversible tonemap). Without live changes
  a non-1080p output is a start-up patch (the game's targets at the patched size) and only
  `EndLights` runs. `BuildScene` (BLAS/TLAS) runs from whichever comes first in the frame.
- **Water (`BB_RT_WATER_SHEET`).** The game's water layer (ps `e3021062`) gets a position store
  without the motion attachment (`motion_vectors` 2 in the pipeline key) and is hidden by a 1-pixel
  scissor (an empty one skips the draw, its vertex shader too). Right after it
  (`RtWaterAfterLayer`, at the next draw) `BbRt::Water` builds a primitive structure from that
  frame's positions, shades the water per pixel (reflection rays on the frame's TLAS with the
  largest light run's setup) and replaces its pixels in the layer's colour target.
- **Reduced scene (proxies).** With a reduced scene every scene target the hooks read or draw
  into is its proxy (`Rasterizer::RtTexture`, `SceneTargets`); the full-size image is stale then.
  The light pass needs all its inputs at one size: a mismatch logs `input sizes:` and falls back
  (the normal from depth: faceted light).
- **`BB_RT_LOOK`.** 1 (default): the patch draws the lights itself (direct mode, inverse
  square, fills removed, `BB_RT_DL_*` settings, reach `BB_RT_DL_RANGE` = 3× the game's range).
  0: the game's own lighting with RT shadows on top. The patch only darkens the game's light by
  its shadow, and adds or removes a light's extra share through `GpuLight::lamp.x` (raise ×
  flicker).
- **Light classes** (`LightKind`): 0 a real source, 1 a fill (no shadow rays in direct mode),
  2 the light following the hunter. Game light models: 0 smooth, 1 inverse square (the game's
  lamps and candles), 2 range/spot.
- **Lamps** (`LanternScale`): flame-coloured lights are tracked across frames (match within 1 m
  and 25 % colour sum). A warm hue, the lamp model or a latched flicker makes an emitter. Lights
  within 2 m of a still emitter belong to its fixture. A light that moved over 0.5 m (or is
  within 1 m of such a track, seen in the last 2 s) is carried. The floor
  (`BB_RT_FILL_LAMP_MIN`) raises emitters and fixture lights. `FlameEffects` adds flicker, sway,
  big-fire gain and fire lift, once per track per frame.
- **Checkpoint lamp**: a lamp-model light (3–8 m) with a small cool glow light (≤ 3 m, bluer
  than red) within 0.8 m, or a blue-white lamp-model light. Once found, it is remembered by
  world position for the session and its gain fades in. Lamp colours differ by area; the glow
  enters the light lists only near the lamp.

## GPU lifetime rules (the hangs were all here)

- The runtime's command buffers use **unretained references**: Metal does not keep a resource
  alive for queued work. Never drop a GPU object that queued work may use. Replace through
  `Bury(s, old)` (kept `KeepFrames` = 16 frames), or keep it.
- Textures sized by the light run go through `Sized(...)`, one set per size. A frame can have
  light runs of different sizes (a water mirror's second scene pass runs at half size).
- Ring slots are rewritten `Ring` (8) frames later without waiting for the GPU. The CPU may run
  up to 4 frames ahead (`ObjectMotion::FrameSlots`), so `Ring` must stay above that.
- The object-motion position history (the stored positions) is a buffer Metal does not track: the
  layer orders its own encoders with fences. Work encoded outside the layer that reads positions a
  draw just stored (the water pass) first encodes an event signal and wait on the command buffer.
- Metal's command queue holds `BB_METAL_QUEUE_DEPTH` (1024) command buffers. Every
  `scheduler.CommandBuffer()` in direct mode takes one, and none is freed until the frame is
  submitted, so do not open one per draw.

## Debugging

- Log: `~/Library/Application Support/bloodborne_mac/logs/last.log`, read it there (older runs
  sit next to it, named by date). The user runs the game. Settings go in the launcher's "Extra
  environment variables" field (`NAME=value` separated by spaces). The launcher drops `rt_*`
  keys from `bbport.ini`.
- `BB_RT_LIGHT_DUMP=<s> BB_RT_LIGHT_DUMP_GAP=<s> BB_RT_LIGHT_DUMP_COUNT=<n>
  BB_RT_LIGHT_DUMP_NEAR=<m>` lists the lights near the **camera** (it hangs behind the hunter:
  use 10 m, not 4), from `<s>` seconds after a level loads. World coordinates are the game's
  own and the same in every session and load: a position identifies a lamp across sessions
  (bloodborne_path_tracing's `rt_lamp_marks.txt` keys lamps the same way).
- `BB_RT_DEBUG=7` draws a disc at every light, `6` the visible share, `14` local lights, `18`
  light classes.
- The light pass logs why a run stopped or was skipped (rate-limited, `Ray tracing: frame N:`)
  and, when its inputs differ in size, `input sizes:` with each one.
- A hang: the log has a `GPU watchdog` line ("threads are waiting for each other": CPU side;
  "the GPU is stuck": GPU side). Sample the game process with
  `sample $(pgrep -x bb-probe) 10 -file "$TMPDIR/bb-sample.txt"` while it hangs (the launcher
  is a separate process).
- `MTL_DEBUG_LAYER=1 MTL_DEBUG_LAYER_ERROR_MODE=nslog MTL_DEBUG_LAYER_WARNING_MODE=ignore`
  reports invalid Metal use, including "being destroyed while still required" for lifetime
  bugs. `MTL_SHADER_VALIDATION=1` changes the timing enough to hide races.
- Bisect with existing switches before writing code: `BB_RT_LOOK=0`, `BB_RT_SHADOWS=0`,
  `BB_RT_MOON=0`, `BB_RT_SKIN_MASK=0`, `BB_RT_DYN_MASK=0`, `BB_RT_BLAS_CACHE=0`,
  `BB_RT_FILL_LAMP_MIN=0`, `BB_RT_DYN_NEAR=0 BB_RT_DYN_FAR=0`, `BB_RT_FLAME_FX=0`, and
  `BB_RT_LIGHT_CLEAR=100000` (no shadow rays at all with `LOOK=0`).
- Base a fix on what the log shows, not on a guess. Several wrong guesses cost a patch each.

## Reference: bloodborne-pc-path-tracing

The Windows path tracer (`Joaovitor404silva/bloodborne-pc-path-tracing`,
`source/gpu/shadps4/video_core/renderer_vulkan/rt/`) is the reference for lamps and flames
(`LampFloor`, `FlickerScale`, `FlameNoise`, `FlameSway`, the emitter pass in
`vk_ray_tracing.cpp`). Its defaults are tuned for soft emitters (source 0.2 × range) and GI that
flattens flicker. With small light sources and `LOOK=0`, much smaller flicker and sway look
right.

Not ported: its enclosure measure (lamps and fire pits are told apart by range and brightness
here), the held-torch test by the fire effect, ReSTIR DI, opacity micromaps, and GI for the
scaled (non-native) upscaler path.
