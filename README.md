# Darts Royale

*Working title.* A foam blaster **sports game**. The seaside town of Marlow Point hosts the games: trick shots, giant beach ball, races and contraptions, all played with blasters that fire darts, balls and discs. The battle royale is one event among them. iOS first, with a browser version and later PC and consoles.

**Start with [14 — The Marlow Point Games](docs/14-games-and-events.md).** It describes the current direction, the five events and the full rules of the first one, **Call Your Shot**. Documents 00 to 13 were written when the battle royale was the whole game. Where they disagree with 14, 14 wins.

**Play it in a browser: [darts-royale.pages.dev](https://darts-royale.pages.dev/)** — mouse and keyboard, touch, or a controller, against bots.

**There is also a playable iOS prototype**, against bots or against someone on another iPhone or iPad in the room, for touch or any Bluetooth game controller. The planning documents describe the much larger multiplayer game it could become.

## Play it

You need a Mac with Xcode, [XcodeGen](https://github.com/yonaskolb/XcodeGen), and the external T7 drive.

```sh
./dev.sh run          # build and start in the simulator (SIM=se or SIM=ipad for other sizes)
DEVICE=<id> ./dev.sh device   # build and install on a connected iPhone or iPad
./dev.sh test         # simulation and input tests, no simulator needed
```

Build products, simulators and captures live on the T7 in `DartsT7.sparsebundle`, which `dev.sh` mounts. Set `DARTS_T7` to use another folder.

| Action | Controller | Touch |
|---|---|---|
| Move, look | Sticks | Left thumb, drag on the right |
| Fire, aim | RT, LT | Target button, crosshair button |
| Jump, crouch or slide | A, B | Up arrow, down arrow |
| Reload or use | X | Reload button, use prompt |
| Swap blaster, dodge roll | Y, LB | Swap button, roll button |
| Gadget, snack | RB, D-pad up | Gadget button, snack button |
| Sprint, foam noodle | L3, R3 | Push past the stick's edge, noodle button |
| Camera, pause | D-pad down, Menu | Top buttons |

Snacks are how you heal: eating one refills your vest. They lie around town and in toy chests.

**Play together:** open **Play together** on two devices on the same Wi-Fi (or just near each other with Wi-Fi on), tap the other player, and pick a 1v1 Brawl or Call Your Shot. Both devices need the same build. There is no server; [08](docs/08-networking-and-backend.md) explains how it works.

**In it:** two-device play, Call Your Shot (trick shots against bots, or pass one device between up to four people), Mini Royale solo (24 Contenders) and squads (six teams of four, with revives), 6v6 Brawl, the firing range with lessons and a timed drill, 22 blasters, mods, gadgets, the Soak, a locker, levels and three bot difficulties.

**Not in it:** play over the internet, accounts, a store, or sixty-player matches. The prototype uses Swift and SceneKit, not the Unreal Engine 5 that the plan recommends, and the world and blasters are generated in code.

**People and sounds** are built by scripts and stored on the T7 in `assets/bundle`, because they are too big for the repo. Building the app needs both folders.

- `tools/build_people.py` turns one MakeHuman character (`assets/people/mpfb.glb`) into six people. Each is a set of pieces the Locker mixes: tops, bottoms, hair, beards, headgear and glasses, all at three detail levels. `Outfit.pieces` in `Character.swift` picks them by name. MakeHuman says characters exported from its bundled assets are CC0. Confirm that for this file before a public release.
- `tools/build_sounds.py` models every sound effect and voice. A recording named like a sound, for example `prime_0.wav`, replaces the modelled takes.
- `tools/fetch-sounds.sh` downloads candidate CC0 recordings. It has not been run yet.

`Sources/Core` is the deterministic game simulation. `Sources/App` draws it, plays it and reads input.

## The browser version

`web/` compiles the same Swift, both `Sources/Core` and most of `Sources/App`, to WebAssembly. Only the edges are new.

- `web/Sources` stands in for the parts of simd, SceneKit and UIKit that the game uses, and lists what to draw each frame. `Game.swift` is what the page calls.
- `web/site` is the page: a WebGL 2 renderer with the sky, surface shading and tone curve ported from Metal (`forge.js`, `gl.js`), plus the HUD, menus, sound and input. The surface maps themselves are not ported: the build copies them out of `Forge.metal` (`web/tools/surfaces.mjs`).
- It leaves out Play together, gyro aiming, motion blur and the closest character detail level.

```sh
./web/build.sh          # the game and the page, into /Volumes/UnrealT7/darts-web/dist (DARTS_WEB changes this)
./web/build.sh page     # only the page, when no Swift has changed
./web/build.sh assets   # also repack people and sounds from the T7
cd /Volumes/UnrealT7/darts-web
wrangler pages dev dist                                                     # try it
wrangler pages deploy dist --project-name darts-royale --branch main        # publish it (Cloudflare Pages, free plan)
```

**You rarely need that last line.** GitHub builds every pull request, and puts `main` live when it changes ([`web.yml`](.github/workflows/web.yml)). It takes the people and sounds from the live site, so if you repack those, publish by hand first, then commit `web/assets.sha256`.

The top of `web/build.sh` lists the one-time setup. Add `?fps` to the address to see the frame rate. A shared file in `Sources/App` that needs a new SceneKit or UIKit feature needs it added to `web/Sources` too.

## The battle royale event in brief

- **Sixty Contenders** launch into the seaside town of Marlow Point, which has been handed over to the world's biggest foam blaster game.
- **Nobody dies.** Players wear tag vests and get *tagged out*.
- **Projectiles are slow and visible.** You dodge darts, bank foam balls off walls, and curve discs around cover.
- **Ammo is physical.** Spent darts lie on the ground for anyone to pick up.
- **Blasters are toys with mechanisms:** springs to prime, flywheels to rev, tanks to pump. Find mods in the match; customize the look outside it.
- **A shrinking wall of sprinklers** ("the Soak") forces everyone together.
- **A firing range** teaches new players and lets anyone practice with any blaster.
- **Cosmetic-only monetization.** Nothing that affects a match is sold. No loot boxes.

## Three things to know before reading further

1. **The graphics goal has been reframed.** The starting ambition was GTA V or GTA VI quality. Research shows that is not achievable on iPhone or in a browser for a large-lobby multiplayer game. The plan commits instead to the best-looking *stylized* shooter on mobile, with a higher ceiling on PC and console later. See [05 — Art Direction](docs/05-art-direction.md).
2. **Recommended engine: Unreal Engine 5, native iOS first.** The browser is a secondary target whose viability must be tested early. See [07 — Technical Architecture](docs/07-technical-architecture.md).
3. **This is a very large project.** The roadmap is staged so each step produces something playable and ends with a decision to continue. See [11 — Production Roadmap](docs/11-production-roadmap.md).

## Documents

| # | Document | Contents |
|---|---|---|
| 00 | [Vision](docs/00-vision.md) | Pitch, audience, what "AAA quality" means here, platforms |
| 01 | [Game Design](docs/01-game-design.md) | Pillars, match flow, combat model, loot, modes, progression, controls |
| 02 | [Blasters and Ammo](docs/02-blasters-and-ammo.md) | Ammo families, mechanisms, launch roster, gadgets, mods, balance |
| 03 | [World and Story](docs/03-world-and-story.md) | Premise, tone, the map, characters, first-year season arc |
| 04 | [Firing Range](docs/04-firing-range.md) | Training areas, onboarding, drills |
| 05 | [Art Direction and Graphics](docs/05-art-direction.md) | Visual target, platform tiers, readability rules |
| 06 | [Audio and Music](docs/06-audio.md) | Sound design, voice, music |
| 07 | [Technical Architecture](docs/07-technical-architecture.md) | Engine comparison and choice, platform targets, player counts, browser spike |
| 08 | [Networking and Backend](docs/08-networking-and-backend.md) | Projectile netcode, hosting, backend services, anti-cheat, chat |
| 09 | [Customization and Monetization](docs/09-customization-and-monetization.md) | Skins, paint bench, season pass, platform fees |
| 10 | [Legal, Safety, and Compliance](docs/10-legal-safety-compliance.md) | Trademarks, age ratings, children's privacy, moderation |
| 11 | [Production Roadmap](docs/11-production-roadmap.md) | Stages, team, smaller paths, next steps |
| 12 | [Risks and Open Questions](docs/12-risks-and-open-questions.md) | Decisions made, risk register, questions to answer |
| 14 | [The Marlow Point Games](docs/14-games-and-events.md) | **Current direction:** the sports-game identity, five events, Call Your Shot rules |
| 15 | [Rendering](docs/15-rendering.md) | How a frame is drawn, generated sky and materials, quality settings |
| 13 | [Research Notes and Sources](docs/13-research-notes.md) | Findings, confidence levels, links, and what was not verified |

Suggested reading order for a first pass: 14, then 00, 01, 05, 11, 12.

## Status

| Item | State |
|---|---|
| Concept documentation | Draft v0.1 |
| Name | Working title; needs trademark clearance |
| Engine | Unreal recommended for the full game; the prototype is native SceneKit |
| Code | iOS prototype with bots and local two-player (Swift, SceneKit); the same game against bots in a browser (WebAssembly, WebGL 2) |
| Next milestone | Decide whether Call Your Shot is fun on a real device, then build the next event |

## Important notes

- **No real toy brands.** The game uses original names and original blaster designs. Brand names of real toy makers are not used anywhere in the product or its marketing.
- **Facts have a date.** Engine features, prices, and laws were researched on 2026-12-22 and many came from secondary sources. Re-verify before relying on them.
- **Nothing here is legal advice.**

## License

[MIT](LICENSE)
