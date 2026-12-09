. "$(dirname "$0")/../_common.sh"
# Fullscreen Clock Mod : short press on the status-bar clock opens a
# fullscreen clock overlay ; tap anywhere closes it, gear opens the
# native ClockTab settings. Long press (diag entry) is unchanged.
F=/jci/gui/common/controls/StatusBar/js/StatusBarCtrl.js
C=/jci/gui/common/js/Common.js
modlog "install fullscreen clock"
bak_file "$F"; bak_file "$C"

# 1) Wire the short press on the existing (invisible) clock button.
if ! grep -Fq "_clockBtnSelect" "$F"; then
  sed -i 's/"longPressCallback": this\._clockBtnLongPress\.bind(this),/"longPressCallback": this._clockBtnLongPress.bind(this),\n            "selectCallback": this._clockBtnSelect.bind(this),/' "$F"
fi

# 2) Make the clock button present in every context (stock enables it
#    only on syssettings/DisplayTab for the diag entry sequence).
sed -i 's/this\.statusBar\.enableClockBtn(false);/this.statusBar.enableClockBtn(true); \/\/ Fullscreen Clock Mod/' "$C"

# 3) Append the overlay implementation.
if ! grep -Fq "Fullscreen Clock Mod" "$F"; then
cat >> "$F" <<'JSEOF'

/* Fullscreen Clock Mod : short press on the status-bar clock opens a
 * fullscreen clock overlay. Input is swallowed at document.body in the
 * capture phase so the underlying menu never sees the taps (the
 * MainMenuCtrl listens on document.body). Any tap closes the overlay.
 * Long press on the clock (diag entry) is unchanged. */
var _clockFsOrigSetIcon = StatusBarCtrl.prototype.setIcon;
StatusBarCtrl.prototype.setIcon = function(name, visible, state)
{
    this._iconStates = this._iconStates || {};
    this._iconStates[name] = {v: visible, s: state};
    _clockFsOrigSetIcon.call(this, name, visible, state);
};

var _clockFsOrigUpdateClock = StatusBarCtrl.prototype.updateClock;
StatusBarCtrl.prototype.updateClock = function(currentTime)
{
    if (utility.toType(currentTime) == 'number')
    {
        this._clockLastDate = new Date(currentTime);
    }
    else if (utility.toType(currentTime) == 'date')
    {
        this._clockLastDate = currentTime;
    }
    _clockFsOrigUpdateClock.call(this, currentTime);
};

StatusBarCtrl.prototype._clockBtnSelect = function(btnObj, btnData, params)
{
    this._clockFsToggle();
};

StatusBarCtrl.prototype._clockFsToggle = function()
{
    if (this._clockFsDiv)
    {
        this._clockFsHide();
        return;
    }
    var d = document.createElement('div');
    d.id = 'ClockFullscreen';
    var s = d.style;
    s.position = 'absolute';
    s.top = '0px'; s.left = '0px';
    s.width = '800px'; s.height = '480px';
    s.backgroundColor = 'black';
    s.zIndex = '9999';

    var t = document.createElement('div');
    var ts = t.style;
    ts.position = 'absolute';
    ts.top = '140px'; ts.left = '0px';
    ts.width = '800px';
    ts.textAlign = 'center';
    ts.color = 'white';
    ts.fontSize = '140px';
    ts.fontWeight = '300';
    d.appendChild(t);
    this._clockFsTime = t;

    var dt = document.createElement('div');
    var ds = dt.style;
    ds.position = 'absolute';
    ds.top = '320px'; ds.left = '0px';
    ds.width = '800px';
    ds.textAlign = 'center';
    ds.color = '#888888';
    ds.fontSize = '36px';
    ds.fontWeight = '300';
    d.appendChild(dt);
    this._clockFsDate = dt;

    var st = document.createElement('div');
    var ss = st.style;
    ss.position = 'absolute';
    ss.top = '400px'; ss.left = '0px';
    ss.width = '800px';
    ss.textAlign = 'center';
    d.appendChild(st);
    this._clockFsStatus = st;

    document.body.appendChild(d);
    this._clockFsDiv = d;

    this._clockFsSwallow = function(evt)
    {
        if (evt.stopImmediatePropagation) { evt.stopImmediatePropagation(); }
        else if (evt.stopPropagation) { evt.stopPropagation(); }
        if (evt.preventDefault) { evt.preventDefault(); }
    };
    this._clockFsUp = function(evt)
    {
        this._clockFsSwallow(evt);
        this._clockFsHide();
    }.bind(this);
    var types = ['mousedown', 'mousemove', 'touchstart', 'touchmove'];
    for (var i = 0; i < types.length; i++)
    {
        document.body.addEventListener(types[i], this._clockFsSwallow, true);
    }
    document.body.addEventListener('mouseup', this._clockFsUp, true);
    document.body.addEventListener('touchend', this._clockFsUp, true);

    this._clockFsTick();
    this._clockFsIntId = setInterval(this._clockFsTick.bind(this), 500);
};

StatusBarCtrl.prototype._clockFsTick = function()
{
    var txt = this.clock.innerText;
    if (!txt)
    {
        var d = new Date();
        var h = d.getHours(), m = d.getMinutes();
        if (framework.localize.getTimeFormat() == "12hrs")
        {
            h = (h > 12) ? h - 12 : (h == 0 ? 12 : h);
            txt = h + ':' + (m > 9 ? m : '0' + m);
        }
        else
        {
            txt = (h > 9 ? h : '0' + h) + ':' + (m > 9 ? m : '0' + m);
        }
    }
    if (this._clockFsTime)
    {
        this._clockFsTime.innerText = txt;
    }
    var eco = false;
    try
    {
        eco = (framework.getSharedData("vehsettings", "IgnitionStatus") === false);
    }
    catch (e) { }
    this._clockFsTime.style.color = eco ? '#4d4d4d' : 'white';
    if (this._clockFsDate)
    {
        var dd = this._clockLastDate;
        if (!dd || isNaN(dd.getFullYear()) || dd.getFullYear() < 2020)
        {
            dd = new Date();
        }
        var dj = dd.getDate(), dm = dd.getMonth() + 1;
        this._clockFsDate.innerText = (!eco && dd.getFullYear() >= 2020)
            ? (dj > 9 ? dj : '0' + dj) + '/' + (dm > 9 ? dm : '0' + dm) + '/' + dd.getFullYear()
            : '';
    }
    if (this._clockFsStatus)
    {
        this._clockFsStatus.innerHTML = eco ? '' : this._clockFsStatusHtml();
    }
};

StatusBarCtrl.prototype._clockFsStatusHtml = function()
{
    var h = '';
    var grp = function(inner)
    {
        return '<span style="display:inline-block;vertical-align:middle;margin:0 20px">' +
               inner + '</span>';
    };
    var sig = this._iconStates && this._iconStates['PhoneSignal'];
    if (sig && sig.v)
    {
        var lv = parseInt(sig.s, 10) || 0;
        var bars = '';
        for (var i = 0; i < 5; i++)
        {
            var hh = 8 + i * 5;
            bars += '<span style="display:inline-block;width:11px;height:' + hh + 'px;background:' +
                    (i < lv ? '#bbbbbb' : '#333333') +
                    ';margin-right:4px;vertical-align:bottom"></span>';
        }
        h += grp(bars);
    }
    var batt = this._iconStates && this._iconStates['Batt'];
    if (batt && batt.v)
    {
        var lv = parseInt(batt.s, 10) || 0;
        if (lv > 5) { lv = 5; }
        var fill = Math.round(lv / 5 * 32);
        var bat = '<span style="display:inline-block;position:relative;width:42px;height:22px;' +
                  'border:2px solid #bbbbbb;border-radius:4px">' +
                  '<span style="position:absolute;top:5px;right:-7px;width:4px;height:8px;' +
                  'background:#bbbbbb"></span>' +
                  '<span style="position:absolute;top:2px;left:2px;width:' + fill + 'px;height:14px;' +
                  'background:' + (lv <= 1 ? '#cc6666' : '#bbbbbb') + '"></span></span>';
        h += grp(bat);
    }
    return h;
};

StatusBarCtrl.prototype._clockFsHide = function()
{
    clearInterval(this._clockFsIntId);
    this._clockFsIntId = null;
    var types = ['mousedown', 'mousemove', 'touchstart', 'touchmove'];
    for (var i = 0; i < types.length; i++)
    {
        document.body.removeEventListener(types[i], this._clockFsSwallow, true);
    }
    document.body.removeEventListener('mouseup', this._clockFsUp, true);
    document.body.removeEventListener('touchend', this._clockFsUp, true);
    if (this._clockFsDiv && this._clockFsDiv.parentNode)
    {
        this._clockFsDiv.parentNode.removeChild(this._clockFsDiv);
    }
    this._clockFsDiv = null;
    this._clockFsTime = null;
    this._clockFsDate = null;
};
/* end Fullscreen Clock Mod */
JSEOF
fi
