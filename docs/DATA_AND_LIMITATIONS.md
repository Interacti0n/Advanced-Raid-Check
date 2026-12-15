# Data sources and limitations

ARC deliberately distinguishes a confirmed problem from missing information.
When a reliable answer cannot be obtained, the UI shows **Unverified** or `?`
instead of inventing a pass or failure. The deliberate exceptions are remote
**Self** and Healthstone checks: without usable ARC data they display `OK`
(skipped) to avoid false raid blockers, with the limitation stated in tooltips.

## What the WoW client provides

| Information | Other player needs ARC? | Important limitation |
| --- | --- | --- |
| Ready state, online/dead/AFK, role | No | Requires a resolvable unit |
| Visible buffs and consumables | No | Range and private-server aura behavior apply |
| Spec and equipped gear | No | Requires inspect range and a successful inspect |
| Upgrade-aware equipped item level | No | Estimated from inspected item links/tooltips |
| Gem/enchant/primary-stat policy | No | Item and gem data must be cached and inspectable |
| Visible profession gear effects | No | Ownership is unknown without ARC; link exposure varies by core |
| Exact primary professions | **Yes** | Self is local; grouped ARC clients send two skill-line IDs |
| Empty talent tiers | Usually no | Requires fresh GUID-matched inspect data |
| Own durability | No | Read directly and accurately |
| Remote durability | **Yes** | Durability is private and is not exposed by inspect |
| Healthstone count/charges | **Yes** | Another player's bags cannot be inspected |
| Shaman weapon-imbue presence | **Yes** | Inspect does not expose temporary enchants |
| Hunter-pet Growl autocast | **Yes** | Another player's pet spellbook is private |
| Confirmed missing remote pet | **Yes** | An unseen pet may merely be out of range |
| Hidden stance/form confirmation | Sometimes | A visible aura can be checked without ARC |

## Inspect behavior

For players without ARC, specialization, equipment and item level come from the
inspect API. Requests are GUID-checked, separated by at least two seconds and
cancel safely if another inspect replaces them. Manual ARC Check requests take
priority over the background raid queue. New background scans pause while
the raid window is hidden or the Blizzard inspect window is open. An owner
report changing item level, spec or professions invalidates the old gear
verdict and prioritizes a new scan. A gem change at the same item level can
still require a routine scan. Gear rules use the specialization's role when
known, even if a different group role is assigned.

The item-level scanner reads the effective value shown by the item tooltip,
including MoP upgrades, and uses standard 16-slot equipment weighting. It is
displayed with `~` because remote inspect data can be unavailable or stale.
Uncached equipment and gem data are retried after `INSPECT_READY`; incomplete
data is not marked as passed.

Remote aura, specialization, equipment, item-stat, gem and hidden-tooltip calls
are guarded because private-server cores can throw instead of returning normal
empty values. A failed call invalidates that data area and becomes
**Unverified/Pending**; it never proves a missing buff, empty slot or valid gear.

## Addon-channel reports

Readiness reports contain information the sender can read about itself. The
channel improves private-data checks and freshness; it does not grant access to
arbitrary character data or bypass inspect range.

Current clients share durability, two primary professions, talents and
class-readiness fields such as pet state, Growl autocast, stance/form, weapon
imbues and Healthstones. Older ARC versions remain compatible, but unavailable
newer fields stay unverified.
The ARC column displays **Old** for a detected older client.

During an active raid session, the public localized loot event supplies item
awards for the group. ARC peers additionally send only their own bonus-roll
result. This is required to record an empty bonus roll; a player without ARC
cannot be classified as having rolled or skipped when no public item exists.
Incoming bonus data is accepted only for the authenticated sender and a locally
recorded boss kill. Exact item links are bounded and validated before storage.

During trash fights, ARC 1.11 also exchanges recent direct and passive combat
observations for group members on a separate group addon prefix. These are
peer observations subject to log range, packet loss, clock differences and
the accuracy of the reporting client. Automatic tracking sends no activity
history or idle totals. See [Shared observations](SESSION_REPORT.md#shared-observations).

**Chat** can explicitly share selected session statistics, including trash
idle time. Everyone in the destination can read them. ARC creates its clickable
link locally, so the link provides no privacy. In a custom chat window that
bypasses the game chat filters, the original text may remain visible.
See [Share a report](SESSION_REPORT.md#share-a-report-in-chat).

Grouped clients refresh relevant reports at least every 15 seconds, subject to
the existing two-second minimum send interval. Time-sensitive pet, stance,
weapon-imbue and Healthstone information expires after 30 seconds. Remote
talent information older than 65 seconds and profession information older than
120 seconds becomes unverified until refreshed.

## Gear-policy boundaries

ARC checks required equipped slots, class armor specialization, missing
off-hands for one-handed main weapons, minimum item level, obvious STR/AGI/INT
mismatches, sockets, a required filled raid-level belt buckle socket, gem
tier/quality, meta suitability, known PvP stats and an explicit top-tier MoP
enchant catalog. It does not attempt to optimize secondary-stat weights or caps,
socket bonuses, trinket procs or the source/vendor of an item.

ARC can require reliably visible profession gear bonuses after a fresh self or
addon-channel profession report. Without that report it validates visible
profession effects but does not guess ownership. Engineering, Alchemy and
gathering bonuses that the item link cannot prove stay neutral. Unknown or
custom gem/enchant IDs are **Unverified**, not automatically accepted or rejected.

See [Gear rules](GEAR_RULES.md) for the exact policy.

## Aura and server-core differences

Aura checks primarily use locale-neutral spell IDs. The Stamina column includes
Warlock Dark Intent (109773). A returning player stays unverified until a fresh
aura scan succeeds. Food detection is limited
to verified MoP 250/275/300-stat and patch 5.4 food auras, with `Well Fed` kept
as a name fallback for private-server cores that rewrite spell IDs. Other
English-name fallbacks are retained where incomplete aura data requires them.
An aura that the client cannot currently observe is not treated as a confirmed
missing flask, food or class buff.

Private 5.4.8 server cores can implement API details differently. When a result
looks wrong, enable Lua errors with `/console scriptErrors 1`, reproduce it
after `/reload`, and compare it with the normal character/inspect tooltip. For
an update that added files, fully restart the game before diagnosing it.

## Durability and inactivity are different signals

Remote durability is exact only when self-reported by that player's ARC. ARC
does not estimate it from deaths or repair costs.

Session trash inactivity is intentionally approximate. It measures the absence
of recorded combat participation using each session's captured tolerances
(five seconds to join, seven between actions, 30 after revival by default).
Packs shorter than the join grace have no effect on personal statistics in
new sessions. A gap cannot prove real-world AFK behavior. See
[Session reports](SESSION_REPORT.md).
Dead/offline intervals and revival grace are excluded. Personal periodic effects
and auto-attacks remain activity, but pet events never credit their owner.
No combat flag alone opens or extends a pack. A client outside combat-log range
can miss distant activity unless another recorder sees it during a shared pack.
Real hostile
events continuing after a nominal kill can still keep a trash window open.
# Remote report freshness

After 120 seconds without a readiness report, ARC clears remote reported item
level and durability and releases the reported specialization for inspect.
Durability stays unavailable until a fresh owner report arrives. ARC installation
and version remain detected; connection health retains its own stale-data color.
Jewelcrafting bonus counts remain unverified while gem identities or equipment
are loading, rather than reporting a confirmed shortage.
