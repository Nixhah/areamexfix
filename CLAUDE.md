# areamexfix: agent instructions

## Goal

Build a widget for [Beyond All Reason](https://www.beyondallreason.info/) (BAR) that improves the
**area mex** command by doing better metal extractor pathing: given the builders and a circle, choose
the order, placement and assignment of mexes that gets them built with less walking and earlier income.
Where each mex sits on its spot matters to the user as much as the order: it is a main reason that queueing
by hand used to be better.

The widget is in `cmd_area_mex_pathing/`, laid out as [BAR-widgets](https://github.com/beyond-all-reason/BAR-widgets)
wants it: widget, README, `manifest.json`, `cover.png`. For a release, raise `version` in `GetInfo` and the manifest, and
`last_updated` (by one second for small fixes). The cover is a screenshot by the user. The author is "Nixha"; the GitHub
account is "Nixhah" only because the other name was taken.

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
- **Work next to BAR's Area Mex, do not replace it.** BAR-widgets' reviewers object to shadowing base game widgets, as
  copies go stale. Ours has layer 0, handles the order in `CommandNotify` before BAR's (layer 1) sees it, and leaves the
  button, hotkey and menus to it. `tests/sandbox/together.py` checks that.
- **Reuse `WG.resource_spot_builder` and `WG.resource_spot_finder`** for spots, legal placements,
  upgrades and issuing orders. Do not reimplement them.
- **Unit control can be off** (`allowunitcontrolwidgets`, seen in about a quarter of duels). Keep `control = true`; BAR's
  Area Mex then does the work. Do not look for ways around the setting.

## Testing

- Pure ordering logic should be testable outside the game. Upstream's
  `spec/luaui/Widgets/cmd_area_mex_spec.lua` shows how to mock the widget environment.
- `tests/race_widget.lua` checks the search, legality and overlaps, then races ours against BAR's. Run it with
  `BAR_WIDGETS="cmd_area_mex_pathing/cmd_area_mex_pathing.lua tests/race_widget.lua" BAR_TIMEOUT=170 research/run_probe.sh OUT "Map"`
  and read it with `tests/summarise.py OUT`. Rerun it after any change to ordering or placement.
- `tests/sandbox/` runs the whole widget in plain Lua 5.1 with real map layouts, without the engine and with hardly any
  memory. Use it first. `smoke.py` covers unusual situations, `whole.py` compares versions with BAR.
- `groups.py` there tests mixed selections, `line.py` drawing a line. How it looks and feels can only be checked by the user in the game.
- **Test large areas too.** Players draw areas with 20 mexes; early tests stopped at 9 and missed a weak spot.
- **Do not use the `nocost` cheat in tests:** it makes building instant and inflates every result. The runner
  gives large starting resources instead. Check that a T1 mex takes about 20 s.
- Tune on the race maps and keep the replay paths for judging the result.
- Harness traps: above about 80x speed orders lag by seconds, repeated `remove` cheats get lost, and an order
  is occasionally lost ("no orders arrived"). Map debris on a spot is only there for the first run. Rerun before
  blaming the widget.
- `research/run_probe.sh` runs the real engine headless without touching the BAR folder. Never point
  the engine's data dir at the real folder: it rewrites `springsettings.cfg`.
- **Run one engine at a time.** Each takes 3 to 6 GB, and the user works and plays on this machine. Wait for 7 GB
  available, and kill your own engine if less than about 1.8 GB is left. Keep maps and results out of `/tmp`,
  which is in memory; `.local/` is ignored by git.
- Say clearly what was tested headless, what was tested in game, and what was not tested.

## License

GPL v2 or later, matching the BAR widget that parts are from. Its authors are credited at the top of the widget and in the
READMEs. Keep that. The `author` field is the user's choice.
