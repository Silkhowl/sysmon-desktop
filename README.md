# SysMon Desktop

Monitor di sistema ultra-leggero posizionato sul lato destro del desktop, basato su **Conky** e script POSIX/Bash a lettura diretta di `/proc` e `/sys`.

## Caratteristiche

- **Informazioni fisse** (colore costante): Hostname, Utente, Sistema Operativo e versione Kernel.
- **Orologio analogico & Data**: quadrante analogico minimale (ore e minuti) disegnato via Lua/Cairo in alto a destra accanto alla sezione Sistema, con sotto la data in formato `DD-MM-AAAA`.
- **Rete ETH e WIFI**: rilevamento automatico delle interfacce, stato (`OK` in verde con IPv4, `Disattivato` / `Scollegato` in grigio, `ERRORE` / `FAIL` in rosso).
- **Risorse**: CPU, RAM, Cache e Swap con percentuali dinamiche.
- **Dischi & Salute**: raggruppati per disco fisico (con stato di salute generale `OK`, `Attenzione`, `PRE-FAIL`, `ERRORE` ricavato da SMART/kernel e relative notifiche critiche) e sotto ciascun disco le sue partizioni con stato di salute specifico (`OK`, `ERRORE (RO)`, `ERRORE`), spazio occupato e percentuale **Inode** in formato esteso.
  - *Nota prestazioni SMART (sistemi Home)*: l'interrogazione SMART (`smartctl` / `udisksctl`) è memorizzata in cache per **120 secondi** in modo da non risvegliare inutilmente i dischi in standby e mantenere un impatto su CPU e I/O praticamente nullo.
- **Soglie colore & Avvisi**:
  - `<= 75%`: **Verde** (OK)
  - `> 75%`: **Giallo**
  - `> 85%`: **Arancione** + notifica desktop di avviso (con cooldown anti-spam di 5 min)
  - `> 95%`: **Rosso acceso** + notifica desktop critica *"AZIONE IMMEDIATA RICHIESTA"* (cooldown 1 min)
- **Portabile**: `start.sh` adatta automaticamente la finestra a X11 e Wayland per Cinnamon, XFCE, GNOME, KDE Plasma, MATE, LXQt, i3, bspwm, AwesomeWM, Openbox, Sway, Hyprland, ecc.
- **Consumo minimo**: aggiornamento ogni 3 secondi, processo `conky` avviato con `nice -n 10`, nessun demone Python/Node in background.

## Requisiti

- `conky` (consigliato `conky-all` su Debian/Ubuntu)
- `libnotify-bin` (`notify-send` per gli avvisi desktop)
- `iproute2` (`ip`), `coreutils` (`df`), `gawk` (`awk`) — già presenti sulla quasi totalità delle distro Linux
- Opzionale: `smartmontools` (`smartctl`) per la verifica SMART dei dischi

## Installazione ed esportazione

Per esportare su un altro PC o Window Manager, basta copiare l'intera cartella `sysmon-desktop` ed eseguire:

```bash
./install.sh
./start.sh
```

Per forzare manualmente il profilo di un Window Manager specifico:

```bash
./start.sh --wm i3
```

Per fermare il monitor:

```bash
./stop.sh
```
