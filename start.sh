#!/usr/bin/env bash
# start.sh - Launcher portabile di SysMon Desktop per diversi Window Manager (X11 & Wayland)

set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
METRICS_SCRIPT="$BASE_DIR/bin/sysmon_metrics.sh"
CLOCK_LUA="$BASE_DIR/lua/clock.lua"
TEMPLATE="$BASE_DIR/conky.conf.template"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}/sysmon-desktop"
GENERATED_CONF="$RUNTIME_DIR/conky.conf"
PID_FILE="$RUNTIME_DIR/conky.pid"

mkdir -p "$RUNTIME_DIR"
chmod +x "$METRICS_SCRIPT"

if ! command -v conky >/dev/null 2>&1; then
    echo "Errore: 'conky' non è installato." >&2
    echo "Installalo con il tuo package manager (es. Debian/Ubuntu: sudo apt install conky-all)" >&2
    exit 1
fi

# Termina eventuale istanza precedente
if [ -f "$PID_FILE" ]; then
    old_pid=$(cat "$PID_FILE" 2>/dev/null || true)
    if [ -n "${old_pid:-}" ] && kill -0 "$old_pid" 2>/dev/null; then
        kill "$old_pid" 2>/dev/null || true
        sleep 0.3
    fi
    rm -f "$PID_FILE"
fi

# Rilevamento Display Server e Window Manager / DE
SESSION_TYPE="${XDG_SESSION_TYPE:-}"
if [ -z "$SESSION_TYPE" ]; then
    if [ -n "${WAYLAND_DISPLAY:-}" ]; then
        SESSION_TYPE="wayland"
    else
        SESSION_TYPE="x11"
    fi
fi

DESKTOP="${XDG_CURRENT_DESKTOP:-${DESKTOP_SESSION:-unknown}}"
WM_OVERRIDE="${1:-}"
[ "$WM_OVERRIDE" = "--wm" ] && WM_OVERRIDE="${2:-}"
TARGET_WM="${WM_OVERRIDE:-$DESKTOP}"

OWN_WINDOW_TYPE="desktop"
ARGB_VISUAL="true"
ARGB_VALUE="185"
WAYLAND_BLOCK=""
LUA_BLOCK=""

if [ "$SESSION_TYPE" = "wayland" ]; then
    # Su Wayland (Sway, Hyprland, GNOME Wayland, KDE Wayland)
    # Conky >= 1.19 compilato con Wayland usa out_to_wayland = true
    if conky -v 2>/dev/null | grep -qi "wayland"; then
        WAYLAND_BLOCK="    out_to_wayland = true,"
        OWN_WINDOW_TYPE="normal"
    else
        # Fallback XWayland
        OWN_WINDOW_TYPE="override"
    fi
else
    # Su X11: adatta own_window_type in base al WM/DE
    case "${TARGET_WM,,}" in
        *i3*|*bspwm*|*awesome*|*dwm*|*xmonad*|*qtile*|*herbstluft*)
            # Tiling WM: 'override' evita che il WM piastrelli il widget
            OWN_WINDOW_TYPE="override"
            ;;
        *openbox*|*fluxbox*|*icewm*|*jwm*)
            # Stacking WM minimali senza desktop icons
            OWN_WINDOW_TYPE="normal"
            ;;
        *gnome*)
            # GNOME X11 gestisce meglio 'normal' con below/sticky
            OWN_WINDOW_TYPE="normal"
            ;;
        *cinnamon*|*xfce*|*mate*|*kde*|*plasma*|*lxqt*|*lxde*)
            # DE classici con desktop layer
            OWN_WINDOW_TYPE="desktop"
            ;;
        *)
            OWN_WINDOW_TYPE="normal"
            ;;
    esac
fi

# Verifica se c'è un compositor attivo (su X11 senza compositor ARGB può apparire nero opaco)
if [ "$SESSION_TYPE" = "x11" ] && command -v xprop >/dev/null 2>&1; then
    if ! xprop -root _NET_WM_CM_S0 2>/dev/null | grep -q "window id"; then
        ARGB_VISUAL="false"
        ARGB_VALUE="255"
    fi
fi

# Abilita orologio analogico Lua/Cairo se Conky supporta Lua (es. conky-all) e non è Wayland puro
if [ -z "$WAYLAND_BLOCK" ] && [ -f "$CLOCK_LUA" ]; then
    if conky -v 2>/dev/null | grep -qi "Lua"; then
        LUA_BLOCK="    lua_load = '$CLOCK_LUA',\n    lua_draw_hook_post = 'conky_draw_clock',"
    fi
fi

# Genera conky.conf runtime
sed \
    -e "s|__OWN_WINDOW_TYPE__|$OWN_WINDOW_TYPE|g" \
    -e "s|__ARGB_VISUAL__|$ARGB_VISUAL|g" \
    -e "s|__ARGB_VALUE__|$ARGB_VALUE|g" \
    -e "s|__WAYLAND_BLOCK__|$WAYLAND_BLOCK|g" \
    -e "s|__LUA_BLOCK__|$LUA_BLOCK|g" \
    -e "s|__METRICS_SCRIPT__|$METRICS_SCRIPT|g" \
    "$TEMPLATE" > "$GENERATED_CONF"

# Avvia Conky in background a bassa priorità (nice)
LOG_FILE="$RUNTIME_DIR/conky.log"
nohup nice -n 10 conky -c "$GENERATED_CONF" >"$LOG_FILE" 2>&1 &
echo $! > "$PID_FILE"

echo "SysMon Desktop avviato (PID $(cat "$PID_FILE"), sessione=$SESSION_TYPE, WM=$TARGET_WM, type=$OWN_WINDOW_TYPE)."
