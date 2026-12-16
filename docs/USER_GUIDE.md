# ARC user guide

This guide covers normal installation and use of Advanced Raid Check. For the
exact validation rules, follow the links in [Documentation map](#documentation-map).

## Connection Health

Hover the ARC cell for Home/World latency, averaged FPS, ARC version and report
age. The existing Yes/Old/New text remains; its color reflects connection health.
Green: both latencies up to 150 ms and FPS at least 30. Yellow: latency above
150 ms or FPS below 30. Red: latency above 300 ms or FPS below 15. Reports older
than 30 seconds turn yellow and older than 45 seconds red. Stale reports do not
prove a disconnect. Missing data and offline players are gray; known poor values
can still color a partial report. No alerts or readiness blockers are added.

FPS is sampled once per second and averaged between 15-second updates. Values
travel with existing ARC reports and are reported by each player's client.
Older clients cannot supply these measurements. The first sample is instantaneous.

## Installation and updates

1. Put the `ARC` directory in `World of Warcraft/Interface/AddOns/`.
2. Verify that the final path is `Interface/AddOns/ARC/ARC.toc`, not a nested
   `ARC/ARC/ARC.toc`.
3. Fully exit WoW to the desktop and restart it after every ARC update.

The 5.4.8 client can retain an old TOC/file list through `/reload` or logout.
A full restart is especially important when an update adds a new Lua module.
Enable **Load out of date AddOns** only if the server reports a different
interface number despite using a 5.4.8 client.

Do not rename the `ARC` folder or install a second copy under the old product
name. `ARC.toc`, `/arc`, `ARC_DB`, frame names and the `ARC1` communication
prefix intentionally remain stable.

ARC has no required library dependencies. When ElvUI is loaded, ARC adopts its
frame template, media colors, fonts, buttons and row highlights.
The main and raid-setup Options controls also use the available ElvUI handlers.

## Main window

Use **Raid overview** and **Before pull** in the top bar. ARC remembers
the view per character. Switching keeps the same players, order, selection
and scroll position within the available range.

- **Raid overview** shows the full table with WoW role, specialization and
  buff icons. Only findings with a nonzero count appear above the roster.
  Click a category to jump to a player. Click again to cycle through matches.
  **Soon** counts players with expiring food or flasks once each.
- **Before pull** keeps all players visible and gives a short reason next to
  each name. The four raid buffs move above the table. Each fraction counts
  players with the buff among players with available aura data. Hover for
  sources, missing names and the unverified count. Click to jump to the
  first confirmed missing player. A question mark means no verified data.

Click a player to pin their details below the list. Hover the detail strip
for the full list if it overflows. Click the same player again to clear
the selection. Closing the window also clears the selection.

The top banner combines raid-setup validation with the overall pull verdict:

- **READY TO PULL** — every currently available required check passed.
- **NOT READY** — one or more confirmed problems exist.
- **CHECK INCOMPLETE** — no confirmed problem exists, but required data is
  unavailable or still being collected.

Offline, dead and AFK players block the pull verdict. A confirmed mismatch
with your configured raid settings appears beside the verdict and blocks the pull. If
the requested setup cannot be verified, the check stays incomplete. ARC
does not count unavailable aura data as a missing flask or food.

The RC icon records the player's answer. A player can answer Ready and still
have a red stripe for a confirmed problem. Amber marks incomplete checks and
grey marks unavailable data. Hover a row for details including gear, talents,
class readiness and Healthstones. Right-click for **Whisper**, **Inspect**, **ARC Check** and
**Remind**. Reminder messages include only confirmed personal issues and omit
unavailable data. The row tooltip also shows aura, gear and ARC-report ages;
unavailable timestamps are omitted rather than implying fresh data.

The 25-player roster scrolls and caps its height to the current screen and ARC
scale. The footer shows ARC adoption and a progress bar for completed gear
checks, with separate counts for waiting, unavailable and unverified players.
Hover the Stam, Stat, Crit or Mast header to see the
detected source of that raid buff.

Options includes a **Window Opacity** slider from 20% to 100%. It changes only
the main-window background, leaving text, icons and controls fully visible, and
the selected value is saved across reloads.

**Load Random 10-player Demo** opens a temporary 2-tank, 2-healer and 6-DPS
roster with randomized readiness, consumables, item levels, gear findings and
connection health. Demo data is clearly labelled, cannot be announced, never
changes live roster/session data and is removed by reload or a real ready check.
Opening the demo does not request inspect data or broadcast fake players. Normal
own-character heartbeats and real session tracking remain independent of it.
Reopen Options and use **Exit Demo Roster** to return immediately.

### Row colors and name labels

| Appearance | Meaning |
| --- | --- |
| Strongly faded, `(off)` | Offline |
| Soft red, `(dead)` | Dead or ghost |
| Soft orange, `(afk)` | AFK |
| Soft grey | Aura or required inspect data is out of range |
| Soft yellow | Waiting for the first inspect result |

Flask and food icons turn amber when fewer than five minutes remain. A recognized
STR/AGI/INT flask with the wrong known spec main stat is red, counted in Flask
findings and included in reminders. Spirit, stamina, Crystal of Insanity and
unknown/custom stat choices are not guessed to be wrong. The ARC
column marks an older detected client as **Old** rather than current.

## Opening mode and ready-check response

ARC opens automatically when a ready check begins unless **Manual opening
only** is enabled in Options. `/arc manual on` enables manual mode,
`/arc manual off` disables it and `/arc manual` toggles it.

Manual mode does not stop ready-check tracking, close an already open window or
suppress Blizzard's ready-check dialog. Combat auto-hide is an independent
setting.

**Ready** and **Not Ready** in the top-right corner answer your own active
ready check. They are disabled outside a check, after your response or when it
expires. ARC never responds automatically. Answering through Blizzard's dialog
continues to work.

## Raid setup check

Click the banner, use `/arc raid`, or select **Raid Setup Checks** in Options.
You can independently choose an expected mode (10/25 Normal/Heroic, Raid
Finder or Flexible) and loot method. Both start as **Not checked** so ARC does
not guess the server's preferred setup.

- Red **RAID SETUP MISMATCH** shows actual and expected settings.
- Amber **UNVERIFIED** means the game did not return required data.
- Amber **NOT CONFIGURED** asks you to select expectations.
- Green **OK** means every enabled expectation matches.

Inside a raid instance, instance difficulty takes precedence over selected raid
difficulty. Outside it, selected difficulty is used. 10/25 describes the mode's
capacity rather than current invited-player count. ARC never changes raid or
loot settings, starts a ready check or sends chat by itself.

## Minimum item level

Options contains a numeric minimum item-level field, default **450**. Enter a
whole number from **400 to 600**, then press **Enter** or **Apply**. **Escape**
cancels an edit. Invalid or empty input leaves the previous value unchanged.

Changing the threshold invalidates raid gear results and rescans your own gear.
An already open standalone report keeps the threshold used for its snapshot
until **Refresh** is clicked.

## Settings layout

Use **Window** for language, opening behavior and appearance. **Raid & sessions**
groups the raid checks and tracking limits. The demo and **Session Report**
buttons stay visible on both tabs. The raid setup panel shows whether the
current raid matches the selected rules. Language is per character. ElvUI
styling includes buttons, inputs, sliders and the scrollbar.

The default trash inactivity settings are **Join grace** (5 seconds),
**Activity gap** (7 seconds) and **Revival grace** (30 seconds). Enter whole seconds and
click the nearby **Apply** or press Enter. Join/activity allow 1–60; revival
allows 0–120. Invalid input leaves all three previous values unchanged; Escape
restores saved values. Limits apply to the next new session, not the active or
historical report. During a raid, the text below the fields shows both the
current and next session limits. Join grace also sets the shortest pack included in player
statistics. At five seconds the full interval counts. Shorter fights only add
to raid trash totals. The update changes a saved 15-second join grace to 5
once. See [Session reports](SESSION_REPORT.md#trash-inactivity).

## Standalone ARC Check

Target a nearby player and use `/arc check`, click **ARC Check** in the normal
inspect window, use ARC's roster menu, or choose it in a compatible standard
player menu. Without another player targeted, `/arc check` checks your own
character; `/arc check self` always does so directly. Self-checks use local APIs
instead of Blizzard inspect. Another player does not need ARC or need to be in
your group.

The Character Info window opened with **C** also has an **ARC Check** button in
its upper-left header. It always opens the same local self-check and receives
the ElvUI button skin when ElvUI is active.

The header keeps the player's name, class, level, spec, role, estimated
upgraded item level and gear status visible as you scroll. Check the per-item
minimum separately from the player's average. The report includes guild and
confirmed professions, then lists problems and unverified results. Hover a
problem item's icon to check its in-game tooltip. Use **Refresh** to check again.

Raid-level belts require a filled Living Steel Belt Buckle socket. Normal and
legendary meta gems must be top-tier PvE options matching the spec/role; tank
specs may use their DPS meta and healers may use caster metas. With a fresh ARC
profession report, the check also enforces reliably visible Blacksmithing,
Jewelcrafting, Enchanting, Leatherworking, Tailoring and Inscription gear
bonuses. Missing private or inconsistently exposed profession data is not
invented as a failure.

The standalone window intentionally omits Flask, Food, durability and
Healthstone readiness. Those remain visible in the main raid window; ARC Check
stays focused on equipment, talents and class/tank/pet requirements.

Problem equipment includes the actual item icon and name. Hover the icon for
the native item tooltip captured for that snapshot. Empty slots have no icon;
unavailable icon data uses a question mark.

**Refresh** always rechecks the same character. If that character is no longer
available, the previous snapshot remains labelled rather than silently using a
new target. A manual check takes priority over background raid inspection.

Name-only menus such as chat or friends can offer ARC Check only if the exact
name/realm resolves to a current target, focus, mouseover or group unit. The
WoW client cannot inspect an arbitrary name without a valid nearby player unit.

If the game reports that `UI/ARC_PlayerCheck.lua` is not loaded, fully restart the
client, verify that the file is in `ARC/UI/` and reinstall the complete
release. ARC keeps the raid window working and reports the unavailable module
instead of repeatedly throwing errors.

## Raid session report

Use **Session Report** in the main window or Options. By default ARC starts a
session when you enter a raid instance and saves it after you remain outside for
30 seconds on a normal departure. A grouped ghost outside keeps the session;
after revival outside, a two-minute return grace applies. Leaving the group
uses the normal exit grace. `/reload` resumes the session and safely restores
or interrupts open boss attempts. An automatic session saved more than
15 minutes ago closes at its last observation when you return. Automatic
tracking can be disabled in Options and manual start/end commands remain.

The summary shows **Session X / Y** while Previous/Next browses retained
sessions. The selection stays on the report you are reading when a raid ends.
Use **View active session** to return from history while recording. **End
Session** is available only when viewing the live report. Column headers
stay visible while scrolling. Click a sortable heading to change the order.
**Delete Report** permanently removes the selected completed report after
confirmation. ARC never allows deletion of the active session.

The **Players** table shows attendance, offline time, trash inactivity, boss
pulls and deaths. A failed boss pull lasting at most 60 seconds with no more
than five distinct player deaths is shown as **Reset** rather than **Wipe**.
Trash idle is green through 5%, yellow through 30% and red
above 30% of eligible trash time. Hover **Trash idle** to see the time used
for the percentage and the longest gap. **Missed** shows packs without any
recorded personal action out of the full packs the player could participate in.
Click the header to sort by missed count. Hover either trash column for the
direct and passive-only breakdown. A dash means no qualifying data.
**Deaths** shows the count and time dead, including time as a ghost. Hover it
for boss, trash, other and first-death totals. **RC fails** shows failed checks
out of those observed for that player. Hover for declines, no replies and
offline results. **Bosses** groups
attempts and shows elapsed time on the current pull. Click a boss or loot
recipient again to collapse the details. Open or refresh **Export** for a
copyable snapshot. **Loot** groups chronological boss rewards, bonus-roll
results and epic trash drops under every player. Expand a player and hover an
item icon for its exact saved tooltip; Shift-click can insert the link into
chat. Empty bonus rolls require ARC on that player. ARC keeps completed
sessions for fourteen days and then removes them permanently.

### Send a player table

1. Open `/arc session`, choose the report and sort **Players** as desired.
2. Open **Chat** and tick the columns to include. Names are always included.
   **Split deaths** adds boss, trash and other values to the selected death columns.
3. Choose **Whisper** and type a name or click **Use target**. Group options
   include **Raid**, **Party**, **Instance**, **Guild** and **Say**.
4. Review the destination, message count and preview. This is the text seen
   by players without ARC. Use **Refresh** for a fresh snapshot, **Send** to
   start and **Stop** to cancel remaining messages. Longer tables use
   numbered messages, keeping each player's statistics together.
5. In a supported chat window, ARC 1.11.0-rc.1 or newer displays one **View report**
   link. Click to open a sortable table. Hover a player for all shared columns.
   The progress bar and **Incomplete report** show when messages are missing.
   Received reports stay separate from your history.

See [Session reports](SESSION_REPORT.md) for exact timing and caveats.

## Commands

| Command | Action |
| --- | --- |
| `/arc` | Show or hide the window |
| `/arc lock` / `/arc unlock` | Lock or unlock window movement |
| `/arc reset` | Reset window position |
| `/arc autohide` | Toggle hiding at combat start |
| `/arc manual [on\|off]` | Toggle or set manual-only opening |
| `/arc minimap` | Toggle the minimap button |
| `/arc options` | Open options |
| `/arc raid` | Configure expected raid and loot settings |
| `/arc check` | Check the targeted player, or yourself without a player target |
| `/arc check self` | Check your own character through local APIs |
| `/arc session` | Open the active or newest session report |
| `/arc session start` | Begin session tracking |
| `/arc session end` | Finish and save the active session |
| `/arc help` | Print the command list |

Most settings are stored account-wide in `ARC_DB`. Language, roster view and chat columns
are stored per character in `ARC_CharDB`. Automatic follows a supported game-client
locale and otherwise uses English; English (`enGB` and `enUS`), Slovak and
Czech are available. Updates migrate older account settings in place and
preserve session history. Installing an older ARC over a newer saved database
does not downgrade its schema or discard unknown data.

## Documentation map

- [Readiness checks](READINESS_CHECKS.md) — talent, self-buff, tank, pet,
  Growl, Healthstone and addon-report rules.
- [Gear rules](GEAR_RULES.md) — detailed item, gem and enchant policy.
- [Session reports](SESSION_REPORT.md) — session metrics and limitations.
- [Data and limitations](DATA_AND_LIMITATIONS.md) — data sources, freshness
  and what requires ARC on the other player.
- [Architecture](ARCHITECTURE.md) — source modules, load order and stable
  compatibility identifiers.
- [Testing](TESTING.md) — live checklist before publishing.
- [Release checklist](RELEASE_CHECKLIST.md) — version and GitHub workflow.
