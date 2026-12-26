# Xius Core

> Central settings hub, shared services, and Quality of Life toolkit for the Xius addon suite.

## Overview

**Xius Core** is the foundation addon for the Xius suite. It provides one dark-mode settings window, a global frame unlock/mover system, profile switching, and shared combat-safe services that other Xius modules plug into.

Install Core first, then enable only the companion modules you want. Every module opens from the same `/xius` workspace.

## Features

- **Unified settings workspace** — Movable, resizable, searchable dark-mode config window that lists every installed Xius addon in one place
- **Global frame unlock** — Unlock and drag registered Xius HUD frames together (`/xius unlock`, **Unlock Frames**, or right-click the minimap icon); frames re-lock when you close unlock mode
- **Profile management** — Switch between account-wide and per-character profiles across the suite
- **Shared services** — Lazy combat-safe helpers other Xius addons use (inventory/spec caches, tooltip bus, combat gate, secret-value guards, zone/roster buses, vendor sell cache, optional market-price hook, and more)
- **Account gold tracker** — Hover the bag coin display (or run `/xius gold`) for class-colored gold totals across characters and realms
- **Class QoL** — Class tools under `/xius class`, starting with a Druid mana bar in forms, an energy bar in caster form, and the five-second rule
- **Persistent chat history** — Keeps recent chat lines across reloads/relogs (Combat Log excluded), with clickable links preserved
- **Addon usage profiler** — On-demand memory/CPU table with search, suite filter, sorting, and garbage collection (idle when closed)
- **Optional Quality of Life toolkit**
  - Loot & vendors: faster auto-loot, auto-sell grays, auto-repair
  - Training & quests: Train All, quest log collapse on the map, difficulty-colored quest levels, optional auto-accept/turn-in and related helpers
  - Social & group: default role, whisper-keyword invites, friend/guild auto-accept, stranger invite/duel blocking, battleground auto-release
  - Interface & combat: hide Blizzard party/raid frames, hide the All Objectives tracker, class-colored name backgrounds, durability readout, auto-stand/dismount, easy destroy, error-text hiding, mount/train emote muting
  - Minimap buttons: collect addon minimap icons into one movable X button, with layout, scale, auto-close, include/ignore, and slash commands
- **Minimap / compartment access** — Left-click opens settings; right-click toggles frame unlock

## Slash Commands

Primary command: `/xius` (aliases: `/xiuscore`, `/xc`)

| Command | Action |
| :--- | :--- |
| `/xius` | Open or toggle the settings window |
| `/xius unlock` | Unlock registered Xius frames for dragging |
| `/xius lock` | Lock all frames |
| `/xius gold` | Print the account gold breakdown |
| `/xius buttons` | Open minimap button collector options. `/xiusbuttons help` lists collector commands |
| `/xius <module>` | Jump straight to a module page (examples: `qol`, `tooltip`, `usage`, `class`, `gear`, `threat`, `xxp`, `xmark`, `xdead`, `xkill`, `xspell`, `xgfx`, `xbug`) |

Left-click the minimap icon to open settings. Right-click to unlock frames. Drag the icon to reposition it.

## Dependencies

Standalone foundation addon. No other Xius modules are required.

Optional companion modules (install only what you need):

| Addon | Command | Focus |
| :--- | :--- | :--- |
| [Xius Debug](https://github.com/XiusTV/XiusDebug) | `/xbug` | Lua error / taint viewer |
| [Xius Gear Set](https://github.com/XiusTV/XiusGearSet) | `/xgear` | Gear sets, flyouts, automation |
| [Xius It's Dead](https://github.com/XiusTV/XiusItsDead) | `/xdead` | DoT kill prediction overlays |
| [Xius Kill Streak](https://github.com/XiusTV/XiusKillStreak) | `/xkill` | Kill streak announcer |
| [Xius Marks Bar](https://github.com/XiusTV/XiusMarksBar) | `/xmarks` | Raid marks and pull timers |
| [Xius Max Graphics](https://github.com/XiusTV/XiusMaxGFX) | `/xgfx` | Graphics presets and sparkles |
| [Xius Spell Upgrade](https://github.com/XiusTV/XiusSpellUpgrade) | `/xspell` | Action-bar spell rank upgrades |
| [Xius Threat Meter](https://github.com/XiusTV/XiusThreatMeter) | `/xthreat` | Group threat meter |
| [Xius Tooltip](https://www.curseforge.com/wow/addons/xius-tooltip) | `/xtt` | Unit & item tooltips, Gear Rating, talents, and bars |
| [Xius XP/Rep Tracker](https://github.com/XiusTV/XiusXPTracker) | `/xxp` | XP, reputation, and session HUD |

## Compatibility

Built for **WoW Forever**.

## More from Xius

- **[Xius Tooltip](https://www.curseforge.com/wow/addons/xius-tooltip):** Classic unit and item tooltips with Gear Rating, class borders, and docked bars.
- **[Xius Threat Meter](https://www.curseforge.com/wow/addons/xius-threat-meter):** Lightweight aggro tracking.
- **[Xius XP & Rep Tracker](https://www.curseforge.com/wow/addons/xius-xp-and-reputation-tracker):** Session progress monitoring.
- **[Xius Marks Bar](https://www.curseforge.com/wow/addons/xius-marks-bar):** Compact raid marking.
- **[Xius Max Graphics](https://www.curseforge.com/wow/addons/xius-max-graphics):** Engine optimization tool.
- **[Xius Kill Streak](https://www.curseforge.com/wow/addons/xius-kill-streak):** Combat performance announcements.
- **[Xius It's Dead](https://www.curseforge.com/wow/addons/xius-its-dead):** DoT lethality and TTK tracker.
- **[Xius Gear Set](https://www.curseforge.com/wow/addons/xius-gear-set):** Quick equipment set manager.
- **[Xius Spell Upgrade](https://www.curseforge.com/wow/addons/xius-spell-upgrade):** Action bar spell rank upgrade alerts.
- **[Xius Debug](https://www.curseforge.com/wow/addons/xius-debug):** Developer diagnostic utility.

## Author

**Xius** ([Twitch](https://www.twitch.tv/xiustv) | [GitHub](https://github.com/XiusTV))
