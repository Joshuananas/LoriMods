# ==============================================================
#  Lori Mods - USB drive preparation for Mazda Connect 74.00.324
#  Copyright (C) 2026 Lori Mods - SPDX-License-Identifier: GPL-3.0-or-later
#  WPF UI - Languages: EN / FR / DE / ES / ZH
# ==============================================================
Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName WindowsFormsIntegration
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing

# Launched without a console window: report unexpected errors in a dialog instead
trap {
    [System.Windows.Forms.MessageBox]::Show("Lori Mods: $($_.Exception.Message)", "Lori Mods", "OK", "Error") | Out-Null
    exit 1
}

# Own taskbar identity and icon: the app runs inside powershell.exe, so without
# this Windows shows (and groups it with) the PowerShell icon
Add-Type -Namespace LoriMods -Name Shell -MemberDefinition '[DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);'
[void][LoriMods.Shell]::SetCurrentProcessExplicitAppUserModelID('LoriMods.App')

# Win32 long-path copy: launcher names can exceed MAX_PATH on the key. These
# APIs accept the \\?\ prefix regardless of the LongPathsEnabled registry
# setting, unlike .NET's System.IO which rejects the prefix outright.
if (-not ('LoriMods.LongPath' -as [type])) {
Add-Type -Namespace LoriMods -Name LongPath -MemberDefinition @'
[DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CreateDirectoryW(string path, System.IntPtr attr);
[DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern bool CopyFileW(string src, string dst, bool failIfExists);
static string LP(string p) { return p.StartsWith(@"\\?\") ? p : @"\\?\" + p; }
public static void EnsureDir(string path) {
    if (path.Length <= 3) return;
    string t = path.TrimEnd('\\');
    int i = t.LastIndexOf('\\');
    if (i > 2) EnsureDir(path.Substring(0, i));
    if (!CreateDirectoryW(LP(t), System.IntPtr.Zero)) {
        int e = System.Runtime.InteropServices.Marshal.GetLastWin32Error();
        if (e != 183) throw new System.ComponentModel.Win32Exception(e, path);
    }
}
public static void Copy(string src, string dst) {
    int i = dst.LastIndexOf('\\');
    if (i > 0) EnsureDir(dst.Substring(0, i));
    if (!CopyFileW(LP(src), LP(dst), false)) {
        throw new System.ComponentModel.Win32Exception(System.Runtime.InteropServices.Marshal.GetLastWin32Error(), dst);
    }
}
'@ -ReferencedAssemblies 'System'
}
$IconPath = @((Join-Path $PSScriptRoot 'lori.ico'), (Join-Path $PSScriptRoot 'product\launcher\lori.ico')) | Where-Object { Test-Path $_ } | Select-Object -First 1
$script:formIcon = if ($IconPath) { New-Object System.Drawing.Icon $IconPath } else { $null }

$SrcDir = Join-Path $PSScriptRoot "USB_tout-en-un"
$srcOk = Test-Path (Join-Path $SrcDir "run.sh")
if (-not $srcOk) {
    [System.Windows.Forms.MessageBox]::Show("Dossier source introuvable : $SrcDir", "Erreur", "OK", "Error") | Out-Null
    exit 1
}
$ImgDir = Join-Path $PSScriptRoot "images"
# Your support link, shown at the bottom of the window and in the CMU
# end-of-install message. Replace with your real page (GitHub Sponsors,
# Ko-fi, PayPal...). Same placeholder is in USB_tout-en-un/run.sh.
$TipUrl = "https://ko-fi.com/lorimods"

# ---------- Version: app/build.json (product) > product/build.ps1 (repo) > "dev" ----------
$script:AppVersion = 'dev'
$buildJson = Join-Path $PSScriptRoot 'build.json'
if (Test-Path $buildJson) {
    try { $v = ([IO.File]::ReadAllText($buildJson) | ConvertFrom-Json).version; if ($v) { $script:AppVersion = "$v" } } catch {}
}
if ($script:AppVersion -eq 'dev') {
    foreach ($bp in @((Join-Path $PSScriptRoot 'product\build.ps1'), (Join-Path $PSScriptRoot '..\product\build.ps1'))) {
        if (Test-Path $bp) {
            $m = [regex]::Match([IO.File]::ReadAllText($bp), "version\s*=\s*'([^']+)'")
            if ($m.Success) { $script:AppVersion = $m.Groups[1].Value }
            break
        }
    }
}

# ---------- Persistent settings (%APPDATA%\Lori Mods\settings.json) ----------
$script:settingsPath = Join-Path $env:APPDATA 'Lori Mods\settings.json'
$script:settings = @{}
if (Test-Path $script:settingsPath) {
    try {
        $j = [IO.File]::ReadAllText($script:settingsPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($p in $j.PSObject.Properties) { $script:settings[$p.Name] = $p.Value }
    } catch {}
}
function Save-Settings {
    try {
        $dir = Split-Path $script:settingsPath
        if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
        $o = [ordered]@{}
        foreach ($k in ($script:settings.Keys | Sort-Object)) { $o[$k] = $script:settings[$k] }
        [IO.File]::WriteAllText($script:settingsPath, ($o | ConvertTo-Json), (New-Object System.Text.UTF8Encoding $false))
    } catch {}
}

# ---------- Translations ----------
$script:lang = 'en'
$tr = @{
    title       = @{ fr='Lori Mods'; en='Lori Mods'; de='Lori Mods'; es='Lori Mods'; zh='Lori Mods' }
    subtitle    = @{ fr='Preparation de cle USB - Mazda Connect v74.00.324'; en='USB drive preparation - Mazda Connect v74.00.324'; de='USB-Vorbereitung - Mazda Connect v74.00.324' ; es='Preparacion de USB - Mazda Connect v74.00.324'; zh='USB 驱动器准备 - Mazda Connect v74.00.324' }
    drive       = @{ fr='Cle USB';                                       en='USB drive';                                      de='USB-Stick' ; es='Unidad USB'; zh='USB驱动器' }
    refresh     = @{ fr='Rafraichir';                                    en='Refresh';                                        de='Aktualisieren' ; es='Actualizar'; zh='刷新' }
    grpLori     = @{ fr='Créations Lori Mods'; en='Lori Mods creations'; de='Lori-Mods-Entwicklungen'; es='Creaciones Lori Mods'; zh='Lori Mods 原创功能' }
    loriIntro   = @{ fr='Android Auto sans fil natif, sans dongle — et nos améliorations du quotidien.'; en='Native wireless Android Auto, no dongle — plus our everyday enhancements.'; de='Natives drahtloses Android Auto, ohne Dongle — und unsere Alltagserweiterungen.'; es='Android Auto inalámbrico nativo, sin adaptador, y nuestras mejoras diarias.'; zh='原生无线 Android Auto，无需适配器，以及我们的日常体验改进。' }
    needAA      = @{ fr='Android Auto sans fil nécessite oem-aa-mod : cochez-le dans « Modules communautaires ».'; en='Wireless Android Auto requires oem-aa-mod: tick it under "Community modules".'; de='Drahtloses Android Auto benötigt oem-aa-mod: unter „Community-Module“ aktivieren.'; es='Android Auto inalámbrico requiere oem-aa-mod: márquelo en «Módulos de la comunidad».'; zh='无线 Android Auto 需要 oem-aa-mod：请在“社区模块”中勾选。' }
    legal       = @{ fr='Logiciel libre sous licence GPL-3.0, fourni sans aucune garantie'; en='Free software under the GPL-3.0 licence, provided without any warranty'; de='Freie Software unter der GPL-3.0-Lizenz, ohne jede Gewährleistung'; es='Software libre bajo licencia GPL-3.0, sin ninguna garantía'; zh='基于 GPL-3.0 许可证的自由软件，不提供任何保证' }
    licence     = @{ fr='Licence et composants'; en='Licence and components'; de='Lizenz und Komponenten'; es='Licencia y componentes'; zh='许可证与组件' }
    grpMods     = @{ fr='Modules communautaires'; en='Community modules'; de='Community-Module'; es='Módulos de la comunidad'; zh='社区模块' }
    chkAA       = @{ fr='oem-aa-mod 0.10.0';                             en='oem-aa-mod 0.10.0';                              de='oem-aa-mod 0.10.0' ; es='oem-aa-mod 0.10.0'; zh='OEM-aa-mod 0.10.0' }
    chkAAsub    = @{ fr='Tactile, HUD, navigation 1.6, audio'; en='Touch, HUD, nav 1.6, audio'; de='Touch, HUD, Navi 1.6, Audio'; es='Táctil, HUD, nav 1.6, audio'; zh='触控、HUD、导航 1.6、音频' }
    chkTT       = @{ fr='TouchTune 1.2.1'; en='TouchTune 1.2.1'; de='TouchTune 1.2.1'; es='TouchTune 1.2.1'; zh='TouchTune 1.2.1' }
    chkTTsub    = @{ fr='Tactile Mazda en roulant'; en='Mazda touch while driving'; de='Mazda-Touch während der Fahrt'; es='Táctil Mazda en marcha'; zh='行驶中使用 Mazda 触控' }
    grpAio      = @{ fr='Tweaks communaute (AIO)';                       en='Community tweaks (AIO)';                         de='Community-Tweaks (AIO)' ; es='Tweaks comunidad (AIO)'; zh='社区调整 (AIO)' }
    grpOpt      = @{ fr='Réglages oem-aa-mod'; en='oem-aa-mod settings'; de='oem-aa-mod-Einstellungen'; es='Ajustes de oem-aa-mod'; zh='oem-aa-mod 设置' }
    aio1        = @{ fr='Menu principal en boucle'; en='Looping main menu'; de='Hauptmenü in Schleife'; es='Menú principal en bucle'; zh='主菜单循环' }
    aio2        = @{ fr='Listes en boucle'; en='Looping lists'; de='Listen in Schleife'; es='Listas en bucle'; zh='列表循环' }
    aio3        = @{ fr='Défilement rapide des listes'; en='Faster list scrolling'; de='Schnelleres Listen-Scrollen'; es='Desplazamiento rápido de listas'; zh='列表快速滚动' }
    aio4        = @{ fr='Pas de bips'; en='No beeps'; de='Keine Pieptöne'; es='Sin pitidos'; zh='关闭提示音' }
    aio5        = @{ fr='Passer l''avertissement de démarrage'; en='Skip the start-up warning'; de='Startwarnung überspringen'; es='Omitir el aviso de arranque'; zh='跳过启动警告' }
    aio6        = @{ fr='Caméra de recul sans texte'; en='Reverse camera without text'; de='Rückfahrkamera ohne Text'; es='Cámara trasera sin texto'; zh='倒车影像不显示警告文字' }
    aio7        = @{ fr='Accès rapide au diagnostic'; en='Quick diagnostics access'; de='Schneller Diagnosezugang'; es='Acceso rápido al diagnóstico'; zh='快速进入诊断菜单' }
    aio8        = @{ fr='Pochette d''album agrandie'; en='Bigger album art'; de='Größeres Albumcover'; es='Carátula más grande'; zh='更大的专辑封面' }
    aio9        = @{ fr='Retirer Aha, Stitcher, Pandora, SiriusXM'; en='Remove Aha, Stitcher, Pandora, SiriusXM'; de='Aha, Stitcher, Pandora, SiriusXM entfernen'; es='Quitar Aha, Stitcher, Pandora, SiriusXM'; zh='移除 Aha、Stitcher、Pandora、SiriusXM' }
    aio10       = @{ fr='Horloge plein écran'; en='Fullscreen clock'; de='Vollbild-Uhr'; es='Reloj a pantalla completa'; zh='全屏时钟' }
    aio11       = @{ fr='Menu : ouvrir au 2e appui'; en='Menu: open on 2nd tap'; de='Menü: Öffnen beim 2. Tippen'; es='Menú: abrir al 2.º toque'; zh='主菜单：第二次点击打开' }
    aio12       = @{ fr='Android Auto sans fil (sans adaptateur)'; en='Wireless Android Auto (no adapter)'; de='Android Auto kabellos (ohne Adapter)'; es='Android Auto inalámbrico (sin adaptador)'; zh='无线 Android Auto（无需适配器）' }
    aio13       = @{ fr='Notifications Android Auto'; en='Android Auto notifications'; de='Android-Auto-Meldungen'; es='Notificaciones de Android Auto'; zh='Android Auto 通知' }
    opt_touch   = @{ fr='Écran tactile dans Android Auto'; en='Touchscreen in Android Auto'; de='Touchscreen in Android Auto'; es='Pantalla táctil en Android Auto'; zh='Android Auto 中使用触摸屏' }
    opt_hud     = @{ fr='Guidage sur le HUD'; en='Guidance on the HUD'; de='Zielführung im HUD'; es='Guiado en el HUD'; zh='HUD 显示导航' }
    opt_v16     = @{ fr='Navigation complète (GAL 1.6)'; en='Full navigation (GAL 1.6)'; de='Vollständige Navi (GAL 1.6)'; es='Navegación completa (GAL 1.6)'; zh='完整导航（GAL 1.6）' }
    opt_lat     = @{ fr='Son Android Auto plus réactif'; en='More responsive AA audio'; de='Reaktionsschnellerer AA-Ton'; es='Audio de AA más rápido'; zh='Android Auto 音频更快响应' }
    opt_mute    = @{ fr='Mute = pause de la lecture'; en='Mute pauses playback'; de='Stumm = Wiedergabe pausieren'; es='Silencio = pausa la reproducción'; zh='静音时暂停播放' }
    opt_block   = @{ fr='Pas de lecture automatique'; en='No automatic playback'; de='Keine automatische Wiedergabe'; es='Sin reproducción automática'; zh='不自动播放' }
    opt_unmute  = @{ fr='Son rétabli = lecture lancée'; en='Unmute always starts playback'; de='Ton an = Wiedergabe startet'; es='Quitar silencio inicia la reproducción'; zh='取消静音即开始播放' }
    opt_street  = @{ fr='Nom de rue sur le HUD'; en='Street name on the HUD'; de='Straßenname im HUD'; es='Nombre de la calle en el HUD'; zh='HUD 显示街道名称' }
    write       = @{ fr='ECRIRE SUR LA CLE';                             en='WRITE TO USB DRIVE';                             de='AUF STICK SCHREIBEN' ; es='ESCRIBIR EN USB'; zh='写入 USB 驱动器' }
    preview     = @{ fr='Apercu';                                        en='Preview';                                        de='Vorschau' ; es='Vista previa'; zh='预览' }
    hoverhint   = @{ fr='Survolez une option pour voir la description';  en='Hover an option to see its description';         de='Option beruehren fuer Beschreibung' ; es='Pasa el raton sobre una opcion para ver su descripcion'; zh='将鼠标悬停在选项上即可查看其说明' }
    okdrive     = @{ fr='OK : MBR + FAT32 — compatible CMU.';            en='OK: MBR + FAT32 — CMU compatible.';              de='OK: MBR + FAT32 — CMU-kompatibel.' ; es='OK: MBR + FAT32 — compatible CMU.'; zh='好的：MBR + FAT32 — CMU 兼容。' }
    badfs       = @{ fr='Systeme de fichiers';                           en='File system';                                    de='Dateisystem' ; es='Sistema de archivos'; zh='文件系统' }
    badstyle    = @{ fr='Table de partition';                            en='Partition table';                                de='Partitionstabelle' ; es='Tabla de particiones'; zh='分区表' }
    badsize     = @{ fr='Taille';                                        en='Size';                                           de='Groesse' ; es='Tamano'; zh='尺寸' }
    needfat32   = @{ fr='FAT32 requis';                                  en='FAT32 required';                                 de='FAT32 erforderlich' ; es='FAT32 requerido'; zh='需要FAT32' }
    needmbr     = @{ fr='MBR requis';                                    en='MBR required';                                   de='MBR erforderlich' ; es='MBR requerido'; zh='需要主引导记录' }
    maxsize     = @{ fr='32 Go max recommande';                          en='32 GB max recommended';                          de='max. 32 GB empfohlen' ; es='max 32 GB recomendado'; zh='建议最大 32 GB' }
    nocmp       = @{ fr='NON COMPATIBLE';                                en='NOT COMPATIBLE';                                 de='NICHT KOMPATIBEL' ; es='NO COMPATIBLE'; zh='不兼容' }
    fixhint     = @{ fr='Reformater via diskpart (admin) : clean / convert mbr / create partition primary / format fs=fat32 quick'; en='Reformat via diskpart (admin): clean / convert mbr / create partition primary / format fs=fat32 quick'; de='Neu formatieren via diskpart (Admin): clean / convert mbr / create partition primary / format fs=fat32 quick' ; es='Reformatear con diskpart (admin): clean / convert mbr / create partition primary / format fs=fat32 quick'; zh='通过diskpart（管理员）重新格式化：清理/转换mbr/创建主分区/快速格式化fs=fat32' }
    nodrive     = @{ fr='Aucune cle USB detectee.';                      en='No USB drive detected.';                         de='Kein USB-Stick erkannt.' ; es='No se detecto unidad USB.'; zh='未检测到 USB 驱动器。' }
    copying     = @{ fr='Copie des fichiers… {0} %'; en='Copying files… {0}%'; de='Dateien werden kopiert… {0} %'; es='Copiando archivos… {0} %'; zh='正在复制文件… {0}%' }
    stepPrep    = @{ fr='Préparation des scripts pour le système Mazda…'; en='Preparing scripts for the Mazda system…'; de='Skripte für das Mazda-System werden vorbereitet…'; es='Preparando los scripts para el sistema Mazda…'; zh='正在为 Mazda 系统准备脚本…' }
    stepCfg     = @{ fr='Configuration des modules choisis…'; en='Configuring the selected modules…'; de='Ausgewählte Module werden konfiguriert…'; es='Configurando los módulos elegidos…'; zh='正在配置所选模块…' }
    stepCheck   = @{ fr='Vérification de la clé…'; en='Checking the drive…'; de='Stick wird überprüft…'; es='Comprobando la unidad…'; zh='正在检查 U 盘…' }
    eject       = @{ fr='Éjecter la clé'; en='Eject the drive'; de='Stick auswerfen'; es='Expulsar la unidad'; zh='弹出 U 盘' }
    ejected     = @{ fr='Clé éjectée : vous pouvez la retirer.'; en='Drive ejected: you can remove it.'; de='Stick ausgeworfen: Sie können ihn entfernen.'; es='Unidad expulsada: puede retirarla.'; zh='U 盘已弹出，可以拔出。' }
    ejectfail   = @{ fr='Éjection impossible pour l''instant : fermez les fenêtres ouvertes sur la clé puis réessayez.'; en='Cannot eject right now: close any window open on the drive and try again.'; de='Auswerfen derzeit nicht möglich: Schließen Sie geöffnete Fenster auf dem Stick und versuchen Sie es erneut.'; es='No se puede expulsar ahora: cierre las ventanas abiertas en la unidad e inténtelo de nuevo.'; zh='暂时无法弹出：请关闭 U 盘上打开的窗口后重试。' }
    kofiOpen    = @{ fr='Merci ! Vous pouvez soutenir Lori Mods via le lien Ko-fi ci-dessous — l''éjection sera disponible dans quelques secondes.'; en='Thank you! You can support Lori Mods via the Ko-fi link below — ejecting will be available in a few seconds.'; de='Danke! Sie können Lori Mods über den Ko-fi-Link unten unterstützen — das Auswerfen ist in wenigen Sekunden möglich.'; es='¡Gracias! Puede apoyar Lori Mods desde el enlace de Ko-fi de abajo — podrá expulsar la unidad en unos segundos.'; zh='谢谢！您可以通过下方 Ko-fi 链接支持 Lori Mods——几秒钟后即可弹出 U 盘。' }
    done        = @{ fr='Clé prête ! Retirez-la (bouton « Éjecter la clé »), puis dans la voiture : contact mis, écran d''accueil affiché, insérez la clé et suivez les instructions à l''écran.'; en='Drive ready! Remove it ("Eject the drive" button), then in the car: ignition on, home screen displayed, insert the drive and follow the on-screen instructions.'; de='Stick bereit! Entfernen Sie ihn (Taste „Stick auswerfen“), dann im Auto: Zündung an, Startbildschirm abwarten, Stick einstecken und den Anweisungen folgen.'; es='¡Unidad lista! Retírela (botón «Expulsar la unidad») y, en el coche: contacto puesto, pantalla de inicio visible, inserte la unidad y siga las instrucciones en pantalla.'; zh='U 盘已就绪！请先移除（点击“弹出 U 盘”），然后在车内：打开点火开关，等待主屏幕显示，插入 U 盘并按屏幕提示操作。' }
    err         = @{ fr='ERREUR';                                        en='ERROR';                                          de='FEHLER' ; es='ERROR'; zh='错误' }
    pickone     = @{ fr='Cochez au moins un module avant d''écrire la clé.'; en='Tick at least one module before writing the drive.'; de='Wählen Sie mindestens ein Modul, bevor Sie den Stick beschreiben.'; es='Marque al menos un módulo antes de escribir la unidad.'; zh='写入 U 盘前请至少勾选一个模块。' }
    nothing     = @{ fr='Rien a ecrire';                                 en='Nothing to write';                               de='Nichts zu schreiben' ; es='Nada que escribir'; zh='没什么可写的' }
    dupup       = @{ fr='Plusieurs fichiers .up a la racine — le CMU risque de lancer le mauvais'; en='Multiple .up files at root — CMU may run the wrong one'; de='Mehrere .up-Dateien — CMU koennte die falsche starten' ; es='Varios .up en la raiz — el CMU puede lanzar el incorrecto'; zh='根目录下有多个 .up 文件 — CMU 可能会运行错误的文件' }
    stray       = @{ fr='Fichiers residuels a la racine';                en='Leftover files at root';                         de='Restdateien im Wurzelverzeichnis' ; es='Archivos residuales en la raiz'; zh='根目录下的剩余文件' }
    askclean    = @{ fr="Des fichiers .up residuels ont ete trouves a la racine :`n{0}`n`nLes supprimer avant l'ecriture ? (Oui = supprimer, Non = annuler)"; en="Leftover .up file(s) found at root:`n{0}`n`nDelete them before writing? (Yes = delete, No = cancel)"; de="Restliche .up-Dateien gefunden:`n{0}`n`nVor dem Schreiben loeschen? (Ja = loeschen, Nein = abbrechen)" ; es='Se encontraron .up residuales en la raiz:`n{0}`n`nBorrarlos antes de escribir? (Si = borrar, No = cancelar)'; zh=' .up:`n{0}`n`n? (=, =)' }
    conflict    = @{ fr='CONFLIT';                                       en='CONFLICT';                                       de='KONFLIKT' ; es='CONFLICTO'; zh='冲突' }
    cleaned     = @{ fr='Fichiers residuels supprimes.';                 en='Leftover files removed.';                        de='Restdateien entfernt.' ; es='Archivos residuales eliminados.'; zh='剩余文件已删除。' }
    warnfw      = @{ fr='⚠ Uniquement pour firmware CMU 74.00.324 — verifiez dans Reglages > Systeme > A propos'; en='⚠ Only for CMU firmware 74.00.324 — check Settings > System > About'; de='⚠ Nur fuer CMU-Firmware 74.00.324 — pruefen unter Einstellungen > System > Info' ; es='⚠ Solo para firmware CMU 74.00.324 — verifica en Ajustes > Sistema > Acerca de'; zh='⚠ 仅适用于 CMU 固件 74.00.324 — 检查设置 > 系统 > 关于' }
    askfw       = @{ fr="Ce package ne fonctionne QUE sur le firmware 74.00.324.`nVotre CMU est bien en version 74.00.324 ?"; en="This package ONLY works on firmware 74.00.324.`nIs your CMU on version 74.00.324?"; de="Dieses Paket funktioniert NUR mit Firmware 74.00.324.`nIst Ihr CMU auf Version 74.00.324?" ; es='Este paquete SOLO funciona en firmware 74.00.324.`nTu CMU esta en version 74.00.324?'; zh=' 74.00.324。`n CMU  74.00.324 ?' }
    tiplink     = @{ fr='Lori Mods vous plaît ? Soutenez son développement'; en='Enjoying Lori Mods? Support its development'; de='Gefällt Ihnen Lori Mods? Unterstützen Sie die Entwicklung'; es='¿Te gusta Lori Mods? Apoya su desarrollo'; zh='喜欢 Lori Mods？支持项目开发' }
    chkUpdates  = @{ fr='Rechercher automatiquement les mises à jour'; en='Check for updates automatically'; de='Automatisch nach Updates suchen'; es='Buscar actualizaciones automáticamente'; zh='自动检查更新' }
    updAvail    = @{ fr='Lori Mods {0} est disponible (version installée : {1}).'; en='Lori Mods {0} is available (installed version: {1}).'; de='Lori Mods {0} ist verfügbar (installierte Version: {1}).'; es='Lori Mods {0} está disponible (versión instalada: {1}).'; zh='Lori Mods {0} 已发布（当前版本：{1}）。' }
    updTitle    = @{ fr='Mise à jour disponible'; en='Update available'; de='Update verfügbar'; es='Actualización disponible'; zh='有可用更新' }
    updDownload = @{ fr='Télécharger'; en='Download'; de='Herunterladen'; es='Descargar'; zh='下载' }
    updLater    = @{ fr='Plus tard'; en='Later'; de='Später'; es='Más tarde'; zh='稍后' }
    updSkip     = @{ fr='Ignorer cette version'; en='Skip this version'; de='Diese Version überspringen'; es='Omitir esta versión'; zh='跳过此版本' }
    # --- Descriptions (preview panel) ---
    tip_chkAA   = @{ fr='Module communautaire oem-aa-mod : la base des fonctions Android Auto avancées. Il corrige les proportions de l''image, rend l''écran tactile utilisable, envoie le guidage sur l''affichage tête haute et améliore le son et la lecture. Indispensable pour Android Auto sans fil.'; en='Community module oem-aa-mod: the foundation of the advanced Android Auto features. It fixes the picture proportions, makes the touchscreen usable, sends guidance to the head-up display and improves audio and playback. Required for wireless Android Auto.'; de='Community-Modul oem-aa-mod: die Grundlage der erweiterten Android-Auto-Funktionen. Es korrigiert die Bildproportionen, macht den Touchscreen nutzbar, sendet die Zielführung an das Head-up-Display und verbessert Ton und Wiedergabe. Erforderlich für kabelloses Android Auto.'; es='Módulo comunitario oem-aa-mod: la base de las funciones avanzadas de Android Auto. Corrige las proporciones de la imagen, hace utilizable la pantalla táctil, envía el guiado al head-up display y mejora el audio y la reproducción. Imprescindible para Android Auto inalámbrico.'; zh='社区模块 oem-aa-mod：Android Auto 高级功能的基础。它修正画面比例，启用触摸屏，将导航提示发送到抬头显示器，并改进音频与播放。无线 Android Auto 必需此模块。' }
    tip_chkTT   = @{ fr='Module communautaire TouchTune : l''écran tactile du système Mazda reste utilisable quand la voiture roule (d''origine, il se bloque en roulant). Utilisez-le avec prudence : la sécurité au volant reste votre responsabilité.'; en='Community module TouchTune: the Mazda system touchscreen stays usable while the car is moving (it locks while driving as stock). Use it carefully: driving safety remains your responsibility.'; de='Community-Modul TouchTune: Der Touchscreen des Mazda-Systems bleibt während der Fahrt nutzbar (ab Werk wird er gesperrt). Vorsichtig verwenden: Die Fahrsicherheit bleibt Ihre Verantwortung.'; es='Módulo comunitario TouchTune: la pantalla táctil del sistema Mazda sigue funcionando con el coche en marcha (de serie se bloquea). Úselo con prudencia: la seguridad al volante es su responsabilidad.'; zh='社区模块 TouchTune：车辆行驶时仍可使用 Mazda 系统触摸屏（原厂行驶中会锁定）。请谨慎使用：驾驶安全由您自行负责。' }
    tip_aio1    = @{ fr='Dans le menu principal, tourner la molette au-delà de la dernière icône revient à la première, et inversement, au lieu de s''arrêter au bout.'; en='In the main menu, turning the knob past the last icon wraps around to the first one (and back), instead of stopping at the end.'; de='Im Hauptmenü springt der Drehknopf nach dem letzten Symbol wieder zum ersten (und umgekehrt), statt am Ende stehen zu bleiben.'; es='En el menú principal, girar el mando más allá del último icono vuelve al primero (y al revés), en lugar de detenerse al final.'; zh='在主菜单中，旋钮转过最后一个图标后会回到第一个（反向亦然），而不是停在末尾。' }
    tip_aio2    = @{ fr='Dans les listes (musique, contacts, réglages…), dépasser le dernier élément avec la molette revient au début de la liste, et inversement.'; en='In lists (music, contacts, settings…), going past the last item with the knob jumps back to the top of the list, and the other way round.'; de='In Listen (Musik, Kontakte, Einstellungen…) springt der Drehknopf nach dem letzten Eintrag zurück zum Anfang und umgekehrt.'; es='En las listas (música, contactos, ajustes…), pasar del último elemento con el mando vuelve al principio de la lista, y al revés.'; zh='在列表中（音乐、联系人、设置等），用旋钮越过最后一项会回到列表开头，反向亦然。' }
    tip_aio3    = @{ fr='Quand vous maintenez la molette inclinée vers le haut ou le bas dans une liste, le défilement automatique démarre après 0,15 s au lieu de 1,5 s et va plus vite. Pratique pour les longues listes.'; en='When you hold the knob tilted up or down in a list, auto-scroll starts after 0.15 s instead of 1.5 s and runs faster. Handy for long lists.'; de='Wenn Sie den Drehknopf in einer Liste nach oben oder unten gekippt halten, startet das automatische Scrollen nach 0,15 s statt 1,5 s und läuft schneller. Praktisch für lange Listen.'; es='Al mantener el mando inclinado hacia arriba o abajo en una lista, el desplazamiento automático empieza a los 0,15 s en lugar de 1,5 s y va más rápido. Útil para listas largas.'; zh='在列表中将旋钮保持向上或向下倾斜时，自动滚动在 0.15 秒（原为 1.5 秒）后开始，且速度更快。适合长列表。' }
    tip_aio4    = @{ fr='Supprime les bips émis quand vous touchez l''écran ou utilisez la molette.'; en='Removes the beeps played when you touch the screen or use the knob.'; de='Entfernt die Pieptöne beim Berühren des Bildschirms oder bei Bedienung des Drehknopfs.'; es='Elimina los pitidos al tocar la pantalla o usar el mando.'; zh='去除触摸屏幕或使用旋钮时的提示音。' }
    tip_aio5    = @{ fr='Valide automatiquement l''écran d''avertissement « Ne pas utiliser en conduisant » affiché à chaque démarrage.'; en='Automatically acknowledges the "do not operate while driving" warning screen shown at every start-up.'; de='Bestätigt automatisch den Warnbildschirm „Nicht während der Fahrt bedienen“, der bei jedem Start erscheint.'; es='Acepta automáticamente la pantalla de aviso «No utilizar mientras conduce» que aparece en cada arranque.'; zh='自动确认每次启动时显示的“驾驶时请勿操作”警告画面。' }
    tip_aio6    = @{ fr='Retire le texte d''avertissement affiché sur l''image de la caméra de recul. L''image de la caméra elle-même ne change pas.'; en='Removes the warning text shown over the reversing camera image. The camera picture itself is unchanged.'; de='Entfernt den Warntext über dem Bild der Rückfahrkamera. Das Kamerabild selbst bleibt unverändert.'; es='Quita el texto de aviso mostrado sobre la imagen de la cámara trasera. La imagen de la cámara no cambia.'; zh='去除倒车影像上显示的警告文字。摄像头画面本身不变。' }
    tip_aio7    = @{ fr='Le menu de diagnostic caché s''ouvre en maintenant l''horloge (en haut à droite) 1 seconde. D''origine, il faut la maintenir 5 secondes puis faire un appui long sur Accueil. Attention : pour en sortir, touchez EXIT à l''écran (le bouton Retour ne fonctionne pas). L''ouverture du menu interrompt Android Auto, qui se reconnecte automatiquement après la sortie.'; en='The hidden diagnostics menu opens by holding the clock (top right) for 1 second. As stock you must hold it 5 seconds and then long-press Home. Note: to leave it, tap EXIT on the screen (the Back button does not work). Opening the menu interrupts Android Auto, which reconnects automatically once you leave.'; de='Das versteckte Diagnosemenü öffnet sich, wenn Sie die Uhr (oben rechts) 1 Sekunde gedrückt halten. Ab Werk: 5 Sekunden halten, dann lange auf Home drücken. Hinweis: Zum Verlassen auf dem Bildschirm EXIT antippen (die Zurück-Taste funktioniert nicht). Das Öffnen des Menüs unterbricht Android Auto, das sich nach dem Verlassen automatisch wieder verbindet.'; es='El menú de diagnóstico oculto se abre manteniendo pulsado el reloj (arriba a la derecha) 1 segundo. De serie hay que mantenerlo 5 segundos y luego pulsar Inicio de forma prolongada. Atención: para salir, toque EXIT en la pantalla (el botón Atrás no funciona). Abrir el menú interrumpe Android Auto, que se vuelve a conectar automáticamente al salir.'; zh='长按右上角时钟 1 秒即可打开隐藏的诊断菜单。原厂需长按 5 秒，再长按主页键。注意：退出时请点击屏幕上的 EXIT（返回键无效）。打开该菜单会中断 Android Auto，退出后会自动重新连接。' }
    tip_aio8    = @{ fr='Affiche une pochette d''album plus grande sur l''écran « Lecture en cours ».'; en='Shows a bigger album cover on the "Now Playing" screen.'; de='Zeigt ein größeres Albumcover auf dem Bildschirm „Aktuelle Wiedergabe“.'; es='Muestra una carátula más grande en la pantalla «Reproduciendo».'; zh='在“正在播放”界面显示更大的专辑封面。' }
    tip_aio9    = @{ fr='Désactive des services morts ou inutiles hors États-Unis : Aha, Stitcher (fermé en 2023), Pandora, la radio Internet et SiriusXM, et les retire de la liste des sources. Libère de la mémoire ; vos applications sur le téléphone (Spotify…) ne sont pas concernées.'; en='Disables services that are dead or useless outside the US: Aha, Stitcher (closed in 2023), Pandora, internet radio and SiriusXM, and removes them from the source list. Frees memory; your phone apps (Spotify…) are not affected.'; de='Deaktiviert eingestellte oder außerhalb der USA nutzlose Dienste: Aha, Stitcher (2023 eingestellt), Pandora, Internetradio und SiriusXM, und entfernt sie aus der Quellenliste. Spart Speicher; Ihre Telefon-Apps (Spotify…) sind nicht betroffen.'; es='Desactiva servicios cerrados o inútiles fuera de EE. UU.: Aha, Stitcher (cerrado en 2023), Pandora, la radio por Internet y SiriusXM, y los quita de la lista de fuentes. Libera memoria; las apps del teléfono (Spotify…) no se ven afectadas.'; zh='停用已停止或美国以外无用的服务：Aha、Stitcher（2023 年关闭）、Pandora、网络电台和 SiriusXM，并将其从音源列表中移除。可释放内存；手机上的应用（Spotify 等）不受影响。' }
    tip_aio10   = @{ fr='Un appui court sur l''heure (en haut à droite) ouvre une horloge plein écran : gros chiffres, date, signal et batterie du téléphone connecté. Un appui n''importe où la ferme. L''appui long garde son rôle d''accès au diagnostic.'; en='A short tap on the clock (top right) opens a fullscreen clock: large digits, date, signal and battery of the connected phone. A tap anywhere closes it. The long press keeps opening diagnostics.'; de='Ein kurzes Tippen auf die Uhr (oben rechts) öffnet eine Vollbild-Uhr: große Ziffern, Datum, Signal und Akku des verbundenen Telefons. Ein Tippen irgendwo schließt sie. Langes Drücken öffnet weiterhin die Diagnose.'; es='Un toque corto en el reloj (arriba a la derecha) abre un reloj a pantalla completa: dígitos grandes, fecha, señal y batería del teléfono conectado. Un toque en cualquier lugar lo cierra. La pulsación larga sigue abriendo el diagnóstico.'; zh='短按右上角时钟可打开全屏时钟：大号数字、日期、已连接手机的信号和电量。点击任意位置关闭。长按仍用于进入诊断。' }
    tip_aio11   = @{ fr='Dans le menu principal, un premier appui sur une icône la sélectionne seulement (en rouge) ; un second appui sur cette icône ouvre l''application. Évite les ouvertures accidentelles. La molette fonctionne comme avant.'; en='In the main menu, a first tap on an icon only selects it (in red); a second tap on that icon opens the app. Prevents accidental launches. The knob works as before.'; de='Im Hauptmenü wählt das erste Tippen ein Symbol nur aus (rot); ein zweites Tippen auf dieses Symbol öffnet die App. Verhindert versehentliches Öffnen. Der Drehknopf funktioniert wie bisher.'; es='En el menú principal, un primer toque en un icono solo lo selecciona (en rojo); un segundo toque en ese icono abre la aplicación. Evita aperturas accidentales. El mando funciona igual que antes.'; zh='在主菜单中，第一次点击图标仅将其选中（红色），再次点击该图标才会打开应用，防止误触。旋钮操作不变。' }
    tip_aio13   = @{ fr='La notification « Audio déconnecté » n''apparaît plus quand Android Auto est à l''écran : elle est trompeuse, le son d''Android Auto continue normalement.'; en='The "Audio disconnected" notification no longer appears while Android Auto is on screen: it is misleading, Android Auto audio keeps playing normally.'; de='Die Meldung „Audio getrennt“ erscheint nicht mehr, während Android Auto angezeigt wird: Sie ist irreführend, der Ton von Android Auto läuft normal weiter.'; es='La notificación «Audio desconectado» ya no aparece mientras Android Auto está en pantalla: es engañosa, el sonido de Android Auto sigue normalmente.'; zh='Android Auto 在屏幕上时不再显示“音频已断开”通知：该通知具有误导性，Android Auto 的声音会正常继续播放。' }
    tip_aio12   = @{ fr='Android Auto sans fil natif, sans adaptateur : le téléphone se connecte directement au Wi-Fi du système multimédia. La connexion s''établit environ une minute après le démarrage, et le câble USB reste utilisable. Nécessite oem-aa-mod. Fonction expérimentale.'; en='Native wireless Android Auto, no adapter: the phone connects directly to the infotainment unit''s Wi-Fi. The connection comes up about one minute after start-up, and the USB cable still works. Requires oem-aa-mod. Experimental feature.'; de='Natives kabelloses Android Auto ohne Adapter: Das Telefon verbindet sich direkt mit dem WLAN des Infotainmentsystems. Die Verbindung steht etwa eine Minute nach dem Start; das USB-Kabel funktioniert weiterhin. Erfordert oem-aa-mod. Experimentelle Funktion.'; es='Android Auto inalámbrico nativo, sin adaptador: el teléfono se conecta directamente al Wi-Fi del sistema multimedia. La conexión se establece aproximadamente un minuto después del arranque y el cable USB sigue funcionando. Requiere oem-aa-mod. Función experimental.'; zh='原生无线 Android Auto，无需适配器：手机直接连接信息娱乐系统的 Wi-Fi。启动约一分钟后建立连接，USB 线仍可使用。需要 oem-aa-mod。实验性功能。' }
    tip_touch   = @{ fr='Rend l''écran tactile utilisable dans Android Auto : toucher les boutons, faire défiler les listes et les cartes. Sans cette option, seule la molette fonctionne.'; en='Makes the touchscreen work in Android Auto: tap buttons, scroll lists and maps. Without it, only the knob works.'; de='Macht den Touchscreen in Android Auto nutzbar: Tasten antippen, Listen und Karten verschieben. Ohne diese Option funktioniert nur der Drehknopf.'; es='Hace funcionar la pantalla táctil en Android Auto: tocar botones, desplazar listas y mapas. Sin esta opción solo funciona el mando.'; zh='让触摸屏在 Android Auto 中可用：点击按钮、滚动列表和地图。不启用时只能使用旋钮。' }
    tip_hud     = @{ fr='Affiche le guidage Android Auto (flèche de direction et distance) sur l''affichage tête haute, comme la navigation Mazda d''origine.'; en='Shows Android Auto guidance (turn arrow and distance) on the head-up display, like the stock Mazda navigation.'; de='Zeigt die Android-Auto-Zielführung (Abbiegepfeil und Entfernung) im Head-up-Display, wie die originale Mazda-Navigation.'; es='Muestra el guiado de Android Auto (flecha de giro y distancia) en el head-up display, como la navegación Mazda de serie.'; zh='在抬头显示器上显示 Android Auto 导航提示（转向箭头和距离），与原厂 Mazda 导航相同。' }
    tip_v16     = @{ fr='Annonce au téléphone la version 1.6 du protocole de navigation Android Auto au lieu de la 1.5 : le téléphone envoie alors le guidage complet (manœuvre, voies, distance, heure d''arrivée) affiché sur le HUD. Pris en compte à la connexion suivante.'; en='Announces Android Auto navigation protocol 1.6 to the phone instead of 1.5, so the phone sends full guidance (maneuver, lanes, distance, arrival time) shown on the HUD. Applies from the next connection.'; de='Meldet dem Telefon das Android-Auto-Navigationsprotokoll 1.6 statt 1.5: Das Telefon sendet dann die vollständige Zielführung (Manöver, Fahrspuren, Entfernung, Ankunftszeit) für das HUD. Gilt ab der nächsten Verbindung.'; es='Anuncia al teléfono la versión 1.6 del protocolo de navegación de Android Auto en lugar de la 1.5: el teléfono envía el guiado completo (maniobra, carriles, distancia, hora de llegada) mostrado en el HUD. Se aplica en la siguiente conexión.'; zh='向手机声明 Android Auto 导航协议 1.6（而非 1.5），手机将发送完整导航信息（转向动作、车道、距离、到达时间）并显示在 HUD 上。下次连接时生效。' }
    tip_lat     = @{ fr='Le son d''Android Auto démarre plus vite (environ 32 ms en réserve au lieu de 128 ms) et le début comme la fin des messages de guidage ne sont plus coupés. La qualité audio ne change pas.'; en='Android Auto audio starts sooner (about 32 ms buffered instead of 128 ms) and guidance prompts no longer lose their start or end. Audio quality is unchanged.'; de='Der Android-Auto-Ton startet schneller (etwa 32 ms Puffer statt 128 ms) und Navigationsansagen werden am Anfang und Ende nicht mehr abgeschnitten. Die Tonqualität bleibt gleich.'; es='El audio de Android Auto empieza antes (unos 32 ms en búfer en lugar de 128 ms) y los avisos de navegación ya no pierden el principio ni el final. La calidad del audio no cambia.'; zh='Android Auto 音频启动更快（缓冲约 32 毫秒，原为 128 毫秒），导航提示的开头和结尾不再被截断。音质不变。' }
    tip_mute    = @{ fr='Quand vous coupez le son du système, la lecture Android Auto (musique, podcast, livre audio) est mise en pause sur le téléphone au lieu de continuer en silence, et reprend quand vous rétablissez le son.'; en='When you mute the system, Android Auto playback (music, podcast, audiobook) is paused on the phone instead of playing on silently, and resumes when you unmute.'; de='Wenn Sie das System stummschalten, wird die Android-Auto-Wiedergabe (Musik, Podcast, Hörbuch) auf dem Telefon pausiert, statt lautlos weiterzulaufen, und beim Aufheben der Stummschaltung fortgesetzt.'; es='Al silenciar el sistema, la reproducción de Android Auto (música, pódcast, audiolibro) se pausa en el teléfono en lugar de seguir en silencio, y se reanuda al quitar el silencio.'; zh='系统静音时，Android Auto 播放（音乐、播客、有声书）会在手机上暂停，而不是静默继续；取消静音后恢复播放。' }
    tip_block   = @{ fr='Le système Mazda ne lance plus de lui-même la lecture Android Auto (au démarrage, au changement de source ou après une interruption). Vous démarrez la musique depuis Android Auto, l''Assistant ou le téléphone.'; en='The Mazda system no longer starts Android Auto playback on its own (at start-up, on source change or after an interruption). You start music from Android Auto, the Assistant or the phone.'; de='Das Mazda-System startet die Android-Auto-Wiedergabe nicht mehr von selbst (beim Start, beim Quellenwechsel oder nach einer Unterbrechung). Sie starten die Musik über Android Auto, den Assistant oder das Telefon.'; es='El sistema Mazda ya no inicia por sí mismo la reproducción de Android Auto (al arrancar, al cambiar de fuente o tras una interrupción). Usted inicia la música desde Android Auto, el Asistente o el teléfono.'; zh='Mazda 系统不再自动开始 Android Auto 播放（启动时、切换音源时或中断后）。请从 Android Auto、助理或手机开始播放音乐。' }
    tip_unmute  = @{ fr='Rétablir le son lance la lecture Android Auto, même si elle était arrêtée. Sans cette option, seule la lecture mise en pause par « Mute = pause de la lecture » reprend. Décochez-la si vous ne voulez pas que la musique démarre seule.'; en='Unmuting starts Android Auto playback, even if it was stopped. Without it, only playback paused by "Mute pauses playback" resumes. Untick it if you do not want music to start by itself.'; de='Das Aufheben der Stummschaltung startet die Android-Auto-Wiedergabe, auch wenn sie gestoppt war. Ohne diese Option wird nur die durch „Stumm = Wiedergabe pausieren“ pausierte Wiedergabe fortgesetzt. Deaktivieren, wenn die Musik nicht von selbst starten soll.'; es='Quitar el silencio inicia la reproducción de Android Auto, aunque estuviera detenida. Sin esta opción, solo se reanuda la reproducción pausada por «Silencio = pausa la reproducción». Desmárquela si no quiere que la música empiece sola.'; zh='取消静音时开始 Android Auto 播放，即使之前已停止。不启用时，只有被“静音时暂停播放”暂停的内容才会恢复。如果不希望音乐自动开始，请取消勾选。' }
    tip_street  = @{ fr='Affiche le nom de la rue sur l''affichage tête haute même quand le système Mazda le masque (HUD des versions européennes). Ne change ni les flèches ni les distances.'; en='Shows the street name on the head-up display even where the Mazda system hides it (European HUD versions). Arrows and distances are unchanged.'; de='Zeigt den Straßennamen im Head-up-Display auch dort, wo das Mazda-System ihn ausblendet (europäische HUD-Versionen). Pfeile und Entfernungen bleiben unverändert.'; es='Muestra el nombre de la calle en el head-up display incluso cuando el sistema Mazda lo oculta (HUD de versiones europeas). Las flechas y distancias no cambian.'; zh='即使 Mazda 系统隐藏街道名称（欧洲版 HUD），也在抬头显示器上显示街道名称。箭头和距离不变。' }
}
function T($key) {
    $v = $tr[$key][$script:lang]
    if (-not $v) { $v = $tr[$key]['en'] }
    return $v
}

# ---------- Helpers ----------
function Get-UsbDrives {
    Get-Volume | Where-Object { $_.DriveType -eq 'Removable' -and $_.DriveLetter -and $_.Size -gt 0 } |
        ForEach-Object {
            $part = Get-Partition -DriveLetter $_.DriveLetter -ErrorAction SilentlyContinue
            $style = "?"
            if ($part) {
                $disk = Get-Disk -Number $part.DiskNumber -ErrorAction SilentlyContinue
                if ($disk) { $style = $disk.PartitionStyle }
            }
            [PSCustomObject]@{
                Letter = $_.DriveLetter
                Label  = if ($_.FileSystemLabel) { $_.FileSystemLabel } else { "(no name)" }
                FS     = $_.FileSystem
                SizeGB = [math]::Round($_.Size / 1GB, 1)
                Style  = $style
            }
        }
}
function Test-Drive($d) {
    $problems = @()
    if ($d.FS -ne 'FAT32') { $problems += "$(T 'badfs') : $($d.FS) ($(T 'needfat32'))" }
    if ($d.Style -ne 'MBR') { $problems += "$(T 'badstyle') : $($d.Style) ($(T 'needmbr'))" }
    if ($d.SizeGB -gt 32)  { $problems += "$(T 'badsize') : $($d.SizeGB) GB ($(T 'maxsize'))" }
    return $problems
}
function Get-RootUpFiles($letter) { Get-ChildItem "${letter}:\" -Filter "*.up" -File -ErrorAction SilentlyContinue }
function Get-OurUpName {
    # Product layout: the launcher ships as _launcher.up + _launcher.name
    # (its real on-USB name exceeds zip/Explorer path limits).
    $n = Join-Path $SrcDir '_launcher.name'
    if (Test-Path -LiteralPath $n) { return ([IO.File]::ReadAllText($n).TrimEnd("`r", "`n")) }
    (Get-ChildItem $SrcDir -Filter "*.up" -File | Select-Object -First 1).Name
}
# Copies the USB tree to the drive, restoring _launcher.up to the real name
# recorded in its sibling _launcher.name, and normalizes line endings to LF
# (normalized content goes through a short temp file: the destination can
# exceed MAX_PATH and is written via the \\?\ Win32 helper).
# -Skip lists relative prefixes (e.g. 'touchtune', 'aio\05-x') not copied.
function Copy-UsbPayload($srcRoot, $dest, [string[]]$Skip) {
    $srcRoot = $srcRoot.TrimEnd('\')
    $dest = $dest.TrimEnd('\')
    $textExt = '\.(sh|txt|cfg|conf|xml|js|css|html|up)$'
    $textNames = @('jci-autoupdate','LICENSE','NOTICE','VERSION','LAUNCHER.NAME','TOUCHTUNE.ID','PAYLOAD.SHA256','SOURCE.txt')
    $files = @(Get-ChildItem -LiteralPath $srcRoot -Recurse -File -Force | Where-Object {
        if ($_.Name -eq '_launcher.name') { return $false }
        $rel = $_.FullName.Substring($srcRoot.Length + 1)
        foreach ($p in $Skip) { if ($rel -eq $p -or $rel.StartsWith($p + '\')) { return $false } }
        return $true
    })
    $total = [Math]::Max(1, ($files | Measure-Object -Property Length -Sum).Sum)
    $doneBytes = 0; $lastPct = -1; $copied = New-Object System.Collections.Generic.List[string]
    foreach ($f in $files) {
        $rel = $f.FullName.Substring($srcRoot.Length + 1)
        if ($f.Name -eq '_launcher.up') {
            $nf = Join-Path $f.DirectoryName '_launcher.name'
            if (Test-Path -LiteralPath $nf) {
                $dirPart = Split-Path $rel -Parent
                $realName = [IO.File]::ReadAllText($nf).TrimEnd("`r", "`n")
                $rel = if ($dirPart) { $dirPart + '\' + $realName } else { $realName }
            }
        }
        $target = "$dest\$rel"
        $name = $f.Name
        $normalize = ($name -match $textExt -or $name -in $textNames)
        if ($normalize) {
            $bytes = [System.IO.File]::ReadAllBytes($f.FullName)
            $clean = New-Object System.Collections.Generic.List[byte]
            for ($i=0; $i -lt $bytes.Length; $i++) {
                if ($bytes[$i] -eq 13 -and $i+1 -lt $bytes.Length -and $bytes[$i+1] -eq 10) { continue }
                $clean.Add($bytes[$i])
            }
            if ($clean.Count -ne $bytes.Length) {
                $tmp = [System.IO.Path]::GetTempFileName()
                try {
                    [System.IO.File]::WriteAllBytes($tmp, $clean.ToArray())
                    [LoriMods.LongPath]::Copy($tmp, $target)
                } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
            } else {
                [LoriMods.LongPath]::Copy($f.FullName, $target)
            }
        } else {
            [LoriMods.LongPath]::Copy($f.FullName, $target)
        }
        $copied.Add($target)
        $doneBytes += $f.Length
        $pct = [int](85 * $doneBytes / $total)
        if ($pct -ne $lastPct) { $lastPct = $pct; Set-Out 'busy' ((T 'copying') -f [int](100 * $doneBytes / $total)) $pct }
    }
    return $copied
}
function Get-StrayRootItems($letter) {
    $expected = @{}
    Get-ChildItem $SrcDir -Force | ForEach-Object { $expected[$_.Name.ToLower()] = $true }
    $expected['mods.cfg'] = $true
    $expected['modules.txt'] = $true
    $expected['system volume information'] = $true
    # The real launcher name lives in _launcher.name in the product layout
    $expected[(Get-OurUpName).ToLower()] = $true
    Get-ChildItem "${letter}:\" -Force -ErrorAction SilentlyContinue |
        Where-Object { -not $expected.ContainsKey($_.Name.ToLower()) }
}

# ---------- XAML (dark modern UI) ----------
[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:wfi="clr-namespace:System.Windows.Forms.Integration;assembly=WindowsFormsIntegration"
        xmlns:wf="clr-namespace:System.Windows.Forms;assembly=System.Windows.Forms"
        Title="Lori Mods" Width="940" Height="720" MinWidth="940" MinHeight="700"
        Background="#FFF2F7F8" WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" ResizeMode="CanResizeWithGrip">
  <Window.Resources>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="Background" Value="#FFFFFFFF"/>
      <Setter Property="CornerRadius" Value="10"/>
      <Setter Property="Padding" Value="14"/>
      <Setter Property="Margin" Value="0,0,0,10"/>
    </Style>
    <Style x:Key="CardTitle" TargetType="TextBlock">
      <Setter Property="Foreground" Value="#FF007D85"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,0,0,8"/>
    </Style>
    <Style x:Key="Chk" TargetType="CheckBox">
      <Setter Property="Foreground" Value="#FF081F46"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Margin" Value="0,3"/>
      <Setter Property="Cursor" Value="Hand"/>
    </Style>
  </Window.Resources>
  <Grid Margin="18">
    <Grid.RowDefinitions>
      <RowDefinition Height="78"/>
      <RowDefinition Height="*"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
      <RowDefinition Height="Auto"/>
    </Grid.RowDefinitions>

    <!-- Header -->
    <Grid Grid.Row="0">
      <Image x:Name="imgBrand" Width="180" Height="68" HorizontalAlignment="Left" Stretch="Uniform" RenderOptions.BitmapScalingMode="HighQuality"/>
      <StackPanel Margin="195,0,170,0">
        <TextBlock x:Name="txtTitle" Text="Lori Mods" Foreground="#FF081F46" FontSize="24" FontWeight="Bold"/>
        <TextBlock x:Name="txtSub" Foreground="#FF536778" FontSize="11" Margin="1,2,0,0"/>
      </StackPanel>
      <ComboBox x:Name="cmbLang" HorizontalAlignment="Right" VerticalAlignment="Center"
                Width="150" Padding="8,5" FontSize="12"/>
      <TextBlock x:Name="txtWarn" HorizontalAlignment="Right" VerticalAlignment="Bottom"
                 Margin="0,0,0,2" FontSize="10.5" Foreground="#FFA43F32" TextAlignment="Right"/>
    </Grid>

    <!-- Body: left options / right preview -->
    <Grid Grid.Row="1">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="330"/>
      </Grid.ColumnDefinitions>

      <ScrollViewer Grid.Column="0" VerticalScrollBarVisibility="Auto" Margin="0,0,14,0">
        <StackPanel>
          <Border Style="{StaticResource Card}">
            <StackPanel>
              <TextBlock x:Name="txtDriveTitle" Style="{StaticResource CardTitle}"/>
              <Grid>
                <Grid.ColumnDefinitions>
                  <ColumnDefinition Width="*"/>
                  <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <ComboBox x:Name="cmbDrive" Padding="8,5" FontSize="12"/>
                <Button x:Name="btnRefresh" Grid.Column="1" Margin="8,0,0,0" Padding="14,5" FontSize="12"/>
              </Grid>
              <TextBlock x:Name="txtStatus" Foreground="#FF176B4B" FontSize="11" Margin="2,8,2,0" TextWrapping="Wrap"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" BorderBrush="#FF007D85" BorderThickness="2" x:Name="cardLori">
            <StackPanel>
              <TextBlock x:Name="txtLoriTitle" Style="{StaticResource CardTitle}"/>
              <TextBlock x:Name="txtLoriIntro" Foreground="#FF536778" FontSize="12" TextWrapping="Wrap" Margin="0,0,0,10"/>
              <StackPanel x:Name="stackLori"/>
              <TextBlock x:Name="txtNeedAA" Visibility="Collapsed" Foreground="#FFA43F32" FontSize="11.5" FontWeight="SemiBold" TextWrapping="Wrap" Margin="22,2,0,0"/>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" x:Name="cardMods">
            <StackPanel>
              <TextBlock x:Name="txtModsTitle" Style="{StaticResource CardTitle}"/>
              <CheckBox x:Name="chkAA" IsChecked="True" Tag="chkAA" Style="{StaticResource Chk}">
                <CheckBox.Content>
                  <StackPanel>
                    <TextBlock x:Name="chkAA1" Foreground="#FF081F46" FontSize="12.5" FontWeight="SemiBold"/>
                    <TextBlock x:Name="chkAA2" Foreground="#FF536778" FontSize="10.5"/>
                  </StackPanel>
                </CheckBox.Content>
              </CheckBox>
              <Border x:Name="cardOpt" Margin="22,6,0,12" Padding="12,8,12,8" CornerRadius="8"
                      Background="#FFF2F7F8" BorderBrush="#FF007D85" BorderThickness="2,0,0,0">
                <StackPanel>
                  <TextBlock x:Name="txtOptTitle" Foreground="#FF007D85" FontSize="12" FontWeight="SemiBold" Margin="0,0,0,4"/>
                  <UniformGrid x:Name="stackOpt" Columns="2"/>
                </StackPanel>
              </Border>
              <CheckBox x:Name="chkTT" IsChecked="True" Tag="chkTT" Style="{StaticResource Chk}">
                <CheckBox.Content>
                  <StackPanel>
                    <TextBlock x:Name="chkTT1" Foreground="#FF081F46" FontSize="12.5" FontWeight="SemiBold"/>
                    <TextBlock x:Name="chkTT2" Foreground="#FF536778" FontSize="10.5"/>
                  </StackPanel>
                </CheckBox.Content>
              </CheckBox>
            </StackPanel>
          </Border>

          <Border Style="{StaticResource Card}" x:Name="cardAio">
            <StackPanel>
              <TextBlock x:Name="txtAioTitle" Style="{StaticResource CardTitle}"/>
              <UniformGrid x:Name="gridAio" Columns="2"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </ScrollViewer>

      <!-- Preview panel -->
      <Border Grid.Column="1" Style="{StaticResource Card}" Margin="0" x:Name="cardPrev">
        <StackPanel>
          <TextBlock x:Name="txtPrevTitle" Style="{StaticResource CardTitle}"/>
          <Border CornerRadius="8" ClipToBounds="True" Background="#FFF2F7F8" Height="190">
            <Grid>
              <Image x:Name="imgPreview" Stretch="Uniform" StretchDirection="Both"/>
              <wfi:WindowsFormsHost x:Name="gifHost" Visibility="Collapsed">
                <wf:PictureBox x:Name="pbGif" Dock="Fill" SizeMode="Zoom" BackColor="#16161E"/>
              </wfi:WindowsFormsHost>
              <TextBlock x:Name="txtNoImg" Text="📷" FontSize="40" Foreground="#FF3A3F52"
                         HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
          </Border>
          <TextBlock x:Name="txtPrevName" Foreground="#FF081F46" FontSize="13" FontWeight="SemiBold" Margin="2,10,2,4"/>
          <TextBlock x:Name="txtPrevDesc" Foreground="#FF536778" FontSize="11.5" TextWrapping="Wrap" Margin="2,0,2,0"/>
        </StackPanel>
      </Border>
    </Grid>

    <Button x:Name="btnWrite" Grid.Row="2" Margin="0,4,0,8" Height="42" FontSize="14" FontWeight="SemiBold">
      <Button.Style>
        <Style TargetType="Button">
          <Setter Property="Background" Value="#FF007D85"/>
          <Setter Property="Foreground" Value="White"/>
          <Setter Property="Cursor" Value="Hand"/>
          <Setter Property="Template">
            <Setter.Value>
              <ControlTemplate TargetType="Button">
                <Border Background="{TemplateBinding Background}" CornerRadius="8">
                  <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                </Border>
              </ControlTemplate>
            </Setter.Value>
          </Setter>
          <Style.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter Property="Background" Value="#FF00636B"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter Property="Background" Value="#FF3A3F52"/></Trigger>
          </Style.Triggers>
        </Style>
      </Button.Style>
    </Button>
    <Border x:Name="panelOut" Grid.Row="3" Visibility="Collapsed" CornerRadius="8" BorderThickness="1"
            Padding="12,8,12,10" Margin="0,0,0,6" Background="#FFFFFFFF" BorderBrush="#FFC9D6DC">
      <StackPanel>
        <ProgressBar x:Name="pbWrite" Height="8" Minimum="0" Maximum="100" Foreground="#FF00A3AD" Background="#FFE3ECEF" BorderThickness="0" Margin="0,0,0,6"/>
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBlock x:Name="txtOut" Foreground="#FF081F46" FontSize="12.5" TextWrapping="Wrap" VerticalAlignment="Center"/>
          <Button x:Name="btnEject" Grid.Column="1" Visibility="Collapsed" Margin="12,0,0,0" Padding="14,6" FontSize="12" FontWeight="SemiBold"/>
        </Grid>
      </StackPanel>
    </Border>
    <StackPanel Grid.Row="4" Orientation="Horizontal" HorizontalAlignment="Center" Margin="0,2,0,2">
      <TextBlock VerticalAlignment="Center" Margin="0,0,12,0">
        <Hyperlink x:Name="lnkTip" Foreground="#FF081F46" FontSize="13.5" FontWeight="SemiBold" TextDecorations="{x:Null}">
          <Run x:Name="lnkTipText"/>
        </Hyperlink>
      </TextBlock>
      <wfi:WindowsFormsHost x:Name="kofiHost" Width="180" Height="40" Cursor="Hand">
        <wf:PictureBox x:Name="pbKofi" Dock="Fill" SizeMode="CenterImage" BackColor="#F2F7F8"/>
      </wfi:WindowsFormsHost>
    </StackPanel>
    <Grid Grid.Row="5" Margin="0,2,0,0">
      <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
      <CheckBox x:Name="chkUpdates" Grid.Column="0" VerticalAlignment="Center" Margin="0,0,12,0" Style="{StaticResource Chk}"/>
      <TextBlock Grid.Column="1" TextWrapping="Wrap" TextAlignment="Right" VerticalAlignment="Center" FontSize="10.5" Foreground="#FF536778">
        <Run Text="© 2026 Lori Mods · "/><Run x:Name="txtLegal"/><Run Text=" · "/>
        <Hyperlink x:Name="lnkLicence" Foreground="#FF007D85"><Run x:Name="txtLicence"/></Hyperlink>
      </TextBlock>
    </Grid>
  </Grid>
</Window>
"@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
if ($IconPath) { $window.Icon = [System.Windows.Media.Imaging.BitmapFrame]::Create([Uri]::new($IconPath)) }
function W($n) { $window.FindName($n) }

$chkAA = W 'chkAA'; $chkTT = W 'chkTT'
$chkAA1 = W 'chkAA1'; $chkAA2 = W 'chkAA2'
$chkTT1 = W 'chkTT1'; $chkTT2 = W 'chkTT2'
$cmbLang = W 'cmbLang'; $cmbDrive = W 'cmbDrive'
$txtStatus = W 'txtStatus'; $txtOut = W 'txtOut'
$btnWrite = W 'btnWrite'; $btnRefresh = W 'btnRefresh'
$imgPreview = W 'imgPreview'; $txtNoImg = W 'txtNoImg'
$gifHost = W 'gifHost'; $pbGif = W 'pbGif'
$txtPrevName = W 'txtPrevName'; $txtPrevDesc = W 'txtPrevDesc'

# ---------- Populate option checkboxes ----------
$script:aioBoxes = @{}
$aioKeys = @("aio1","aio2","aio3","aio4","aio5","aio6","aio7","aio8","aio9","aio10","aio11","aio12","aio13")
$aioDirs = @("01-menu-loop","02-list-loop","03-shorter-delay","04-no-beeps","05-no-disclaimer","06-camera-warning","07-diag-1sec","08-bigger-album-art","09-remove-dead-services","10-clock-fullscreen","11-menu-confirm-tap","12-aa-wireless","13-aa-notif")
foreach ($i in (@(11,9,10,12) + @(0..8))) {
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Tag = $aioKeys[$i]; $cb.IsChecked = $true
    $cb.Style = $window.FindResource('Chk')
    if ($i -ge 9) {
        (W 'stackLori').Children.Add($cb) | Out-Null
        if ($i -eq 11) { $cb.FontWeight = 'Bold'; $cb.FontSize = 14 }
    } else {
        (W 'gridAio').Children.Add($cb) | Out-Null
    }
    $script:aioBoxes[$aioDirs[$i]] = $cb
}

$script:optBoxes = @{}
$optKeys = @("opt_touch","opt_hud","opt_v16","opt_lat","opt_mute","opt_block","opt_unmute","opt_street")
$optConf = @("touch","hud","use_protocol_v1_6","aa_audio_low_latency","mute_pauses_phone","block_headunit_media_play","unmute_starts_playback","force_street_name")
$optDef  = @($true,$true,$true,$true,$true,$true,$true,$true)
for ($i=0; $i -lt $optKeys.Count; $i++) {
    $cb = New-Object System.Windows.Controls.CheckBox
    $cb.Tag = $optKeys[$i]; $cb.IsChecked = $optDef[$i]
    $cb.Style = $window.FindResource('Chk')
    (W 'stackOpt').Children.Add($cb) | Out-Null
    $script:optBoxes[$optConf[$i]] = $cb
}

# ---------- Preview on hover ----------
$script:imgMap = @{ 'chkTT' = 'touchtune.png' }
# Auto-map a module checkbox to images/<name>.gif|.png when the file exists:
#   chkAA -> oem-aa, aioN -> aio<module folder> (e.g. aio10 -> aio10-clock-fullscreen)
function Get-PreviewImage($tag) {
    if ($script:imgMap.ContainsKey($tag)) { return $script:imgMap[$tag] }
    $base = $null
    if ($tag -eq 'chkAA') { $base = 'oem-aa' }
    elseif ($tag -match '^aio(\d+)$') {
        $idx = [int]$Matches[1] - 1
        if ($idx -ge 0 -and $idx -lt $script:aioDirs.Count) { $base = 'aio' + $script:aioDirs[$idx] }
    }
    if (-not $base) { return $null }
    foreach ($ext in @('.gif', '.png')) {
        if (Test-Path (Join-Path $ImgDir ($base + $ext))) { return $base + $ext }
    }
    return $null
}
function Get-TipKey($tag) {
    switch -Regex ($tag) {
        '^chk'  { return "tip_$tag" }
        '^aio'  { return "tip_$tag" }
        default { return "tip_" + ($tag -replace '^opt_','') }
    }
}
function Show-Preview($ctl) {
    $key = Get-TipKey $ctl.Tag
    $txtPrevName.Text = $ctl.Content.ToString()
    if ($ctl.Tag -eq 'chkAA') { $txtPrevName.Text = T 'chkAA' }
    if ($ctl.Tag -eq 'chkTT') { $txtPrevName.Text = T 'chkTT' }
    $txtPrevDesc.Text = T $key
    $img = Get-PreviewImage $ctl.Tag
    $imgPath = if ($img) { Join-Path $ImgDir $img } else { $null }
    if ($imgPath -and (Test-Path $imgPath)) {
        if ([IO.Path]::GetExtension($imgPath) -eq '.gif') {
            # Animated GIF -> hosted WinForms PictureBox (WPF Image can't animate)
            if ($pbGif.Image) { $pbGif.Image.Dispose() }
            $pbGif.Image = [System.Drawing.Image]::FromFile($imgPath)
            $imgPreview.Source = $null
            $imgPreview.Visibility = 'Collapsed'
            $gifHost.Visibility = 'Visible'
        } else {
            $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
            $bmp.BeginInit(); $bmp.UriSource = $imgPath; $bmp.EndInit()
            $imgPreview.Source = $bmp
            $imgPreview.Visibility = 'Visible'
            $gifHost.Visibility = 'Collapsed'
        }
        $txtNoImg.Visibility = 'Collapsed'
    } else {
        $imgPreview.Source = $null
        $gifHost.Visibility = 'Collapsed'
        $imgPreview.Visibility = 'Visible'
        $txtNoImg.Visibility = 'Visible'
    }
}
function Clear-Preview {
    $txtPrevName.Text = ""
    $txtPrevDesc.Text = T 'hoverhint'
    $imgPreview.Source = $null
    $imgPreview.Visibility = 'Visible'
    $gifHost.Visibility = 'Collapsed'
    $txtNoImg.Visibility = 'Visible'
}
foreach ($ctl in @($chkAA, $chkTT) + @((W 'gridAio').Children) + @((W 'stackLori').Children) + @((W 'stackOpt').Children)) {
    $ctl.Add_MouseEnter({ Show-Preview $this })
    $ctl.Add_MouseLeave({ Clear-Preview })
}

# ---------- Localization ----------
# Windows cannot render flag emojis -> use real PNG flags from images/
function Add-LangItem($flagFile, $text) {
    $item = New-Object System.Windows.Controls.ComboBoxItem
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    $img = New-Object System.Windows.Controls.Image
    $imgPath = Join-Path $ImgDir $flagFile
    if (Test-Path $imgPath) {
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit(); $bmp.UriSource = $imgPath; $bmp.EndInit()
        $img.Source = $bmp
    }
    $img.Height = 14; $img.Margin = "0,0,8,0"; $img.VerticalAlignment = 'Center'
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $text; $tb.VerticalAlignment = 'Center'
    $sp.Children.Add($img) | Out-Null
    $sp.Children.Add($tb) | Out-Null
    $item.Content = $sp
    $cmbLang.Items.Add($item) | Out-Null
}
Add-LangItem 'flag-gb.png' 'English'
Add-LangItem 'flag-fr.png' 'Francais'
Add-LangItem 'flag-de.png' 'Deutsch'
Add-LangItem 'flag-es.png' 'Espanol'
Add-LangItem 'flag-cn.png' '中文'
$cmbLang.SelectedIndex = 0

function Set-SectionTitle($name, $key, $geometry) {
    $heading = W $name
    $heading.Inlines.Clear()
    $icon = New-Object System.Windows.Shapes.Path
    $icon.Data = [System.Windows.Media.Geometry]::Parse($geometry)
    $icon.Stroke = [System.Windows.Media.BrushConverter]::new().ConvertFrom('#FF007D85')
    $icon.StrokeThickness = 1.7
    $icon.StrokeStartLineCap = 'Round'; $icon.StrokeEndLineCap = 'Round'; $icon.StrokeLineJoin = 'Round'
    $icon.Width = 18; $icon.Height = 18
    $icon.Stretch = 'Uniform'
    $icon.Margin = [System.Windows.Thickness]::new(0,0,8,0)
    $icon.VerticalAlignment = 'Center'
    $inline = New-Object System.Windows.Documents.InlineUIContainer
    $inline.Child = $icon
    $heading.Inlines.Add($inline)
    $heading.Inlines.Add([System.Windows.Documents.Run]::new((T $key)))
}

function Set-Language {
    $window.Title     = "$(T 'title') $script:AppVersion"
    (W 'txtTitle').Text  = "$(T 'title') $script:AppVersion"
    (W 'txtSub').Text    = T 'subtitle'
    Set-SectionTitle 'txtDriveTitle' 'drive' 'M 7.5,1 H 16.5 V 8 H 7.5 Z M 10,3.5 H 11 V 4.5 H 10 Z M 13,3.5 H 14 V 4.5 H 13 Z M 5.5,8 H 18.5 V 20 A 3,3 0 0 1 15.5,23 H 8.5 A 3,3 0 0 1 5.5,20 Z'
    $btnRefresh.Content = T 'refresh'
    Set-SectionTitle 'txtModsTitle' 'grpMods' 'M 1,1 L 9,1 9,9 1,9 Z M 13,1 L 21,1 21,9 13,9 Z M 1,13 L 9,13 9,21 1,21 Z M 13,13 L 21,13 21,21 13,21 Z'
    $chkAA1.Text = T 'chkAA'; $chkAA2.Text = T 'chkAAsub'
    $chkTT1.Text = T 'chkTT'; $chkTT2.Text = T 'chkTTsub'
    Set-SectionTitle 'txtAioTitle' 'grpAio' 'M 3,8 A 4,4 0 1 1 11,8 A 4,4 0 1 1 3,8 M 13,10 A 3,3 0 1 1 19,10 A 3,3 0 1 1 13,10 M 1,21 L 1,18 Q 7,12 13,18 L 13,21 M 15,16 Q 21,15 21,20'
    (W 'txtOptTitle').Text = T 'grpOpt'
    Set-SectionTitle 'txtPrevTitle' 'preview' 'M 1,2 L 21,2 21,17 1,17 Z M 7,21 L 15,21 M 11,17 L 11,21'
    Set-SectionTitle 'txtLoriTitle' 'grpLori' 'M 3,13.5 A 5.5,5.5 0 0 1 8.5,19 M 3,8.5 A 10.5,10.5 0 0 1 13.5,19 M 3,3.5 A 15.5,15.5 0 0 1 18.5,19 M 2.2,19 A 0.8,0.8 0 1 0 3.8,19 A 0.8,0.8 0 1 0 2.2,19'
    (W 'txtLoriIntro').Text = T 'loriIntro'
    (W 'txtNeedAA').Text = T 'needAA'
    foreach ($cb in (@((W 'gridAio').Children) + @((W 'stackLori').Children))) { $cb.Content = T $cb.Tag }
    foreach ($cb in (W 'stackOpt').Children) { $cb.Content = T $cb.Tag }
    $btnWrite.Content = T 'write'
    if ($script:ejectLeft -gt 0) { (W 'btnEject').Content = "$(T 'eject') ($script:ejectLeft)" } else { (W 'btnEject').Content = T 'eject' }
    (W 'txtWarn').Text = T 'warnfw'
    (W 'lnkTipText').Text = T 'tiplink'
    (W 'txtLegal').Text = T 'legal'
    (W 'txtLicence').Text = T 'licence'
    (W 'chkUpdates').Content = T 'chkUpdates'
    Clear-Preview
    if ($script:drives.Count -eq 0) { $txtStatus.Text = T 'nodrive' }
    elseif ($cmbDrive.SelectedIndex -ge 0) { Update-DriveStatus }
}
$cmbLang.Add_SelectionChanged({
    switch ($cmbLang.SelectedIndex) {
        0 {$script:lang='en'} 1 {$script:lang='fr'} 2 {$script:lang='de'}
        3 {$script:lang='es'} 4 {$script:lang='zh'}
    }
    Set-Language
})

# ---------- Drive logic ----------
$script:drives = @()
function Refresh-Drives {
    $prevLetter = $null
    if ($cmbDrive.SelectedIndex -ge 0 -and $script:drives[$cmbDrive.SelectedIndex]) {
        $prevLetter = $script:drives[$cmbDrive.SelectedIndex].Letter
    }
    $script:drives = @(Get-UsbDrives)
    $cmbDrive.Items.Clear()
    foreach ($d in $script:drives) {
        $cmbDrive.Items.Add("$($d.Letter):  $($d.Label)  $($d.FS)  $($d.SizeGB) GB  [$($d.Style)]") | Out-Null
    }
    if ($cmbDrive.Items.Count -gt 0) {
        $idx = 0
        if ($prevLetter) {
            for ($i = 0; $i -lt $script:drives.Count; $i++) {
                if ($script:drives[$i].Letter -eq $prevLetter) { $idx = $i; break }
            }
        }
        $cmbDrive.SelectedIndex = $idx
    }
    else {
        $txtStatus.Foreground = [System.Windows.Media.BrushConverter]::new().ConvertFrom('#FFB53C32')
        $txtStatus.Text = T 'nodrive'
    }
}
function Update-DriveStatus {
    $d = $script:drives[$cmbDrive.SelectedIndex]
    if (-not $d) { return }
    $problems = Test-Drive $d
    $ups = @(Get-RootUpFiles $d.Letter)
    if ($ups.Count -gt 1) {
        $problems += "$(T 'dupup') : " + (($ups | ForEach-Object { $_.Name }) -join ", ")
    }
    $bc = [System.Windows.Media.BrushConverter]::new()
    if ($problems.Count -eq 0) {
        $extra = ""
        $stray = @(Get-StrayRootItems $d.Letter)
        if ($stray.Count -gt 0) {
            $names = ($stray | ForEach-Object { $_.Name }) -join ", "
            if ($names.Length -gt 60) { $names = $names.Substring(0,60) + "..." }
            $extra = "`n$(T 'stray') : $names"
        }
        $txtStatus.Foreground = $bc.ConvertFrom('#FF176B4B')
        $txtStatus.Text = "$(T 'okdrive')  $($d.SizeGB) GB$extra"
        $btnWrite.IsEnabled = $true
    } else {
        $txtStatus.Foreground = $bc.ConvertFrom('#FFB53C32')
        $txtStatus.Text = "$(T 'nocmp') :`n" + ($problems -join "`n")
        $formatIssue = $problems | Where-Object { $_ -match [regex]::Escape((T 'badfs')) -or $_ -match [regex]::Escape((T 'badstyle')) -or $_ -match [regex]::Escape((T 'badsize')) }
        if ($formatIssue) { $txtStatus.Text += "`n" + (T 'fixhint') }
        $btnWrite.IsEnabled = $false
    }
}
$cmbDrive.Add_SelectionChanged({ Update-DriveStatus })
$btnRefresh.Add_Click({ Refresh-Drives })

# ---------- Write ----------
# Result panel: progress, success or error shown in the window (no dialog to dismiss)
$panelOut = W 'panelOut'; $pbWrite = W 'pbWrite'; $btnEject = W 'btnEject'
function Set-Out($state, $text, $percent) {
    $bc = [System.Windows.Media.BrushConverter]::new()
    $look = @{
        busy  = @('#FFFFFFFF', '#FFC9D6DC', '#FF081F46', $false)
        ok    = @('#FFE8F6EE', '#FF2E9E6A', '#FF14583C', $true)
        error = @('#FFFBECEA', '#FFD06A5E', '#FF8E2D23', $true)
    }[$state]
    $panelOut.Visibility = 'Visible'
    $panelOut.Background = $bc.ConvertFrom($look[0]); $panelOut.BorderBrush = $bc.ConvertFrom($look[1])
    $txtOut.Foreground = $bc.ConvertFrom($look[2])
    $txtOut.FontWeight = $(if ($look[3]) { 'SemiBold' } else { 'Normal' })
    $txtOut.Text = $(if ($state -eq 'ok') { [char]0x2714 + '  ' + $text } else { $text })
    $pbWrite.Visibility = $(if ($state -eq 'error') { 'Collapsed' } else { 'Visible' })
    if ($null -ne $percent) { $pbWrite.Value = $percent }
    $btnEject.Visibility = $(if ($state -eq 'ok') { 'Visible' } else { 'Collapsed' })
    [System.Windows.Forms.Application]::DoEvents()
}
function Set-Busy($busy) {
    $script:busy = $busy
    foreach ($c in @($btnWrite, $btnRefresh, $cmbDrive, $cmbLang)) { $c.IsEnabled = -not $busy }
    $window.Cursor = $(if ($busy) { [System.Windows.Input.Cursors]::Wait } else { $null })
}

# After a successful write: open the Ko-fi page, then unlock "Eject" after 5 s
$script:ejectLeft = 0
$ejectTimer = New-Object System.Windows.Threading.DispatcherTimer
$ejectTimer.Interval = [TimeSpan]::FromSeconds(1)
$ejectTimer.Add_Tick({
    $script:ejectLeft--
    if ($script:ejectLeft -le 0) {
        $ejectTimer.Stop()
        $btnEject.Content = T 'eject'
        $btnEject.IsEnabled = $true
    } else { $btnEject.Content = "$(T 'eject') ($script:ejectLeft)" }
})
function Start-EjectCountdown {
    $script:ejectLeft = 5
    $btnEject.IsEnabled = $false
    $btnEject.Content = "$(T 'eject') (5)"
    $ejectTimer.Start()
}
$script:busy = $false
$script:ejectPolling = $false

$btnEject.Add_Click({
    $letter = $script:lastWritten
    try {
        $item = (New-Object -ComObject Shell.Application).Namespace(17).ParseName("${letter}:")
        if (-not $item) { throw 'drive not found' }
        $item.InvokeVerb('Eject')
        $script:ejectPolling = $true
        $gone = $false
        for ($i = 0; $i -lt 32; $i++) {
            if (-not (Test-Path "${letter}:\")) { $gone = $true; break }
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 250
        }
        $script:ejectPolling = $false
        if (-not $gone) { throw 'still mounted' }
        Set-Out 'ok' (T 'ejected') 100
        $btnEject.Visibility = 'Collapsed'
        Refresh-Drives
    } catch { Set-Out 'error' (T 'ejectfail') $null }
})

$btnWrite.Add_Click({
    $d = $script:drives[$cmbDrive.SelectedIndex]
    if (-not $d) { return }
    $dest = "$($d.Letter):\"

    $anyAio = $false
    foreach ($m in $script:aioBoxes.Keys) { if ($script:aioBoxes[$m].IsChecked) { $anyAio = $true } }
    if (-not $chkAA.IsChecked -and -not $chkTT.IsChecked -and -not $anyAio) {
        Set-Out 'error' (T 'pickone') $null
        return
    }

    # Wireless Android Auto cannot be installed without oem-aa-mod
    if (-not $chkAA.IsChecked) { $script:aioBoxes['12-aa-wireless'].IsChecked = $false }

    # Deleting files from the user's drive stays an explicit decision
    $ourUp = Get-OurUpName
    $strayUps = @(Get-RootUpFiles $d.Letter | Where-Object { $_.Name -ne $ourUp })
    if ($strayUps.Count -gt 0) {
        $names = ($strayUps | ForEach-Object { $_.Name }) -join "`n"
        $res = [System.Windows.Forms.MessageBox]::Show((T 'askclean' -f $names), (T 'conflict'), "YesNo", "Warning")
        if ($res -ne 'Yes') { return }
    }

    Set-Busy $true
    try {
        Set-Out 'busy' ((T 'copying') -f 0) 0
        foreach ($f in $strayUps) { Remove-Item -LiteralPath $f.FullName -Force }

        # Copy file by file to report real progress (0-85 %); restores the
        # long launcher names and normalizes line endings to LF. Unchecked
        # payloads are skipped at copy time, never copied then deleted.
        $srcRoot = (Resolve-Path -LiteralPath $SrcDir).Path.TrimEnd('\')
        $skip = @()
        if (-not $chkTT.IsChecked) { $skip += 'touchtune' }
        foreach ($mod in $script:aioBoxes.Keys) {
            if (-not $script:aioBoxes[$mod].IsChecked) { $skip += "aio\$mod" }
        }
        $copied = Copy-UsbPayload $srcRoot $dest -Skip $skip

        Set-Out 'busy' (T 'stepCfg') 93
        # Stale touchtune folder from a previous key: the launcher name is
        # longer than MAX_PATH, Remove-Item cannot reach it -> rd via \\?\
        if (-not $chkTT.IsChecked -and (Test-Path "${dest}touchtune")) {
            cmd /c "rd /s /q `"\\?\${dest}touchtune`"" | Out-Null
        }

        $mods = @()
        $mods += "LANG=$script:lang"
        if ($script:AppVersion -ne 'dev') { $mods += "LORI_VERSION=$script:AppVersion" }
        $mods += "MOD_OEM_AA=" + $(if ($chkAA.IsChecked) { "1" } else { "0" })
        $mods += "MOD_TOUCHTUNE=" + $(if ($chkTT.IsChecked) { "1" } else { "0" })
        foreach ($mod in $script:aioBoxes.Keys) {
            $flag = "MOD_AIO_" + ($mod -replace '-','_').ToUpper()
            $mods += "$flag=" + $(if ($script:aioBoxes[$mod].IsChecked) { "1" } else { "0" })
        }
        [System.IO.File]::WriteAllText("${dest}MODS.cfg", (($mods -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding $false))

        # modules.txt: one display label per ticked module, in interface order
        # (Lori creations, community modules, then AIO tweaks), for the CMU list
        $modNames = New-Object System.Collections.Generic.List[string]
        foreach ($cb in @((W 'stackLori').Children)) { if ($cb.IsChecked) { $modNames.Add((T $cb.Tag)) } }
        if ($chkAA.IsChecked) { $modNames.Add((T 'chkAA')) }
        if ($chkTT.IsChecked) { $modNames.Add((T 'chkTT')) }
        foreach ($cb in @((W 'gridAio').Children)) { if ($cb.IsChecked) { $modNames.Add((T $cb.Tag)) } }
        [System.IO.File]::WriteAllText("${dest}modules.txt", (($modNames -join "`n") + "`n"), (New-Object System.Text.UTF8Encoding $false))

        # Inject the support link into run.sh's end-of-install message
        $rsPath = "${dest}run.sh"
        if (Test-Path $rsPath) {
            $tipHost = ($TipUrl -replace '^https?://','').TrimEnd('/')
            $rs = [System.IO.File]::ReadAllText($rsPath)
            $rs = $rs -replace 'ko-fi\.com/lorimods', $tipHost
            [System.IO.File]::WriteAllText($rsPath, $rs, (New-Object System.Text.UTF8Encoding $false))
        }

        if ($chkAA.IsChecked) {
            $confPath = "${dest}resources\libpatch.conf"
            $conf = Get-Content $confPath -Raw
            $options = @{
                bt_pairing_show_device_notification = $false
                bt_pairing_bypass_all_devices = $false
            }
            foreach ($key in $script:optBoxes.Keys) { $options[$key] = [bool]$script:optBoxes[$key].IsChecked }
            foreach ($key in $options.Keys) {
                $val = if ($options[$key]) { "true" } else { "false" }
                $conf = [regex]::Replace($conf, "(?m)^\s*$([regex]::Escape($key))\s*=\s*\w+", "$key = $val")
            }
            [System.IO.File]::WriteAllText($confPath, $conf, (New-Object System.Text.UTF8Encoding $false))
        }

        Set-Out 'busy' (T 'stepCheck') 98
        $finalUps = @(Get-RootUpFiles $d.Letter)
        if ($finalUps.Count -ne 1 -or $finalUps[0].Name -ne $ourUp) {
            throw "Post-write check failed: $($finalUps.Count) .up file(s) at root"
        }

        $extra = ""
        if ($strayUps.Count -gt 0) { $extra = " " + (T 'cleaned') }
        $script:lastWritten = $d.Letter
        Set-Out 'ok' ((T 'done') + $extra + "`n" + (T 'kofiOpen')) 100
        Start-EjectCountdown
    } catch {
        Set-Out 'error' "$(T 'err') : $($_.Exception.Message)" $null
    } finally {
        Set-Busy $false
    }
})

# oem-aa-mod drives its settings block and Wireless Android Auto (module 12
# installs its chain on top of oem-aa-mod's libpatch and skips itself without it)
$script:wirelessWanted = $true
function Update-AaDependency {
    $on = [bool]$chkAA.IsChecked
    $opt = W 'cardOpt'; $opt.IsEnabled = $on; $opt.Opacity = $(if ($on) { 1 } else { 0.45 })
    $wireless = $script:aioBoxes['12-aa-wireless']
    if ($on) {
        $wireless.IsEnabled = $true; $wireless.Opacity = 1
        $wireless.IsChecked = $script:wirelessWanted
    } else {
        if ($wireless.IsEnabled) { $script:wirelessWanted = [bool]$wireless.IsChecked }
        $wireless.IsChecked = $false; $wireless.IsEnabled = $false; $wireless.Opacity = 0.45
    }
    (W 'txtNeedAA').Visibility = $(if ($on) { 'Collapsed' } else { 'Visible' })
}
$chkAA.Add_Checked({ Update-AaDependency })
$chkAA.Add_Unchecked({ Update-AaDependency })


$brandPath = Join-Path $ImgDir 'lori-logo-header.png'
if (Test-Path $brandPath) {
    $brand = New-Object System.Windows.Media.Imaging.BitmapImage
    $brand.BeginInit()
    $brand.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
    $brand.UriSource = [Uri]::new($brandPath, [UriKind]::Absolute)
    $brand.EndInit()
    $brand.Freeze()
    (W 'imgBrand').Source = $brand
}
$introPath = Join-Path $ImgDir 'lori-loading.gif'
if (Test-Path $introPath) {
    $intro = New-Object System.Windows.Forms.Form
    $intro.Text = 'Lori Mods'
    $intro.ClientSize = New-Object System.Drawing.Size(800, 440)
    $intro.StartPosition = 'CenterScreen'
    $intro.FormBorderStyle = 'None'
    $intro.ShowInTaskbar = $false
    $intro.BackColor = [System.Drawing.Color]::White
    $intro.MaximizeBox = $false
    $picture = New-Object System.Windows.Forms.PictureBox
    $picture.Dock = 'Fill'
    $picture.SizeMode = 'Zoom'
    $introImage = [System.Drawing.Image]::FromFile($introPath)
    $picture.Image = $introImage
    $intro.Controls.Add($picture)
    $introTimer = New-Object System.Windows.Forms.Timer
    $introTimer.Interval = 6200
    $introTimer.Add_Tick({ $intro.Close() })
    $intro.Add_Shown({ $introTimer.Start() })
    try { [void]$intro.ShowDialog() }
    finally {
        $introTimer.Stop()
        $introTimer.Dispose()
        $picture.Image = $null
        $introImage.Dispose()
        $intro.Dispose()
    }
}

$welcomeText = @(
    @(('Welcome'), ('Lori Mods is free, unofficial community software, not affiliated with Mazda or Google. It modifies your vehicle''s infotainment unit (CMU) and supports Mazda Connect 74.00.324 / 74.00.324A only.' + "`n" + '' + "`n" + 'It is provided "as is", without any warranty. Installing it may cause malfunctions, make the CMU unusable ("brick"), affect the manufacturer warranty and require repair at your own cost. You use it at your sole risk: to the fullest extent permitted by law, the author and contributors accept no liability for any resulting damage.' + "`n" + '' + "`n" + 'Do not let the screen distract you while driving. Install with the vehicle stationary, on stable power, and never interrupt an installation.' + "`n" + '' + "`n" + 'At startup, the software checks GitHub for the latest published version (a simple web request, with no personal data); this can be turned off at the bottom of the window.'), ('I have read and accept these terms, and my CMU runs 74.00.324 / 74.00.324A.'), ('Scroll to the end of the terms to accept them.'), ('Continue'), ('Cancel')),
    @(('Bienvenue'), ('Lori Mods est un logiciel communautaire, gratuit et non officiel, sans lien avec Mazda ou Google. Il modifie le système multimédia (CMU) de votre véhicule et ne prend en charge que Mazda Connect 74.00.324 / 74.00.324A.' + "`n" + '' + "`n" + 'Il est fourni « en l''état », sans aucune garantie. Son installation peut provoquer des dysfonctionnements, rendre le CMU inutilisable (« brick »), affecter la garantie constructeur et nécessiter une réparation à vos frais. Vous l''utilisez sous votre seule responsabilité : dans toute la mesure permise par la loi, l''auteur et les contributeurs déclinent toute responsabilité pour les dommages qui en résulteraient.' + "`n" + '' + "`n" + 'Ne laissez pas l''écran détourner votre attention de la conduite. Installez véhicule à l''arrêt, alimentation stable, sans jamais interrompre l''installation.' + "`n" + '' + "`n" + 'Au démarrage, le logiciel vérifie sur GitHub la dernière version publiée (une simple requête web, sans donnée personnelle) ; cette vérification peut être désactivée en bas de la fenêtre.'), ('J''ai lu et j''accepte ces conditions, et mon CMU est en 74.00.324 / 74.00.324A.'), ('Faites défiler les conditions jusqu''à la fin pour les accepter.'), ('Continuer'), ('Annuler')),
    @(('Willkommen'), ('Lori Mods ist kostenlose, inoffizielle Community-Software ohne Verbindung zu Mazda oder Google. Sie verändert das Infotainmentsystem (CMU) Ihres Fahrzeugs und unterstützt nur Mazda Connect 74.00.324 / 74.00.324A.' + "`n" + '' + "`n" + 'Sie wird „wie besehen“ und ohne jede Gewährleistung bereitgestellt. Die Installation kann Fehlfunktionen verursachen, das CMU unbrauchbar machen („Brick“), die Herstellergarantie beeinträchtigen und eine Reparatur auf Ihre Kosten erfordern. Die Nutzung erfolgt auf eigenes Risiko: Soweit gesetzlich zulässig, haften Autor und Mitwirkende nicht für daraus entstehende Schäden.' + "`n" + '' + "`n" + 'Lassen Sie sich beim Fahren nicht vom Bildschirm ablenken. Installation nur bei stehendem Fahrzeug, mit stabiler Stromversorgung und ohne Unterbrechung.' + "`n" + '' + "`n" + 'Beim Start prüft die Software auf GitHub die neueste veröffentlichte Version (eine einfache Webanfrage, ohne persönliche Daten); dies kann unten im Fenster deaktiviert werden.'), ('Ich habe diese Bedingungen gelesen und akzeptiere sie; mein CMU hat 74.00.324 / 74.00.324A.'), ('Scrollen Sie bis zum Ende der Bedingungen, um sie zu akzeptieren.'), ('Weiter'), ('Abbrechen')),
    @(('Bienvenido'), ('Lori Mods es software comunitario gratuito y no oficial, sin relación con Mazda ni Google. Modifica el sistema multimedia (CMU) de su vehículo y solo es compatible con Mazda Connect 74.00.324 / 74.00.324A.' + "`n" + '' + "`n" + 'Se proporciona «tal cual», sin ninguna garantía. Su instalación puede causar fallos, dejar el CMU inutilizable («brick»), afectar a la garantía del fabricante y requerir una reparación a su cargo. Lo utiliza bajo su exclusiva responsabilidad: en la máxima medida permitida por la ley, el autor y los colaboradores no aceptan responsabilidad alguna por los daños resultantes.' + "`n" + '' + "`n" + 'No deje que la pantalla le distraiga al conducir. Instale con el vehículo parado, con alimentación estable y sin interrumpir nunca la instalación.' + "`n" + '' + "`n" + 'Al iniciar, el software comprueba en GitHub la última versión publicada (una simple petición web, sin datos personales); esto puede desactivarse en la parte inferior de la ventana.'), ('He leído y acepto estas condiciones, y mi CMU tiene 74.00.324 / 74.00.324A.'), ('Desplácese hasta el final de las condiciones para aceptarlas.'), ('Continuar'), ('Cancelar')),
    @(('欢迎'), ('Lori Mods 是免费、非官方的社区软件，与马自达或谷歌无关。它会修改车辆的信息娱乐系统（CMU），仅支持 Mazda Connect 74.00.324 / 74.00.324A。' + "`n" + '' + "`n" + '本软件按“原样”提供，不附带任何保证。安装可能导致故障、使 CMU 无法使用（“变砖”）、影响厂商保修，并需由您自费维修。使用风险由您自行承担：在法律允许的最大范围内，作者和贡献者对由此产生的任何损害不承担责任。' + "`n" + '' + "`n" + '驾驶时请勿让屏幕分散注意力。请在车辆静止、供电稳定时安装，切勿中断安装。' + "`n" + '' + "`n" + '启动时，软件会在 GitHub 上检查最新发布的版本（仅一次简单的网络请求，不含个人数据）；此功能可在窗口底部关闭。'), ('我已阅读并接受上述条款，且我的 CMU 为 74.00.324 / 74.00.324A。'), ('请滚动到条款末尾以接受条款。'), ('继续'), ('取消'))
)
$welcome = New-Object System.Windows.Forms.Form
$welcome.Text = 'Lori Mods'
if ($script:formIcon) { $welcome.Icon = $script:formIcon }
$welcome.ClientSize = New-Object System.Drawing.Size(640, 400)
$welcome.StartPosition = 'CenterScreen'
$welcome.FormBorderStyle = 'FixedDialog'
$welcome.MaximizeBox = $false
$welcome.MinimizeBox = $false
$language = New-Object System.Windows.Forms.ComboBox
$language.Location = New-Object System.Drawing.Point(24, 24)
$language.Size = New-Object System.Drawing.Size(590, 30)
$language.DropDownStyle = 'DropDownList'
$language.Items.AddRange(@('English', 'Français', 'Deutsch', 'Español', '中文'))
# Scrollable terms: localized summary + full terms (French text for French,
# English otherwise). Acceptance unlocks only once the end has been reached.
$warning = New-Object System.Windows.Forms.RichTextBox
$warning.Location = New-Object System.Drawing.Point(24, 70)
$warning.Size = New-Object System.Drawing.Size(590, 220)
$warning.ReadOnly = $true
$warning.BackColor = [System.Drawing.Color]::White
$warning.BorderStyle = 'FixedSingle'
$warning.ScrollBars = 'Vertical'
$warning.DetectUrls = $false
$warning.TabStop = $false
$termsRegular = New-Object System.Drawing.Font($warning.Font, [System.Drawing.FontStyle]::Regular)
$bold = New-Object System.Drawing.Font($warning.Font, [System.Drawing.FontStyle]::Bold)
$consent = New-Object System.Windows.Forms.CheckBox
$consent.Location = New-Object System.Drawing.Point(24, 298)
$consent.Size = New-Object System.Drawing.Size(590, 40)
$consent.Enabled = $false
$hint = New-Object System.Windows.Forms.Label
$hint.Location = New-Object System.Drawing.Point(24, 348)
$hint.Size = New-Object System.Drawing.Size(320, 36)
$hint.ForeColor = [System.Drawing.Color]::FromArgb(164, 63, 50)
$next = New-Object System.Windows.Forms.Button
$next.Location = New-Object System.Drawing.Point(360, 346)
$next.Size = New-Object System.Drawing.Size(120, 36)
$next.Enabled = $false
$next.DialogResult = [System.Windows.Forms.DialogResult]::OK
$cancel = New-Object System.Windows.Forms.Button
$cancel.Location = New-Object System.Drawing.Point(494, 346)
$cancel.Size = New-Object System.Drawing.Size(120, 36)
$cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel

# DISCLAIMER.txt: French part, separator line, English part; re-flow the
# 78-column paragraphs so they wrap with the window
$termsText = @('', '')
$termsPath = @((Join-Path $PSScriptRoot '..\DISCLAIMER.txt'), (Join-Path $PSScriptRoot 'product\DISCLAIMER.txt')) | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($termsPath) {
    $parts = [IO.File]::ReadAllText($termsPath, [Text.Encoding]::UTF8) -replace "`r", '' -split "`n-{20,}`n"
    for ($k = 0; $k -lt [Math]::Min(2, $parts.Count); $k++) {
        $paras = foreach ($para in ($parts[$k].Trim() -split "`n`n")) {
            $lines = @($para -split "`n" | Where-Object { $_ -ne '(English version below)' })
            $head = if ($lines[0] -match '^(\d+\. |LORI MODS)') { $lines[0] + "`n"; $lines = @($lines | Select-Object -Skip 1) } else { '' }
            $head + ($lines -join ' ')
        }
        $termsText[$k] = $paras -join "`n`n"
    }
}

# End of the terms = vertical scroll bar at its maximum (or no scroll bar).
# Checked 150 ms after the last scroll event: the box reports transient
# positions while it is still scrolling.
Add-Type -Namespace LoriMods -Name Scroll -MemberDefinition @'
[StructLayout(LayoutKind.Sequential)] public struct SCROLLINFO { public uint cbSize, fMask; public int nMin, nMax; public uint nPage; public int nPos, nTrackPos; }
[DllImport("user32.dll")] public static extern bool GetScrollInfo(System.IntPtr hwnd, int bar, ref SCROLLINFO info);
public static bool AtEnd(System.IntPtr hwnd) {
    var i = new SCROLLINFO(); i.cbSize = (uint)System.Runtime.InteropServices.Marshal.SizeOf(i); i.fMask = 0x17;
    if (!GetScrollInfo(hwnd, 1, ref i) || i.nPage == 0 || i.nMax - i.nMin + 1 <= (int)i.nPage) return true;
    return i.nPos + (int)i.nPage >= i.nMax - 2;
}
'@
function Test-TermsRead {
    if ($consent.Enabled -or -not $warning.IsHandleCreated -or -not $welcome.Visible) { return }
    if ([LoriMods.Scroll]::AtEnd($warning.Handle)) {
        $consent.Enabled = $true
        $hint.Visible = $false
    }
}
$termsTimer = New-Object System.Windows.Forms.Timer
$termsTimer.Interval = 150
$termsTimer.Add_Tick({ $termsTimer.Stop(); Test-TermsRead })
$queueTermsCheck = { $termsTimer.Stop(); $termsTimer.Start() }
$warning.Add_VScroll($queueTermsCheck)
$warning.Add_MouseWheel($queueTermsCheck)
$warning.Add_KeyUp($queueTermsCheck)
$warning.Add_MouseUp($queueTermsCheck)
$welcome.Add_Shown($queueTermsCheck)
$welcome.Add_FormClosed({ $termsTimer.Dispose() })

$welcome.Controls.AddRange(@($language, $warning, $consent, $hint, $next, $cancel))
$welcome.CancelButton = $cancel
$consent.Add_CheckedChanged({ $next.Enabled = $consent.Checked })
$language.Add_SelectedIndexChanged({
    $copy = $welcomeText[$language.SelectedIndex]
    $welcome.Text = 'Lori Mods - ' + $copy[0]
    $full = $termsText[$(if ($language.SelectedIndex -eq 1) { 0 } else { 1 })]
    $warning.Text = $copy[1] + $(if ($full) { "`n`n" + ('_' * 40) + "`n`n" + $full } else { '' })
    $warning.SelectAll()
    $warning.SelectionFont = $termsRegular
    $pos = 0
    foreach ($line in ($warning.Text -split "`n")) {
        if ($line -cmatch '^(\d+\. |LORI MODS)') { $warning.Select($pos, $line.Length); $warning.SelectionFont = $bold }
        $pos += $line.Length + 1
    }
    $warning.Select(0, 0)
    $warning.SelectionStart = 0
    $warning.ScrollToCaret()
    $consent.Text = $copy[2]
    $consent.Checked = $false
    $consent.Enabled = $false
    $hint.Text = $copy[3]
    $hint.Visible = $true
    $next.Text = $copy[4]
    $cancel.Text = $copy[5]
    & $queueTermsCheck
})
$logoPath = Join-Path $ImgDir 'lori-logo-header.png'
$logoImage = $null
if (Test-Path $logoPath) {
    $welcome.ClientSize = New-Object System.Drawing.Size(640, 520)
    foreach ($control in @($language, $warning, $consent, $hint, $next, $cancel)) { $control.Top += 120 }
    $logo = New-Object System.Windows.Forms.PictureBox
    $logo.Location = New-Object System.Drawing.Point(24, 8)
    $logo.Size = New-Object System.Drawing.Size(590, 120)
    $logo.SizeMode = 'Zoom'
    $logoImage = [System.Drawing.Image]::FromFile($logoPath)
    $logo.Image = $logoImage
    $welcome.Controls.Add($logo)
    $verLabel = New-Object System.Windows.Forms.Label
    $verLabel.Location = New-Object System.Drawing.Point(24, 126)
    $verLabel.Size = New-Object System.Drawing.Size(590, 20)
    $verLabel.Text = "Version $script:AppVersion · © 2026 Lori Mods"
    $verLabel.ForeColor = [System.Drawing.Color]::FromArgb(83, 103, 120)
    $welcome.Controls.Add($verLabel)
}
$language.SelectedIndex = 0
$result = $welcome.ShowDialog()
$selectedLanguage = $language.SelectedIndex
$welcome.Dispose()
if ($null -ne $logoImage) { $logoImage.Dispose() }
if ($result -ne [System.Windows.Forms.DialogResult]::OK) { exit 0 }
$cmbLang.SelectedIndex = $selectedLanguage

# First launch: the startup update check defaults to on (an explicit saved
# $false from older installs is respected); it can be turned off with the
# checkbox at the bottom of the window.
if (-not $script:settings.ContainsKey('checkUpdates')) {
    $script:settings['checkUpdates'] = $true
    Save-Settings
}
$chkUpd = W 'chkUpdates'
$chkUpd.IsChecked = ($script:settings['checkUpdates'] -eq $true)
$chkUpd.Add_Checked({ $script:settings['checkUpdates'] = $true; Save-Settings })
$chkUpd.Add_Unchecked({ $script:settings['checkUpdates'] = $false; Save-Settings })

# Update window: localized title + version line, scrollable release notes,
# Download (GitHub release page only) / Later / Skip this version
function Show-UpdateDialog($newVer, $url, $notes) {
    $f = New-Object System.Windows.Forms.Form
    $f.Text = "Lori Mods - $(T 'updTitle')"
    if ($script:formIcon) { $f.Icon = $script:formIcon }
    $f.ClientSize = New-Object System.Drawing.Size(560, 380)
    $f.StartPosition = 'CenterParent'
    $f.FormBorderStyle = 'FixedDialog'
    $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Location = New-Object System.Drawing.Point(16, 14)
    $lbl.Size = New-Object System.Drawing.Size(528, 36)
    $lbl.Text = (T 'updAvail') -f $newVer, $script:AppVersion
    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Location = New-Object System.Drawing.Point(16, 56)
    $tb.Size = New-Object System.Drawing.Size(528, 260)
    $tb.Multiline = $true; $tb.ReadOnly = $true
    $tb.ScrollBars = 'Vertical'; $tb.TabStop = $false
    if ($notes -and $notes.Length -gt 800) { $notes = $notes.Substring(0,800) + '…' }
    $tb.Text = ($notes -replace "`r?`n", "`r`n")
    $bDl = New-Object System.Windows.Forms.Button
    $bDl.Location = New-Object System.Drawing.Point(16, 330)
    $bDl.Size = New-Object System.Drawing.Size(170, 36)
    $bDl.Text = T 'updDownload'
    $bDl.Enabled = ($url -match '^https://github\.com/Joshuananas/LoriMods/')
    $bDl.Add_Click({ $f.DialogResult = 'OK'; $f.Close() })
    $bSkip = New-Object System.Windows.Forms.Button
    $bSkip.Location = New-Object System.Drawing.Point(202, 330)
    $bSkip.Size = New-Object System.Drawing.Size(200, 36)
    $bSkip.Text = T 'updSkip'
    $bSkip.Add_Click({ $f.DialogResult = 'Abort'; $f.Close() })
    $bLater = New-Object System.Windows.Forms.Button
    $bLater.Location = New-Object System.Drawing.Point(418, 330)
    $bLater.Size = New-Object System.Drawing.Size(126, 36)
    $bLater.Text = T 'updLater'
    $bLater.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $f.Controls.AddRange(@($lbl, $tb, $bDl, $bSkip, $bLater))
    $f.CancelButton = $bLater
    $r = $f.ShowDialog()
    $f.Dispose()
    if ($r -eq 'OK' -and $bDl.Enabled) { Start-Process $url }
    elseif ($r -eq 'Abort') { $script:settings['skippedVersion'] = $newVer; Save-Settings }
}

# Startup update check (opt-in): background runspace + dispatcher timer,
# never blocks the UI, silent on any error
$script:updPs = $null; $script:updHandle = $null; $script:updPool = $null
$updTimer = New-Object System.Windows.Threading.DispatcherTimer
$updTimer.Interval = [TimeSpan]::FromMilliseconds(500)
$updTimer.Add_Tick({
    $updTimer.Stop()
    try {
        $res = @($script:updPs.EndInvoke($script:updHandle))
        $script:updPs.Dispose(); $script:updPool.Close(); $script:updPool.Dispose()
        $script:updPs = $null
        $tag = "$($res[0])" -replace '^v',''
        if ($script:AppVersion -eq 'dev' -or -not $tag) { return }
        try { $cmp = [version]$tag -gt [version]$script:AppVersion } catch { return }
        if (-not $cmp) { return }
        if ("$($script:settings['skippedVersion'])" -eq $tag) { return }
        Show-UpdateDialog $tag "$($res[1])" "$($res[2])"
    } catch {
        if ($script:updPs) { try { $script:updPs.Dispose() } catch {}; $script:updPs = $null }
        if ($script:updPool) { try { $script:updPool.Close(); $script:updPool.Dispose() } catch {}; $script:updPool = $null }
    }
})
function Start-UpdateCheck {
    if (-not $script:settings['checkUpdates']) { return }
    try {
        $script:updPool = [runspacefactory]::CreateRunspace()
        $script:updPool.Open()
        $script:updPs = [powershell]::Create()
        $script:updPs.Runspace = $script:updPool
        [void]$script:updPs.AddScript(@'
            param($ver)
            try {
                [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
                $req = [System.Net.HttpWebRequest]::Create('https://api.github.com/repos/Joshuananas/LoriMods/releases/latest')
                $req.UserAgent = "LoriMods/$ver"
                $req.Timeout = 5000
                $resp = $req.GetResponse()
                try {
                    $sr = New-Object System.IO.StreamReader($resp.GetResponseStream())
                    $j = $sr.ReadToEnd() | ConvertFrom-Json
                    @($j.tag_name, $j.html_url, ($j.body -as [string]))
                } finally { $resp.Close() }
            } catch { @($null, $null, $null) }
'@)
        $script:updPs.AddArgument("$script:AppVersion") | Out-Null
        $script:updHandle = $script:updPs.BeginInvoke()
        $updTimer.Start()
    } catch {}
}
$window.Add_Loaded({ Start-UpdateCheck })
# Drive list auto-refresh: poll the removable-letter set every 2 s and
# refresh only when it changed (skipped while writing or ejecting).
$driveTimer = New-Object System.Windows.Threading.DispatcherTimer
$driveTimer.Interval = [TimeSpan]::FromSeconds(2)
$driveTimer.Add_Tick({
    if ($script:busy -or $script:ejectPolling) { return }
    $cur = (@([System.IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Removable' } | ForEach-Object { $_.Name[0] }) | Sort-Object) -join ','
    if ($cur -ne $script:lastLetters) { $script:lastLetters = $cur; Refresh-Drives }
})
$driveTimer.Start()
$window.Add_Closed({
    $driveTimer.Stop()
    $updTimer.Stop()
    if ($script:updPs) { try { $script:updPs.Dispose() } catch {} }
    if ($script:updPool) { try { $script:updPool.Close(); $script:updPool.Dispose() } catch {} }
})

Set-Language
Refresh-Drives
(W 'lnkTip').NavigateUri = $TipUrl
(W 'lnkTip').Add_RequestNavigate({ param($s,$e) Start-Process $e.Uri.AbsoluteUri; $e.Handled = $true })
# Licence notice (GPL-3.0 "Appropriate Legal Notices"): product root or repository
$licenceFiles = @(@('..\LICENSE', '..\THIRD-PARTY-NOTICES.txt'), @('LICENSE', 'USB_tout-en-un\LICENSES\NOTICE.txt')) |
    ForEach-Object { ,@($_ | ForEach-Object { Join-Path $PSScriptRoot $_ }) } | Where-Object { Test-Path $_[0] } | Select-Object -First 1
if ($licenceFiles) {
    (W 'lnkLicence').Add_Click({ foreach ($f in $licenceFiles) { if (Test-Path $f) { Start-Process notepad.exe -ArgumentList ('"' + (Resolve-Path $f).Path + '"') } } })
} else { (W 'lnkLicence').IsEnabled = $false }
$kofiPath = Join-Path $ImgDir 'kofi-support.gif'
if (Test-Path $kofiPath) {
    $pbKofi = W 'pbKofi'
    $pbKofi.Image = [System.Drawing.Image]::FromFile($kofiPath)
    $pbKofi.Cursor = [System.Windows.Forms.Cursors]::Hand
    $pbKofi.Add_Click({ Start-Process $TipUrl })
} else { (W 'kofiHost').Visibility = 'Collapsed' }
[void]$window.ShowDialog()
