# Metal Detector 1.0.0

*Beep... beep... **BEEP**.*

A metal detector for **DRAGON QUEST MONSTERS: The Withered World (PC)**. It shows, right under the minimap, how many
**Metal Slimes**, **Liquid Metal Slimes** and **Metal King Slimes** are around you: the monster's little icon and a
count for every kind that is there. No metal nearby, no display. Grab your shovel.

Requires **[Mod Hub](https://github.com/OneCritNick/DQM4-ModHub)** (its main download includes UE4SS v4.0.0).
Please play offline while using mods.

## Installation

1. Install [Mod Hub](https://github.com/OneCritNick/DQM4-ModHub/releases/latest) first, if you don't have it yet.
2. Go to the [latest release](https://github.com/OneCritNick/DQM4-MetalDetector/releases/latest) and download the zip.
3. Open your game directory: right-click the game in your Steam library, then "Manage" -> "Browse local files".
4. Drag and drop the `DragonQuestMonsters4` folder from the zip directly into your game directory (not into any of
   the folders in it). Afterwards this folder exists: `DragonQuestMonsters4\Binaries\Win64\ue4ss\Mods\MetalDetector\`
5. All done. Start the game and go metal hunting.

To uninstall, delete the `MetalDetector` folder again.

## Options

In the Mod Hub menu (**F4**, or **R1 + L3** on a controller):

| Option | |
|---|---|
| Mod active | Detector on / off |
| Size | 75 / 100 / 125 / 150 % |
| Vertical offset | moves the display up (-) or down (+) from its place under the minimap |

## Good to know

* It counts the metal slimes the game has **loaded** around you, so it often beeps before you can see them: the game
  loads monsters further out than it draws them. Your own monsters never count.
* The display hides together with the minimap: in battles, menus and on the map screen.
* Display only: it changes nothing about spawns, battles or your save.
* Full game only (the demo has no metal slimes to detect).
* Something wrong? Open an [issue](https://github.com/OneCritNick/DQM4-MetalDetector/issues) and attach
  `DragonQuestMonsters4\Binaries\Win64\ue4ss\UE4SS.log` (the lines with `[MetalDetector]` tell what it saw).

## Source

A UE4SS Lua mod that registers its options with Mod Hub.

| File | |
|---|---|
| `mod/MetalDetector/Scripts/main.lua` | Mod Hub registration, the update loop (every 30 frames) |
| `mod/MetalDetector/Scripts/md/scan.lua` | counting: the actors that own a `FieldEnemyComponent`, by class (`BP_M000_02_MetalSlime`, `BP_M084_01_HagureMetal`, `BP_M011_01_MetalKing`) |
| `mod/MetalDetector/Scripts/md/hud.lua` | the display: added into the game's minimap widget (`W_FieldMiniMap_01_C`), so it moves and hides with it; the game's 512 px monster icons are scaled down smoothly in render targets at runtime |

No game files are included: everything is taken from your installed game while it runs.
