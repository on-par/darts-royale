# 08 — Networking and Backend

> Status: draft v0.1, researched 2026-12-22. Prices and vendor status change; re-check vendor pages before budgeting. Sources and confidence levels are in [13 — Research Notes](13-research-notes.md).

## What the prototype does today: two devices, no server

`Play together` lets two people in one room play a 1v1 Brawl or Call Your Shot.

- **Finding each other.** Bonjour over the local network, or directly between the devices when there is no Wi-Fi router (`Sources/Core/Link.swift`). iOS asks for Local Network permission the first time.
- **Lockstep.** Both devices run the whole match from the same seed and send each other only their inputs, over UDP (`Sources/Core/Lockstep.swift`). A tick is played once both inputs are in. Your own input is played 3 to 9 ticks late (50 to 150 ms) to hide the network; the delay adjusts itself. Looking around is never delayed.
- **What this asks of the simulation.** Everything in `Sources/Core` must give the same answer on both devices. So: use the match's own `rng`, never iterate a `Set` or `Dictionary` where the order matters, never read `Match.me` or `Match.seat` to decide what happens, and use the maths in `Exact.swift`, which does not depend on the iOS version. The devices compare a fingerprint twice a second and stop if they differ.
- **Both devices need the same build.** Different versions refuse to connect.
- **Limits.** Two people, no bots, and no protection from a modified app: each side trusts the other's inputs, and each knows everything in the match.
- **Over the internet.** Not built. The nearest step without running servers is Apple's Game Center real-time matches, which would carry the same packets.

Everything below is the plan for the full game.

## Principles

1. **The server decides everything that matters.** Movement, firing, projectile flight, hits, pickups, and inventory are authoritative on dedicated servers. Clients predict; servers rule.
2. **Stay portable.** Two game-server hosting vendors exited the business in 2026 alone. Package servers as standard containers and keep vendor-specific code behind a thin layer.
3. **Collect as little player data as possible.** See [10 — Legal, Safety, and Compliance](10-legal-safety-compliance.md).

## Match networking

### Model

- Dedicated authoritative servers, one process per match.
- **Tick rate target: 30 Hz**, in line with shipped battle royales (reported figures range from 20 Hz to 60 Hz across the genre). Smaller modes may run higher.
- Client-side prediction for the local player's movement and actions, with server reconciliation.
- Interpolation for other players.

### Projectiles — the part that is different from most shooters

Most shooters use instant-hit weapons and compensate for lag by rewinding the world on the server. Our projectiles are slow and visible, so the approach is:

1. The client spawns a predicted, cosmetic projectile immediately when the player fires, so the blaster feels responsive.
2. The server spawns the authoritative projectile and advances it by the shooter's latency, up to a cap.
3. The server alone decides hits.
4. The client corrects its cosmetic projectile toward the server's if they differ.

**The lag-compensation cap is a design decision, not only a technical one.** If the game favors the shooter too much, a player who visibly dodged a dart still gets tagged, which breaks our core pillar. A starting cap of about 100–150 ms is our own suggestion to be tuned in playtests; it is not taken from a source.

Bounces and disc curves must be deterministic so the client's prediction matches the server.

### Scale management

- **Interest management:** each client receives only what is relevant to it (nearby players and projectiles, plus important distant events). Unreal's Replication Graph was built for this at 100-player scale. Its newer replication system (Iris) is still off by default; evaluate it but do not depend on it yet.
- **Projectile budget:** short lifetimes, pooled objects, and compact network messages (a projectile is sent as a spawn event with a seed, not as a stream of positions, because its flight is deterministic).
- **Ammo pickups:** landed projectiles merge into "piles" within a small radius, expire after a set time, and are capped per area. This keeps the scavenging feature from overwhelming the server.
- **Not sending hidden enemies** to clients also limits wall-hack cheats.

### Browser clients

- Browsers cannot use the raw UDP networking that native clients use.
- **WebTransport** (unreliable datagrams over QUIC) is now supported in all major browsers, including Safari from early 2026 OS versions. It is the preferred browser transport.
- **WebSocket** is the universal fallback but performs poorly on lossy networks.
- **WebRTC data channels** are an alternative fallback with broader old-device support and more server complexity.
- Result: the server must accept two transports behind one protocol. Whether the Unreal browser export supports this is an open question for the browser spike in doc 07.
- Browser clients have weaker anti-cheat and lower performance, so they get their own matchmaking pool by default.

### Regions and matchmaking

- Launch regions chosen by soft-launch markets; add regions as population allows.
- Matchmaking considers region and ping, party size, input type (touch, controller, mouse), platform pool, and skill.
- Bots fill slots to keep queue times short, most heavily for new players and off-peak hours.

## Dedicated server hosting

| Option | Status | Notes |
|---|---|---|
| **Edgegap** | Active | Pay per vCPU-minute, scales to zero. Good fit for early stages with low, spiky usage. |
| **AWS GameLift Servers** | Active | Per-second instance billing; cheaper spot capacity available. AWS publishes an example of under US$1 per player per month at large scale. |
| **PlayFab Multiplayer Servers** | Active | Per-VM pricing; price rise in late 2026; free quota status unclear. |
| **Agones on Kubernetes** | Active, open source | No license cost; we pay for nodes and operations effort. The portable end state if we grow. |
| **Multiplay** | Deprecated by Unity in 2026; continued by a third party | Pricing unknown. Avoid for now. |
| **Hathora** | Exited game hosting in 2026 | Not an option. |
| **Rivet** | Pivoted away from game servers | Not an option. |

**Plan:** start on a usage-priced orchestrator (Edgegap or GameLift) to avoid idle cost during development and soft launch. Keep the server a plain container so that moving to another provider or to Agones is a configuration change, not a rewrite.

**Cost expectation:** our researcher's rough, unsourced estimate is around five to six US cents of compute per full match before data-transfer charges. The real number depends on how much CPU a projectile-heavy 60-player match needs, which must be measured with bot soak tests.

## Backend services

| Need | Approach |
|---|---|
| Accounts and sign-in | Sign in with Apple and guest accounts first; platform accounts later. |
| Friends, parties, lobbies | Epic Online Services (free, cross-platform). |
| Matchmaking | Epic Online Services or the hosting vendor's matchmaker to start; custom rules later. |
| Stats and leaderboards | Epic Online Services. |
| **Inventory, economy, store, entitlements** | **A small custom service that we own.** This holds what players have bought, so it must not depend on a vendor that could change terms. |
| Season track, challenges, live-ops config | Custom service plus remote configuration. |
| Purchase validation | Server-side receipt validation with Apple; a web payment provider for the browser. |
| Player data storage | A managed relational database. |
| Analytics | First-party event pipeline with strict data minimization. |
| Customer support and moderation tools | Admin console on top of the custom services. |

**Alternative:** Nakama (open source, self-hostable) covers accounts, matchmaking, leaderboards, and storage in one product, and suits a small team with operations skills.

**Why not PlayFab as the core:** it has the strongest ready-made economy features, but its free tier was cut sharply in 2026 and the favorable terms now apply to studios shipping on Xbox.

## Anti-cheat

| Layer | Measure |
|---|---|
| Design | Slow projectiles reduce the value of aim bots. Deterministic server-side simulation leaves little for a client to fake. |
| Server authority | Validate movement speed, fire rate, ammo counts, and line of fire. Reject impossible actions. |
| Information limits | Do not send data about enemies the player could not perceive. |
| iOS | The platform sandbox limits tampering. Use Apple's app attestation to check that requests come from an unmodified copy of the app. |
| Browser | No effective client-side protection exists. Rely on server-side measures and a separate matchmaking pool. |
| PC (later) | Kernel-level anti-cheat such as Easy Anti-Cheat, which is free through Epic Online Services on desktop. Its mobile support is unverified. |
| Detection | Statistical analysis of accuracy and reaction patterns; player reports; replay review. |
| Enforcement | Account and device bans; delayed ban waves. |

## Chat and voice

- **Launch:** pings, emotes, and preset quick-chat only. No free text and no open voice.
- **Later, for verified older players only:** party voice among friends, then squad voice with reporting and moderation.
- Candidates when the time comes: Epic Online Services Voice (free, tied to its lobbies), Vivox (free up to a concurrency limit), LiveKit (open source, the most browser-friendly), Agora.
- Voice data from children raises privacy questions that need legal review before any voice feature ships.

## Observability and operations

- Per-match server metrics: tick time, bandwidth per client, projectile counts, player counts.
- Client metrics: frame time, temperature state, memory, network quality.
- Alerting, on-call rotation, and a public status page before soft launch.
- Load tests with bots before every major release.
