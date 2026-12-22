# 13 — Research Notes and Sources

> Researched on 2026-12-22 by three research agents using web search. The other documents draw their factual claims from here.

## How to read this

- **Much of this came from search-result summaries and secondary coverage**, not from reading every primary page in full. Verify anything before it goes into a budget, a contract, or a public statement.
- Confidence labels are the researchers' own.
- Items marked **estimate** are the researchers' judgment and have no source.
- Prices, laws, and engine features in this area change within months.

## A. Engines and graphics

### Unreal Engine 5
| Finding | Confidence | Source |
|---|---|---|
| Version 5.9 released 10 Dec 2026. | High | https://forums.unrealengine.com/t/unreal-engine-5-9-released/2880274 |
| Lumen does not work on iOS; experimental on high-end Android only. | High | https://dev.epicgames.com/documentation/en-us/unreal-engine/using-lumen-global-illumination-on-mobile-in-unreal-engine |
| Nanite is not officially supported on iOS (forum hacks only). | Medium | https://forums.unrealengine.com/t/ios-nanite/2687586 |
| Virtual Shadow Maps on iOS: no documentation found; assume no. | Unverified | — |
| Mobile forward and deferred are the production renderers; desktop renderer on iOS is Beta. | High | https://dev.epicgames.com/documentation/unreal-engine/using-the-desktop-renderer-on-mobile-in-unreal-engine |
| Device floor iOS 17 and iPhone 11 (from the 5.8 docs; 5.9 page not found). | Medium | https://dev.epicgames.com/documentation/unreal-engine/ios-ipados-tvos-quick-start-guide-for-unreal-engine |
| Royalty: 5% of lifetime gross above US$1M per product; Epic Games Store sales exempt. | High | https://www.unrealengine.com/eula/unrealengine |
| December 2026 license changes; sources conflict on the reduced 3.5% rate. | Conflicting | https://www.gamingonlinux.com/2026/12/epic-games-get-more-generous-with-the-new-unreal-engine-5-9-eula/ |
| Official web export (WebAssembly + WebGPU) added in 5.9, labeled Experimental; needs a C++ project; Chrome recommended. | High | https://forums.unrealengine.com/t/web-platform-experimental/2852880 |
| Web export uses the mobile renderer; excludes Nanite, Virtual Shadow Maps, and hardware ray tracing. | Medium (secondary) | https://app.cinevva.com/news/2026-12-13-unreal-5-9-browser-export |
| Web multiplayer transport, download size, and memory limits. | **Not verified** | — |
| Third-party web port (Wonder Interactive / SimplyStream) exists; no public pricing. | Low on cost | https://forums.unrealengine.com/t/webgpu-for-unreal-engine-5-5-6-and-5-7-support/2693702 |
| Pixel streaming needs a GPU per session; uneconomic for free-to-play. | Low–Medium | https://vagon.io/streams/pricing |

### Godot 4
| Finding | Confidence | Source |
|---|---|---|
| Version 4.8 released 10 Dec 2026. | High | https://godotengine.org/download/archive/ |
| Web export: WebGL 2 only, no WebGPU; C# cannot export to web; WebSocket and WebRTC networking only. | High | https://docs.godotengine.org/en/stable/tutorials/export/exporting_for_web.html |
| One team reported instability at 80–100 clients on the built-in high-level networking. | Medium (anecdotal) | https://forum.godotengine.org/t/our-experience-building-an-mmo-tech-demo-with-godot-4-4-1-net-c/134348 |

### Three.js and WebGPU
| Finding | Confidence | Source |
|---|---|---|
| Release r188; WebGPU renderer actively developed with WebGL 2 fallback; API still changing. | Medium | https://github.com/mrdoob/three.js/releases |
| WebGPU is on by default in Chrome and Edge desktop, Chrome on Android 12+, Safari 26 on macOS and iOS, and Firefox on Windows and Apple-silicon macOS. Firefox on Linux and Android lag. | High (as of May 2026) | https://github.com/gpuweb/gpuweb/wiki/Implementation-Status |
| Realistic ceiling: stylized look, 10–40 players per match without heavy investment. | **Estimate** | — |
| Shipped browser shooters use low-fidelity art. | Low (forum attribution) | https://discourse.threejs.org/t/what-are-other-awesome-first-person-games-made-with-three-js-besides-gorescript-and-xibalba/1655 |

### Unity 6
| Finding | Confidence | Source |
|---|---|---|
| WebGPU web export with limitations (for example baked global illumination only). | Medium | https://docs.unity.com/en-us/engine/6000.6/manual/platform-specific/webgl/develop/graphics/web-gpu/limitations |
| Pricing: free under US$200K revenue; Pro subscription above. | High | https://unity.com/products/pricing-updates |

### Fidelity ceiling
| Finding | Confidence | Source |
|---|---|---|
| iPhone console ports need recent Pro devices and run around 30 fps below native resolution. | Medium (secondary) | https://gamespot.com/articles/how-resident-evil-village-sets-a-new-standard-for-mobile-gaming/1100-6518992/ and https://www.macstories.net/linked/digital-foundry-documents-the-iphone-17-pros-major-gaming-gains/ |
| Warzone Mobile was taken offline in May 2025. | High | https://activision.helpshift.com/hc/en/5-warzone-mobile/faq/531-why-is-call-of-duty-warzone-mobile-being-taken-offline |
| GTA V-level in a large-lobby game is not realistic on iPhone or browser; GTA VI-level is out of reach. | **Inference** (Medium–High) | — |
| Stylized costs roughly 3–5× less art budget than photoreal. | **Estimate** | — |

## B. Networking, hosting, and backend

| Finding | Confidence | Source |
|---|---|---|
| Apex Legends runs 20 Hz servers. | High | https://www.ea.com/games/apex-legends/news/servers-netcode-developer-deep-dive |
| Fortnite about 30 Hz; other battle royales 20–60 Hz. | Medium (secondary, conflicting) | https://www.pcgamer.com/apex-legends-tick-rate/ and https://diamondlobby.com/server-tick-rates/ |
| Mobile battle royale tick rates. | **Not found** | — |
| Projectile lag compensation pattern: predicted client projectile, server projectile fast-forwarded by latency, server decides hits. | Medium | https://gamedeveloper.com/programming/why-making-multiplayer-games-is-hard-lag-compensating-weapons-in-mechwarrior-online and https://medium.com/@geretti/netcode-series-part-4-projectiles-96427ac53633 |
| A 100–150 ms compensation cap. | **Estimate** | — |
| Unreal Replication Graph was built for 100-client battle royale. | Medium | https://dev.epicgames.com/documentation/unreal-engine/replication-graph-in-unreal-engine |
| Iris replication is off by default in 5.7; label disputed. | Medium | https://dev.epicgames.com/documentation/unreal-engine/introduction-to-iris-in-unreal-engine |
| WebTransport is supported in all major browsers; Safari support arrived around March 2026. Exact iOS version floor not confirmed. | Medium–High | https://caniuse.com/webtransport |
| AWS GameLift: example instance at US$0.109 per hour; AWS example of about US$0.81 per player per month at scale. | Medium | https://aws.amazon.com/gamelift/pricing/instance-pricing |
| Edgegap: about US$0.00115 per vCPU-minute, scales to zero. | Medium | https://edgegap.com/pricing |
| Hathora exited game hosting in 2026 after acquisition. | High | https://gamesbeat.com/hathora-acquired-will-exit-game-infrastructure-biz-and-hand-over-customers-to-nitrado/ |
| Unity deprecated Multiplay in 2026; a third party continues it. | High | https://status.unity.com/info_notices/362941 |
| PlayFab: free allowance cut in March 2026; server price rise November 2026. | Medium | https://learn.microsoft.com/en-gb/gaming/playfab/get-started/mode-overview |
| Epic Online Services is free and cross-platform; no confirmed economy service. | Medium | https://onlineservices.epicgames.com/ |
| Easy Anti-Cheat is free via Epic Online Services on desktop; mobile support unverified. | Medium | https://onlineservices.epicgames.com/en-US/news/epic-online-services-launches-anti-cheat-support-for-linux-mac-and-steam-deck |
| Apple App Attest verifies unmodified app instances. | High | https://developer.apple.com/documentation/devicecheck |
| Voice: Vivox free to 5,000 peak concurrent users; LiveKit open source with paid cloud tiers. | Medium | https://support.unity.com/hc/en-us/articles/31045802890260 and https://livekit.com/pricing |
| About US$0.05–0.06 compute per full match. | **Estimate** | — |

### Team and budget examples
| Game | Reported | Source |
|---|---|---|
| PUBG | 35–40 people, about a year to early access | https://venturebeat.com/pc-gaming/inside-the-company-behind-sensation-playerunknowns-battlegrounds/ |
| Fortnite Battle Royale | Mode built in about two months on existing work | https://en.wikipedia.org/wiki/Fortnite_Battle_Royale |
| Spellbreak | 50 to 100 people, US$20M round | https://gamedeveloper.com/business/take-two-leads-20-million-funding-round-into-i-spellbreak-i-developer-proletariat |
| Super Animal Royale | About 11 people | https://gamerant.com/super-animal-royale-community-development-interview/ |
| Embark (The Finals) | Studio of about 300 | https://en.wikipedia.org/wiki/Embark_Studios |

No reliable public budgets were found.

## C. Market, legal, and monetization

| Finding | Confidence | Source |
|---|---|---|
| NERF Legends (2021) was reviewed very poorly, rated Teen, and delisted at the end of 2024. | Medium–High | https://opencritic.com/game/12427/nerf-legends/reviews and https://www.esrb.org/ratings/37974/nerf-legends/ |
| NERF: Superblast (mobile) entered sunset because its license ended. | High (publisher notice) | https://nitrogame.helpshift.com/hc/en/3-nerf-superblast/faq/134-nerf-superblast-enters-sunset-phase |
| No new licensed or notable unlicensed foam-blaster shooter found for 2025–26. | Medium (absence of evidence) | — |
| "Foam dart blaster" is the generic category term. | Medium | https://en.wikipedia.org/wiki/Foam_dart_blaster |
| Enforcement found in this market is patent-based on physical toys. | Medium | https://newsroom.hasbro.com/node/15551 |
| Foamstars ended seasonal updates within a year of launch. | Medium | https://www.pushsquare.com/news/2024/12/foamstars-support-ends-in-january-as-square-enix-drops-soapy-live-service-shooter |
| Apple Small Business Program: 15% up to US$1M. | High | https://developer.apple.com/app-store/small-business-program/ |
| US external purchase links allowed; commission question before the Supreme Court, argument 11 Jan 2027. | High | https://www.supremecourt.gov/docket/docketfiles/html/public/25-1311.html |
| EU unified terms from 1 Oct 2026 with tiered commissions. | High | https://www.apple.com/newsroom/2026/08/apple-announces-changes-for-apps-in-the-european-union/ |
| Apple age ratings are now 4+, 9+, 13+, 16+, 18+. | High | https://developer.apple.com/news/upcoming-requirements?id=07242025a |
| Amended COPPA rule: compliance due 22 Apr 2026. | High | https://www.federalregister.gov/documents/2025/04/22/2025-05904/childrens-online-privacy-protection-rule |
| Texas app-store age law in effect pending litigation; Apple age-range interfaces required. | Medium–High | https://developer.apple.com/support/age-assurance |
| UK Children's Code applies to under-18s. | High | https://ico.org.uk/about-the-ico/what-we-do/background-to-the-children-s-code/ |
| PEGI: paid random items mean a minimum of 16; timed offers a minimum of 12 (from June 2026). | Medium (law-firm coverage) | https://www.lewissilkin.com/insights/2026/03/18/pegi-announces-major-update-to-age-rating-criteria-what-games-businesses-need-to-102mn9y |
| EU Digital Fairness Act proposal would ban paid loot boxes for minors. It is a proposal, not law. | Medium | https://commission.europa.eu/law/law-topic/consumer-protection-law/review-eu-consumer-law_en |
| Battle pass norm about US$8–10. | Low–Medium | — |
| Stripe: 2.9% + US$0.30 for US cards; extra for merchant-of-record service. | High | https://stripe.com/pricing |
| Poki prefers web exclusivity with a five-year default term. | Medium | https://developers.poki.com/guide/revenue-deal-types |
| itch.io open revenue share, default 10%. | High | https://itch.io/updates/open-revenue-sharing |
| "62% of web players later download or buy" — a portal-commissioned survey. | Low (vendor claim) | https://poki.com/blog/state-of-web-gaming-report-2026 |

## D. Not verified or conflicting

- Tick rates for several battle royales and all mobile ones.
- Unreal web export: multiplayer transport, size, memory, and whether launcher builds are enough.
- Unreal royalty reduction programs after December 2026.
- Easy Anti-Cheat on mobile.
- PlayFab server free quota.
- Paid pricing for several hosting, backend, and voice vendors.
- Exact iOS version required for WebTransport.
- Whether NERF: Superblast servers have actually shut down.
- Live status of blaster-themed experiences on Roblox.
- Any trade-dress case over blaster shapes.
- Skin pricing and shooter revenue benchmarks.
