# 02 — Blasters and Ammo

> Status: draft v0.1. All stats are starting values for tuning.
>
> Naming rule: every blaster, ammo type, and brand in the game is our own invention. We do not use real toy brand names, model names, logos, or recognizable silhouettes. See [10 — Legal, Safety, and Compliance](10-legal-safety-compliance.md).

## Design goals

- Three ammo families that feel different in the hand and in the air.
- Each blaster has a **mechanism** the player operates and understands: a spring you prime, flywheels you rev, a tank you pump.
- The mechanism determines the play pattern. Springers reward timing. Flywheels reward planning. Air blasters reward patience.

## Ammo families

| Family | Speed | Flight | Special behavior | Role |
|---|---|---|---|---|
| **Darts** | Medium (~30 m/s) | Fairly straight, moderate drop | Suction-tip variants stick to smooth surfaces | General purpose, precision |
| **Jumbo darts** | Slow (~22 m/s) | Heavy arc | Whistle in flight (an audio warning for the target); high points per hit | Punishing, dodgeable |
| **Balls** | Fast (~40 m/s) | Flat at first, then drops quickly | Bounce off hard surfaces once or twice and still tag | Close-quarters, bank shots around cover |
| **Discs** | Slow (~18 m/s) | Long glide, very little drop | Curve left or right depending on how the blaster is tilted; skip off floors | Area control, shots around corners |
| **Rockets** | Very slow (~15 m/s) | High lob | Area tag on impact; knocks back | Flushing players out of cover |

Ammo is shared within a family. Projectiles that land can be picked up again (see the scavenging rules in doc 01).

## Mechanisms

| Mechanism | How it works for the player | Strengths | Weaknesses |
|---|---|---|---|
| **Springer** | Prime before each shot (slide, bolt, pump, or lever). A well-timed prime ("snap prime") speeds up the next shot. | Silent until fired, accurate, no spin-up | Low rate of fire |
| **Flywheel** | Hold to rev the motors, then fire. Semi-auto or full-auto. | High rate of fire | Rev delay; motor whine reveals your position; firing fast lowers flywheel speed and so range |
| **Air tank** | Pump to build pressure. More pumps mean a faster, flatter shot. | Highest single-shot power | Slow to prepare; loud release |
| **String / bow** | Draw and hold. Draw length sets power. | Silent, strong arc control | Slow; exposes you while drawing |

## Launch roster (target: 18–22 blasters)

### Dart blasters
- **Sidearm springer** — single-shot or small cylinder. Everyone's fallback.
- **Revolver** — six-shot cylinder, fan-fire alternate mode with poor accuracy.
- **Pump-action** — tube magazine, fastest springer when snap-primed.
- **Lever-action carbine** — mid-range springer with a satisfying rhythm.
- **Bolt-action long blaster** — the "sniper". Uses the same darts but with the flattest trajectory in the game. Still a visible, dodgeable projectile at range.
- **Flywheel pistol** — semi-auto, small magazine.
- **Flywheel carbine** — full-auto, box magazine. The all-rounder.
- **Flywheel drum blaster** — large drum, long rev, heavy. Suppression.
- **Dart gatling** — six turning barrels fed from a hanging belt. Seventy-two darts, the longest wind-up of any dart blaster, and everyone hears it.
- **Hammer-action shot blaster** — fires three darts in a spread.

### Jumbo dart blasters
- **Jumbo break-action** — two barrels, two big hits.
- **Jumbo pump cannon** — air tank, one huge whistling dart.

### Ball blasters
- **Ball pistol** — spring, internal magazine.
- **Hopper carbine** — flywheel, gravity-fed hopper you can top off without a full reload.
- **Ball minigun** — belt-driven, long spin-up, team-carried feel.

### Disc blasters
- **Disc pistol** — tilt to curve.
- **Disc repeater** — magazine-fed; a skilled player can arc discs around both sides of cover.
- **Disc skipper** — fires flat so discs skip along the ground under vehicles and low cover.

### Specials (rare, found in supply drops and Grail crates)
- **Rocket launcher** — air tank, one foam rocket.
- **Dart bow** — string mechanism, big arcing dart.
- **Grail blasters** — one-per-match uniques with a signature trick, for example a dart blaster whose darts split in flight, or a ball blaster whose balls bounce five times.

## Gadgets

| Gadget | Effect |
|---|---|
| **Burst ball** | Thrown ball that pops and scatters small foam balls in a radius. |
| **Sock bomb** | Thrown rolled sock; short range, big tag, no bounce. A nod to foam-tag tradition. |
| **Suction mine** | A suction dart pod that sticks to a surface and fires at the first enemy that passes. |
| **Pop-up fort** | Inflatable cover that deploys in two seconds and deflates under sustained hits. |
| **Umbrella shield** | Held shield that blocks darts from the front; balls bounce off it; cannot fire while open. |
| **Decoy speaker** | Plays blaster sounds and shows a fake projectile trail. |
| **Dart vacuum** | Pulls all loose ammo in a radius into your backpack. |
| **Zipline kit** | Deployable two-point zipline for the squad. |

## Melee

Pool noodle by default (cosmetic variants: foam sword, foam axe, inflatable hammer). Low points per hit, big knockback. Mostly for comedy, finishing a tagged-down opponent in team modes, and Tag Infection mode.

## Mods (in-match attachments)

Mods are found in the match and attach to slots on the blaster. They are **not** part of out-of-match customization and cannot be bought.

| Slot | Examples | Effect |
|---|---|---|
| Barrel | Long barrel, rifled faux barrel, spread choke | Accuracy, velocity, or spread shape |
| Sight | Iron sight, red dot, 2× scope, 4× scope with arc markers | Aiming; arc markers show drop at set distances |
| Stock | Fixed, folding, shoulder brace | Stability, swap speed |
| Feed | Extended magazine, drum, hopper extension, speed-loader | Capacity, reload speed |
| Power | Upgraded spring, high-speed motors, bigger tank | Velocity, at the cost of prime time, rev time, or pump count |
| Grip | Foregrip, angled grip, bipod | Recoil-like sway reduction, prime speed |

## Rarity tiers

| Tier | Meaning |
|---|---|
| Stock | Straight out of the box. |
| Tuned | Small bump to velocity and handling. One mod slot unlocked. |
| Modded | Noticeable bump. More slots. |
| Overhauled | All slots. Visible internal upgrades on the model. |
| Grail | Unique blasters with a signature behavior. One or two per match. |

Tier is shown by a colored band on the blaster and on its pickup beam. A blaster's cosmetic skin never hides its tier band.

## Balance principles

- Every blaster must be dodgeable at its intended range by a player who sees the shot.
- Time-to-tag is longer than in military shooters (target: 1.0–1.6 s of accurate sustained fire against a padded opponent) so that fights have a back-and-forth.
- No one-shot tag-outs from full vest and padding, except Grail specials on a helmet-beacon hit.
- Loud blasters are strong; quiet blasters are weaker. Sound is a balance lever.
- Bounces and curves are deterministic so that the server and client agree and skilled shots are repeatable.
