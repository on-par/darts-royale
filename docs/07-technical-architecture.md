# 07 — Technical Architecture

> Status: draft v0.1, researched 2026-12-22. Engine and browser facts change quickly; re-verify before committing. Sources and confidence levels are in [13 — Research Notes](13-research-notes.md).

## Recommendation

**Build in Unreal Engine 5, native iOS first. Treat the browser as a secondary, smaller target. Decide the browser question with a time-boxed spike before pre-production ends.**

Reasons:

- Unreal's networking stack was built for 100-player battle royale and includes the interest-management tools the genre needs.
- The same project can later scale up to PC and console with the high-end rendering features that phones cannot run.
- It gives the highest visual ceiling of the candidates on iOS.
- It now has an official browser export, though that export is experimental.

**Fallback:** if the browser must be an equal launch platform, Unity 6 is the safer single-codebase choice (mature iOS, WebGPU browser support), at the cost of a lower visual ceiling.

## Engine comparison

| | Unreal Engine 5 | Unity 6 | Godot 4 | Three.js |
|---|---|---|---|---|
| **iOS** | Strong. Mobile forward and deferred renderers in production use. | Mature; the usual choice for mobile shooters. | Works; native Metal renderers. | Web wrapper only. |
| **Browser** | Official WebAssembly + WebGPU export exists but is labeled Experimental. Uses the mobile renderer. | WebGPU export, with limitations (for example baked global illumination only). | WebGL 2 only, no WebGPU; C# projects cannot export to web. | Native home. WebGPU renderer usable but still changing. |
| **High-end lighting and geometry on iOS or browser** | Not available (Lumen and Nanite do not run there). | Not available. | Not available. | Not available. |
| **Networking for 60–100 players** | Built in and proven at this scale. | Possible; more assembly required. | No built-in prediction, lag compensation, or interest management at this scale. Custom netcode expected. | Everything is custom. |
| **PC and console later** | Best path. | Good path. | Limited console path. | None. |
| **Cost** | 5% royalty on lifetime gross revenue above US$1M per product. | Per-seat subscription above a revenue threshold. | Free (MIT). | Free (MIT). |
| **Verdict** | **Chosen.** | Fallback if browser is co-equal. | Only if the fidelity ambition drops. | Only for a web-first, small-match, stylized game. |

Notes:
- Unreal's royalty terms were updated in December 2026 and sources conflict on reduced-rate programs. Read the current license text before budgeting.
- The Unreal browser export has open unknowns we could not verify: multiplayer transport, download size, and memory limits. These are the subject of the spike below.

## Platform targets

| Target | Renderer | Notes |
|---|---|---|
| iOS baseline | Mobile forward | Device floor follows the engine's supported minimum (documented as iPhone 11 and iOS 17 for the previous engine release; confirm for the current one). |
| iOS high | Mobile deferred | Recent and Pro devices. |
| Browser | Mobile deferred on desktop, mobile forward on phones | Desktop Chrome first. Requires HTTPS and cross-origin isolation headers on our hosting. iOS Safari needs a recent OS version. |
| PC and console (later) | Desktop renderer | Dynamic lighting and high-detail geometry enabled. |

## Player counts and match scale

These follow from platform limits and are targets to validate, not promises.

| Mode | Target | Stretch |
|---|---|---|
| Royale (iOS) | 60 players | 100 |
| Mini Royale (browser and low-end phones) | 24–32 players on a map slice | 48 |
| First playable prototype | 8–16 players | — |

Starting below 100 is deliberate. Projectile-heavy combat with persistent ammo pickups costs more server and network budget per player than a hitscan game.

## The browser spike

A two-to-four-week investigation before pre-production ends. It answers:

1. Can the Unreal browser build connect to our dedicated servers at all, and over which transport?
2. What are the download size and memory use for the firing range?
3. What frame rate do we get on a mid-range laptop and on iOS Safari?
4. Can browser and native clients share a match?

Outcomes:

| Result | Decision |
|---|---|
| Works well | Browser ships the firing range and Mini Royale. |
| Works for single-player only | Browser ships the firing range as a playable demo that links to the App Store. |
| Does not work | Evaluate a third-party Unreal web port, or drop the browser from launch. Pixel streaming is ruled out for a free-to-play game because it needs a GPU per player session. |

## Client architecture (high level)

- **Gameplay simulation** is deterministic where it matters (projectile flight, bounces, disc curves) so the client's prediction matches the server's result.
- **One ballistics module** is shared by live matches, the firing range, bots, and server validation.
- **Data-driven blasters:** every blaster, mod, and ammo type is defined in data tables so designers can tune without programmers.
- **Scalability tiers** are defined once and applied automatically per device, with a user override.
- **Asset delivery:** small initial install; districts, cosmetics, and seasonal content delivered as downloadable chunks.
- **World streaming:** the map is divided into cells that load around the player.

## Build, test, and release

- Continuous integration builds for iOS, dedicated server, and browser from day one of production.
- Automated tests: ballistics unit tests, bot-filled soak tests of full matches on the server, performance captures on real devices each night.
- A device lab covering the baseline, a mid-range, and the newest iPhone and iPad.
- Crash reporting and performance telemetry in every build, with privacy rules from doc 10 applied.
- Staged rollouts and server-controlled feature flags for live operations.

## Tools and middleware to decide

| Area | Candidates | Decide by |
|---|---|---|
| Audio | Engine-native versus Wwise or FMOD | Pre-production |
| Backend and hosting | See [08 — Networking and Backend](08-networking-and-backend.md) | Pre-production |
| Analytics | First-party pipeline versus a vendor, subject to child-privacy constraints | Before soft launch |
| Voice | See doc 08 | After launch, if at all |
| Version control | Perforce or Git with large-file support | Before the first artist starts |

## Key technical risks

See [12 — Risks and Open Questions](12-risks-and-open-questions.md). The top three are browser viability, server cost and performance with many physical projectiles, and holding frame rate and temperature on baseline phones.
