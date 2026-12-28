# areamexfix: agent instructions

## Goal

Build a widget for [Beyond All Reason](https://www.beyondallreason.info/) (BAR) that improves the
**area mex** command by doing better metal extractor pathing: given the builders and a circle, choose
the order (and assignment) of mexes that gets them built with less walking and earlier income.

Read [RESEARCH.md](RESEARCH.md) first. It covers how the current command works, what upstream already
fixed, what was measured, and which improvements are worth making.

## Rules

- **Never push** or otherwise change the remote. The user does all pushes.
- Work in this folder. Exception granted by the user for this repo: you may access the Beyond All
  Reason files on this computer, even though they are outside `~/code`:
  - `~/.var/app/info.beyondallreason.bar` (flatpak data: packages, maps, engine, logs, widgets)
  - `/var/lib/flatpak/app/info.beyondallreason.bar` (the installed launcher)
- Treat the BAR data folder as read only unless the user asks for an install. It holds their settings,
  replays and other widgets.
- This repo is public. Keep names, emails, chat logs, replays and absolute home paths out of it.

## Facts that are easy to get wrong

- **Upstream moves fast.** Check the live `luaui/Widgets/cmd_area_mex.lua` in
  `beyond-all-reason/Beyond-All-Reason` before designing anything; it was reworked in December 2026.
- **Reading the installed game:** it is a rapid package, not plain files. `packages/*.sdp` is a gzipped
  index (name length byte, name, 16-byte md5, 4-byte crc, 4-byte size) into `pool/xx/rest-of-md5.gz`.
- **Engine Lua numbers are 32-bit floats.** Integers are exact only up to 2^24. This silently breaks
  things like random number generators and packed keys.
- **User widgets are sandboxed.** They can write only under `LuaUI/Config/` and `LuaUI/Widgets/`.
- **Replacing the built-in widget:** use a different name and set `replaces = "Area Mex"` in `GetInfo`,
  so the original comes back if ours is removed. Keep providing `WG.areamex.setAreaMexType`, which the
  build menus call, and `handler = true`, which adding the command button needs.
- **Reuse `WG.resource_spot_builder` and `WG.resource_spot_finder`** for spots, legal placements,
  upgrades and issuing orders. Do not reimplement them.
- Games with the `allowuserwidgets` or `allowunitcontrolwidgets` options off will not run this widget.

## Testing

- Pure ordering logic should be testable outside the game. Upstream's
  `spec/luaui/Widgets/cmd_area_mex_spec.lua` shows how to mock the widget environment.
- `research/run_probe.sh` runs the real engine headless without touching the BAR folder. Never point
  the engine's data dir at the real folder: it rewrites `springsettings.cfg`.
- One headless run took about 30 s and up to 6 GB of memory on the largest map. Check free memory
  before running two at once; three at once probably exhausted a 15 GB machine.
- Say clearly what was tested headless, what was tested in game, and what was not tested.

## License

GPL v2 or later, matching the BAR widget this derives from. Keep the original authors credited in
`GetInfo` when code is taken from it.
