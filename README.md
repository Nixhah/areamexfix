# areamexfix

Source, tests and measurements of **Area Mex Pathing**, a widget for
[Beyond All Reason](https://www.beyondallreason.info/): draw a line, and your constructors build every metal extractor
along it on a fast route.

![A line being drawn, with the metal spots it takes](cmd_area_mex_pathing/cover.png)

- [What it does and how to use it](cmd_area_mex_pathing/README.md)
- [How it works, and what was measured](RESEARCH.md)

## Install

Copy the folder `cmd_area_mex_pathing` into `LuaUI/Widgets/` in your BAR data folder and start a game. For the Linux
flatpak that is `~/.var/app/info.beyondallreason.bar/data/LuaUI/Widgets/`. To go back, delete it.

## Layout

| Folder | Contents |
|---|---|
| `cmd_area_mex_pathing/` | The widget, as submitted to [BAR-widgets](https://github.com/beyond-all-reason/BAR-widgets) |
| `tests/` | Tests in the headless engine, and in `sandbox/` without it |
| `research/` | Tools for the measurements and the comparison with replays |

## License

GPL v2 or later. Parts are from BAR's Area Mex by Hobo Joe, Google Frog, NTG, Chojin, Doo, Floris, Tarte, Baldric and
eun-ice.
