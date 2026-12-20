#!/usr/bin/env bash
# sysmon_metrics.sh - Raccolta metriche di sistema ultra-leggera per Conky
# Legge direttamente /proc e /sys per minimizzare CPU e RAM.

set -u

# --- Configurazione Colori (esadecimali per Conky) ---
COLOR_STATIC="DCE6F2"   # Bianco-azzurro fisso per info pure (Hostname, Utente, OS)
COLOR_LABEL="8FA1B3"    # Grigio chiaro per etichette
COLOR_OK="4CAF50"       # Verde (< 75% o UP/OK)
COLOR_WARN="FFD54F"     # Giallo (> 75% e <= 85%)
COLOR_ORANGE="FF9800"   # Arancione (> 85% e <= 95%)
COLOR_CRIT="FF1744"     # Rosso acceso (> 95% o ERRORE/FAIL)
COLOR_OFF="757575"      # Grigio (disattivato / N/A)

# --- File di stato per CPU delta e cooldown notifiche ---
STATE_DIR="${XDG_RUNTIME_DIR:-/tmp}/sysmon-desktop"
mkdir -p "$STATE_DIR" 2>/dev/null || true
CPU_STATE_FILE="$STATE_DIR/cpu.stat"
ALERT_STATE_DIR="$STATE_DIR/alerts"
mkdir -p "$ALERT_STATE_DIR" 2>/dev/null || true

# Cooldown notifiche in secondi (evita spam ogni 3 secondi)
COOLDOWN_WARN=300   # 5 minuti per > 85%
COOLDOWN_CRIT=60    # 1 minuto per > 95%

# --- Helper: invia notifica con cooldown ---
send_alert() {
    local key="$1"
    local level="$2"   # "orange" | "crit" | "err"
    local title="$3"
    local body="$4"

    command -v notify-send >/dev/null 2>&1 || return 0

    local now
    now=$(date +%s)
    local state_file="$ALERT_STATE_DIR/${key}.state"
    local cooldown="$COOLDOWN_WARN"
    local urgency="normal"
    local icon="dialog-warning"

    if [ "$level" = "crit" ] || [ "$level" = "err" ]; then
        cooldown="$COOLDOWN_CRIT"
        urgency="critical"
        icon="dialog-error"
    fi

    if [ -f "$state_file" ]; then
        local prev_level prev_ts
        read -r prev_level prev_ts < "$state_file" 2>/dev/null || true
        if [ "${prev_level:-}" = "$level" ] && [ -n "${prev_ts:-}" ]; then
            if [ $((now - prev_ts)) -lt "$cooldown" ]; then
                return 0
            fi
        fi
    fi

    printf '%s %s\n' "$level" "$now" > "$state_file"
    notify-send -u "$urgency" -i "$icon" -a "SysMon Desktop" "$title" "$body" >/dev/null 2>&1 || true
}

clear_alert() {
    local key="$1"
    rm -f "$ALERT_STATE_DIR/${key}.state" 2>/dev/null || true
}

# --- Helper: sceglie il colore in base alla percentuale e genera avvisi ---
# Ritorna il codice colore hex su stdout
color_for_pct() {
    local pct="$1"
    local key="$2"
    local label="$3"
    local detail="${4:-}"

    # Converte eventuali decimali in intero arrotondato
    local ipct
    ipct=$(awk -v p="$pct" 'BEGIN { printf "%d", (p + 0.5) }')

    if [ "$ipct" -gt 95 ]; then
        send_alert "$key" "crit" "AZIONE IMMEDIATA RICHIESTA: $label (${ipct}%)" "Utilizzo critico oltre il 95%${detail:+ ($detail)}. Intervenire subito."
        printf '%s' "$COLOR_CRIT"
    elif [ "$ipct" -gt 85 ]; then
        send_alert "$key" "orange" "Avviso Sistema: $label (${ipct}%)" "Utilizzo elevato oltre l'85%${detail:+ ($detail)}."
        printf '%s' "$COLOR_ORANGE"
    elif [ "$ipct" -gt 75 ]; then
        clear_alert "$key"
        printf '%s' "$COLOR_WARN"
    else
        clear_alert "$key"
        printf '%s' "$COLOR_OK"
    fi
}

# --- 1. Informazioni Pure (colore fisso) ---
HOSTNAME_VAL=$(hostname 2>/dev/null || uname -n)
USER_VAL="${USER:-$(id -un 2>/dev/null || echo unknown)}"
OS_NAME="Linux"
OS_VER=$(uname -r)
if [ -r /etc/os-release ]; then
    # Estrae PRETTY_NAME senza usare subshell pesanti
    OS_PRETTY=$(awk -F= '/^PRETTY_NAME=/{gsub(/"/, "", $2); print $2; exit}' /etc/os-release)
    [ -n "$OS_PRETTY" ] && OS_NAME="$OS_PRETTY"
fi

printf '${color %s}${font Sans:bold:10}SISTEMA${font}${color}\n' "$COLOR_STATIC"
printf '${color %s}Host:${color} ${color %s}%s${color}\n' "$COLOR_LABEL" "$COLOR_STATIC" "$HOSTNAME_VAL"
printf '${color %s}Utente:${color} ${color %s}%s${color}\n' "$COLOR_LABEL" "$COLOR_STATIC" "$USER_VAL"
printf '${color %s}OS:${color} ${color %s}%s${color}\n' "$COLOR_LABEL" "$COLOR_STATIC" "$OS_NAME"
printf '${color %s}Kernel:${color} ${color %s}%s${color}\n' "$COLOR_LABEL" "$COLOR_STATIC" "$OS_VER"

# --- 2. CPU (calcolata via delta /proc/stat) ---
read -r _ u n s i io irq sirq st _ < /proc/stat
cpu_idle=$((i + io))
cpu_total=$((u + n + s + i + io + irq + sirq + st))
cpu_pct=0

if [ -f "$CPU_STATE_FILE" ]; then
    read -r prev_idle prev_total < "$CPU_STATE_FILE" 2>/dev/null || true
    if [ -n "${prev_total:-}" ] && [ "$cpu_total" -gt "$prev_total" ]; then
        diff_idle=$((cpu_idle - prev_idle))
        diff_total=$((cpu_total - prev_total))
        cpu_pct=$(awk -v di="$diff_idle" -v dt="$diff_total" 'BEGIN { printf "%.1f", (100.0 * (dt - di) / dt) }')
    fi
fi
printf '%s %s\n' "$cpu_idle" "$cpu_total" > "$CPU_STATE_FILE"

cpu_col=$(color_for_pct "$cpu_pct" "cpu" "CPU" "${cpu_pct}%")
printf '\n${color %s}${font Sans:bold:10}RISORSE${font}${color}\n' "$COLOR_STATIC"
printf '${color %s}CPU:${color} ${color %s}%5s%%${color} ${alignr}${color %s}${cpubar 6,90}${color}\n' \
    "$COLOR_LABEL" "$cpu_col" "$cpu_pct" "$cpu_col"

# --- 3. Memoria, Cache e Swap (da /proc/meminfo) ---
eval "$(awk '
/^MemTotal:/     { mt=$2 }
/^MemAvailable:/ { ma=$2 }
/^MemFree:/      { mf=$2 }
/^Buffers:/      { buf=$2 }
/^Cached:/       { cac=$2 }
/^SReclaimable:/ { sr=$2 }
/^SwapTotal:/    { st=$2 }
/^SwapFree:/     { sf=$2 }
END {
    if (mt == 0) mt = 1;
    if (ma == 0) ma = mf + buf + cac;
    mem_used = mt - ma;
    mem_pct = (mem_used * 100.0) / mt;
    cache_kb = buf + cac + sr;
    cache_pct = (cache_kb * 100.0) / mt;
    if (st > 0) {
        swap_used = st - sf;
        swap_pct = (swap_used * 100.0) / st;
    } else {
        swap_used = 0;
        swap_pct = -1;
    }
    printf "MEM_TOT_G=%.1f\nMEM_USED_G=%.1f\nMEM_PCT=%.1f\n", mt/1048576, mem_used/1048576, mem_pct;
    printf "CACHE_G=%.1f\nCACHE_PCT=%.1f\n", cache_kb/1048576, cache_pct;
    printf "SWAP_TOT_G=%.1f\nSWAP_USED_G=%.1f\nSWAP_PCT=%.1f\n", st/1048576, swap_used/1048576, swap_pct;
}' /proc/meminfo)"

mem_col=$(color_for_pct "$MEM_PCT" "ram" "Memoria RAM" "${MEM_USED_G}/${MEM_TOT_G} GiB")
printf '${color %s}RAM:${color} ${color %s}%5s%%${color} ${alignr}${color %s}%s / %s GiB${color}\n' \
    "$COLOR_LABEL" "$mem_col" "$MEM_PCT" "$mem_col" "$MEM_USED_G" "$MEM_TOT_G"

cache_col=$(color_for_pct "$CACHE_PCT" "cache" "Cache" "${CACHE_G}/${MEM_TOT_G} GiB")
printf '${color %s}Cache:${color} ${color %s}%5s%%${color} ${alignr}${color %s}%s GiB${color}\n' \
    "$COLOR_LABEL" "$cache_col" "$CACHE_PCT" "$cache_col" "$CACHE_G"

if [ "$SWAP_PCT" = "-1.0" ]; then
    printf '${color %s}Swap:${color} ${color %s}Disattivato${color}\n' "$COLOR_LABEL" "$COLOR_OFF"
else
    swap_col=$(color_for_pct "$SWAP_PCT" "swap" "Swap" "${SWAP_USED_G}/${SWAP_TOT_G} GiB")
    printf '${color %s}Swap:${color} ${color %s}%5s%%${color} ${alignr}${color %s}%s / %s GiB${color}\n' \
        "$COLOR_LABEL" "$swap_col" "$SWAP_PCT" "$swap_col" "$SWAP_USED_G" "$SWAP_TOT_G"
fi

# --- 4. Rete ETH e WIFI ---
printf '\n${color %s}${font Sans:bold:10}RETE${font}${color}\n' "$COLOR_STATIC"

print_net_iface() {
    local kind="$1"   # ETH | WIFI
    local dev="$2"

    if [ -z "$dev" ]; then
        printf '${color %s}%s:${color} ${color %s}Non presente (Disattivato)${color}\n' \
            "$COLOR_LABEL" "$kind" "$COLOR_OFF"
        return
    fi

    local oper="unknown"
    [ -r "/sys/class/net/$dev/operstate" ] && oper=$(cat "/sys/class/net/$dev/operstate" 2>/dev/null || echo "unknown")
    local carrier="0"
    [ -r "/sys/class/net/$dev/carrier" ] && carrier=$(cat "/sys/class/net/$dev/carrier" 2>/dev/null || echo "0")

    local ip4
    ip4=$(ip -4 -o addr show dev "$dev" 2>/dev/null | awk '{split($4,a,"/"); print a[1]; exit}')

    if [ "$oper" = "up" ] && [ -n "$ip4" ]; then
        clear_alert "net_${kind}"
        printf '${color %s}%s (%s):${color} ${color %s}OK${color} ${alignr}${color %s}%s${color}\n' \
            "$COLOR_LABEL" "$kind" "$dev" "$COLOR_OK" "$COLOR_OK" "$ip4"
    elif [ "$oper" = "down" ]; then
        clear_alert "net_${kind}"
        printf '${color %s}%s (%s):${color} ${color %s}Disattivato${color}\n' \
            "$COLOR_LABEL" "$kind" "$dev" "$COLOR_OFF"
    elif [ "$oper" = "up" ] && [ -z "$ip4" ]; then
        send_alert "net_${kind}" "err" "Errore Rete $kind ($dev)" "Interfaccia attiva ma senza indirizzo IPv4."
        printf '${color %s}%s (%s):${color} ${color %s}ERRORE (No IP)${color}\n' \
            "$COLOR_LABEL" "$kind" "$dev" "$COLOR_CRIT"
    else
        # dormant, lowerlayerdown, no-carrier, ecc.
        if [ "$carrier" = "0" ]; then
            printf '${color %s}%s (%s):${color} ${color %s}Scollegato${color}\n' \
                "$COLOR_LABEL" "$kind" "$dev" "$COLOR_OFF"
        else
            send_alert "net_${kind}" "err" "Errore Rete $kind ($dev)" "Stato interfaccia anomalo: $oper."
            printf '${color %s}%s (%s):${color} ${color %s}FAIL (%s)${color}\n' \
                "$COLOR_LABEL" "$kind" "$dev" "$COLOR_CRIT" "$oper"
        fi
    fi
}

eth_dev=""
wifi_dev=""
for path in /sys/class/net/*; do
    dev=$(basename "$path")
    [ "$dev" = "lo" ] && continue
    # Ignora bridge/virtuali comuni (docker, veth, virbr, tun)
    case "$dev" in
        docker*|veth*|virbr*|br-*|tun*|tap*) continue ;;
    esac
    if [ -d "$path/wireless" ] || [ -d "$path/phy80211" ]; then
        [ -z "$wifi_dev" ] && wifi_dev="$dev"
    else
        # Verifica che sia una scheda fisica o USB ethernet (type == 1)
        if [ -r "$path/type" ] && [ "$(cat "$path/type" 2>/dev/null)" = "1" ]; then
            [ -z "$eth_dev" ] && eth_dev="$dev"
        fi
    fi
done

print_net_iface "ETH" "$eth_dev"
print_net_iface "WIFI" "$wifi_dev"

# --- 5. Dischi: Disco fisico + Salute SMART + Partizioni (Spazio & Inode) ---
printf '\n${color %s}${font Sans:bold:10}DISCHI & SALUTE${font}${color}\n' "$COLOR_STATIC"

# Controlla se qualche filesystem reale è montato in sola lettura (segno di errore I/O)
ro_mounts=$(awk '$1 ~ /^\/dev\// && $4 ~ /(^|,)ro(,|$)/ && $3 !~ /^(iso9660|udf|squashfs)$/ {print $2}' /proc/mounts)

# Risale dal device (partizione, LVM, crypt) al disco fisico radice (es. sda, nvme0n1)
resolve_root_disk() {
    local dev="$1"
    if [ ! -b "$dev" ] && [[ "$dev" != /dev/* ]]; then
        printf '%s' "ALTRO"
        return
    fi
    if command -v lsblk >/dev/null 2>&1; then
        local disk_name
        disk_name=$(lsblk -s -rno NAME,TYPE "$dev" 2>/dev/null | awk '$2=="disk"{print $1; exit}')
        if [ -n "$disk_name" ]; then
            printf '%s' "$disk_name"
            return
        fi
    fi
    basename "$dev" | sed -E 's/p?[0-9]+$//'
}

# Valuta la salute SMART di un disco fisico con cache di 120s (sistemi Home: impatto I/O e CPU irrisorio)
# Output: "STATO|DETTAGLIO" dove STATO = OK | Attenzione | PRE-FAIL | ERRORE
get_disk_smart_status() {
    local disk="$1"
    local dev_path="/dev/$disk"
    local cache_file="$STATE_DIR/smart_${disk}.cache"
    local now
    now=$(date +%s)

    if [ -f "$cache_file" ]; then
        local c_ts c_val
        c_ts=$(head -n 1 "$cache_file" 2>/dev/null || echo 0)
        if [ $((now - c_ts)) -lt 120 ]; then
            tail -n +2 "$cache_file"
            return
        fi
    fi

    local status="OK"
    local detail=""

    # Verifica stato kernel del dispositivo a blocchi
    if [ -r "/sys/block/$disk/device/state" ]; then
        local kstate
        kstate=$(cat "/sys/block/$disk/device/state" 2>/dev/null || true)
        if [ "$kstate" = "offline" ] || [ "$kstate" = "deleted" ]; then
            status="ERRORE"
            detail="Stato kernel: $kstate"
        fi
    fi

    # Interroga smartctl (diretto o sudo -n senza password)
    local smart_out=""
    if [ "$status" != "ERRORE" ] && command -v smartctl >/dev/null 2>&1 && [ -b "$dev_path" ]; then
        if [ -r "$dev_path" ]; then
            smart_out=$(smartctl -H -A "$dev_path" 2>/dev/null || true)
        elif command -v sudo >/dev/null 2>&1; then
            smart_out=$(sudo -n smartctl -H -A "$dev_path" 2>/dev/null || true)
        fi
    fi

    if [ -n "$smart_out" ]; then
        if printf '%s' "$smart_out" | grep -qiE "overall-health.*(FAILED|BAD)|SMART Health Status:.*(FAILED|BAD)|Critical Warning:.*0x0[1-9a-f]"; then
            status="ERRORE"
            detail="SMART health FAILED"
        elif printf '%s' "$smart_out" | grep -qiE "FAILING_NOW|In_the_past"; then
            status="PRE-FAIL"
            detail="Attributo SMART in PRE-FAIL"
        else
            # Controllo attributi Pre-fail sotto soglia o settori danneggiati/pending (Attenzione)
            local smart_eval
            smart_eval=$(printf '%s\n' "$smart_out" | awk '
            BEGIN { st="OK"; det="" }
            # Tabella ATA SMART: ID NAME FLAG VALUE WORST THRESH TYPE UPDATED WHEN_FAILED RAW
            $1 ~ /^[0-9]+$/ && NF >= 10 {
                name=$2; val=$4+0; thr=$6+0; typ=$7; wf=$9; raw=$10+0;
                if (typ == "Pre-fail" && thr > 0 && val <= thr) {
                    st="PRE-FAIL"; det="Pre-fail: " name;
                } else if ((name ~ /Reallocated_Sector_Ct|Current_Pending_Sector|Offline_Uncorrectable|Reported_Uncorrect|UDMA_CRC_Error_Count/) && raw > 0) {
                    if (st == "OK") { st="Attenzione"; det=name "=" raw; }
                } else if (name ~ /Temperature_Celsius/ && raw >= 55) {
                    if (st == "OK") { st="Attenzione"; det="Temp " raw "C"; }
                }
            }
            # NVMe Percentage Used / Temperature
            /Percentage Used:/ {
                gsub(/%/, "", $NF);
                if (($NF+0) >= 95 && st != "ERRORE") { st="PRE-FAIL"; det="Usura NVMe " $NF "%"; }
                else if (($NF+0) >= 85 && st == "OK") { st="Attenzione"; det="Usura NVMe " $NF "%"; }
            }
            END { printf "%s|%s", st, det }')
            status="${smart_eval%%|*}"
            detail="${smart_eval#*|}"
        fi
    elif [ "$status" != "ERRORE" ] && command -v udisksctl >/dev/null 2>&1 && [ -b "$dev_path" ]; then
        # Fallback senza privilegi via udisks2
        local u_out
        u_out=$(udisksctl info -b "$dev_path" 2>/dev/null || true)
        if [ -n "$u_out" ]; then
            if printf '%s' "$u_out" | grep -qiE "SmartFailing:\s*true"; then
                status="ERRORE"
                detail="SMART Failing (udisks2)"
            elif printf '%s' "$u_out" | awk '/SmartNumAttributesFailing:|SmartNumAttributesInThePast:/ { if ($2+0 > 0) found=1 } END { exit !found }'; then
                status="PRE-FAIL"
                detail="Attributi SMART in PRE-FAIL"
            elif printf '%s' "$u_out" | awk '/SmartNumBadSectors:/ { if ($2+0 > 0) found=1 } END { exit !found }'; then
                status="Attenzione"
                detail="Settori danneggiati rilevati"
            fi
        fi
    fi

    printf '%s\n%s|%s\n' "$now" "$status" "$detail" > "$cache_file" 2>/dev/null || true
    printf '%s|%s' "$status" "$detail"
}

# Raccoglie mount reali deduplicando per device
df_lines=$(df -P -T -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null | awk '
NR>1 && !seen[$1]++ {
    gsub(/%/, "", $6);
    printf "%s|%s|%s|%s\n", $1, $2, $7, $6
}')

inode_map=$(df -P -i -x tmpfs -x devtmpfs -x squashfs -x overlay -x efivarfs 2>/dev/null | awk '
NR>1 {
    gsub(/%/, "", $5);
    printf "%s=%s\n", $6, $5
}')

# Raggruppa le partizioni per disco fisico mantenendo l'ordine
disk_order=""
part_records=""
while IFS='|' read -r dev fstype mnt pct_space; do
    [ -z "$mnt" ] && continue
    root_disk=$(resolve_root_disk "$dev")
    case " $disk_order " in
        *" $root_disk "*) ;;
        *) disk_order="$disk_order $root_disk" ;;
    esac
    part_records="${part_records}${root_disk}|${dev}|${fstype}|${mnt}|${pct_space}"$'\n'
done <<EOF
$df_lines
EOF

part_idx=0
for disk in $disk_order; do
    # Dimensione totale del disco fisico (se disponibile)
    disk_size=""
    if [ "$disk" != "ALTRO" ] && command -v lsblk >/dev/null 2>&1; then
        disk_size=$(lsblk -ndo SIZE "/dev/$disk" 2>/dev/null | head -n 1 || true)
    fi

    health_txt="OK"
    health_col="$COLOR_OK"

    if [ "$disk" != "ALTRO" ]; then
        smart_res=$(get_disk_smart_status "$disk")
        smart_state="${smart_res%%|*}"
        smart_det="${smart_res#*|}"
        case "$smart_state" in
            "ERRORE")
                health_txt="ERRORE"
                health_col="$COLOR_CRIT"
                send_alert "disk_health_${disk}" "err" "DISCO NON FUNZIONANTE: /dev/$disk" "${smart_det:-Guasto critico rilevato dai parametri SMART.}"
                ;;
            "PRE-FAIL")
                health_txt="PRE-FAIL"
                health_col="$COLOR_ORANGE"
                send_alert "disk_health_${disk}" "crit" "AZIONE IMMEDIATA RICHIESTA: /dev/$disk" "Stato SMART PRE-FAIL${smart_det:+ ($smart_det)}. Eseguire backup e sostituire il disco."
                ;;
            "Attenzione")
                health_txt="Attenzione"
                health_col="$COLOR_WARN"
                clear_alert "disk_health_${disk}"
                ;;
            *)
                health_txt="OK"
                health_col="$COLOR_OK"
                clear_alert "disk_health_${disk}"
                ;;
        esac
    fi

    if [ "$disk" = "ALTRO" ]; then
        printf '${color %s}Altri Filesystem${color} ${alignr}${color %s}%s${color}\n' \
            "$COLOR_STATIC" "$health_col" "$health_txt"
    else
        printf '${color %s}/dev/%s${color}%s ${alignr}${color %s}%s${color}\n' \
            "$COLOR_STATIC" "$disk" "${disk_size:+ ($disk_size)}" "$health_col" "$health_txt"
    fi

    # Stampa le partizioni appartenenti a questo disco
    while IFS='|' read -r r_disk dev fstype mnt pct_space; do
        [ "$r_disk" != "$disk" ] && continue
        part_idx=$((part_idx + 1))

        pct_inode=$(printf '%s\n' "$inode_map" | awk -F= -v m="$mnt" '$1==m {print $2; exit}')
        [ -z "$pct_inode" ] && pct_inode=0

        human_sz=$(df -h -P "$mnt" 2>/dev/null | awk 'NR==2 {print $3 "/" $2}')
        sp_col=$(color_for_pct "$pct_space" "disk_sp_${part_idx}" "Spazio ($mnt)" "$human_sz")
        in_col=$(color_for_pct "$pct_inode" "disk_in_${part_idx}" "Inode ($mnt)" "${pct_inode}%")

        # Stato di salute specifico della singola partizione (RO / inaccessibile / OK)
        part_health="OK"
        part_col="$COLOR_OK"
        if printf '%s\n' "$ro_mounts" | grep -qxF "$mnt"; then
            part_health="ERRORE (RO)"
            part_col="$COLOR_CRIT"
            send_alert "part_health_${part_idx}" "err" "Errore Partizione ($mnt)" "Partizione montata in sola lettura (possibile errore I/O)."
        elif [ ! -d "$mnt" ]; then
            part_health="ERRORE"
            part_col="$COLOR_CRIT"
            send_alert "part_health_${part_idx}" "err" "Errore Partizione ($mnt)" "Punto di mount non accessibile."
        else
            clear_alert "part_health_${part_idx}"
        fi

        printf '  ${color %s}%s (%s)${color} ${alignr}${color %s}%s${color}\n' \
            "$COLOR_LABEL" "$mnt" "$fstype" "$part_col" "$part_health"
        printf '    ${color %s}Spazio:${color} ${color %s}%3s%%${color} (%s)  ${color %s}Inode:${color} ${color %s}%3s%%${color}\n' \
            "$COLOR_LABEL" "$sp_col" "$pct_space" "$human_sz" "$COLOR_LABEL" "$in_col" "$pct_inode"
    done <<EOF
$part_records
EOF

done
