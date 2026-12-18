# ARC raid session reports

Session reports record compact raid-leader information without retaining the
raw combat log. With automatic tracking enabled, entering a raid instance starts
a session and a normal 30-second departure finishes it. While still grouped,
being a ghost outside after a wipe does not end the session; revival outside
allows up to 120 seconds to return. Leaving the group restores the normal exit
grace. Manual start/end commands remain available, including ending a ghost's
session explicitly.

The report uses **Players**, **Bosses**, **Loot**, **Export** and **Chat** tabs. **Previous/Next**
browses retained reports, and the summary shows the current position as
**Session X / Y**. **Select All for Copy** appears only on Export. **Delete
Report** removes the selected completed report after confirmation. The active
session cannot be deleted. Ending a raid keeps the report you are reading
selected. Changing reports cancels any pending deletion and clears expanded rows.

The summary keeps duration, boss kills, pulls, ready checks, boss time and
trash time together. Column headings stay visible when scrolling. Click a
sortable heading to return to the top with the new order. While recording,
**View active session** returns from history. Only the live report shows
**End Session**.

Players and Bosses update each second while viewing a live session. Loot
updates in batches. Click an expanded boss or loot recipient again to collapse
it. Export takes a snapshot when opened or refreshed, so incoming loot cannot
interrupt copying.

## Recorded data

- session start/end, instance and difficulty;
- join/leave attendance time and boss-pull participation per player;
- online/offline time, eligible trash time and trash inactivity per player;
- boss pulls, duration, success and first death/time from encounter/combat-log events;
- failed pulls lasting no more than 60 seconds with at most five distinct player
  deaths are labelled **Reset** instead of **Wipe**; they remain visible as attempts;
- death counts and time by boss, trash and other/unknown, plus first-death counts;
- completed ready checks and per-player outcomes without individual check logs;
- number and duration of trash combats;
- estimated inactivity during trash and its percentage of eligible trash time;
- missed, passive-only and direct participation in eligible full packs;
- boss item/token awards, successful and empty bonus rolls, and epic trash loot.

Completed sessions from the last fourteen days are retained in
`ARC_DB.sessions`; older entries are permanently removed. The active session is stored separately and resumes after
`/reload`. A live boss attempt is restored when the encounter API confirms it;
when that API is unavailable, only a recently updated open attempt is resumed.
Stale or unobserved attempts are **Interrupted**, never guessed kills or wipes.
During a pull the report shows **In progress** with elapsed time. If the end
event goes missing, six seconds of confirmed inactivity from the encounter
API mark the pull **Interrupted**. An unavailable API alone cannot confirm
an end. On restore, a character change, a different confirmed raid instance
or an absence longer than 15 minutes closes an automatic session at the last
observation. Unobserved logout time is excluded from attendance.
Each session is capped at 200 pulls, 100 counted ready checks and 500 loot rows.

## Deaths, offline time and ready checks

The **Deaths** cell shows a count and elapsed time. Hover it for details.
ARC times a death until revival, including the ghost runback even when a
boss resets or the pack ends. The clock stops while offline, outside the
group, during an unobserved logout gap and at session end. Time offline is
tracked separately. Time is sampled from events with a periodic roster
fallback, so a delayed status change can shift a boundary by a few seconds.

The combat log provides the death count. Its context determines whether
the death and following dead time belong to a boss attempt, a trash pack
or **Other**. A corpse first seen without a death event contributes observed
dead time to Other without adding a guessed death. The context describes
when the player died. It cannot identify the exact cause of death.

ARC skips a hunter's apparent death when the same character's unit flag or
active Feign Death aura confirms it. This avoids a false death, a false first
death and an artificial 30-second recovery window. A cast or a zero-second
interval alone is insufficient. Real deaths and earlier records are retained.

**RC fails** shows failed checks divided by checks observed for that player.
Each completed check counts once per participant. An offline player, an
explicit decline or a missing reply each adds one failure. Hover for the
breakdown. A cancelled check, a late arrival or someone who left the roster
during the check is excluded from that player's totals. The normal AFK
flag contributes no time to the report. **Trash idle** keeps its own rules.

Old reports show a dash for unavailable metrics. If a session is resumed
across the update, time dead and individual ready results start at resume.
Export and Chat identify partial coverage.

## Share a report in chat

**Chat** follows the selected report and the sort order in **Players**.
Tick one or more statistics. **Split deaths** adds counts or durations in
boss/trash/other order after the total. Time uses minutes and seconds, with
hours added when needed. Players without ARC or with an older version see
the plain text in the preview. For example, a short report fits in one message.

```text
[ARC] Siege of Orgrimmar (2) - TrashAFK RCfails: Alice 0:10 2/5, Bob 0:00 0/3
```

`TrashAFK` is estimated trash inactivity. `RCfails` gives failed checks over
attempts. `Deaths` is a count and `DeadTime` includes ghost time. `B/T/O`
marks the optional boss, trash and other breakdown. ARC skips redundant
all-zero parentheses. A dash means no data.

On ARC 1.11.0 or newer the first message becomes **one clickable link** in
supported chat windows. Click it to open the read-only player table. Click a
column heading to sort. Use the arrows for more than six statistics. Names
stay visible across pages. Hover a row for that player's stats across all
pages. Incoming rows update the open table, with a progress bar, player
count and **Incomplete report** until all parts arrive. The table uses the
recipient's ARC language. The sender's instance, names and selected values
are visible to everyone in the chosen chat, including players without ARC.

Choose **Whisper** with a name, `Name-Realm` or **Use target**, or choose
**Raid**, **Party**, **Instance**, **Guild** or **Say**. A premade raid may
need **Raid** even inside an instance. An unavailable channel never redirects
messages. The selected columns are saved per character. Recipient, destination
and pending messages do not persist across reloads.

The preview freezes on opening, changing columns or pressing **Refresh**.
Only **Send** starts delivery. ARC fits whole player entries into each
255-byte message and numbers longer reports. The first message is immediate.
The rest follow at most once per second. **Stop**, closing
the window, changing tabs or reports, entering another world and losing
the channel stop the remaining lines. Already submitted messages remain
in chat. A client submission cannot guarantee delivery through server chat
filters or rate limits. A missing first message leaves later chat text visible.
If an update is interrupted, the table can remain incomplete. Links refer to
the latest 24 shared snapshots in memory. A UI reload or logout clears them.
Opening a link never imports a session or replies to the sender.

## Loot report

The **Loot** tab lists every session member, including players with no recorded
loot. Click a player to expand their rewards in chronological order. Each detail
shows time, boss/source, item and variant labels. Hovering the icon opens the
exact saved item hyperlink; Shift-click inserts that link into chat when the
client permits it. **Of which bonus** is a subset of the item count. Export
includes the same loot grouped by player.

Sha Crystal, Sigil of Power and Sigil of Wisdom are excluded by item ID.
This also applies to the display and export of older sessions without
deleting the original entries. Tier tokens and other rewards remain visible.

After a recorded boss kill, ARC keeps that boss as the preferred loot source
until the next encounter starts. Once real trash combat has begun, only items
confirmed as epic are retained, but they remain attributed to the previous boss.
This intentionally favors keeping unusually late master-loot awards on the
correct boss; an epic trash drop between bosses may therefore appear under that
boss.
If item data is initially uncached, ARC retries it and keeps the trash row hidden
until epic quality is confirmed; unresolved trash rows are discarded when the
session ends. Before the first recorded kill, qualifying drops use `Trash` or
`Unknown source` normally.

ARC preserves the full hyperlink and scans its tooltip for Heroic, Warforged
and Thunderforged labels. Recorded encounter difficulty supplies the normal,
Heroic, Raid Finder or Flexible fallback. Warforged status is never guessed
from item level alone because ordinary upgrade levels can overlap it.
Resolved metadata is cached rather than scanning every saved item each second.
Uncached records share a rotating 25-read update budget with five-second retry
spacing. An unavailable variant tooltip gets at most three attempts, then uses
the best available labels; the full native item tooltip still works on hover.

Successful bonus-loot item messages are visible through the normal localized
loot event. The local `BONUS_ROLL_STARTED`/`BONUS_ROLL_RESULT` events also let an
ARC client report its own item or `no item` result to peers. These compact `L1`
reports are sender-bound: a client can add a bonus result only for itself and a
boss kill that exists in the receiver's session. A player without ARC can still
have public item awards recorded, but an empty bonus roll is unknowable and is
not invented. Private-server cores that omit bonus-roll events simply provide
less bonus detail without breaking the rest of the session.

## Trash inactivity

`trash inactive ~` is deliberately labelled as an estimate. A trash window
starts when the combat log shows a real hostile exchange involving any group
member, even when the local ARC user never enters combat. New sessions use:

- **5 seconds to join** after a pack starts, or after joining/reconnecting;
- **7 seconds between personal activity** after the first qualifying action;
- **30 seconds after revival**, excluded from inactivity entirely, followed by
  the normal personal-activity threshold.

The join grace is also the minimum pack length. ARC waits for confirmed
combat covering that interval. At exactly five seconds the default rule
includes the whole fight, including the first five seconds. A shorter fight
still adds to raid trash duration but changes neither side of the player's
idle percentage, longest gap or pack counts. In a 14-second fight a player
with no actions receives 14 idle seconds. One hit at second one followed by
silence gives 13 idle seconds.

Personal damage (including auto-attacks and periodic effects), healing,
ordinary misses, interrupts, dispels and spell steals reset the timer.
Cast starts and successes qualify when aimed at an enemy or another group
member. Self-casts and untargeted casts can still qualify through their
effects, such as a heal or a dispel.
Passive damage shields and pets can show that combat continues without
resetting the owner's timer. Evaded attacks are ignored. When combat-log
flags identify a friendly unit or another player, an exchange with that unit
cannot open or prolong a pack. A friendly dispel still counts as a personal
action during a pack. Automatic sessions pause trash tracking outside the raid.
Once the join or active threshold is reached, the full idle interval is credited
retroactively, then only additional seconds are added. The revival grace is
never back-credited. Time spent dead, disconnected, outside the group or
recovering after revival is excluded from both idle time and eligible time.
Hover **Trash idle** to see the eligible time used for the percentage and the
longest counted gap. For instance, 12 idle seconds in 60 eligible seconds
shows 20%, even if the player also spent 30 seconds recovering.

Both timers stop at the last confirmed combat event. A heal or cast between
hits closes the player's gap immediately. Any part beyond the latest confirmed
hit counts only if another exchange or tracked enemy death confirms the fight
continued. The six-second timeout never adds time by itself. Repeated
updates add only the difference, never the same seconds twice. Shorter intervals
are ignored.

On `/reload` or normal logout, ARC saves the observed fight through the last
confirmed event. An interrupted pack cannot count as **Missed**. If the last
tracked enemy already died, the completed pack counts once. Time spent loading
consumes any remaining revival grace, including on a runback. For example,
reloading three seconds after revival and taking four seconds to load leaves
23 seconds of the default 30. Loading time adds no trash inactivity.

Existing saved totals are not recalculated by this update.
Options allows join/active limits of 1–60 seconds and revival grace of 0–120
seconds. New sessions capture the current settings. The one-time upgrade
changes a saved join grace of 15 to 5, including a manually chosen 15.
Other valid settings are preserved. Active and historical sessions keep
their original timing policy, including 10/10/0 for legacy sessions without
saved limits. Export lists the selected report's limits and short-pack policy.

Tracked enemy deaths close a finished pack promptly. If a death, evade or
despawn event is unavailable, six seconds without real combat-log evidence
closes it automatically; a stuck combat flag alone never keeps the timer open.

### Missed packs

The **Missed** column counts completed packs with no recorded personal action.
For example, **2/12** means two missed packs out of twelve eligible for this
player. The count stays neutral for the first two eligible packs. Hover either
trash column or open Export for the breakdown, eligible time and longest gap.
A dash means no qualifying packs or an older report without these counters.

The pack must last at least the session's join grace (5 seconds by default).
The player must be present, alive, online and outside recovery for the entire
observed pack. Late arrivals, disconnects, deaths and recovery exclude that
pack for that player. Stopping tracking mid-fight skips that unfinished pack.
If the pack qualifies, the time a player was eligible can still contribute
to the idle estimate even when they missed part of the fight.

Each eligible pack counts once in one of three categories.

- **Direct** includes qualifying casts, direct damage, heals, interrupts,
  dispels and steals. A single such event takes priority over passive activity.
- **Passive only** covers auto-attacks, Auto Shot and periodic damage or
  healing without a recorded direct action. These still reset the idle timer.
- **Missed** means neither type was recorded. Pets and damage shields alone
  cannot earn personal participation.

These are combat-log categories. Some automatic procs look like direct spells.
The client does not expose another player's keyboard input, movement intent or
whether a player is physically present. A healer on harmless trash, a player
holding an assignment, crowd control, travel inside combat or combat-log range
can therefore create false positives. Treat this as a raid-review clue, never as
proof of AFK or as an automatic punishment signal.

### Shared observations

Two ARC 1.11 clients recording the same pack can fill gaps in each other's
logs, including observations of a third player without ARC. Both recorders
must see a common enemy and agree on the group roster. Each client times
its own packs and applies its own session settings. Another client's message
cannot open or prolong a pack, override your own actions or add idle seconds
directly. A recent observation can revise a provisional gap in the live report.
When only a peer saw the action ending a gap, ARC allows 0.55 seconds for
message delay and rounding at the threshold. Local timers are unchanged.
Export indicates when shared observations contributed.

If a recorder misses the entire fight, the group splits across different
enemies, clocks differ significantly, or messages arrive late, reports may
differ. No observations are exchanged with older versions. Local tracking
works independently.

## The Stone Guard

In normal and heroic Mogu'shan Vaults, ARC can recognize a pull from a
hostile combat exchange between the group and a guardian if the encounter
start is missing. A late start confirms the same attempt. A matching
encounter end can finish the pull normally. If the end is missing, a kill
requires distinct deaths of three guardians in 10-player mode or four in
25-player mode. Loot alone cannot prove that the boss died.

Without an active encounter signal, 12 seconds without guardian activity
interrupt a fallback attempt. Missing earlier pulls are not reconstructed
from saved loot. Incomplete combat logs can still miss a guardian.

## Compatibility and fallbacks

ARC uses the original MoP event arguments delivered with
`COMBAT_LOG_EVENT_UNFILTERED`, plus `ENCOUNTER_START`/`ENCOUNTER_END`. A private
server that omits encounter events can leave missing boss pull/kill rows.
The Stone Guard has the specific fallback above. Attendance and activity
tracking do not require other players to run ARC. Remote durability and other
owner-only readiness values keep their normal ARC-channel limitations.

Automatic tracking can be disabled in Options. It reacts only to entering or
leaving an actual raid instance, never changes raid settings, posts to chat or
uploads data. Manually ending an automatic session inside the raid suppresses a
restart until the player leaves and re-enters. Copying requires the user to use
the Export tab and the normal operating-system copy shortcut.

## Live verification checklist

1. Start a grouped session, add/remove a member and verify their attendance.
2. With a new session's defaults, wait five seconds before engaging, then leave a
   seven-second gap between actions. Verify retroactive credit and no repeated
   credit. Die, revive and verify the 30-second grace is never counted.
3. Repeat with a healer on harmless trash and a hunter pet to understand the
   estimate and confirm that pet-only activity does not credit its owner.
4. Reset a boss within 60 seconds with at most five player deaths, then record a
   longer wipe and a kill; verify Reset/Wipe/Kill, duration and death categories.
5. Verify Players sorting and the green <=5%, yellow <=30%, red >30% thresholds.
6. Check a decline, timeout and offline player. Confirm the per-player
   counts, then check a cancelled ready check and a late join.
7. `/reload` during a boss and verify its end stays on that pull. Release after
   a wipe and remain a grouped ghost outside for more than 30 seconds: keep the
   session. Return, then leave normally for 30 seconds: save it.
8. Loot a boss item and an epic trash item; verify lower-quality trash is absent.
9. Use a bonus roll with and without an item and compare a peer with/without ARC.
10. Expand a Loot player, hover the exact item, Shift-click it, and verify
    Heroic/Warforged labels against the real tooltip.
11. Verify Players, Bosses, Loot, Export and Chat with ElvUI enabled and disabled.
12. Change trash limits during a session: its policy must remain unchanged; a
    subsequent new session must use the saved values. Check reconnect/rejoin.
13. Record three full packs with a direct cast, only auto-attacks, then no
    action. Check for 1/3 missed and one of each activity category. Try a short
    pack below five seconds and a death. Neither should increase that player's
    pack denominator. Check that the short pack leaves eligible time unchanged.
14. Have two updated clients observe the same enemy, with a third player
    visible in only one combat log. Check that shared actions reach the other
    report. Repeat with one older ARC client and verify readiness still works.
15. Release after a boss death, run back as a ghost and revive. Check the
    boss timer and verify that offline time never overlaps it.
16. Preview a short report and a multipart report. Use dummy data with a
    consenting tester. Compare their plain chat without ARC against the preview.
    With both clients updated, open the link while rows arrive, check sorting
    and stop midway. Confirm the incomplete status. Repeat with ElvUI off and
    on, test Say without an addon channel and check unrelated item links.
