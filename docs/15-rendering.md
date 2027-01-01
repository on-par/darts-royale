# 15 — Rendering

> Status: first version, 2026-12-22. Checked in simulators only. Speed on a real phone is **not measured yet**.

SceneKit draws the objects, materials and shadow maps into an HDR image and a depth image. Our own Metal passes do the rest. The look still follows [05 — Art Direction](05-art-direction.md): readability beats realism.

## One frame

| Step | What it does | Where |
|---|---|---|
| Scene | Physically based materials, sun with cascaded soft shadows, light from the HDR sky | SceneKit, `Materials.swift`, `WorldRenderer.swift` |
| Sun's view | Every other frame, on High only: depth as the sun sees it, 150 m across, so the next step knows where sunlight reaches | `Pipeline.swift` |
| Mirror image | On High only: the scene drawn again at half size from under the water, for the one stretch of water that is a mirror this frame | `Pipeline.swift` |
| Occlusion and contact shadows | Half resolution. Darkens creases, and marches towards the sun for gaps a shadow map misses | `shade` |
| Light rays | Half resolution. Walks each view ray through the mist and adds up the light it sends back, in sun and in shade | `mist` |
| Compose | Sky, water reflections (the mirror image, or else the screen, then sky), haze that thickens with distance and near the ground, light rays, motion vectors | `compose` |
| Temporal anti-aliasing | Adds up 16 sub-pixel camera offsets, and upscales to the screen | `temporal` |
| Depth of field | In the menus only: blurs what is nearer or farther than your Contender's eyes | `lens` |
| Motion blur | Follows motion vectors. Only moving things smear | `tileMax`, `motionBlur` |
| Bloom and exposure | Six-level bloom, slow exposure within a narrow range | `bloomDown`, `bloomUp`, `meter` |
| Output | Edge smoothing, sharpening, ACES tone curve, slight vignette and grain | `screenF` |

## Sky and materials are generated

`Forge` makes them on the GPU at launch, so there are no image files or licences to track.

- **Sky:** light scattering through the atmosphere plus raymarched clouds, stored as an HDR panorama. It is also the light source for every material and reflection.
- **Surfaces:** 22 tiling surfaces and one of wear. Plaster, clapboard siding, brick, planks, shingles, glazed tiles, concrete, corrugated sheet, cloth, grass, leaves, sand, asphalt, earth, moulded plastic, brushed metal, paving setts, bark, roof gravel, dressed stone, grip stipple and ribbing. The mesh's pattern id picks the surface (`Pattern` in `WorldMap.swift`).
- **Three maps for each.** The first holds a normal map, roughness and lightness. The second, at half the size, holds the colours a surface brings of its own, whatever the object's colour: mortar between bricks, bare wood where paint has chipped, rust round a screw, moss under a shingle, weeds between setts.
- **The third map** is also at half size. It holds height, how open each point is to the sky, where the surface is bare metal, and where it is glazed or oily. It gives joints their shade, steel sheet its shine between patches of rust, and tiles their clear coat.
- **Relief:** brick, paving, stone and other deep surfaces use the height to shift what you see with the angle you see it from, so joints look sunk. It fades out between 14 and 26 m. High takes 14 steps per pixel, Balanced 8, Battery none. iOS picks the number at launch, so a change of setting needs a restart. Depths are drawn about twice as deep as they measure, because true depths do not read at play distance.
- **Parts of one object** can be different materials: paint, glass, chrome, steel, brass, rubber and foam (`Stuff` in `Mesh.swift`). Each sets its own roughness, metalness and clear coat. Paint, chrome and glass carry a fifth of the usual wear, because at full strength it looks like camouflage.
- **Reflections of the town (browser only):** a small cube picture of the surroundings follows the camera. One face is repainted each frame on High and every second frame on Balanced. Battery has none. People and held things are not in it. Rougher surfaces read a blurrier copy.
- **Written once.** The surfaces are in `Forge.metal` between `SURFACES-BEGIN` and `SURFACES-END`, in what Metal and GLSL share. `web/tools/surfaces.mjs` copies that part into the browser version at build time. Change a surface there and both versions change.
- **Size:** 1024 pixels a side, 512 on Battery and, in a browser, on phones and slow computers. That is about 190 MB of graphics memory, or 48 MB at the smaller size. These are calculated, **not measured on a phone**.
- **Wear:** one more map of scuffs, smears and grime, laid over every other surface at an angle to its pattern so the two never line up. It makes no surface perfectly clean. Smears and grime raise roughness, most on glossy surfaces. Scuffs bend the normal, most on what shines. Grime darkens colour, and on metal it also lowers metalness, because tarnished metal is no longer bare metal. Leaves and glass are left out.
- **Weather:** anything that stands outdoors also varies in lightness over a few metres, which hides the repeat of its map, and upright faces carry faint runs where rain comes down them. Things you hold are left out.
- `-wear 0` (iOS) or `gl.fx.wear = 0` (web) turns wear and weather off for comparison. `-relief 0` or `gl.fx.relief = 0` turns off the third map and relief. `gl.fx.town = 0` turns off reflections of the town.

**The ground** is one mesh with two paintings. The first is its colour. The second (`paintGround(kinds: true)`) says where it is paved and where it is beach. The shader lays grass, asphalt and earth by the first painting's colour, and setts and sand by the second.

A new object gets all this by using a material from `Materials`. A custom material needs `Forge.arguments` in its shader and a call to `Forge.dress`.

## Light rays and mist

A ray of light is a lit stretch of mist beside a shaded one, so the game needs mist and it needs to know where the sun reaches.

- **Mist** pools where the map says (`WorldMap.mist`). In Marlow Point that is the grove west of the camp lake. It lies below 8 m, drifts, and hides what is far away. Everywhere else the air is thin and a beam shows only faintly.
- **Where the sun reaches:** SceneKit does not share its shadow maps. On iOS a second camera at the sun draws the scene's depth into its own image. The browser version already has shadow maps and uses those.
- To see the scene without it, launch with `-rays 0`. `-eye "x,y,z,x,y,z"` holds the camera at the first point, looking at the second. In a browser, `window.__game.gl.fx.eye = [x, y, z, x, y, z]` does the same, and `null` lets it go.

## Distance

Far things look far for three reasons, all applied where the haze is (`compose` on iOS, `air()` on the web), from 25 m out and levelling off over a few hundred metres:

- **Colour drains first.** Up to half the saturation goes.
- **Contrast follows.** Lights and darks move towards the brightness of the haze, by up to a third.
- **Blue comes in.** The haze itself is bluer away from the sun, and a little more of it lies over blue than over red.

The sky is left alone. Near things, where the play is, are not changed. `-depth 0` (iOS) or `gl.fx.depth = 0` (web) leaves only the plain haze, for comparison.

## Depth of field

In the menus the camera behaves like one with a wide aperture: your Contender's eyes are sharp and the pier behind them is soft. A match keeps everything sharp, because you need to see what you are aiming at.

- A `PipelineSource` gives the distance to focus on (`focus`, in metres straight ahead). `MenuStage` gives the distance to the Contender's eyes. `GameSession` gives 0, which switches the step off.
- Each pixel gets a disc that grows with how far its depth is from the focus distance, up to about 1% of the screen height. A band of a tenth of the focus distance either side stays fully sharp, so the whole face is in focus and not only the eyes.
- The blur gathers samples over that disc, but a sample only counts if its own disc reaches the pixel. So the sharp Contender never smears onto the blurred background.
- iOS: the `lens` kernel after the temporal pass, 16 samples on Balanced and 32 on High. Web: the `LENS` pass before bloom, 20 and 40 samples. Battery leaves it out on both.
- `-focus 0` (iOS) or `gl.fx.focus = 0` (web) turns it off for comparison.

## Water as a mirror

The sea and the camp pond show the world upside down: the pier, the Ferris wheel, cabins, trees and Contenders.

- **How:** the scene is drawn a second time from where a mirror would put the camera, under the surface, with everything below the waterline cut away. Water then looks that picture up at its own place on screen, pushed sideways by its ripples.
- **One mirror a frame:** `WorldMap.mirror(from:)` picks it. The pond wins within about 90 m of it; elsewhere it is the sea. A map names its pond with `WorldMap.pond`.
- **iOS:** a third camera (`mirrored`) with its near plane laid along the water (`projection(_:cutAt:)`), because SceneKit has no clip planes. The cut is 2 cm above the surface so the water does not appear in its own reflection.
- **Web:** the same instances are culled against the mirrored view and drawn with triangle winding reversed. The fragment shader discards what is below the surface.
- The mirror image has no see-through things, no occlusion pass and no light rays. Where it is empty the water shows the sky as before.
- `-mirror 0` (iOS) or `gl.fx.mirror = 0` (web) turns it off for comparison.

## Moving objects

SceneKit cannot output motion per vertex. Anything that moves is listed as a `Mover`: a node with a box around it. Pixels inside the box use that node's motion. Swinging arms and legs therefore use the whole body's motion, not their own.

## Keeping it fast

- The scene is drawn below screen resolution, and the temporal pass rebuilds the detail.
- The resolution drops when the GPU passes 80% of a frame's time, or when the phone gets hot. It rises again when there is room.

| Setting | Scene resolution | Leaves out |
|---|---|---|
| Battery | 45–67% | Relief, reflections of the town, occlusion, contact shadows, motion blur, screen reflections, light rays, mirror image, depth of field |
| Balanced | 50–77% | Screen reflections, light rays, mirror image |
| High | 50–87% | Nothing |

Motion blur eases off while aiming. It is off with **Reduce motion**, and has its own switch in Settings.

## Known limits

- The first match after an install can stutter while shaders compile.
- Only the sea and the camp pond mirror their surroundings. On iOS, other water (the pool, the fountain) and other surfaces reflect the sky, not nearby objects. In the browser they also reflect the town, from one small picture, so reflections are approximate in place and blurred.
- The mirror image draws the scene again (on iOS a third time, on High). That cost is **not measured on a phone**. The browser version has it on Balanced and High.
- See-through things, such as the Soak wall, have no motion or depth of their own.
- Light rays cost a second drawing of the scene on iOS. That cost is **not measured on a phone**, which is why only High has them. The browser version has them on Balanced and High.

To see timings, launch with `-stats`. GPU time is only meaningful on a real device.
