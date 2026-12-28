# 15 — Rendering

> Status: first version, 2026-12-22. Checked in simulators only. Speed on a real phone is **not measured yet**.

SceneKit draws the objects, materials and shadow maps into an HDR image and a depth image. Our own Metal passes do the rest. The look still follows [05 — Art Direction](05-art-direction.md): readability beats realism.

## One frame

| Step | What it does | Where |
|---|---|---|
| Scene | Physically based materials, sun with cascaded soft shadows, light from the HDR sky | SceneKit, `Materials.swift`, `WorldRenderer.swift` |
| Sun's view | Every other frame, on High only: depth as the sun sees it, 150 m across, so the next step knows where sunlight reaches | `Pipeline.swift` |
| Occlusion and contact shadows | Half resolution. Darkens creases, and marches towards the sun for gaps a shadow map misses | `shade` |
| Light rays | Half resolution. Walks each view ray through the mist and adds up the light it sends back, in sun and in shade | `mist` |
| Compose | Sky, sea reflections (screen first, then sky), haze that thickens with distance and near the ground, light rays, motion vectors | `compose` |
| Temporal anti-aliasing | Adds up 16 sub-pixel camera offsets, and upscales to the screen | `temporal` |
| Motion blur | Follows motion vectors. Only moving things smear | `tileMax`, `motionBlur` |
| Bloom and exposure | Six-level bloom, slow exposure within a narrow range | `bloomDown`, `bloomUp`, `meter` |
| Output | Edge smoothing, sharpening, ACES tone curve, slight vignette and grain | `screenF` |

## Sky and materials are generated

`Forge` makes them on the GPU at launch, so there are no image files or licences to track.

- **Sky:** light scattering through the atmosphere plus raymarched clouds, stored as an HDR panorama. It is also the light source for every material and reflection.
- **Materials:** 16 tiling surfaces (brick, planks, sand, asphalt, plastic and so on). Each holds a normal map, roughness and fine colour. The mesh's pattern id picks the surface.
- **Wear:** a 17th map of scuffs, smears and grime, laid over every other surface at an angle to its pattern so the two never line up. It makes no surface perfectly clean. Smears and grime raise roughness, most on glossy surfaces. Scuffs bend the normal, most on what shines. Grime darkens colour, and on metal it also lowers metalness, because tarnished metal is no longer bare metal. Leaves and glass are left out. `-wear 0` (iOS) or `gl.fx.wear = 0` (web) turns it off for comparison.

A new object gets all this by using a material from `Materials`. A custom material needs `Forge.arguments` in its shader and a call to `Forge.dress`.

## Light rays and mist

A ray of light is a lit stretch of mist beside a shaded one, so the game needs mist and it needs to know where the sun reaches.

- **Mist** pools where the map says (`WorldMap.mist`). In Marlow Point that is the grove west of the camp lake. It lies below 8 m, drifts, and hides what is far away. Everywhere else the air is thin and a beam shows only faintly.
- **Where the sun reaches:** SceneKit does not share its shadow maps. On iOS a second camera at the sun draws the scene's depth into its own image. The browser version already has shadow maps and uses those.
- To see the scene without it, launch with `-rays 0`. `-eye "x,y,z,x,y,z"` holds the camera at the first point, looking at the second.

## Moving objects

SceneKit cannot output motion per vertex. Anything that moves is listed as a `Mover`: a node with a box around it. Pixels inside the box use that node's motion. Swinging arms and legs therefore use the whole body's motion, not their own.

## Keeping it fast

- The scene is drawn below screen resolution, and the temporal pass rebuilds the detail.
- The resolution drops when the GPU passes 80% of a frame's time, or when the phone gets hot. It rises again when there is room.

| Setting | Scene resolution | Leaves out |
|---|---|---|
| Battery | 45–67% | Occlusion, contact shadows, motion blur, screen reflections, light rays |
| Balanced | 50–77% | Screen reflections, light rays |
| High | 50–87% | Nothing |

Motion blur eases off while aiming. It is off with **Reduce motion**, and has its own switch in Settings.

## Known limits

- The first match after an install can stutter while shaders compile.
- Only the sea has screen-space reflections. Other surfaces reflect the sky, not nearby objects.
- See-through things, such as the Soak wall, have no motion or depth of their own.
- Light rays cost a second drawing of the scene on iOS. That cost is **not measured on a phone**, which is why only High has them. The browser version has them on Balanced and High.

To see timings, launch with `-stats`. GPU time is only meaningful on a real device.
