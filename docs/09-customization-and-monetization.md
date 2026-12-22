# 09 — Customization and Monetization

> Status: draft v0.1. Platform fees and rules below were researched on 2026-12-22 and change often. Sources are in [13 — Research Notes](13-research-notes.md).

## Rules that do not bend

1. **Nothing that affects a match is ever sold.** No blasters, mods, ammo, padding, or stat boosts.
2. **No loot boxes or any paid random rewards.** Players always see exactly what they are buying.
3. **No pressure tactics.** No countdown-timer offers, no fake scarcity, no "last chance" pop-ups.
4. **Extra protections for young players.** Purchases are off or gated for under-13 accounts by default. See [10 — Legal, Safety, and Compliance](10-legal-safety-compliance.md).
5. **The game is fun and complete for a player who never pays.**

Rules 2 and 3 are also practical. Paid random items now force a higher age rating in Europe, are banned or restricted in several countries, and are targeted by a proposed European Union law. Avoiding them keeps the age rating low and the game legal everywhere.

## Customization

Customization ships before monetization. In the first releases, everything is earned by playing.

### Blaster customization (the core of the system)

| Layer | What it changes | Examples |
|---|---|---|
| **Wrap** | Color scheme and pattern over the whole blaster | Classic two-tone, translucent shell, camo parody, galaxy, hazard stripes |
| **Finish** | Material | Matte, gloss, metallic flake, glow-in-the-dark, clear plastic showing internals |
| **Part swaps** | Cosmetic-only alternative parts | Different priming handle, stock shape, muzzle ring |
| **Stickers** | Decals the player places themselves | Crew logos, numbers, doodles |
| **Charms** | A small item hanging from the blaster | Keychains, mini mascots |
| **Dart and trail style** | Ammo color and trail look (within readability rules) | Glow darts, striped discs, confetti trail |
| **Inspect animation** | How the Contender shows off the blaster | Spin, flip, salute |
| **Stat tracker** | A small counter on the blaster | Tags, wins, longest shot |

The **paint bench** lets players build their own wrap from colors, patterns, and sticker placement. This is the "custom stuff" from the original brief and the most likely premium feature later: free players get a set of slots and basic materials; additional slots, premium materials, and pattern packs can be earned or bought.

### Contender customization

Outfits, tag vests, helmet beacons, backpacks, gliders, launch trails, emotes, victory poses, and tag-out effects.

### Crew customization

Crew name, emblem, colors, and a banner shown in the match.

## Earning

| Source | Rewards |
|---|---|
| Account level | Starter cosmetics, sticker sheets |
| Blaster mastery | Wraps, charms, inspect animations for that blaster |
| Season track (free lane) | A meaningful share of each season's cosmetics and some currency |
| Range drills and weekly challenges | Small cosmetic rewards |
| Events | Limited cosmetics that can return later (no permanent fear of missing out) |

## Monetization (phased)

| Phase | What is sold |
|---|---|
| Prototype to closed beta | Nothing. |
| Soft launch | Season pass and a small direct-purchase shop, to test the economy. |
| Launch and after | Season pass, shop, paint bench extras, bundles. |

### Products

| Product | Description | Price guide |
|---|---|---|
| **Season pass** | Premium lane of the season track. All contents are visible up front. It returns enough currency to buy the next pass if completed. | In line with the genre norm of roughly US$8–10. |
| **Shop items** | Direct purchase of specific cosmetics. | To be set by soft-launch testing. We found no reliable current benchmark for skin prices. |
| **Bundles** | Themed sets at a visible discount. | — |
| **Paint bench extras** | More custom slots, premium finishes, pattern packs. | — |
| **Starter pack** | One-time, good-value bundle for new players. | — |

A single premium currency is used on mobile because platform purchase systems work best with it. Currency packs are sized so that common items do not leave awkward leftovers.

### Not planned

Advertising inside the game, paid random items, pay-to-skip progression that affects matches, and subscriptions. A cosmetic subscription may be reconsidered after launch.

## Platform fees and payment routes

| Route | Fee picture (late 2026) |
|---|---|
| **Apple in-app purchase** | 15% under the Small Business Program (for developers earning up to US$1M per year), otherwise the standard rate. |
| **United States link to web purchase** | Currently allowed without commission, but under review by the Supreme Court in early 2027. Treat as temporary. |
| **European Union** | Tiered commissions by route under new unified terms from October 2026; lower for small businesses. |
| **Web payments (browser version)** | A card processor at about 2.9% plus a fixed fee per transaction, or more if the processor also acts as merchant of record and handles sales tax. Merchant-of-record services for games are also available. |
| **Engine royalty** | 5% of lifetime gross revenue above US$1M per product. |

**Plan:** use Apple in-app purchase on iOS at launch. Add a web store for the browser version and account-linked purchases once the legal position on external links is settled and child-safety gating is in place.

## Browser distribution

| Channel | Notes |
|---|---|
| Our own domain | Full control. The default. |
| Web game portals | Large audiences. One major portal prefers web exclusivity with a multi-year term, which would block our own domain and other channels. Read terms carefully before signing. |
| Chat-app embedded games | Possible later; fee terms were not found. |
| Video-platform embedded games | Monetization rules are unclear. |

The browser version's main job is acquisition: play instantly, then continue on the phone with the same account.

## Metrics to watch

Retention at days 1, 7, and 30; share of players who buy the pass; revenue per daily player; purchase refund rate; support tickets about purchases; and sentiment about fairness. Targets are set before soft launch from current market data. We did not find reliable public benchmarks for shooters, so do not plan revenue from blog figures.
