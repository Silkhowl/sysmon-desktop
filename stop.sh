#!/usr/bin/env bash
# stop.sh - Ferma l'istanza attiva di SysMon Desktop

set -u

RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}/sysmon-desktop"
PID_FILE="$RUNTIME_DIR/conky.pid"

if [ -f "$PID_FILE" ]; then
    pid=$(cat "$PID_FILE" 2>/dev/null || true)
    if [ -n "${pid:-}" ] && kill -0 "$pid" 2>/dev/null; then
        kill "$pid" 2>/dev/null || true
        echo "SysMon Desktop fermato (PID $pid)."
    else
        echo "Nessun processo attivo trovato per PID $pid."
    fi
    rm -f "$PID_FILE"
else
    echo "SysMon Desktop non sembra in esecuzione."
fi
