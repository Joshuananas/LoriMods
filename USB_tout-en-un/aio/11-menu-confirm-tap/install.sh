. "$(dirname "$0")/../_common.sh"
# Two-tap confirm mod : on the main menu, the first touch on a coin
# only highlights it ; the app opens on the second touch when the coin
# is already highlighted. Rotary knob behavior is unchanged.
F=/jci/gui/apps/system/controls/MainMenu/js/MainMenuCtrl.js
modlog "install two-tap confirm"
bak_file "$F"
if ! grep -Fq "TwoTapConfirm Mod" "$F"; then
  sed -i 's/this\._invokeSelectCallback(index);/if (index === this._fullyHighlightedIndex) { this._invokeSelectCallback(index); } \/\/ TwoTapConfirm Mod/' "$F"
fi
