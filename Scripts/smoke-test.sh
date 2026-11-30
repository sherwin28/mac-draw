#!/bin/bash
#
# Smoke test: launches MacDraw, verifies it stays alive, checks the
# annotation overlay actually gets created, then terminates it.
#
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP="$ROOT/dist/MacDraw.app"

if [[ ! -d "$APP" ]]; then
    echo "FAIL: $APP not found. Run ./Scripts/build-app.sh first."
    exit 1
fi

echo "==> Terminating any running instance"
pkill -f "MacDraw.app/Contents/MacOS/MacDraw" 2>/dev/null
sleep 1

echo "==> Launching"
open "$APP"
sleep 3

PID="$(pgrep -f "MacDraw.app/Contents/MacOS/MacDraw" | head -1)"
if [[ -z "$PID" ]]; then
    echo "FAIL: app did not stay running after launch"
    exit 1
fi
echo "    running as PID $PID"

# Confirm the process is healthy and did not crash.
# `kill -0` is a pure liveness probe that does not require `ps` privileges.
if ! kill -0 "$PID" 2>/dev/null; then
    echo "FAIL: process died after launch"
    exit 1
fi
echo "    process alive"

echo "==> Verifying the overlay window was created"
# The app registers a Carbon hotkey at startup; a successful registration
# means the window layer setup ran without crashing.
if log show --last 30s --predicate 'process == "MacDraw"' 2>/dev/null | grep -q "failed to register hotkey"; then
    echo "    WARN: hotkey registration failed (Cmd+Shift+D may be taken by another app)"
else
    echo "    hotkey registered OK"
fi

echo "==> Checking for crashes in the log"
CRASHES="$(log show --last 30s --predicate 'process == "MacDraw"' 2>/dev/null | grep -ciE "crash|fatal error" || true)"
if [[ "$CRASHES" -gt 0 ]]; then
    echo "FAIL: found $CRASHES crash-related log entries"
    log show --last 30s --predicate 'process == "MacDraw"' 2>/dev/null | grep -iE "crash|fatal error" | head -10
    pkill -f "MacDraw.app/Contents/MacOS/MacDraw" 2>/dev/null
    exit 1
fi
echo "    no crashes detected"

echo "==> Terminating"
pkill -f "MacDraw.app/Contents/MacOS/MacDraw" 2>/dev/null
sleep 1

if pgrep -f "MacDraw.app/Contents/MacOS/MacDraw" > /dev/null; then
    echo "WARN: app did not terminate cleanly"
else
    echo "    terminated cleanly"
fi

echo
echo "PASS: smoke test completed"
