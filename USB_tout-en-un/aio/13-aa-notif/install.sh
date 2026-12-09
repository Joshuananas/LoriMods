. "$(dirname "$0")/../_common.sh"
# AA notifications polish : two stock-GUI cosmetic fixes.
#  A) btpairingApp.js : while Android Auto is the visible app, suppress the
#     "AudioDisconnected" status-bar notification (the AA link drops the
#     phone's BT media route and the SBN is misleading). AudioConnected
#     still shows.
#  B) systemApp.js : the boot "source reconnect" dialog says "USB device"
#     for AndroidAuto even on a wireless session ; retitle it with a
#     localized literal.
SYS=/jci/gui/apps/system/js/systemApp.js
BT=/jci/gui/apps/btpairing/js/btpairingApp.js
modlog "install AA notification tweaks"

# --- systemApp.js : track AA visibility + retitle the reconnect dialog. ---
if [ -f "$SYS" ] && ! grep -q '__aio13_begin' "$SYS"
then
  bak_file "$SYS"
  cat >> "$SYS" <<'JS'
/* __aio13_begin */
/* __aio13: Android Auto notification tweaks (module 13). Tracks AA's
 * StatusMenuVisible state for btpairingApp and retitles the boot source
 * reconnect dialog for audioSource "AndroidAuto" (stock says USB). All
 * accesses guarded ; never throws. */
(function () {
    if (typeof systemApp === "undefined" || !systemApp.prototype) return;
    if (systemApp.prototype.__aio13Wrapped) return;
    systemApp.prototype.__aio13Wrapped = true;
    try {
        var visMsg = systemApp.prototype._StatusMenuVisibleAndroidAutoMsgHandler;
        if (typeof visMsg === "function") {
            systemApp.prototype._StatusMenuVisibleAndroidAutoMsgHandler = function (msg) {
                try {
                    if (msg && msg.params && msg.params.payload &&
                        msg.params.payload.appName === "androidauto") {
                        window.__aio13_aaVisible = (msg.params.payload.state === "Visible");
                    }
                } catch (e) {}
                return visMsg.apply(this, arguments);
            };
        }
        function aio13AaText(kind) {
            try {
                var lang = framework.localize.getCurrentLanguage();
                if (lang === "fr_FR" || lang === "fr_CN") {
                    return (kind === "fail")
                        ? "Android Auto n'est pas disponible. Reconnectez le téléphone (sans fil ou USB)."
                        : "Reconnexion d'Android Auto…";
                }
            } catch (e) {}
            return (kind === "fail")
                ? "Android Auto is not available. Reconnect the phone (wireless or USB)."
                : "Reconnecting Android Auto…";
        }
        function aio13Retitle(self, kind) {
            try {
                var ctx = self && self._currentContext;
                if (ctx && ctx.params && ctx.params.payload &&
                    ctx.params.payload.audioSource === "AndroidAuto" &&
                    self._currentContextTemplate &&
                    self._currentContextTemplate.dialog3Ctrl &&
                    typeof self._currentContextTemplate.dialog3Ctrl.setText1 === "function") {
                    self._currentContextTemplate.dialog3Ctrl.setText1(aio13AaText(kind));
                }
            } catch (e) {}
        }
        var readyRec = systemApp.prototype._readySourceReconnect;
        if (typeof readyRec === "function") {
            systemApp.prototype._readySourceReconnect = function () {
                var r = readyRec.apply(this, arguments);
                aio13Retitle(this, "reconnect");
                return r;
            };
        }
        var readyFail = systemApp.prototype._readySourceReconnectFailed;
        if (typeof readyFail === "function") {
            systemApp.prototype._readySourceReconnectFailed = function () {
                var r = readyFail.apply(this, arguments);
                aio13Retitle(this, "fail");
                return r;
            };
        }
    } catch (e) {}
})();
/* __aio13_end */
JS
  grep -q '__aio13_end' "$SYS" \
    && modlog "systemApp.js: AA visibility tracked, reconnect dialog retitled" \
    || { modlog "ERROR: systemApp.js append failed, restoring"; restore_file "$SYS"; }
fi

# --- btpairingApp.js : skip the AudioDisconnected SBN while AA is visible. ---
if [ -f "$BT" ] && ! grep -q '__aio13_begin' "$BT"
then
  bak_file "$BT"
  cat >> "$BT" <<'JS'
/* __aio13_begin */
/* __aio13: while Android Auto is the visible app (flag set by the
 * systemApp.js block of module 13), the AA session drops the phone's BT
 * media route — the stock "AudioDisconnected" SBN is misleading. Skip it
 * only in that case ; AudioConnected and non-AA disconnects pass through. */
(function () {
    if (typeof btpairingApp === "undefined" || !btpairingApp.prototype) return;
    if (btpairingApp.prototype.__aio13Wrapped) return;
    btpairingApp.prototype.__aio13Wrapped = true;
    try {
        var sbnMsg = btpairingApp.prototype._SbnAudioConnectionStatusMsgHandler;
        if (typeof sbnMsg !== "function") return;
        btpairingApp.prototype._SbnAudioConnectionStatusMsgHandler = function (msg) {
            try {
                if (msg && msg.params && msg.params.payload &&
                    msg.params.payload.SbnAudioStatus === false &&
                    typeof window !== "undefined" && window.__aio13_aaVisible === true) {
                    log.debug("aio13: AudioDisconnected SBN suppressed (Android Auto visible)");
                    return;
                }
            } catch (e) {}
            return sbnMsg.apply(this, arguments);
        };
    } catch (e) {}
})();
/* __aio13_end */
JS
  grep -q '__aio13_end' "$BT" \
    && modlog "btpairingApp.js: AudioDisconnected SBN suppressed under AA" \
    || { modlog "WARN: btpairingApp.js append failed, restoring"; restore_file "$BT"; }
fi
