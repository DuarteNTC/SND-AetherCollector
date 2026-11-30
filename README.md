<div align="center">

# ✨ Aether Currents Collector

**Automatically collect every Aether Current in Final Fantasy XIV.**

A [Something Need Doing (SND)](https://github.com/) script that does the hunting for you.

![Game](https://img.shields.io/badge/Game-Final%20Fantasy%20XIV-1f6feb?style=for-the-badge)
![Plugin](https://img.shields.io/badge/Plugin-Something%20Need%20Doing-8957e5?style=for-the-badge)
![Dalamud](https://img.shields.io/badge/Requires-Dalamud-2ea043?style=for-the-badge)

[Features](#-features) • [Installation](#-installation) • [Usage](#-usage) • [Configuration](#%EF%B8%8F-configuration) • [Zones](#%EF%B8%8F-available-zones)

</div>

---

## 📖 Overview

No more hunting for Aether Currents by hand across every zone. Import the script into SND, pick your zones, press play, and let it do the work.

## 🚀 Features

- 🌍 **Collects every Aether Current** in the zones you choose
- 🎯 **Flexible zone selection**: a whole expansion, a single zone, your current zone, or a custom list
- 🐎 **Configurable mount**: use a specific mount or your mount roulette
- ⚔️ **Combat handling**: fights back or dodges when mobs aggro you, using your preferred plugins
- 🧭 **Smart travel**: teleports to a closer aetheryte when it's faster than riding
- ⏭️ **No dead ends**: skips currents that are story-locked or unreachable after a timeout
- 💀 **Death recovery**: can automatically return to your home point
- 📝 **Adjustable logging**: control how much the script prints to the Echo chat

## 📋 Requirements

- Final Fantasy XIV with [Dalamud](https://github.com/goatcorp/Dalamud) installed
- The **Something Need Doing (SND)** plugin installed and enabled
- *(Optional)* A rotation plugin and a dodging plugin, such as **BossMod**, if you want the script to handle combat

## 📦 Installation

> [!NOTE]
> The script only needs to be imported or pasted into SND. No other setup is required.

<details open>
<summary><b>Option 1: Paste the script</b></summary>

1. Open SND in-game.
2. Create a new macro.
3. Copy the contents of the script file from this repository.
4. Paste it into the new macro and save.

</details>

<details>
<summary><b>Option 2: Import the script</b></summary>

1. Open SND in-game.
2. Use SND's import feature to import the script file from this repository.
3. Save the macro.

</details>

## ▶️ Usage

1. Open SND and select the macro you created.
2. Adjust the **Macro Configuration** options (see [Configuration](#%EF%B8%8F-configuration)).
3. Press the **Play** button.
4. Wait while the script collects the Aether Currents.

> [!TIP]
> You can stop the macro at any time with the **Stop** button in SND.

## ⚙️ Configuration

All settings are available in the **Macro Configuration** panel in SND. Every option has a **Reset** button to restore its default value.

### 🗺️ Where to collect

| Option | Description |
| :--- | :--- |
| **Expansion** | Which expansion to collect: Heavensward, Stormblood, Shadowbringers, Endwalker, Dawntrail, or **All expansions**. Ignored if **Zone** or **Zone list** is set. |
| **Zone** | Pick a single zone, **Current zone**, or leave it on **All zones in expansion**. |
| **Zone list** | Optional. Comma-separated zone names. Partial names are accepted (for example `kozama, yak`). Overrides both **Expansion** and **Zone**. |

### 🧭 Travel

| Option | Description |
| :--- | :--- |
| **Mount** | The name of the mount to use, or `mount roulette` to use a random mount. |
| **Use aetheryte teleports?** | Teleports to a closer aetheryte (including the Crystarium aethernet shortcut) when that is faster than riding. |
| **Teleport-only zones** | Comma-separated list of zones that are split into gated sections (gatekeepers). In these zones the script teleports between sections instead of riding. Defaults to `Living Memory`. |

### ⚔️ Combat

| Option | Description |
| :--- | :--- |
| **Fight back when attacked?** | When enabled, the script fights mobs that aggro you instead of ignoring them. |
| **Rotation Plugin** | The plugin used to fight mobs that aggro you. Set to **Any** to use whichever supported plugin is available. |
| **BossMod preset** | Only used when BossMod or BossModReborn is your rotation plugin. The name of the autorotation preset to activate in combat. |
| **Dodging Plugin** | The plugin used to dodge attacks (for example **BossMod**). |

### 🛟 Safety and recovery

| Option | Description |
| :--- | :--- |
| **Return on death?** | Accepts the "return to home point" prompt when you die. If disabled, the script waits for a raise instead. |
| **Seconds before skipping a current** | Gives up on a current after this many seconds (for example when it is story-locked or unreachable). Range: 30 to 900. |

### 📝 Logging

| Option | Description |
| :--- | :--- |
| **Echo logs** | Controls how much the script prints to the Echo chat. |

## 🗺️ Available zones

<details>
<summary><b>Show all zones in the Zone dropdown</b></summary>

<br>

| Expansion | Zones |
| :--- | :--- |
| **Heavensward** | Coerthas Western Highlands, The Dravanian Forelands, The Dravanian Hinterlands, The Churning Mists, The Sea of Clouds |
| **Stormblood** | The Fringes, The Peaks, The Lochs, The Ruby Sea, Yanxia, The Azim Steppe |
| **Shadowbringers** | Lakeland, Kholusia, Amh Araeng, Il Mheg, The Rak'tika Greatwood, The Tempest |
| **Endwalker** | Labyrinthos, Thavnair, Garlemald, Mare Lamentorum, Ultima Thule, Elpis |
| **Dawntrail** | Urqopacha, Kozama'uka, Yak T'el, Shaaloani, Heritage Found, Living Memory |

</details>

## ⚠️ Disclaimer

> [!WARNING]
> This script automates in-game actions and may violate the game's Terms of Service. Use it at your own risk. The author is not responsible for any consequences of using it.

This project is not affiliated with or endorsed by Square Enix.
