#!/usr/bin/env bash
# Runs the gdUnit4 test suites headless. Uses $GODOT (path to the Godot binary).
set -u
cd "$(dirname "$0")"
GODOT="${GODOT:-godot}"
TESTS="${1:-res://tests}"

"$GODOT" --headless --path . --import > /dev/null 2>&1 || true
# --remote-debug tcp://127.0.0.1:0 keeps the interactive debugger from blocking;
# the harmless "unable to connect" lines it causes are filtered out.
"$GODOT" --headless --path . -s -d --remote-debug tcp://127.0.0.1:0 \
  res://addons/gdUnit4/bin/GdUnitCmdTool.gd -a "$TESTS" --ignoreHeadlessMode -c 2>&1 \
  | grep -Ev 'remote port number must be|Remote Debugger: Unable to connect|at: connect_to_host|at: create_tcp'
code=${PIPESTATUS[0]}
"$GODOT" --headless --path . --quiet -s res://addons/gdUnit4/bin/GdUnitCopyLog.gd -a "$TESTS" > /dev/null 2>&1 || true
exit $code
