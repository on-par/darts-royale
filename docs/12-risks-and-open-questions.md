# 12 — Risks and Open Questions

> Status: draft v0.1.

## Decisions made in this documentation set

These were decided while writing the docs, without input from the project owner. Each can be reversed.

| Decision | Chosen | Main alternative |
|---|---|---|
| Visual target | Premium stylized ("Premium Toy Realism"), not photoreal | Photoreal on PC and console only |
| Engine | Unreal Engine 5 | Unity 6 if the browser must be an equal launch platform |
| Lead platform | iOS | Browser-first with a much smaller, simpler game |
| Browser role | Secondary: firing range and Mini Royale, subject to a spike | Drop from launch, or co-equal with Unity |
| Lobby size | 60 on iOS, 24–32 in browser | 100 |
| Monetization | Cosmetic-only, direct purchase, season pass, no paid random items | — |
| Chat at launch | Pings and quick-chat only | Voice for verified older players |
| Setting and story | The town of Marlow Point and the 20-year-old Royale | Toy-scale world (tiny players in a giant house) |
| Hero abilities | None at launch | Crew-based abilities |

## Risks

| # | Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|---|
| 1 | **Scope is far larger than the team and funding.** A battle royale live service is one of the most demanding game types. | High | Critical | Staged roadmap with stop-or-continue decisions; smaller shippable paths (doc 11). |
| 2 | **Graphics expectations.** The original GTA-level goal cannot be met on the chosen platforms. | Certain | High | Reframed target in docs 00 and 05. Needs explicit agreement from the project owner. |
| 3 | **Browser version is not viable** at acceptable quality or cannot join matches. | Medium–High | Medium | Time-boxed spike; browser is not a launch commitment. |
| 4 | **Player population.** Battle royale needs many concurrent players per region or queues die. | High | Critical | Smaller lobby sizes, bots, few regions at first, team modes that need fewer players, browser as acquisition funnel. |
| 5 | **Projectile netcode feels unfair** ("I dodged that"). | Medium | High | Capped lag compensation, deterministic ballistics, early playtests on real mobile networks. |
| 6 | **Server cost and performance** with many physical projectiles and ammo pickups. | Medium | High | Budgets and caps on projectiles and pickups; bot soak tests from Stage 2. |
| 7 | **Phone performance and heat** over a 15-minute match. | Medium | High | Scalability tiers; nightly device tests; baked lighting. |
| 8 | **Trademark or design claim** from a toy maker. | Low–Medium | High | Original names and designs, clearance searches, art review step, no brand terms in marketing. |
| 9 | **Children's privacy non-compliance.** | Medium | Critical | Privacy-first design, legal review before any public test, minimal data. |
| 10 | **Age rating comes back higher than planned.** | Medium | Medium | Tone rules, no paid random items, early informal rating check. |
| 11 | **Vendor exits or price changes** for hosting and backend. Two hosting vendors left the market in 2026. | Medium | Medium | Portable containers, own the economy service. |
| 12 | **Platform fee and payment rule changes.** | High | Medium | Model revenue at standard platform rates; treat lower rates as a bonus. |
| 13 | **Cheating in the browser version.** | High | Medium | Server authority, separate matchmaking pool, no ranked play in browser. |
| 14 | **A well-funded competitor or an official licensed game** enters the niche. | Medium | Medium | Move fast to a playable; compete on feel and craft. |
| 15 | **The theme does not carry the game.** Earlier foam-themed and foam-blaster games failed on quality or content, not on theme. | Medium | High | Prove feel in the firing range first; do not rely on the theme. |
| 16 | **Engine choice is hard to reverse.** | Low | High | Decide after the Stage 1 prototype and browser spike, not before. |
| 17 | **Offensive user-made designs** from the paint bench. | Medium | Medium | Constrained tools, screening before public display, reporting. |

## Open questions for the project owner

1. **Is the reframed graphics target acceptable?** Stylized-premium on iPhone and browser now, higher fidelity on PC and console later.
2. **Which matters more: iOS or browser?** The engine recommendation depends on it.
3. **What funding and team are realistic?** This decides between the full roadmap and the smaller paths.
4. **Is Android in scope?** It was not in the brief but matters commercially.
5. **Is a young audience welcome or a side effect?** The plan assumes welcome, with strong protections.
6. **Name.** Is "Darts Royale" the intended title, subject to clearance?
7. **Is a toy-maker partnership of interest later**, or should the game stay fully independent?

## Open design questions

- **First person, third person, or both?** Mixed lobbies are unfair because third person can see around corners. Options: separate queues (splits the population), one perspective per mode, or third person by default with first-person aiming. Recommendation: third person with an over-the-shoulder aim on mobile for readability and cosmetics visibility, first person as a separate mode once population allows.
- **How long do landed darts stay on the ground**, and how many per area?
- **How much aim assist on touch** without calculating the lead for the player?
- **Friendly fire:** off by default; what about bouncing balls in close quarters?
- **Respawn rules** in Royale squads: check-in booth only, or a timed second chance?
- **Vehicles at launch**, or after?
- **Destructible or physical props:** how much can we afford?
- **Is the Soak the right name and look** for the shrinking zone?
- **Day/night cycle** within a match, or fixed lighting per match?

## Open technical questions

- Does the Unreal browser export support multiplayer against our dedicated servers, and over which transport?
- Download size and memory use of a browser build.
- Minimum iPhone and iOS version for the current engine release.
- Server CPU per 60-player match with full projectile simulation.
- Whether to adopt Unreal's newer replication system or stay on the established one.
- Whether Easy Anti-Cheat supports mobile.
- Current engine royalty terms after the December 2026 license update.

## Things we looked for and did not find

Recorded so nobody assumes they were checked:

- Reliable development budgets for comparable games.
- Tick rates of mobile battle royales.
- Reliable current skin pricing and shooter-specific revenue benchmarks.
- Any court case about blaster appearance in a video game.
- Pricing for several vendors (third-party Unreal web port, some hosting and voice tiers).
- Current live status of blaster-themed experiences on user-generated game platforms.
