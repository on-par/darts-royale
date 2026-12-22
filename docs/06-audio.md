# 06 — Audio and Music

> Status: draft v0.1.

## Goals

- **Blasters sound like the real toys, but better.** Spring clacks, plastic slides, flywheel whine, the "thoomp" of an air tank. Recorded from real mechanisms, then layered for weight.
- **Sound is gameplay.** Players locate opponents by motor whine, priming clicks, and whistling jumbo darts. Audio must be accurate in direction and distance.
- **The world sounds like summer.** Gulls, surf, distant fairground music, sprinklers, cicadas.

## Sound design

| Category | Notes |
|---|---|
| Blaster mechanisms | Each blaster has separate prime, fire, dry-fire, reload, and handling sounds. Mods change the sound (a stronger spring has a sharper crack). |
| Flywheels | Continuous motor loop with pitch tied to actual flywheel speed, so players can hear when it is ready and when it is bogging down. |
| Projectiles in flight | Soft whoosh for darts, a whistle for jumbo darts, a hum for discs. Near-miss fly-by sounds. |
| Impacts | Per surface and per ammo type: foam on wood, glass, metal, water, vest, padding. Suction darts have a "pop" when they stick. |
| Hit confirmation | A short, pleasant, distinct sound for vest hits, padding hits, helmet-beacon hits, and tag-outs. |
| Movement | Footsteps per surface; clear difference between friendly and enemy steps. |
| The Soak | A sprinkler and foam-cannon wall that can be heard approaching. |
| UI | Toy-like, tactile clicks. Opening a toy chest should sound like opening packaging. |

## Spatial audio

- Full 3D positional audio with occlusion (walls muffle sound) and simple reverb zones per space.
- Head-tracked spatial audio on supported headphones is a nice-to-have.
- A visual sound indicator option for accessibility and for players with sound off (common on mobile and in browsers).

## Voice

- **Commentators (Bea and Lou):** match start, zone changes, big plays, final circles. Many variations to avoid repetition; frequency adjustable in settings.
- **Characters:** range master, shopkeeper, commissioner. Short, characterful lines.
- **Contender callouts:** automatic lines tied to the ping system ("blaster here", "someone's revving nearby").
- All voice lines are subtitled and localized.

## Music

- **Identity:** upbeat, live-band energy — horns, surf guitar, drumline percussion — mixed with modern production. It should sound like a town festival that turned into a sports broadcast.
- **Menus:** a main theme with seasonal arrangements.
- **In match:** mostly no music, so players can hear. Short stingers for the launch, final circles, and victory.
- **Adaptive layers:** intensity rises in the last three circles.
- **Diegetic music:** radios, arcade cabinets, and the Ferris wheel play music in the world.

## Technical notes

- Middleware choice (engine-native audio versus Wwise or FMOD) is decided with the engine. See [07 — Technical Architecture](07-technical-architecture.md).
- Mobile and browser builds need a strict voice-count limit and compressed asset budgets.
- Browser builds cannot play audio before the first user interaction; the loading flow must account for this.
- Record a Foley library early: buy a range of toy blasters and record every mechanism. This is cheap and gives the game its signature.
