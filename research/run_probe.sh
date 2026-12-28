#!/bin/bash
# Usage: [BAR_WIDGETS="a.lua b.lua"] run_probe.sh OUT_DIR "Map Name" ["Map Name" ...]
# Runs probe_widget.lua (or the given widgets) in BAR's headless engine, one map at a time (about 20 s each).
# Nothing is written to the BAR data folder: game content is symlinked into OUT_DIR/.data and the
# engine is isolated there. Passing the real folder makes the engine rewrite springsettings.cfg.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
bar=${BAR_DATA:-$HOME/.var/app/info.beyondallreason.bar/data}
engine=$(ls -d "$bar"/engine/recoil_* | sort | tail -1)
mkdir -p "$1"; out=$(cd "$1" && pwd); shift
game=${BAR_GAME:?set BAR_GAME, e.g. "Beyond All Reason test-32368-452d1d6"}
widgets=${BAR_WIDGETS:-$here/probe_widget.lua}
data=$out/.data; mkdir -p "$data/cache"
for d in packages pool maps rapid; do ln -sfn "$bar/$d" "$data/$d"; done
for d in base AI; do ln -sfn "$engine/$d" "$data/$d"; done   # without base/, start scripts fail to parse
for map in "$@"; do
  w=$out/$(echo "$map" | tr -c 'A-Za-z0-9\n' _); mkdir -p "$w/LuaUI/Widgets" "$w/LuaUI/Config"
  cp $widgets "$w/LuaUI/Widgets/"
  cat > "$w/script.txt" <<X
[game]
{
gametype=$game;
mapname=$map;
ishost=1;
hostip=127.0.0.1;
hostport=0;
myplayername=probe;
startpostype=1;
[player0]
{
name=probe;
team=0;
}
[ai0]
{
name=n;
shortname=NullAI;
team=1;
host=0;
}
[team0]
{
teamleader=0;
allyteam=0;
side=Armada;
}
[team1]
{
teamleader=0;
allyteam=1;
side=Armada;
}
[allyteam0]
{
numallies=0;
}
[allyteam1]
{
numallies=0;
}
[modoptions]
{
startmetal=10000;
startenergy=10000;
startmetalstorage=20000;
startenergystorage=20000;
}
}
X
  (cd "$w" && timeout "${BAR_TIMEOUT:-120}" "$engine/spring-headless" --isolation --isolation-dir "$data" --write-dir "$w" "$w/script.txt" > out.log 2>&1) || echo "$map: engine exit $?"
  grep -q '^END' "$w"/LuaUI/Config/*.txt && echo "$map: ok"
done
