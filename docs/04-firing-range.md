# 04 — Firing Range

> Status: draft v0.1.

## Purpose

The range does four jobs:

1. **Tutorial.** A new player learns to move, prime, fire, lead a target, and reload in under five minutes.
2. **Practice.** Any player can try any blaster, with any mod, at any distance, with no pressure.
3. **Showroom.** Players preview skins and cosmetics on a blaster they can actually fire before they decide to get them.
4. **Warm-up lobby.** A party can wait here together while matchmaking runs.

It is also the first thing we build. The range is the test bed for blaster feel, ballistics, input, and rendering quality long before a full match exists. See [11 — Production Roadmap](11-production-roadmap.md).

## Setting

**Dez's Workshop**, behind the Toy Works factory. Half engineering lab, half carnival shooting gallery: workbenches, pegboards of blasters, a chronograph tunnel, lanes with pop-up targets, and an outdoor course.

## Areas

| Area | What the player does |
|---|---|
| **Blaster wall** | Pick any blaster in the game at any tier. Locked cosmetics can be previewed. |
| **Mod bench** | Attach and swap mods and see the stat changes immediately. |
| **Static lanes** | Targets at 5, 10, 20, 30, and 50 m with distance markers on the floor. |
| **Arc trainer** | Shows the projectile's path as a fading ribbon after each shot, so drop and curve are easy to see. Optional predicted-arc preview that can be turned off as the player improves. |
| **Chronograph tunnel** | Measures projectile speed and shows it on a big display. Demonstrates how mods, rev time, and pump count change velocity. |
| **Moving targets** | Targets on rails at walking, running, and sliding speeds, to practice leading. |
| **Bounce room** | Angled panels for learning ball bank shots. |
| **Curve alley** | Posts and corners for learning disc curves. |
| **Dodge lane** | Target turrets fire at the player so they can practice dodging and reading incoming arcs. |
| **Assault course** | A timed run that combines movement and shooting. |
| **Bot yard** | Spawn bots with adjustable difficulty, movement, and padding for realistic practice. |

## Onboarding flow (first session)

1. Dez hands the player a sidearm springer. Prime, fire at a close target.
2. Target moves back. The player sees the dart drop and learns to aim higher.
3. Target moves sideways. The player learns to lead.
4. The player is given a flywheel blaster and learns to rev before firing.
5. The player picks up their spent darts.
6. One ball shot off a wall; one curved disc shot.
7. A 60-second scored drill. The result is saved as the player's first personal best.
8. Straight into a bot-heavy Backyard Brawl match.

Total time: under five minutes. Every step can be skipped.

## Drills and scoring

- Each drill has a score, a medal threshold (bronze, silver, gold, and a hidden "Dez's record"), and a personal best.
- Friends and global leaderboards per drill and per blaster.
- Weekly featured drill with a small cosmetic reward.
- Drill examples: 30-second accuracy, moving-target streak, three-bounce challenge, around-the-corner disc, snap-prime rhythm, reload under time pressure, the full assault course.

## Feedback tools

- Hit markers showing where on the target each shot landed, with a grouping overlay.
- Per-shot readout: speed, travel time, drop at impact.
- A "ghost" replay of the player's best run on the assault course.
- Sensitivity and control-layout tuning without leaving the range.

## Multiplayer range

Up to four party members share a range instance. Friendly duels in a fenced arena, and co-op drills. This is also the technical test for networking a small number of players before scaling to a full lobby.

## Production notes

- The range must run well on the lowest supported device; it is the first impression.
- It needs no matchmaking and can run on a local or single small server instance, which makes it a cheap first milestone.
- Everything measured here (speed, drop, spread) uses the same simulation code as live matches. A blaster must never feel different at the range than in a match.
