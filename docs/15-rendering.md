# 15 — Rendering

> Status: first version, 2026-12-22. Checked in simulators only. Speed on a real phone is **not measured yet**.

SceneKit draws the objects, materials and shadow maps into an HDR image and a depth image. Our own Metal passes do the rest. The look still follows [05 — Art Direction](05-art-direction.md): readability beats realism.

## One frame

| Step | What it does | Where |
|---|---|---|
| Scene | Physically based materials, sun with cascaded soft shadows, light from the HDR sky | SceneKit, `Materials.swift`, `WorldRenderer.swift` |
| Occlusion and contact shadows | Half resolution. Darkens creases, and marches towards the sun for gaps a shadow map misses | `shade` |
| Compose | Sky, sea reflections (screen first, then sky), haze that thickens with distance and near the ground, motion vectors | `compose` |
| Temporal anti-aliasing | Adds up 16 sub-pixel camera offsets, and upscales to the screen | `temporal` |
| Motion blur | Follows motion vectors. Only moving things smear | `tileMax`, `motionBlur` |
| Bloom and exposure | Six-level bloom, slow exposure within a narrow range | `bloomDown`, `bloomUp`, `meter` |
| Output | Edge smoothing, sharpening, ACES tone curve, slight vignette and grain | `screenF` |

## Sky and materials are generated

`Forge` makes them on the GPU at launch, so there are no image files or licences to track.

- **Sky:** light scattering through the atmosphere plus raymarched clouds, stored as an HDR panorama. It is also the light source for every material and reflection.
- **Materials:** 16 tiling surfaces (brick, planks, sand, asphalt, plastic and so on). Each holds a normal map, roughness and fine colour. The mesh's pattern id picks the surface.

A new object gets all this by using a material from `Materials`. A custom material needs `Forge.arguments` in its shader and a call to `Forge.dress`.

## Moving objects

SceneKit cannot output motion per vertex. Anything that moves is listed as a `Mover`: a node with a box around it. Pixels inside the box use that node's motion. Swinging arms and legs therefore use the whole body's motion, not their own.

## Keeping it fast

- The scene is drawn below screen resolution, and the temporal pass rebuilds the detail.
- The resolution drops when the GPU passes 80% of a frame's time, or when the phone gets hot. It rises again when there is room.

| Setting | Scene resolution | Leaves out |
|---|---|---|
| Battery | 45–67% | Occlusion, contact shadows, motion blur, screen reflections |
| Balanced | 50–77% | Screen reflections |
| High | 50–87% | Nothing |

Motion blur eases off while aiming. It is off with **Reduce motion**, and has its own switch in Settings.

## Known limits

- The first match after an install can stutter while shaders compile.
- Only the sea has screen-space reflections. Other surfaces reflect the sky, not nearby objects.
- See-through things, such as the Soak wall, have no motion or depth of their own.

To see timings, launch with `-stats`. GPU time is only meaningful on a real device.
