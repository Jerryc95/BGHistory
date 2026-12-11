# Warpath

**Warpath** (formerly BGHistory) is a lightweight World of Warcraft addon that keeps a history of every battleground you play: wins and losses, win rate and streaks, killing blows, honorable kills, deaths, honor and match length. It also tracks your record against each class, in battlegrounds and world PvP. You can view it per battleground, for one character or for your whole account.

Works on **WoW: Forever** and **retail**.

## Using it

- Type `/warpath` (or `/bgh`), click the minimap button, or pick Warpath from the addons menu by the minimap.
- Pick a battleground on the left, or **All Battlegrounds**.
- The top table compares this character with your whole account. The grey numbers are per-game averages.
- **Recent matches** lists your latest games. Hover a row for damage, healing and other details. Tick **All characters** to include your alts.
- After each match, a one-line summary appears in chat.

### Vs. class

The **Vs. class** tab shows your killing blows on each class, your deaths to it, and the ratio. One set of columns is for the class you're playing (all your mages, say), the other for all your characters. Pick **All PvP**, **World PvP**, or a battleground on the left.

- Counting starts with version 2.1. Older matches don't have this data.
- In the open world, kills and killers come straight from the game.
- In battlegrounds the game hides both from addons, so Warpath works them out: from your target and nearby enemy nameplates for kills, and from the death recap for deaths. Keep enemy nameplates on for the best results. What it can't work out is listed as **Not identified**.
- If something else finishes you off (a pet, a fall, a guard), the last player who hit you gets the kill.

| Command | What it does |
| --- | --- |
| `/warpath` or `/bgh` | Open or close the window |
| `/bgh vs` | Open the window on **Vs. class** |
| `/bgh minimap` | Show or hide the minimap button |
| `/bgh announce` | Turn the end-of-match chat summary on or off |
| `/bgh debug` | Show what the game reported for the last match, and how class tracking is doing |
| `/bgh debug on` / `off` | Print that automatically after every match |
| `/bgh reset` | Delete all recorded data (asks first) |

## Upgrading from 1.x

Version 1 kept running totals of which faction won each battleground. The first time each character logs in with 2.0, those totals are converted into wins and losses based on the character's faction and shown alongside new games. The old account-wide totals stay in your saved variables untouched.

## Installing

Copy the `BGHistory` folder into the `Interface/AddOns/` folder of that game version, for example `World of Warcraft/_retail_/Interface/AddOns/` for retail. Forever has its own version folder next to `_retail_`.

The folder keeps the old name, `BGHistory`. Don't rename it: the game stores saved data by folder name, so your history would disappear from the addon.

## Development

Offline tests run the addon against a mocked WoW API (needs [LuaJIT](https://luajit.org/), e.g. `brew install luajit`):

```bash
luajit tests/run.lua
```
