# 01 — Game Design

> Status: draft v0.1. Every number here is a starting value for tuning, not a commitment.

## Pillars

1. **You can see it coming.** Foam projectiles are slow, bright, and visible. Fights are about leading targets, dodging, banking shots, and reading arcs — not about who clicked first. This is the single thing that separates the game from every hitscan shooter.
2. **Good-sport energy.** Nobody dies. Players get *tagged out*. The tone is a summer sport, not a war. Trash talk is replaced by showboating.
3. **Every blaster is a toy you want to own.** Blasters are tactile: you prime them, rev them, hear the spring, watch the dart leave. Customizing them is half the fun.
4. **Scavenge and improvise.** Ammo is physical. Darts you fired are lying on the ground. So are everyone else's.
5. **Five minutes to fun, a hundred hours to mastery.** Readable for a new player on a phone; deep enough for ranked play.

## Core loop

**In a match:** Launch → land → scavenge blasters, ammo, and mods → rotate as the play area shrinks → fight → last player or squad standing wins.

**Between matches:** Earn XP and currency → progress the season track → customize blasters and outfit → practice at the range → queue again.

## Match structure (flagship Royale mode)

| Phase | Length | What happens |
|---|---|---|
| Staging | 30–60 s | Players warm up in a staging yard with unlimited ammo. |
| Launch | ~45 s | Players are fired from the air cannons of a circling carrier barge and steer a glider chute to a landing spot. |
| Early game | 2–3 min | Scavenge. First fights at popular landing spots. |
| Mid game | 5–7 min | The play area shrinks in stages. Supply drops and map events pull players together. |
| End game | 2–3 min | Final circles. Small area, lots of cover, many projectiles in the air. |

Target match length: **12–15 minutes** for the full mode, **6–8 minutes** for the smaller "Mini Royale" used on low-end devices and browsers. Player counts per mode are set in [07 — Technical Architecture](07-technical-architecture.md) because they depend on platform limits.

### The shrinking play area: "the Soak"

The boundary is a wall of sprinklers and foam cannons that sweeps inward. Outside it, your tag vest gets soaked and loses points over time. It is visible from far away (mist, rainbows in sunlight, floodlit at night), audible, and never confused with a combat effect.

### Health: the tag vest

- Every player wears a **tag vest** with 100 **tag points**. Hits light up panels on the vest, so health is readable on the character model itself, not only in the HUD.
- **Padding** is the shield layer: up to 100 extra points from foam padding pickups (light, medium, heavy).
- Hit zones: chest/back panels are standard; the **helmet beacon** is the precision target with a multiplier; limbs score reduced points.
- At zero the player is **tagged out**. In team modes they go down on hands and knees, can crawl, and can be **tagged back in** by a teammate (a high-five revive) for a limited time, or brought back at a **check-in booth** if a teammate carries their wristband there.
- Tagged-out players spill their backpack as loot.

### Movement

Sprint, slide, mantle, vault, crouch, and a short dodge-roll with a cooldown. Dodging matters because projectiles are slow. Traversal toys are scattered around the map: ziplines, trampolines, air-cannon launch pads, pedal karts, golf carts, and scooters. No fall damage from intended launch devices.

### Camera

Both first person and third person are supported. See the open question in [12 — Risks and Open Questions](12-risks-and-open-questions.md): mixed-perspective lobbies are unfair (third person can look around corners), so queues are split by perspective or one perspective is fixed per mode.

## Combat model

Combat is fully projectile-based. There is no hitscan weapon in the game.

- **Travel time** is long enough to dodge at mid range. A standard dart crosses 30 m in roughly one second.
- **Drop and drag** are strong. Foam is light, so projectiles slow down fast. Effective range is short compared with military shooters; most fights happen at 5–40 m.
- **Each ammo family behaves differently** (see [02 — Blasters and Ammo](02-blasters-and-ammo.md)): darts fly straight, balls bounce, discs glide and curve.
- **Readability rules:** every projectile has a bright body and a thin trail colored by team relation (yours, friendly, enemy). Cosmetics may never reduce that readability.
- **Hit feedback:** a soft "thwap", a vest panel lighting up, a number pop, and a controller/phone haptic tick. Getting hit never causes flinch that moves your aim.

### Ammo scavenging

Fired projectiles that land become pickups for a limited time. Walking over them collects them. This creates a foam-war rhythm no other shooter has: after a fight, the ground is covered in ammo, and collecting it exposes you. Technical limits on persistent pickups are covered in the networking doc.

## Loot

| Category | Examples |
|---|---|
| Blasters | Five tiers: Stock, Tuned, Modded, Overhauled, Grail |
| Ammo | Darts, jumbo darts, balls, discs, rockets |
| Mods (attachments) | Barrels, scopes and sights, stocks, magazines and drums, grips, spring and motor upgrades |
| Padding | Light, medium, heavy |
| Snacks (healing) | Juice box (fast, small), sandwich (slow, large), ice pop (heal over time while moving) |
| Gadgets | See doc 02 |

Players carry two blasters, one sidearm, one gadget stack, and one melee toy (a pool noodle by default).

Loot sources: floor loot, toy chests, vending machines (spend in-match tickets earned from tags), supply drops by delivery drone, and a contested **Grail crate** event each match.

## Modes

| Mode | Players | Notes |
|---|---|---|
| Royale — Solo, Duos, Squads | Full lobby | Flagship mode. |
| Mini Royale | Smaller lobby, smaller map slice | Fast sessions; default on browser and low-end phones. |
| Backyard Brawl | 6v6 | Team deathmatch with respawns. The onboarding mode after the tutorial. |
| Capture the Flag | 8v8 | The classic foam-war format. |
| Tag Infection | 16–24 | One team starts tagged and converts the others. Inspired by campus foam-tag games. Tagged players use melee and socks; survivors use blasters. |
| Firing Range | 1–4 | Practice and tutorial. See [04 — Firing Range](04-firing-range.md). |
| Limited-time modes | Varies | One ammo family only, low gravity, giant jumbo darts, night match with glow darts. |

## Progression

- **Account level:** unlocks modes and range drills. No gameplay power.
- **Blaster mastery:** per-blaster tracks earned by using that blaster. Rewards are cosmetic (wraps, charms, inspect animations, stat-tracker counters).
- **Season track:** free and premium lanes. See [09 — Customization and Monetization](09-customization-and-monetization.md).
- **Ranked:** seasonal ladder, introduced after launch once matchmaking population supports it.
- **Rule: nothing that affects match outcome is ever sold or earned outside the match.** Everyone drops with nothing.

## Bots

New players' first matches are filled partly with bots that miss often and behave believably. Bots also fill low-population regions and off-peak queues. Bot matches are labeled as such in post-match stats to stay honest with players.

## Controls and accessibility

- **Touch:** customizable HUD layout, optional auto-fire when the reticle is on target, aim assist that helps with *tracking* but never calculates the lead for you, gyro aiming.
- **Controller:** full support on every platform, with standard aim assist.
- **Keyboard and mouse:** browser and PC.
- **Input-based matchmaking:** touch players are matched with touch players by default.
- **Accessibility:** colorblind-safe projectile and team colors, subtitle and visual sound cues (direction indicators for whistling darts and footsteps), remappable controls, hold/toggle options, adjustable text size, motion-reduction settings, one-handed touch layout presets.

## Social

Parties, friends list, pings (the contextual ping wheel is the primary team communication tool), emotes, post-match "good game" commendations, replays and a kill-cam equivalent called the **Tag Cam**. Voice and text chat are restricted by age; see [10 — Legal, Safety, and Compliance](10-legal-safety-compliance.md).
