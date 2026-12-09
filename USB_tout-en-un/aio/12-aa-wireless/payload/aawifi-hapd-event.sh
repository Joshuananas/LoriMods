#!/bin/sh
# hostapd_cli -a action script ($1=interface, $2=evenement, args).
# Trace assoc/disassoc dans hapd-events.log (rotation 64 Ko -> .1).
L=/data_persist/aawifi/hapd-events.log
if [ -f "$L" ] && [ "$(wc -c < "$L" 2>/dev/null)" -gt 65536 ]; then
    mv "$L" "$L.1"
fi
echo "$(date '+%F %T') $*" >> "$L"
