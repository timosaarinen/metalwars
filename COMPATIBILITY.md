# Client compatibility and first live check

Research date: **19 November 2026**. MetalWars targets **World of Warcraft:
Forever 1.60.1, Interface 16001**. This scaffold has been checked against exported
API definitions; that is not an in-game compatibility certification.

## What the sources establish

| Item | Evidence and implementation consequence |
| --- | --- |
| Interface `16001` | Present in Deadly Boss Mods' published TOC [1]. Confirm the installed client with `/dump GetBuildInfo()` before changing our TOC. |
| Modern API family | The exported Forever UI contains `C_Spell`, `C_SpellBook`, `C_UnitAuras`, duration objects, and secret-value restrictions [2–5]. Use those APIs, even though Forever's gameplay resembles Classic. |
| Flavor detection | Current DBM detects `WOW_PROJECT_CAMELOT`, with numeric fallback `18` [1]. Early-beta claims that Forever always reports the Mainline project ID are not a reliable current detector. |
| Reference build | The source export was refreshed on 18 November for `1.60.1.70959`, according to its maintainer [2]. The export itself does not embed that build number; the maintainer reads it from the client's `.build.info`. |
| Installation folder | WowUp's source defines `_forever_` and identifies Forever by its install folder [6]. Use Battle.net's installation-location command to find the actual installation. |

The intended file layout after extracting the download is:

```text
World of Warcraft/_forever_/Interface/AddOns/MetalWars/MetalWars.toc
```

Restart the client after first installing the addon. When updating it, replace
the `MetalWars` addon folder; settings belong to WoW's `WTF` directory. Avoid
an extra nesting level such as `AddOns/MetalWars/MetalWars/MetalWars.toc`.

### Why there is no Classic-global compatibility layer

Forever's modern namespaces are the target. Falling back indiscriminately to
Classic-era globals such as `GetSpellInfo` or `UnitAura` would imply support for
different return shapes and restriction rules without testing them. It would
also conceal the absence of an expected Forever capability. Missing APIs should
produce an unavailable feature or a diagnostic, not an invented replacement.
Supporting another WoW flavor can be a separate, tested change.

## Cooldown display without reading restricted values

Blizzard's exported definitions document these signatures [3–4]:

```lua
C_Spell.GetSpellCooldownDuration(spellID, ignoreGCD) -- LuaDurationObject or nil
cooldown:SetCooldownFromDurationObject(duration, clearIfZero)
```

For a spell already confirmed as learned by
`C_SpellBook.IsSpellKnown(spellID)`, the display path is:

```lua
local duration = C_Spell.GetSpellCooldownDuration(spellID, true)
if duration then
    cooldown:SetCooldownFromDurationObject(duration)
else
    cooldown:Clear()
end
```

`true` requests a duration without the global cooldown. The native widget
renders the opaque duration object. Do not compare or calculate its remaining
time, inspect the widget to infer hidden readiness, or save restricted values.
Production callers should check capability availability and handle API errors
without interrupting the rest of the addon. A failed display is unavailable;
it does not establish that a spell is ready.

## Spell ring

The ring uses `C_Spell.SpellHasRange` to exclude spells without a range
threshold and requires a public `true` from
`C_Spell.IsSpellInRange(spellID, "target")`. A ready icon also requires public
usability from `C_Spell.IsSpellUsable`. The cooldown widget displays the duration
object with the global cooldown excluded. The texture receives the duration
object's active flag through the native alpha setter without inspecting it in
Lua. The spellbook supplies learned ranks and localized names.
[Spell definitions][range-api] and [spellbook definitions][spellbook-api].

[range-api]: https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/SpellDocumentation.lua#L878-L892
[spellbook-api]: https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/SpellBookDocumentation.lua

**No cooldown durations are hardcoded.** For example, Blizzard's Forever
paladin notes change Lay on Hands from one hour to twenty minutes [7]. The
client, learned rank, and current talents determine the display.

## Crowd-control escape prompt

The escape prompt reads the player's active loss-of-control entries from
[`C_LossOfControl`][loc-api]. It uses a small set of spell IDs to distinguish
mechanics that share a loss-of-control type and identifies equipped PvP
trinkets by their on-use spell. [BreakFree's Forever data notes][breakfree-data]
document the on-use spell IDs and the distinction between all-purpose
trinkets and class-specific Insignias. A prompt requires readable readiness
from the client. The addon leaves restricted cooldowns unknown.

[loc-api]: https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/LossOfControlDocumentation.lua
[breakfree-data]: https://www.curseforge.com/wow/addons/breakfree/files/9365914

## Paladin seal and aura indicators

Paladins see a blinking red **SEAL** warning on an attackable target when no
seal is active. While a seal is active, a small white timer shows its remaining
seconds and grows during the last five. A grey `?` means the seal state is
unknown.

A blinking red **AURA** warning appears when the character knows an aura but none
is active. The active aura appears as a big translucent letter inside the spell
ring, at its own clock position: D for Devotion, R for Retribution, C for
Concentration, Sh, Fr and Fi for the resistance auras, and Sa for Sanctity. Neither warning shows while the player is dead. Aura ranks
are found by name, in the same way as seal ranks.

A ticker refreshes both indicators ten times a second, because `UNIT_AURA`
payloads can be secret and are then ignored. The rules below apply to auras as
well as seals.

**Out of combat the indicator reads auras.** The client marks
`C_UnitAuras.GetAuraDataByIndex` as `SecretWhenUnitAuraRestricted` [5], so a
scan of every buff loses its verdict as soon as one unrelated buff is
restricted. The indicator therefore queries each seal directly with
`C_UnitAuras.GetPlayerAuraBySpellID` and `GetAuraDataBySpellName`. Both return
results only for auras the client allows as public (`RequiresNonSecretAura`).
Absence of a seal is shown only if all of these conditions hold:

- `C_Secrets.ShouldSpellAuraBeSecret` returns a public `false` for every seal
  ID being checked [9].
- The ID list includes every learned rank. Ranks are found in the spellbook by
  the localized seal name.
- Every lookup returns a public `nil`.

A readable aura also teaches the seal's full duration. The duration is saved per
seal name in `MetalWarsDB.sealDurations`.

**In combat, aura data is restricted, so the indicator reads none.** It counts down
from the last expiration it read before combat, using `GetTime`. If an aura read fails
out of combat, it keeps that estimate in the same way. The player's own
`UNIT_SPELLCAST_SUCCEEDED` events keep the estimate current:

- A public seal spell ID restarts the timer with the learned duration. If the
  duration has not been learned yet, 30 seconds is used.
- A restricted spell ID is ignored if `C_Secrets.ShouldUnitSpellCastBeSecret`
  shows that seal casts stay public. Otherwise it makes the state unknown.
- An aura cast sets the current aura.
- Death clears the seal. The aura state becomes unknown until the next read.

Judgement does not consume a seal in Forever [7], so it does not affect the
estimate. A seal dispelled or an aura cancelled in combat goes unnoticed until
combat ends.

`/mw status` reports the current state and its source. Every status change and
every player cast is written to a bounded diagnostic log of 500 lines with at
most 200 bytes each. The log is saved in `MetalWarsDB` and printed with
`/mw dump`. A failed refresh clears the text instead of leaving a stale warning
or timer on screen.

## Quest box

The quest box reads `C_QuestLog` and `C_SuperTrack` [9]. It shows one quest:
the super-tracked quest, else the last quest named by `QUEST_WATCH_UPDATE` or
`QUEST_ACCEPTED`, else the first watched quest, else the first quest in the log.

Blizzard's `ObjectiveTrackerFrame` resets its collapsed state on every load. The
box therefore hides the tracker instead, through a post-hook on `OnShow`. The
tracker holds secure quest-item buttons, so the box hides or restores it only out
of combat, and catches up when combat ends. `/mw quest blizzard` keeps the
tracker visible beside the box.

## WSG and flag information

`GetInstanceInfo()` exposes the instance ID as its eighth result. Check the
instance type as well as the ID. The HUD checks for `pvp` and WSG instance
**489**. The minimap uses the current UI map ID and samples the reported flag
position via `C_PvP.GetBattlefieldFlagPosition`. Compare the marker with the
actual flag across both factions, including while the flag is dropped. Missing
or unreadable coordinates clear the marker. The preview uses sample positions.

## Level-19 warrior and paladin toolkit

These are candidate IDs for the early WSG toolkit, not a promise that every
character has trained every ability. Resolve names and icons through the client
and show only learned spells; rank availability and cooldowns remain client
data.

| Warrior | ID | Paladin | ID |
| --- | ---: | --- | ---: |
| Charge | 100 | Blessing of Freedom | 1044 |
| Hamstring | 1715 | Hammer of Justice | 853 |
| Shield Bash | 72 | Purify | 1152 |
| Disarm | 676 | Lay on Hands | 633 |
| Bloodrage | 2687 | Blessing of Protection | 1022 |
| Defensive Stance | 71 | Divine Protection, ranks 1 / 2 | 498 / 5573 |

Warrior guidance should keep shield and stance requirements visible. Paladin
guidance should distinguish Freedom from immunity and Purify from higher-level
Cleanse. Avoid copying a Classic rotation guide wholesale: Blizzard documents
Forever-specific changes to Judgement, Seal of Fury, and Holy Strike [7].
Consecration is explicitly learned at level 20 in that source, so it is outside
this level-19 starter scope. Pummel, Execute, Divine Shield, and Flash of Light
are also outside the intended starter list; no generic max-level rotation is
implied.

## First live test checklist

- **Installation and reload:** enable Lua errors with
  `/console scriptErrors 1`, log in with only MetalWars enabled, record
  `/dump GetBuildInfo()`, and check load, `/reload`, saved positions, and settings.
- **Warrior:** use a level-19 warrior with the relevant trained spells. Check
  learned-only icons, client-localized names, Charge and Bloodrage cooldown
  sweeps, stance changes, and shield-dependent tooltips. Test both outside and
  inside combat; confirm that the addon never casts or changes targets.
- **Paladin:** verify the same display behavior for Freedom, Hammer of Justice,
  Purify, and Lay on Hands. Check both trained Divine Protection ranks where
  applicable. Ensure cooldown display follows the client and does not substitute
  a hardcoded Classic duration.
- **Spell ring:** on a level-10 Mage, cross the range boundaries of Fireball,
  Frostbolt and Fire Blast and compare with Blizzard's action bar. Cast Fire
  Blast in range and check that the countdown replaces the icon until it is
  ready. Check low mana, target clearing, and layout settings across reload.
  Repeat on Warrior, Druid, Paladin and Hunter, including stance, form and
  minimum-range behavior where applicable.
- **WSG detection:** enter a 10–19 match, record `/dump GetInstanceInfo()`, check
  automatic panel visibility, and leave/re-enter. Ensure manual panel access
  still works outside the detected instance.
- **Escape prompt:** duel on an Undead with Will of the Forsaken and an
  equipped PvP trinket. Check fear with the racial ready and on cooldown,
  then stun, Polymorph, Sap, a root, silence and disarm. Check item swaps,
  cooldown recovery, effect removal and death. Repeat with a non-Undead and
  in WSG to verify which cooldowns and loss-of-control types remain public.
- **Seal indicator:** on a level-19 Paladin, target an enemy without a seal,
  then cast each learned seal, including lower ranks. Check the warning, the
  countdown and its removal in and out of combat and inside WSG. Recast a seal
  in combat and compare the estimated timer with Blizzard's buff timer. Record
  `/mw status` and `/dump C_Secrets.ShouldAurasBeSecret()` with
  `/dump C_Secrets.ShouldSpellAuraBeSecret(20154)` each time.
- **Quest box:** accept, progress, complete and abandon quests. Super-track
  another quest from the map. Check that Blizzard's tracker stays hidden after
  reloads, Edit Mode and combat, and that quest-item buttons still work after
  `/mw quest blizzard`.
- **Flag position:** observe pickup, death/drop, return, capture, and a UI reload
  while carrying. Compare the minimap with Blizzard's map and a known flag
  location. Check that the marker clears when coordinates become unavailable.
- **Flagstack interruption:** start and pause a game, then enter combat, take
  damage, die, receive a WSG objective announcement, and change zones. Check
  that interruption pauses the game and relinquishes its input immediately;
  returning to safety must not silently resume it. Check normal WoW movement,
  chat, Escape, close/reopen, score persistence, and deliberate resume.
- **Secret-value resilience:** repeat the cooldown and minimap checks during an
  actual PvP encounter with Lua errors enabled. If an API is blocked, the rest
  of the addon and WoW controls must continue to function.

Record the exact client build, addon commit, class, locale, observed result,
and any Lua error in a GitHub issue. A successful offline test or API-source
review cannot replace these live checks.

## Source references

1. Deadly Boss Mods, pinned revision `fe2708e6d1280633060c08092c2d5db03647f576`:
   [TOC](https://github.com/DeadlyBossMods/DeadlyBossMods/blob/fe2708e6d1280633060c08092c2d5db03647f576/DBM-Core/DBM-Core.toc)
   and [flavor detection](https://github.com/DeadlyBossMods/DeadlyBossMods/blob/fe2708e6d1280633060c08092c2d5db03647f576/DBM-Core/modules/objects/GameVersion.lua).
2. Exported Blizzard Forever UI, pinned revision `0723e3af9e304e1fee7e34c45f97d666d14dfc6d`:
   [export provenance and version](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/README.md),
   [function index](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/index/Forever/functions.txt),
   and [event index](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/index/Forever/events.txt).
3. Blizzard's exported [spell API definitions](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/SpellDocumentation.lua).
4. Blizzard's exported [cooldown widget API definitions](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/FrameAPICooldownDocumentation.lua).
5. Blizzard's exported [unit aura API definitions](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/Forever/BlizzardInterfaceCode/Interface/AddOns/Blizzard_APIDocumentationGenerated/UnitAuraDocumentation.lua).
6. WowUp, pinned revision `2edf395096d8e1780f6deeec9a47b2ab5fd9c745`:
   [installation-folder constants](https://github.com/WowUp/WowUp/blob/2edf395096d8e1780f6deeec9a47b2ab5fd9c745/wowup-electron/src/common/constants.ts)
   and [client identification](https://github.com/WowUp/WowUp/blob/2edf395096d8e1780f6deeec9a47b2ab5fd9c745/wowup-electron/app/services/warcraft/warcraft-platform.mac.ts).
7. Blizzard, [World of Warcraft: Forever Class Deep Dives — Paladin](https://news.blizzard.com/en-gb/article/24302099/world-of-warcraft-forever-class-deep-dives-paladin).
8. Blizzard, [Combat Philosophy and Addon Disarmament in Midnight](https://news.blizzard.com/en-us/article/24246290/combat-philosophy-and-addon-disarmament-in-midnight).
   This explains the design of secret values; the Forever API export above is
   the evidence that the restrictions exist in the target client.
9. Blizzard's exported [function index with secret predicates](https://github.com/reckhou/WoWBlzCode/blob/0723e3af9e304e1fee7e34c45f97d666d14dfc6d/index/Forever/functions.txt),
   including `C_Secrets.ShouldSpellAuraBeSecret`.
