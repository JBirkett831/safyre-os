# Saf3D — design

_2026-12-10. Owner-requested and approved; approach and staging agreed in brainstorming.
Name "Saf3D" chosen by the owner (crate, binary and app id `saf3d`)._

## Why
The owner likes the look and results of renders made with Bryce (the
late-90s landscape and object renderer): glossy chrome, glass, fractal
mountains, hazy skies, mirror-flat water. They want a 3D designer native to
Safyre OS that does everything Bryce could do (except animation), and
better where possible, to make **custom graphics with a retro feel**.
Words and logos in those graphics matter: 3D text like the old Mac app
Elefont (Armanisoft) made, which fed Bryce.

Success: the owner can build a scene (shapes, text/logos, terrain, sky,
water, materials, lights), press Render, and get a picture with that
classic ray-traced look, saved as PNG, without leaving Safyre.

## Goals (all stages)
"Every way Bryce could", minus animation, plus Elefont-style text:

- **Objects:** sphere, cube, cylinder, cone, torus, pyramid, disc, square
  (flat), endless ground plane, endless water plane, endless cloud plane;
  terrains; 3D text; extruded logos (SVG outlines); picture objects (a flat
  picture with see-through parts cut out, for dropping logos and artwork
  into a scene; stage 2); endless slabs (a thick ground/water layer,
  stage 4); rocks; trees; metaballs;
  symmetrical lattice (a terrain mirrored into a closed shape); imported
  models (OBJ, glTF). Group/ungroup, duplicate, replicate (n copies with a
  step move/turn/scale), align, randomise (scatter position/turn/size).
- **Cutting and joining (booleans):** any object can be marked "cuts"
  (subtracts), "joins" (union) or "keeps only overlap" (intersect) within a
  group, as in Bryce, and the renderer computes the result exactly.
- **Terrain:** fractal generation (several noise styles), sculpt brushes
  (raise, lower, smooth, flatten, roughen), erosion (water/thermal), heightmap
  import from an image, resolution choice; materials that change with
  height and steepness (snow on peaks, rock on cliffs, grass on flats).
- **Sky and atmosphere:** sun and moon (position by dragging on a dome or by
  time of day), sky colour gradient, haze, fog (height-limited), 2D cloud
  layers (stage 1) and real 3D clouds (stage 4), stars, rainbow, sun glow;
  overall light colour and ambient level.
- **Materials:** colour, gloss/highlight, mirror reflection, transparency
  with refraction (glass, water, gems), bump, and procedural 3D patterns
  (checker, marble, wood, stone/granite, noise, clouds, rust, stripes,
  rings) with two-or-more colour mixes; picture textures (stage 4);
  volume materials (smoke/fog inside objects, stage 4); layered materials
  (several patterns driving different properties and mixed together, as
  Bryce's deep texture editing did; stage 4). A library of
  ready-made presets (chrome, gold, brass, glass, water, ice, marble, wood,
  plastic, rubber, rock, sand, snow…) the owner can tweak and save.
- **Lights:** sun (directional), point, spot, square spot, area (stage 4
  for the last two); colour, strength, falloff; "gel" (pattern projected by
  a light, stage 4).
- **Camera:** free camera with field of view; quick views (front, top,
  side, from camera); depth blur with focus distance (stage 4).
- **Render:** classic ray tracing (see Approaches): mirror reflection,
  refraction, sharp shadows; antialiasing levels; optional soft shadows,
  blurred reflections, depth blur, gentle sky light (each a switch,
  stage 4). Renders draw progressively in place (coarse → sharp), can be
  stopped, and are saved as PNG at any size the owner picks (presets like
  1920×1080, 1080×1080, 3840×2160, plus custom).
- **3D text and logos (Elefont-like):** type text in any installed font;
  depth; bevel style (rounded, chiselled, stepped, flat) and size, front and
  back set separately; letter spacing; multi-line with alignment; text
  stays editable (it's an object with settings, not a frozen mesh until
  exported). SVG outline import extruded the same way.
- **Export:** rendered pictures as PNG (main), JPEG; models (text, logos,
  terrains, whole scene) as OBJ (+MTL) and glTF (.glb). No FBX (Autodesk
  format; OBJ/glTF cover the same uses). Claude's call on what an exported
  model carries (the owner's main output is pictures): geometry plus one
  flat colour, gloss and see-through amount per material. Left out: endless
  planes, sky/haze/fog, procedural patterns (no texture baking, which would
  need UV layout), volumes and 3D clouds. Booleans and metaballs are
  computed exactly only at render time; export writes their separate
  parts. Picture objects export as a quad with the picture as its texture.
- **Scenes kept automatically** like Safyre Image: every scene is kept in
  the app's data folder, saved continuously; opening the app shows a
  gallery of scenes (with their last render or preview as the bead
  picture). Undo/redo at least 50 steps.

## Stages (agreed with the owner)
Each stage ships something usable.

1. **First pictures:** the app, editor, view navigation, primitive shapes,
   endless ground and water planes, camera, sun + sky gradient + haze + fog
   + 2D cloud layers, core materials (colour, gloss, mirror, glass, bump,
   every listed pattern) with presets, sun + point lights, ray-traced
   progressive render, Save PNG, scenes kept + gallery, undo.
2. **3D text, logos and picture objects:** as above; OBJ and glTF export
   of objects and scenes.
3. **Terrain:** generation, sculpting, erosion, heightmap import,
   height/slope materials.
4. **The rest of "every way":** booleans, 3D clouds, rocks and tree makers,
   metaballs, symmetrical lattice, picture textures, volume materials, spot/
   square/area lights, gels, soft shadows, blurred reflections, depth blur,
   sky light, moon/stars/rainbow, replicate/align/randomise, groups, model
   import (OBJ/glTF).

## Non-goals
- Animation of any kind (owner: not needed).
- Opening Bryce scene files or importing its materials (owner: not needed).
- FBX import/export.
- Modern physically-based path tracing as the main renderer (owner chose
  the classic look).
- Being Blender: no polygon modelling, UV unwrapping, sculpting of meshes
  (other than terrains), rigging, physics.

## Anti-goals
- Copying Bryce's name, interface, icons, artwork, bundled presets or
  scenes. Abilities are matched; the look is Safyre's own.
- A render look that reads as "modern 3D" by default. The default must be
  the crisp classic ray-traced look; extra realism is opt-in.
- Losing work: scenes are kept automatically; a crash loses nothing.
- Corner-placed controls (the drop clips corners).
- Any network use.
- The editor stuttering while a render runs (the render runs off the
  window thread and can be stopped).

## Constraints
- Runs in a meniscus drop: fills an oval; nothing in the corners.
- Same stack and look as Safyre Files / Image: Rust, winit + glutin + glow,
  hand-drawn drop UI, black/white chrome, glass beads and pills.
- M2 MacBook Pro: 8 cores, 8 GB RAM, Asahi OpenGL 4.6 (compute shaders
  available).
- Packaged in safyre-os, built in the owner's COPR; public GitHub repo
  JBirkett831/saf3d only with owner OK.

## Approaches (owner handed Claude the how; Claude picked B)
- **Renderer style (owner chose A of: classic ray tracer / modern path
  tracer with retro presets / both):** classic Whitted-style ray tracing with
  optional distribution effects (soft shadows etc.) as switches.
- **Where rendering runs:**
  - A. Ray tracing on the graphics chip (compute shaders): real reflections
    in the live view, very fast renders; hard to test/debug, complex GPU
    data structures for terrain and text meshes.
  - **B. Ray tracing on the processor, all 8 cores (picked):** the editing
    view is a fast OpenGL raster preview (shaded shapes, approximate
    materials, sky); Render traces the true picture on the CPU,
    progressively, in place. Simple, fully testable, exact. A GPU renderer
    can be added later behind the same scene description if renders feel
    slow.
  - C. Both, with CPU as the reference: fastest, but two renderers to keep
    matching.

## The look (Claude's call, matching Safyre Image; owner may change)
- The 3D view fills the drop: a ground grid fading into the sky gradient.
- **Tool beads, left inner edge:** Select/move, Turn, Size, Camera (orbit),
  Add shape (pill of shapes), Add text, Terrain (stage 3), Sky, Light.
  Clicking the chosen tool's bead again closes its pill; Esc puts the tool
  down (as Safyre Image).
- **Object beads, right inner edge:** one per object (or group), top to
  bottom in creation order, showing a tiny picture of its material; dark
  ring = selected; hover = name; right-click: duplicate, rename, hide, group,
  delete, material…; drag onto another to group (stage 4).
- **Scene bead, top middle:** Back to gallery, New, Render, Render size…,
  Save PNG…, Export model…, Undo, Redo.
- **Selected object:** a pill with its settings (material preset chip +
  "Edit material", position/turn/size numbers typed exactly as in Safyre
  Image, shape settings such as text/bevel). Gizmos on the object in the
  view: arrows (move), rings (turn), boxes (size), axis-locked by grabbing
  one.
- **Material pill:** preset beads + colour wheel (Safyre Image's) and
  sliders for gloss, mirror, see-through, bend (refraction), bump, pattern
  and pattern scale; a small rendered ball previews it (rendered by the
  real tracer).
- **Sky pill:** sun dome you drag the sun on, sky top/horizon colours,
  haze, fog amount and height, cloud cover, ambient.
- **Render:** draws over the view in the drop, progressively; a thin pill
  shows progress and Stop / Save PNG. Clicking anywhere returns to editing.
- **View navigation:** two-finger scroll or right-drag orbits, Shift+scroll
  or middle-drag pans, Ctrl+scroll / pinch-later zooms; quick-view buttons
  (front/top/side/camera). The view and the render camera are separate:
  "Camera" tool moves the render camera; a "look through camera" toggle.

## Files and system
- Scenes kept in the app data folder: one folder per scene with a JSON
  scene description (versioned schema) + any big data as files (terrain
  heightmaps as 16-bit PNG, imported meshes) + the last render as a PNG
  thumbnail. Claude's call, mirroring Safyre Image's kept pictures.
- Save PNG / export use the portal pickers (as Safyre Image).
- Fonts from fontconfig (as Safyre Image's text).

## Quality targets (Claude's call)
- Editing view stays at display rate with 100 objects and a 512×512 terrain.
- Stage-1 scene (≈10 shapes, mirror + glass, water, haze) at 1920×1080
  with 4× antialiasing renders in under ~30 s on the M2; first coarse pass
  under 1 s.
- Renders of the same scene and settings are identical (seeded sampling),
  so render tests can compare pictures.

## Scope note
The Goals list is the full scope (Claude checked it against Bryce's
abilities after review; picture objects, endless slabs and layered
materials were added). Bryce's 2D post-render filters are left out:
finished pictures can be touched up in Safyre Image.

## Builder's calls already made (from review)
- The plan covers stage 1 in implementation detail; stages 2–4 are a
  roadmap, each planned in detail when the previous one ships.
- From stage 1 the tracer's core is ready for stage 4: hits report
  entry/exit intervals (for exact booleans), and lights are sampled (for
  area lights and soft shadows).
- Renders run on a snapshot of the scene, so editing continues meanwhile.
- Bead/pill/colour-wheel UI code is copied from Safyre Image (no shared
  crate, so shipped apps stay untouched); unsafe code only in the GL
  modules, as in Safyre Image.
- Render sizes are capped to fit in 8 GB (e.g. 8192×8192).
- In booleans, a terrain counts as a closed slab.

## Left to the builder
- Ray tracer internals: BVH (for meshes, text, terrain), exact intersection
  routines per primitive, sampling patterns, tile scheduling (rayon).
- Procedural pattern formulas (noise family, marble/wood functions) and the
  preset values, tuned to look right; terrain stored as a heightfield traced
  directly (grid traversal) or meshed, whichever is faster.
- Text: font outlines → polygons (triangulation with holes) → extrusion and
  bevel geometry; crate choices (e.g. ttf-parser/fontdb, lyon or earcut).
- Raster preview shading model; gizmo drawing and picking.
- Undo storage, scene schema details, autosave timing.
- Exact bead/pill sizes and placement (reuse Safyre Image's layout code).
