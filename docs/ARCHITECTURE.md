# Project architecture

ARC is intentionally dependency-free at runtime. Optional ElvUI integration is
detected after load; the addon does not bundle or require Ace, LibStub or any
other library.

## Runtime modules

| File | Responsibility |
| --- | --- |
| `Core/ARC_Core.lua` | Database defaults, roster, aura scanning and addon communication |
| `Locales/ARC_Localization.lua` | English fallback, locale selection and live UI refresh |
| `Locales/ARC_Locales_SK.lua` | Slovak translations |
| `Locales/ARC_Locales_CZ.lua` | Czech translations |
| `Core/ARC_Gear.lua` | Upgrade-aware item level, item parsing and configurable gear rules |
| `Core/ARC_Inspect.lua` | Inspect queue, specialization and remote equipment fallback |
| `UI/ARC_UI.lua` | Raid overview, Before pull, player details, verdict, tooltips, announcements and shared `ARC.Internal.UI` styles for report windows and options |
| `UI/ARC_PlayerCheck.lua` | Standalone report plus inspect/context-menu integration |
| `Core/ARC_Session.lua` | Automatic session lifecycle, attendance, encounters, deaths and activity tables |
| `Core/ARC_Report.lua` | Selected statistics, compact chat encoding, validation and local links |
| `UI/ARC_SessionChat.lua` | Player table preview, channel selection and paced chat delivery |
| `UI/ARC_SharedReport.lua` | Read-only, sortable shared report viewer |
| `UI/ARC_Options.lua` | Minimap button and Interface Options panel |
| `ARC.lua` | Event dispatch, update loop and slash commands |
| `ARC.toc` | Metadata, saved variables and module load order |

The order in `ARC.toc` is significant. `Core/ARC_Core.lua` initializes the shared
table and must remain first; `ARC.lua` connects all modules and must remain
last. When adding a module, update the TOC and require a full client restart
during testing because the MoP client may cache the previous file list.

Runtime files are grouped into `Core/`, `UI/` and `Locales/`; only the TOC and
event/command entry point stay at the root. The Windows 5.4.8 TOC must use
backslashes (`Core\ARC_Core.lua`); offline tooling normalizes paths to forward
slashes for host file loading and ZIP entries, without rewriting the TOC.
`ARC_Session.lua` owns the report and supplies sorted player rows to the
optional chat panel via `ARC_Report.lua`. A stale TOC without the chat module keeps the older
tabs available. The chat queue pins a preview and destination until the
last line or cancellation. Only the column choices are persisted in
`ARC_CharDB.chatColumns`.
`docs/`, `tests/`, `scripts/` and `.github/` are repository-only support folders.

## Stable compatibility identifiers

Advanced Raid Check was previously named Advanced Ready Check. The user-facing
name changed, but these identifiers intentionally did not:

- addon directory and TOC basename: `ARC`
- saved-variable table: `ARC_DB`
- slash-command root: `/arc`
- addon-channel prefix: `ARC1`
- existing global/frame identifiers beginning with `ARC`

Keeping them stable preserves settings, enabled-addon state and communication
with compatible older clients.

## Saved-variable migrations

`ARC_DB.schemaVersion` is independent from the addon release version. Database
defaults are applied after guarded, incremental migrations in `Core/ARC_Core.lua`.
Each migration advances the schema only after success and must be idempotent so
an interrupted step can safely run again. Unknown fields and session history
are preserved. If an older addon sees a newer schema, it keeps that version and
skips migration instead of downgrading or replacing the database.
Schema 1 tags the legacy shape. Schema 2 introduces `trashSettings`. Schema 3
changes the old 15-second join grace to 5 once, preserving other valid limits.
New sessions snapshot the limits and opt into `skipShortPacks`. Existing
reports keep their original policy. Invalid session records are isolated
in `ARC_DB.sessionRecovery` under the same 14-day retention limit.
Defensive presentation defaults reject invalid anchors and non-finite values
instead of passing them to frame APIs.

The language override is intentionally separate in the per-character
`ARC_CharDB.language` field. `auto` follows the game client when ARC has a
matching locale and otherwise falls back to canonical `enGB`; `enUS` shares
the same maintained English strings. Locale tables may omit a key safely
because the English source string is always used as the fallback.

## Communication model

The addon channel supplements unit and inspect APIs with self-reported private
data, including compact primary-profession IDs. It does not replace inspect for
equipment and does not trust missing fields as failures. Messages remain
sender-bound, freshness-limited and backward-compatible; unknown fields from
older peers stay unverified.

The caret-separated wire format remains uncompressed for legacy-client
compatibility and is normally far below the 255-byte MoP limit. ARC validates
that limit before sending, protects the private-server send API, suppresses
unchanged event-driven payloads and retains a 15-second heartbeat. Compression
or message chunking should only be introduced if a future protocol expansion
can no longer stay comfortably within that bound.

Readiness snapshots keep their original format. Session bonus rolls use a
separate compact `L1` message under the same `ARC1` prefix. Dispatch occurs
before readiness parsing, and the session module validates the channel sender,
matching local boss pull, item hyperlink and per-session limits.

Trash observations use the separate `ARCT1` prefix so older readiness
parsers ignore them. At most once per two seconds of tracked trash, a client
can send one packet containing its wall timestamp, an observed enemy GUID,
a fingerprint of sorted roster GUIDs and four characters per player. Each
pair encodes the age in tenths of a second of the latest local direct or
passive event. Two dashes mark an absent sample. Empty snapshots are skipped.

Recipients check the group channel, sender, age, common pack enemy, roster,
sample bounds and per-sender timestamp. They never relay received events.
The tracker keeps a short rolling timeline per player so late observations
can correct recent idle intervals without accumulating the same gap twice.
At a gap ending with peer-only evidence ARC tolerates 0.50 seconds of transit
and 0.05 seconds of age rounding. Player counters stay provisional until
confirmed combat spans the session's join grace. On `PLAYER_LOGOUT` the tracker
settles an open pack at its last confirmed event and stores any unexpired
revival deadline as `member.recoveryUntil` in wall-clock seconds. On resume it
restores the remaining grace using the client's current uptime and clears the
deadline. Neither raw events nor uptime values from the pack are restored.
Older reports require no history rewrite.

## Shared session tables

The chat preview and receiver use the same compact syntax in every language.
Each visible message fits 255 bytes, including separators and numbering.
An ordinary first chat message establishes the ordered column list and an
expected row count. The chat filter generates a local `arcreport:` link only
when the viewer and tooltip handler are available. Each chat frame hides
matching continuations only after showing its own link. Other hyperlinks pass
through the existing handler.

For multipart messages, `ARCR1` repeats each submitted continuation once on
the same destination, including the exact whisper target. There is no addon
traffic for single messages or Say. Ordinary text alone can reconstruct the
table. No background packet can create a report or open a window. The receiver
matches sender, route, content tag and part index, tolerates repeats and
out-of-order continuations, and checks the final row count and checksum.
The checksum detects changed text. It cannot certify someone's statistics.
Assembly lasts up to five minutes. The cache holds 24 reports of up to
200 players and is never written to SavedVariables.

See [Data sources and limitations](DATA_AND_LIMITATIONS.md) and
[Readiness checks](READINESS_CHECKS.md) for the public behavior and protocol
freshness rules.

## Distribution boundary

The GitHub repository contains documentation, tests and release tooling. The
installable ZIP contains only the TOC-listed `.lua` modules, `ARC.toc`,
`changelog.txt` and `LICENSE`, all below one `ARC/` directory. The
WoWSims-derived catalog notice is embedded in `Core/ARC_Gear.lua`, so the required
notice remains in the minimal package.
Packaging preserves the runtime subdirectories and accepts only unique ARC Lua
paths in the approved folders (plus root `ARC.lua`). Absolute/traversing paths,
case-colliding entries and symlinked path components are rejected. Unlisted Lua
files and obsolete copies at the root are never included.

See [Release checklist](RELEASE_CHECKLIST.md) for packaging and publishing.

## Main roster

`ARC_CharDB.rosterView` stores `overview` (default) or `pull`. Each render
reuses the same row widgets and a single set of player checks for the verdict,
issue counts, concise reasons and selected player's details. The selection
uses the full roster key. Removing the player or closing the window clears it.
Switching views redraws cached roster data without queuing an inspect,
broadcasting or replying to a ready check. The compact buff counters exclude
offline players and missing aura data. They do not change the pull verdict.

## Session performance and preview isolation

Session combat identity is GUID-first; an unknown GUID is never reassigned by
name to a player. Pet evidence keeps trash detection alive but cannot credit its
owner. Both live and restored encounters guard against missed end events.
The tracker preserves report selection by session identity and renders only
the visible tab. The pull-history
cap still keeps an unrecorded runtime encounter so bosses cannot become trash.
Loot tooltip metadata is cached per exact item link; unresolved entries use a
rotating read budget and delayed retries. Preview uses a separate temporary
roster and pauses raid inspect work, without replacing saved or communicated
live state. It does not stop real session tracking or owner heartbeats.
# Connection-health reporting (1.9.0)

Core samples FPS at most once per second and publishes its interval average plus
guarded Home/World latency reads every 15 seconds. The cached H1 extension follows
F1 in readiness messages: H1^homeMs^worldMs^fps; -1 denotes unavailable values.
Existing sender binding, send throttling and the 255-byte guard still apply.
Older peers ignore trailing fields. Invalid values are discarded, and a report
without H1 clears previous remote health data. Measurements remain in memory.
Only the ARC cell color and its dedicated tooltip consume this data.
