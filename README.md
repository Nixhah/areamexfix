# areamexfix

A widget for [Beyond All Reason](https://www.beyondallreason.info/) that improves the area mex command. It
replaces the built-in one, and is used the same way.

- **Order:** visits metal spots by real path distance, for the earliest income, instead of nearest first.
- **Placement:** puts each extractor where the builder has to leave its route the least.
- **Reach:** spots your builders cannot get to are queued last, with a message.

In engine tests, metal arrived 4.3% earlier on average than with BAR's current area mex, and 4.4% earlier than
with paths queued by hand in high-rated 1v1 games. See [RESEARCH.md](RESEARCH.md) for details and limits.

**Status: tested in the headless engine, not yet in real play.**

## Install

Copy `cmd_area_mex_pathing.lua` into `LuaUI/Widgets/` in your BAR data folder, and start a game. For the Linux
flatpak that is `~/.var/app/info.beyondallreason.bar/data/LuaUI/Widgets/`. To go back, delete the file.

Some online games do not allow widgets that control units. The built-in area mex is used there.

## License

GPL v2 or later. Based on BAR's Area Mex by Hobo Joe, Google Frog, NTG, Chojin, Doo, Floris, Tarte, Baldric
and eun-ice.
