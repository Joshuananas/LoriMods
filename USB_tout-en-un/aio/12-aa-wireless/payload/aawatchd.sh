#!/bin/sh
# aawatchd.sh - Android Auto wireless : bascule radio client <-> AP a la demande.
#
# Le CMU reste en mode client (OPI-CMU) au repos. Quand le telephone ouvre
# le canal RFCOMM WPP (un pts BCA apparait), on bascule wlan0 en mode AP
# "Mazda Connect", on repond au WPP avec les credentials, puis on laisse la
# session native TCP 5288 se faire. Quand plus aucun pts n'est actif et que
# la session s'est terminee, on redescend l'AP et on relance le client.
#
# Lance par /data/opencmu/boot.d/78-aa-wireless.sh au boot.

D=/data_persist/aawifi
AP_SSID=${AA_SSID:-"Mazda Connect"}
AP_IP=${AA_IP:-192.168.53.1}
AP_PORT=${AA_PORT:-5288}
# canal 11 : hors du recouvrement d'un AP domestique fort sur le canal 5 (§115)
AP_FREQ=${AA_FREQ:-2462}
AP_CHANNEL=${AA_CHANNEL:-11}
IDLE_MAX=${AA_IDLE_MAX:-60}
FLAG=/tmp/aa-wireless-active
ACCFLAG=/tmp/aa-acc-off
LOG=/tmp/mnt/data_persist/aawifi/aawatchd.log
CLIENT=/data/opencmu/boot.d/76-wifi-client.sh

log() { echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null; }
upt() { cut -d' ' -f1 /proc/uptime; }

# Cle WPA de l'AP, propre a chaque CMU : $D/ap.conf ("AP_KEY=..."), creee
# au premier demarrage (16 hex via /dev/urandom, mode 0600) et jamais
# regeneree tant qu'elle est valide (8-63 chars) : les telephones deja
# associes continuent de fonctionner. AA_KEY garde la priorite (dev).
AP_CONF=${AA_CONF:-$D/ap.conf}
ap_conf_key() {
    k=$(sed -n 's/^AP_KEY=//p' "$AP_CONF" 2>/dev/null | tr -d '\r' | head -1)
    [ ${#k} -ge 8 ] && [ ${#k} -le 63 ] || return 1
    echo "$k"
}
AP_KEY=${AA_KEY:-$(ap_conf_key)}
if [ -z "$AP_KEY" ]; then
    mkdir -p "$D"
    k=$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')
    if [ ${#k} -ge 8 ] && [ ${#k} -le 63 ]; then
        (umask 077; echo "AP_KEY=$k" > "$AP_CONF")
        chmod 0600 "$AP_CONF" 2>/dev/null
        AP_KEY=$k
        log "ap: generated AP_KEY in $AP_CONF"
    else
        AP_KEY=
        log "ap: ERROR cannot generate AP_KEY, AP disabled"
    fi
fi

# BSSID annonce = adresse MAC reelle de wlan0 (propre a chaque CMU, lue en
# minuscules). AA_BSSID garde la priorite (dev). AA_WLAN_ADDR permet de
# surcharger le chemin sysfs pour les essais hors voiture. Lu a la demande
# car wlan0 n'existe qu'apres les insmod de start_wifi.sh (~+32 s).
AA_WLAN_ADDR=${AA_WLAN_ADDR:-/sys/class/net/wlan0/address}
AP_BSSID=$AA_BSSID
read_bssid() {
    [ -n "$AP_BSSID" ] && return 0
    m=$(tr 'A-F' 'a-f' < "$AA_WLAN_ADDR" 2>/dev/null | tr -d ' \r\n\t')
    case "$m" in ''|*[!0-9a-f:]*) return 1 ;; esac
    [ ${#m} -eq 17 ] || return 1
    AP_BSSID=$m
}

# Rotation du log au demarrage (>256 KiB -> .1).
[ -f "$LOG" ] && [ "$(wc -c < "$LOG" 2>/dev/null | tr -d ' ')" -gt 262144 ] && mv "$LOG" "$LOG.1"

# §201 : on ne touche plus jamais l'horloge Linux (le saut 1970->maintenant
# pendant une transition de la GUI declenchait "State Timeout" -> reset).
# TLS n'en a pas besoin : la chaine passe l'epoch UTC a aap_service via
# aap_set_cert_verification_time avant chaque session.

# Session native : jciAAPA cree sa session une seule fois au demarrage
# (RaceAap::Init), souvent AVANT que l'AP ait son IP -> pas de listener
# 5288 -> erreur 21 (rapport §60). Une fois l'AP monte, si le listener
# manque, on relance aap_service puis jciAAPA par SM (voie normale, §57).
# Jamais si un telephone est branche en USB (AA filaire actif).
# 192.168.53.1:5288 -> 0135A8C0:14A8 (ordre octets noyau, /proc/net/tcp)
AP_HEX=$(echo "$AP_IP" | awk -F. '{printf "%02X%02X%02X%02X", $4, $3, $2, $1}'):$(printf '%04X' "$AP_PORT")
hex_peer() {
    h=${1%%:*}; p=${1##*:}
    echo "$((0x${h#??????})).$((0x$(echo "$h" | cut -c5-6))).$((0x$(echo "$h" | cut -c3-4))).$((0x$(echo "$h" | cut -c1-2))):$((0x$p))"
}
listener_up() { netstat -ltn 2>/dev/null | grep -q "$AP_IP:$AP_PORT .*LISTEN"; }
usb_aa_present() {
    for v in /sys/bus/usb/devices/*/idVendor; do
        [ "$(cat "$v" 2>/dev/null)" = 18d1 ] || continue
        case "$(cat "${v%idVendor}idProduct" 2>/dev/null)" in
            2d00|2d01|2d02|2d03|2d04|2d05) return 0 ;;
        esac
    done
    return 1
}
smctl() { LD_LIBRARY_PATH=/jci/lib /jci/sm/smctl "$@"; }
session_ensure() {
    listener_up && return 0
    if usb_aa_present; then
        log "session: no listener but USB AA device present, not restarting"
        return 1
    fi
    # jciAAPA cree normalement le listener 1 a 5 s apres l'AP (§176) :
    # attendre avant toute relance. Relancer aap_service (reset_board="yes")
    # trop tot faisait redemarrer tout le CMU (4 cas sur 6 le 06-07/12).
    n=0
    while [ "$n" -lt 45 ]; do
        listener_up && { log "session: listener up after ${n}s wait"; return 0; }
        sleep 1; n=$((n + 1))
    done
    log "session: no listener on $AP_IP:$AP_PORT after 45 s -> restart aap_service + jciAAPA (SM)"
    mkdir -p /tmp/aawifi-native-probe
    smctl -r -n aap_service >/dev/null 2>&1
    sleep 6
    smctl -r -n jciAAPA >/dev/null 2>&1
    n=0
    while [ "$n" -lt 30 ]; do
        listener_up && { log "session: listener up after ${n}s"; return 0; }
        sleep 1; n=$((n + 1))
    done
    log "session: listener still absent after restart"
    return 1
}

# Preparation non bloquante (rapport §71) : le wait wlan0 + ap_up +
# session_ensure dure 12-24 s et retardait aawppd ; aawppd attend
# desormais lui-meme le listener, donc la preparation tourne en tache
# de fond pendant qu'il repond au WPP.
PREP_PID=/tmp/aa-prep.pid
prep_running() { [ -s "$PREP_PID" ] && kill -0 "$(cat "$PREP_PID")" 2>/dev/null; }
prepare() {
    # wlan0 n'existe qu'apres les insmod de start_wifi.sh (~+32 s) :
    # hostapd lance avant echouait et coutait une relance (§73).
    n=0
    while [ ! -e /sys/class/net/wlan0 ] && [ "$n" -lt 60 ]; do sleep 1; n=$((n + 1)); done
    log "prepare: start (uptime $(cut -d. -f1 /proc/uptime)s, waited wlan0 ${n}s)"
    ap_up && session_ensure
    log "prepare: done rc=$? (uptime $(cut -d. -f1 /proc/uptime)s)"
    rm -f "$PREP_PID"
}
start_prepare() {
    prep_running && return 0
    prepare &
    echo $! > "$PREP_PID"
}

dev_ssh_installed() {
    # SSH port 22 only when the DEV key installed sshd (USB_wifi run.sh
    # blocks/sshd-block.conf + authorized_keys). The product key opens
    # no shell on the AA wifi.
    grep -q 'opencmu:enable-ssh' /etc/ssh/sshd_config 2>/dev/null \
        && [ -s /data/opencmu/ssh/authorized_keys ]
}

ap_up() {
    [ -f "$FLAG" ] && return 0
    if [ -z "$AP_KEY" ]; then
        log "ap: no valid AP_KEY, not starting AP"
        return 1
    fi
    if ! read_bssid; then
        log "ap: cannot read wlan0 MAC ($AA_WLAN_ADDR), not starting AP"
        return 1
    fi
    : > "$FLAG"
    log "switching wlan0 to AP ($AP_SSID ch$AP_CHANNEL) (t=$(upt))"
    # stop the client stack: meme recette que ap_test.sh — killall par nom
    # puis pgrep -f (TERM via pgrep seul ratait les fils mid-loop).
    # §84 : `76-wifi-client.sh --stop` coutait ~5 s au boot (source de la conf,
    # 8 resolutions de binaires sous charge) ; on fait directement ce qu'il
    # fait : tuer wpa_supplicant/udhcpc, retirer les 2 regles banc OPI,
    # liberer son verrou.
    killall -q 76-wifi-client.sh 77-wifi-watchdog.sh wpa_supplicant udhcpc 2>/dev/null
    pgrep -f "76-wifi-client" | while read -r p; do kill "$p" 2>/dev/null; done
    pgrep -f "77-wifi-watchdog" | while read -r p; do kill "$p" 2>/dev/null; done
    iptables -D INPUT -i wlan0 -s 10.77.0.1/32 -d 10.77.0.10/32 -p tcp --dport 22 -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -s 10.77.0.1/32 -d 10.77.0.10/32 -p icmp --icmp-type echo-request -j ACCEPT 2>/dev/null
    rm -f /tmp/opencmu-wifi-client.lock/pid /var/run/opencmu-wpa-wlan0.pid 2>/dev/null
    rmdir /tmp/opencmu-wifi-client.lock 2>/dev/null
    # attendre la fin effective de wpa_supplicant (max 1 s) au lieu de sleep 1
    n=0
    while [ "$n" -lt 10 ] && pidof wpa_supplicant >/dev/null 2>&1; do sleep 0.1; n=$((n + 1)); done
    log "ap: client stopped (t=$(upt))"
    # Validé live (rapport §47) : interface UP + type managed AVANT hostapd,
    # sinon ENETDOWN au démarrage nl80211 (hostapd exit rc=0 muet).
    ifconfig wlan0 up 2>/dev/null
    iw dev wlan0 set type managed 2>/dev/null
    cat >/tmp/aa-hostapd.conf <<EOF
interface=wlan0
driver=nl80211
ssid=$AP_SSID
hw_mode=g
channel=$AP_CHANNEL
ctrl_interface=/var/run/hostapd
# WMM + 802.11n HT20 (WL1271 : MCS 0-7, SGI 20 MHz) au lieu du 802.11g seul (§115)
wmm_enabled=1
# DTIM 1 : un telephone en economie d'energie recupere les trames tous les
# 100 ms au lieu de 200 ms (evenements tactiles moins groupes, §125)
dtim_period=1
ieee80211n=1
ht_capab=[SHORT-GI-20]
wpa=2
wpa_passphrase=$AP_KEY
wpa_key_mgmt=WPA-PSK
rsn_pairwise=CCMP
EOF
    # Ordre valide dans wpp_test.sh : hostapd AVANT l'IP (hostapd reset
    # l'interface et ferait perdre l'IP), puis IP, puis udhcpd/captivefix
    # (ils bindent sur l'IP, doivent venir apres).
    hostapd -t /tmp/aa-hostapd.conf >> "$HAPD_LOG" 2>&1 &
    log "ap: hostapd launched (t=$(upt))"
    # NE PAS utiliser pgrep -x hostapd : le demon se renomme et pgrep
    # retourne un faux negatif (prouve live : pgrep=dead alors que
    # hostapd_cli repond ENABLED -> abort -> wpa_supplicant tue l'AP).
    ap_enabled() {
        hostapd_cli -p /var/run/hostapd -i wlan0 status 2>/dev/null | grep -q "state=ENABLED"
    }
    # Attente active (rapport §71) : un sleep 2 fixe relancait hostapd alors
    # qu'il etait encore en cours d'initialisation (+5 s au boot).
    n=0
    while [ "$n" -lt 8 ] && ! ap_enabled; do sleep 1; n=$((n + 1)); done
    if ! ap_enabled; then
        log "hostapd not ENABLED, retrying once"
        sleep 1
        hostapd -t /tmp/aa-hostapd.conf >> "$HAPD_LOG" 2>&1 &
        sleep 3
    fi
    if ! ap_enabled; then
        log "hostapd still not ENABLED, aborting AP switch"
        rm -f "$FLAG" /tmp/aa-ap-ready
        killall -q hostapd udhcpd captivefix 2>/dev/null
    pgrep -f "hostapd_cli.*aawifi-hapd-event" | while read -r p; do kill "$p" 2>/dev/null; done
        # relancer le client SEULEMENT apres avoir elimine tout daemon
        # 76 residuel (sinon doublons -> wpa_supplicant respawne pendant
        # la prochaine init hostapd -> ENETDOWN)
        pgrep -f "76-wifi-client" | while read -r p; do kill "$p" 2>/dev/null; done
        sleep 1
        [ -x "$CLIENT" ] && setsid "$CLIENT" >/dev/null 2>&1 &
        return 1
    fi
    ip addr add "$AP_IP"/24 dev wlan0
    ip link set wlan0 up
    mkdir -p /var/lib/misc
    : >/var/lib/misc/udhcpd.leases
    cat >/tmp/aa-udhcpd.conf <<EOF
start 192.168.53.20
end 192.168.53.99
interface wlan0
opt dns 192.168.53.1
opt router 192.168.53.1
opt lease 600
EOF
    udhcpd -f /tmp/aa-udhcpd.conf >>/tmp/aa-hostapd.log 2>&1 &
    "$D/captivefix" "$AP_IP" >>/tmp/aa-hostapd.log 2>&1 &
    iptables -I INPUT -i wlan0 -p tcp --dport "$AP_PORT" -j ACCEPT
    if dev_ssh_installed; then
        iptables -I INPUT -i wlan0 -p tcp --dport 22 -s 192.168.53.0/24 -j ACCEPT
        log "ap: dev ssh rule added"
    fi
    iptables -I INPUT -i wlan0 -p icmp -j ACCEPT
    iptables -I INPUT -i wlan0 -p udp --dport 67:68 -j ACCEPT
    iptables -I INPUT -i wlan0 -p udp --dport 53 -j ACCEPT
    iptables -I INPUT -i wlan0 -p tcp --dport 80 -j ACCEPT
    # Temoin lu par aawppd avant d'envoyer les identifiants (§81) : l'IP AP
    # existe deja sur lo, elle ne prouve plus que l'AP emet.
    : > /tmp/aa-ap-ready
    # moniteur d'evenements hostapd (assoc/disassoc -> hapd-events.log ;
    # logger_stdout en conf ne sort rien, stdout est bufferise).
    # Un seul : tuer l'ancien si l'AP est recree (il meurt avec hostapd).
    pgrep -f "hostapd_cli.*aawifi-hapd-event" | while read -r p; do kill "$p" 2>/dev/null; done
    hostapd_cli -p /var/run/hostapd -i wlan0 -a "$D/aawifi-hapd-event.sh" -B 2>/dev/null
    log "AP up (t=$(upt))"
}

ap_down() {
    [ -f "$FLAG" ] || return 0
    rm -f "$FLAG" /tmp/aa-ap-ready
    log "AP down, restoring wifi client"
    iptables -D INPUT -i wlan0 -p tcp --dport "$AP_PORT" -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -p tcp --dport 22 -s 192.168.53.0/24 -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -p icmp -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -p udp --dport 67:68 -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -p udp --dport 53 -j ACCEPT 2>/dev/null
    iptables -D INPUT -i wlan0 -p tcp --dport 80 -j ACCEPT 2>/dev/null
    killall -q hostapd udhcpd captivefix 2>/dev/null
    pgrep -f "hostapd_cli.*aawifi-hapd-event" | while read -r p; do kill "$p" 2>/dev/null; done
    ifconfig wlan0 down 2>/dev/null
    ifconfig wlan0 up 2>/dev/null
    [ -x "$CLIENT" ] && setsid "$CLIENT" >/dev/null 2>&1 &
    log "client daemon relaunched"
}

log "aawatchd starting (ssid=$AP_SSID idle=${IDLE_MAX}s)"
mkdir -p /tmp/aawifi-native-probe
# Adresse AP sur lo des +31 s (rapport §76) : jciAAPA (demarre a ~+40 s)
# ouvre son listener 5288 vers +44 s, avant que wlan0 porte l'IP (+44..+48 s)
# -> update rc=-1 -> relance SM 13 s. Un bind ne demande qu'une adresse
# locale : avec 192.168.53.1/32 sur lo, le premier essai peut reussir.
ip addr add "$AP_IP"/32 dev lo 2>/dev/null && log "lo: $AP_IP/32 added (uptime $(cut -d. -f1 /proc/uptime)s)"
idle=0
devhold=0
tick=0
# §89 : journal hostapd (niveau info, horodate) en RAM ; copie sur incident.
# (hostapd 2.6 n'a pas d'option -f : lance au premier plan, sortie redirigee.)
HAPD_LOG=/tmp/aa-hostapd-run.log
PPLOG=$D/aawppd.log
ap_seen=0
ap_mark=0
ap_heals=0
# Auto-guerison (§88-89) : le telephone recoit les identifiants mais ne peut
# pas rejoindre l'AP (WifiConnectStatus != 0, ex. -11) en boucle. Apres 2
# echecs sans session TCP, on sauvegarde un instantane puis on relance l'AP
# (au plus 3 fois par demarrage).
ap_incident() {
    dir=$D/incident-$(date -u +%Y%m%d-%H%M%S)
    mkdir -p "$dir"
    { cat /proc/uptime; date -u; hostapd_cli -p /var/run/hostapd -i wlan0 status; hostapd_cli -p /var/run/hostapd -i wlan0 all_sta; iw dev; ip addr; } > "$dir/state.txt" 2>&1
    dmesg | tail -150 > "$dir/dmesg.txt" 2>&1
    tail -200 "$HAPD_LOG" > "$dir/hostapd.txt" 2>/dev/null
    tail -120 "$PPLOG" > "$dir/aawppd.txt" 2>/dev/null
    log "ap: incident snapshot $dir ($1)"
}
ap_watch() {
    if [ ! -f "$FLAG" ]; then ap_seen=0; return; fi
    if [ "$ap_seen" -eq 0 ]; then
        ap_seen=1; ap_mark=$(wc -l < "$PPLOG" 2>/dev/null || echo 0)
        return
    fi
    [ -n "$peer" ] && return
    fails=$(tail -n +"$((ap_mark + 1))" "$PPLOG" 2>/dev/null | grep -c 'WifiConnectStatus st=[1-9]')
    [ "$fails" -ge 2 ] || return
    if [ "$ap_heals" -ge 3 ]; then
        [ "$ap_heals" -eq 3 ] && log "ap: $fails join failures, heal limit reached" && ap_heals=4
        return
    fi
    ap_incident "$fails phone join failures"
    ap_heals=$((ap_heals + 1))
    log "ap: restarting AP (heal $ap_heals/3)"
    ap_down
    [ "$acc_off_now" = 1 ] || start_prepare
    ap_seen=0
}
seen_peers=
had_session=
usb_prev=0
rx0=
rx_mark=0
# Confirmation d'appairage BT (rapport §78-79, accord utilisateur) : apres
# la session AA sans fil, jciAAPA emet StartBtConnection ; BCA attend alors le
# BluetoothPairingRequest du telephone, qu'il n'envoie souvent qu'au bout de
# ~2 min (envoi periodique). Le telephone etant deja appaire et connecte en BT
# (canal WPP actif), on donne a jciAAPA la reponse que BCA lui donnerait :
# com.jci.aapa.BTPairingResult(true) -> ActivateAapSession -> projection.
# Message de substitution assume : retirer bt_confirm_tick pour revenir au
# comportement d'origine.
RLOG=/var/log/running_log/log
bt_state=0
bt_t0=0
bt_since=
bt_lines() { tail -n 600 "$RLOG" 2>/dev/null | grep -a -E "$1" | awk -v s="$bt_since" '$1 >= s'; }
# §85 : ecoute directe du signal StartBtConnection sur le bus HMI (la lecture
# de running_log ajoutait 1.4-2.5 s : ecriture differee). Ne confirme que si
# une session AA sans fil est etablie sur 192.168.53.1:5288. Le chemin par le
# journal (bt_confirm_tick) reste en secours et ne renvoie pas si deja fait.
AP_HEX=$(echo "$AP_IP" | awk -F. '{printf "%02X%02X%02X%02X", $4, $3, $2, $1}'):$(printf '%04X' "$AP_PORT")
BT_MON_MATCH="type='signal',interface='com.jci.aapa',member='StartBtConnection'"
bt_send() {
    dbus-send --address=unix:path=/tmp/dbus_service_socket --print-reply --reply-timeout=1500         --dest=com.jci.aapa /com/jci/aapa com.jci.aapa.BTPairingResult boolean:true >/dev/null 2>&1
}
bt_monitor() {
    dbus-monitor --address unix:path=/tmp/dbus_hmi_socket "$BT_MON_MATCH" 2>/dev/null |
    while read -r l; do
        case "$l" in
            *member=StartBtConnection*)
                # §86 : lecture directe de /proc/net/tcp (session ESTABLISHED
                # sur l'IP:port AP) au lieu de netstat/pgrep
                # (~1.5 s sous la charge du boot) ; heure notee avant l'envoi
                # (bt_send attend jusqu'a 1.5 s une reponse qui ne vient pas).
                grep -q "$AP_HEX [0-9A-F]*:[0-9A-F]* 01 " /proc/net/tcp || continue
                : > /tmp/aa-bt-sent
                t=$(upt)
                bt_send
                log "bt: StartBtConnection signal -> BTPairingResult(true) sent (t=$t)"
                ;;
        esac
    done
}
bt_monitor_ensure() {
    pgrep -f "member='StartBtConnection'" >/dev/null 2>&1 && return
    bt_monitor &
    log "bt: HMI bus monitor started (t=$(upt))"
}
# §196 : a la coupure du contact le CMU passe en veille (Power Hold=1,
# Bluetooth actif) ; jciAAPA ferme la projection mais le telephone rouvre
# aussitot le canal WPP, recoit les identifiants et rejoint une AP qui
# s'eteint -> erreur 21. Suivi de NotifyAccChange sur le bus service
# (svcjciblmsystem, §149 : 1er argument int32 1 = ACC OFF, 0 = ACC ON, le
# signal precede la chute d'ACC_Sense de ~2 s).
ACC_MON_MATCH="type='signal',interface='com.jci.blmsystem.Interface',member='NotifyAccChange'"
acc_monitor() {
    acc_sig=0
    dbus-monitor --address unix:path=/tmp/dbus_service_socket "$ACC_MON_MATCH" 2>/dev/null |
    while read -r l; do
        case "$l" in
            *member=NotifyAccChange*) acc_sig=1 ;;
            *int32*)
                if [ "$acc_sig" = 1 ]; then
                    acc_sig=0
                    case "$l" in
                        *"int32 1"*) : > "$ACCFLAG"; log "acc: OFF (NotifyAccChange)" ;;
                        *"int32 0"*) rm -f "$ACCFLAG"; log "acc: ON" ;;
                    esac
                fi
                ;;
        esac
    done
}
acc_monitor_ensure() {
    pgrep -f "member='NotifyAccChange'" >/dev/null 2>&1 && return
    acc_monitor &
    log "acc: service bus monitor started (t=$(upt))"
}
# §196 revue : le GPIO (ACC_Sense, ~2 s apres le signal) n'ecrit JAMAIS le
# drapeau — acc_off_now = drapeau pose OU GPIO a 0. Le report (pas de
# aawppd/start_prepare) est immediat ; les actions d'extinction (kill
# aawppd, ap_down) n'ont lieu que si acc_off_now tient >= 5 s d'uptime sans
# interruption — le trou d'ACC du demarreur (~1 s, journal du 12/12) ne
# coupe donc pas le canal WPP en pleine session. Auto-guerison seule : un
# signal ON manque se corrige si le GPIO vaut 1 depuis >= 10 s.
AA_ACC_GPIO=${AA_ACC_GPIO:-/sys/class/gpio/ACC_Sense/value}
acc_now() { cut -d. -f1 /proc/uptime; }
acc_tick() {
    acc_gpio=$(cat "$AA_ACC_GPIO" 2>/dev/null)
    if [ -f "$ACCFLAG" ] || [ "$acc_gpio" = 0 ]; then acc_off_now=1; else acc_off_now=0; fi
    now=$(acc_now)
    if [ -f "$ACCFLAG" ] && [ "$acc_gpio" = 1 ]; then
        [ -z "$acc_on_since" ] && acc_on_since=$now
        if [ $((now - acc_on_since)) -ge 10 ]; then
            rm -f "$ACCFLAG"
            acc_off_now=0
            acc_on_since=
            log "acc: flag cleared (gpio on 10 s)"
        fi
    else
        acc_on_since=
    fi
    if [ "$acc_off_now" = 1 ]; then
        [ -z "$acc_off_since" ] && acc_off_since=$now
        if [ "$acc_down" = 0 ] && [ $((now - acc_off_since)) -ge 5 ]; then
            acc_down=1
            pgrep -f "$D/aawppd" | while read -r p; do kill "$p" 2>/dev/null; done
            log "acc off 5 s: WPP stopped"
        fi
        if [ "$acc_down" = 1 ] && [ -z "$peers" ] && [ -f "$FLAG" ] && [ ! -f /tmp/aa-dev-hold ]; then
            ap_down
            log "acc off: AP down"
        fi
    else
        acc_off_since=
        [ "$acc_down" = 1 ] && log "acc: ON, resuming"
        acc_down=0
        acc_pts_warned=
    fi
}
bt_confirm_tick() {
    [ "$bt_state" -eq 0 ] && return
    up=$(cut -d. -f1 /proc/uptime)
    if [ -n "$(bt_lines 'ActivateAapSession\) Activate AAP session')" ]; then
        log "bt: ActivateAapSession seen (state $bt_state, uptime ${up}s)"
        bt_state=0; return
    fi
    if [ $((up - bt_t0)) -gt 90 ]; then
        log "bt: no StartBtConnection/activation within 90 s, giving up (uptime ${up}s)"
        bt_state=0; return
    fi
    if [ "$bt_state" -eq 2 ] && [ -n "$(bt_lines 'AAPA_BTPairingResult_svc\) called')" ]; then
        log "bt: BTPairingResult received by jciAAPA (uptime ${up}s)"
        bt_state=3
    fi
    [ "$bt_state" -eq 1 ] || return
    [ -n "$(bt_lines 'StartBTConnection\) Start BT connection')" ] || return
    if [ -f /tmp/aa-bt-sent ] || [ -n "$(bt_lines 'AAPA_BTPairingResult_svc\) called')" ]; then
        bt_state=2; return
    fi
    pgrep -f "$D/aawppd" >/dev/null 2>&1 || { log "bt: StartBtConnection but no WPP channel, not confirming"; bt_state=0; return; }
    # --print-reply obligatoire (§80) : sans lui, dbus-send pose le drapeau
    # NO_REPLY_EXPECTED et jciAAPA ignore l'appel (aucun AAPA_BTPairingResult_svc).
    # La methode est asynchrone et ne repond pas : NoReply attendu, sans effet.
    bt_send
    log "bt: StartBtConnection seen -> BTPairingResult(true) sent (uptime ${up}s)"
    bt_state=2
}
rx_bytes() { iptables -L INPUT -v -n -x 2>/dev/null | awk '/dpt:'"$AP_PORT"'/ {print $2; exit}'; }
# Preparation des le demarrage (rapport §71) : sans attendre le pts WPP, on
# monte l'AP et on recree le listener ; le telephone, qui ouvre WPP vers
# +36 s, recoit alors ses identifiants immediatement (avant : +60 s).
# En tache de fond : la boucle principale reste libre pour lancer aawppd
# des que le pts apparait.
if usb_aa_present; then
    log "boot: USB AA device present, AP/session prepared on demand only"
else
    log "boot: launching background prepare (uptime $(cut -d. -f1 /proc/uptime)s)"
    start_prepare
fi
pgrep -f "member='StartBtConnection'" | while read -r p; do kill "$p" 2>/dev/null; done
bt_monitor_ensure
pgrep -f "member='NotifyAccChange'" | while read -r p; do kill "$p" 2>/dev/null; done
rm -f "$ACCFLAG"
acc_off_now=0
acc_off_since=
acc_on_since=
acc_down=0
acc_pts_warned=
acc_monitor_ensure
log "time: system clock left untouched (§201)"
# Horodatage des evenements de la chaine (result.log n'a pas d'heure, §71).
PROBE_LOG=/tmp/aawifi-native-probe/result.log
probe_n=0
probe_follow() {
    [ -f "$PROBE_LOG" ] || { probe_n=0; return; }
    n=$(wc -l < "$PROBE_LOG")
    [ "$n" -lt "$probe_n" ] && probe_n=0
    [ "$n" -gt "$probe_n" ] || return
    up=$(cut -d. -f1 /proc/uptime)
    sed -n "$((probe_n + 1)),${n}p" "$PROBE_LOG" | while read -r l; do log "probe: $l (uptime ${up}s)"; done
    probe_n=$n
}
while :; do
    tick=$((tick + 1))
    probe_follow
    [ $((tick % 15)) -eq 0 ] && { bt_monitor_ensure; acc_monitor_ensure; }
    [ $((tick % 5)) -eq 0 ] && ap_watch
    # horodatage des connexions telephone (mesure du delai demarrage -> AA).
    # Nouvelle session = un peer ESTABLISHED pas encore vu (une socket
    # ESTABLISHED morte de l'ancien telephone ne masque pas la nouvelle).
    # lecture directe de /proc/net/tcp (netstat -tn prenait ~1 s de CPU toutes
    # les 2 s, §114) ; pair = adresse distante hexadecimale du noyau.
    peers=$(awk -v a="$AP_HEX" '$2 == a && $4 == "01" {print $3}' /proc/net/tcp | sort -u)
    peer=$(echo "$peers" | head -1)
    new_peer=
    for p in $peers; do
        case " $seen_peers " in
            *" $p "*) ;;
            *) new_peer=$p ;;
        esac
    done
    if [ -n "$new_peer" ]; then
        log "tcp: phone connected from $(hex_peer "$new_peer") (uptime $(cut -d. -f1 /proc/uptime)s)"
        rx0=$(rx_bytes); rx_mark=0
        bt_state=1; bt_t0=$(cut -d. -f1 /proc/uptime); rm -f /tmp/aa-bt-sent
        bt_since=$(date -d "@$(( $(date +%s) - 10 ))" +%H:%M:%S 2>/dev/null || date +%H:%M:%S)
    fi
    seen_peers=$(echo $peers $seen_peers | tr ' ' '
' | sort -u | tr '
' ' ')
    if [ -z "$peers" ]; then
        [ -n "$had_session" ] && log "tcp: phone session closed (uptime $(cut -d. -f1 /proc/uptime)s)"
        had_session=
        seen_peers=
        bt_state=0
    else
        had_session=1
    fi

    # ACC (§196) : report immediat si contact coupe, actions d'extinction
    # apres 5 s continus seulement, auto-guerison si signal ON manque.
    acc_tick

    # indication seulement : AA filaire USB (AOA) present/absent
    if usb_aa_present; then
        [ "$usb_prev" = 0 ] && log "usb-aa: active"
        usb_prev=1
    else
        [ "$usb_prev" = 1 ] && log "usb-aa: gone"
        usb_prev=0
    fi
    bt_confirm_tick
    # Debut probable de la video = flux telephone -> CMU > 300 kB (§76).
    if [ -n "$peer" ] && [ "$rx_mark" -eq 0 ]; then
        rx=$(rx_bytes)
        if [ -n "$rx" ] && [ -n "$rx0" ] && [ $((rx - rx0)) -gt 300000 ]; then
            log "tcp: >300 kB received from phone, video likely flowing (uptime $(cut -d. -f1 /proc/uptime)s)"
            rx_mark=1
        fi
    fi
    claimed=0
    for pts in /dev/pts/[0-9]*; do
        [ -c "$pts" ] || continue
        if pgrep -f "aawppd $pts" >/dev/null 2>&1; then
            claimed=$((claimed + 1))
            continue
        fi
        # aawppd tout de suite : il attend lui-meme le listener 5288,
        # la preparation AP/session continue en tache de fond.
        PPLOG=$D/aawppd.log
        if [ -f "$PPLOG" ] && [ "$(wc -c < "$PPLOG" 2>/dev/null || echo 0)" -gt 200000 ]; then
            mv "$PPLOG" "$PPLOG.1"
        fi
        echo "=== $(date '+%Y-%m-%d %H:%M:%S') pts $pts uptime $(cut -d. -f1 /proc/uptime)s" >> "$PPLOG"
        if [ "$acc_off_now" = 1 ]; then
            [ -z "$acc_pts_warned" ] && { log "acc off: pts $pts deferred"; acc_pts_warned=1; }
            continue
        fi
        if [ -z "$AP_KEY" ]; then
            [ -z "$key_warned" ] && { log "pts $pts: no valid AP_KEY, deferring aawppd"; key_warned=1; }
            continue
        fi
        if ! read_bssid; then
            # wlan0 pas encore la (preparation en cours) : le pts sera
            # repris au prochain tour de boucle, jamais de bssid faux.
            [ -z "$bssid_warned" ] && { log "pts $pts: wlan0 MAC unavailable ($AA_WLAN_ADDR), deferring aawppd"; bssid_warned=1; }
            continue
        fi
        log "new pts $pts -> aawppd (uptime $(cut -d. -f1 /proc/uptime)s)"
        "$D/aawppd" "$pts" "$AP_SSID" "$AP_KEY" "$AP_BSSID" "$AP_IP" "$AP_PORT" -f "$AP_FREQ" >> "$PPLOG" 2>&1 &
        if [ ! -f "$FLAG" ] && ! prep_running; then
            start_prepare
        fi
        claimed=$((claimed + 1))
    done
    if [ -f /tmp/aa-dev-hold ]; then
        if [ "$devhold" -eq 0 ]; then
            log "dev-hold: /tmp/aa-dev-hold present, ap_down suspended"
            devhold=1
        fi
    elif [ "$devhold" -ne 0 ]; then
        log "dev-hold: released"
        devhold=0
    fi
    # Une session Wi-Fi 5288 etablie n'est jamais "idle" (§186).
    if [ "$claimed" -eq 0 ] && [ -z "$peers" ] && [ -f "$FLAG" ]; then
        idle=$((idle + 1))
        if [ "$idle" -ge "$IDLE_MAX" ]; then
            if [ -f /tmp/aa-dev-hold ] || prep_running; then
                idle=$((IDLE_MAX - 10))
            else
                ap_down
                idle=0
            fi
        fi
    else
        idle=0
    fi
    # Boucle rapide tant qu'une confirmation BT est attendue (§81).
    if [ "$bt_state" -ne 0 ]; then sleep 0.5; else sleep 2; fi
done
