# 10 — Legal, Safety, and Compliance

> Status: draft v0.1, researched 2026-12-22.
>
> **This is a planning summary, not legal advice.** Every item here needs review by a lawyer who works with games and children's privacy before we collect a single user's data or spend on a brand name. Sources and confidence levels are in [13 — Research Notes](13-research-notes.md).

## 1. Brand and intellectual property

### The rule

**The word "Nerf" and all real toy brand names never appear in the game, the store listing, the keywords, the advertising, or the website.** That includes "nerf war" as a phrase. "Nerf" is a strong trademark owned by Hasbro.

### Safe vocabulary

Use the generic terms: **foam dart blaster**, **dart blaster**, **foam blaster**, **foam darts**, **foam balls**, **foam discs**.

### Avoid

- Sub-brand and product-line names used by toy makers (including common-sounding ones such as "Mega", "Elite", "Rival", and "Ultra" when used as a blaster line name).
- Other blaster and water-blaster brand names.
- Recreating any real blaster's recognizable shape, color scheme, or logo placement.

For this reason the large dart type in doc 02 is called "jumbo darts", not "mega darts".

### What we found on enforcement

Legal actions in this market that we found were based on patents for physical toys, not on the look of blasters. We found no case about blaster appearance in a video game. Not finding one in a search is not proof that the risk is absent.

### Actions

- [ ] Trademark clearance search for the game title. "Darts Royale" is a working title; "Royale" appears in other game trademarks.
- [ ] Clearance for the fictional town, toy company, and sponsor names.
- [ ] An internal art review step: every blaster design is checked against real products before it is finalized.
- [ ] Register our own trademarks once the name is chosen.

## 2. Age rating

Foam combat does not guarantee a young rating. The best-known licensed foam-blaster console game was rated Teen in the United States.

| System | Realistic target | What protects it |
|---|---|---|
| ESRB (United States) | E10+ to T | No blood, no realistic weapons, "tagged out" framing, comic tone. |
| PEGI (Europe) | 7 to 12 | As above, plus **no paid random items** (which now mean a minimum of 16) and **no timed purchase offers** (minimum 12). |
| Apple | 9+ or 13+ | Apple's rating tiers changed in 2026; answer the current questionnaire honestly. |

**Do not enter Apple's Kids Category.** Its restrictions on links, purchases, and analytics do not fit an online multiplayer game with a shop.

## 3. Children's privacy

The game will attract players under 13. We plan for that from the start rather than pretending otherwise.

| Law or rule | What it means for us |
|---|---|
| **COPPA (United States), as amended** | In force, with the amended rule's compliance date passed in April 2026. Verifiable parental consent before collecting personal information from under-13s; separate consent for targeted advertising and for sharing data with third parties. |
| **GDPR (European Union)** | Parental consent for children below an age set by each country, between 13 and 16. |
| **United Kingdom Children's Code** | Covers under-18s. High-privacy defaults, data minimization, no nudging. Regulators are actively fining and pushing for real age assurance. |
| **US state app-store age laws** | Texas's law is in effect while litigation continues; Utah and Louisiana have related requirements. Apple provides interfaces that share an age range with apps and require handling of parental consent changes. We must integrate them. |

### Our approach

- **Neutral age screen** at first launch, combined with the age range signal from the platform where available.
- **Under-13 mode by default until age is known:** no free text, no voice, no personalized advertising, no third-party tracking, purchases gated by a parent, display names chosen from generated word combinations.
- **Data minimization for everyone:** collect what the game needs to run and nothing else. No advertising identifiers.
- **Parental controls:** playtime, spending, and social settings, reachable from a parent's device.
- **Third-party software review:** every software kit added to the game is checked for what data it sends and where.
- **Data map and retention schedule** maintained from the first build that touches a server.

## 4. Player safety and moderation

| Area | Launch position |
|---|---|
| Text chat | None. Preset quick-chat and pings only. |
| Voice chat | None at launch. Later, friends-only for verified older players, with reporting and moderation. |
| Names | Filtered; generated names for young accounts. |
| User-made content | Paint-bench designs and placed stickers can form offensive images. Custom designs are visible to others only after automated screening, with reporting and human review. Free-draw tools are not offered at launch. |
| Reporting | In-match and post-match report, block, and mute for everyone. |
| Enforcement | Clear code of conduct, escalating penalties, appeal route. |
| Bots | Disclosed in post-match stats. |

## 5. Monetization rules

- No paid random items. This is a design rule in doc 09 and a legal safeguard here: such items are illegal or restricted in several countries, restricted for minors by US regulator action, and targeted by a proposed European Union law.
- All prices shown in real currency next to premium-currency prices where required.
- Clear refund route.
- If any random reward is ever introduced, even free, Apple requires odds disclosure for purchasable ones; our rule is simply not to sell them.
- Follow each platform's purchase rules. Apple's rules on in-app purchase and external links differ between the United States and the European Union and are changing; see doc 09.

## 6. Platform and engine agreements

- Apple Developer Program terms and App Review Guidelines.
- Unreal Engine license: royalty terms were updated in December 2026; read the current text.
- Terms for every backend, hosting, and payment vendor, with attention to data-processing terms for children's data.

## 7. Documents we will need before any public test

- [ ] Terms of service
- [ ] Privacy policy, including a children's privacy notice
- [ ] Parental consent flow and records
- [ ] Code of conduct
- [ ] Data processing agreements with vendors
- [ ] Age-rating submissions
- [ ] Accessibility statement

## 8. Other considerations

- **Accessibility:** see doc 01. Some regions have legal accessibility requirements for communication features in games.
- **Music and voice:** written agreements with every composer, performer, and voice actor, covering all platforms and marketing use.
- **Generative tools:** if any are used for art, audio, or text, track where and confirm ownership and platform disclosure rules.
- **Real-world toy tie-ins:** a licensing deal with a toy maker is a possible future opportunity. It is not part of the plan, and nothing in the game should depend on it. A licensed mobile blaster game was shut down in 2026 when its license expired, which shows the risk of building on someone else's brand.
