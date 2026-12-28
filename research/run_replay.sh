#!/bin/bash
# Usage: run_replay.sh OUT_DIR REPLAY.sdfz
# Plays a replay headless with record_widget.lua. It needs the engine and game version the replay was made
# with, and its map installed. The BAR data folder is only read. Run one at a time: they share a port.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
bar=${BAR_DATA:-$HOME/.var/app/info.beyondallreason.bar/data}
engine=$(ls -d "$bar"/engine/recoil_* | sort | tail -1)
mkdir -p "$1"; out=$(cd "$1" && pwd); id=$(basename "$2" .sdfz)
data=$out/.data; w=$out/$id; mkdir -p "$data/cache" "$w/LuaUI/Widgets" "$w/LuaUI/Config"
for d in packages pool maps rapid; do ln -sfn "$bar/$d" "$data/$d"; done
for d in base AI; do ln -sfn "$engine/$d" "$data/$d"; done
cp "$here/record_widget.lua" "$w/LuaUI/Widgets/"; cp "$2" "$w/$id.sdfz"
cd "$w"; timeout 170 "$engine/spring-headless" --isolation --isolation-dir "$data" --write-dir "$w" "$w/$id.sdfz" > out.log 2>&1 || true
tail -1 LuaUI/Config/orders.txt | grep -q '^END' && echo "$id: ok"
