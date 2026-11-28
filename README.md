# Zoom Control

A World of Warcraft addon that sets the max camera distance (`cameraDistanceMaxZoomFactor`) for you, so you don't have to type `/console cameraDistanceMaxZoomFactor 3.34`.

Values are shown as percent: **100% = 1.0**, **334% = 3.34**.

## Features

- A small movable bar: `[-] 334% [+] [Reset]`
- **+ / -** move to the next or previous zoom step
- **Reset** goes to 100% (you can change this)
- Your own zoom steps (default: `100, 150, 200, 250, 300, 334`)
- The last value you picked is put back every time you log in
- A settings page under **Esc → Options → AddOns → Zoom Control**, which you can also open by right-clicking the bar

## Install

Download this repo and copy the `ZoomControl` folder into the AddOns folder of your game version, for example:

```
World of Warcraft/_retail_/Interface/AddOns/ZoomControl
World of Warcraft/_classic_era_/Interface/AddOns/ZoomControl
```

Restart the game fully so it sees the new addon.

## License

MIT. See [LICENSE](LICENSE).

## Slash commands (`/zoom` or `/zc`)

| Command | What it does |
| --- | --- |
| `/zoom` | Show the current value and help |
| `/zoom +` / `/zoom -` | Next / previous step |
| `/zoom reset` | Go to the reset value (100% by default) |
| `/zoom 250` or `/zoom 2.5` | Set an exact value |
| `/zoom steps 100 150 200 260 334` | Set your own steps (commas or spaces) |
| `/zoom resetvalue 100` | Change what Reset goes to |
| `/zoom show` / `hide` | Show or hide the bar |
| `/zoom lock` / `unlock` | Lock or unlock the bar's position |
| `/zoom config` | Open the settings page |

Numbers of 10 or less are read as the raw factor, so `3.34` and `334` mean the same thing.

## Notes

- Each game version has its own cap (Retail stops at 2.6). If you ask for more, the addon tells you the value the game actually used.
- The `## Interface` line in `ZoomControl.toc` covers the current clients. After a patch, get the new number with `/run print((select(4, GetBuildInfo())))`.
