. "$(dirname "$0")/../_common.sh"
# Surgical : remove only the __aio13_begin..__aio13_end appended ranges.
# A file restored by an older/other module (05 whole-file backup, module 09
# legacy end-of-file delete) simply has no marker -> nothing to do. If the
# begin marker is present but the end marker is lost, the block is broken:
# fall back to the whole-file backup.
modlog "uninstall AA notification tweaks"
for F in /jci/gui/apps/system/js/systemApp.js \
         /jci/gui/apps/btpairing/js/btpairingApp.js
do
  [ -f "$F" ] || continue
  if grep -q '__aio13_begin' "$F" && grep -q '__aio13_end' "$F"
  then
    sed -i '/^\/\* __aio13_begin \*\//,/^\/\* __aio13_end \*\//d' "$F"
  elif grep -q '__aio13_begin' "$F" || grep -q '__aio13_end' "$F"
  then
    restore_file "$F" && modlog "$(basename "$F"): marker broken, restored from backup"
  fi
done
sync
modlog "done"
