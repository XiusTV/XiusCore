# Xius Core

**Xius Core** is the modular foundation hub and Quality of Life toolkit for the **Xius AddOn Suite** in **World of Warcraft: Forever** and **Retail**.

All modular **Xius** addons plug directly into **Xius Core**'s centralized settings window, global frame mover system, profile manager, and shared combat-safe services—while keeping every module lightweight, fast, and optional.

---

## Compatibility

* **World of Warcraft: Forever**
* **World of Warcraft: Retail**

---

## Core Features

* **Unified Settings Workspace (`/xius`):** Movable, resizable, live-searchable dark-mode configuration window that automatically organizes every installed **Xius** addon in one place.
* **Global Frame Mover & Unlock Mode:** Unlock, drag, and position every registered **Xius** HUD element across your screen with a single toggle (`Right-Click` the minimap icon, `/xius unlock`, or click **Unlock Frames**). Automatically re-locks when the window closes.
* **Profile Management:** Instant switching between **Global** (account-wide) and **Per-Character** profiles across the suite.
* **Account-Wide Gold Tracking:** Hover the bag coin display (or run `/xius gold`) to see class-colored gold totals across every character and realm, sorted richest first, with an account total.
* **Enhanced Player Tooltips:** Displays `<Guild Name>` and optional guild rank on player tooltips with custom colors for your guild and other guilds, including throttled background lookups for out-of-range group members.
* **Persistent Chat History:** Saves up to 200 lines per chat window (excluding the Combat Log) across reloads and relogs with clickable item, spell, and trade links preserved.
* **Built-In Addon Usage Profiler:** Live, on-demand memory and CPU table (with search, Xius-suite filter, sorting, garbage collection, and optional Top 15 Game Menu tooltip) that uses zero resources when closed.
* **Opt-In Quality of Life Toolkit:**
  * **Loot & Vendors:** Faster auto-loot (hold `Shift` to bypass), automatic gray-item selling, and automatic repair (personal gold or guild bank first).
  * **Training & Quests:** One-click **Train All** button on class and profession trainers, quest log collapse arrow on the World Map seam, difficulty-colored quest levels, and optional auto-accept/turn-in quests, summons, non-combat resurrections, and cinematic skip confirmations.
  * **Social & Group:** Per-character persistent default group role (Tank / Healer / Damage), whisper-keyword auto-invite (with automatic raid conversion above 5 players), friend/guild auto-accept, stranger duel/pet-duel/guild-invite blocking, and battleground auto-release.
  * **Interface & Combat:** Hide default Blizzard Party & Raid frames (leaving Player, Target, and Focus frames untouched), class-colored unit frame name backgrounds, character-sheet durability readout with repair-cost tooltip, auto-stand/dismount, easy item destroy (`DELETE` auto-fill), red error text hiding, and mount/train emote muting.
* **Combat-Safe & Secret-Value Guarded:** Built with combat-lockdown deferral queues and secret-value protection so UI operations never cause errors or action blocks in combat.

---

## Slash Commands & Controls

| Action | Command / Input |
| :--- | :--- |
| Open / Toggle Settings Window | `/xius` or `Left-Click` Minimap Icon |
| Toggle Frame Movers | `/xius unlock` or `Right-Click` Minimap Icon |
| Lock All Frames | `/xius lock` |
| Open Xius Instances *(if loaded)* | `Middle-Click` Minimap Icon |
| Move Minimap Icon | `Drag` Minimap Icon |
| Print Account Gold Breakdown | `/xius gold` |
| Open Any Module Page Directly | `/xius <module>` *(e.g. `qol`, `tooltip`, `usage`, `gear`, `threat`, `xxp`, `xmark`, `xdead`, `xinst`, `xkill`, `xspell`, `xlayer`, `xgfx`, `xbug`)* |

---

## The Xius AddOn Suite

Install only the modules you want—every addon integrates seamlessly into **Xius Core**:

| AddOn | Command | Description | Links |
| :--- | :--- | :--- | :--- |
| **Xius Core** | `/xius` | Central settings hub, global frame mover, profiles & QoL toolkit | [CurseForge](https://www.curseforge.com/wow/addons/xius-core) \| [GitHub](https://github.com/XiusTV/XiusCore) |
| **Xius Gear Set** | `/xgear` | Equipment sets, slot flyouts, mount/zone/spec auto-swaps & trinket queue | [CurseForge](https://www.curseforge.com/wow/addons/xius-gear-set/) \| [GitHub](https://github.com/XiusTV/XiusGearSet) |
| **Xius Instances** | `/xinst` | Dungeon & raid maps, boss pins, routes, quests & live location tracking | [CurseForge](https://www.curseforge.com/wow/addons/xius-instances/) \| [GitHub](https://github.com/XiusTV/XiusInstances) |
| **Xius It's Dead** | `/xdead` | Active DoT lethal-threshold prediction, bar overlays & portrait kill markers | [CurseForge](https://www.curseforge.com/wow/addons/xius-its-dead/) \| [GitHub](https://github.com/XiusTV/XiusItsDead) |
| **Xius Kill Streak** | `/xkill` | Ten-tier escalating kill streak announcer, banner & audio callouts | [CurseForge](https://www.curseforge.com/wow/addons/xius-kill-streak) \| [GitHub](https://github.com/XiusTV/XiusKillStreak) |
| **Xius Layer Swap** | `/xlayer` | Zone layer detection, layer-hop requests & automated swap hosting | [CurseForge](https://www.curseforge.com/wow/addons/xius-layer-swap/) \| [GitHub](https://github.com/XiusTV/XiusLayerSwap) |
| **Xius Marks Bar** | `/xmark` | Compact raid target marker bar, pull timers, checks & radial wheels | [CurseForge](https://www.curseforge.com/wow/addons/xius-marks-bar) \| [GitHub](https://github.com/XiusTV/XiusMarksBar) |
| **Xius Max Graphics** | `/xgfx` | Granular graphics presets, screen tints & gather/loot sparkles | [CurseForge](https://www.curseforge.com/wow/addons/xius-max-graphics) \| [GitHub](https://github.com/XiusTV/XiusMaxGFX) |
| **Xius Spell Ranks** | `/xspell` | Outdated action-bar spell rank scanner & one-click upgrade review | [CurseForge](https://www.curseforge.com/wow/addons/xius-spell-upgrade) \| [GitHub](https://github.com/XiusTV/XiusSpellUpgrade) |
| **Xius Threat Meter** | `/xthreat` | Live combat threat meter, aggro alerts & out-of-combat ability estimator | [CurseForge](https://www.curseforge.com/wow/addons/xius-threat-meter) \| [GitHub](https://github.com/XiusTV/XiusThreatMeter) |
| **Xius XP/Rep Tracker** | `/xxp` | HUD XP/reputation card, quest-log predictions & session telemetry | [CurseForge](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker) \| [GitHub](https://github.com/XiusTV/XiusXPTracker) |
| **Xius Debug** | `/xbug` | Clean Lua error, secret-value & combat-taint capture viewer | [CurseForge](https://www.curseforge.com/wow/addons/xius-debug) \| [GitHub](https://github.com/XiusTV/XiusDebug) |

---

## Author & Links

* **Author:** Xius
* **GitHub:** [github.com/XiusTV](https://github.com/XiusTV)
* **Twitch:** [twitch.tv/xiustv](https://www.twitch.tv/xiustv)

*Built with AI-assisted development workflows.*
