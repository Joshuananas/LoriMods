. "$(dirname "$0")/../_common.sh"
# AA Wireless : Android Auto natif sans fil direct telephone <-> CMU.
# La chaine libaawifi-chain.so se preload sur jciAAPA (elle recharge
# l'original libpatch-blmjciaapa.so via son RUNPATH /data_persist/aawifi).
# aawatchd (boot hook stage_gap2) bascule wlan0 en AP "Mazda Connect" quand
# le telephone ouvre le canal RFCOMM WPP, puis revient en client.
DIR=/data_persist/aawifi
P="$(dirname "$0")/payload"
STATE="${BACKUP_ROOT}/12-aa-wireless"
HOOK=/data/opencmu/boot.d/78-aa-wireless.sh

modlog "install AA wireless"

# Requires oem-aa-mod already installed (libpatch preload present).
if ! grep -q 'oem-aa-mod/libpatch-blmjciaapa.so' /jci/sm/sm.conf; then
  modlog "oem-aa-mod absent, skipped"
  exit 0
fi
mkdir -p "${BACKUP_ROOT}"

# --- A) WCP variant of sm.conf, surgical : transforme la conf UCP en WCP
# en remplacant les lignes qui different de sm_WCP.conf (payload wcp-lines.txt,
# format: "R<TAB>ligne_ucp<TAB>ligne_wcp" / "I<TAB>service<TAB>ancre<TAB>ligne").
# Applique seulement si la ligne UCP est presente ; ce qui est applique est
# consigne dans $STATE.wcp pour un revert exact a l'uninstall.
F=/jci/sm/sm.conf
WCF="$P/wcp-lines.txt"
# Revert state: keep existing non-empty records (re-install); each applied
# line is appended only if not already recorded.
[ -f "$STATE.wcp" ] || : > "$STATE.wcp"
# (BusyBox grep has no -x: exact-line match via awk)
wcp_rec() { awk -v l="$1" '$0==l{f=1;exit}END{exit !f}' "$STATE.wcp" 2>/dev/null \
  || printf '%s\n' "$1" >> "$STATE.wcp"; }
if [ -f "$WCF" ]; then
  # R = remplacer une ligne entiere ; I = inserer une ligne apres l'ancre
  # a l'interieur du bloc <service name="blk"> (2 passes : R puis I).
  while IFS="$(printf '\t')" read -r t a b c
  do
    [ "$t" = "R" ] || continue
    if grep -qF "$a" "$F"; then
      awk -v o="$a" -v n="$b" '{if($0==o)print n;else print}' "$F" > "$F.new" \
        && mv "$F.new" "$F"
      wcp_rec "$(printf 'R\t%s\t%s' "$a" "$b")"
    elif grep -qF "$b" "$F"; then
      wcp_rec "$(printf 'R\t%s\t%s' "$a" "$b")"  # deja en forme WCP
    fi
  done < "$WCF"
  while IFS="$(printf '\t')" read -r t a b c
  do
    [ "$t" = "I" ] || continue
    # deja present dans le bloc ?
    awk -v blk="$a" -v nl="$c" '
      index($0,"name=\"" blk "\""){inb=1}
      inb && $0==nl {found=1;exit}
      index($0,"</service>"){inb=0}
      END{exit !found}' "$F" && { wcp_rec "$(printf 'I\t%s\t%s' "$a" "$c")"; continue; }
    awk -v blk="$a" -v anch="$b" -v nl="$c" '
      index($0,"name=\"" blk "\""){inb=1}
      inb && !done && $0==anch {print; print nl; done=1; next}
      index($0,"</service>"){inb=0}
      {print}
      END{exit !done}' "$F" > "$F.new" \
      && mv "$F.new" "$F" \
      && wcp_rec "$(printf 'I\t%s\t%s' "$a" "$c")" \
      || rm -f "$F.new"
  done < "$WCF"
  modlog "sm.conf: $(wc -l < "$STATE.wcp" | tr -d ' ') WCP line(s) applied"
else
  modlog "WARN: wcp-lines.txt missing, sm.conf left UCP"
fi

# --- B) jciAAPA reset_board="yes" -> "no" (sur la ligne service seulement).
for conf in sm.conf sm_WCP.conf; do
  f="/jci/sm/$conf"
  [ -e "$f" ] || continue
  grep 'name="jciAAPA"' "$f" | grep -q 'reset_board="yes"' || continue
  sed -i '/name="jciAAPA"/s/reset_board="yes"/reset_board="no"/' "$f"
  awk -v l="$conf" '$0==l{f=1;exit}END{exit !f}' "$STATE.resetboard" 2>/dev/null \
    || echo "$conf" >> "$STATE.resetboard"
done

# SDP announce : put the official AA UUID on serialPort id=14 'Android
# VDT' in BdsConfiguration.xml (uuidServer + uuidClient). This is what
# makes the phone see 'AA wireless available on this vehicle'. Idem-
# potent : only touches the id="14" line if present.
BDS=/jci/bds/BdsConfiguration.xml
AUUID=4DE17A0052CB11E6BDF40800200C9A66
if grep -q 'serialPort id="14"' "$BDS"; then
  bak_file "$BDS"
  sed -i 's|\(<serialPort id="14"[^>]*uuidServer="\)[A-Za-z0-9]*|\1'"$AUUID"'|;s|\(<serialPort id="14"[^>]*uuidClient="\)[A-Za-z0-9]*|\1'"$AUUID"'|' "$BDS"
  modlog "BdsConfiguration.xml: AA UUID on serialPort 14"
else
  modlog "WARN: serialPort id=14 not found in BdsConfiguration.xml"
fi

# --- C) devicemanager : activer le transport Wi-Fi natif.
DM=/etc/devmgr_config_master.xml
if [ -f "$DM" ]; then
  bak_file "$DM"
  sed -i 's|<name>bWifiSupport</name><value>@board@</value>|<name>bWifiSupport</name><value>TRUE</value>|;
          s|<name>bOOBSupport</name><value>@board@</value>|<name>bOOBSupport</name><value>TRUE</value>|;
          s|<name>uiAppLaunchSetting</name><value>4</value>|<name>uiAppLaunchSetting</name><value>20</value>|' "$DM"
  modlog "devmgr_config_master.xml: wifi+oob on, uiAppLaunchSetting=20"
fi

# --- D) blmjciaapa.so : patch ConvertBtAddrFromString (adresses MAC en
# minuscules normalisees en majuscules). Uniquement sur le stock 74.00.324A.
SO=/jci/aapa/blmjciaapa.so
SO_STOCK=486628ae7b5be7c80527968a0b85ae38
SO_PATCHED=81019ebc4dfab78665fe3cb7935185d2
if [ -f "$SO" ]; then
  so_md5=$(md5sum "$SO" | awk '{print $1}')
  case "$so_md5" in
    "$SO_PATCHED")
      modlog "blmjciaapa.so: already patched" ;;
    "$SO_STOCK")
      bak_file "$SO"
      printf '\141\000\123\343\040\060\123\042\041\060\113\345\003\000\240\341\337\062\377\353\000\060\240\341\000\000\123\343\354\377\377\012\377\377\377' > /tmp/aawifi-patch.bin
      dd if=/tmp/aawifi-patch.bin of="$SO" bs=1 seek=$((0x87e70)) conv=notrunc 2>/dev/null
      rm -f /tmp/aawifi-patch.bin
      so_md5=$(md5sum "$SO" | awk '{print $1}')
      if [ "$so_md5" = "$SO_PATCHED" ]; then
        modlog "blmjciaapa.so: ConvertBtAddrFromString patched"
      else
        restore_file "$SO"
        modlog "ERROR: blmjciaapa.so patch failed (md5=$so_md5), restored"
      fi ;;
    *)
      modlog "WARN: blmjciaapa.so unknown md5=$so_md5, not patched" ;;
  esac
fi

# --- E) svcjcibca.so : pendant une session Android Auto, pas d'auto-connexion
# A2DP lancee par le CMU vers un AUTRE telephone (le paging BT d'un telephone
# absent affame la radio WL1283 partagee et coupe l'AA sans fil, rapport
# 183-189). Uniquement sur le stock 74.00.324A.
BCA=/jci/bca/svcjcibca.so
BCA_STOCK=bda99366c5d34290bbfae2d39831ccc0
BCA_PATCHED=a96e4b74d29c477579b780727cbfcdf7
if [ -f "$BCA" ]; then
  bca_md5=$(md5sum "$BCA" | awk '{print $1}')
  case "$bca_md5" in
    "$BCA_PATCHED")
      modlog "svcjcibca.so: already patched" ;;
    "$BCA_STOCK")
      bak_file "$BCA"
      printf '\352' | dd of="$BCA" bs=1 seek=$((0x3eccf)) count=1 conv=notrunc 2>/dev/null
      bca_md5=$(md5sum "$BCA" | awk '{print $1}')
      if [ "$bca_md5" = "$BCA_PATCHED" ]; then
        modlog "svcjcibca.so: A2DP auto-connect during AA disabled"
      else
        restore_file "$BCA"
        modlog "ERROR: svcjcibca.so patch failed (md5=$bca_md5), restored"
      fi ;;
    *)
      modlog "WARN: svcjcibca.so unknown md5=$bca_md5, not patched" ;;
  esac
fi

mkdir -p "$DIR"
cp "$P/libaawifi-chain.so" "$DIR/"
cp "$P/libpatch-blmjciaapa.so" "$DIR/"
cp "$P/aawppd" "$P/captivefix" "$P/aawatchd.sh" "$P/aawifi-hapd-event.sh" "$DIR/"
chmod 0755 "$DIR/aawppd" "$DIR/captivefix" "$DIR/aawatchd.sh" "$DIR/aawifi-hapd-event.sh"
chmod 0644 "$DIR/"*.so
printf 'native-wpp-real-v1\n' > "$DIR/enable"

# Replace the jciAAPA preload target with the chain (the chain itself
# pulls the original libpatch via RUNPATH, so both stay active).
for conf in sm.conf sm_WCP.conf; do
  f="/jci/sm/$conf"
  [ -e "$f" ] || continue
  bak_file "$f"
  if grep -q 'libaawifi-chain.so' "$f"; then
    # Chain already installed (re-install): oem-aa-mod re-inserted its
    # libpatch preload -> drop the now-redundant oem line(s).
    sed -i '\|env_value="/data_persist/oem-aa-mod/libpatch-blmjciaapa.so"|d' "$f"
  else
    sed -i 's|env_value="/data_persist/oem-aa-mod/libpatch-blmjciaapa.so"|env_value="/data_persist/aawifi/libaawifi-chain.so"|g' "$f"
  fi
done

# --- F) Boot launcher propre au module : bloc marque dans stage_gap2.sh
# (demarre aawatchd en arriere-plan, ne bloque jamais le boot). On ne depend
# plus du boot.d du paquet dev USB_wifi ; on retire l'ancien hook s'il existe.
SG=/jci/scripts/stage_gap2.sh
rm -f "$HOOK"
if [ -f "$SG" ] && ! grep -q 'aawifi:boot-hook' "$SG"; then
  cat >> "$SG" <<'EOF'
# [aawifi:boot-hook] AA wireless: start aawatchd in background; never block
if [ -f /data_persist/aawifi/enable ]; then
    setsid /bin/sh /data_persist/aawifi/aawatchd.sh >/dev/null 2>&1 &
fi
# [/aawifi:boot-hook]
EOF
  grep -q 'aawifi:boot-hook' "$SG" && modlog "stage_gap2.sh: aawifi boot hook added"
fi

# --- G) Nettoyage : le bloc early-time de stage_1.sh provoquait une boucle
# de redemarrage avant l'ecran Mazda (rapport 198) ; on le retire s'il est
# present sur le CMU (installe par la 1.0.2 pre-rescue).
S1=/jci/scripts/stage_1.sh
if grep -q 'aawifi:early-time' "$S1" 2>/dev/null; then
  sed -i '/\[aawifi:early-time\]/,/\[\/aawifi:early-time\]/d' "$S1"
  modlog "stage_1.sh: early-time hook removed (1.0.2 rescue)"
fi

modlog "AA wireless installed (AP on demand: Mazda Connect)"
