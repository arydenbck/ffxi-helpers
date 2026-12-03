#!/bin/sh
# Runs every BattleMod test. Needs texlua (Lua 5.3). Paths are hard-coded to /home/claude/bm.
cd "$(dirname "$0")"
for t in t_sets t_player_info t_actions t_bugs t_misc t_filters t_bench; do
  echo "=== $t"; texlua $t.lua 2>&1 | grep -v "xml file created"
done
