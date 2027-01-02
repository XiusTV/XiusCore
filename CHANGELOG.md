# Changelog

## v1.6.0 (2027-01-02)

- Added unified 3-theme engine (`UI/Theme.lua`) supporting Blizzard Modern, Classic 2005, and Modern Dark across the Xius suite with live theme callbacks.
- Added consolidated Blizzard frame mover (`Modules/Mover.lua`), Merchant Restock (`Modules/MerchantRestock.lua`), Square Minimap (`Modules/SquareMinimap.lua`), Quest Timer (`Modules/QuestTimer.lua`), Classic Quest Log skin (`Modules/ClassicQuestLogSkin.lua`), and What's Training (`Modules/WhatsTraining.lua` + data).
- Added GUID-keyed `CharacterKey()` helpers (`Core/Init.lua`) and hardened `Services.lua`, `XiusUISettingsLib.lua`, `Minimap.lua`, and `QualityOfLife.lua` for WoW Forever 1.60.1.

## 1.5.10

### Added
- Optional Vendor Item Search on the Merchant window, with a Quality of Life toggle that applies immediately.
- Built-in Debug module (error grabber and viewer) integrated into XiusCore.
- Forever Game Settings module exposing hidden Forever CVars with original-value backup and restore-on-disable.
- SoundFileID Muter with toggleable sound groups and custom ID list.
- Auto-sell option to keep uncollected Forever transmog appearances.

## 1.5.9

### Added
- Max Graphics is built into Core. Presets, tints, sparkles, and `/xgfx` open from the Max Graphics settings page.

### Changed
- If the old standalone Max Graphics addon is still enabled, Core leaves graphics control with that addon until it is uninstalled.

## 1.5.8

### Changed
- Missing addon settings pages now name the full Xius addon and point to CurseForge, with the name highlighted in the active UI style accent.

## 1.5.7

### Changed
- Avoid settings now live on the Threat Meter page. Search for avoid, threat, or meter still opens that page.

## 1.5.6

### Added
- Shared GPS arrow HUD for navigation waypoints.
- Blizzard Modern and Classic theme helpers for frames, status bars, slots, and title accents.
- Per-unit player debuff cache, including nameplates.
- Shared combat-feed callbacks for kill, XP, honor, and death chat.
- Quality of Life toggle to hide the All Objectives tracker.
- Druid secondary bar now shows energy under the player frame in caster form.
- Shared vendor sell price, money formatting, and item-name cache helpers, plus an optional market-price hook.

### Changed
- Disenchant value tooltips now live outside Core.
- Minimap button middle-click can toggle a companion guide window when that window is loaded.

### Fixed
- Account Gold saves each character's purse from a plain GetMoney() read and retries login zeros for 30 seconds before writing them.
- Chat history window count is read as a plain number.

## 1.5.0

### Added
- Quality of Life minimap button collector that gathers addon minimap icons into one movable X button.
- Collector options for growth layout, buttons per row, main and collected button scale, auto-close, hide X icon, hide addon compartment, reset position, and include/ignore lists.
- Collector slash commands: `/xius buttons` and `/xiusbuttons`.

### Fixed
- Hid the Quest Log collapser automatically while viewing embedded dungeon maps.
- Improved backdrop secret-value guards, Druid mana bar updates, and shared settings caching.

## 1.3.2

### Fixed
- Tooltip SetPoint / anchor-family connection error when Blizzard re-anchors GameTooltip after custom tooltip positioning.
