# 11 — Production Roadmap

> Status: draft v0.1. Durations and team sizes are planning estimates made for this document, not sourced figures. We found no reliable public budgets for comparable games.

## Reality check on scope

The brief asks for a AAA-quality multiplayer battle royale on two platforms. For scale, these are reported figures from shipped games:

| Game | Reported team and time |
|---|---|
| PUBG | About 35–40 people for about a year to reach early access, then growth past 100. |
| Fortnite Battle Royale | The mode was built in about two months, on top of years of existing game and engine work by a large studio. |
| Spellbreak | 50 growing to around 100 people, US$20M raised; shut down in 2023. |
| Super Animal Royale | About 11 people; 2D top-down. |
| The Finals | A studio of about 300. |

The lesson: a full battle royale is a large project and a live service is a permanent commitment. The plan below is built so that **each stage produces something playable and worth showing, and each stage ends with a decision to continue, change course, or stop.**

## Stages

### Stage 0 — Concept (now)
**Output:** this documentation set.
**Exit:** agreement on vision, platform priority, and engine.

### Stage 1 — Firing range prototype
**Goal:** prove that firing a foam blaster feels great.

- Three blasters (one springer, one flywheel, one ball or disc blaster), one ammo type each.
- Ballistics: drop, drag, bounce, curve.
- The static lanes, arc trainer, moving targets, and one scored drill.
- Runs on a real iPhone at target frame rate.
- One blaster and a small scene at final art quality, to prove the look.
- The browser spike from [07 — Technical Architecture](07-technical-architecture.md).

**Team:** 3–5 (gameplay programmer, technical artist or generalist artist, designer, part-time audio).
**Duration:** about 3 months.
**Exit:** people keep playing unprompted; the art target scene runs on the baseline phone; browser decision made.

### Stage 2 — First playable
**Goal:** prove the fight is fun.

- 8–16 players on a dedicated server.
- One small map district.
- Six to eight blasters, basic loot, tag vest and padding, the Soak, ammo scavenging.
- Backyard Brawl (team deathmatch) and a tiny Royale.
- Basic bots.
- Graybox art except for blasters.

**Team:** 6–10.
**Duration:** about 4–6 months.
**Exit:** internal playtests consistently end with "one more match"; projectile lag compensation feels fair; server cost per match measured.

### Stage 3 — Vertical slice
**Goal:** one piece of the game at shippable quality in every respect.

- One district at final art, audio, and lighting.
- Final-quality character, animation set, and six blasters.
- Onboarding flow, user interface, customization of one blaster.
- Mini Royale at 24–32 players.
- Performance and temperature targets met on the baseline device.

**Team:** 12–20.
**Duration:** about 6 months.
**Exit:** this is the build used to raise funding or sign a publisher, and to decide whether to enter full production.

### Stage 4 — Production to alpha
**Goal:** the whole game exists.

- Full map, full blaster roster, all launch modes.
- 60-player Royale.
- Backend: accounts, parties, matchmaking, inventory, season track.
- Customization system and paint bench.
- Story content for the launch season: commentary, characters, season opener.
- Privacy, parental controls, and moderation systems.

**Team:** 25–45, plus outsourcing for art and audio.
**Duration:** about 12 months.
**Exit:** content complete; closed technical tests with external players.

### Stage 5 — Beta and soft launch
**Goal:** prove retention, stability, and economy with real players.

- Closed beta, then soft launch in a few countries.
- Store, season pass, and economy tuning.
- Load testing, anti-cheat tuning, customer support.
- Age rating submissions and legal documents complete.

**Duration:** about 4–6 months.
**Exit:** retention and stability targets met.

### Stage 6 — Launch and live service
- Global iOS launch.
- A season roughly every 10–12 weeks: story chapter, map change, blasters, cosmetics, a limited-time mode.
- Then, in priority order to be confirmed: Android, ranked play, PC, consoles.

**Total to launch:** roughly 2.5 to 3 years from the start of Stage 1.

## A smaller path

If funding or team size stays small, stop after Stage 2 or 3 and ship a narrower game:

- **Option A — Range and Brawl.** The firing range plus 6v6 team modes on small maps. No battle royale at launch. This is a complete, sellable game that a team of about ten can run, and the Royale can be added later.
- **Option B — Mini Royale only.** One district, 24–32 players.

Both keep everything built up to that point. Neither closes the door on the full vision.

## Team roles (full production)

| Discipline | Roles |
|---|---|
| Leadership | Game director, producer, technical director, art director |
| Design | Systems and combat, level, economy and progression, narrative, user experience |
| Engineering | Gameplay, networking, backend and services, graphics and performance, tools and build, user interface |
| Art | Concept, environment, weapons and props, character, animation, technical art, effects, user interface art, lighting |
| Audio | Sound design, music (often contracted), voice direction |
| Live operations | Community, support, moderation, analytics, quality assurance, release management |
| Business | Marketing, legal counsel (contracted), finance |

## Budget

We did not find trustworthy public budgets, so no dollar figure is stated here. Build the budget from the team sizes and durations above using actual salary and contractor rates, then add:

- Outsourced art and audio.
- Server hosting, backend, and tools (small during development, proportional to players after launch).
- Devices for the test lab.
- Legal, trademark, and age-rating costs.
- Marketing and user acquisition, which for free-to-play mobile games can equal or exceed development cost.
- A contingency reserve.

## Immediate next steps

1. Trademark clearance search for the title and decide the name.
2. Confirm the engine by building the Stage 1 prototype's first blaster in it.
3. Buy a range of real foam blasters for mechanism reference and sound recording (reference only; designs must be original).
4. Commission concept art for one blaster, one Contender, and one district.
5. Run the browser spike.
6. Book a consultation with a games and children's-privacy lawyer.
