# 05 — Art Direction and Graphics

> Status: draft v0.1. Sources for technical claims are in [13 — Research Notes](13-research-notes.md).

## The honest answer on "GTA V / GTA VI graphics"

The brief asked for graphics at least as polished as GTA V or GTA VI. Research findings:

- **On iPhone:** the best-looking games are console ports that need the newest Pro models and run at about 30 fps below native resolution in single-player scenes. A 60–100 player battle royale at that fidelity across normal phones is not realistic.
- **In a browser:** not achievable today. The browser renderers available in every engine we looked at are mobile-class or weaker.
- **Engine features behind modern "next-gen" looks** (Unreal's Lumen lighting and Nanite geometry) do not work on iOS or in browsers.
- **A cautionary case:** the highest-fidelity mobile battle royale to date was taken offline in 2025 after failing to meet expectations with mobile players.
- **GTA-scale photorealism** is a several-hundred-person, nine-figure production.

What players actually mean by "GTA-level" is usually *polish*: consistent lighting, solid animation, a world that feels real and full, and nothing that looks cheap. That is the bar we commit to. Photorealism is not.

## Direction: "Premium Toy Realism"

**A believable, sunlit seaside town, rendered with slightly simplified shapes and rich materials, in which the blasters are the most beautiful objects on screen.**

| Element | Treatment |
|---|---|
| **Blasters** | Hero assets. Physically-based injection-molded plastic with subtle subsurface glow at thin edges, mold seams, screw ports, rubberized grips, clear windows showing internal springs and flywheels, wear and scuffs on older tiers. They should look like product photography. |
| **Foam** | Soft, matte, slightly squashy. Darts deform a little on impact. Light scatters through thin foam. |
| **World** | Real-world proportions and materials, simplified detail, saturated but natural color. Golden-hour and bright-midday lighting by default. |
| **Characters** | Stylized-realistic proportions (closer to modern animated film than to photo-scanned humans). Strong silhouettes. Tag vest and helmet beacon are always readable. |
| **Effects** | Clean and readable: projectile trails, vest panel lights, sprinkler mist with rainbows, foam suds. No smoke, fire, or debris clutter. |
| **UI** | Toy-packaging graphic design: bold type, die-cut shapes, sticker motifs. |

### Why stylized is the better choice, not just the cheaper one

- It runs well on a wide range of phones, which a free-to-play multiplayer game needs for population.
- It ages well. Stylized games still look good years later.
- It suits the subject. Toys are already stylized objects.
- It keeps projectiles and players readable, which the gameplay depends on.
- It costs much less than photoreal. Our researcher's unsourced estimate is roughly three to five times less art budget; treat that as a rough guide only.

## Visual pillars

1. **Readability beats realism.** A player must be able to see a dart in flight against any background.
2. **Light is the luxury.** High-quality baked global illumination, good skies, soft shadows, and reflections give the "expensive" look without heavy runtime cost.
3. **Materials tell the story.** Plastic, foam, rubber, sun-faded paint, wet boardwalk timber.
4. **Motion sells the toy.** Springs compress, slides rack, flywheels spin up visibly, darts wobble.

## Technical art approach by platform tier

| Tier | Target devices | Approach |
|---|---|---|
| **Mobile baseline** | Oldest supported iPhones | Mobile forward rendering, baked lighting, simplified shadows, aggressive level-of-detail, 30 fps with a 60 fps option at reduced resolution. |
| **Mobile high** | Recent and Pro iPhones, recent iPads | Mobile deferred rendering, more dynamic lights, better shadows and reflections, higher-resolution textures, 60 fps target. |
| **Browser** | Desktop browsers with WebGPU first | Same content as mobile baseline or mobile high depending on hardware; smaller map slice. |
| **PC and console (later)** | — | Dynamic global illumination, high-detail geometry, ray-traced reflections where available. Same art, higher ceiling. |

All art is authored once at high quality and scaled down per tier. The art team never builds a separate "mobile version" of an asset by hand if a pipeline step can do it.

## Performance budgets

Budgets for triangles, draw calls, texture memory, and frame time per tier are set during pre-production by measuring a test scene on real devices. They are not guessed in advance. Until measured, the rules are:

- 60 fps on recent devices, a stable 30 fps on the oldest supported device.
- No sustained thermal throttling in a 15-minute match on the baseline device.
- The initial download is small enough to install on cellular data; the rest streams or downloads in the background.

## Cosmetics and readability rules

- Skins change color, pattern, material finish, and small attached parts. They never change a blaster's silhouette beyond recognition, its tier band, or its sound cues.
- Projectile cosmetics (trail style, dart color) apply only on the owner's screen and teammates' screens where they could otherwise hide team-relation colors.
- Character outfits keep the vest panels and helmet beacon uncovered.

## Reference directions (for mood boards)

Gather references in these categories rather than copying any one game:

- Product photography of molded plastic toys and sports equipment.
- Modern stylized animated films with realistic lighting.
- American seaside towns, boardwalks, summer camps, and 1980s resort architecture.
- Sports broadcast graphics packages.
- Stylized multiplayer shooters known for clean readability.

## Open questions

- Final character proportions: how stylized? Needs concept art exploration.
- Day-only at launch, or a day/night variant? (Night is planned for Season 3 in the story.)
- How much destruction or physical interaction with the world (knocking over props, popping balloons) can the performance budget afford?
