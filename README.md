# Zoom Control

A World of Warcraft addon that sets your max camera zoom distance and moves the camera between zoom steps you choose. You no longer need `/console cameraDistanceMaxZoomFactor 3.34`.

Zoom levels are a percent of the game's normal max camera distance:

| Level | Distance                         |
| ----- | -------------------------------- |
| 0%    | first person                     |
| 50%   | 7.5 yards                        |
| 100%  | 15 yards (the game's normal max) |
| 334%  | 50 yards                         |

## Features

- A small movable bar: `[-] 100% [+] [Reset]`
- **+ / -** change the percentage to the next step and move the camera there
- **Reset** sets the percentage to 100% (you can change this) and moves the camera there
- **Keybinds** under **Esc → Options → Keybindings → AddOns → Zoom Control** for:
  - **Zoom out (next step)**
  - **Zoom in (previous step)**
  - **Reset zoom**
- You cannot zoom out further than the selected percentage (even with the mouse wheel)
- Your own zoom steps (default: `25, 50, 75, 100, 150, 200, 250, 300, 334`)
- Re-applied automatically every time you log in
- A settings page under **Esc → Options → AddOns → Zoom Control**, which you can also open by right-clicking the bar

## Install

Download this repo and copy the `ZoomControl` folder into the AddOns folder of your game version, for example:

```
World of Warcraft/_retail_/Interface/AddOns/ZoomControl
World of Warcraft/_classic_era_/Interface/AddOns/ZoomControl
```

Restart the game fully so it sees the new addon.

## Slash commands (`/zoom` or `/zc`)

| Command                                | What it does                                                          |
| -------------------------------------- | --------------------------------------------------------------------- |
| `/zoom`                                | Show the current zoom and help                                        |
| `/zoom +` / `/zoom -`                  | Zoom out / in to the next step (`/zoom out` and `/zoom in` also work) |
| `/zoom reset`                          | Zoom to the reset level (100% by default)                             |
| `/zoom 75`                             | Set max zoom and move camera to an exact level                        |
| `/zoom steps 25 50 75 100 150 200 334` | Set your own steps (commas or spaces)                                 |
| `/zoom resetvalue 100`                 | Change what Reset zooms to                                            |
| `/zoom show` / `hide`                  | Show or hide the bar                                                  |
| `/zoom lock` / `unlock`                | Lock or unlock the bar's position                                     |
| `/zoom config`                         | Open the settings page                                                |

Bare numbers under 10 are read as the game's factor, so `3.34` means 334% and `0.5` means 50%. Add a `%` to mean a percent, for example `5%`.

## Notes

- Each game version has its own limit (Retail stops at 260%, Classic at 50 yards). If you pick a higher level, the camera stops at the limit and the addon tells you.
- The `## Interface` line in `ZoomControl.toc` covers the current clients. After a patch, get the new number with `/run print((select(4, GetBuildInfo())))`.

## License

MIT. See [LICENSE](LICENSE).
