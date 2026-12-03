# Changes Panoply Suite made to Polestar

This folder holds Polestar v0.4.2.1 (revision 4e1cd84), a guide engine by the Polestar authors, licensed under the
GNU General Public License, version 3 (GPL-3.0-only). Its licence texts are in `PanoplySuite/Licenses/GuideEngine/`
(`LICENSE`, `LICENSE-EXCEPTION.md`, `THIRD_PARTY.md`) and in the folders here that carry their own.

Panoply Suite (Ostrowski Holdings LLC) ships Polestar repackaged inside its own folders and, since the date below,
with the files listed below modified. This file is the notice of those modifications that section 5(a) of the GPL-3.0 asks for. The
modified files stay under the GPL-3.0, as does the rest of Polestar.

## Modified files

### 2026-11-18, Panoply Suite 0.9.7: `Polestar/Quests/Party.lua` (party sync trimmed)

Polestar's party sync sends hidden add-on messages to the other members of your party who run it. Panoply Suite
now shares less through it. Two kinds of message are no longer sent, and are no longer kept or shown when a party
member sends them:

- `2D|` "what you did": the quests you handed in on the guide steps around your current step.
- `2B|` Boosted Rest: how much Boosted Rest time you have left.

What changed in the code:

- `sendDone`, `sendRest` and `onRest` return at once, so neither message is ever sent or put on a timer.
- In `onAddonMessage`, a `2D|` or `2B|` message from a party member is still recognised as a valid Polestar
  message (the member counts as running Polestar, and a party member on an unmodified Polestar causes no error),
  and then nothing of it is stored. So the party panel shows no Boosted Rest for a member, and "already done" is
  no longer given as the reason a member lacks a quest on the strength of that message.
- A short comment under the file's header says the copy is modified.

Everything else in the party sync is as Polestar released it: the hello (Polestar version), quest IDs and counts,
the guide and step you are on (with the guide pack and its version), the sync request and its answer, and your
level, XP percent, class, race and Polestar version.

Why: Panoply Suite shares only guide, step, level, XP percent, class, race and version (plus the
quest IDs and counts the sync needs) with the party.

Every changed place is between two marker lines, so the change can be read, or taken out again, exactly:

    -- PANOPLY PATCH BEGIN (party-trim, 0.9.7): <why>
    ...
    -- PANOPLY PATCH END

Deleting every line from a `PANOPLY PATCH BEGIN` line to its `PANOPLY PATCH END` line gives back Polestar's file.
No Polestar licence notice, copyright line or credit was changed or removed.

### 2026-11-18, Panoply Suite 0.9.7: `Polestar/Core/Update.lua` (no version hello to the guild or by whisper)

Polestar tells other players which version it is, so that it can say when a newer release is out. It does that in
three ways: with your party through the party sync, with your guild (a hidden add-on message at login, and an
answer to a guild member on an older release), and with strangers (a hidden add-on whisper to a player of your
faction you target or mouse over, and an answer to such a whisper). Panoply Suite keeps the first and has taken out
the other two. These messages are no longer sent, and are no longer listened to when someone else sends them:

- `1H|<version>` on the guild channel: the guild hello.
- `1Y|<version>` on the guild channel: the answer to a guild member's hello.
- `PSV1?<version>` by whisper: the version probe.
- `PSV1=<version>` by whisper: the answer to a probe.

What changed in the code:

- `guildOn` and `probeOn` answer no at once, so the hello, its answer, the probe and its answer are never due,
  whatever the settings `party.share` and `update.probe` say.
- `sendTo`, the one function in the file that sends (it sends only to the guild or by whisper), returns at once
  without sending.
- `Update.Probe` returns at once: the game is not asked whether a player can be whispered, and no player's name
  is written to the saved data.
- `Update.Listen` returns at once, so nothing is registered: not the guild channel, not whispers, not the target
  or mouseover events. `onGuild` and `onWhisper` also return at once, so a hello, an answer or a probe from
  someone else is dropped unread: no version heard that way is kept or believed.
- A short comment under the file's header says the copy is modified.

Everything else in the file is as Polestar released it. In particular the version exchange with your party is
untouched: `Quests/Party.lua` still sends your Polestar version to your party and still passes a party member's
version to `Update.NotePeer`, so the notice that a newer release is out still works from a party member (and from
Polestar Client's file). The setting `update.probe` is still there and now changes nothing.

Why: Panoply Suite's owner decided that the version may be shared with your party only. Switching the setting
`update.probe` off stopped the whisper to strangers but not the guild hello and its answer, which went out whenever
party sharing was on and the player was in a guild.

The changed places are marked the same way, with their own name:

    -- PANOPLY PATCH BEGIN (no-guild-hello, 0.9.7): <why>
    ...
    -- PANOPLY PATCH END

Deleting every line from a `PANOPLY PATCH BEGIN` line to its `PANOPLY PATCH END` line gives back Polestar's file.
No Polestar licence notice, copyright line or credit was changed or removed.

### 2026-11-18, Panoply Suite 0.9.7 in-game hotfix: no text that names another add-on (11 files)

Polestar's settings named another quest add-on in three places a player can see: the help line of "Hide the game's
quest tracker", and the title, label and help of the Integrations section that shows Polestar's turn-in steps in that
add-on's tracker (that section is there only while the add-on is installed). Panoply Suite now words them without the
name, in English and in the nine languages:

| Setting | Now |
|---|---|
| help of "Hide the game's quest tracker" | "...professions, as some quest add-ons can. Not with the gamepad interface." |
| Integrations section title | "Quest tracker add-on" |
| its setting's label | "Show planned turn-ins in its tracker" |
| its setting's help | "Completed quests in that add-on's tracker show their Polestar turn-in step. ..." |

What changed in the code, file by file:

- `Polestar_Options/QoL/Options.lua` (in Polestar 0.3.7.2 this was `Polestar/QoL/Options.lua`; 0.4.2 moved the settings into
  the `Polestar_Options` folder): after Polestar's `C.hideQuestTracker`, a block wraps it so the setting it returns
  carries the reworded help. The setting itself (key `qol.hideQuestTracker`, what it does) is unchanged.
- `Polestar_Options/UI/GuideOptions.lua` (0.4.2 moved the Integrations section's registration here): just before
  Polestar's own `register` call for the Integrations section, a block wraps `ns.RegisterOptions` (which `register`
  calls) for that one call: it puts Polestar's function back at once, swaps the section title, label and help for the
  reworded ones and registers through Polestar's function. The setting (off by default), the check that the add-on is
  installed, and every hook on its tracker are unchanged.
- `Polestar_deDE/Interface.lua`, `Polestar_esES/Interface.lua`, `Polestar_esMX/Interface.lua`,
  `Polestar_frFR/Interface.lua`, `Polestar_koKR/Interface.lua`, `Polestar_ptBR/Interface.lua`,
  `Polestar_ruRU/Interface.lua`, `Polestar_zhCN/Interface.lua`, `Polestar_zhTW/Interface.lua` (in
  `PanoplySuite_Languages/`): two blocks each. After the old lines, a block clears the three old entries (`= nil`)
  and adds the four reworded ones in that language.
- A short comment at the top of each block says why.

Polestar's own lines are kept as written: the code that only looks for the add-on and is never shown (its file and
module names, the setting key, the installed check and its hooks), the data-source letters in `Polestar/Lookup/Codex.lua`
(never shown) and comments. Credits and licence files are not shown in the game and are not changed.

Why: Panoply Suite's owner wants no player-visible text that names another add-on (0.9.7 in-game check). 0.9.9.8: the
marker line below was reworded so it does not name the add-on either; the blocks are otherwise the same.

These blocks are marked with their own name:

    -- PANOPLY CHANGE BEGIN (0.9.7 hotfix: no other add-on named)
    ...
    -- PANOPLY CHANGE END

As with the blocks above, deleting every line from a `PANOPLY CHANGE BEGIN` line to its `PANOPLY CHANGE END` line gives
back Polestar's file byte for byte. No Polestar licence notice, copyright line or credit was changed or removed.

### 2026-11-29, Panoply Suite 0.9.9.8 hotfix: no line that names another quest add-on (19 files)

Panoply Suite's owner wants no mention of that other quest add-on anywhere in Panoply Suite, not only in what a player
sees. Since this hotfix no shipped line of this copy names it, comments and texts no longer used included, apart from
the code that looks for that add-on while the game runs (the global and module names it gives itself, its add-on name in
the installed check and in the load event) and the key of the saved setting (`routePlan` setting, never renamed). The
licence, credit and data-source files are unchanged.

How: each such line of Polestar's is reworded in place, one line for one line, and ends with a marker:

    ... (PANOPLY SWAP <id>)

Polestar's own line for each `<id>` is kept with Panoply Suite's tools (not shipped), and the bundle check puts every
such line back before it compares the file with Polestar's release, so the check still proves that nothing else changed.
Line numbers do not move.

- `Polestar/UI/TrackerTurnIns.lua` (shipped under this name: Polestar's file name held the other add-on's name; the
  name of the table it makes, `ns.TrackerTurnIns`, changed the same way, also in `Polestar_Options/UI/GuideOptions.lua`
  and in the file lists): 13 comment lines reworded (superseded on 2026-12-01, below).
- `Polestar_Options/UI/GuideOptions.lua`: two comment lines, and the three lines that register the Integrations
  section, reworded to the texts the 0.9.7 hotfix used (section title "Quest tracker add-on", label "Show planned
  turn-ins in its tracker", and its help). The 0.9.7 wrapper block in this file is gone: it is no longer needed.
- `Polestar_Options/QoL/Options.lua`: the help line of "Hide the game's quest tracker" reworded to the 0.9.7 text; the
  0.9.7 wrapper block in this file is gone.
- `Polestar/UI/Report.lua`, `Polestar/QoL/QoL.lua`, `Polestar/QoL/Toggles.lua`, `Polestar/Core/GatherData.lua`: one
  comment each, reworded.
- `Polestar/Lookup/Codex.lua`: the name of one data-source letter (`q`), which nothing shows or compares, is `questdb`.
- `Polestar_deDE/Interface.lua`, `Polestar_esES/Interface.lua`, `Polestar_esMX/Interface.lua`,
  `Polestar_frFR/Interface.lua`, `Polestar_koKR/Interface.lua`, `Polestar_ptBR/Interface.lua`,
  `Polestar_ruRU/Interface.lua`, `Polestar_zhCN/Interface.lua`, `Polestar_zhTW/Interface.lua`: the three lines that
  held the old texts now hold the 0.9.7 hotfix's reworded texts in that language. Of the two 0.9.7 blocks, the first is
  gone and the second keeps only the section title.

### 2026-12-01, Panoply Suite 0.9.9.8: no hook into another add-on's tracker, and no setting for it (2 files)

Panoply Suite's owner removed that integration (Dec 1 2026). Two files change, each by swapped lines (the same marker as
above; Polestar's own lines are kept with Panoply Suite's tools, and the bundle check puts them back before it compares
the file with Polestar's release):

- `Polestar/UI/TrackerTurnIns.lua`: the whole body of the file is one swapped line. The file still loads (it is still in
  every list) and now does nothing: it creates no table, registers no setting default, listens for no event and calls
  no other add-on.
- `Polestar_Options/UI/GuideOptions.lua`: the Integrations section that held the turn-ins setting is one swapped line
  (a comment). A value an older version saved for that setting is never read and never changed. The comment of the
  header that named the removed file is reworded.

### 2026-11-29, Panoply Suite 0.9.9.8 hotfix: a cancelled travel point really lets go (`Polestar/Nav/Journey.lua`, `Polestar/Nav/Nav.lua`)

Reset, `/way clear all` and arrival must take off the travel line and the game's map pin even when a hold
(the corpse or the Spirit Healer) is sitting on top of that travel point. As Polestar released it, `API.Cancel`
only dropped the override while it was still the visible target, and a later Unhold could put the pin back.

What changed in the code:

- `API.Cancel` in `Polestar/Nav/Journey.lua` drops our override whenever we still own it, even if a hold is
  the visible target, and asks `Nav.ReleaseIf` to drop that named override only.
- `Nav.ReleaseIf` in `Polestar/Nav/Nav.lua` is new: it clears the override only when it is the one we named,
  so a hold on top cannot bring the travel point back on Unhold. `Nav.ReleaseTarget` is unchanged.
- A short comment under each file's header says the copy is modified.

Everything else in those files is as Polestar released it.

Every changed place is between two marker lines, so the change can be read, or taken out again, exactly:

    -- PANOPLY PATCH BEGIN (travel-clear, 0.9.9.8): <why>
    ...
    -- PANOPLY PATCH END

Deleting every line from a `PANOPLY PATCH BEGIN` line to its `PANOPLY PATCH END` line gives back Polestar's file.
No Polestar licence notice, copyright line or credit was changed or removed.

### 2026-12-01, Panoply Suite 0.9.9.8: the settings window at large text on a short screen (`Polestar/Theme/Widgets.lua`, `Polestar_Options/UI/Options.lua`)

At 1.3x text on a 1024x668 screen the settings window drew a sidebar name of two lines over the next row, cut the page's
subtitle and title, showed its search wording cut short, and stood partly past the top of the screen.

What changed in the code:

- `Polestar/Theme/Widgets.lua`: a sidebar row whose name takes two lines is as tall as those lines (`navRow` sets
  `item.psRowH`, `navRowH` reads it); the page subtitle's box holds the two lines it shows (`fitLines`); the search box
  falls back to the plain word "Search" when no longer wording fits; a page title still too long for its room steps its size
  down to fit (`W.FitText`, to 0.75).
- `Polestar_Options/UI/Options.lua`: the window's height leaves room for its 20 px soft shadow above and below
  (`sizeBounds`), a window that does not fit above the centre opens centred, and the sidebar's "More below" nudge is
  named for Panoply Suite's layout check (`NavScroll.panoplyMoreBelow`).
- A short comment under each file's header says the copy is modified.

Every changed place is between `PANOPLY PATCH BEGIN (approvals-0729 ...)` and `PANOPLY PATCH END` lines, so it can be read,
or taken out again, exactly. Everything else in those files is as Polestar released it.

### 2026-12-02, Panoply Suite 0.9.9.8: the settings window in every language at large text on a short screen (`Polestar/Theme/Widgets.lua`)

At 1.3x text on a 1024x668 screen some translations did not fit the settings window: in German the footer's "Move frames"
ran into the profile button; in Spanish a page title and a sidebar name were cut; in French the search box's shortest wording
was cut; in Russian the last tabs ran past the window; in Chinese the "Beta" chip reached the sidebar's "More below" chevron.

What changed in the code:

- Footer: when the buttons' names do not fit side by side, buttons with an icon show the icon alone (the left side's last
  first), with the name as the tooltip; with room enough every name shows again.
- Search box: a box too narrow for even its shortest wording shows its magnifier alone, never a cut wording.
- Tabs: names that do not fit the row at the least padding step their size down together, to 0.7 of it.
- Sidebar: a name that would need three lines steps its size down (to 0.6 of it) until it takes two; a page title too long for
  its room steps down to half of its size (was 0.75).
- Version line: the stage chip is left out when it would reach the "More below" chevron's place.
- Sidebar: it shows whole rows only; a row the top or bottom edge of the list would cut in half is not shown until the
  scroll brings it whole (two small marked changes: the scroll update, and the flag on the sidebar list).

Every changed place is between `PANOPLY PATCH BEGIN (release-0998 ...)` (or the approvals-0729 blocks above, widened) and
`PANOPLY PATCH END` lines. Everything else in the file is as Polestar released it.

<!-- polestar_update.py: generated section begin (do not edit by hand) -->
## Marked changes in this copy, file by file

Polestar v0.4.2.1 (revision 4e1cd84). 79 marked changes in 23 files (written by hand for the 0.9.9.8 hotfix on 2026-11-29, updated 2026-12-02; the bundle check counts the same):

| File | Marked changes |
|---|---|
| `Polestar/Core/GatherData.lua` | 1 |
| `Polestar/Core/Update.lua` | 8 |
| `Polestar/Lookup/Codex.lua` | 1 |
| `Polestar/Nav/Journey.lua` | 2 |
| `Polestar/Nav/Nav.lua` | 2 |
| `Polestar/QoL/QoL.lua` | 1 |
| `Polestar/QoL/Toggles.lua` | 1 |
| `Polestar/Quests/Party.lua` | 6 |
| `Polestar/Theme/Widgets.lua` | 12 |
| `Polestar/UI/TrackerTurnIns.lua` | 1 |
| `Polestar/UI/Report.lua` | 1 |
| `Polestar_Options/QoL/Options.lua` | 1 |
| `Polestar_Options/UI/GuideOptions.lua` | 2 |
| `Polestar_Options/UI/Options.lua` | 4 |
| `Polestar_deDE/Interface.lua` | 4 |
| `Polestar_esES/Interface.lua` | 4 |
| `Polestar_esMX/Interface.lua` | 4 |
| `Polestar_frFR/Interface.lua` | 4 |
| `Polestar_koKR/Interface.lua` | 4 |
| `Polestar_ptBR/Interface.lua` | 4 |
| `Polestar_ruRU/Interface.lua` | 4 |
| `Polestar_zhCN/Interface.lua` | 4 |
| `Polestar_zhTW/Interface.lua` | 4 |
<!-- polestar_update.py: generated section end -->

## Renamed throughout (2026-11-25, Panoply Suite 0.9.9.5)

Since Panoply Suite 0.9.9.5 every file of Polestar's that holds text (`.lua`, `.toc`, `.xml`, `.json`) is modified in
one more way, and every folder and file is stored under a new name: Polestar's own name is replaced by a name of
Panoply Suite's. This was done so that the copy inside Panoply Suite shares no folder name, saved-data name, global
name, frame name, slash command or hidden-message prefix with the Polestar add-on itself (a player can have both
installed, and neither overwrites the other), and so that nothing a player sees in the game carries a name that is not
the add-on they installed. It changes no behaviour of the code other than the names it uses.

The renames, applied in this order to every line of those files:

| In Polestar's release | In this copy |
|---|---|
| `https://discord.gg/polestar` | `https://github.com/panoplyhub/panoply-suite#readme` |
| `https://github.com/fitzforge/polestar` | `https://github.com/panoplyhub/panoply-suite` |
| `Interface\AddOns\Polestar\` (also written with doubled backslashes) | `Interface\AddOns\PanoplySuite\GuideEngine\PanoplyGuide\` |
| `Polestar` | `PanoplyGuide` |
| `polestar` | `panoplyguide` |
| `POLESTAR` | `PANOPLYGUIDE` |

So, for example: the folders `Polestar`, `Polestar_Nav` and `Polestar_deDE` are `PanoplyGuide`, `PanoplyGuide_Nav` and
`PanoplyGuide_deDE` (inside `PanoplySuite/GuideEngine/` and `PanoplySuite_Languages/`); the global table `Polestar` is
`PanoplyGuide`; the saved data `PolestarDB`, `PolestarCharDB`, `PolestarRecorderDB` and `PolestarRecorderCharDB` is
`PanoplyGuideDB`, `PanoplyGuideCharDB`, `PanoplyGuideRecorderDB` and `PanoplyGuideRecorderCharDB`; the commands
`/polestar` and `/polestarrec` are `/panoplyguide` and `/panoplyguiderec`; the key-binding names `POLESTAR_...` are
`PANOPLYGUIDE_...`; the hidden add-on message prefixes `Polestar` and `PolestarT1` are `PanoplyGuide` and
`PanoplyGuideT1` (so this copy's party sync talks to other copies of Panoply Suite 0.9.9.5 or later, not to the Polestar
add-on or to earlier Panoply Suite versions); the file `Media/Map/medallion-polestar.tga` is
`Media/Map/medallion-panoplyguide.tga`. The three web addresses that pointed players to Polestar's project for help,
bug reports and new versions point to Panoply Suite's, because a problem in this modified copy is Panoply Suite's to
answer, not Polestar's authors'.

Polestar's short command words `/pole`, `/ps` (as Polestar registers it) and `/psrec` are not registered by this copy:
they are the Polestar add-on's own words, and a player may run that add-on beside Panoply Suite. No file of Polestar's
was edited for it; Panoply Suite's loader (`PanoplySuite/Core/Bundle.lua`, `B.OwnCommands`) takes the words back out
after Polestar's files have run, and leaves `/panoplyguide` and `/panoplyguiderec`.

What was not renamed: any Lua comment line that carries a copyright notice (kept exactly as Polestar's authors wrote
it), and every licence, credit and data-source file (`LICENSE`, `LICENSE-DATA.txt`, `CREDITS.md`, the font licences;
`PanoplySuite/Licenses/GuideEngine/` holds Polestar's `LICENSE`, `LICENSE-EXCEPTION.md` and `THIRD_PARTY.md`), which
are byte for byte Polestar's. Pictures, fonts and sounds are unchanged; only their folder (and for one file, its name)
differs. No licence notice, copyright line or credit was changed or removed.

Undoing the renames (the table read right to left, in the same order, on every line that is not a copyright comment
line) and the packaging gives back Polestar's file exactly; Panoply Suite's build checks that for every file against
the sha256 of Polestar's release.

## Folders of Polestar's release that are not included (Panoply Suite 0.9.9)

Panoply Suite carries Polestar 0.4.2 without these folders of its release: `Polestar_Arcade`, `Polestar_Experimental`,
`Polestar_Looks`, `Polestar_SkinAPI` and the ten `Polestar_Skin_*` folders. No file of Polestar's code was edited to leave
them out: Polestar looks for these folders when it needs them and runs without them (the list is in
`tools/update_polestar_engine.py`, `EXCLUDED_FOLDERS`). Every other folder of the release is included.

## Everything else is unchanged

Apart from the files above and the renames listed above, every file here is Polestar's v0.4.2.1 release unchanged, except
for the packaging that lets it load from inside Panoply Suite's folders. That packaging is described at the top of
`tools/update_polestar_engine.py` in Panoply Suite's source: each Lua file is wrapped on its first and last line,
and the paths to Polestar's pictures, fonts and sounds point at their new folder.

Polestar's own source is at https://github.com/fitzforge/polestar. Its licence texts are in
`PanoplySuite/Licenses/GuideEngine/`, and the full credits are in `PanoplySuite/NOTICE.md`.
