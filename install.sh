#!/usr/bin/env bash
# install.sh - Verifica dipendenze e configura l'avvio automatico (XDG Autostart)

set -euo pipefail

BASE_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AUTOSTART_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/autostart"
DESKTOP_FILE="$AUTOSTART_DIR/sysmon-desktop.desktop"

chmod +x "$BASE_DIR/start.sh" "$BASE_DIR/stop.sh" "$BASE_DIR/bin/sysmon_metrics.sh"

echo "=== Verifica dipendenze ==="
missing=()
for cmd in conky awk ip df; do
    if ! command -v "$cmd" >/dev/null 2>&1; then
        missing+=("$cmd")
    fi
done

if [ ${#missing[@]} -gt 0 ]; then
    echo "Mancano i seguenti comandi: ${missing[*]}"
    echo "Suggerimento installazione:"
    echo "  Debian/Ubuntu/Mint: sudo apt update && sudo apt install -y conky-all libnotify-bin"
    echo "  Fedora:             sudo dnf install -y conky libnotify"
    echo "  Arch Linux:         sudo pacman -S conky libnotify"
    echo ""
    echo "Opzionale (per lettura stato SMART dischi): smartmontools"
fi

if ! command -v notify-send >/dev/null 2>&1; then
    echo "Nota: 'notify-send' non trovato. Gli avvisi desktop (>85% e >95%) richiedono libnotify-bin / libnotify."
fi

echo ""
read -r -p "Vuoi abilitare l'avvio automatico al login (XDG Autostart)? [s/N] " ans
if [[ "${ans,,}" == "s" || "${ans,,}" == "si" || "${ans,,}" == "y" ]]; then
    mkdir -p "$AUTOSTART_DIR"
    cat > "$DESKTOP_FILE" <<EOF
[Desktop Entry]
Type=Application
Name=SysMon Desktop
Comment=Monitor di sistema leggero sul lato destro del desktop
Exec=$BASE_DIR/start.sh
Terminal=false
Hidden=false
X-GNOME-Autostart-enabled=true
EOF
    echo "Creato: $DESKTOP_FILE"
fi

echo "Installazione completata. Avvia con: $BASE_DIR/start.sh"
