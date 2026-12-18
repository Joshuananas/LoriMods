. "$(dirname "$0")/../_common.sh"
# Remove AA wireless : revert chirurgical de tout ce que install.sh a fait.
# Ne touche JAMAIS au backup partage de sm.conf (il appartient a 09) : tout
# est revert par contenu de ligne, ce qui reste correct quel que soit
# l'ordre (oem-aa-mod a deja restaure sm.conf.orig -> chaque motif no-op).
DIR=/data_persist/aawifi
STATE="${BACKUP_ROOT}/12-aa-wireless"
HOOK=/data/opencmu/boot.d/78-aa-wireless.sh
F=/jci/sm/sm.conf

modlog "uninstall AA wireless"

# --- Revert des lignes WCP appliquees par l'install (state). ---
if [ -s "$STATE.wcp" ] && [ -f "$F" ]; then
  while IFS="$(printf '\t')" read -r t a b c
  do
    case "$t" in
      R)  # re-remplace la ligne WCP par la ligne UCP (exact match)
          awk -v o="$a" -v n="$b" '{if($0==n)print o;else print}' "$F" > "$F.new" \
            && mv "$F.new" "$F" ;;
      I)  # supprime la ligne inseree dans le bloc <service name="blk">
          awk -v blk="$a" -v nl="$b" '
            index($0,"name=\"" blk "\""){inb=1}
            index($0,"</service>"){inb=0; print; next}
            inb && $0==nl {next}
            {print}' "$F" > "$F.new" && mv "$F.new" "$F" ;;
    esac
  done < "$STATE.wcp"
  rm -f "$STATE.wcp"
fi

# --- reset_board="no" -> "yes" sur la ligne jciAAPA (nous seuls le mettons a no). ---
for conf in sm.conf sm_WCP.conf; do
  f="/jci/sm/$conf"
  [ -e "$f" ] || continue
  sed -i '/name="jciAAPA"/s/reset_board="no"/reset_board="yes"/' "$f"
done
rm -f "$STATE.resetboard"

# --- Preload : repointe vers le libpatch oem-aa-mod, ou supprime les lignes
#     s'il n'est plus la (deja desinstalle).
for conf in sm.conf sm_WCP.conf; do
  f="/jci/sm/$conf"
  [ -e "$f" ] || continue
  sed -i 's|env_value="/data_persist/aawifi/libaawifi-chain.so"|env_value="/data_persist/oem-aa-mod/libpatch-blmjciaapa.so"|g' "$f" 2>/dev/null
  if [ ! -e /data_persist/oem-aa-mod/libpatch-blmjciaapa.so ]; then
    sed -i '\|env_value="/data_persist/oem-aa-mod/|d;\|env_value="/data_persist/aawifi/|d' "$f" 2>/dev/null
  fi
done

# --- Fichiers sauvegardes par bak_file ---
restore_file /jci/bds/BdsConfiguration.xml || true
restore_file /etc/devmgr_config_master.xml || true
restore_file /jci/aapa/blmjciaapa.so || true
restore_file /jci/bca/svcjcibca.so || true

# --- Retire le bloc aawifi de stage_gap2.sh (marqueurs inclus). ---
SG=/jci/scripts/stage_gap2.sh
if grep -q 'aawifi:boot-hook' "$SG" 2>/dev/null; then
  sed -i '/\[aawifi:boot-hook\]/,/\[\/aawifi:boot-hook\]/d' "$SG"
fi

# --- Retire le bloc early-time de stage_1.sh (marqueurs inclus). ---
S1=/jci/scripts/stage_1.sh
if grep -q 'aawifi:early-time' "$S1" 2>/dev/null; then
  sed -i '/\[aawifi:early-time\]/,/\[\/aawifi:early-time\]/d' "$S1"
fi

rm -f "$HOOK"

# --- Stoppe tout ce que le module peut avoir demarre, nettoie l'etat live. ---
pgrep -f aawatchd | while read -r p; do kill "$p" 2>/dev/null; done
pgrep -f aawppd | while read -r p; do kill "$p" 2>/dev/null; done
pgrep -f "member='StartBtConnection'" | while read -r p; do kill "$p" 2>/dev/null; done
killall -q captivefix hostapd udhcpd 2>/dev/null
pgrep -f "hostapd_cli.*aawifi-hapd-event" | while read -r p; do kill "$p" 2>/dev/null; done
ip addr del 192.168.53.1/32 dev lo 2>/dev/null
rm -rf "$DIR"

# Restore the wifi client if the stack is present.
[ -x /data/opencmu/boot.d/76-wifi-client.sh ] && setsid /data/opencmu/boot.d/76-wifi-client.sh >/dev/null 2>&1 &

modlog "AA wireless removed"
