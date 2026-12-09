# BGHistory

**BGHistory** is a lightweight World of Warcraft addon that keeps a history of every battleground you play: wins and losses, win rate and streaks, killing blows, honorable kills, deaths, honor and match length. You can view it per battleground, for one character or for your whole account.

Works on **WoW: Forever** and **retail**.

## Using it

- Type `/bgh` (or `/bghistory`), click the minimap button, or pick BGHistory from the addons menu by the minimap.
- Pick a battleground on the left, or **All Battlegrounds**.
- The top table compares this character with your whole account. The grey numbers are per-game averages.
- **Recent matches** lists your latest games. Hover a row for damage, healing and other details. Tick **All characters** to include your alts.
- After each match, a one-line summary appears in chat.

| Command | What it does |
| --- | --- |
| `/bgh` | Open or close the window |
| `/bgh minimap` | Show or hide the minimap button |
| `/bgh announce` | Turn the end-of-match chat summary on or off |
| `/bgh debug` | Show what the game reported for the last match |
| `/bgh debug on` / `off` | Print that automatically after every match |
| `/bgh reset` | Delete all recorded matches (asks first) |

## Upgrading from 1.x

Version 1 kept running totals of which faction won each battleground. The first time each character logs in with 2.0, those totals are converted into wins and losses based on the character's faction and shown alongside new games. The old account-wide totals stay in your saved variables untouched.

## Installing

Copy the `BGHistory` folder into the `Interface/AddOns/` folder of that game version, for example `World of Warcraft/_retail_/Interface/AddOns/` for retail. Forever has its own version folder next to `_retail_`.

## Development

Offline tests run the addon against a mocked WoW API (needs [LuaJIT](https://luajit.org/), e.g. `brew install luajit`):

```bash
luajit tests/run.lua
```
