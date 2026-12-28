# areamexfix

A widget for [Beyond All Reason](https://www.beyondallreason.info/) that improves the area mex command. It
replaces the built-in one, and is started the same way.

## Use

With constructors selected, start area mex as usual (Z twice), then:

| Do | To |
|---|---|
| Drag a line | Make mexes along it, in the direction you draw, up to 600 to either side |
| Scroll while dragging | Change that distance. It is remembered |
| Click | Take every spot within that distance |
| Alt-drag | Draw the usual circle |
| Hold shift | Add to the queue |
| Press another mouse button or escape while dragging | Cancel |

All of this works on the minimap too, except that scrolling zooms the minimap there, and a click does nothing.

## What it does better

- **Order:** visits metal spots by real travel time, for the earliest income, instead of nearest first.
- **Placement:** puts each extractor where the builder has to leave its route the least,
  and not on top of trees or rocks it would have to clear first.
- **Direction:** along a line, the route starts where you started drawing and hardly ever doubles back.
- **Reach:** each constructor only gets the spots it can get to, with a message about the others. In a mixed group,
  bots, vehicles and planes each get their own route.

In engine tests, metal arrived 3.1% earlier on average than with BAR's current area mex (median 1.5%), and 1.8%
earlier than with paths queued by hand in high-rated 1v1 games. See [RESEARCH.md](RESEARCH.md) for details
and limits.

**Status: tested in the headless engine, not yet in real play.**

## Install

Copy `cmd_area_mex_pathing.lua` into `LuaUI/Widgets/` in your BAR data folder, and start a game. For the Linux
flatpak that is `~/.var/app/info.beyondallreason.bar/data/LuaUI/Widgets/`. To go back, delete the file.

Some online games do not allow widgets that control units. The built-in area mex is used there.

## License

GPL v2 or later. Based on BAR's Area Mex by Hobo Joe, Google Frog, NTG, Chojin, Doo, Floris, Tarte, Baldric
and eun-ice.
