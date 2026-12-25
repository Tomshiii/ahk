/************************************************************************
 * @description A library of useful Premiere functions to speed up common tasks. Most functions within this class use `KSA` values - if these values aren't set correctly you may run into confusing behaviour from Premiere
 * Code is maintained for the version of Premiere listed below
 * Functions are not guaranteed to work correctly on previous versions of Premiere. I make an effort to backport as much as I can, but as I only use one version of premiere I am unlikely to catch little niche issues. Please see the version number below to know which version of Premiere I am currently using for testing.
 * @premVer 27.0.1
 * @author tomshi
 * @date 2026/12/25
 * @version 2.8.8
 ***********************************************************************/

; { \\ #Includes
#Include "%A_Appdata%\tomshi\lib"
#Include KSA\Keyboard Shortcut Adjustments.ahk
#Include Classes\Settings.ahk
#Include Classes\block.ahk
#Include Classes\coord.ahk
#Include Classes\ptf.ahk
#Include Classes\tool.ahk
#Include Classes\winget.ahk
#Include Classes\obj.ahk
#Include Classes\keys.ahk
#Include Classes\switchTo.ahk
#Include Classes\clip.ahk
#Include Classes\errorLog.ahk
#Include Classes\WM.ahk
#Include Classes\cmd.ahk
#Include Classes\Mip.ahk
#Include Classes\Move.ahk
#Include Classes\CLSID_Objs.ahk
#Include Classes\Editors\Premiere_UIA.ahk
#Include Classes\Editors\Premiere_TimelineColours.ahk
#Include Classes\Editors\AdobeRemoteUXP.ahk
#Include Classes\Editors\AdobeDict.ahk
#Include Classes\Editors\PluginDict.ahk
#Include Classes\winExt.ahk
#Include Classes\notifyExt.ahk
#Include Classes\null.ahk
#Include Classes\statusIcon.ahk
#Include Classes\cursor.ahk
#Include Classes\Apps\docker.ahk
#Include GUIs\tomshiBasic.ahk
#Include Other\UIA\UIA.ahk
#Include Other\WinEvent.ahk
#Include Functions\getHotkeys.ahk
#Include Functions\delaySI.ahk
#Include Functions\delayFuncs.ahk
#Include Functions\detect.ahk
#Include Functions\loadXML.ahk
#Include Functions\change_msgButton.ahk
#Include Functions\checkStuck.ahk
#Include Functions\isBool.ahk
#Include Functions\checkbool.ahk
#Include Functions\isObjHasProp.ahk
#Include Functions\determineAdobeVer.ahk
#Include Functions\base64Encode.ahk
#Include Functions\getWindowScale.ahk
#Include Functions\getCCXVersion.ahk
#Include Other\Notify\Notify.ahk
#Include Other\ShinsImageScanClass.ahk
#Include Other\Array.ahk
#Include Other\_socket.ahk
#Include Other\JSON.ahk
; }

class Prem extends AdobeRemoteUXP {

    static __New() {
        ignoreScripts := Map("Multi Download", true, "generateCCX.ahk", true, "replaceAndReset.ahk", true, "resetBuild.ahk", true, "install_PremiereRemoteUXP.ahk", true, "uninstall_PremiereRemoteUXP.ahk", true, "test.ahk", true)
        try this.UserSettings := CLSID_Objs.load("UserSettings")
        catch {
            this.UserSettings := UserPref(true)
        }
        ;// we need to put these behind checks or scripts like `multi-dl.ahk` that aren't expected to have the entire repo installed will throw
        this.currentSetVer := isObjHasProp(this.UserSettings, "premVer", false)          ? SubStr(this.UserSettings.premVer, 2) : this.minVer
        this.theme         := isObjHasProp(this.UserSettings, "premDefaultTheme", false) ? this.UserSettings.premDefaultTheme   : this.defaultTheme
        this.defaultDelay  := isObjHasProp(this.UserSettings, "delayPlaybackMS", false)  ? this.UserSettings.delayPlaybackMS    : this.UserSettings.defaults["delayPlaybackMS"]

        allow := Mip("__remoteUXP", true)
        for name in Prem.OwnProps() {
            if ignoreScripts.has(A_ScriptName)
                continue
            ;// skip anything private (convention: starts with `__`), and __New itself
            if (SubStr(name, 1, 2) = "__") && !allow.Has(name)
                continue
            desc := Prem.GetOwnPropDesc(name)
            if !desc.HasOwnProp("Call")
                continue
            orig := desc.Call
            Prem.DefineProp(name, {Call: __guarded.Bind(orig)})
        }

        __guarded(orig, self, args*) {
            Prem.__ensureChecked()
            return orig(self, args*)
        }

        this.__setUI()
        this.__setCommonDict()
        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) && !this.__ignoreWinExist() {
            try {
                activeObj := CLSID_Objs.load("prem")
                ignoreProps := Map('__checkedInstall', true, "ignoreWins", true, "KSA", true, "defaultTheme", true, "toggleableButtons", true)
                for propName, propVal in activeObj.OwnProps() {
                    if this.HasProp(propName) && !ignoreProps.Has(propName) {
                        try this.%propName% := propVal
                    }
                }
                this.__setTimelineCol(this.UI, this.theme)
            } catch {
                this.__determineTheme()
            }
        } else {
            this.__determineTheme()
        }

        if A_ScriptName = "Core Functionality.ahk" && this.__isNodeInstalled() != false {
            if !this.regInst
                this.regInst := this.__isRegInstalledVer()
            if this.regInst = false
                goto notCore
            ;// check for premremote and NPM before setting timers
            getNPM := cmd.result('powershell -c "Get-Command -Name npm -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source -First 1"')
            if (getNPM != false && getNPM != "") {
                if this.__isUXPInstalled() != false
                    SetTimer(this.__checkRemoteUXP.Bind(this), 2000)
            }

            ;// toggle multicam when audio effect windows become active
            if !WinEvent.IsRegistered("Show", this.windowLocale_clipFXTitle A_Space this.exeTitle)
                WinEvent.Show((*) => (this.__disableMulticamOnAudioEffect("disable", this.windowLocale_clipFXTitle A_Space this.exeTitle)), this.windowLocale_clipFXTitle A_Space this.exeTitle)
            if !WinEvent.IsRegistered("Close", this.windowLocale_clipFXTitle A_Space this.exeTitle)
                WinEvent.Close((*) => (this.__disableMulticamOnAudioEffect("enable", this.windowLocale_clipFXTitle A_Space this.exeTitle)), this.windowLocale_clipFXTitle A_Space this.exeTitle)
        }
        notCore:
    }

    static regInst := ""
    static __checkedInstall := false
    static __localeWarn     := false
    static ignoreWins := ["- Tomshi Installer", "Install Tomshi AHK", "uninstall.ahk", "closeAll.ahk", "reloadAll.ahk", "installNode.ahk"]
    static ignoreScripts := Map("installPremRemote.ahk", true, "install_PremiereRemoteUXP.ahk", true, "update_PremiereRemoteUXP.ahk", true)
    static __ignoreWinExist(ignoreWins := this.ignoreWins) {
        Critical()
        if this.ignoreScripts.Has(A_ScriptName)
            return true
        dct := detect()
        for v in ignoreWins {
            if WinExist(v) {
                resetOrigDetect(dct)
                Critical("Off")
                return true
            }
        }
        resetOrigDetect(dct)
        Critical("Off")
        return false
    }

    ;// everything that used to run unconditionally in __New() now lives here,
    ;// and only runs once, lazily, the first time any real method gets called
    static __ensureChecked() {
        if this.__checkedInstall
            return
        this.__checkedInstall := true

        if (!this.__isNodeInstalled() || !this.__isUXPInstalled()) && !this.__ignoreWinExist() {
            throwStr := (!this.__isNodeInstalled() && !this.__isUXPInstalled()) ? "Node.js & PremiereRemote are not Installed. Both are  required.`nPlease reinstall for proper functionality." : ((!this.__isNodeInstalled() && this.__isUXPInstalled()) ? "Node.js is not currently installed. It is required for proper functionality.`nPlease install Node.js and try again." : "PremiereRemote is not currently installed. It is required for proper functionality.`nPlease install PremiereRemote and try again.")
            if A_ScriptName != "Core Functionality.ahk" && !this.__ignoreWinExist()
                throw TargetError(throwStr, -1)
            else
                errorLog(TargetError(throwStr, -1))
        }

        ;// ensure minimum version
        if !this.regInst
            this.regInst := this.__isRegInstalledVer()
        switch this.regInst {
            case false: (A_ScriptName != "Core Functionality.ahk" && !this.__ignoreWinExist()) ? errorLog(TargetError("Premiere is not currently installed or the incorrect version is set.", -1),,, true) : errorLog(TargetError("Premiere is not currently installed or the incorrect version is set.", -1))

            default:
                if VerCompare(this.regInst.version, this.minVer) < 0 {
                    ;// throw
                    errorLog(TargetError("Installed version of Premiere is not supported.`nMin version: " this.minVer, -1, this.regInst.version),,, true)
                }
        }

        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            try this.__localeWarn := CLSID_Objs.loadProp("prem", "__localeWarn")
        }
        if this.regInst != false && !this.__localeWarn {
            locale := this.__getPremLocale()
            if locale != "en_US" || !InStr(locale, "en_US") {
                if A_ScriptName != "Core Functionality.ahk"
                    CLSID_Objs.writeProp("prem", "__localeWarn", true)
                else
                    this.__localeWarn := true
                notifyExt.showIfNotExist('localeNotUS', '⚠️ Locale Mismatch ⚠️', 'This repo uses mostly hard coded UIA values that are generally expected to be in US English. If your system is in another Locale, these UIA values may be different and you may encounter issues.',,,, 'pos=CT dur=10 tali=Center mali=Center bc=0x6A0000 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            }
        }
    }

    /**
     * returns the locale of the currently installed version of premiere
     * @returns {String}
     */
    static __getPremLocale() {
        try {
            p := loadXML(FileRead(ptf.ProgFi "\Adobe\Adobe Premiere Pro " SubStr(A_YYYY, 1, 2) SubStr(this.currentSetVer, 1, 2) "\AMT\application.xml"))
            node := p.selectSingleNode('/Configuration/Payload/Data[@key="installedLanguages"]')
            return node.text
        }
        return ""
    }
    static __isNodeInstalled() => RegRead("HKLM\SOFTWARE\Node.js", "Version", 0)
    static __isRegInstalledVer() => determineAdobeVer({baseName: "Adobe Premiere Pro.exe", beta:"Adobe Premiere Pro (Beta).exe"})

    ;// ====== `AdobeRemoteUXP` configuration ======
    static __app        := "prem"
    static __appName    := "Premiere"
    static __remoteName := "PremiereRemote"
    static __uxpPrefix  := ""
    static __notConnStr := "Premiere Pro is not connected"

    ;// ====== `AdobeRemoteUXP` hooks ======
    static __getWinObj() => WinGet.PremName()
    static __checkUXPFunc(checkFunc) => this.__checkPremRemoteFunc(checkFunc)

    /** Premiere requires the CCX extension version to be determinable for UXP to be considered installed */
    static __uxpExtraCheck() => !!getExtensionVersion()

    /** don't attempt to talk to the UXP panel while a dialog/busy window is open */
    static __preflight() {
        dialogWin := this.__checkDialogueClass(), busyWins := this.__busyWindows()
        if !dialogWin && busyWins {
            notifyExt.showIfNotExist("premUXPpremBusy",, 'Premiere appears to be busy...`nAttempting to communicate with the UXP panel will be cancelled.', 'iconi',,, 'dur=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=0x75aedc')
            return false
        }
        return true
    }

    /**
     * Sets values for common strings that are required to be localised
     */
    static __setCommonDict() {
        vars := {
            ;// panels
            panelsLocale_timeline: {location: "$$$/Premiere/Handlers/Timeline/TimelineWindow", file: "zdictionary_PPRO_{locale}.dat", default: "Timeline"},

            ;// homeTab
            tabsLocale_Edit: {location: "$$$/Premiere/Handlers/Tools/UnifiedHeader/EditMode", file: "zdictionary_PPRO_{locale}.dat", default: "Edit"},

            ;// menus
            menusLocale_Sequence:        {location: "$$$/Premiere/Menu/MainMenu/Sequence",                                    file: "zdictionary_PPRO_{locale}.dat", default: "Sequence",         stripAccel: true},
            menusLocale_Window:          {location: "$$$/Premiere/Menu/MainMenu/Window",                                      file: "zdictionary_PPRO_{locale}.dat", default: "Window",           stripAccel: true},
            menusLocale_UXP_Plugins:     {location: "$$$/Premiere/Menu/MainMenu/Window/UXPPlugins",                           file: "zdictionary_PPRO_{locale}.dat", default: "UXP Plugins",      stripAccel: true},
            menusLocale_Edit:            {location: "$$$/Premiere/Menu/MainMenu/Edit",                                        file: "zdictionary_PPRO_{locale}.dat", default: "Edit",             stripAccel: true},
            menusLocale_Copy:            {location: "$$$/Premiere/Menu/MainMenu/Edit/Copy",                                   file: "zdictionary_PPRO_{locale}.dat", default: "Copy",             stripAccel: true},
            menusLocale_RippleDel:       {location: "$$$/Premiere/Menu/MainMenu/Edit/RippleDelete",                           file: "zdictionary_PPRO_{locale}.dat", default: "Ripple Delete",    stripAccel: true},
            menusLocale_RenderInOut:     {location: "$$$/Premiere/Menu/MainMenu/Sequence/RenderInToOut",                      file: "zdictionary_PPRO_{locale}.dat", default: "Render In to Out", stripAccel: true},
            menusLocale_ApplySelection:  {location: "$$$/Premiere/Menu/MainMenu/Sequence/ApplyDefaultTransitionstoSelection", file: "zdictionary_PPRO_{locale}.dat", default: "Apply Default Transitions to Selection", stripAccel: true},

            ;// buttons;
            buttLocale_PlayStop:     {location: "$$$/Premiere/Handlers/Monitor/PlayStopToggle",                          file: "zdictionary_PPRO_{locale}.dat", default: "Play-Stop Toggle"},
            buttLocale_SelectMulti:  {location: "$$$/Premiere/Handlers/Monitor/PageToolTip",                             file: "zdictionary_PPRO_{locale}.dat", default: "Select Multicam Page"},
            buttLocale_DirectManip:  {location: "$$$/Premiere/Handlers/Monitor/ProgramMonitor/ToggleDirectManipulation", file: "zdictionary_PPRO_{locale}.dat", default: "Toggle direct manipulation"},
            buttLocale_ResetEffect:  {location: "$$$/Premiere/Handlers/EffectControls/ResetEffect",                      file: "zdictionary_PPRO_{locale}.dat", default: "Reset Effect"},
            buttLocale_OK:           {location: "$$$/Premiere/Libraries/Dialogs/OK",                                     file: "zdictionary_PPRO_{locale}.dat", default: "OK"},
            buttLocale_SoloTrack:    {location: "$$$/Premiere/Handlers/Timeline/SoloTrack",                              file: "zdictionary_PPRO_{locale}.dat", default: "Solo Track"},
            buttLocale_MuteTrack:    {location: "$$$/Premiere/Handlers/Timeline/MuteTrack",                              file: "zdictionary_PPRO_{locale}.dat", default: "Mute Track"},
            buttLocale_ToggleSync:   {location: "$$$/Premiere/Handlers/Timeline/ToggleSyncLock",                         file: "zdictionary_PPRO_{locale}.dat", default: "Toggle Sync Lock"},
            buttLocale_ToggleTrack:  {location: "$$$/Premiere/Handlers/Timeline/ToggleTrackLock",                        file: "zdictionary_PPRO_{locale}.dat", default: "Toggle Track Lock"},
            buttLocale_ToggleOutput: {location: "$$$/Premiere/Handlers/Timeline/ToggleTrackOutputTooltip",               file: "zdictionary_PPRO_{locale}.dat", default: "Toggle Track Output"},

            ;// Window
            windowLocale_RndrReplace:  {location: "$$$/Premiere/DLG/RenderAndReplaceDialog/DialogTitle",       file: "zdictionary_PPRO_{locale}.dat", default: "Render and Replace"},
            windowLocale_SaveProj:     {location: "$$$/Premiere/FrontEnd/SaveProject",                         file: "zdictionary_PPRO_{locale}.dat", default: "Save Project"},
            windowLocale_AudioGain:    {location: "$$$/Premiere/DLG/ClipGainDialog/kResDLGClipGainTitle",      file: "zdictionary_PPRO_{locale}.dat", default: "Audio Gain"},
            windowLocale_ModifyClip:   {location: "$$$/Premiere/DLG/ModifyClipDialog/DialogTitle",             file: "zdictionary_PPRO_{locale}.dat", default: "Modify Clip"},
            windowLocale_clipFXTitle:  {location: "$$$/Premiere/HSL/AudioFilterWindow/ClipEffectWindowTitle",  file: "zdictionary_PPRO_{locale}.dat", default: "Clip Fx Editor"},
            windowLocale_trackFXTitle: {location: "$$$/Premiere/HSL/AudioFilterWindow/TrackEffectWindowTitle", file: "zdictionary_PPRO_{locale}.dat", default: "Track Fx Editor"}
        }

        ;// reuse the values Core Functionality already resolved, otherwise look them up here
        fromCore := ""
        if A_ScriptName != "Core Functionality.ahk" && winExt.ExistRegex("Core Functionality.ahk",,,, true) {
            names := []
            for name in vars.OwnProps()
                names.Push(name)
            try fromCore := CLSID_Objs.loadProp("prem", names)
        }

        for name, v in vars.OwnProps() {
            val := ""
            if IsObject(fromCore)
                try val := fromCore[name]
            this.%name% := (val != "") ? val : premDict.loc(v.location, v.file, v.default, v.HasOwnProp("stripAccel") && v.stripAccel)
        }

    }
    static premDict_Locale := ""

    static minVer := "26.2"
    static KSA {
        get => CLSID_Objs.load("KSA")
    }
    static UserSettings := ""
    static currentSetVer := ""
    static spectrumUI_Version := "25.0"
    static timelineCols := Mip()
    static timelineColArr := []
    static theme := "darkest"
    static defaultTheme := "darkest"
    static UI := "Spectrum"
    static defaultUI := "Spectrum"
    static remoteActiveUXP := "loading"
    static portUXP := 42401

    static exeTitle := Editors.Premiere.winTitle
    static winTitle := this.exeTitle
    static class    := Editors.Premiere.class
    static path     := ptf["Premiere"]

    ;// colour of playhead
    static playhead  := 0x4096F3

    ;// transition handles
    static transitionHandleInsideSquare := 0xB0B0B0
    static transitionHandleHalfSquare := 0x6A6A6A

    ;// track keyframes
    static keyframeGrey := 0xb0b0b0
    static keyframeBlue := 0x4096f3

    ;// variable for prem.thumbScroll()
    static scrollSpeed := 5

    ;// variables for `getTimeline()`
    static timelineVals     := false
    static timelineRawX     := 0
    static timelineRawY     := 0
    static timelineXValue   := 0
    static timelineYValue   := 0
    static timelineXControl := 0
    static timelineYControl := 0
    static focusColour      := 0x4096F3
    static editTabCol       := 0xD0D0D0

    ;// rbuttonPrem
    static RClickIsActive      := false

    ;// variables for `delayPlayback()` && `rippleTrim()`
    static defaultDelay := 850
    static lastTrimTick := 0
    static pendingSpace := 0

    ;// variables for `wheelEditPoint()`
    static didWiggle := false

    ;// screenshots
    static scEddie        := "1"
    static scNarrator     := "1"
    static scJuicy        := "1"
    static scMully        := "1"
    static scJosh         := "1"
    static scDesktop      := "1"
    static scEnvironment  := "1"
    static scGuest1  := "1"
    static scGuest2  := "1"

    ;// PremiereRemote variables
    static remoteDirUXP := A_AppData "\Adobe\UXP\Plugins\External\PremiereRemote-uxp\client"
    static ccxDirUXP    := ptf.ProgCommon "\Adobe\UXP\Plugins\External"
    static indexFileUXP := this.remoteDirUXP "\src\generated\registry.ts"
    static funcDirUXP   := this.remoteDirUXP "\src\actions"

    static layerDivider := 0x303030
    static toggleWaiting := false
    static toggleableButtons := Mip("source", true, "target", true, "sync", true, "mute", true, "solo", true, "lock", true)

    static prevMulticamState := true
    static audioWaitClose    := false

    ;// set by autosave.ahk while a save is in progress, so other scripts can hold off sending playback keys
    static autoSaveSaving := 0

    ;// MButton
    static MButtonPanning := false

    ;// setShinsIMG
    static _scan := ""
    static _scanTitle := ""

    ;// __setRemoteIcon
    static cepIcon := false
    static cepIconState := false
    static cepOffset := false
    static uxpIcon := false
    static uxpIconState := false
    static uiaIcon := false
    static uiaIconState := false
    static uxpOffset := false

    ;// mouseDrag
    static mouseDrag__gen := 0
    static mouseDrag__lbOwner := 0   ; which activation currently has LButton held

    /** determines if some premiere errors are open as they tend to steal focus/inputs. Most common are Frame recursion errors & the `Please select a clip` warning. */
    static __OSwindow() => WinExist("OS_PopupWindow ahk_class DroverLord - Window Class " this.winTitle)

    /** Attempts to close some Premiere errors using UIA. */
    static __closeOSWindow() {
        try {
            if !this.__OSwindow()
                return true
            windowUIA := UIA.ElementFromHandle("OS_PopupWindow ahk_class DroverLord - Window Class " this.winTitle,, false)

            ;// "Please select a clip" error (obj select tool)
            ;// I still need to generate a tree on a frame recursion error to see if this same code will work
            try toastPane := windowUIA.FindElement({Type: 50033, Name:"ToastContainer"})
            if IsSet(toastPane) {
                try closeButt := toastPane.FindElement({Type: 50000, Name:"UI_PictureButton"}).Invoke()
                catch as e {
                    errorLog(e)
                    return false
                }
                return true
            }
        } catch {
            return false
        }
        return false
    }

    /** determines if Premiere is currently saving */
    static __isSaving() {
        if this.__autoSaveActive()
            return true

        if WinExist(this.windowLocale_SaveProj A_Space this.winTitle) {
            v := UIA.ElementFromWindow(this.windowLocale_SaveProj A_Space this.winTitle,, false)
            if !v.CanResize ;// project actually saving
                return true
        }
        return false
    }

    /** true while autosave.ahk is mid-save. Goes stale after 3s so a crashed autosave can never lock playback out */
    static __autoSaveActive() {
        try stamp := CLSID_Objs.loadProp("prem", "autoSaveSaving")
        catch
            return false
        return IsSet(stamp) && stamp != 0
    }

    /**
     * Attempts to use UXP to determine the current Preference file path, before falling back to using `ptf` values
     * @returns {String | false}
     */
    static __getPrefPath() {
        if WinExist(this.winTitle)
            try p := this.__remoteUXP('properties/getPrefPath')
        if IsSet(p) && p != false && p != null
            return StrReplace(p, "\\", "\")
        return (FileExist(ptf['PremProfile'] "Adobe Premiere Pro Prefs")) ? ptf['PremProfile'] "Adobe Premiere Pro Prefs" : ((FileExist(ptf['PremProfile'] "Adobe Premiere Prefs")) ? ptf['PremProfile'] "Adobe Premiere Prefs" : false)
    }

    /**
     * determines whether the current version of premiere is greater than, or equal to, a desired value
     * @param {String} [version] the version you wish to check against
     * @returns {null | Boolean}
     * @example MsgBox(prem.isVerAtleast('27.1'))
     */
    static isVerAtleast(version) {
        if !WinExist(this.winTitle)
            return null
        currentVer := this.__remoteUXP('properties/getPremVer')
        if currentVer = null || !currentVer
            return null
        return VerCompare(currentVer, version) >= 0
    }

    /**
     * handles setting the `cep` or `uxp` status icon within the timeline
     * @param {String} [which] Either; `uxp`, `uia`, or `reset`. Passing `reset` will destroy both icons if they exist
     * @param {Integer} [state] the current state of the plugin
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. If `which` is set to `reset` this param can be omitted, otherwise is required
     */
    static __setRemoteIcon(which, state, uiaObj?) {
        if which = "reset" {
            __stateReset("uxp")
            __stateReset("uia")
            return
        }
        __stateReset(which) {
            if this.%which%Icon != false
                try this.%which%Icon.destroy()
            this.%which%Icon := false
            this.%which%IconState := false
            this.%which%Offset := false
        }
        if !IsSet(uiaObj) {
            throw MethodError("Parameter #3 isn't set.")
        }
        remoteIconSet := IniRead(A_MyDocuments "\tomshi\settings.ini", "Settings", "Remote show Icon", false)
        if !remoteIconSet || remoteIconSet = "false"
            return

        iconConnected := ptf.Icons "\determineUIA icons\" which ".ico"
        iconDisonnected := ptf.Icons "\determineUIA icons\" which "_err.ico"
        if !activeExists := this.existsAndActive() {
            __stateReset(which)
            return
        }

        if this.setShinsIMG(activeExists.winTitle) = false {
            __stateReset(which)
            return
        }
        tab := this.isEditTabActive(uiaObj)
        if tab == null || !tab {
            __stateReset(which)
            return
        }
        checkPanelCommand := (which = "cep") ? Format("http://localhost:{2}/{1}", "isPanelOpen", this.portCEP) : Format("http://localhost:{2}/{1}", "custom/isPanelOpen", this.portUXP)
        switch which {
            case "uxp":
                resp := cmd.httpGet(checkPanelCommand, true)
                this.__%which%Open := (resp == '"uxp visible=true"') ? true : false
                CLSID_Objs.writeProp("prem", "__" which "Open", this.__%which%Open)
        }

        timelineObj := premUIA_Values.getLivePanel("timelineWindow", uiaObj)
        try timelineUIA := timelineObj[1]

        switch which {
            case "uia":
                panes := uiaObj.panesIntact
                if panes == null
                    return
                newState := panes
            case "uxp":
                dockerInstalled := docker.isInstalled(), premRemoteRunning := docker.isContainerRunning("premiereremote-uxp", "premiere-remote")
                newState := (state=1 && this.__%which%Open = true && dockerInstalled && premRemoteRunning)
        }

        imgIcon := newState ? iconConnected : iconDisonnected
        iconExists := this.%which%Icon != false

        ; Update the existing icon's image/state
        if iconExists {
            if newState != this.%which%IconState {
                this.%which%Icon.SetIcon(imgIcon)
                this.%which%IconState := newState
            }
            if !IsSet(timelineUIA) {
                __stateReset(which)
                return
            }
        }

        if !timelineObj
            return

        ;// panel's current top-left in screen coords
        panelLoc := timelineObj.location

        ;// compute the offsets once, then reuse them
        if !this.HasOwnProp(which "Offset") || !this.%which%Offset {
            buttonIndex := (which = "uxp") ? 1 : 2
            timecode := timelineObj.Children[1].Children[1]
            button := timelineObj.FindElement({Type:50000},, buttonIndex)
            if !button
                return
            this.%which%Offset := {
                x: button.location.x - panelLoc.x,
                y: timecode.location.y - panelLoc.y
            }
        }
        off := this.%which%Offset

        ;// where the icon should be initially
        coord.screenToClient(panelLoc.x + off.x, panelLoc.y + off.y, this._scan.hwnd, this._scan.WindowScale, &cX, &cY)
        dx := cX + 4
        dy := cY + 7

        ;// icon already exists: SetFollowOffset is a no-op if nothing changed
        if iconExists {
            this.%which%Icon.SetFollowOffset(dx, dy)
            timelineObj := ""
            return
        }

        ;// otherwise create it
        this.%which%Icon := statusIcon(imgIcon,,, 16)
        this.%which%Icon.follow(this._scan.hwnd, dx, dy, true, 5)
        tryFunc(which, isCCX?) {
            try this.stopPlayback()
            switch which {
                case "uia":
                    try premUIA_Values.forceReset()
                    try this.getTimeline(, true)
                case "uxp":
                    if !docker.isInstalled() {
                        errorLog(MethodError("Docker is not currently installed.", -1))
                        notifyExt.showIfNotExist('premUXPButtonDocker',, "Docker is not currently installed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                        return
                    }
                    if !docker.isContainerRunning("premiereremote-uxp", "premiere-remote") {
                        docker.startComposeService("premiereremote-uxp", "premiere-remote")
                        return
                    }
                    if !this.__%which%Open {
                        n := WinGet.PremName()
                        try MenuSelect(n.winTitle,, this.menusLocale_Window, this.menusLocale_UXP_Plugins, "PremiereRemote")
                        return
                    }
                    try Run(ptf.Backups "\Adobe Backups\Premiere\PremiereRemote\uxp\replaceAndReset.ahk " isCCX)
            }
        }
        if which = "uxp" {
            static getCCX := getExtensionVersion()
            static isCCX := (getCCX = "") ? "" : A_Space getCCX
            this.%which%Icon.SetOnClick(tryFunc.Bind(which, isCCX))
        } else {
            this.%which%Icon.SetOnClick(tryFunc.Bind(which))
        }
        this.%which%IconState := newState
        timelineObj := ""
    }

    static __setUI() {
        switch  {
            case VerCompare(this.currentSetVer, this.spectrumUI_Version) >= 0: this.UI := "Spectrum"
            default: this.UI := this.defaultUI
        }
    }

    /** Sets required class values for the user's premiere theme. Versions greater than the Spectrum UI update will have their theme determined automatically based off their premiere settings file */
    static __determineTheme() {
        switch this.UI {
            case "Spectrum":
                ;// edit tab
                this.__spectrum()
        }
    }

    static __spectrum() {
        UI := __byUI()
        if UI = true
            return
        __byFile()

        ;// =============================
        __byUI() {
            if !WinExist(this.wintitle)
                return false
            UI_HEX := this.__retrieveUIColour()
            if UI_HEX = null
                return false
            switch UI_HEX {
                case "darkest", "dark", "light":
                    this.theme := UI_HEX, this.__setTimelineCol("Spectrum", this.theme)
                    return true
            }
            return false
        }
        __byFile() {
            filecheck := this.__getPrefPath()
            if !filecheck {
                this.theme := this.defaultTheme
                this.__setTimelineCol("Spectrum", this.theme)
                return
            }
            loadSettings := loadXML(FileRead(filecheck))
            if !loadSettings {
                if !Notify.Exist('notDetermined') {
                    Notify.Show('Premiere theme could not be determined. Settings file was busy', 'Defaulting to "' this.defaultTheme '". Fallback default can be set in ``settingsGUI()``', 'C:\Windows\System32\imageres.dll|icon94',,, 'theme=Dark dur=6 bdr=Red show=Fade@250 hide=Fade@250 maxW=400 tag=notDetermined')
                    errorLog(Error("Premiere theme could not be determined. File was busy", -1))
                }
                this.__setTimelineCol("Spectrum", this.defaultTheme)
                return
            }

            props := loadSettings.selectSingleNode("/PremiereData/Preferences/Properties/fe.color.brightnesscc8.1")
            switch props.text {
                case "7.9999998211860657": this.theme := "darkest", this.__setTimelineCol("Spectrum", this.theme)
                case "34.999999403953552": this.theme := "dark",    this.__setTimelineCol("Spectrum", this.theme)
                case "80.000001192092896": this.theme := "light",   this.__setTimelineCol("Spectrum", this.theme)
                case "0": this.__setTimelineCol("Spectrum", this.theme)
                default:
                    if !Notify.Exist('notDetermined') {
                        Notify.Show('Premiere theme could not be determined.', 'Defaulting to "' this.defaultTheme '". Fallback default can be set in ``settingsGUI()``', 'C:\Windows\System32\imageres.dll|icon94',,, 'theme=Dark dur=6 bdr=Red show=Fade@250 hide=Fade@250 maxW=400 tag=notDetermined')
                        errorLog(Error("Premiere theme could not be determined.", -1))
                    }
                    this.theme := this.defaultTheme
                    this.__setTimelineCol("Spectrum", this.defaultTheme)
                    return true
            }
        }
    }

    /**
     * Check for a window containing a class used by windows to denote that a file select/dir select GUI is open (ie. a save window)
     * @returns {Boolean} true if the window **doesn't** exist or false if it does
     */
    static __checkDialogueClass() {
        if WinExist("ahk_class #32770 ahk_exe Adobe Premiere Pro.exe") || WinExist("ahk_class #32770 ahk_exe Adobe Premiere Pro (Beta).exe") {
            return false
        }
        return true
    }

    /**
     * A rudimentary check to determine if a clip might be under the cursor's position based off the timeline colours saved within the class
     * @param {Object} [cursorObj?] a cursor coordinate object obtained from `obj.MousePos()`. will be generated if not passed
     * @param {VarRef} [&colour1] the hexadecimal colour underneath the cursor
     * @param {VarRef} [&colour2] the hexadecimal colour one pixel to the right of the cursor
     * @returns {null | boolean}
     */
    static isClipUnderCursor(cursorObj?, &colour1?, &colour2?) {
        coord.s()
        cursorObj := !IsSet(cursorObj) ? obj.MousePos() : cursorObj
        if !this.__checkCoords(cursorObj)
            return null
        if this.timelineColArr.Length = 0
            return null

        colour1 := this.__getPixel(cursorObj.x, cursorObj.y)
        colour2 := this.__getPixel(cursorObj.x + 1, cursorObj.y)
        colour := (colour1 = this.playhead || colour2 = this.playhead) ? (colour1 = this.playhead ? colour2 : colour1) : colour1
        checkTimelineCols := (colour != this.timelineColArr[1] && colour != this.timelineColArr[2] && colour != this.timelineColArr[3] && colour != this.timelineColArr[4])
        return (!checkTimelineCols ? false : true)
    }

    static __cepInstalled := null
    static __cepFuncMap   := false
    static __cepOpen      := false

    /**
     * This function checks for the existence of [PremiereRemote](https://github.com/sebinside/PremiereRemote/tree/uxp). Can also check for the existence of a specific function within the `index.tsx` file, or desired UXP `ts` file
     * @param {String} [checkFunc=""] the `filename/functionname` ie, `custom/addMatchedAdjustmentLayers`
     * @param {Boolean} [alerts=true] determines whether `Notify` alerts will appear for certain failures
     * @returns {Boolean}
     */
    static __checkPremRemoteDir(checkFunc := "", alerts := true) {
        this.__isUXPInstalled()
        if this.__uxpInstalled != true
            return false
        if checkFunc != ""
            return (this.__uxpInstalled = true && this.__checkPremRemoteFunc(checkFunc, alerts) ? true : false)
        else
            return (this.__uxpInstalled = true ? true : false)
    }

    /** retrieves all CEP functions, stores them in `__cepFuncMap` along with all paramaters */
    static __setCEPfuncs() {
        this.__isRemoteInstalled()
        if this.__cepInstalled != true
            return false
        if IsObject(this.__cepFuncMap)
            return this.__cepFuncMap

        resp := cmd.httpGet(Format("http://localhost:{1}/getRegistryJSON", this.portCEP))
        if resp == null || resp = ""
            return false
        try {
            outer := JSON.parse(resp)
            registry := JSON.parse(outer["result"])
        } catch
            return false
        if !(registry is Map)
            return false
        return this.__cepFuncMap := registry
    }

    /**
     * This function checks the [PremiereRemote](https://github.com/sebinside/PremiereRemote/tree/uxp) `.ts` file for the desired function
     * @param {String | array} checkFunc the `filename/functionname` ie, `custom/addMatchedAdjustmentLayer`
     * @param {Boolean} [alerts=true] determines whether `Notify` alerts will appear for certain failures
     * @returns {Boolean}
     */
    static __checkPremRemoteFunc(checkFunc, alerts := true) {
        this.__isUXPInstalled()
        if this.__uxpInstalled != true {
            errorLog(TargetError("PremiereRemote UXP is not installed.", -2),,, true)
            notifyExt.showIfNotExist('premUXPNotInstalled',, "PremiereRemote UXP is not installed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
            return false
        }
        try {
            if !WinGet.waitUntilResponsive(WinExist(this.exeTitle), 5000) {
                errorLog(MethodError("Premiere appears to be not responsive.", -1))
                notifyExt.showIfNotExist('premNotResponsive',, "Premiere appears to be not responsive.`nThe current function (prem.__checkPremRemoteFunc) will abort.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return false
            }
            open := cmd.httpGet(Format("http://localhost:{2}/{1}", "custom/isPanelOpen", this.portUXP))
            if open != '"uxp visible=true"' && open != true {
                errorLog(MethodError("PremiereRemote UXP panel isn't open.", -1))
                if alerts = true
                    notifyExt.showIfNotExist('premPanelNotOpenUXP',, "PremiereRemote UXP panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
                return false
            }
        } catch {
            errorLog(MethodError("PremiereRemote UXP panel isn't open or communicating with the panel failed.", -1))
            if alerts = true
                notifyExt.showIfNotExist('premPanelNotOpenUXP',, "PremiereRemote UXP panel is not open or communicating with the panel failed.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
            return false
        }
        if !this.__getUXPRegistry() {
            if WinExist(this.winTitle) && alerts = true {
                errorLog(MethodError("PremiereRemote UXP panel isn't open.", -2))
                notifyExt.showIfNotExist('premPanelNotOpenUXP',, "PremiereRemote UXP panel is not open.", 'C:\Windows\System32\imageres.dll|icon233',,, "theme=Dark DUR=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red")
            }
            return false
        }

        switch Type(checkFunc), 0 {
            case "string": return !!this.__getUXPFuncInfo(checkFunc)
            case "array":
                for objs in checkFunc {
                    ;// plain string: `file/func`
                    if Type(objs) = "String" {
                        if !this.__getUXPFuncInfo(objs)
                            return false
                        continue
                    }
                    ;// object: {file: "custom", funcs: ["a", "b"]}
                    file := RegExReplace(StrReplace(objs.file, "\", "/"), "\.ts$")
                    for nfunc in objs.funcs {
                        if !this.__getUXPFuncInfo(file "/" nfunc)
                            return false
                    }
                }
                return true
        }
    }

    /**
     * uses the user's `KSA.prem.shuttlestop` hotkey to stop playback
     * @param {Boolean} [checkIsPlaying=false] whether the function will actively check if something is playing before issuing a command to stop playback. Defaults to `false`.
     * */
    static stopPlayback(checkIsPlaying := false) {
        if checkIsPlaying = true {
            playing := this.isPlaying()
            if !playing || playing == null
                return
        }
        if !this.__isSaving()
            SendInput(KSA.prem.shuttleStop)
    }

    /**
     * uses the user's `KSA.prem.playStop` hotkey to start playback
     */
    static startPlayback() {
        playing := this.isPlaying()
        if playing || playing == null
            return
        if !this.__isSaving()
            SendInput(KSA.prem.playStop)
    }

    /** cache locale after first lookup */
    static busyWin := false
    /**
     * Determines if a window exists that may indicate Premiere is busy. ie; "Render and Replace Progress", "Encoding", "Save Project", "Tracking...", etc
     * @returns {Boolean}
     */
    static __busyWindows() {
        if !this.busyWin {
            this.busyWin := Map(
                "projSettings", premDict.loc("$$$/Premiere/Menu/MainMenu/Project/ProjectSettings", "zdictionary_PPRO_{locale}.dat", "Project Settings", true),
                "import",       premDict.loc("$$$/Premiere/FrontEnd/Import", "zdictionary_PPRO_{locale}.dat", "Import"),
                "tracking",     premDict.loc("$$$/Premiere/DLG/TrackingProgressDialog/Title", "zdictionary_PPRO_{locale}.dat", "Tracking..."),
                "encoding",     premDict.loc("$$$/CSReview/EncodingTitle", "zdictionary_PPRO_{locale}.dat", "Encoding"),
                "rndRplc",      premDict.loc("$$$/Premiere/Libraries/Dialogs/RenderAndReplaceProgress", "zdictionary_PPRO_{locale}.dat", "Render and Replace Progress"),
                "kbdSct",       premDict.loc("$$$/dvaeve/ksv/kResDLGShortcutsDlgTitle", "zdictionary_PPRO_{locale}.dat", "Keyboard Shortcuts"),
                "pref",         premDict.loc("$$$/Premiere/Menu/MainMenu/PremierePro/Preferences", "zdictionary_PPRO_{locale}.dat", "Preferences"),
                "seqSet",       premDict.loc("$$$/Premiere/DLG/SequenceSettingsDialog/kResDLGSequenceSettingsDialogTitle", "zdictionary_PPRO_{locale}.dat", "Sequence Settings"),
                "openProj",     premDict.loc("$$$/Frontend/Application/OpenProject", "zdictionary_PPRO_{locale}.dat", "Open Project"),

                ;// other plugins
                "plugin_universe_preset_wintitle", premPluginDict_Universe.loc("ccui.cpp.ModalBrowser.windowTitleDefault")
            )
        }

        busyWins := [this.busyWin["rndRplc"], this.busyWin["encoding"], this.windowLocale_SaveProj, this.busyWin["tracking"], this.busyWin["import"], this.busyWin["projSettings"], this.busyWin["kbdSct"], this.busyWin["pref"], this.busyWin["seqSet"], this.busyWin["openProj"]]
        for v in busyWins {
            if WinExist(v A_Space this.winTitle)
                return true
        }
        return false
    }

    /**
     * This function is syntatic sugar to activate a [PremiereRemote](https://github.com/sebinside/PremiereRemote/tree/uxp) uxp function. If the uxp function returns a `json` object, this function will attempt to pass that back as such. The actual logic lives in `AdobeRemoteUXP.__remoteUXPCore()`
     * ## Warning
     *
     * ##### *If you intend on sending a parameter that contains a SPACE you need to use `%20` instead. ie; instead of `Gaussian Blur`, use `Gaussian%20Blur`*. The function will attempt to rectify this for you automatically, but relying on such could result in issues.
     * ##### Similarly; sending a parameter with `&` may cause issues. It is recommended to send `%26` instead. This function will attempt to rectify the issue itself but again, relying on such could result in issues.
     * @param {String} whichFunc the function you wish to call. **must include the file name**, eg. `common/getActiveSequenceName`. If the file is stored in a folder, the entire path must be passed, eg. `shared/storeSequence/swapPreviousSequence`
     * @param {Boolean} [runAsync=false] determines whether tell `cmd.httpGet()` to run synchronously or asynchronously
     * @param {Varadic/String} params any additional paramaters you need to pass to your function. do **not** add the `&` that goes between paramaters, this function will add that itself
     * @returns {String | Boolean | Object | null}
     */
    static __remoteUXP(whichFunc, runAsync := false, params*) => this.__remoteUXPCore(whichFunc, runAsync, params*)

    /**
     * attempts to use `UXP` or `ShinsImgClass` to retrieve the currently set UI hex colour
     * @since (uxp) 26.5
     * @returns {String | null} Hexadecimal formatted string
     */
    static __retrieveUIColour() {
        if !WinExist(this.exeTitle) {
            ;// throw
            errorLog(TargetError("Premiere is currently not open."))
            return null
        }

        ;// if premver greater than 26.5 we can use UXP to determine the colour
        try remote := (A_ScriptName = "Core Functionality.ahk") ? this.remoteActiveUXP : (CLSID_Objs.load("prem").remoteActiveUXP)
        tryUXP := (VerCompare(this.currentSetVer, "v26.5") >= 0 && IsSet(remote) && remote) ? __useUXP() : false
        __useUXP() {
            try {
                open := cmd.httpGet(Format("http://localhost:{2}/{1}", "custom/isPanelOpen", this.portUXP))
                if open != null && open = '"uxp visible=true"' || open = true {
                    try remoteBG := cmd.httpGet(Format("http://localhost:{2}/{1}", "properties/getBackgroundColour", this.portUXP))
                    catch {
                        return false
                    }
                    if !(remoteBG is string) || remoteBG = null
                        return false
                    try remoteBG := JSON.parse(StrReplace(SubStr(remoteBG, 2, StrLen(remoteBG)-2), "\", ""))
                    catch {
                        return false
                    }
                    if remoteBG != false && remoteBG !== null {
                        if remoteBG["value"]["red"] == remoteBG["value"]["green"] && remoteBG["value"]["green"] == remoteBG["value"]["blue"] {
                            switch SubStr(remoteBG["value"]["red"], 1, 6) {
                                case "0":      return "darkest"
                                case "0.1137": return "dark"
                                case "0.8352": return "light"
                            }
                        }
                    }
                }
            }
            return false
        }
        if tryUXP != false
            return tryUXP

        ;// try using Shin's
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return null
        }
        if !this.setShinsIMG(name.winTitle)
            return null
        if !tab := premUIA_Values.getLivePanel("homeTab")
            return null
        x := tab.location.x, y := tab.location.y
        ; convert screen coords -> client-relative coords
        coord.screenToClient(x, y, this._scan.hwnd, this._scan.WindowScale, &localX, &localY)
        return this.__uiByHex(Format("0x{:x}", this._scan.GetPixel(localX, localY, true)))
    }

    /**
     * @returns {String} which UI setting the user has set. `darkest`/`dark`/`light`
     */
    static __uiByHex(hex) {
        switch hex {
            case 0x1d1d1d: return "darkest"
            case 0x323232: return "dark"
            case 0xf8f8f8: return "light"
        }
    }

    /**
     * Core check: given a UIA `Edit` tab element, determine whether it is the active workspace tab.
     * Has no dependency on the `determineUIA` COM object, so it is safe to call while that object is still being built.
     * @param {UIA.IUIAutomationElement} editEl the `Edit` tab element (type 50020)
     * @returns {Boolean | null} `null` if the check couldn't be performed
     */
    static __editElActive(editEl) {
        switch {
            case (VerCompare(this.currentSetVer, "v27.0") >= 0):
                try return editEl.WalkTree("+1").Type = 50006
                return null

            default:
                name := WinGet.PremName()
                if !name || !isObjHasProp(name, "winTitle", false) {
                    errorLog(UnsetError("Could not determine Premiere window title", -1))
                    return null
                }
                if !this.setShinsIMG(name.wintitle)
                    return null
                try {
                    loc := editEl.location
                    coord.screenToClient(loc.x + (loc.w//2), loc.y + loc.h - 1, this._scan.hwnd,, &px, &py)
                    return this._scan.PixelPosition(this.editTabCol, px, py, 3)
                }
                return null
        }
    }

    /**
     * Uses `UIA` to check the active Premiere window to see whether the `Edit` tab is currently active.
     * @param {ComObj} [uiaObj=unset] paramater to pass in an already set prem UIA object. If not set `initialise()` will be called
     * @returns {Boolean | null} returns `null` if; Premiere does not exist, or attempting to find the `homeTab`/`Edit` element fails. Else returns `true`/`false`
     */
    static isEditTabActive(uiaObj?) {
        if !WinExist(this.exeTitle) {
            errorLog(TargetError("Premiere is currently not open."),,, true)
            return null
        }
        if !tab := premUIA_Values.getLivePanel("homeTab", uiaObj?)
            return null
        try editEl := tab.FindElement({Type: 50020, Name: this.tabsLocale_Edit})
        catch {
            return null
        }
        return this.__editElActive(editEl)
    }

    /**
     * Uses UIA and `ShinsImageClass` to check the Program monitor to see if playback is currently occurring. The `Play/Stop Toggle` button must be visible for this function to work.
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. Will be generated if omitted
     * @returns {Boolean | null} returns null if; Premiere does not exist, Premiere's name could not be determined, UIA values could not be initialised or are not set, `ShinsImageClass` could not be set, or the `Play/Stop Toggle` button could not be found. Else returns `true`/`false`
     */
    static isPlaying(UIAObj?) {
        if !WinExist(this.exeTitle) {
            ;// throw
            errorLog(TargetError("Premiere is currently not open."),,, true)
            return null
        }
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return null
        }
        if !this.setShinsIMG(name.winTitle)
            return null
        coord.s()
        if !progMon := premUIA_Values.getLivePanel("programMonitor", UIAObj?)
            return null
        try button := progMon.FindElement({Type:50000, Name:this.buttLocale_PlayStop, matchmode:"Substring"})
        catch {
            errorLog(TargetError("Play/Stop button could not be found", -1))
            return null
        }

        centerX := button.location.x + Round((button.Location.w/2))
        centerY := button.location.y + Round((button.Location.h/2))
        ; convert screen coords -> client-relative coords
        coord.screenToClient(centerX, centerY, this._scan.hwnd, this._scan.WindowScale, &localX, &localY)

        centerPix := this._scan.GetPixel(localX, localY, true)
        abovePix  := this._scan.GetPixel(localX, localY - 4, true)
        return (centerPix == abovePix)
    }

    /**
     * Uses UIA to determine if the multicam view is active or not.
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. Will be generated if omitted
     * @returns {null | boolean} returns null if; Premiere does not exist, Premiere's name could not be determined, UIA values could not be initialised or are not set. Else returns `true`/`false`
     */
    static isMultiCamActive(UIAObj?) {
        if !WinExist(this.exeTitle) {
            ;// throw
            errorLog(TargetError("Premiere is currently not open."),,, true)
            return null
        }
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return null
        }
        if !progMon := premUIA_Values.getLivePanel("programMonitor", UIAObj?)
            return null
        try progMon.FindElement({Type:50003, Name:this.buttLocale_SelectMulti})
        catch {
            return false
        }
        return true
    }

    /**
     * @param {String} [title=unset]
     * @returns {Boolean}
     */
    static setShinsIMG(title?) {
        if !IsSet(title) {
            if !getTitle := this.existsAndActive() {
                return false
            }
            title := getTitle.wintitle
        }
        if !this._scan {
            this._scanTitle := title
            try this._scan := ShinsImageScanClass(this._scanTitle)
            catch {
                errorLog(UnsetError("ShinsImageScanClass failed to be set.", -1), "title: " title)
                return false
            }
            this._scan.autoUpdate := 0
            try this._scan.Update()
            catch {
                errorLog(MethodError("ShinsImageScanClass failed to update. Had not been set.", -1), Format("title: {} || hwnd: {}", title, this._scan.hwnd))
                return false
            }
            return true
        }
        hwnd := WinExist(title)
        if this._scanTitle != title || this._scan.hwnd != hwnd {
            this._scanTitle := title
            this._scan.hwnd := WinExist(this._scanTitle)
            if !this._scan.hwnd || !this._scanTitle
                return false
            try this._scan.Update()
            catch {
                errorLog(MethodError("ShinsImageScanClass failed to update. Was set but different values were present.", -1), Format("title: {} || hwnd: {}", title, this._scan.hwnd))
                return false
            }
            return true
        }
        try this._scan.Update()
        catch {
            errorLog(MethodError("ShinsImageScanClass failed to update. Was already set", -1), Format("title: {} || hwnd: {}", title, this._scan.hwnd))
            return false
        }
        return true
    }

    /**
     * Calls a `PremiereRemote` function to directly save the current project, then verifies the active sequence didn't change.
     * @param {Boolean} [andWait=true] wait for the `Save Project` window to open/close
     * @param {Integer} [checkSeqTime=1000] `ms` to sleep before each active-sequence check
     * @param {Integer} [checkAmount=1] number of sequence checks (`0` disables). Values above `1` may switch the sequence back if the user changes it manually after a save
     * @param {Boolean} [continueOnBusy=false] attempt the save even if Premiere's state looks busy
     * @param {Object} [timeout={appear: 2, close: 30}] how long to wait for the `Save Project` window, only used when `andWait` is `true`. Missing or invalid properties fall back to their defaults
     * - `appear` {Integer} : seconds to wait for the window to appear
     * - `close`  {Integer} : seconds to wait for the window to close once it has appeared
     * @returns {Boolean/String}
     * - `true`              : successful
     * - `false`             : `PremiereRemote` not installed / save attempt failed / Premiere not found
     * - `"timeout"`         : the save project window opened but never closed
     * - `"timeout_nosave"`  : the save project window never opened
     * - `"busy"`            : another window may be open in Premiere that could cause saving to fail
     */
    static save(andWait := true, checkSeqTime := 1000, checkAmount := 1, continueOnBusy := false, timeout := {appear: 2, close: 30}) {
        if !IsInteger(checkAmount) || !IsInteger(checkSeqTime) || !isBool(andWait) || !isBool(continueOnBusy) {
            errorLog(TypeError("Incorrect Parameter Type"),,, true)
            return false
        }
        if !IsObject(timeout) || (timeout.HasOwnProp("appear") && !IsInteger(timeout.appear)) || (timeout.HasOwnProp("close") && !IsInteger(timeout.close))
            timeout := {appear: 2, close: 30}
        else if !timeout.HasOwnProp("appear") || !timeout.HasOwnProp("close") {
            timeout.appear := (timeout.HasOwnProp("appear")) ? timeout.appear : 2
            timeout.close := (timeout.HasOwnProp("close")) ? timeout.close : 30
        }
        ;// the below windows will halt or delay the save process if they exist
        waitSave := "(?:" this.windowLocale_clipFXTitle " - RX 11) " this.winTitle
        haltSave := "(?:" this.windowLocale_SaveProj ") " this.winTitle
        if winExt.ExistRegex(haltSave)
            return "busy"
        if winExt.ExistRegex(waitSave) && !winExt.WaitCloseRegex(waitSave,, 10)
            return "busy"

        premWindow := WinGet.PremName()
        if !premWindow || Type(premWindow) != "Object"
            || (!premWindow.HasProp("winTitle") || premWindow.winTitle = "")
            && !premWindow.HasProp("titleCheck") && !premWindow.HasProp("saveCheck") {
            errorLog(UnsetError("prem.save() was unable to determine the title of the Premiere Pro window"), "The user may not have the correct year set within the settings", 1)
            return false
        }

        try {
            procName  := WinGetProcessName(premWindow.winTitle)
            procClass := WinGetClass(premWindow.winTitle)
        } catch {
            ;// prem may have crashed
            return false
        }

        if !continueOnBusy {
            isPrem := (procName = "Adobe Premiere Pro.exe" || procName = "Adobe Premiere Pro (Beta).exe")
            badClass := (procClass != "Premiere Pro" && procClass != "Premiere Pro (Beta)")
            if (isPrem && badClass) || !this.isEditTabActive()
                return "busy"
        }

        if !this.__checkPremRemoteFunc(["custom/save", "shared/storeSequence/armSequenceGuard", "shared/storeSequence/disarmSequenceGuard"])
            return false

        origSeq := false
        if checkAmount != 0 {
            ;// failsafe lifetime: covers the whole save + grace period, so a leak self-heals
            failsafe := (timeout.appear*1000)+checkSeqTime
            origSeq := this.__remoteUXP("shared/storeSequence/armSequenceGuard",, "windowMs=" failsafe)
            if origSeq = null
                origSeq := false
        }

        ;// save
        saveTitle := this.windowLocale_SaveProj A_Space this.exeTitle
        state     := {hasAppeared: false, hasClosed: false}
        blocker   := block_ext()
        unblock   := (*) => blocker.Off() ;// single function object so SetTimer can reset the same timer

        onAppear(*) {
            if state.hasAppeared
                return
            state.hasAppeared := true
            SetTimer(unblock, -500) ;// dialog is up, release inputs shortly after
        }
        onClose(*) {
            state.hasAppeared := true
            state.hasClosed := true
        }

        try {
            WinEvent.Exist(onAppear, saveTitle)
            WinEvent.Close(onClose, saveTitle)

            blocker.On(false)
            SetTimer(unblock, -1500) ;// failsafe in case the dialog never shows

            if !this.__remoteUXP("custom/save")
                return false
            if !andWait
                return true

            ;// Sleep pumps messages so the WinEvent callbacks can flip the flags
            deadline := A_TickCount + timeout.appear * 1000
            while !state.hasAppeared && A_TickCount < deadline
                Sleep(10)
            if !state.hasAppeared
                return "timeout_nosave"

            deadline := A_TickCount + timeout.close * 1000
            while !state.hasClosed && A_TickCount < deadline
                Sleep(10)
            if !state.hasClosed
                return "timeout"
        } finally {
            SetTimer(unblock, 0)
            blocker.Off()
            try WinEvent.Stop("Exist", saveTitle)
            try WinEvent.Stop("Close", saveTitle)

            if origSeq {

                disarm(*) {
                    try this.__remoteUXP("shared/storeSequence/disarmSequenceGuard",, "token=" origSeq)
                }
                SetTimer(disarm, -Max(1, checkSeqTime))
            }
        }
        return true
    }

    /**
     * This function is to reduce repeat code and is designed to save the current project, then wait for premiere to catch up refocusing the timeline.
     * This function will never *always* work perfectly due to Premiere being Premiere and ranging quite wildly how it performs at any given time.
     * If you notice any issues you may need to slow this function down even further.
     *
     * This function is mostly designed to be used in scripts like `render and replace.ahk` and the `render previews` scripts where **speed** isn't *super* important.
     * @returns {Boolean|String} returns boolean or `"active"` if timeline was the active window
     */
    static saveAndFocusTimeline() {
        haltSave := "(?:" this.windowLocale_SaveProj ") " this.winTitle
        if !uiaVals := premUIA_Values.initialise()
            return false
        if !this.__setTimelineValues(false) {
            return false
        }
        saveAttempt := this.save()
        if saveAttempt = "timeout"
            return false
        if saveAttempt = "busy" {
            if winExt.ExistRegex(haltSave)
                return false
            return true
        }
        if (saveAttempt = false ||  saveAttempt = "timeout_nosave") {
            SendEvent("^s")
            if !winExt.WaitRegex(haltSave,, 3) {
                tool.Cust("Function timed out waiting for save prompt")
                return false
            }
            if !winExt.WaitCloseRegex(haltSave,, 10) {
                tool.Cust("Function timed out waiting for save prompt to close")
                return false
            }
        }
        sleep 150
        if !premUIA_Values.__isUiaElementActive("timelineWindow", uiaVals) {
            tool.Cust("Premiere should automatically refocus the timeline")
            waitTimeline := this.__waitForTimeline()
            if waitTimeline = null || !waitTimeline
                return false
            return "active"
        }
        return true
    }

    /**
     * This function will drag and drop any previously saved preset onto the clip you're hovering over. Your saved preset MUST be in a folder for this function to work.
     * @param {String} item in this function defines what it will type into the search box (the name of your preset within premiere)
     * @param {Integer} [folderDepth=2] how many folders deep your preset is
     */
    static preset(item, folderDepth := 2)
    {
        if Type(item) != "string" {
            ;// throw
            errorLog(TypeError("Incorrect value type in Parameter #1", -1, item),,, 1)
        }
        keys.allWait()
        ToolTip("Your Preset is being dragged")
        coord.s()
        block.On()
        MouseGetPos(&xpos, &ypos)
        if !effNN := premUIA_Values.getLivePanel("effectsWindow",, &premUIA) {
            block.Off()
            return
        }
        if !this.fxSearch("", effNN) {
            block.Off()
            return
        }
        coord.c("screen")
        CaretGetPos(&carx, &cary)
        if !IsSet(carx) || !IsSet(cary) || (!carx && !cary) {
            block.Off()
            return
        }
        MouseMove(carx-5, cary+5)
        SendInput(item)
        sleep 50
        MouseMove(0, (32.5*(folderDepth+1)), 1, "R")
        SendInput("{Click Down}")
        MouseMove(xpos, ypos, 2) ;in some scenarios if the mouse moves too fast a video editing software won't realise you're dragging. if this happens to you, add ', "2" ' to the end of this mouse move
        SendInput("{Click Up}")
        this.fxSearch("", effNN)
        this.__focusTimeline(premUIA)
        block.Off()
    }

    /**
     * Highlights the searchbox within the desired panel. Allows the user to set its current search value.
     * @param {String} [setValue=unset] The value you want the search field to be populated with. If the user want's the search field emptied, they will need to set this parameter to `""`
     * @param {ComObj} [uiaObj=unset] paramater to pass in an already set prem UIA object. If not set `initialise()` will be called
     * @param {String} [window="effectsWindow"] The window you wish to operate on. This parameter will not do anything unles `uiaObj` is `unset`
     */
    static fxSearch(setValue?, uiaObj?, window := "effectsWindow")
    {
        coord.s()
        block.On()
        if !effNN := IsSet(uiaObj) ? uiaObj : premUIA_Values.getLivePanel(window) {
            block.Off()
            return false
        }
        try {
            searchBox := effNN.FindElement({Type: 50004, AutomationId: 1})
            searchBox.SetFocus()
            if IsSet(setValue) && Type(setValue) = "String"
                searchBox.value := setValue
        } catch {
            block.Off()
            return false
        }
        block.Off()
        return true
    }

    /**
     * checks for and disables the `Direct Manipulation` button that appears in the bottom left of the program monitor when you select a clip
     * this button being enabled can be annoying as it will then pause playback if you click anything else in the timeline
     * @param {String} [toggleKey=ksa.prem.toggleCropDirectManip] the shortcut to send to toggle off Direct Manip. Defaults to a KSA value
     */
    static disableDirectManip() {
        ;// button was only added in specrum UI
        if VerCompare(this.currentSetVer, this.spectrumUI_Version) < 0
            return
        coord.s()
        block.On()
        if !progNN := premUIA_Values.getLivePanel("programMonitor") {
            block.Off()
            return
        }
        try {
            ;// for whatever reason trying to use `.Invoke()` on the element doesn't work. Neither do any of the other UIA functions
            dirMan := progNN.FindElement({Type:"Button", Name:this.buttLocale_DirectManip})
            if dirMan.Value = "Not Selected"
                return
            if !WinActive(this.winTitle) || !this.__checkDialogueClass() || this.__busyWindows()
                return
            coord.s()
            mousePos := obj.MousePos()
            x := dirMan.location.x+(dirMan.location.w//2)
            y := dirMan.location.y+(dirMan.location.h//2)
            MouseMove(x, y, 0)
            SendInput("{LButton}")
            MouseMove(mousePos.x, mousePos.y, 0)
            block.Off()
            return
        } catch as e {
            block.Off()
            return
        }
    }

    /**
     * Attempts to use `ShinsImageScanClass` to retrive the pixel value at the desired coordinates. Will fallback to `PixelGetColor` on failure.
     * @param {Integer} [x] the `x` coordinate you wish to check. Should be a `screen` coordinate
     * @param {Integer} [y] the `y` coordinate you wish to check. Should be a `screen` coordinate
     * @param {String} [title=unset] the title of the current premiere window. Can be left unset and will be determined automatically
     * @returns {Hexadecimal}
     */
    static __getPixel(x, y, title?) {
        if !this.setShinsIMG(title?) {
            errorLog(MethodError("falling back to PixelGetColor", -1))
            return PixelGetColor(x, y)
        }
        else {
            coord.screenToClient(x, y, this._scan.hwnd, this._scan.WindowScale, &localX, &localY)
            return Format("0x{:x}", this._scan.GetPixel(localX, localY, true))
        }
    }

    /**
     * Attempts to use `ShinsImageScanClass` to search for the pixel value through the desired coordinates. Will fallback to `PixelSearch` on failure. Returns `screen` coordinates.
     * @param {Hexadecimal} [colour]
     * @param {Integer} [x1] the starting `x` coordinate you wish to check. Should be a `screen` coordinate
     * @param {Integer} [y1] the starting `y` coordinate you wish to check. Should be a `screen` coordinate
     * @param {Integer} [x2] the ending `x` coordinate you wish to check. Should be a `screen` coordinate
     * @param {Integer} [y2] the ending `y` coordinate you wish to check. Should be a `screen` coordinate
     * @param {Integer} [variance=0] the level of variance you wish to allow
     * @param {String} [title=unset] the title of the current premiere window. Can be left unset and will be determined automatically
     * @param {VarRef} [xPos] the `x` coordinate the colour was found (will only be set if `.found` is `true`)
     * @param {VarRef} [yPos] the `y` coordinate the colour was found (will only be set if `.found` is `true`)
     * @param {String} [scanType="LRTB"] accepts; `"LRTB"`, `"RLTB"`, `"LRBT"`, `"RLBT"`, `"TBRL"`, `"TBLR"`, `"BTRL"`, `"BTLR"`
     * @returns {Object} {x: {Integer}, y: {Integer}, found: {Boolean}}
     */
    static __getPixelRegion(colour, x1, y1, x2, y2, variance := 0, title?, &xPos?, &yPos?, scanType := "LRTB") {
        if !this.setShinsIMG(title?) {
            search := PixelSearch(&xCol, &yCol, x1, y1, x2, y2, colour, variance?)
            return {x: xCol, y: yCol, found: search}
        }
        coord.screenToClient(x1, y1, this._scan.hwnd, this._scan.WindowScale, &startX, &startY)
        coord.screenToClient(x2, y2, this._scan.hwnd, this._scan.WindowScale, &endX, &endY)

        originX := Min(startX, endX)
        originY := Min(startY, endY)
        w := ((Max(startX, endX) - originX) <= 0) ? 1 : (Max(startX, endX) - originX)
        h := ((Max(startY, endY) - originY) <= 0) ? 1 : (Max(startY, endY) - originY)

        search := this._scan.PixelRegion(colour, originX, originY, w, h, variance, &xPos, &yPos, scanType)
        if !search
            return {x: unset, y: unset, found: false}
        coord.clientToScreen(xPos, yPos, this._scan.hwnd, this._scan.WindowScale, &xPos, &yPos)
        return {x: xPos, y: yPos, found: search}
    }

    /**
     * Checks the api to determine if a clip is selected in a variety of ways
     * @param {Boolean | String} [single=false] accepts; `true`/`false`/`'multi'`
     * @returns {Boolean | null}
     */
    static isClipSelected(single := false) {
        if single != false && single != true && single != "multi" {
            ;// throw
            errorLog(PropertyError("Incorrect Value in Parameter #1", -2, single),,, true)
            return null
        }
        if !this.__checkPremRemoteFunc(['custom/isSelected', 'custom/isSelectedSingle', 'custom/isSelectedMultiple'])
            return null

        switch single {
            case false:   which := 'isSelected'
            case true:    which := 'isSelectedSingle'
            case "multi": which := 'isSelectedMultiple'
        }
        return (!IsSet(which) ? null : ((this.__remoteUXP("custom/" which, true) = false ? false : true)))
    }

    /**
     * helper function for `valuehold()` and `manInput()` to create an object for the desired parameter
     * @param effCtrlNN the UIA object of the eff control panel to pass in
     * @param control the desired control. Case sensititve
     * @param secondText whether you wish to interact with the first input field or the second
     */
    static __determineEffCtrlObj(effCtrlNN, control, secondText) {
        switch this.UI {
            case "Spectrum": effCtrlArr := ["Position", "Scale", "Scale Width", "Rotation", "Anchor Point", "Anti-flicker Filter", "Crop Left", "Crop Top", "Crop Right", "Crop Bottom", "Opacity"]
        }
        if !pos := effCtrlArr.IndexOf(control) {
            block.Off()
            return false
        }
        if control != "Position" && control != "Anchor Point"
            secondText := false
        children := effCtrlNN.Children
        num := 0
        motionPos := 0
        for i, child in children {
            if child.Name == "Toggle the effect on or off" { ;// motion tab begin
                motionPos := i
                continue
            }
            if motionPos = 0
                continue
            if child.Name == "Toggle animation" {
                if ++num < pos
                    continue
                return {keyframe: children[i], reset: children[i+4], text: (secondText = true) ? children[i+6] : children[i+5]}
            }
        }
    }

    /**
     * ## Warning
     * - ##### The activation key for this function needs to be a *single* key without any modifiers.
     * - ##### The control must be visible for this function to work
     *
     * A function to warp to one of a videos values (scale , x/y, rotation, etc) click and hold it so the user can drag to increase/decrease. Also allows for tap to reset.
     * @param {String} control is which control you wish to adjust. This parameter is CASE SENSETIVE!!. Valids options;
     * `"Position", "Scale", "Scale Width", "Rotation", "Anchor Point", "Anti-flicker Filter", "Crop Left", "Crop Top", "Crop Right", "Crop Bottom", "Opacity"`
     * @param {Integer | false} secondText whether you wish to adjust the first text box, or the second. Must be set to `false` for controls that only have one text input
     */
    static valuehold(control, secondText := false)
    {
        coord.s()
        MouseGetPos(&xpos, &ypos)
        block.On()
        if !effCtrlNN := premUIA_Values.getLivePanel("effectControls",, &premUIA) {
            block.Off()
            return
        }
        selected := this.isClipSelected()
        if !selected || selected == null {
            block.Off()
            errorLog(Error("No clips are selected", -1),, 1)
            keys.allWait()
            return
        }
        if !this.__setEffContScrollbar(effCtrlNN, 0) {
            block.Off()
            keys.allWait()
            return
        }
        this.__focusTimeline(premUIA)

        paramObj := this.__determineEffCtrlObj(effCtrlNN, control, secondText)
        if !IsSet(paramObj) || paramObj = false {
            block.Off()
            return
        }

        MouseMove(paramObj.text.location.x, paramObj.text.location.y)
        sleep 50 ;required, otherwise it can't know if you're trying to tap to reset
        ToolTip("")
        if !GetKeyState(A_ThisHotkey, "P") {
            MouseMove(paramObj.reset.location.x, paramObj.reset.location.y)
            SendInput("{Click}")
            MouseMove(xpos, ypos)
            this.disableDirectManip()
            block.Off()
            return
        }
        ;// waiting for the user to release the key
        SendInput("{Click Down}")
        block.Off()
        keys.allWait()
        SendInput("{Click Up}" "{Enter}")
        sleep 200 ;was experiencing times where ahk would just fail to excecute the below mousemove. no idea why. This sleep seems to stop that from happening and is practically unnoticable
        this.disableDirectManip()
        MouseMove(xpos, ypos)
    }

    /**
     * Move back and forth between edit points from anywhere in premiere. Be careful that your `shuttle stop` keyframe doesn't have any additional keyboard shortcuts assigned with modifiers.
     * ie. if `Shuttle Stop` is <kbd>k</kbd> don't have anything set to <kbd>Shift + k</kbd> or <kbd>Ctrl + k</kbd> etc. Otherwise if you activate this function consecutively, modifiers might "leak" when unintended causing that hotkey to be activated. By default `Play around` was set for me which was causing issues
     * @param {String} window the hotkey required to focus the desired window within premiere
     * @param {String} direction is the hotkey within premiere for the direction you want it to go in relation to "edit points"
     * @param {String} [keyswait=1] an integer you wish to pass to `keys.allWait()`'s first parameter
     * @param {Boolean/Object} [checkMButton=false] determine whether the function will wait to see if <kbd>MButton</kbd> is pressed shortly after (or is being held). This can be useful with panning around Premiere's `Program` monitor (assuming this function is activated using tilted scroll wheels, otherwise leave this param as false). This parameter can either be set to `true/false` or an object containing key `T` along with the timeout duration. Eg. `{T:"0.3"}`
     * @param {String} [activationKeys="{Shift}{F21}{F23}"] the keys you use to activate this function so they can be passed to `block_ext()` (otherwise you may have issues activating this hotkey consecutively)
     */
    static wheelEditPoint(window, direction, keyswait := 1, checkMButton := false, activationKeys := "{Shift}{F21}{F23}") {
        SetKeyDelay(0)
        if Type(window) != "string" || Type(direction) != "string" || Type(keyswait) != "integer" || (Type(checkMButton) != "integer" && Type(checkMButton) != "object") {
            ;// throw
            errorLog(TypeError("Incorrect Parameter type passed to function", -1),,, true)
            return
        }
        if !this.__checkPremRemoteFunc(['custom/resetSelection', 'custom/getPlayheadPosTicks']) {
            errorLog(MethodError("Required PremiereRemote functions missing.", -1))
            return
        }
        if checkMButton != false {
            if GetKeyState("MButton", "P") || GetKeyState("MButton")
                return
            timeoutVal := (IsObject(checkMButton) && checkMButton.HasOwnProp("T")) ? "T" LTrim(String(checkMButton.T), "T") : "T0.1"
            if KeyWait("MButton", timeoutVal " D")
                return
        }
        if !premUIA := premUIA_Values.initialise()
            return
        blocker := block_ext()
        blocker.On(,, "{Tab}{F4}{Enter}{sc01C}{NumpadEnter}{sc11C}{vk0D}{Escape}" activationKeys)
        this.stopPlayback(true)
        sleep 50

        switch window {
            case ksa.prem.timelineWindow:
                multCam := this.isMultiCamActive(premUIA)
                if multCam = true || multCam = null {
                    ;// If you ever use the multi camera view you unfortunately cannot simply send the required hotkey, for whatever reason there is a potential for premiere to get stuck within a multicam nest.
                    ;// hopefully one day adobe fixes this bug - https://community.adobe.com/t5/premiere-pro-bugs/next-previous-edit-point-on-any-track-gets-stuck-in-multi-camera-view/idi-p/15250392#M48002
                    timelineAct := premUIA_Values.__isUiaElementActive('timelineWindow', premUIA)
                    if !timelineAct {
                        this.__focusTimeline(premUIA)
                        sleep 150
                    }
                    startTick := this.__remoteUXP('custom/getPlayheadPosTicks')
                    SendInput(direction)
                    sleep 25
                    newTick := this.__remoteUXP('custom/getPlayheadPosTicks')
                    if startTick == newTick {
                        delaySI(30, ksa.prem.stepBackOneFrame, ksa.prem.stepforwardOneFrame)
                        try {
                            loadPrem := CLSID_Objs.load('prem')
                            loadPrem.didWiggle := A_TickCount
                            SetTimer((*) => (loadPrem.didWiggle := false), -2000)
                        } catch as e {
                            errorLog("failed to interact with Premiere ComObject", -1)
                        }
                    }
                    this.__focusTimeline(premUIA)
                    keys.allWait(keyswait)
                    blocker.Off()
                    return
                }
            case ksa.prem.effectControls:
                selected := this.isClipSelected()
                if !selected || selected == null {
                    keys.allWait(keyswait)
                    blocker.Off()
                    errorLog(Error("No clip currently selected. Aborting...", -1))
                    notifyExt.showIfNotExist('wheelEditNoClip',, "No clip currently selected. Aborting...",,,, "DUR=3")
                    return
                }
                origTimecode := this.getPlayheadPosition(false)
                effCtrlAct := premUIA_Values.__isUiaElementActive('effectControls', premUIA)
                if !effCtrlAct || effCtrlAct == null {
                    try {
                        eff  := premUIA_Values.getLivePanel('effectControls')
                        prog := premUIA_Values.getLivePanel('programMonitor')
                        effButt := eff.FindElement({Type: 50000, Name: "UI_Button"})
                        effButt.Invoke()
                        prog.FindElement({Type: 50000, Name: "UI_Button"}).Invoke()
                        effButt.Invoke()
                        sleep 25
                        delaySI(20, "^a", ksa.prem.deselectAll)
                    } catch {
                        errorLog(Error("UIA focus failed. falling back to manual method", -1))
                        delaySI(20, window, ksa.prem.programMonitor, window, "^a", ksa.prem.deselectAll)
                    }
                }
            default: SendInput(window) ;focuses the timeline/desired window
        }
        SendInput(direction)
        if window = ksa.prem.effectControls {
            newTimecode := this.getPlayheadPosition(false)
            if origTimecode == newTimecode {
                try {
                    effCtrl := premUIA_Values.getLivePanel("effectControls")
                    scroll := this.__getEffContScrollBar(effCtrl)
                }
                this.__remoteUXP('custom/resetSelection')
                sleep 100
                SendInput(direction)
                if IsSet(effCtrl) && scroll != false && scroll != null {
                    try {
                        if scroll.percent != 0 {
                            origPer := scroll.percent
                            loop 3 {
                                this.__setEffContScrollbar(effCtrl, origPer)
                                newScroll := this.__getEffContScrollBar(effCtrl)
                                if newScroll.percent != scroll.percent
                                    break
                                origPer += 20
                            }

                        }
                    }
                }
            }
        }
        keys.allWait(keyswait)
        blocker.Off()
    }

    /**
     * This function moves the cursor to the reset button to reset the "motion" effects
     */
    static reset()
    {
        keys.allWait()
        coord.s()
        block.On()
        if !effCtrlNN := premUIA_Values.getLivePanel("effectControls",, &premUIA) {
            block.Off()
            return
        }
        timelineAct := premUIA_Values.__isUiaElementActive('timelineWindow', premUIA)
        this.__focusTimeline(premUIA)
        selected := this.isClipSelected()
        if !selected || selected == null {
            block.Off()
            errorLog(Error("No clips are selected", -1),, 1)
            keys.allWait()
            return
        }
        if !this.__setEffContScrollbar(effCtrlNN, 0) {
            block.Off()
            keys.allWait()
            return
        }
        try {
            reset := effCtrlNN.FindElement({Type:50000, Name:this.buttLocale_ResetEffect}).Invoke()
        }
        if timelineAct {
            sleep 50
            this.__focusTimeline(premUIA)
        }
        block.Off()
    }

    /**
     * Sets the Effect Controls scrollbar to its topmost value if it has been moved
     * @param {UIA Object} [effCont] the effect controls UIA control. it is recommended to use `effCtrlNN := UIA.ElementFromHandle(premUIA.UIA_Hwnd["effectControls"],, false)` for an updated window
     * @param {Integer} [value=0] a percentage value of how far down the scroll list you want the mouse to click. Keep in mind if you use small values and your scroll bar is large this may have no effect
     * @param {Integer} [mouseSpeed=0] the value to be passed to `SetDefaultMouseSpeed()`. Defaults to `0`
     * @param {Integer} [timeout=1000] the time in `ms` you want to check to ensure the scrollbar has moved. Will check every `50ms`
     * @returns {Boolean}
     */
    static __setEffContScrollbar(effCont, value := 0, mouseSpeed := 0, timeout := 1000) {
        SetDefaultMouseSpeed(mouseSpeed)
        coord.s()
        if !scrollBar := this.__getEffContScrollBar(effCont)
            return false
        if scrollBar = null || scrollBar.uiaObj.value = value
            return true

        getCoords := obj.MousePos()
        scrollY := scrollBar.uiaObj.location.y
        scrollH := scrollBar.uiaObj.location.h

        yLoc := scrollY + (value / 100) * scrollH
        yLoc := Max(scrollY + 1, Min(scrollY + scrollH - 1, Round(yLoc)))  ; clamp inside the track

        Click(scrollBar.uiaObj.location.x + (scrollBar.uiaObj.location.w / 2) A_Space yLoc)
        Sleep 50
        MouseMove(getCoords.x, getCoords.y, 1)
        return true
    }

    /**
     * Uses UIA to retrieve the Effect Controls window scroll bar UIA object
     * @returns {null | false | object}
     */
    static __getEffContScrollBar(effCont, &scrollBar?) {
        coord.s()
        try scrollBar := effCont.FindElement({Type:50014, Name:"UI_ScrollBar"})
        catch {
            errorLog(Error("Failed to find the Effect Controls scrollbar", -1))
            notifyExt.showIfNotExist("premEffContScrollbarFind",, 'Failed to find the Effect Controls scrollbar',,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }
        if !scrollBar.Children.length ;// no vertical scroll bar
            return null
        trackTop    := scrollBar.location.y
        trackHeight := scrollBar.location.h
        thumb       := scrollBar.Children[1]
        thumbMidY   := thumb.location.y + (thumb.location.h / 2)

        percent := Round(((thumbMidY - trackTop) / trackHeight)*100)

        return {value: scrollBar.value, uiaObj: scrollBar, percent: percent}
    }

    /**
     * This function will warp to and press any value in premiere to manually input a number
     * @param {String} control is which control you wish to adjust. This parameter is CASE SENSETIVE!!. Valids options;
     * `"Position", "Scale", "Scale Width", "Rotation", "Anchor Point", "Anti-flicker Filter", "Crop Left", "Crop Top", "Crop Right", "Crop Bottom", "Opacity"`
     * @param {Integer | false} secondText whether you wish to adjust the first text box, or the second. Must be set to `false` for controls that only have one text input
     */
    static manInput(control, secondText := false)
    {
        getHotkeys(&first, &waitHotkey)
        coord.s()
        MouseGetPos(&xpos, &ypos)
        block.On()
        if !effCtrlNN := premUIA_Values.getLivePanel("effectControls",, &premUIA) {
            block.Off()
            return
        }
        selected := this.isClipSelected()
        if !selected || selected == null {
            block.Off()
            errorLog(Error("No clips are selected", -1),, 1)
            keys.allWait()
            return
        }
        if !this.__setEffContScrollbar(effCtrlNN, 0) {
            block.Off()
            keys.allWait()
            return
        }
        this.__focusTimeline(premUIA)

        paramObj := this.__determineEffCtrlObj(effCtrlNN, control, secondText)
        if !IsSet(paramObj) || paramObj = false {
            block.Off()
            return
        }

        MouseMove(paramObj.text.location.x, paramObj.text.location.y)
        keywait(waitHotkey)
        SendInput("{Click}")
        ToolTip("manInput() is waiting for the NumpadEnter key to be pressed. Will wait 8s")
        KeyWait("NumpadEnter", "D T8") ;waits until the final hotkey is pressed before continuing
        ToolTip("")
        SendInput("{Enter}")
        MouseMove(xpos, ypos)
        SendInput("{MButton}")
        block.Off()
    }

    /**
     * This function is to increase/decrease gain within premiere pro. This function will check to ensure the timeline is in focus and a clip is selected
     * @param {Number} amount is the value you want the gain to adjust (eg. -2, 6, etc)
     * @param {null | boolean} [opt=adjust] which radio control you wish to use to adjust the audio. Valid options are; `set`, `adjust`, `maxPeak`, `allPeak`
     */
    static gain(amount, opt := "adjust")
    {
        if !IsNumber(amount) {
            ;// throw
            errorLog(TypeError("Invalid parameter type in Parameter #1", -1, amount),,, 1)
        }
        allowedOpt := ["set", "adjust", "maxPeak", "allPeak"]
        if !allowedOpt.IndexOf(opt) {
            ;// throw
            errorLog(TypeError("Invalid parameter value in Parameter #2", -1, opt),,, 1)
        }
        keys.allWait()
        Critical
        gainTitle := this.windowLocale_AudioGain
        if !check := winget.Title()
            return null
        blocker := block_ext()
        blocker.On(false)
        coord.s()

        /**
         * uses UIA to set the desired value to the desired option
         */
        __setGainValUIA(amount, opt, gainTitle) {
            gainTitle := this.windowLocale_AudioGain
            radios := Mip(
                "set",     premDict.loc("$$$/Premiere/DLG/ClipGainDialog/kResDLGSetGainRadioLabel", "zdictionary_PPRO_{locale}.dat", "Set Gain to:"),
                "adjust",  premDict.loc("$$$/Premiere/DLG/ClipGainDialog/kResDLGAdjustGainRadioLabel", "zdictionary_PPRO_{locale}.dat", "Adjust Gain by:"),
                "maxPeak", premDict.loc("$$$/Premiere/DLG/ClipGainDialog/kResDLGNormalizeMaxPeakRadioLabel", "zdictionary_PPRO_{locale}.dat", "Normalize Max Peak to:"),
                "allPeak", premDict.loc("$$$/Premiere/DLG/ClipGainDialog/kResDLGNormalizeAllPeaksRadioLabel", "zdictionary_PPRO_{locale}.dat", "Normalize All Peaks to:"))

            edits := Mip("set", "setGainHotNumber", "adjust", "adjustGainHotNumber", "maxPeak", "normalizeMaxHotNumber", "allPeak", "normalizeAllHotNumber")
            if !WinWait(gainTitle,, 5) {
                errorLog(TargetError("Failed to wait for the gain window", -1))
                return false
            }
            try gainWin := UIA.ElementFromHandle(gainTitle A_Space this.winTitle,, false)
            catch {
                errorLog(TargetError("Failed to create UIA handle for gain window", -1))
                return false
            }
            try {
                findRadio := gainWin.WaitElement({Type:50013, Name: radios[opt]}, 1500)
                if !findRadio.IsSelected
                    findRadio.Invoke()
                findEdit := gainWin.FindElement({Type:50004, Name: edits[opt]})
                findEdit.select()
                findText := gainWin.FindElement({Type:50004, Name:"OS_EditText"})
                findVal := findText.FindElement({Type:50004, Name: edits[opt]})
                findVal.value := amount
                gainWin.FindElement({Type:50000, Name:this.buttLocale_OK}).Invoke()
            } catch {
                errorLog(MethodError("Failed to set gain using UIA", -1))
                return false
            }
            return true
        }

        if check = gainTitle {
            __setGainValUIA(amount, opt, gainTitle)
            blocker.Off()
            return null
        }

        if !this.__checkPremRemoteFunc('custom/isSelectedAudio') || !this.__remoteUXP('custom/isSelectedAudio') {
            blocker.Off()
            notifyExt.showIfNotExist("premNoClipSelectedGain",, 'No audio clip was selected, gain cannot be adjusted',,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }
        sleep 100
        this.__focusTimeline()
        sleep 100
        SendInput(KSA.prem.gainAdjust)
        if !WinWait(this.windowLocale_AudioGain,, 3) {
            errorLog(TimeoutError("Waiting for gain window timed out"),, true)
            blocker.Off()
            return false
        }

        __setGainValUIA(amount, opt, gainTitle)
        blocker.Off()
        return true
    }

    /**
     * #### This function requires `PremiereRemote`
     * This function once bound to <kbd>NumpadMult::</kbd>/<kbd>NumpadAdd::</kbd> allows the user to quickly adjust the gain of a selected track by simply pressing <kbd>NumpadSub</kbd>/<kbd>NumpadAdd</kbd> then their desired value followed by <kbd>NumpadEnter</kbd>. Alternatively, if the user presses <kbd>NumpadMult</kbd> after pressing the activation hotkey, the audio `level` will be changed to the desired value instead. This function can be canceled by pressing <kbd>Escape</kbd>.
     * @param {String} [which=A_ThisHotkey] whether the user wishes to add or subtract the desired value. If the user is using either <kbd>NumpadSub</kbd>/<kbd>NumpadAdd</kbd> or <kbd>-</kbd>/<kbd>+</kbd> as the activation hotkey this value can be left blank, otherwise the user should set it as either <kbd>-</kbd>/<kbd>+</kbd>
     * @param {String} [sendOnFail="{" A_ThisHotkey "}"] what the function will send to `SendInput` in the event that the timeline isn't the active panel
     */
    static numpadGain(which := A_ThisHotkey, sendOnFail := "{" A_ThisHotkey "}") {
        which := LTrim(which, "~")
        which := (which = "NumpadSub") ? "-" : ""

        ;// check to see if the user is typing
        if CaretGetPos(&carx, &cary) {
            SendInput(sendOnFail)
            return
        }

        if !this.__setTimelineValues()
            return

        needsTimelineFocus := false
		title := WinGet.Title()
        descernTitle := (title = "") ? true : false
        currTimelineStatus := this.timelineFocusStatus()
        if currTimelineStatus == null
            return
        gainTitle := this.windowLocale_AudioGain

        ;// because getting the UIA element of the active window is slow, we need to start an initial inputhook here for the sole purpose
        ;// of check whether * is pressed, otherwise it may end up missed while waiting
        ;// this does however mean we nean to manually stop this input hook or the user may lose control
        star_ih := InputHook()
        star_ih.Start()
        ih := InputHook("L5 T4", "{NumpadEnter}{Esc}")
        ih.Start()

        checkSelected := this.isClipSelected()
        if checkSelected == null {
            ih.Stop(), star_ih.Stop()
            return
        }
        if !premUIA := premUIA_Values.initialise() {
            ih.Stop(), star_ih.Stop()
            errorLog(TargetError('Creating UIA element failed'))
            return
        }

        ;// logic to determine whether to send the fail hotkey and alert the user, or continue as expected
		if (descernTitle || currTimelineStatus != 1) && title != gainTitle {
            textStatus := this.isToolSelected("textTool", premUIA)
            if textStatus == null {
                ih.Stop(), star_ih.Stop()
                return
            }

            switch {
                case (!descernTitle && currTimelineStatus != 1) && (textStatus = false):
                    if !premUIA_Values.__isUiaElementActive('effectControls', premUIA) {
                        ih.Stop(), star_ih.Stop()
                        SendInput(sendOnFail star_ih.Input)
                        tool.Cust("If you are attempting to adjust audio;`nThe timeline is not currently in focus", 2000)
                        return
                    }
                    needsTimelineFocus := true
                case (!descernTitle && currTimelineStatus != 1) && (textStatus = true) && premUIA_Values.__isUiaElementActive('programMonitor', premUIA):
                    ih.Stop(), star_ih.Stop()
                    SendInput(sendOnFail star_ih.Input)
                    return
                case (currTimelineStatus != true): needsTimelineFocus := true
                default:
                    ih.Stop(), star_ih.Stop()
                    SendInput(sendOnFail star_ih.Input)
                    return
            }
		} else if !checkSelected && title != gainTitle {
            ih.Stop(), star_ih.Stop()
            errorLog(TargetError("No clip selected. Cancelling"),, {time: 2000})
            return
        }

        ih.Wait()
        star_ih.Stop()

        switch {
            case ih.EndReason = "Timeout":
                tool.Cust(A_ThisFunc "() timed out. Further number inputs may result in`nmoving clips instead of adjusting audio", 5.0)
                errorLog(Error('Function timed out'))
                return
            case ih.EndKey = "Escape": return
        }
        starCheck := star_ih.Input
        sendGain  := ih.Input
        sendAsLevel := false
        if star := ((InStr(sendGain, "*") || InStr(starCheck, "*")) ? true : false) || mult := InStr(sendGain, "NumpadMult") {
            sendGain := (star != false) ? StrReplace(sendGain, "*", "") : StrReplace(sendGain, "NumpadMult", "")
            sendAsLevel := true
        }

        orig := sendGain
        ;// removes anything that isn't a digit or `+`/`-`
        sendGain := RegExReplace(sendGain, "[^\d.]")
        if !IsNumber(sendGain) {
            ;// if the user times out, or the regex fails, we want to halt here or you'll end up with a `nan` keyframe in prem
            tool.Cust("A number could not be interpreted from the input keys. Please try again", 2.0)
            errorLog(ValueError('A number could not be interpreted from the input keys', -1, sendGain), "Original: " orig " || Regex: " sendGain " || starCheck: " starCheck)
            return
        }

        ;// otherwise we proceed
        block.On()
        if needsTimelineFocus = true
            this.__focusTimeline()
        chkRemote := this.__checkPremRemoteDir("custom/changeAllAudioLevels")
        if !sendAsLevel || !chkRemote {
            this.gain(which sendGain)
            block.Off()
            return
        }
        else {
            if title = gainTitle {
                errorLog(MethodError("Levels cannot be adjusted while the gain window is open", -1))
                notifyExt.showIfNotExist("premLevelsGain", 'Levels cannot be adjusted while the gain window is open.', 'C:\Windows\System32\imageres.dll|icon80', 'Speech Misrecognition', , 'dur=5 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red')
                block.Off()
                return
            }
            levels := this.__remoteUXP("custom/changeAllAudioLevels",, "levelInDb=" String(which sendGain))
            if levels != true && levels != "true" {
                errorLog(MethodError("Unexpected response", -1), "sent value: " String(which sendGain) " Response: " levels " - Type: " Type(levels))
                notifyExt.showIfNotExist("premLevelKeyframe", 'prem.numpadGain()', 'Setting ``level`` keyframe may have encountered an issue.', 'C:\Windows\System32\imageres.dll|icon80', 'Speech Misrecognition', , 'dur=5 show=Fade@250 hide=Fade@250 maxW=400 bdr=Red')
                block.Off()
                return
            }
        }
    }

    /**
     * This function will determine if the timeline is already focused or not. If it isn't, it will focus it.
     * @param {ComObj} [UIAobj=unset] paramater to pass in an already set prem UIA object. If not set `initialise()` will be called
     * @returns {true | null}
     */
	static __focusTimeline(uiaObj?) {
        __uiaMethod(uiaObj?) {
            try {
                if !t := premUIA_Values.getLivePanel('timelineWindow', uiaObj?)
                    return false
                timelineUIA := t[1]
                switch {
                    case (VerCompare(this.currentSetVer, "27.1") >= 0):
                        horizontalZoom := timelineUIA.FindElement({Name:"Timeline.HorizontalZoomBar", Type: 50025}, 2, -1)
                        UIButt := horizontalZoom.FindElement({Name:"Timeline.HorizontalZoomBar.Begin", Type: 50000})
                        UIButt.Invoke()
                        return true
                    case (VerCompare(this.currentSetVer, "27.1") < 0):
                        lastEntry   := timelineUIA.FindElement({Name:"UI_InteractiveControlView", Type: 50025}, 2, -1)
                        UIButt := lastEntry.FindElement({Name:"UI_Button", Type: 50000})
                        UIButt.Invoke()
                        return true
                }
            }
            return false
        }
        if __uiaMethod(uiaObj?)
            return true
        focusStatus := this.timelineFocusStatus()
        if focusStatus == null
            return null
		if focusStatus !== false
            return true
        sleep 1
        SendEvent(KSA.prem.timelineWindow)
        sleep 25
        return true
	}

    /** helper function for `mouseDrag()` to help avoid rapid activations from holding down `LButton` */
    static __lbRelease(owner) {
        if this.mouseDrag__lbOwner = owner {
            this.mouseDrag__lbOwner := 0
            SendInput("{LButton Up}")
        }
    }

    /**
     * Press a button *(ideally a mouse button)*, this function then changes to the "hand tool" and clicks so you can drag and easily move along the timeline. This function will then make an attempt at returning the selected tool back to the original selection; if that fails it will fall back to whatever is passed into the `toolorig` parameter.
     *
     * This function will timeout after 10s by default as a preventative measure for stuck keys
     *
     * If Premiere is hung/busy (ie. loading a large sequence) this function will not send anything into it. If Premiere becomes busy *during* the drag, the function waits for it to catch up before restoring the original tool.
     * @param {String} tool is the hotkey you want the script to input to swap TO (ie, hand tool, zoom tool, etc). (consider using KSA values)
     * @param {String} toolorig is the hotkey you want the script to input to bring you back to if the function fails to select it automatically.
     * @param {Integer} [timeout=10] the number of `seconds` you want the function to wait before intentionally timing out. Defaults to `10`
     * @param {String} [dragWait=KSA.windows.DragKeywait] The hotkey this function will wait for release before finalising logic. Defaults to the `KSA` value `DragKeyWait`. It is not recommended to simply use `A_ThisHotkey` as quick actions can trip up ahk causing that value to get poisoned
    */
    static mousedrag(premtool, toolorig, timeout := 10, dragWait := ksa.windows.DragKeywait) {
        if GetKeyState("RButton", "P") ;this check is to allow some code in `Premiere_RightClick.ahk` to work
            return

        ;// if premiere is hung or busy (ie. loading a large sequence) don't send anything into it.
        ;// a short stall (ie. right after zooming the timeline) is normal though, so we wait a moment
        ;// for it to catch up instead of bailing - but only while the activation key is still held.
        ;// this happens before `rdisable` starts so there's nothing to clean up
        prHwnd := WinExist(this.winTitle)
        if !WinGet.waitUntilResponsive(prHwnd, 2000, dragWait)
            return

        SetTimer(rdisable, -1)
        rdisable() {
            if GetKeyState("RButton", "P") ;this check is to allow some code in `Premiere_RightClick.ahk` to work
                return
            SetTimer(rdisable, -50)
        }
        myGen := ++this.mouseDrag__gen
        sessionDone := false
        ;// a previous activation may still be holding LButton under a buried thread: let go before we start
        if this.mouseDrag__lbOwner
            this.__lbRelease(this.mouseDrag__lbOwner)

        if this.__OSwindow() && WinActive(this.winTitle) {
            if !this.__closeOSWindow() {
                SendInput("{Escape}")
                this.__focusTimeline()
                return
            }
        }
        coord.s()
        if !coordObj := obj.MousePos() {
            SetTimer(rdisable, 0)
            return
        }
        ;// from here down to the begining of again() is checking for the width of your timeline and then ensuring this function doesn't fire if your mouse position is beyond that, this is to stop the function from firing while you're hoving over other elements of premiere causing you to drag them across your screen
        if !this.__setTimelineValues() {
            SetTimer(rdisable, 0)
            return
        }

        ;// this below line of code ensures that the function does not fire if the mouse is outside the bounds of the timeline. This code should work regardless of where you have the timeline (if you make you're timeline comically small you may encounter issues)
        if !this.__checkCoords(coordObj) {
            SetTimer(rdisable, 0)
            return
        }

        if !premUIA := premUIA_Values.initialise() {
            SetTimer(rdisable, 0)
            return
        }
        this.__focusTimeline(premUIA)
        origTool := this.getSelectedTool(premUIA)

        ;// the UIA work above can block while premiere is busy, so check again before committing to anything
        if !WinGet.waitUntilResponsive(prHwnd, 1000, dragWait) {
            SetTimer(rdisable, 0)
            return
        }

        attempts := 0
        retry := again.Bind(timeout)
        ;// this second run is intentional. premiere often ignores the hand tool for a moment after a
        ;// scroll-zoom, so if the key is still held 400ms later we run the whole thing again
        SetTimer(retry, -400)
        again(timeout)
        again(timeout) {
            attempts++
            ;// we check for the defined value `dragWait` (`ksa.windows.DragKeywait` by default) here because LAlt in premiere is used to zoom in/out and sometimes if you're pressing buttons too fast you can end up pressing both at the same time
            isKey := false
            i := 0
            hot := getHotkeysArr()
            for _, v in hot {
                if GetKeyname(hot[(hot.Length+1)-A_Index]) = dragWait {
                    isKey := true
                    i := _
                    break
                }
            }
            if !isKey || (i != 0 && !GetKeyState(activationKey := GetKeyName(hot[i]), "P")) {
                sessionDone := true
                SetTimer(rdisable, 0)
                if WinGet.waitUntilResponsive(prHwnd, 500)
                    this.__focusTimeline()
                __finish()
                return
            }

            ;// give a briefly busy premiere a moment to answer before we skip this attempt.
            ;// the first attempt retries once via the 400ms timer; if the retry also fails we clean up and give up
            focusStatus := WinGet.waitUntilResponsive(prHwnd, 1000, dragWait) ? this.timelineFocusStatus() : false
            if !focusStatus {
                if attempts >= 2
                    SetTimer(rdisable, 0)
                return
            }

            __finish()

            __finish() {
                ;// this is meant to be able to run twice (direct call + the 400ms retry).
                ;// the retry re-sends the tool swap + click if the first one didn't take.
                ;// if the key was already released the second run does nothing (toolChanged stays false)

                ;// bc we're in a timer here, it's possible for another hotkey to start before this timer begins
                ;// this check here avoids that scenario causing issues
                activationKey := IsSet(activationKey) ? activationKey : ((i != 0) ? GetKeyName(hot[i]) : dragWait)
                toolChanged := false
                downSent    := false
                wasBusy     := false

                if (myGen != this.mouseDrag__gen) || sessionDone
                    return

                released := false
                watch := 0
                try {
                    if GetKeyState(activationKey, "P") {
                        if WinGet.waitUntilResponsive(prHwnd, 2000, activationKey) {
                            Critical "On"
                            if (myGen = this.mouseDrag__gen) && !sessionDone && GetKeyState(activationKey, "P") {
                                SendInput(premtool "{LButton Down}")
                                this.mouseDrag__lbOwner := myGen
                                toolChanged := true
                                downSent    := true

                                ;// independent release: a timer still fires when this thread is buried under a newer hotkey thread
                                watch := watchKey
                                SetTimer(watch, 5)
                            }
                            Critical "Off"

                            if downSent {
                                start := A_TickCount
                                while !released && !KeyWait(activationKey, "T0.03") && (A_TickCount - start) < (timeout * 1000) {
                                    if WinGet.isBusy(prHwnd, 50)
                                        wasBusy := true
                                }
                            }
                        }
                    }
                } finally {
                    Critical "Off"
                    if watch
                        SetTimer(watch, 0)
                    if downSent
                        this.__lbRelease(myGen)
                    sessionDone := true
                }

                watchKey() {
                    if myGen != this.mouseDrag__gen { ; a newer activation took over and already released for us
                        SetTimer(watchKey, 0)
                        return
                    }
                    if !GetKeyState(activationKey, "P") {
                        released := true
                        SetTimer(watchKey, 0)
                        this.__lbRelease(myGen)
                    }
                }

                try {
                    ;// if we never changed the tool there is nothing to restore (and nothing to send into premiere)
                    if toolChanged && origTool != premUIA_Values.toolsLocale["Hand Tool"] {
                        ;// premiere was busy at some point: let it chew through the queued tool swap/click/release
                        ;// *before* we ask for the original tool back, otherwise the restore can land first
                        ;// and then get overridden by the late hand tool keypress, leaving you stuck on it
                        if wasBusy {
                            WinGet.waitUntilResponsive(prHwnd, 15000)
                            Sleep 50
                        }
                        try this.selectTool(origTool, "hotkey", true)
                        catch {
                            SendInput(toolorig)
                        }

                        ;// only bother verifying after a stall
                        if wasBusy {
                            Sleep 100
                            try {
                                if this.getSelectedTool(premUIA) != origTool {
                                    try this.selectTool(origTool, "hotkey", true)
                                    catch {
                                        SendInput(toolorig)
                                    }
                                }
                            }
                        }
                    }
                } finally {
                    SetTimer(rdisable, 0)
                }
            }
        }
    }

    /**
     * This function will check for the blue outline around the timeline (using stored values within the class) that a focused window in premiere will ususally have.
     * @returns {null | boolean} `null` indicates that the timeline coordinates could not be determined.
     */
    static timelineFocusStatus() {
        if !this.__setTimelineValues()
            return null
        origcoord := A_CoordModePixel, returnCoord() => A_CoordModePixel := origcoord
        coord.s()
        checkTimeline := this.__getPixel(this.timelineRawX-1, this.timelineRawY+10)
        if checkTimeline = this.focusColour {
            returnCoord()
            return true
        }
        returnCoord()
        return false
    }

    /**
     * ### Note: This function will evaluate the premiere timeline coordinates based off the `screen` coordmode. This cannot be changed.
     * A function to retrieve the coordinates of the Premiere timeline. These coordinates are then stored within the `Prem {` class.
     * @param {Boolean} [tools=true] whether you wish to have a Notify GUI appear informing the user about timeline values. Defaults to `true`
     * @param {Boolean} [override=false] determines whether the script will update `Core Functionality.ahk` values, or if it will simply pull from them if they exist already. Defaults to `false`
     * @returns {Boolean} `true/false`
     */
    static getTimeline(tools := true, override := false) {
        coord.s()
        Critical("On")
        ;// this block is called if the function originates from a script that isn't `Core Functionality.ahk`
        if A_ScriptName != "Core Functionality.ahk" && override = false {
            try {
                vars := ["timelineRawX", "timelineRawY", "timelineXValue", "timelineYValue", "timelineXControl", "timelineYControl", "timelineVals"]
                premObj_vals := CLSID_Objs.loadProp("prem", vars)
                if premObj_vals["timelineVals"] = true {
                    coord.s()
                    for v in vars {
                        this.%v% := premObj_vals[v]
                    }
                    this.timelineVals := true
                    return true
                }
            } catch {
                notifyExt.showIfNotExist("failedCSLIDobj",, "Failed to interact with ComObj, it may not be initialised yet.`nTry again soon.",,,, 'POS=BR BC=C72424 show=Fade@250 hide=Fade@250')
                errorLog(MethodError("Failed to interact with ComObj, it may not be initialised yet.", -1))
                Critical("Off")
                keys.allWait()
                return false
            }
        }

        if !timelineNN := premUIA_Values.getLivePanel("timelineWindow",, &premUIA) {
            errorLog(MethodError("Failed to initialise premUIA. Aborting...", -1))
            Critical("Off")
            keys.allWait()
            return false
        }

        if !middleIndex := this.__retrieveAudLayerIndex(premUIA) {
            errorLog(MethodError("Failed to determine middle index object. Aborting...", -1))
            Critical("Off")
            keys.allWait()
            return false
        }
        r_scrollBarPosY := __determineTopLimit()
        r_scrollBarPosX := middleIndex.children[middleIndex.indicies[1]].location.x+3
        b_scrollBarPos  := middleIndex.children[middleIndex.bottomIndex+1].location.y

        __determineTopLimit() {
            ;this.layerDivider
            startSearch := timelineNN.FindElement({Type: 50000},, 1)
            if !this.setShinsIMG() {
                errorLog(ValueError("ShinsImgClass could not be set", -1))
                return null
            }
            x := startSearch.location.x
            y1 := startSearch.location.y+startSearch.location.h
            r := this.__getPixelRegion(this.layerDivider, x, y1, x, y1+startSearch.location.h,,, &retX, &retY)
            if !r.found {
                errorLog(TargetError("Could not determine pixel region", -1))
                return null
            }
            return retY+1
        }
        ;// determine left edge
        __determineLeftColumn(middleIndex?) {
            allLayers := this.__getAllLayerButtonPos(, middleIndex?)
            xVals := []
            yVal := 0
            for _, buttonsMap in allLayers["vid"][1] {
                if !buttonsMap.HasProp("x") || !buttonsMap.HasProp("y")
                    continue
                xVals.Push(allLayers["vid"][1][_].x)
                yVal := allLayers["vid"][1][_].y
            }
            if !this.setShinsIMG() {
                errorLog(ValueError("ShinsImgClass could not be set", -1))
                return null
            }
            r := this.__getPixelRegion(this.layerDivider, Max(xVals*), yVal, this.timelineXValue, yVal,,, &retX, &retY)
            if !r.found {
                errorLog(TargetError("Could not determine pixel region", -1))
                return null
            }
            return retX + 1
        }

        if A_ScriptName != "Core Functionality.ahk" {
            try {
                ;// we're setting the Core Functionality object (and this object) with the timeline coords - this will allow other scripts to retrieve them without needing to set them again
                activeObj := CLSID_Objs.load("prem")
                coord.s()
                activeObj.timelineRawX     := this.timelineRawX     := timelineNN.location.x
                activeObj.timelineRawY     := this.timelineRawY     := timelineNN.location.y
                activeObj.timelineXValue   := this.timelineXValue   := r_scrollBarPosX                      ;accounting for the scroll bars on the right side of the timeline
                lColumn := __determineLeftColumn(middleIndex)
                if lColumn = null || r_scrollBarPosY = null
                    throw
                activeObj.timelineXControl := this.timelineXControl := lColumn                              ;accounting for the column to the left of the timeline
                activeObj.timelineYValue   := this.timelineYValue   := r_scrollBarPosY                      ;accounting for the area at the top of the timeline that you can drag to move the playhead
                activeObj.timelineYControl := this.timelineYControl := b_scrollBarPos                       ;accounting for the scroll bars at the bottom of the timeline
                activeObj.timelineVals     := this.timelineVals     := true
                activeObj := ""
                Critical("Off")
            } catch as e {
                activeObj := ""
                Critical("Off")
                notifyExt.showIfNotExist("failedCSLIDobj",, "Failed to interact with ComObj, it may not be initialised yet.`nTry again soon.",,,, 'POS=BR BC=C72424 show=Fade@250 hide=Fade@250')
                errorLog(e)
                keys.allWait()
                return false
            }
        }
        if tools = true {
            notifyExt.showIfNotExist("premTimelineCoords",, "Timeline Coordinates successfully determined.", 'C:\Windows\System32\imageres.dll|icon61',,, 'POS=BR DUR=3 MALI=CENTER BC=0x1F1F1F bdr=0x5959FF show=Fade@250 hide=Fade@250')
        }
        return true
    }

    /** resets internal values for the timeline */
    static __resetTimelineVals() {
        this.timelineVals := false, this.timelineRawX := 0, this.timelineRawY := 0, this.timelineXValue := 0, this.timelineYValue := 0, this.timelineXControl := 0, this.timelineYControl := 0
    }

    /**
     * This function will attempt to select the desired tool using UIA. Some tools may not be available with certain methods depending on Premiere version.
     * @param {String} [tool=selectionTool] the name of the tool. Must correspond to a tool set within `Premiere_UIA.ahk` (or the tool name as reported by UIA as long as `uiaOrPrem` is set to `"prem"`) or the function will throw.
     * @param {String} [selectMethod="uia"] determines the method for reselecting the tool.
     * ```
     * "uia"    ; will attempt to use `UIA` to select the correct tool. Will expect `tool` to be a `premUIA_Values` formatted string; ie. `selectionTool` and NOT `Selection Tool`
     * "prem"   ; will attempt to use `UIA` to select the correct tool. Will expect `tool` to be a `Premiere` formatted string; ie. `Selection Tool` and NOT `selectionTool`
     * "hotkey" ; will attempt to send the `KSA` hotkey linked to `tool` param. If fails, will fall back to `"prem"` selectMethod. As a result `tool` is expected to be a `Premiere` formatted string; ie. `Selection Tool` and NOT `selectionTool`.
     * ```
     * @param {Boolean} [focusTimeline=false] determines whether the function will attempt to focus the timeline after the desired tool has been selected. This will do nothing if `tool` is `hotkey` and it succeeds.
     * @returns {Boolean | null}
     */
    static selectTool(tool := "selectionTool", selectMethod := "uia", focusTimeline := false) {
        if selectMethod != "uia"
            tool := premUIA_Values.englishTool(tool) ; local UIA name -> English; English input passes through unchanged

        if selectMethod = "hotkey" {
            try {
                hot := premUIA_Values.toolsMap[tool].ksa
                SendInput(ksa.prem.%hot%)
                return true
            } catch {
                selectMethod := "prem"
            }
        }
        if !premUIA := premUIA_Values.initialise()
            return false
        if selectMethod = "prem"
            tool := premUIA_Values.toolsMap.Has(tool) ? premUIA_Values.toolsMap[tool].uia : tool
        if !el := premUIA_Values.getLiveTool(tool, premUIA)
            return false
        try isSelected := (el.value = "Selected")
        catch
            return false
        if !isSelected {
            try el.Invoke()
            catch
                return false
        }
        if focusTimeline = true
            this.__focusTimeline(premUIA)
        return true
    }

    /**
     * Determines whether a given premiere tool is currently selected (using a UIA element)
     * @param {String} [tool] the name of the tool you wish to check. Tool names are listed below
     * @param {ComObj} [UIAobj=unset] paramater to pass in an already set prem UIA object. If not set `initialise()` will be called
     * @returns {null | Boolean} returns `null` when; Premiere window cannot be determined, Premiere window is not active, or UIA object is unable to be set, else returns `true`/`false`
     * ```
     * "selectionTool", "Selection Tool",
     * "trackForward", ["Track Select Forward Tool", "Track Select Backward Tool"],
     * "rippleEditTool", ["Ripple Edit Tool", "Rolling Edit Tool", "Rate Stretch Tool", "Remix Tool"],
     * "razorTool", "Razor Tool",
     * "slipTool", ["Slip Tool", "Slide Tool"],
     * "penTool", "Pen Tool",
     * "rectangleTool", ["Rectangle Tool", "Ellipse Tool", "Polygon Tool"],
     * "handTool", ["Hand Tool", "Zoom Tool"],
     * "textTool", ["Type Tool", "Vertical Type Tool"],
     * "genAITool", ["Generative Media Tool", "Generative Extend Tool"]
     * ```
     */
    static isToolSelected(tool, UIAobj?) {
        tool := premUIA_Values.toolsMap.Has(tool) ? premUIA_Values.toolsMap[tool].uia : tool ;// "Type Tool" -> "textTool"; keys pass through
        try n := WinGet.PremName()
        if !WinActive(this.winTitle) && !WinActive(this.class) && (IsSet(n) && isObjHasProp(n, 'wintitle', false) && n.wintitle != "") {
            return null
        }
        if !el := premUIA_Values.getLiveTool(tool, UIAobj?)
            return null
        try return (el.value = "Selected")
        return null
    }

    /**
     * Uses UIA to return the currently selected tool. This function may fail for some tools as Premiere doesn't distinguish between a few of them.
     * @param {ComObj} [UIAobj=unset] paramater to pass in an already set prem UIA object. If not set `initialise()` will be called
     * @param {Boolean} [returnAsPremVal] determines whether to return the Premiere formatted string in the user's locale (e.g. Selection Tool on en_US) or the `premUIA_Values` formatted string (ie. `selectionTool`)
     * @returns {null | false | string} returns `null` when; Premiere window cannot be determined, Premiere window is not active, or UIA object is unable to be set, else returns `false` or the selected tool in the user's locale (e.g. Selection Tool on en_US)
     */
    static getSelectedTool(UIAobj?, returnAsPremVal := true) {
        try n := WinGet.PremName()
        if !WinActive(this.winTitle) && !WinActive(this.class) && (IsSet(n) && isObjHasProp(n, 'wintitle', false) && n.wintitle != "") {
            return null
        }
        if !toolBar := premUIA_Values.getLivePanel("toolsWindow", UIAobj?)
            return null
        try {
            tools := toolBar.FindAll({Type: 50000}, 2)
            for tool in tools {
                if tool.value = "Selected" {
                    removeHotkey := RegExReplace(tool.name, "\s\([^)]*\)$")
                    english := premUIA_Values.englishTool(removeHotkey)   ; still needed for the toolsMap lookup below
                    if returnAsPremVal = true
                        return removeHotkey                               ; user's locale, e.g. "Auswahlwerkzeug"
                    if premUIA_Values.toolsMap.Has(english)
                        return premUIA_Values.toolsMap[english].uia
                    errorLog(MethodError("Selected tool isn't in premUIA_Values.toolsMap: " english " (UIA name: " removeHotkey ")", -1))
                    return false
                }
            }
        } catch {
            errorLog(MethodError("Failed to iterate on tool bar", -1))
            return false
        }
        return false
    }

    /**
     * Trying to zoom in on the preview window can be really annoying when the hotkey only works while the window is focused
     * This function will ensure it happens regardless
     * @param {String} command the hotkey to send to premiere to zoom however you wish
     * @param {Boolean} [zoomToFit=true] determine whether the hotkey you're trying to send is the `zoom to fit` hotkey. This hotkey was made a global hotkey in premiere versions >=25.2 so this function has code to end logic early if the user's prem ver is higher than that
    */
    static zoomPreviewWindow(command, zoomToFit := false) {
        __sendOrig() {
            if A_ThisHotkey != "" {
                hot := SubStr(A_ThisHotkey, 1, 1) = "$" ? SubStr(A_ThisHotkey, 2) : A_ThisHotkey
                SendInput(hot)
            }
        }
        title := WinGet.PremName()
        if WinGet.Title() != title.winTitle || CaretGetPos(&carx, &carY) {
            __sendOrig()
            return
        }

        hot := (SubStr(command, 1, 1) = "$" && StrLen(command) > 1) ? SubStr(command, 2) : command

        ;// with prem 25.2 zoom to fit can be set as a global hotkey
        if zoomToFit = true && VerCompare(ptf.premSETver, "v25.2") >= 0 {
            SendInput(command)
            return
        }
        if !toolsNN := premUIA_Values.getLivePanel("toolsWindow",, &premUIA)
            return
        projActive := premUIA_Values.__isUiaElementActive("projectsWindow", premUIA)
        textStatus := this.isToolSelected("textTool", premUIA)
        if !toolsNN || projActive == null || textStatus == null || (projActive = true) || textStatus {
            __sendOrig()
            return
        }
        ;// we first need to focus a window that won't cycle through anything if you activate it multiple times
        ;// if you don't, activating the program monitor while it's already activated will cycle timeline sequences
        delaySI(50, KSA.prem.effectControls, KSA.prem.programMonitor, command)
    }

    /**
     * Quickly and easily move any number of frames in the desired direction.
     * @param {String} direction the direction you wish to move
     * @param {Integer} frames the amount of frames you wish to move in that direction
     * @param {String} windowHotkey the hotkey you wish to send to premiere to focus your window of choice. Defaults to the `Effect Controls` window
     */
    static moveKeyframes(direction, frames, windowHotkey := KSA.prem.effectControls) {
        if direction != "left" && direction != "right" {
            ;// throw
            errorLog(ValueError("Value is not a valid direction", direction, -1),,, 1)
        }
        delaySI(50, windowHotkey, windowHotkey)
        SendInput(Format("`{{1} {2}`}", direction, frames))
    }

    /**
     * A function to simply open an asset folder
     * @param {String} dir the path to the directory you wish to open
     */
    static openEditingDir(dir) {
        dirObj := obj.SplitPath(dir)
        if WinExist(dirObj.name) {
            WinActivate(dirObj.name)
            return
        }
        Run(dir)
        if !WinWaitActive(dirObj.name,, 3) {
            if WinExist(dirObj.name)
                WinActivate(dirObj.name)
        }
    }

    /**
     * This function returns whether the classes internal timeline values have been set
     * @returns {Boolean}
     */
    static __checkTimelineValues() {
        timelineValsArr := ["timelineVals", "timelineRawX", "timelineRawY", "timelineXValue", "timelineYValue", "timelineXControl", "timelineYControl", "focusColour"]
        try premObj_timelineVals := CLSID_Objs.loadProp("prem", timelineValsArr)
        catch {
            errorLog(MethodError("Checking timeline values failed to connect to Premiere comobj"))
            return false
        }
        if (this.timelineVals = false || premObj_timelineVals["timelineVals"] = false)
            return false
        try {
            for i, v in timelineValsArr {
                if v = "timelineVals"
                    continue
                if this.%v% != premObj_timelineVals[v]
                    this.%v% := premObj_timelineVals[v]
            }
        } catch as e {
            errorLog(e)
            return false
        }
        return true
    }

    /**
     * This function waits for the timeline to be in focus
     * @param {Integer} timout how many `seconds` you want to wait before this function times out
     * @returns {null | Boolean} if timeline values cannot be set, returns `null`. else returns bool
     */
    static __waitForTimeline(timeout := 5) {
        if !this.__setTimelineValues()
            return null
        loop timeout {
            focusStatus := this.timelineFocusStatus()
            if focusStatus == null
                return false
            if !focusStatus {
                this.__focusTimeline()
                sleep 1000
                continue
            }
            return true
        }
        return false
    }

    /**
     * Checks to see if the timeline values within `prem {` have been set. If not, this function will attempt to retrieve them.
     * @param {Boolean} tools whether you wish to have tooltips appear informing the user about timeline values
     * @returns {Boolean} if the timeline cannot be determined, returns `false`. Else returns `true`
     */
	static __setTimelineValues(tools := true) {
		if !this.__checkTimelineValues() {
			if !this.getTimeline(tools)
				return false
		}
		return true
	}

    /**
     * This function checks if the mouse is outside the bounds of the timeline.
     * This code should work regardless of where you have the timeline (unless you make your timeline comically small, then you may encounter issues)
     * @returns {Boolean} if the cursor is **not** within the timeline (or timeline coords haven't been set), returns `false`. Else returns `true`
     */
	static __checkCoords(coordObj) {
        if !this.__setTimelineValues(false) {
            return false
        }
        coord.s()
		if ((coordObj.x > this.timelineXValue) || (coordObj.x < this.timelineXControl) || (coordObj.y < this.timelineYValue) || (coordObj.y > this.timelineYControl))
			return false
		return true
	}

    /**
     * Returns the name of the panel the cursor is currently within using `UIA`
     * @returns {String | null}
     */
    static cursorWithinPanel() {
        coord.s()
        if !origMouse := obj.MousePos()
            return null

        try el := UIA.ElementFromPoint(origMouse.x, origMouse.y,, false)
        catch
            return null

        depth := 0
        while el && depth++ < 30 {
            name := "", type := 0
            try name := el.Name, type := el.Type
            catch
                break

            if name = "OS_Window" {
                try {
                    if (n := el.Parent.Name) != ""
                        return __cleanName(n)
                }
            }

            ; Cursor is over the container itself (eg tab bar): go DOWN to the child under the cursor
            if name = "WorkspaceFrame" || name = "TabPanelContainer" {
                return __panelFromContainer(el, origMouse)
            }

            ; Only accept named panes; unnamed ones (plugins etc.) keep walking up
            if type = 50033 && name != ""
                return __cleanName(name)

            try el := el.Parent
            catch
                break
        }
        return null


        ; Descends through children containing the point until a named pane / OS_Window is found
        __panelFromContainer(el, pt) {
            loop 10 {
                child := __childAtPoint(el, pt)
                if !child
                    return null
                el := child
                name := "", type := 0
                try name := el.Name, type := el.Type
                catch
                    return null
                if name = "OS_Window" {
                    try return el.Parent.Name
                    return null
                }
                if type = 50033 && name != ""
                    return name
            }
            return null
        }

        __childAtPoint(el, pt) {
            try children := el.Children
            catch
                return 0
            for child in children {
                try {
                    loc := child.Location
                    if pt.x >= loc.x && pt.x < loc.x + loc.w && pt.y >= loc.y && pt.y < loc.y + loc.h
                        return child
                }
            }
            return 0
        }

        __cleanName(name) {
            if SubStr(name, 1, 8) = "Project:"
                return "Project"
            return name
        }
    }

    /**
     * This function handles accelorating scrolling within premiere. It specifically expects the first activation hotkey to be either `alt` or `shift`.
     * This function will attempt to only fire within the timeline.
     *
     * *Due to ahk quirkiness, this function can act incredibly laggy and cause windows to beep if it's not placed in the perfect spot in your script.*
     * @param {Integer} altAmount the amount of accelerated scrolling you want
     * @param {Integer} scrollAmount the amount of accelerated scrolling you want
     */
    static accelScroll(altAmount := 2, scrollAmount := 5) {
        SetStoreCapsLockMode(true)
        if !this.__setTimelineValues()
			return
        if !origMouse := obj.MousePos()
            return
        withinTimeline := this.__checkCoords(origMouse)
        if GetKeyState("SC03A", "P") && withinTimeline = true
            return
        if !withinTimeline
            scrollAmount := 1, altAmount := 1
        getDir := getHotkeys()
        if !getDir
            return
        switch GetKeyName(getdir.first) {
            case "Alt", "LAlt": delaySI(0, SendInput(Format("!{{1} {2}}", getDir.second, altAmount)))
            default:    delaySI(0, SendInput(Format("{{1} {2}}", getDir.second, scrollAmount)))
        }
    }

    /**
     * This function handles hotkeys related to deleting `Previews`. This function will attempt to save the project before doing anything.
     *
     * @param {String} deleteWhich whether to delete `In/Out` or all previews. Must be `inout` or `all`
     */
    static deletePreviews(deleteWhich := "all") {
        if !WinActive(this.exeTitle)
            return
        if deleteWhich != "all" && deleteWhich != "inout" {
            ;// throw
            errorLog(PropertyError("Incorrect Parameter passed to function", -1),,, true)
            return
        }
        title := WinGet.PremName()
        if title.saveCheck != false
            this.save(, 0, 0)
        if !WinActive(this.winTitle)
            switchTo.Premiere()

        locale_delTitle := premDict.loc("$$$/Premiere/Libraries/HSL/ConfirmDeleteVideoPreviewsCaption", "zdictionary_PPRO_{locale}.dat", "Confirm Delete")
        locale_delMenu := (deleteWhich = "all") ? premDict.loc("$$$/Premiere/Menu/MainMenu/Sequence/DeleteRenderFiles", "zdictionary_PPRO_{locale}.dat", "Delete Render Files", true)
                                                : premDict.loc("$$$/Premiere/Menu/MainMenu/Sequence/DeleteInOutRenderFiles", "zdictionary_PPRO_{locale}.dat", "Delete Render Files In to Out")
        try MenuSelect(title.winTitle,, this.menusLocale_Sequence, locale_delMenu)
        catch {
            errorLog(TargetError("Failed to select the Preview menu button", -1))
            return false
        }

        if !WinWait("ahk_class #32770" A_Space prem.exeTitle,, 3) {
            errorLog(TimeoutError("Waiting for window timed out", -1))
            return false
        }
        confirmWindow := UIA.ElementFromHandle("ahk_class #32770" A_Space prem.exeTitle)
        try confTitle := confirmWindow.FindElement({Type: 50020, Name: locale_delTitle})
        catch {
            errorLog(TargetError("Couldn't find the confirmation window", -1))
            return false
        }
        try confirmWindow.FindElement({Type: 50000, Name: this.buttLocale_OK}).Invoke()
    }

    /**
     * This function handles rendering `Previews` between the current `In`/`Out` point. This function uses `MenuSelect`.
     * @returns {Boolean}
    */
    static renderPreviewsInOut() {
        if !WinExist(this.winTitle)
            return false
        this.save(, 0, 0)
        if !WinActive(this.winTitle)
            switchTo.Premiere()
        n := WinGet.PremName()
        try MenuSelect(n.winTitle,, this.menusLocale_Sequence, this.menusLocale_RenderInOut)
        catch {
            return false
        }
        return true
    }

    /**
     * Checks to see if the playhead is within the defined coordinates
     * @param {Integer} [coordObj=unset] an object containing the cursor coordinates you want `__getPixelRegion()` to check. This object should contain: `{x1: , y1: , x2: , y2: }`. The default to search the timeline (assuming values have been set) can be found in the example. If no object is passed, defaults to `{x1: prem.timelineXValue, y1: prem.timelineYControl-3, x2: prem.timelineXControl, y2: prem.timelineYControl-3}`
     * @param {Hexadecimal} [playheadCol=prem.playhead] the colour you wish `__getPixelRegion()` to look for. Defaults to the playhead colour of the current Premiere theme.
     * @returns {Obj/Boolean false} if successful and the playhead is found, returns object `{x: , y: }`. Else returns `false`
     * ```
     * if !origMouse := obj.MousePos()
     *    return
     * searchPlayhead({x1: prem.timelineXValue, y1: origMouse.y, x2: prem.timelineXControl, y2: origMouse.y})
     * ```
     */
    static searchPlayhead(coordObj?, playheadCol := this.playhead) {
        coordObj := (IsSet(coordObj) && coordObj.HasOwnProp("x1") && coordObj.HasOwnProp("x2") && coordObj.HasOwnProp("y1") && coordObj.HasOwnProp("y2")) ? coordObj : {x1: this.timelineXValue, y1: this.timelineYControl-3, x2: this.timelineXControl, y2: this.timelineYControl-3}
        search := this.__getPixelRegion(playheadCol, coordObj.x1, coordObj.y1, coordObj.x2, coordObj.y2,,, &pixX, &pixY)
        if search.found = true
			return {x: pixX, y: pixY}
        return false
    }

    /**
     * This function will search for the playhead and then slowly begin scrubbing forward. This function was designed to make scrubbing for thumbnail screenshots easier
     */
    static thumbScroll() {
        storeHotkey := A_ThisHotkey
		if !origMouse := obj.MousePos()
            return
        block.On()
        ;// set coord mode and grab the cursor position
		coord.s()
        originalSpeed := this.scrollSpeed
        ;// checks to see whether the timeline position has been located
        if !this.__setTimelineValues() {
            block.Off()
            keys.allWait()
			return
        }
		;// checks the coordinates of the mouse against the coordinates of the timeline to ensure the function
		;// only continues if the cursor is within the timeline
		if !this.__checkCoords(origMouse) {
            block.Off()
            keys.allWait()
			return
        }
        ;// check whether the timeline is already in focus & focuses it if it isn't
		this.__focusTimeline()
        ;// determines the position of the playhead
        if !playhead := this.searchPlayhead({x1: this.timelineXValue, y1: origMouse.y, x2: this.timelineXControl, y2: origMouse.y}) {
            block.Off()
            errorLog(TargetError("Could not determine the position of the playhead", -1),, 1)
            keys.allWait()
            return
        }
        this.stopPlayback(true)
        MouseMove(playhead.x, playhead.y)
        SendInput("{LButton Down}")
        block.Off()
        if !GetKeyState(storeHotkey, "P") {
            SendInput("{LButton Up}")
            return
        }
        PremHotkeys.__HotkeySetThumbScroll(["Shift", "Ctrl"])
        while GetKeyState(storeHotkey, "P") {
            if !getpos := obj.MousePos() || !this.__checkCoords(getpos)
                break
            MouseMove(this.scrollSpeed, 0,, "R")
            sleep 50
        }
        SendInput("{LButton Up}")
        PremHotkeys.__HotkeyReset(["Shift", "Ctrl"])
        this.scrollSpeed := originalSpeed
    }

    /**
     * If the user attempts to immediately resume playback after ripple trimming/adding transitions, etc, the playhead will sometimes either; not be placed at the beginning of the clip and will inadvertently begin playback where you might not expect it to, or will simply not resume playback if the user tries to resume playback
     * This function attempts to delay playback immediately after any hotkeys that call `prem.delayTick()`. This function might require some adjustment from the user depending on how fast/slow their pc is
     * ### Warning
     * - This function must be called from the key you generally use to toggle playback (default is `Space`).
     * - The user's hotkeys to call `delayTick()` & `delayPlayback()` must all be within the same script or function may not work as expected
     * @param {Integer} delayMS the delay in `ms` that you want the function to wait before attempting to resume playback. Defaults to a value set within the class
     * @param {Boolean} [closeTrim=true] determine whether to check for, and close `Trim Mode` before playback. Defaults to `true`
     */
    static delayPlayback(delayMS?, closeTrim := true) {
        if !premUIA := premUIA_Values.initialise()
            return
        if !this.__setTimelineValues(false) {
            return false
        }
        focusStatus := this.timelineFocusStatus()
        if !focusStatus || focusStatus == null
            return
        ;// don't do this early check. idk why but the stop button can just get stuck sometimes!! YIPPIE
        /* isPlaying := this.isPlaying(premUIA)
        if isPlaying == true {
            this.stopPlayback(false)
            return
        } */
        try premObj := CLSID_Objs.loadProp("prem", ["defaultDelay", "lastTrimTick"])
        catch {
            errorLog(MemoryError("Failed to load prem UIA object", -1))
            return
        }
        delayMS := IsSet(delayMS) ? delayMS : premObj["defaultDelay"]
        __sendSpace(premUIA?, closeTrim := true, *) {
            if !IsSet(premUIA) || (IsSet(premUIA) && Type(premUIA) != "ComObject") {
                try {
                    if !premUIA := premUIA_Values.initialise()
                        return
                } catch {
                    return
                }
            }
            if this.__isSaving() || this.__autoSaveActive()
                return
            ;// I hate the stupid trim mode, I wish I could delete it from existence
            if closeTrim = true {
                trimActive := this.isTrimModeActive()
                timelineActive := premUIA_Values.__isPremPanelActive("timelineWindow")
                if trimActive = true && timelineActive = true
                    SendInput("{Escape}")
            }
            SendEvent(ksa.prem.playStop)
        }
        elapsed := A_TickCount - premObj["lastTrimTick"]

        if this.pendingSpace
            SetTimer(this.pendingSpace, 0), this.pendingSpace := 0

        if elapsed >= delayMS {
            __sendSpace(premUIA, closeTrim)
            return
        }
        this.pendingSpace := __sendSpace.Bind(premUIA, closeTrim)
        SetTimer(this.pendingSpace, -(delayMS - elapsed))
    }

    /**
     * Tracks how long it has been since the user used a given hotkey. This function is to provide proper functionality to `prem.delayPlayback()`
     * @param {Boolean} [pauseFirst=true] determnines whether to stop playback before attempting to send the hotkey (requires `ksa.prem.shuttleStop` to be set correctly)
     * @param {Integer} [delay=50] how long you wish for the function to stall after halting playback before attempting to send the hotkey. This is necessary as premiere can be a little slow to receive inputs so spamming them back to back may result in some inputs being missed. If `pauseFirst` is set to false, this parameter is irrelevant
     */
    static delayTick(pauseFirst := true, delay := 50) {
        Critical()
        if !this.__setTimelineValues()
            return false
        ;// ensure the user isn't typing
        focusStatus := this.timelineFocusStatus()
        caret := CaretGetPos(&x, &y)
        dialogueClass := prem.__checkDialogueClass()
        if caret || !focusStatus || focusStatus == null || !dialogueClass {
            SendInput(A_ThisHotkey)
            return false
        }
        if pauseFirst = true {
            this.stopPlayback(true)
            sleep(delay)
        }
        SendEvent(A_ThisHotkey)
        CLSID_Objs.writeProp("prem", "lastTrimTick", A_TickCount)
        return true
    }

    /**
     * Copies the selected content to the clipboard, then performs a ripple delete
     * @link https://github.com/kristenmaxwell/KMAP/blob/master/premiere/inc_premiere_subroutines.ahk#L70
     */
    static rippleCut() {
        selected := this.isClipSelected()
        if !selected || selected == null
            return
        name := WinGet.PremName()
        MenuSelect(name.winTitle, "", this.menusLocale_Edit, this.menusLocale_Copy)
        MenuSelect(name.winTitle, "", this.menusLocale_Edit, this.menusLocale_RippleDel)
    }

    /**
     * A function to simply copy the current anchor point coordinates and transfer them to the position value. This function is designed for use in the `Transform` Effect and not the motion tab.
     */
    static anchorToPosition() {
        if !this.__checkPremRemoteFunc('custom/anchorToPosition') {
            errorLog(MethodError("Required PremiereRemote function missing: anchorToPosition", -1))
            return
        }
        this.__remoteUXP('custom/anchorToPosition')
    }

    /**
     * A function designed to allow the user to quickly dismiss certain fx windows that otherwise require them to manually dismiss them
     * @param {String} [onFailure="{Escape}"] what the function will send in the event that the active window isn't defined
     */
    static escFxMenu(onFailure := "{Escape}") {
        ;// excalibur window
        if WinExist("ahk_class PLUGPLUG_UI_NATIVE_WINDOW_CLASS_NAME") {
            WinClose("ahk_class PLUGPLUG_UI_NATIVE_WINDOW_CLASS_NAME")
            sleep 200
            this.__focusTimeline()
            return
        }

		clipFxName   := SubStr(this.windowLocale_clipFXTitle,  1, InStr(this.windowLocale_clipFXTitle,  " -") ? InStr(this.windowLocale_clipFXTitle,  " -") - 1 : StrLen(this.windowLocale_clipFXTitle))
        trackFxName  := SubStr(this.windowLocale_trackFXTitle, 1, InStr(this.windowLocale_trackFXTitle, " -") ? InStr(this.windowLocale_trackFXTitle, " -") - 1 : StrLen(this.windowLocale_trackFXTitle))
        windows := Map(clipFxName, true, trackFxName, true)
		activeWin := WinGet.Title()
		inList := false
		for k, v in windows {
			if InStr(activeWin, k)
				inList := true
		}
		coord.s()
        mousePos := obj.MousePos(), winObj := obj.WinPos(activeWin)
		if !mousePos || !winObj
            return
        (inList = true && WinGet.Title() == activeWin) ? SendEvent("{Click " ((winObj.x+winObj.width)-19) A_Space winObj.y+16 "}") : (SendInput(onFailure), Exit())
		MouseMove(mousePos.x, mousePos.y)
		sleep 200
		this.__focusTimeline()
	}

    /**
     * Premiere loves to spit stupid warning boxes at you, especially if it has even the smallest issue trying to playback audio. This function will detect that window and automatically click the x button to close the window. This is especially necessary when using other functions of mine like those in `Premiere_RightClick.ahk` as the error window messes with the active window and may confuse those scripts
     * @param {boolean} [waitWinClose=true] determines whether to wait for the window to close or not
     * @param {String} [window="DroverLord - Overlay Window ahk_class DroverLord - Window Class"] the window you wish to wait to close. This parameter is meaningless unless `waitWinClose` is set to `true`
     */
    static dismissWarning(waitWinClose := true, window := "DroverLord - Overlay Window ahk_class DroverLord - Window Class") {
        if !WinActive(this.winTitle)
            return
        ;// we have to do a few checks
        ;// can't drag panels unless we check `LButton` state & in premiere v25.3 the function sometimes causes the mouse to shoot near
        ;// the program monitor unless we check the state of ctrl/alt
        if (!hwnd := WinExist(window) || GetKeyState("LButton", "P")) || (GetKeyState("LCtrl", "P") || GetKeyState("LAlt", "P"))
            return

        block.On()
        coord.s()
        if !origMouse := obj.MousePos() {
            block.Off()
            return
        }

        try WinClose(hwnd)
        catch {
            block.Off()
            __manualMethod()
            return
        }
        if !WinExist(hwnd) {
            if !waitWinClose {
                block.Off()
                return
            }
            block.Off()
            WinWaitClose(window,, 5)
            return
        }
        __manualMethod()
        block.Off()

        __manualMethod() {
            if !drover := obj.WinPos(window) {
                block.Off()
                return
            }
            MouseMove((drover.x + drover.width)-15, drover.y+15, 2)
            SendInput("{Click}")
            MouseMove(origMouse.x, origMouse.y, 2)
            block.Off()
            if !waitWinClose
                return
            WinWaitClose(window,, 5)
        }
    }

    /**
     * Uses UIA to determine the location of the 3 draggable buttons on the source monitor (audio only, vido only, both)
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. Will be generated if omitted
     * @returns {false | Object} returns `false` if; Premiere does not exist, Premiere's name could not be determined, UIA values could not be initialised or are not set, or the required group boxes in the source monitor could could not be found. else returns;
     * ```
     * {audOnly: int, vidOnly: int, both: int, yVal: int}
     * ```
     */
    static getSourceMonDragButtons(UIAObj?) {
        if !WinExist(this.exeTitle) {
            ;// throw
            errorLog(TargetError("Premiere is currently not open."),,, true)
            return false
        }
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return false
        }

        if !sourceMon := premUIA_Values.getLivePanel("sourceMonitor", UIAObj?, &premUIA)
            return false
        coord.s()
        offsetValue := 31
        try {
            settingsLocale := premDict.loc("$$$/Premiere/Handlers/Monitor/Settings", "zdictionary_PPRO_{locale}.dat", "Settings...")
            UI_TEXT_1 := sourceMon.FindElement({Type:50004, Name:"UI_HotText"},, 1)
            settingsButt := sourceMon.FindElement({Type:50000, Name:settingsLocale})
        } catch {
            errorLog(TargetError("Could not derermine the position of source monitor buttons", -1))
            return false
        }

        startPos := UI_TEXT_1.Location.x+UI_TEXT_1.Location.w
        middleX  := startPos + Round((settingsButt.Location.x - startPos)/2)
        middleY  := UI_TEXT_1.Location.y + Round(UI_TEXT_1.Location.h/2)
        vidOnly  := middleX-offsetValue
        both     := middleX+offsetValue

        sourceMonStart := sourceMon.Location.x
        sourceMonEnd := sourceMon.Location.x+sourceMon.Location.w
        if(
            vidOnly < sourceMonStart || vidOnly > sourceMonEnd ||
            both < sourceMonStart    || both > sourceMonEnd    ||
            middleX < sourceMonStart || middleX > sourceMonEnd
        )
            return false

        return {audOnly: middleX, vidOnly: vidOnly, both: both, yVal: middleY}
    }

    /**
     * A function to quickly drag the audio or video track from the source monitor to the timeline. This is often easier than dealing with insert/override quirkiness. This function will only complete operation if the cursor is within the `Timeline` panel.
     * @param {String} [audVidBoth="audio"] determine whether you wish to drag the audio or video track. This parameter must be either `audio`, `video`, or `both`
     * @param {String} [specificFile=false] if set the function will only activate if the desired file is open within the source monitor. Defaults to `false`. If not set to `false` a path must be provided to the file; ie. `"_Assets/01_Other/Bars and Tone - Rec 709"` you may encounter issues if you try to use `\` instead of `/`
     * @param {Boolean} [searchForFile=false] if set to `true` the function will attempt to search for the desired file provided in `specificFile`, then attempt to load it into the source monitor. Defaults to `false`
     */
    static dragSourceMon(audVidBoth := "audio", specificFile := false, searchForFile := false) {
        if audVidBoth != "audio" && audVidBoth != "video" && audVidBoth != "both" {
            ;// throw
            errorLog(PropertyError("Incorrect value in Parameter #1", -1),,, true)
            return
        }
        key := keys.allWait()
        if !key
            return
        for v in key {
            try name := GetKeyName(v)
            catch {
                continue
            }
            if name = "Shift" || name = "+" {
                errorLog(ValueError("``Shift`` cannot be the first activation hotkey.", -1),,, true)
                return
            }
        }
        blocker := block_ext()
        blocker.On()
        ;// avoid attempting to fire unless main window is active
        getTitle := WinGet.PremName()
        try activeWin := WinGet.Title()
        if !IsSet(activeWin) || activeWin != getTitle.winTitle {
            if !InStr(A_ThisHotkey, "&")
            blocker.Off()
            return
        }

        if !this.__checkPremRemoteFunc(["properties/getSourceMonitorName", "custom/loadInSourceMonitor"]) {
            ;// throw
            blocker.Off()
            errorLog(MethodError("Some PremiereRemote functions are missing. Aborting", -1),,, true)
            return
        }
        coord.s()
        if !origMouse := obj.MousePos() {
            blocker.Off()
            return
        }
        setVals   := this.__setTimelineValues()
        chkCoords := this.__checkCoords(origMouse)
        if !setVals || !chkCoords {
            blocker.Off()
            return
        }
        if specificFile != false && specificFile != "" {
            getName := this.__remoteUXP("properties/getSourceMonitorName")
            sourceMonFile := SubStr(specificFile, (pos := instr(specificFile, "/",, -1) || pos := instr(specificFile, "\",, -1)) ? pos+1 : 1)
            if getName != specificFile {
                __exit() {
                    errorLog(TargetError("The requested file: " sourceMonFile "`ncould not be found or could not be loaded into the source monitor.", -1),, true)
                    blocker.Off()
                    return
                }
                if searchForFile = true {
                    this.__remoteUXP("custom/loadInSourceMonitor",, "itemPath=" specificFile)
                    sleep 150
                    recheck := this.__remoteUXP("properties/getSourceMonitorName")
                    if recheck != sourceMonFile {
                        __exit()
                        return
                    }
                } else {
                    __exit()
                    return
                }
            }
        }

        if !sourceButtonsObj := this.getSourceMonDragButtons() {
            errorLog(TargetError("Failed to determine source monitor button locations", -1))
            blocker.Off()
            return
        }

        __findHand(origMouse, middleObj, offset) {
            MouseMove(middleObj.x, middleObj.y, 0)
            while A_Cursor != "Unknown" {
                if A_Index > 5
                    break
                MouseMove(offset, 0, 1, "R")
            }
            newPos := obj.MousePos()
            MouseClickDrag("Left", newPos.x, newPos.y, origMouse.x, origMouse.y, 1)
        }
        switch audVidBoth {
            case "audio": MouseClickDrag("Left", sourceButtonsObj.audOnly, sourceButtonsObj.yVal, origMouse.x, origMouse.y, 1)

            ;// when the two side buttons are near the edge of the panel the cursor may not change to the little hand directly in the middle of the button and movement may need to be shifted
            case "video": __findHand(origMouse, {x: sourceButtonsObj.vidOnly, y: sourceButtonsObj.yVal}, 2)
            case "both":  __findHand(origMouse, {x: sourceButtonsObj.both,    y: sourceButtonsObj.yVal}, -2)
        }
        blocker.Off()
    }

    /**
     * A function to flatten a multicam clip, optionally disable/enable it, then recolour it to a specific label colour.
     * @param {String} colour the hotkey required to set the colour of your choosing. Can be a `KSA` value
     */
    static flattenAndColour(colour) {
        keys.allWait()
        block.On()
        this.__focusTimeline()
        delaySI(100, ksa.prem.flattenMulti, colour)
        block.Off()
    }

    /**
     * determine if the current cursor position is hovering over a layer divider
     * @param {Object} [coords] an object containing the `x`/`y` value of the current cursor coords
     * @returns {Boolean}
     */
    static __layerDividerCheck(coords) {
        dividerCheck := this.__getPixel(this.timelineRawX+5, coords.y)
        if dividerCheck = this.layerDivider {
            notifyExt.showIfNotExist("premLayerDivider",, 'The user is currently hovering between a layer.`nThis function will not continue.', 'C:\Windows\System32\imageres.dll|icon90',,, 'dur=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=0xC72424')
            return false
        }
        return true
    }

    /**
     * A helper function to take the timeline panel and return some UIA information regarding it to more easily determine positioning of certain layers
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. Will be generated if omitted
     * @returns {false | Object} returns `false` on failure or;
     * ```
     * {indicies, children, audIndex, bottomIndex}
     * {
     *     indicies: UIA reference to top/bottom timeline scrollbars,
     *     children: UIA children tree array for the timeline,
     *     audIndex: the index of the first audio layer (generally the first `Toggle Track Lock`),
     *     bottomIndex: the index of the second scrollbar (indicates the end of the audio tracks)
     * }
     * ```
     */
    static __retrieveAudLayerIndex(UIAObj?) {
        if !timelineWindow := premUIA_Values.getLivePanel("timelineWindow", UIAObj?, &premUIA)
            return false
        try timelineUIA := timelineWindow.FindElement({Name:this.panelsLocale_timeline, Type:50033})
        catch {
            return false
        }
        children    := timelineUIA.Children

        switch {
            case (VerCompare(this.currentSetVer, "27.1") >= 0):
                vZoom := UIA.Filter(children, el => (el.Name = "Timeline.Tracks.Video.VerticalZoomBar" && el.type = 50025))
                aZoom := UIA.Filter(children, el => (el.Name = "Timeline.Tracks.Audio.VerticalZoomBar" && el.type = 50025))
                if !vZoom.Length || !aZoom.Length
                    return false
                vIdx := vZoom[1].Index
                aIdx := aZoom[1].Index
                audIndex    := vIdx + 1
                bottomIndex := aIdx
                icvIndices  := [vIdx, aIdx]
            case (VerCompare(this.currentSetVer, "27.1") < 0):
                UIControlViews := UIA.Filter(children, IsValidICV)
                if UIControlViews.Length < 2
                    return false
                icvIndices := []
                for v in UIControlViews
                    icvIndices.Push(v.Index)
                audIndex    := icvIndices[1] + 1
                bottomIndex := icvIndices[2]
        }

        return {indicies: icvIndices, children: children, audIndex: audIndex, bottomIndex: bottomIndex}

        IsValidICV(el) {
            if !(el.Type = 50025 && el.Name = "UI_InteractiveControlView")
                return false
            if !el.Children.Length
                return false
            for gc in el.Children
                if gc.Type = 50020 || gc.Type = 50004
                    return false
            return true
        }
    }

    /** finds the middle divider y by searching a small window below the video scrollbar, instead of assuming a fixed offset */
    static __findMidDivider(barBottom, x, vORa) {
        switch vORa {
            case "v": r := this.__getPixelRegion(this.layerDivider, x, barBottom - 2, x, barBottom + 10,,, &rx, &ry)
            case "a": r := this.__getPixelRegion(this.layerDivider, x, barBottom + 2, x, barBottom - 10,,, &rx, &ry, "BTLR")
        }

        return r.found ? ry : false
    }
    /**
     * Determines the x/y pos of the middle divider using UIA
     * @param {VarRef} [] x/y values of middle divider + UIA middle index returned by `__retrieveAudLayerIndex()`
     * @returns {boolean/VarRef}
     */
    static __getlayerMid(&midDivX?, &midDivY?, &midDivYBottom?, &midIndex?) {
        try {
            if !timelineWindow := premUIA_Values.getLivePanel("timelineWindow",, &premUIA)
                return false
            timelineUIA := timelineWindow.FindElement({Name:this.panelsLocale_timeline, Type:50033})
            if !middleIndex := this.__retrieveAudLayerIndex(premUIA)
                return false

            switch { ;// the pixel difference between the top/bottom of the scroll bar control & the middle divider bar. May change in future versions
                case (VerCompare(this.currentSetVer, "27.1") >= 0): adjustVal := 4
                case (VerCompare(this.currentSetVer, "27.1") < 0):  adjustVal := 3
            }
            vBar := middleIndex.children[middleIndex.indicies[1]].Location
            aBar := middleIndex.children[middleIndex.indicies[2]].Location
            foundV := this.__findMidDivider(vBar.y + vBar.h, this.timelineRawX + 12, "v")
            foundA := this.__findMidDivider(aBar.y, this.timelineRawX + 12, "a")
            midDivX       := timelineUIA.Location.x
            midDivY       := foundV ? foundV : vBar.y + vBar.h + adjustVal
            midDivYBottom := foundA ? foundA : aBar.y - adjustVal
            midIndex := middleIndex
        } catch {
            return false
        }
        return true
    }

    /**
     * If the user is using Premiere `v27.1` or greater, this function will use the API to determine all locked tracks (*this is being added in the beta and may not work until fully implemented into the API*). Else
     *
     * Uses UIA to determine any video/audio tracks that are locked. Will encounter issues if some layers are not currently visible as they no longer exist within the UIA tree.
     * > #### [!Caution]
     * > This function returns a `0` indexed array of locked layers. This is to line up with how tracks are generally indexed within the Premiere api
     * @param {ComObject} [UIAObj?] the premUIA object to pass in to avoid recreating it. Will be generated if omitted
     * @returns {false | Object} returns `false` if `premUIA` object isn't set or if it fails to retrieve the audio layer index, else returns;
     * ```
     * {video: {total: int, locked: array, notVisible: boolean}, audio: {total: int, locked: array, notVisible: boolean}}
     * ;// total: total tracks checked
     * ;// locked: an array of track indexes that were locked
     * ;// notVisible: whether the function determined that some tracks were not visible and could not be checked - if this is `true` you may encounter issues with further logic ie. if a user is scrolled up and track 1 != V1/A1 etc
     * ```
     */
    static determineLockedTracks(UIAObj?) {
        if !this.__checkPremRemoteFunc(['properties/getPremVer', 'custom/getVideoTracks', 'custom/getAudioTracks', 'shared/trackLocks/getAllTrackLockStates']) {
            errorLog(MethodError("Required PremiereRemote functions missing.", -1))
            return false
        }

        premVer := this.__remoteUXP('properties/getPremVer')
        if VerCompare(premVer, "27.1.0") >= 0 {
            audTracks := this.__remoteUXP('custom/getAudioTracks')
            vidTracks := this.__remoteUXP('custom/getVideoTracks')
            lockedTracks := this.__remoteUXP('shared/trackLocks/getAllTrackLockStates')
            video := {total: vidTracks, notVisible: false}
            audio := {total: audTracks, notVisible: false}
            videoArr := []
            audioArr := []
            for _, trackType in lockedTracks {
                for trackIndex, status in trackType {
                    if status = "Locked"
                        %trackType%Arr.Push(trackIndex-1)
                }
            }
            video.locked := videoArr
            audio.locked := audioArr
            return {video: video, audio: audio}
        }

        premUIA := (IsSet(UIAObj)) ? UIAObj : premUIA_Values.initialise()
        if !premUIA
            return false
        if !layerIndex := this.__retrieveAudLayerIndex(premUIA)
            return false
        vidTrackNum := this.__remoteUXP('custom/getVideoTracks')
        audTrackNum := this.__remoteUXP('custom/getAudioTracks')

        vidTracksArr := []
        vidLayersChecked := 0
        vidLayersNotVisible := false
        audTracksArr := []
        audLayersChecked := 0
        audLayersNotVisible := false

        for i, child in layerIndex.children {
            if child.name = this.buttLocale_ToggleTrack {
                if i < layerIndex.audIndex {
                    vidLayersChecked += 1
                    if child.value = "Selected"
                        vidTracksArr.Push(vidLayersChecked-1)
                }
                else {
                    audLayersChecked += 1
                    if audLayersChecked = audTrackNum
                        break
                    if child.value = "Selected"
                        audTracksArr.Push(audLayersChecked-1)
                }
            }
            if i >= layerIndex.audIndex && vidLayersChecked != vidTrackNum
                vidLayersNotVisible := true
            if i = layerIndex.bottomIndex {
                if audLayersChecked != audTrackNum
                    audLayersNotVisible := true
                break
            }
            if child.name != this.buttLocale_ToggleTrack
                continue
        }

        return {video: {total: vidTracksArr.Length, locked: vidTracksArr, notVisible: vidLayersNotVisible}, audio: {total: audTracksArr.Length, locked: audTracksArr, notVisible: audLayersNotVisible}}
    }

    /**
     * Determines the top/bottom position of the layer the cursor is currently within. Will also optionally determine the position of the middle divider
     * @param {Object} [coords] an object containing the `x`/`y` value of the current cursor coords
     * @param {Boolean} [searchMid=true] determine whether to search for the middle divider
     * @param {VarRef} `topDivX/topDivY/botDivX/botDivY/midDivX/midDivY/midDivBot/midIndex` x/y values of `top`/`bot`/`mid` in that order + the UIA index returned by `__retrieveAudLayerIndex()`
     * @param {Boolean} [showError=true] determine whether to show the `Notify {` error on failure. May be useful to disable this if systematically trying to determine all layer positions as it will show the error once it runs out of tracks
     * @returns {Object}
     * ```
     * {topX: topDivX ?? false, topY: topDivY ?? false, botX: botDivX ?? false, botY: botDivY ?? false, midX: midDivX ?? false, midY: midDivY ?? false, midBot: midDivBot ?? false, midIndex: midIndex ?? false, error: failed, allLayers: layers ?? false}
     * ```
     */
    static __getlayerTopBottom(coords, searchMid := true, &topDivX?, &topDivY?, &botDivX?, &botDivY?, &midDivX?, &midDivY?, &midDivBot?, &midIndex?, showError?) {
        doNotify := IsSet(showError) && (showError=true || showError=false) ? showError : true

        midFound := this.__getlayerMid(&mX, &mY, &mBot, &midIndex)
        layerTop := false, layerBot := false
        if midFound {
            vidOrAud := (coords.y < mY) ? "vid" : "aud"
            layers := this.__getAllLayerPos(mY, vidOrAud)
            if layers != null && layers != false {
                for _, layer in layers {
                    if coords.y >= layer["top"] && coords.y <= layer["bot"] {
                        layerTop := layer["top"], layerBot := layer["bot"]
                        break
                    }
                }

                ;// not inside any full layer. the cursor may be within a layer that's cut off by the edge of the timeline.
                ;// only one of its dividers is visible, so return that edge and leave the other as `false`.
                ;// (layerSizeAdjust() already knows how to handle a result with only one edge)
                if !layerTop && !layerBot && layers.Count > 0 {
                    switch vidOrAud {
                        case "aud":
                            ;// below the last full audio layer: its bottom divider is the top of the cut off layer
                            if coords.y > layers[layers.Count]["bot"]
                                layerTop := layers[layers.Count]["bot"]
                        case "vid":
                            ;// above the last full video layer: its top divider is the bottom of the cut off layer
                            if coords.y < layers[layers.Count]["top"]
                                layerBot := layers[layers.Count]["top"]
                    }
                }
            }
        }

        if searchMid = true && midFound
            midDivX := mX, midDivY := mY, midDivBot := mBot
        topDivX := botDivX := this.timelineRawX
        topDivY := layerTop, botDivY := layerBot

        failed := (!midFound || !layerTop || !layerBot)
        if failed && doNotify = true && !Notify.Exist("premLayerBounds")
            Notify.Show(, 'Could not determine the layer boundaries. Please try again.', 'C:\Windows\System32\imageres.dll|icon90',,, 'dur=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=0xC72424 tag=premLayerBounds')

        return {topX: topDivX, topY: topDivY, botX: botDivX, botY: botDivY, midX: midDivX ?? false, midY: midDivY ?? false, midBot: midDivBot ?? false, midIndex: midIndex ?? false, error: failed, allLayers: layers ?? false}
    }

    static blockWheel := false
    /**
     * A function designed to allow you to quickly adjust the size of the layer the cursor is within. <kbd>LAlt</kbd> **MUST** be one of the activation hotkeys and is required to be held down for the duration of this function.
     * #### Warning;
     * - `WheelUp`/`WheelDown` inputs can leak before the mouse has a chance to move unless you also include a hotkey like;
     * ```
$!WheelUp::
$!WheelDown::
{
	if prem.blockWheel ;// only works if this hotkey and activation hotkey are within the same script
        return
	hot := getHotkeysArr()
	key := GetKeyName(hot[-1])
	if key = "WheelUp" || key = "WheelDown"
		try SendInput("{LAlt Down}{" GetKeyName(hot[-1]) "}")
}
```
     * @param {Boolean} [capsLockDisable=true] (if the user does *NOT* use <kbd>CapsLock</kbd> to activate this function, they should set this value to `false`) because I use capslock as the activation key (and also have it set to "AlwaysOff"), ahk is a bit quirky and will sometimes just not reset that even if I use `SetStoreCapsLockMode(true)` - so setting this parameter to `true` will cause the function to manually call `SetCapsLockState('AlwaysOff')` at the end of its logic
     * @param {Boolean} [middle=false] determine whether you wish to adjust the middle divider instead of the current track. Be aware that due to windows/ahk issues when it comes to tracking whether keys are still held down; this function will not move the divider to the desired location until the user has let go of <kbd>LAlt</kbd>
     */
    static layerSizeAdjust(capsLockDisable := true, middle := false) {
        this.blockWheel := true
        if !WinActive(this.winTitle) {
            this.blockWheel := false
            return
        }
        __resetCaps(storekey, capslockState) {
            if (InStr(storeHotkey, "CapsLock") || InStr(storeHotkey, "sc03a")) && !capslockState && capsLockDisable = true
                SetCapsLockState('AlwaysOff')
        }
        if !this.__setTimelineValues() {
            this.blockWheel := false
            return
        }
        SetDefaultMouseSpeed(0)
        SetStoreCapsLockMode(true)
        InstallKeybdHook(true, true)
        capslockState := GetKeyState("CapsLock", "T")
        storeHotkey := A_ThisHotkey
        coord.s()
        if !this.__setTimelineValues() {
            __resetCaps(storeHotkey, capslockState)
            this.blockWheel := false
			return
        }
        focusStatus := this.timelineFocusStatus()
        if focusStatus == null {
            this.blockWheel := false
            return
        }
        if !focusStatus  {
            this.__focusTimeline()
            tool.Cust("The timeline has been focused, you will need to reactive`nthe hotkey to continue", 3.0)
            __resetCaps(storeHotkey, capslockState)
            this.blockWheel := false
            return
        }

        getTitle := WinGet.PremName(), origMouseCords := obj.MousePos(), activationKey := getHotkeys(), LAltAct1 := GetKeyState("LAlt", "P"), LAltAct2 := GetKeyState("LAlt"), actWindow := WinGet.Title()
        ;// avoid attempting to fire unless main window is active
        if !getTitle || !origMouseCords || !activationKey || (!LAltAct1 && !LAltAct2) || actWindow != getTitle.winTitle {
            this.blockWheel := false
            return
        }
        withinTimeline := this.__checkCoords(origMouseCords)
        if withinTimeline != true {
            this.blockWheel := false
            return
        }

        switch middle {
            case false:
                ;// adjust layers
                if !this.__layerDividerCheck(origMouseCords) {
                    this.blockWheel := false
                    return
                }
                layerObj := this.__getSingleLayerBounds(origMouseCords.y)
                if !layerObj || layerObj == null {
                    this.blockWheel := false
                    return
                }
                block.On()
                newTop := ""
                if !layerObj.error {
                    MouseMove(this.timelineRawX+10, layerObj.topY+4)
                    newTop := layerObj.topY+4
                    this.blockWheel := false
                    KeyWait("LAlt", "L")
                } else {
                    if !layerObj.topY && !layerObj.botY {
                        this.blockWheel := false
                        KeyWait("LAlt", "L")
                        checkStuck(["LAlt", "CapsLock"])
                        block.Off()
                        return
                    }
                    switch {
                        case layerObj.topY != false && !layerObj.botY: MouseMove(this.timelineRawX+10, layerObj.topY+4), newTop := layerObj.topY+4
                        case !layerObj.topY  && layerObj.botY != false: MouseMove(this.timelineRawX+10, layerObj.botY-4), newTop := layerObj.botY-4
                    }
                    this.blockWheel := false
                    KeyWait("LAlt", "L")
                }
                checkAgain := this.__getSingleLayerBounds(newTop)
                if checkAgain && !checkAgain.error
                    MouseMove(origMouseCords.x, (checkAgain.topY+checkAgain.botY)/2)
                else if checkAgain {
                    switch {
                        case (checkAgain.topY != false && !checkAgain.botY): MouseMove(origMouseCords.x, checkAgain.topY+4)
                        case (!checkAgain.topY && checkAgain.botY != false): MouseMove(origMouseCords.x, checkAgain.botY-4)
                    }
                }
                checkStuck(["LAlt", "CapsLock"])
            case true:
                ;// adjust middle divider
                if !this.__getlayerMid(, &midDivY) {
                    this.blockWheel := false
                    return
                }
                MouseMove(origMouseCords.x, midDivY+2)
                cursor.clipMouse("y", false)
                tool.Cust("Move the mouse to the desired height,`nThen let go of LAlt.", 3000,,, 9)
                this.blockWheel := false
                KeyWait("LAlt", "L")
                tool.Cust("",,,, 9)
                cursor.setMouseClip()
                coord.s() ;// clipMouse changes the coordmode to "mouse"
                if !newCoords := obj.MousePos()
                    return
                MouseClickDrag("Left", this.timelineRawX+10, midDivY+2, this.timelineRawX+10, newCoords.y)
                MouseMove(origMouseCords.x, newCoords.y)
                keyss := getHotkeysArr()
                checkStuck(["LAlt", GetKeyName(keyss[-1])])
        }
        __resetCaps(storeHotkey, capslockState)
        block.Off()
        this.blockWheel := false
    }

    /**
     * Determines the coordinates for all buttons in a given track
     * @param {Integer | String} [track="mouse"] The track index you wish to return button positions for. Alternatively, pass `mouse` to determine based off the cursor's position. If this parameter is set as an `Integer` `audOrVid` must be set, else this function will fallback to `mouse`
     * @param {String} [audOrVid=unset] `"aud"` or `"vid"`. Only necessary if `track` is set as in `Integer`
     * @param {Object} [mouseCoords=unset] pass in an `obj.MousePos()` mouse coordinates. If not provided, they will be retrieved within this function
     * @param {Integer} [midIndex=unset] the UIA middle index returned from `__retrieveAudLayerIndex()`. Will be determined if not provided
     * @returns {Map | null} returns all buttons found on the desired track, as well as key `"layer"` which will either be `"aud"` or `"vid"`
     */
    static __determineButtonPos(track := "mouse", audOrVid?, origMouseCords?, midIndex?) {
        allButtons := this.__getAllLayerButtonPos(origMouseCords?, midIndex?)
        if !allButtons
            return null
        if IsInteger(track) && (IsSet(audOrVid) && (audOrVid = "aud" || audOrVid = "vid")) && allButtons[audOrVid].Has(track)
            return allButtons[audOrVid][track]
        for __, layer in allButtons {
            for _, track in layer {
                if !track.Has("lock")
                    continue
                if !track.Has("mouseLayer") || (track.Has("mouseLayer") && (track["mouseLayer"] = false || track["mouseLayer"] = "false"))
                    continue
                return track
            }
        }
        return null
    }

    /**
     * A function to quickly toggle the state of various layer settings for the layer the cursor is within. This funtion uses offset values of the `timelineRawX` value and as such the use of `PremiereUIA` is required.
     * @param {String} [which="target"] defines the button you wish to toggle. Accepted options are; `source`, `target`, `sync`, `mute`, `solo`, `lock`
     */
    static toggleLayerButtons(which := "target") {
        if !this.toggleableButtons.Has(which) {
            ;// throw
            errorLog(MethodError("Incorrect Value in Parameter #1", -1, which),,, true)
            return
        }
        if (which = "target" || which = "source") && this.toggleWaiting = true
            return
        ;// avoid attempting to fire unless main window is active
        getTitle := WinGet.PremName()
        if WinGet.Title() != getTitle.winTitle
            return

        if !this.__setTimelineValues()
            return

        keys.allWait(2)
        block.On()
        coord.s()

        origMouseCords := obj.MousePos()
        focusStatus := this.timelineFocusStatus()
        if focusStatus == null {
            block.Off()
            return
        }
        if !origMouseCords || (!focusStatus && !this.__checkCoords(origMouseCords)) {
            block.Off()
            return
        }

        getMovePos := this.__determineButtonPos(,, origMouseCords)
        if getMovePos == null {
            block.Off()
            return
        }

        layer := getMovePos.Has("layer") ? getMovePos["layer"] : ""
        idx   := getMovePos.Has("index") ? getMovePos["index"] : 0

        ;// video tracks have no solo, and their "mute" is the visibility toggle
        btn := which
        if layer = "vid" {
            if which = "solo" {
                block.Off()
                return
            }
            if which = "mute"
                btn := "visible"
        }

        ;// preferred: invoke the UIA button directly. No mouse movement and works even if the button is clipped
        el := ""
        try el := this.__layerButtonEls[layer][idx][btn]
        if IsObject(el) {
            try {
                el.Invoke()
                block.Off()
                return
            }
        }

        ;// fallback (and the only path for target/source, which aren't UIA buttons): click the coordinates
        if !getMovePos.Has(btn) {
            block.Off()
            return
        }
        newX := getMovePos[btn].x, newY := getMovePos[btn].y

        ;// the track may be partially visible, so every button is in the UIA tree even if this one is cut off by the timeline edge
        if newY < this.timelineYValue || newY > this.timelineYControl {
            block.Off()
            notifyExt.showIfNotExist("premLayerButtonsClipped",, 'The button you wish to press is partially or completely hidden.`nScroll it fully into view and try again.', 'C:\Windows\System32\imageres.dll|icon90',,, 'dur=3 show=Fade@250 hide=Fade@250 maxW=400 bdr=0xC72424')
            return
        }
        MouseMove(newX, newY, 1)
        SendInput("{Click}")
        MouseMove(origMouseCords.x, origMouseCords.y, 1)
        if !(which = "target" || which = "source") {
            block.Off()
            return
        }
        ;// if the user is attempting to change the source/target track we need to delay them
        ;// because premiere will refuse to change the toggle unless the user has stopped trying to change it
        ;// for around 400ms
        ;// the user may still encounter this behaviour if they toggle a different layer button, then immediately attempt
        ;// to toggle the source/target.
        this.toggleWaiting := true
        SetTimer((*) => (block.Off(), this.toggleWaiting := false), -400)
    }

    /**
     * A wrapper function to set the scale of the currently selected clip. This function **requires** the use of `PremiereRemote`
     * @param {Float} [scaleVal] the value you wish to set the scale property to
     */
    static setScale(scaleVal) {
        if !this.__checkPremRemoteDir('shared/effectsUtils/setClipComponentParam') {
            ;// throw
            errorLog(MethodError('Required PremiereRemote functions missing', -1),,, true)
            return
        }
        selected := this.isClipSelected(true)
        if !selected || selected == null
            return
        this.__remoteUXP('shared/effectsUtils/setClipComponentParam',, "componentIndex=1", "paramIndex=1", "value=" String(scaleVal))
    }

    static __layerButtonEls := Map()
    /**
     * determines the coordinates of all buttons for all audio/video layers
     * @param {Object} [mouseCoords=unset] pass in an `obj.MousePos()` mouse coordinates. If not provided, they will be retrieved within this function
     * @param {Object} [middleIndex=unset] pass in an `__retrieveAudLayerIndex()` if it has already been generated. If not provided, it will be retrieved within this function
     * @returns {Map | false} returns `false` if the main Premiere window isn't active, timeline values haven't been set, or the timeline layout couldn't be determined. Else returns a map containing `"aud"` and `"vid"`, each a map of track index -> button coordinates
     * ```
     * layers := prem.__getAllLayerButtonPos()
     * ;// layers["aud"][1]["solo"].x
     * ;// layers["vid"][2]["mouseLayer"]
     * {
     *   "aud": {
     *     1: {
     *       "lock":       {x: 468, y: 919},
     *       "target":     {x: 492, y: 919},
     *       "source":     {x: 453, y: 919},
     *       "sync":       {x: 516, y: 919},
     *       "mute":       {x: 540, y: 919},
     *       "solo":       {x: 564, y: 919},
     *       "mouseLayer": false ;// boolean, true if the cursor is currently within this layer
     *       "layer":      "vid"|"aud"
     *       "index":      Int ;// integer representing the layer index (ie. 1)
     *     }
     *   },
     *   "vid": { ... }
     * }
     * ```
     */
    static __getAllLayerButtonPos(mouseCoords?, middleIndex?) {
        coord.s()

        if !middleIndex := (IsSet(middleIndex)) ? middleIndex : this.__retrieveAudLayerIndex()
            return false

        origMouseCords := !IsSet(mouseCoords) ? obj.MousePos() : mouseCoords
        mouseBounds := false
        if IsObject(origMouseCords) && origMouseCords.HasProp("y")
            && origMouseCords.y >= this.timelineYValue && origMouseCords.y <= this.timelineYControl {
            bounds := this.__getSingleLayerBounds(origMouseCords.y)
            if bounds != null && bounds
                mouseBounds := bounds
        }

        aud  := Map(), vid := Map()
        A    := Map("aud", aud, "vid", vid)
        els  := Map("aud", Map(), "vid", Map())   ;// live UIA buttons: els[layer][track][button]
        tops := Map("aud", Map(), "vid", Map())   ;// top of each track's button row (fallback only)
        currentTrack := 0
        currentMid := 0

        Names := Map(this.buttLocale_ToggleTrack, "lock", this.buttLocale_ToggleSync, "sync", this.buttLocale_toggleOutput, "visible", this.buttLocale_MuteTrack, "mute", this.buttLocale_SoloTrack, "solo")
        currentMap := Map()
        currentLayer := "vid"

        ;// true if the given row's y sits between the top/bottom of the layer under the cursor
        ;// a cut off layer only has one edge (the other is `false`), so treat a missing edge as open
        __isMouseLayer(rowY) {
            if !mouseBounds
                return "false"
            top := mouseBounds.topY, bot := mouseBounds.botY
            if !top && !bot ;// cursor isn't inside any layer
                return "false"
            return ((!top || rowY > top) && (!bot || rowY < bot) ? "true" : "false")
        }

        ;// stores the track currently being built (and derives its `target`/`source` button from the lock button's row)
        __flush() {
            if currentTrack = 0
                return
            ;// always set these, regardless of how many buttons were found
            currentMap["layer"] := currentLayer
            currentMap["index"] := currentTrack

            if currentMap.Has("lock") && !currentMap.Has("target") {
                nums := []
                for name, btn in currentMap {
                    if name != "lock" && IsObject(btn)
                        nums.Push(btn.x)
                }
                if nums.Length {
                    lockBtn := currentMap["lock"]
                    currentMap["target"] := {x: Round(lockBtn.x + ((Min(nums*) - lockBtn.x) / 2)), y: lockBtn.y}
                    currentMap["source"] := {x: lockBtn.x-15, y: lockBtn.y}
                }
            }
            currentMap["mouseLayer"] := __isMouseLayer(currentMid)
            A[currentLayer][currentTrack] := currentMap
        }

        for child in middleIndex.children {
            if A_Index >= middleIndex.bottomIndex
                break
            if child.type != 50000 || !Names.Has(child.name)
                continue

            ;// first real button after the divider = first audio track
            if A_Index >= middleIndex.audIndex && currentLayer = "vid" {
                __flush()
                currentLayer := "aud"
                currentTrack := 0
                currentMap := Map()
            }

            loc := child.location
            btnName := Names[child.Name]
            if currentTrack = 0 || currentMap.Has(btnName) {
                __flush()
                currentMap := Map()
                currentMid := loc.y + (loc.h // 2)
                currentTrack++
            }
            currentMap.Set(btnName, {x: loc.x+(loc.w//2), y: loc.y+(loc.h//2)})

            if !els[currentLayer].Has(currentTrack)
                els[currentLayer][currentTrack] := Map()
            els[currentLayer][currentTrack][btnName] := child
            if !tops[currentLayer].Has(currentTrack) || loc.y < tops[currentLayer][currentTrack]
                tops[currentLayer][currentTrack] := loc.y
        }
        __flush()

        this.__layerButtonEls := els
        return A
    }

    /**
     * determines the coordinates of all layers currently visible in the timeline
     * @param {Number} [midDivY=unset] a parameter to pass in the middle divider `y` coordinate if it has already been located
     * @param {String} [vidOrAud="aud"] whether to operate down on the audio layers or up on the video layers
     * @param {Integer} [stopAt=false] a track number to stop at to cancel operation early. Leave as `false` to return all visible values
     * @returns {Map | false | null} returns a map containing `["top"]`, `["bot"]`, `["mid"]`
     */
    static __getAllLayerPos(midDivY?, vidOrAud := "aud", stopAt := false) {
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return null
        }
        if !this.__checkTimelineValues()
            return null
        if !this.setShinsIMG(name.winTitle)
            return null

        if !IsSet(midDivY) || !midDivY {
            if !this.__getlayerMid(, &midDivY, &midDivBot)
                return null
        }
        startPos := (vidOrAud = "aud") ? midDivBot : midDivY
        switch {
            case VerCompare(this.currentSetVer, "v26.3.2") <= 0: plus := 5
            case VerCompare(this.currentSetVer, "v26.5") >= 0:   plus := 12
        }
        x := this.timelineRawX+plus
        y := startPos
        coord.screenToClient(x, y, this._scan.hwnd, this._scan.WindowScale, &localX, &localY)
        coord.screenToClient(x, this.timelineYValue, this._scan.hwnd, this._scan.WindowScale, &_, &timelineYValueLocal)

        startY  := (vidOrAud = "aud") ? localY : timelineYValueLocal + 1
        heightY := (vidOrAud = "aud") ? this.timelineYControl - y : localY - timelineYValueLocal

        lines := []
        this._scan.PixelArrayRegion(this.layerDivider, &lines, localX, startY, 1, heightY)

        if vidOrAud = "vid"
            lines.Reverse()

        m := Map()
        amount := vidOrAud = "vid" ? (Mod(lines.Length, 2) = 0 ? lines.Length - 1 : lines.Length - 2) : lines.Length-1
        loop amount {
            i := A_Index
            if IsInteger(stopAt) && stopAt != false && i > stopAt
                break
            current := Map()
            tempT := coord.clientToScreen(lines[i].x, lines[i].y, this._scan.hwnd, this._scan.WindowScale)
            tempB := coord.clientToScreen(lines[i].x, lines[i+1].y, this._scan.hwnd, this._scan.WindowScale)
            t := tempT.y
            b := tempB.y
            current["top"] := vidOrAud = "aud" ? t : b
            current["bot"] := vidOrAud = "aud" ? b : t
            current["mid"] := Round(current["top"] + ((current["bot"] - current["top"]) / 2))
            m[i] := current
        }
        return m
    }

    /**
     * A fast alternative to `__getlayerTopBottom()` for when only the layer under a given `y` coordinate is needed.
     * Scans up and down a single pixel column for the nearest `layerDivider` colour instead of enumerating every layer.
     * @param {Integer} y the `screen` y coordinate to search outward from (generally the cursor's y)
     * @returns {Object | false | null} returns `false` if the timeline values / ShinsImg couldn't be set, else;
     * ```
     * {topY: Integer | false, botY: Integer | false, error: Boolean}
     * ```
     * `topY`/`botY` will be `false` if no divider was found in that direction (ie. the layer is cut off by the edge of the timeline). `error` is `true` if either edge is `false`
     */
    static __getSingleLayerBounds(y) {
        name := WinGet.PremName()
        if !name || !isObjHasProp(name, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            return null
        }
        if !this.__checkTimelineValues()
            return null
        if !this.setShinsIMG(name.winTitle)
            return null
        coord.s()

        switch {
            case VerCompare(this.currentSetVer, "v26.3.2") <= 0: plus := 5
            case VerCompare(this.currentSetVer, "v26.5") >= 0:   plus := 12
        }
        x := this.timelineRawX + plus

        hwnd  := this._scan.hwnd
        scale := this._scan.WindowScale
        coord.screenToClient(x, y, hwnd, scale, &localX, &localY)
        coord.screenToClient(x, this.timelineYValue, hwnd, scale, &_, &topLimit)
        coord.screenToClient(x, this.timelineYControl, hwnd, scale, &_, &botLimit)

        topY := false, botY := false

        ;// search upwards - scan bottom->top so the first hit is the divider closest to the cursor
        hUp := localY - topLimit - 1
        if hUp >= 1 && this._scan.PixelRegion(this.layerDivider, localX, topLimit, 1, hUp, 0, &fx, &fy, "LRBT") {
            coord.clientToScreen(fx, fy, hwnd, scale, &_, &sy)
            topY := sy
        }

        ;// search downwards - scan top->bottom
        hDown := botLimit - localY - 1
        if hDown >= 1 && this._scan.PixelRegion(this.layerDivider, localX, localY + 1, 1, hDown, 0, &fx, &fy, "LRTB") {
            coord.clientToScreen(fx, fy, hwnd, scale, &_, &sy)
            botY := sy
        }

        return {topY: topY, botY: botY, error: (!topY || !botY)}
    }

    static ignoreToggleEnabledKey := false

    /**
     * ### This function requires `PremiereRemote` - and in the instance of needing to deselect clips may require the UXP extension
     * A function to toggle the `enabled`/`disabled` state of a clip on the desired layer. This function will operate on either the audio/video tracks depending on whether the cursor is above or below the middle dividing line.
     *
     * If you want this function to work at full speed you **CANNOT** place it under a `#HotIf`. If you do, any subsequent activations of the function will act as
     * individual activations and the `inputhook` simply will not do its job. I don't know why, it hurts my brain. You also **CANNOT** activate this function with a <kbd>\<!</kbd> you **MUST** simply use <kbd>!</kbd>. ahk is weird. Misplacing these activation keys may result in slow performance with this function due to autohotkey
     *
     * I recommend activating this function like so;
     * ```
!1::
!2::
!3::
!4::
!5::
!6::
!7::
!8::
!9::prem.toggleEnabled(, "aud", 1)
     * ```
     * @param {Integer} [track=A_ThisHotkey] The track you wish to operate on. If this parameter is not just an integer it will attempt to do a rudimentary check on the activation hotkey, expecting a number to be the final activation key in the chain
     * @param {String} [audOrVid=false] determine whether to operate on the audio or video tracks. By default this value is set to `false` and it is determined purely by the user's cursor position. otherwise set to either `"vid"` or `"aud"`
     * @param {Integer | String} [offset=0] Allows the user to offset the track number, ie. if their `track` number is `1` and offset is `1` the function will operate on track `2`. Useful to skip multicam tracks. Alternatively, this parameter can be set to `settings` and then the value store in `settings.ini - offset` will be used instead. This value can be adjusted within `settingsGUI()`
     * @param {Boolean | String} [allExcept=false] This value may be `true`, `false` OR `"all"`. Setting this value to `true` will toggle the status of every track *except* the desired track. Leaving this value as `false` will only toggle the desired track(s). Setting this value to `"all"` will toggle all tracks beyond the user's `offset`. Defaults to `false`.
     * @param {Integer | String} [ignore=false] This parameter will determine if `allExcept - "all"` or `allExcept - true` will ignore any tracks. If provided with an `integer` (1->9), any tracks greater than that value (plus your offset) will be ignored. eg. if `offset` is set to `1` and `ignore` is set to `8` tracks `9` and beyond will be ignored. Alternatively, this parameter can be set to `settings` and then the value store in `settings.ini - toggleEnabled_ignore` will be used instead. This value can be adjusted within `settingsGUI()`
     */
    static toggleEnabled(track := A_ThisHotkey, audOrVid := false, offset := 0, allExcept := false, ignore := false) {
        ;// avoid attempting to fire unless main window is active
        getTitle := WinGet.PremName(), actTitle := WinGet.Title()
        if !WinActive(editors.Premiere.winTitle) || !getTitle || actTitle != getTitle.winTitle {
            ;// why does the sendinput no longer do anything in this block
            ;// but if you pull it out it works (but kills itself)
            ;// ahk is weird (or I'm dumb idk)
            if !this.ignoreToggleEnabledKey {
                this.ignoreToggleEnabledKey := true
                SetTimer(__resetIgnore.Bind(this), -100)
                SendInput(A_ThisHotkey) ;// you can't do this for this func, it'll constantly loop itself to death if you do
            }
            __resetIgnore(*) {
                this.ignoreToggleEnabledKey := false
            }
            errorLog(TargetError("Couldn't determine Premiere Title", -1))
            return
        }
        if !this.setShinsIMG(getTitle.winTitle)
            return
        if !premUIA := premUIA_Values.initialise() {
            errorLog(TargetError("Failed to initialise premUIA object.", -1))
            return
        }
        try settVals := CLSID_Objs.loadProp("UserSettings", ["toggleEnabled_ignore", "toggleEnabled_offset"])
        catch {
            errorLog(TargetError("Failed to determine settings values"))
            notifyExt.showIfNotExist("premignoreSetting", 'prem.toggleEnabled()', "Failed to determine settings values",, 'Windows Feed Discovered',, 'theme=Dark dur=5 bdr=Red maxW=400')
            return
        }
        origIgnore := ignore
        __incorrectVal(which) {
            errorLog(PropertyError("Incorrect parameter type for parameter: " which))
            notifyExt.showIfNotExist("premignoreIncorrectParam", 'prem.toggleEnabled()', "Incorrect parameter type for parameter: " which,, 'Windows Feed Discovered',, 'theme=Dark dur=5 bdr=Red maxW=400')
        }
        if (ignore != "settings" && ignore is String) || (!(ignore is Integer) && ignore != "settings") {
            __incorrectVal("ignore")
            return
        }
        if (offset != "settings" && offset is String) || (!(offset is Integer) && offset != "settings") {
            __incorrectVal("offset")
            return
        }
        ignore := (ignore = "settings") ? settVals["toggleEnabled_ignore"] : ignore
        offset := (offset = "settings") ? settVals["toggleEnabled_offset"] : offset

        if allExcept != true && allExcept != false && allExcept != "all" {
            ;// throw
            errorLog(PropertyError("Parameter allExcept unaccepted value", allExcept),,, true)
            return
        }
        if !allExcept {
            which := []
            currHotkey := getHotkeysArr()
            if IsInteger(GetKeyName(currHotkey[currHotkey.Length])) && (track = A_ThisHotkey && !IsDigit(track))
                which.Push(GetKeyName(currHotkey[currHotkey.Length])+offset)
            else if (track != A_ThisHotkey && IsDigit(String(track)))
                which.Push(track+offset)
            ih := InputHook("L0", "{Escape}{LAlt Up}")
            ; ih.OnChar := __onInp
            ih.OnKeyDown := __onDown.Bind(which)
            ih.OnKeyUp := __onUp
            ih.KeyOpt("{All}", "SNI")
            ih.KeyOpt("{Escape}{LAlt Up}", "E")
            ih.Start()
            ih.Wait()

            __onInp(ih, char) {
                for i, v in which {
                    if char+offset = v {
                        which.RemoveAt(i)
                        return
                    }
                }
                which.Push(char+offset)
            }
            __onDown(which, ih, vk, sc) {
                hotkeyName := GetKeyName(Format("vk{:X}", vk))
                if IsNumber(hotkeyName) && hotkeyName >= 1 && hotkeyName <= 9
                    __onInp(ih, hotkeyName)
            }
            __onUp(ih, vk, sc) {
                hotkeyName := GetKeyName(Format("vk{:X}", vk))
                if hotkeyName = GetKeyName(currHotkey[1]) || hotkeyName = "L" GetKeyName(currHotkey[1]) || hotkeyName = "R" GetKeyName(currHotkey[1])
                    ih.stop()
            }

            track := "queue"
        }
        blocker := block_ext()
        blocker.On(, "{LCtrl}{RCtrl}{LAlt}{RAlt}{LWin}{RWin}", "{Tab}{F4}{Enter}{sc01C}{NumpadEnter}{sc11C}{vk0D}{Escape}")
        SetDefaultMouseSpeed(0)
        coord.s()
        if !this.__setTimelineValues() {
            blocker.Off()
            errorLog(TargetError("Failed to set timeline values.", -1))
            return
        }

        if !this.__checkPremRemoteFunc(['custom/movePlayheadFrames', 'custom/toggleEnabled', 'custom/getAudioTracks', 'custom/getVideoTracks', 'custom/deselectAll']) {
            blocker.Off()
            errorLog(MethodError('This function requires additional PremiereRemote functions for proper functionality', -1))
            return
        }

        ;// prem is dumb and sometimes ignores inputs if you're too fast
        selected := this.isClipSelected()
        if selected == null {
            blocker.Off()
            errorLog(ValueError("isClipSelected() returned null.", -1))
            return
        }
        if selected == true {
            if this.__remoteUXP('custom/deselectAll') == null {
                SendInput(ksa.prem.deselectAll)
                sleep 25
            }
            sleep 16
            if this.isClipSelected() == true {
                sleep 50
                if this.isClipSelected() == true {
                    errorLog(MethodError("Deselecting failed. Please try again"))
                    blocker.Off()
                    return
                }
            }
        }
        origTool := this.getSelectedTool(premUIA, false)
        selected := this.selectTool(,, true)
        if !selected || selected == null || !origTool || origTool == null {
            blocker.Off()
            errorLog(MethodError("Selecting selection tool failed. Aborting...", -1))
            return
        }
        sleep 16
        if !origMouseCords := obj.MousePos() {
            this.selectTool(origTool,, true)
            blocker.Off()
            errorLog(MethodError("Failed to gather mouse coordinates. Aborting...", -1))
            return
        }
        movedPlayhead  := false
        if this.__getPixel(origMouseCords.x, origMouseCords.y) = this.playhead {
            this.__remoteUXP('custom/movePlayheadFrames',, "frames=-3")
            movedPlayhead := true
        }
        withinTimeline := this.__checkCoords(origMouseCords)
        if withinTimeline != true {
            this.selectTool(origTool,, true)
            errorLog(ValueError("Cursor isn't within timeline coordinates. Aborting...", -1))
            blocker.Off()
            return
        }

        if !audOrVid {
            middleDivider := this.__getlayerMid(&midDivX, &midDivY)
            aboveOrBelow := (origMouseCords.y < midDivY) ? true : false
        } else {
            middleDivider := false
            midDivY := false
            aboveOrBelow := (audOrVid = "vid") ? true : false
        }
        maxTracks := (aboveOrBelow = true) ? this.__remoteUXP('custom/getVideoTracks') : this.__remoteUXP('custom/getAudioTracks')
        if !IsSet(splitHotkey) && track != "queue" && track = A_ThisHotkey && (StrLen(A_ThisHotkey) > 1) && !IsInteger(A_ThisHotkey) {
            splitHotkey := getHotkeysArr()
            if !IsInteger(GetKeyName(splitHotkey[splitHotkey.Length])) {
                ;// throw
                this.selectTool(origTool,, true)
                blocker.Off()
                errorLog(PropertyError("No track provided and final hotkey isn't a number"),,, true)
                return
            }
            track := GetKeyName(splitHotkey[splitHotkey.Length])
        }
        if track != "queue" {
            if !IsInteger(track) {
                this.selectTool(origTool,, true)
                blocker.Off()
                errorLog(ValueError("Track value isn't an integer. Aborting...", -1))
                return
            }
            if track+offset < 1 {
                this.selectTool(origTool,, true)
                blocker.Off()
                notifyExt.showIfNotExist("premIncorrectTrackIndex", 'toggleEnabled()', 'Desired track must be greater than 0',, 'Speech Misrecognition',, 'dur=6 ts=12 bdr=Red maxW=400 pad=,,,,,,,0')
                errorLog(ValueError("Desired track must be greater than 1", -1))
                return
            }
        }

        ;// we need to avoid any modifiers potentially messing with the function if the user
        ;// happens to let go at the perfect time
        if allExcept != false {
            __timerTooltip(*) => (tool.Cust("Please release modifier keys...", 10.0,,, 17))
            if !IsSet(splitHotkey)
                splitHotkey := getHotkeysArr()
            SetTimer(__timerTooltip, -500)
            loop splitHotkey.length {
                if keys.modifiers.has(currentKey := GetKeyName(splitHotkey[splitHotkey.length+1-A_Index])) {
                    if GetKeyState(currentKey, "P") {
                        KeyWait(GetKeyName(splitHotkey[splitHotkey.length+1-A_Index]))
                    }
                }
            }
            try SetTimer(__timerTooltip, 0)
            tool.Cust("", 0,,, 17)
        }

        vidOrAud := (aboveOrBelow=true) ? "vid" : "aud"
        allLayers := this.__getAllLayerPos(midDivY, vidOrAud, maxTracks)
        if !allLayers || allLayers == null {
            this.selectTool(origTool,, true)
            blocker.Off()
            errorLog(UnsetError("Couldn't determine layers"))
            return
        }

        __doToggle() {
            checkStuck()
            coord.screenToClient(origMouseCords.x, allLayers[1]["mid"], this._scan.hwnd, this._scan.WindowScale, &localX, &localY)
            h := Max(allLayers[1]["mid"], allLayers[allLayers.Count]["mid"])-Min(allLayers[1]["mid"], allLayers[allLayers.Count]["mid"])
            handles := this._scan.PixelRegion(this.transitionHandleInsideSquare, localX, localY, 1, h)
            handles := (handles = false) ? this._scan.PixelRegion(this.transitionHandleHalfSquare, localX, localY, 1, h) : handles
            SendInput("{LAlt Down}{LShift Down}")
            for v in whichTracks {
                MouseMove(origMouseCords.x, allLayers[Integer(v)]["mid"], 0)
                sleep 0
                SendInput("{LButton}")
                sleep 0
            }
            SendInput("{LAlt Up}{LShift Up}")
            sleep 30
            this.__remoteUXP('custom/toggleEnabled')
            sleep 30

            if handles = true && !Notify.Exist("premTransitionHandles") {
                Notify.Show(, 'Some layers may have had the transition handle visible causing selection to fail.', 'C:\Windows\System32\imageres.dll|icon80', 'Windows Startup',, 'theme=Dark dur=5 bdr=Gray maxW=400 tag=premTransitionHandles')
            }
        }

        whichTracks := []
        hasMap := Map()
        MouseMove(origMouseCords.x-10, origMouseCords.y, 0)
        switch allExcept {
            case "all":
                if origIgnore = "settings"
                    ignore += track-offset
                for k, v in allLayers {
                    if (offset != 0 && A_Index <= offset)
                        continue
                    if ignore != false && offset+1 >= ignore {
                        checkStuck()
                        this.selectTool(origTool,, true)
                        blocker.Off()
                        this.ignoreKey := false
                        notifyExt.showIfNotExist("premIgnoreOffset", 'prem.toggleEnabled()', 'Ignore value cannot be >= your offset.',, 'Windows Feed Discovered',, 'theme=Dark dur=5 bdr=Red maxW=400')
                        return
                    }
                    if ignore != false && A_Index-offset >= ignore
                        break
                    layerColour := this.__getPixel(origMouseCords.x, allLayers[Integer(A_Index)]["mid"])
                    if this.timelineCols.Has(layerColour)
                        continue
                    whichTracks.Push(A_Index)
                }
                __doToggle()
            case false:
                for i, v in which {
                    hasMap.Set(v, true)
                }
                for k, v in allLayers {
                    if (track != "queue" && A_Index = track+offset) || (offset != 0 && A_Index <= offset)
                        continue
                    layerColour := this.__getPixel(origMouseCords.x, allLayers[Integer(A_Index)]["mid"])
                    if !hasMap.Has(A_Index) || this.timelineCols.Has(layerColour)
                        continue
                    whichTracks.Push(A_Index)
                }
                __doToggle()
            case true:
                for k, v in allLayers {
                    if A_Index = track+offset || (offset != 0 && A_Index <= offset)
                        continue
                    if ignore != false && (offset+1 >= ignore) {
                        checkStuck()
                        this.selectTool(origTool,, true)
                        blocker.Off()
                        this.ignoreKey := false
                        notifyExt.showIfNotExist("premIgnoreOffset", 'prem.toggleEnabled()', 'Ignore value cannot be >= your offset.',, 'Windows Feed Discovered',, 'theme=Dark dur=5 bdr=Red maxW=400')
                        return
                    }
                    if ignore != false && A_Index-offset >= ignore {
                        if (track+offset >= ignore+offset)
                            notifyExt.showIfNotExist("premIgnoreOffset", 'prem.toggleEnabled()', 'Selected Track is greater than set ``Ignore value``',, 'Windows Feed Discovered',, 'theme=Dark dur=5 bdr=Red maxW=400')
                        break
                    }
                    layerColour := this.__getPixel(origMouseCords.x, allLayers[Integer(A_Index)]["mid"])
                    if this.timelineCols.Has(layerColour)
                        continue
                    whichTracks.Push(A_Index)
                }
                __doToggle()
        }
        if movedPlayhead = true {
            this.__remoteUXP('custom/movePlayheadFrames',, "frames=3")
        }
        MouseMove(origMouseCords.x, origMouseCords.y, 0)
        sleep 25
        SendInput(ksa.prem.deselectAll)
        sleep 25
        checkStuck()
        this.selectTool(origTool,, true)
        blocker.Off()
        this.ignoreKey := false
    }

    /**
	 * Set internal colour variables based on the version of Premiere Pro the user currently has set within `settingsGUI()`
	 * @param {String} UI which UI version should be used. Currently accepts `Spectrum`
     * @param {String} theme which theme the user wishes to use. Currently accepts `darkest`
	 */
	static __setTimelineCol(UI, theme) {
        switch this.UI {
            case "Spectrum":
                switch this.theme, false {
                    ;// these colours may change in future versions
                    case "darkest":
                        this.layerDivider := 0x303030, this.editTabCol := 0xD0D0D0
                        this.transitionHandleInsideSquare := 0xB0B0B0
                        this.transitionHandleHalfSquare := 0x6A6A6A
                        this.playhead := 0x4096F3, this.focusColour := 0x4096F3
                    case "dark":
                        this.layerDivider := 0x3F3F3F, this.editTabCol := 0xD1D1D1
                        this.transitionHandleInsideSquare := 0xB2B2B2
                        this.transitionHandleHalfSquare := 0x707070
                        this.playhead := 0x54A3F6, this.focusColour := 0x54A3F6
                    case "light":
                        this.layerDivider := 0xE6E6E6, this.editTabCol := 0x464646
                        this.transitionHandleInsideSquare := 0x6D6D6D
                        this.transitionHandleHalfSquare := 0x000000
                        this.playhead := 0x147AF3, this.focusColour := 0x147AF3
                }
        }
        timelineCol := Mip()
        timelineColArr := []
        switch {
            case (VerCompare(this.currentSetVer, "v26.0") >= 0): ver := "v26"
        }
        if !timelineColours.%UI%.%ver%.HasProp(this.theme) {
            sleep 50
            notifyExt.showIfNotExist("timelineThemeNotSet",, '``timelineColours {`` does not have values set for the requested theme: ' this.theme '. Reverting to "' this.defaultTheme '" theme which can be set in ``settingsGUI()``.', 'C:\Windows\System32\imageres.dll|icon94',,, 'theme=Dark dur=6 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return
        }
		for k, v in timelineColours.%UI%.%ver%.%this.theme% {
			if Mod(A_Index, 2) != 0
				continue
			; varName := timelineColours.%UI%.%this.theme%[k-1]
            timelineColArr.Push(Format("0x{:x}", v))
            timelineCol.Set(Format("0x{:x}", v), true)
		}
        this.timelineCols   := timelineCol
        this.timelineColArr := timelineColArr
	}

    /**
     * A function to disable all muted or solo'd tracks. If `muteOrSolo` is set to `mute`, `PremiereRemote` will be used to toggle mute states, else `UIA` will be used.
     * @param {String} [muteOrSolo="solo"] which you wish to operate on. Must be either `solo` or `mute`
     */
    static disableAllMuteSolo(muteOrSolo := "solo") {
        if muteOrSolo != "solo" && muteOrSolo != "mute"
            return

        if muteOrSolo = "mute" && (this.__checkPremRemoteDir('custom/unmuteAllTracks') = true) {
            this.__remoteUXP('custom/unmuteAllTracks')
            return
        }

        SetDefaultMouseSpeed(0)
        if !this.__setTimelineValues()
			return

        getKeys := getHotkeysArr()
        if IsInteger(GetKeyName(getKeys[-1]))
            KeyWait(getKeys[-1])

        ;// avoid attempting to fire unless main window is active
        getTitle := WinGet.PremName(), actWin := WinGet.Title()
        if !getTitle || actWin != getTitle.winTitle
            return

        if !timeline := premUIA_Values.getLivePanel("timelineWindow")
            return

	    tracks := timeline.FindAll({Type: 50000, Name: ((muteOrSolo = "solo") ? this.buttLocale_SoloTrack : this.buttLocale_MuteTrack)})
        for i, v in tracks {
            if v.state != 8
                continue
            v.Invoke()
        }
    }

    /**
     * Allows bulk adjustments for all track targeting
     * @since (uxp) 27.1
     * @param {String} [audioOrVideo=unset] "audio" or "video". determines which track to target. If left `unset` will target both.
     * @param {Boolean} [targeted=true] determines whether to set all enabled or disabled
     * @returns {null | boolean}
     */
    static setAllTracksTargeted(audioOrVideo?, targeted := true) {
        isVer   := this.isVerAtleast("27.1")
        hasFunc := this.__checkPremRemoteDir('custom/setAllTracksTargeted')
        if isVer = null || !isVer || !hasFunc
            return null
        targeted := (targeted = true) ? "true" : "false"
        return ((IsSet(audioOrVideo) && (audioOrVideo = "audio" || audioOrVideo = "video"))
                            ? this.__remoteUXP('custom/setAllTracksTargeted',, "targeted=" targeted, "audioOrVideo=" audioOrVideo)
                            : this.__remoteUXP('custom/setAllTracksTargeted',, "targeted=" targeted))
    }

    /**
     * This function allows quick manipulation of a sequences video track visability using UIA
     * @param {String} [soloInverseDisable="solo"] determines whether to hide all visable tracks other than the track the cursor is hovering within (`solo`), whether to unhide all other visible tracks other than the track the cursor is within (`Inverse`), or whether to unhide all visible tracks (`disable`).
     */
    static soloVideo(soloInverseDisable := "solo") {
        coord.s()
        buttLocale_ToggleTrack := premDict.loc("$$$/Premiere/Handlers/Timeline/ToggleTrackOutputTooltip", "zdictionary_PPRO_{locale}.dat", "Toggle Track Output")

        if soloInverseDisable = "disable" && (this.__checkPremRemoteDir('custom/unhideAllVideoTracks') = true) {
            this.__remoteUXP('custom/unhideAllVideoTracks')
            return
        }

        if !this.__setTimelineValues()
            return
        if soloInverseDisable != "solo" && soloInverseDisable != "inverse" && soloInverseDisable != "disable" {
            ;// throw
            errorLog(Error("Incorrect value in Parameter #1", -1),,, true)
            return
        }

        ;// avoid attempting to fire unless main window is active
        getTitle := WinGet.PremName(), actWin := WinGet.Title(), activationKey := getHotkeys()
        if !getTitle || actWin != getTitle.winTitle || !activationKey
            return

        if !origMouseCords := obj.MousePos()
            return
        if this.__checkCoords(origMouseCords) != true
            return

        layerObj := this.__getSingleLayerBounds(origMouseCords.y)
        if !layerObj || (!layerObj.topY && !layerObj.botY)
            return
        indexObj := this.__retrieveAudLayerIndex()
        if !indexObj
            return

        ;// a missing edge means the layer is cut off by the timeline, so clamp to the timeline edge instead of treating it as open
        topLimit := layerObj.topY ? layerObj.topY : this.timelineYValue
        botLimit := layerObj.botY ? layerObj.botY : this.timelineYControl

        for i, v in indexObj.Children {
            if i > indexObj.audIndex - 1
                break
            if v.type != 50000 || v.name != buttLocale_ToggleTrack
                continue
            loc := v.location
            ;// compare the button's centre rather than its top edge
            btnY := loc.y + (loc.h // 2)
            onMouseLayer := (btnY > topLimit && btnY < botLimit)
            isHidden := (v.state = 8)

            switch soloInverseDisable {
                case "solo":
                    if onMouseLayer ? isHidden : !isHidden
                        v.Invoke()
                case "inverse":
                    if onMouseLayer ? !isHidden : isHidden
                        v.Invoke()
                case "disable":
                    if isHidden
                        v.Invoke()
            }
        }
    }

    /**
     * This function is a wrapper function to toggle `Show Duplicate Frame Markers` and is intended to be used with `HotkeylessAHK` (although isn't necessary)
     * @link https://github.com/sebinside/HotkeylessAHK
     */
    static changeDupeFrameMarkers() {
        if !WinActive(this.winTitle) ;// this is here in the event the user calls this func from `HotkeylessAHK` - otherwise it'll throw an error if prem isn't active
            return
        if !this.__setTimelineValues()
			return
        this.__focusTimeline()
        SendInput(ksa.prem.togDupeFrameMarkers)
    }

    /**
     * This function is a wrapper function for changing the label colour of a clip; ensuring that the timeline is in focus and that a clip is selected. This function is designed to be called from a streamdeck using the `HotkeylessAHK` tool
     *
     * #### This function requires `PremiereRemote` to adjust label colours on the timeline
     * @link https://github.com/sebinside/HotkeylessAHK
     * @param {String} [labelHotkey] the hotkey string that will be sent to `SendInput` to change the label colour to your desired choice
     */
    static changeLabel(labelHotkey) {
        if !WinActive(this.winTitle) ;// this is here in the event the user calls this func from `HotkeylessAHK` - otherwise it'll throw an error if prem isn't active
            return
        if !this.__setTimelineValues()
			return
        if !premUIA := premUIA_Values.initialise()
            return
        if premUIA_Values.__isUiaElementActive("projectsWindow", premUIA) {
            SendInput(labelHotkey)
            return
        }
        this.__focusTimeline(premUIA)
        selected := this.isClipSelected()
        if !selected || selected == null
            return
        SendInput(labelHotkey)
    }

    /** sends the hotkey set within KSA to delete all empty tracks */
    static deleteEmptyTracks() {
        if !WinActive(this.winTitle) ;// this is here in the event the user calls this func from `HotkeylessAHK` - otherwise it'll throw an error if prem isn't active
            return
        SendInput(ksa.prem.deleteEmptyTracksAll)
    }

    /**
     * toggles the `Composite in Linear Color` option within the active sequence's settings, and optionally the `Maximum Render Quality` setting.
     * @param {Boolean} [enableMaxRenderQual=true] whether `Maximum Render Quality` will be enabled when `Linear Color` is set to `true`. Note: this function is not tracking the previous setting and will not return it if you toggle `Linear Color` again
     *
     * #### This function requires `PremiereRemote`
     */
    static toggleLinearColour(enableMaxRenderQual := true) {
        if !this.__checkPremRemoteDir('custom/toggleLinearColour')
            return
        if Notify.Exist("premFailLinColour")
            Notify.Destroy("premFailLinColour")
        if Notify.Exist("premLinColour")
            Notify.Destroy("premLinColour")
        chkQual := checkBool(enableMaxRenderQual)
        if chkQual != true && chkQual != false
            chkQual := true
        toggle := this.__remoteUXP('custom/toggleLinearColour',, "enableMaxRenderQual=" chkQual)
        switch toggle {
            case "failure": notifyExt.showIfNotExist("premFailLinColour",, 'Toggling Linear Colour failed.', 'C:\Windows\System32\imageres.dll|icon237', 'Speech Misrecognition',, 'dur=5 bc=Black bdr=Red')
            default:
                state := (toggle = true) ? "Enabled" : "Disabled"
                notifyExt.showIfNotExist("premLinColour",, 'Toggling Linear Colour successful.`nNew setting: ' state,,,, 'dur=4 bc=Black bdr=Aqua')
        }
    }

    /**
     * swaps to the previous sequence the user had open. Requires `PremiereRemote` `UXP` extension.
     * @param {String} [count=unset] how many sequences you wish to toggle between. If left unset will toggle between the last 10.
     */
    static swapPreviousSequence(count?) {
        if !this.__checkPremRemoteDir("shared/storeSequence/swapPreviousSequence") {
            errorLog(MethodError("swapPreviousSequence() requires PremiereRemote to be installed"),,, true)
            return false
        }
        params := IsSet(count) ? ["count=" count] : []
        return this.__remoteUXP("shared/storeSequence/swapPreviousSequence",, params*)
    }

    /** A function to close the currently active sequence within premiere. This function **requires** `PremiereRemote` */
    static closeActiveSequence(allExcept := false) {
        if !this.__checkPremRemoteDir("custom/closeActiveSequence") {
            ;// throw
            errorLog(MethodError("closeActiveSequence() requires PremiereRemote to be installed"),,, true)
            return false
        }
        exceptStr := (allExcept != "false" && allExcept != "true" && allExcept = false) ? "false" : "true"
        this.__remoteUXP('custom/closeActiveSequence',, "allExcept=" exceptStr)
    }

    /**
     * Handles disabling multicam view if an audio effect window becomes active, then reenabling it if it was previously active once the window is closed.
     * This function is helpful as adjusting audio effects while the multicam view is active causes the program monitor to flicker like crazy
     * This function is expecting to be called from two separate `WinEvent` events
     */
    static __disableMulticamOnAudioEffect(which, title, *) {
        getTitle := WinGet.PremName()
        if !getTitle || !isObjHasProp(getTitle, "winTitle", false) {
            errorLog(UnsetError("Could not determine Premiere window title", -1))
            sleep 1500
            return false
        }
        if !WinActive(this.exeTitle)
            return
        if which = "disable" && this.audioWaitClose = true
            return
        if which = "enable" && !this.prevMulticamState {
            this.audioWaitClose := false
            return
        }
        multicamEnabled := this.isMultiCamActive()
        if multicamEnabled = null
            return
        switch which {
            case "disable":
                this.audioWaitClose := true
                if !multicamEnabled {
                    this.prevMulticamState := false
                    WinWaitClose(title)
                    return
                }
                this.prevMulticamState := true
            case "enable":
                if multicamEnabled {
                    this.audioWaitClose := false
                    return
                }
        }
        sleep 50
        this.__focusTimeline()
        sleep 50
        SendInput(ksa.prem.toggleMultiCam)
        WinWaitClose(title)
        if which = "enable"
            this.audioWaitClose := false
    }

    /**
     * Handles rendering the selected sequence (in the `Project` window) within Premiere (not AME).
     * This function is mostly expecting my project folder structure, or more accurately, expects that the current project file is within a subfolder, and that the root folder of your project is one folder back in the tree.
     *
     * ### Note
     * > Due to technical limitations, this function will currently only properly index filenames (& import after rendering) for certain `h264`/`h264`/`mov` files.
     *
     * ### Note
     * > Due to issues with Premiere, this function may just inadvertently fail to import files and cause the UI to no longer be able to import anything or save. Thanks prem
     * @param {String} [outputPath] the output folder. (this is AFTER the root folder, ie. if my project file is in `W:\work\airbnb\_project files` and I pass `timeline renders`, the file will be rendered to `W:\work\airbnb\timeline renders\`)
     * @param {String} [presetName] the name of a preset file contained within `..\Backups\Adobe Backups\Media Encoder\Presets`. A custom path cannot be given, it must be within that folder
     * @param {Boolean} [addToProj=true] whether you wish for the resulting file to be imported into the current project after rendering
     * @param {Boolean} [importAsPngSeq=false] whether to import the file as a png sequence
     * @returns {Boolean}
     */
    static renderProjectSelection(outputPath, presetName, addToProj := true, importAsPngSeq := false) {
        if !WinActive(this.exeTitle)
            return false
        chkRemote := this.__checkPremRemoteFunc(['custom/importFile', 'custom/renderInPrem', 'custom/projectSelectionIsSequence', 'custom/getSelectionBinPath'])
        if !chkRemote {
            notifyExt.showIfNotExist('premRenderRemoteFuncs',, 'Required PremiereRemote functions are not installed', 'C:\Windows\System32\shell32.dll|icon148', 'Windows Message Nudge',, 'bdr=Red maxW=400 dur=4')
            return false
        }
        presetPath := ptf.Backups "\Adobe Backups\Media Encoder\Presets"

        if !this.__remoteUXP('custom/projectSelectionIsSequence') {
            notifyExt.showIfNotExist('premSelectionNotSeq',, 'Current selection isn`'t a sequence or clip', 'C:\Windows\System32\imageres.dll|icon80', 'Windows Startup',, 'bdr=Red maxW=400 dur=4')
            return false
        }

        binPath := this.__remoteUXP('custom/getSelectionBinPath')

        title := WinGet.PremName()
        if title.saveCheck != false
            attempt := this.save()
        sleep 100

        projPath   := WinGet.ProjPath()
        if !projPath {
            notifyExt.showIfNotExist('premRenderProjPath',, 'Could not determine the current project path', 'C:\Windows\System32\shell32.dll|icon148', 'Windows Message Nudge',, 'bdr=Red maxW=400 dur=4')
            return false
        }
        renderPath := WinGet.pathU(projPath.Dir "\..\" outputPath)
        if !DirExist(renderPath)
            DirCreate(renderPath)

        if !FileExist(presetPath "\" presetName) && !FileExist(presetPath "\" presetName ".epr") {
            notifyExt.showIfNotExist('premRenderPresetPath',, 'Could not determine the desired render preset:`n' presetPath "\" presetName, 'C:\Windows\System32\shell32.dll|icon148', 'Windows Message Nudge',, 'bdr=Red maxW=400 dur=4')
            this.save()
            return false
        }
        preset := FileExist(presetPath "\" presetName) ? presetPath "\" presetName : presetPath "\" presetName ".epr"
        file := this.__remoteUXP('custom/renderInPrem',, "outputPath=" StrReplace(renderPath, "\", "/"), "presetPath=" StrReplace(preset, "\", "/"))
        this.save()
        if checkbool(addToProj) && (file != false && file != null) && FileExist(file) {
            notifyExt.showIfNotExist('importRenderedFilePrem',, 'Importing file into Premiere', 'C:\Windows\System32\imageres.dll|icon179',,, 'dur=4 bdr=Purple show=Fade@250 hide=Fade@250 maxW=400')
            if !this.__remoteUXP('custom/importFile',, "filePath=" StrReplace(file, "\", "/"), "importPath=" binPath, "importAsStills=" (importAsPngSeq = true || importAsPngSeq = "true" ? "true" : "false"))
                return false
        }
        this.save()
        return true
    }

    /**
     * Sets the `Source`, `Format` & `Preset` combo boxes in the `Render and Replace` window
     * @param {String} [dropPreset] the preset you wish to select from the `Preset` dropdown list. To use a custom preset, the parameter must begin with `Custom:` (and is case sensitive), else, parameter must be one of the following (in the user's locale) (and is case sensitive);
     * ```
     * ;// these are en_US examples
;// QuickTime
"GoPro CineForm RGB 12-bit with alpha at Maximum Bit Depth"
"GoPro CineForm RGB 12-bit with alpha"
"GoPro CineForm YUV 10-bit"
"Match Source - Apple ProRes 422 HQ"
"Match Source - Apple ProRes 422 LT"
"Match Source - Apple ProRes 422"
"Match Source - Apple ProRes 4444"
;// DNxHR/DNxHD
"Match Source - DNxHD"
;// MXF OP1a
"Match Source - AVC-Intra"
"Match Source - IMX"
"Match Source - XAVC"
"Match Source - XDCAM EX"
"Match Source - XDCAM HD"
     * ```
     * @param {String} [dropSource="Sequence"] the selection you wish to use in the `Source` dropdown list. Defaults to `Sequence`. Parameter must be one of the following (in the user's locale) (and is case sensitive);
     * ```
;// en_US
"Sequence"
"Individual Clips"
"Preset"
     * ```
     * @param {String} [dropFormat="QuickTime"] the selection you wish to use in the `Format` dropdown list. Defaults to `QuickTime`. To use a custom preset, the parameter must begin with `Custom:` (and is case sensitive), else, parameter must be one of the following (in the user's locale) (and is case sensitive);
     * ```
;// en_US
"DNxHR/DNxHD MXF OP1a"
"MXF OP1a"
"QuickTime"
     * ```
     * @param {Integer} [timout=3] how long to wait for some UIA elements in `sec`. Defaults to `3s`
     * @param {UIA.IUIAutomationElement} [UIAObj] pass in a UIA element for reuse
     * @param {UIA.IUIAutomationElement} [AdobeEl] pass back the UIA element for reuse
     */
    static setRnderRplcPreset(dropPreset, dropSource := "Sequence", dropFormat := "QuickTime", timeout := 3, UIAObj?, &AdobeEl?) {
        sources := Map(
            premDict.loc("$$$/Premiere/Libraries/Dialogs/ProjectManagerDialog/MatchSequence", "zdictionary_PPRO_{locale}.dat", "Sequence"), true,
            premDict.loc("$$$/Premiere/Libraries/Dialogs/ProjectManagerDialog/MatchClips",    "zdictionary_PPRO_{locale}.dat", "Individual Clips"), true,
            premDict.loc("$$$/Premiere/Libraries/Dialogs/ProjectManagerDialog/MatchPreset",   "zdictionary_PPRO_{locale}.dat", "Preset"), true
        )
        formats := Map(
            premDict.loc("$$$/MediaCore/Exporters/ExporterMXF/DNxHDName",      "zdictionary_PPRO_{locale}.dat", "DNxHR/DNxHD MXF OP1a"), true,
            premDict.loc("$$$/MediaCore/Exporters/ExporterXDCAMHD/Name",       "zdictionary_PPRO_{locale}.dat", "MXF OP1a"), true,
            premDict.loc("$$$/MediaCore/Exporters/ExporterQuickTimeHost/Name", "zdictionary_PPRO_{locale}.dat", "QuickTime"), true
        )
        presets := Map(
            ;// QuickTime
            premDict.loc("$$$/AME/EncoderHost/Presets/49709269-0501-4521-9724-8f8a898c4098/PresetName", "zdictionary_PPRO_{locale}.dat", "GoPro CineForm RGB 12-bit with alpha at Maximum Bit Depth"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/e0a3eb7f-5d2f-4448-bad5-fe7653cda224/PresetName", "zdictionary_PPRO_{locale}.dat", "GoPro CineForm RGB 12-bit with alpha"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/485f9d11-45e1-47ca-b785-a3845c649daa/PresetName", "zdictionary_PPRO_{locale}.dat", "GoPro CineForm YUV 10-bit"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/9aa7329c-5315-4fc6-8fa7-85774fd54613/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - Apple ProRes 422 HQ"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/21409891-a2c8-466a-8ee8-69ff79570278/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - Apple ProRes 422 LT"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/28a2efde-c9f0-4e1a-a4c2-0d286665ac46/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - Apple ProRes 422"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/3107b4a7-8aeb-4cc7-adf0-e9da66cbb8af/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - Apple ProRes 4444"), true,
            ;// DNxHR/DNxHD
            premDict.loc("$$$/AME/EncoderHost/Presets/41e1afb0-aa24-4f94-b19e-3e2db25d020e/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - DNxHD"), true,
            ;// MXF OP1a
            premDict.loc("$$$/AME/EncoderHost/Presets/b89ded3d-ba36-441b-bbc1-87b5c0706b19/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - AVC-Intra"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/b8228abd-71af-4967-9dc1-7bf0af53c752/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - IMX"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/669b411b-37d9-4686-a334-5d5fb28b3926/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - XAVC"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/3c8bdcfb-592e-4ec5-9b14-f5a448b57d66/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - XDCAM EX"), true,
            premDict.loc("$$$/AME/EncoderHost/Presets/a9e707f8-c448-49dd-9cc8-aa2f3293b74c/PresetName", "zdictionary_PPRO_{locale}.dat", "Match Source - XDCAM HD"), true,
        )
        customString := "Custom:"
        if (SubStr(dropFormat, 1, StrLen(customString)) !== customString) && !presets.Has(dropPreset)
            throw PropertyError("Incorrect Parameter Value", -1, dropPreset)
        if (SubStr(dropFormat, 1, StrLen(customString)) !== customString) && !formats.Has(dropFormat)
            throw PropertyError("Incorrect Parameter Value", -1, dropFormat)
        if !sources.Has(dropSource)
            throw PropertyError("Incorrect Parameter Value", -1, dropSource)

        if !IsSet(UIAObj) || (IsSet(UIAObj) && Type(UIAObj) != "UIA.IUIAutomationElement") {
            try AdobeEl := UIA.ElementFromHandle(this.windowLocale_RndrReplace A_Space this.exeTitle,, false)
            catch {
                return false
            }
        } else {
            AdobeEl := UIAObj
        }
        try store := AdobeEl.DumpAll()
        _setComboBox(index, item) {
            try {
                box := AdobeEl.WaitElement({Type:50003}, timeout,, index)
                if box.Value != item {
                    item := box.WaitElement({Type:50007, Name: item}, 5)
                    item.select()
                }
            } catch {
                errorLog(TargetError("Could not find: " item, -1), store ?? "failed to store")
                return false
            }
            sleep 25
        }

        try {
            _setComboBox(1, dropSource) ;// source
            _setComboBox(2, dropFormat) ;// format
            _setComboBox(3, dropPreset) ;// preset
        } catch {
            return false
        }
        return true
    }

    /**
     * Sets the `Location` combo box to the desired path in the `Render and Replace` window
     * @param {String} path the desired path you wish to use as the output location. (can also be set to `Next to Original Media`)
     * @param {Integer} [timout=3] how long to wait for some UIA elements in `sec`. Defaults to `3s`
     * @param {UIA.IUIAutomationElement} [UIAObj] pass in a UIA element for reuse
     * @param {UIA.IUIAutomationElement} [AdobeEl] pass back the UIA element for reuse
     * @returns {Boolean}
     */
    static setRnderRplcPath(path, timeout := 3, UIAObj?, &AdobeEl?) {
        locale_chooseLoc    := premDict.loc("$$$/Dialogs/RenderBase/RenderLocationChooseLocation", "zdictionary_PPRO_{locale}.dat", "Choose Location...")
        locale_nextToMedia  := premDict.loc("$$$/Dialogs/RenderBase/RenderLocationNextToOriginalMedia", "zdictionary_PPRO_{locale}.dat", "Next to Original Media")
        locale_selectFolder := premDict.loc("$$$/Dialogs/RenderBase/SelectFolder", "zdictionary_PPRO_{locale}.dat", "Select Folder")

        if path = "timeline renders" {
            projPath := WinGet.ProjPath()
            path := WinGet.pathU(projPath.Dir "\..\timeline renders")
        }
        coord.s()
        SetDefaultMouseSpeed(0)
        origPos := obj.MousePos()
        if !IsSet(UIAObj) || (IsSet(UIAObj) && Type(UIAObj) != "UIA.IUIAutomationElement") {
            AdobeEl := UIA.ElementFromHandle(this.windowLocale_RndrReplace A_Space this.exeTitle,, false)
        } else {
            AdobeEl := UIAObj
        }
        comb := AdobeEl.FindElement({Type:50003},, 4)
        if comb.name = path
            return true
        comb.Click()
        if !WinWait("OS_PopupWindow " this.exeTitle,, timeout)
            return false
        flyout := UIA.ElementFromHandle("OS_PopupWindow " this.exeTitle,, false)
        if path = locale_nextToMedia {
            try item := flyout.WaitElement({Type:50020, Name:locale_chooseLoc}, timeout)
            catch {
                errorLog(TargetError("Could not find: Choose Location...", -1))
                return false
            }
            Send( "{Click " item.Location.x A_Space item.location.y "}")
            return true
        }
        try item := flyout.FindElement({Type:50020, Name:locale_chooseLoc})
        catch {
            errorLog(TargetError("Could not find: Choose Location...", -1))
            return false
        }
        Send("{Click " item.Location.x A_Space item.location.y "}")
        MouseMove(origPos.x, origPos.y, 0)
        if !WinWait(locale_selectFolder A_Space this.exeTitle,, 2)
            return false
        hwnd := WinExist(locale_selectFolder A_Space this.exeTitle)
        explorer.navigateUsingAddressbar(path, hwnd)
        try {
            selectFolderWin := UIA.ElementFromHandle(hwnd,, false)
            selectFolderWin.WaitElement({Type:50000, Name:locale_selectFolder, AutomationId:"1"}, timeout).Click()
        } catch {
            errorLog(TargetError("Could not find: Select Folder", -1))
            return false
        }
        if !WinWaitActive(this.windowLocale_RndrReplace A_Space this.exeTitle,, 3) && WinExist(this.windowLocale_RndrReplace A_Space this.exeTitle) {
            try WinActivate(this.windowLocale_RndrReplace A_Space this.exeTitle)
            catch {
                return false
            }
            if !WinWaitActive(this.windowLocale_RndrReplace A_Space this.exeTitle,, 3)
                return false
        }
        return true
    }

    /**
     * Sets the checkboxes in the `Render and Replace` window
     * @param {UIA.IUIAutomationElement} [UIAObj] pass in a UIA element for reuse
     * @param {UIA.IUIAutomationElement} [AdobeEl] pass back the UIA element for reuse
     * @param {unset | Integer | false} [handles=sequence framerate] determine the handles frame count. If `unset` defaults to the sequence framerate (rounded). Set to `false` to disable the checkbox.
     * @param {Boolean} [includeEffects=true] determine the state of the `Include Video Effects` checkbox. Can be `true` or `false`.
     * @returns {Boolean}
     */
    static setRnderRplcCheckBoxes(UIAObj?, &AdobeEl?, handles?, includeEffects := true) {
        incHandles := premDict.loc("$$$/Premiere/DLG/RenderAndReplaceDialog/kResInCludeHandlesString", "zdictionary_PPRO_{locale}.dat", "Include Handles:")
        incVidFX   := premDict.loc("$$$/Premiere/DLG/RenderAndReplaceDialog/kResInCludeEffectsString", "zdictionary_PPRO_{locale}.dat", "Include Video Effects")

        if !this.__checkPremRemoteFunc('properties/getSeqFrameRate') {
            errorLog(MethodError("Required PremiereRemote function missing.", -1))
            return false
        }
        if !IsSet(UIAObj) || (IsSet(UIAObj) && Type(UIAObj) != "UIA.IUIAutomationElement") {
            AdobeEl := UIA.ElementFromHandle(this.windowLocale_RndrReplace A_Space this.exeTitle,, false)
        } else {
            AdobeEl := UIAObj
        }
        try {
            handlesCheckbox := AdobeEl.FindElement({Type:50002, Name:incHandles})
            effCheckbox     := AdobeEl.FindElement({Type:50002, Name:incVidFX})
        } catch as e {
            errorLog(TargetError("Could not find: checkboxes | Locale Strings: " this.windowLocale_RndrReplace " | " incHandles " | " incVidFX, -1), e.Message)
            return false
        }
        handlesState := handlesCheckbox.ToggleState
        effState     := effCheckbox.ToggleState
        if effState != checkBool(includeEffects)
            effCheckbox.Toggle()

        switch isSet(handles) && handles != "" {
            case false:
                if handlesState = false
                    handlesCheckbox.Toggle()
                frameRate := this.__remoteUXP('properties/getSeqFrameRate')
                if !IsNumber(frameRate) {
                    errorLog(TargetError("Failed to retrieve sequence framerate", -1))
                    return false
                }
                seqFrameRate := Round(frameRate)
                handles := seqFrameRate

            case true:
                if handles < 0
                    handles := false
                if handles = false || handles = "false" || handles = "0" {
                    if handlesState != false
                        handlesCheckbox.Toggle()
                    return true
                }
                if handlesState = false {
                    handlesCheckbox.Toggle()
                }
        }
        try {
            initialValue := AdobeEl.FindElement({Type:50004, Name:"framesNumber"})
            if initialValue.Value = handles
                return true
            initialValue.select()
            findText := AdobeEl.FindElement({Type:50004, Name:"OS_EditText"})
            frames   := findText.FindElement({Type:50004, Name:"framesNumber"})
            frames.value := handles
        } catch {
            errorLog(TargetError("Could not find or interact with: frames text", -1))
            return false
        }

        return true
    }

    /**
     * This function is (for the most part) designed to be activated from a streamdeck but should still work separately. It handles going through the `render and replace` process for the selected clip(s). If the selected clip is a video it will also automate the `Render and Replace` window, including setting the desired output path. The function will not return (on success) until the clip has finished rendering.
     * @param {String/Boolean} [changeLabel] whether you wish for the selected clip to have its label colour changed. Will only change clips with a `mediatype` of `Video`
     * @param {String} [labelHotkey] the hotkey of the label colour you wish to change the selected clip to
     * @param {String} [dropPreset] the parameter that will be passed to `prem.setRnderRplcPreset()`. See that function for more detailed information.
     * @param {String} [dropSource] the parameter that will be passed to `prem.setRnderRplcPreset()`. See that function for more detailed information.
     * @param {String} [dropFormat] the parameter that will be passed to `prem.setRnderRplcPreset()`. See that function for more detailed information.
     * @param {String} [path] the parameter that will be passed to `prem.setRnderRplcPath()` and is the desired path you wish to use as the output location. (can also be set to `Next to Original Media`)
     * @param {Integer} [timout=3] how long to wait for some UIA elements in `sec`. Defaults to `3s`
     * @param {Integer | false} [handles=sequence framerate] determine the handles frame count. If `unset` defaults to the sequence framerate (rounded). Set to `false` to disable the checkbox.
     * @param {Boolean} [includeEffects=true] determine the state of the `Include Video Effects` checkbox. Can be `true` or `false`.
     * @returns {Boolean} returns boolean `false` if; premiere isn't the active window, waiting for the `Render and Replace` window timed out, the user has an audio file selected, setting the render path failed. Else returns `true`
     */
    static renderAndReplace(changeLabel, labelHotkey, dropPreset, dropSource, dropFormat, path, timeout := 3, handles?, includeEffects := true) {
        if !WinActive(this.winTitle)
            return false
        if !this.__checkPremRemoteFunc(['properties/getTrackClipType', 'properties/getTrackClipMediaType']) {
            errorLog(MethodError("Required PremiereRemote function missing", -1))
            return false
        }
        clipType      := this.__remoteUXP('properties/getTrackClipType')
        clipMediaType := this.__remoteUXP('properties/getTrackClipMediaType')
        title := WinGet.PremName()
        if title.saveCheck != false
            attempt := this.saveAndFocusTimeline()
        sleep 100
        if checkBool(changeLabel) && labelHotkey != "" && clipType = "Clip" && clipMediaType = "Video"
            SendEvent(labelHotkey)
        sleep 50
        SendEvent(ksa.prem.rndrReplce)
        sleep 100
        if !WinWait(this.windowLocale_RndrReplace A_Space this.exeTitle,, 3) {
            if (attempt ?? false) = "active" {
                SendInput(ksa.prem.rndrReplce)
                if !WinWait(this.windowLocale_RndrReplace A_Space this.exeTitle,, 3) {
                    tool.Cust("Waiting for rendering window timed out.`nLag may have caused the hotkey to be sent before Premiere was ready.")
                    errorLog(TargetError("Waiting for the Render and Replace window timed out.", -1))
                    return false
                }
            }
        }
        if clipMediaType != "Video"
            return false
        if !this.setRnderRplcPreset(dropPreset, dropSource, dropFormat, timeout,, &AdobeEl) {
            errorLog(MethodError("preset failed", -1))
            return false
        }
        if !this.setRnderRplcPath(path, timeout, AdobeEl) {
            errorLog(MethodError("path failed", -1))
            return false
        }
        if !this.setRnderRplcCheckBoxes(AdobeEl,, handles?, includeEffects) {
            errorLog(MethodError("checkboxes failed", -1))
            return false
        }
        sleep 50
        if !WinWaitActive(this.windowLocale_RndrReplace A_Space this.exeTitle,, 2) {
            try WinActivate(this.windowLocale_RndrReplace A_Space this.exeTitle)
            if !WinWaitActive(this.windowLocale_RndrReplace A_Space this.exeTitle,, 2) {
                errorLog(MethodError("render and replace couldn't activate", -1))
                return false
            }
        }
        try AdobeEl.FindElement({Type:50000, Name:this.buttLocale_OK}).Invoke()
        catch {
            errorLog(MethodError("couldn't interact with OK button", -1))
            return false
        }
        return true
    }

    /**
     * A function to activate the Project panel and select the last item in the list. Useful after you've moved an item into another bin and premiere defaults to no selection afterwards
     */
    static goToLastProjPanelItem() {
        if !WinActive(this.winTitle)
            return
        premUIA := premUIA_Values.initialise()
        if !premUIA_Values.__isUiaElementActive("projectsWindow", premUIA) {
            SendInput(ksa.prem.projectsWindow)
            sleep 50
        }
        delaySI(16, ksa.prem.findBox, "{Delete}", "{Enter}") ;// clear any text in the findbox
        sleep 50
        SendInput(ksa.prem.projItemEnd)
    }

    /**
     * Set the blend mode of the currently selected clip.
     * @param {String} [blendModeString] The name of the desired blend mode. Values include;
     *
     * `Normal`, `Dissolve`,
     * `Darken`, `Multiply`, `Color Burn`, `Linear Burn`, `Darker Color`,
     *
     * `Lighten`, `Screen`, `Color Dodge`, `Linear Dodge (Add)`, `Lighter Color`,
     *
     * `Overlay`, `Soft Light`, `Hard Light`, `Vivid Light`, `Linear Light`, `Pin Light`, `Hard Mix`,
     *
     * `Difference`, `Exclusion`, `Subtract`, `Divide`, `Hue`, `Saturation`, `Color`, `Luminosity`
     */
    static setBlendMode(blendModeString) {
        blendModeString := this.__localBlendMode(blendModeString)
        selected := this.isClipSelected()
        if !selected || selected == null
            return
        if !effCont := premUIA_Values.getLivePanel("effectControls")
            return
        try {
            blendMode := effCont.FindElement({Type:50003},, 2)
            blendMode.FindElement({Type:50007, Name:blendModeString}).Select()
        }
    }

    static __localBlendMode(name) {
        static en := ["Normal", "Dissolve", "Darken", "Multiply", "Color Burn", "Linear Burn", "Darker Color",
            "Lighten", "Screen", "Color Dodge", "Linear Dodge (Add)", "Lighter Color",
            "Overlay", "Soft Light", "Hard Light", "Vivid Light", "Linear Light", "Pin Light", "Hard Mix",
            "Difference", "Exclusion", "Subtract", "Divide", "Hue", "Saturation", "Color", "Luminosity"]
        raw := premDict.loc("$$$/MediaCore/AEFilters/Opacity/BlendModeChoicesUI", "zdictionary_PPRO_{locale}.dat")
        if raw = ""
            return name
        names := []
        for item in StrSplit(raw, "|")
            if item != "(-"
                names.Push(item)
        if names.Length != en.Length ;// list might change in a future version, don't guess
            return name
        for i, v in en
            if v = name
                return names[i]
        return name
    }

    /**
     * returns a list of all video/audio effects available in UXP
     * @returns {String}
     */
    static listAllUXPEffects() {
        t := this.__remoteUXP('custom/listAllAvailableEffects')
        t := StrReplace(t, "||", "`n")
        t := StrReplace(t, "|", "`n")
        return t
    }

    /**
     * Save effects so they can be easily pasted later. Will also save custom keyframes/values. Simply select a clip and call the function.
     * @param {Boolean} [save=true] whether you wish to save the current selected clip effects, or paste the saved effect
     * @param {Integer} [slot=1] which slot you wish to call/save from/to
     * @param {Boolean} [saveToFile=false] determines whether you wish to use `Core Functionality` or write to disk to maintain saves between reloads
     */
    static effectSlot(save := true, slot := 1, saveToFile := false) {
        ; validateTypes(["Integer", "Integer"], save, slot) ;breaks hotkeylessahk
        notifs := ['premEffectSlotFailed', 'premEffectSlotNoneSaved', 'premEffectSlotJSONFailed', 'premEffectSlotSaved', 'premEffectSlotPreSend', 'premEffectSlotFailedRead', 'premEffectSlotApplied', 'premEffectERROR']
        for v in notifs
            notifyExt.deleteIfExist(v,, 0)
        if !this.__checkPremRemoteFunc(['custom/saveEffectSlotJSON', 'custom/applyEffectSlotJSON']) {
            errorLog(MethodError("Required PremiereRemote functions missing: saveEffectSlotJSON/applyEffectSlotJSON", -1))
            return
        }
        slotsDir := ptf.rootDir "\Backups\Adobe Backups\Premiere\PremiereRemote\slots"
        if !DirExist(slotsDir)
            DirCreate(slotsDir)
        slotFile := slotsDir "\" slot
        switch checkBool(saveToFile) {
            case false:
                try slots := CLSID_Objs.load("premSlots")
                catch {
                    errorLog(MemoryError('Failed to retrieve slots object from Core Functionality.ahk', -1, slot))
                    notifyExt.showIfNotExist('premEffectSlotFailed',, "Failed to retrieve slots object from Core Functionality.ahk",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                    return
                }
                if !slots.HasProp(slot) && checkBool(save) == false {
                    errorLog(TargetError('No data saved in slot', -1, slot))
                    notifyExt.showIfNotExist('premEffectSlotNoneSaved',, "No data saved in slot",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                    return
                }
            case true:
                if checkBool(save) == false && !FileExist(slotFile) {
                    errorLog(TargetError('No data saved in slot file specified', -1, slot))
                    notifyExt.showIfNotExist('premEffectSlotNoneSaved',, "No data saved in slot file specified",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                    return
                }
        }
        switch checkBool(save) {
            case true:
                t := this.__remoteUXP('custom/saveEffectSlotJSON')
                if __checkErrors(t) == false
                    return

                try json.parse(t)
                catch {
                    errorLog(ValueError('Failed to parse JSON data', -1, slot))
                    notifyExt.showIfNotExist('premEffectSlotJSONFailed',, "Failed to parse JSON data",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                    __checkErrors(t)
                    return
                }
                switch checkBool(saveToFile) {
                    case false:
                        try slots.%slot% := t
                        catch {
                            errorLog(MemoryError('Failed to save effects to Core Func slot', -1, slot))
                            notifyExt.showIfNotExist('premEffectSlotFailedSave',, "Failed to save effects to Core Functionality slot: " slot,,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                            return
                        }
                    case true:
                        try {
                            if FileExist(slotFile)
                                FileDelete(slotFile)
                            FileAppend(t, slotFile)
                        } catch {
                            errorLog(MethodError('Failed to save effects to slot file', -1, slot))
                            notifyExt.showIfNotExist('premEffectSlotFailedSave',, "Failed to save effects to slot file: " slot "`n" slotFile,,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                            return
                        }
                }
                notifyExt.showIfNotExist('premEffectSlotSaved',, 'Effects saved to slot: ' slot, 'C:\Windows\System32\shell32.dll|icon259',,, 'dur=4 bdr=Teal iw=26 show=Fade@250 hide=Fade@250 maxW=400')
                return
            case false:
                notifyExt.showIfNotExist('premEffectSlotPreSend',, "Sending saved effects...", 'C:\Windows\System32\shell32.dll|icon134',,, 'dur=0 bdr=Teal iw=26 show=Fade@250 hide=Fade@250 maxW=400')
                switch checkBool(saveToFile) {
                    case false:
                        stringg := Base64Encode(slots.%slot%)
                        try t := this.__remoteUXP('custom/applyEffectSlotJSON',, "data=" stringg)
                        catch {
                            errorLog(MethodError('Failed to read effects slot file', -1, slot))
                            notifyExt.deleteIfExist('premEffectSlotPreSend',, 0)
                            notifyExt.showIfNotExist('premEffectSlotFailedRead',, "Failed to read effects slot file: " slot,,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                            return
                        }
                    case true:
                        try {
                            stringg := Base64Encode(FileRead(slotFile))
                            t := this.__remoteUXP('custom/applyEffectSlotJSON',, "data=" stringg)
                        } catch {
                            errorLog(MethodError('Failed to read effects slot file', -1, slot))
                            notifyExt.deleteIfExist('premEffectSlotPreSend',, 0)
                            notifyExt.showIfNotExist('premEffectSlotFailedRead',, "Failed to read effects slot file: " slot "`n" slotFile,,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                            return
                        }
                }
                notifyExt.deleteIfExist('premEffectSlotPreSend',, 0)
                if __checkErrors(t) != false
                    notifyExt.showIfNotExist('premEffectSlotApplied',, 'Effects applied from slot: ' slot, 'C:\Windows\System32\imageres.dll|icon240',,, 'dur=4 bdr=Teal iw=26 show=Fade@250 hide=Fade@250 maxW=400', true)
                return
        }
        __checkErrors(response) {
            switch {
                case (InStr(response, "ERROR: ") || InStr(response, "EvalScript error.") || InStr(response, "FAILED")):
                    notifyExt.showIfNotExist('premEffectERROR',, response,,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
                    errorLog(Error(response, -1))
                    return false
            }
            return true
        }
    }

    /**
     * Uses UIA to determine if `Trim Mode` is active
     * @param {Integer | false} [wait=false] determines whether the function will use `UIA.FindElement()` or `UIA.WaitElement()`. If the user passes an `Integer` it will use that value in `WaitElement()`. It expects a value in `ms`. Using this value will `Halt` the thread, so only use if necessary.
     */
    static isTrimModeActive(wait := false) {
        if !progMon := premUIA_Values.getLivePanel("programMonitor")
            return
        if wait = false || !IsInteger(wait) || wait < 1 {
            try transButton := progMon.FindElement({Type:50000, Name:this.menusLocale_ApplySelection, matchmode:"Substring"})
            return (IsSet(transButton) && transButton != false)
        }
        try transButton := progMon.WaitElement({Type:50000, Name:this.menusLocale_ApplySelection, matchmode:"Substring"}, wait)
        return (IsSet(transButton) && transButton != false)
    }

    /**
     * returns the current timecode that the playhead is parked. Will use either UIA or UXP to retrieve.
     * @param {Boolean} [useRemote=false] determines whether to use PremiereRemote or UIA to retrieve the information
     * @returns {String | null} a timecode formatted string; `00;00;00;00`
     */
    static getPlayheadPosition(useRemote := false) {
        switch useRemote {
            case false:
                try {
                    t := premUIA_Values.getLivePanel("timelineWindow")
                    return t.Children[1].Children[1].value
                } catch as e {
                    ;// throw
                    errorLog(e,,, true)
                    return
                }
            case true:
                if !this.__checkPremRemoteFunc('properties/getPlayheadPosTimecode') {
                    errorLog(MethodError("Required PremiereRemote function missing.", -1))
                    return null
                }
                return this.__remoteUXP('properties/getPlayheadPosTimecode')
        }
    }

    /**
     * Uses UIA to toggle between audio channels in the `Modify Clip` window. The goal is to make the `L`/`R` channels on the same index. This function is generally designed for my own workflow and is not overly siphisticated.
     * @param {Boolean} [reverse=false] whether the index will be pushed forwards or backwards
     */
    static syncClipChannels(reverse := false) {
        clipTitle := this.windowLocale_ModifyClip
        el := UIA.ElementFromHandle(clipTitle A_Space this.winTitle,, false)
        if !IsAudioChannelsTabActive(el)
            return null
        tree := el.FindFirst({Type: 50023})
        if !tree {
            errorLog(TargetError("Couldn't find the channel tree"))
            notifyExt.showIfNotExist('premModifyClipChannelTree',, "Couldn't find the channel tree",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }

        outputs := tree.Children ;// top-level items: [1] = L, [2] = R
        if outputs.Length < 2 {
            errorLog(IndexError("Only one channel can be found"))
            notifyExt.showIfNotExist('premModifyClipChannelCount',, "Only one channel can be found",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }

        lSubs := outputs[1].Children
        rSubs := outputs[2].Children
        count := lSubs.Length
        if count < 2 {
            errorLog(IndexError("Only ear can be found"))
            notifyExt.showIfNotExist('premModifyClipChannelEar',, "Only ear can be found",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }

        lIdx := GetCheckedIndex(lSubs)
        rIdx := GetCheckedIndex(rSubs)
        if !lIdx {
            errorLog(TargetError("L has nothing selected, nothing to match against"))
            notifyExt.showIfNotExist('premModifyClipLNotSelected',, "L has nothing selected, nothing to match against",,,, 'theme=Dark dur=4 bdr=Red show=Fade@250 hide=Fade@250 maxW=400')
            return false
        }

        if (lIdx != rIdx) {
            ; R doesn't match L -> set R to L's index
            SetChannel(rSubs, lIdx)
        } else {
            ;// Both match -> step both forward or back, wrapping around
            if reverse
                next := (lIdx = 1) ? count : lIdx - 1
            else
                next := (lIdx = count) ? 1 : lIdx + 1
            SetChannel(lSubs, next)
            SetChannel(rSubs, next)
        }

        el.FindFirst({Type: 50000, Name: this.buttLocale_OK}).Invoke()
        return true

        ;// ======= helpers =======

        /** Returns the 1-based index of the checked checkbox in a list of UI_SubView items (0 if none) */
        GetCheckedIndex(subViews) {
            for i, sub in subViews {
                if IsChecked(sub.FindFirst({Type: 50002}))
                    return i
            }
            return 0
        }

        /** Ensures the checkbox at `idx` is checked */
        SetChannel(subViews, idx) {
            cb := subViews[idx].FindFirst({Type: 50002})
            if !IsChecked(cb)
                cb.Toggle()
        }

        /** returns state of checkbox */
        IsChecked(cb) {
            s := cb.State
            return !(s = 0 || s = premUIA_Values.UIA_PREM_INACTIVE)
        }

        /** determines whether the audio tab is selected */
        isAudioChannelsTabActive(el) {
            try {
                tabLocale_AudioConfig := premDict.loc("$$$/Premiere/Libraries/Dialogs/ModifyClip/PresetPopupToolTip", "zdictionary_PPRO_{locale}.dat", "Choose a preset audio channel configuration.")
                preset := el.FindFirst({Name: tabLocale_AudioConfig})
                tree   := el.FindFirst({Type: 50023})
                if !preset || !tree
                    return false
                if preset.IsOffscreen || tree.IsOffscreen
                    return false
                r := tree.BoundingRectangle
                return (r.r - r.l) > 0 && (r.b - r.t) > 0
            }
            return false
        }
    }

    /**
     * returns a comma delimited string of colour label index's assigned to the given names
     * @param {String} [ignore="Red,--Narrator(Blue)"] a comma delimitted string of names you wish to return the indexes for. Must be the user's custom names if they have changed them. These can be found in the label settings within Premiere preferences.
     * @returns {Map}
     */
    static __getColourLabelIgnore(ignore := "Red,--Narrator(Blue)") {
        __getColourLabelMap() {
            labels := Mip()
            filecheck := this.__getPrefPath()
            if !filecheck {
                return labels
            }
            loadSettings := loadXML(FileRead(filecheck))
            if !loadSettings {
                return labels
            }

            loop 16 {
                t := String(A_Index-1)
                prop := loadSettings.selectSingleNode("/PremiereData/Preferences/Properties/BE.Prefs.LabelNames." t)
                labels.Set(prop.text, A_Index)
            }
            return labels
        }

        labels := __getColourLabelMap()
        str := ""
        splitStr := StrSplit(ignore, ",", A_Space)
        for v in splitStr {
            if !labels.has(v)
                continue
            str .= (str = "") ? labels[v] : "," labels[v]
        }
        return str
    }

    /**
     * Uses UIA to open the `Open Progress Dashboard` button and determine if any operations are currently running
     * @returns {null | boolean}
     */
    static isOperating() {
        if !WinExist(this.winTitle)
            return null
        if !WinActive(this.winTitle)
            switchTo.Premiere()
        progDashLocale := premDict.loc("$$$/Premiere/Handlers/Tools/UnifiedHeader/ProgressPanelButton/ToolTip", "zdictionary_PPRO_{locale}.dat", "Open Progress Dashboard")
        percentLocale := premDict.loc("$$$/Mediacore/VideoScopes/PercentSymbol", "zdictionary_PPRO_{locale}.dat", "%")
        tab := premUIA_Values.getLivePanel('homeTab')
        prog := tab.FindElement({Name: progDashLocale, type: 50000})
        prog.invoke()

        if !WinWait("OS_PopupWindow " this.exeTitle,, 5)
            return null
        flyout := UIA.ElementFromHandle("OS_PopupWindow " this.exeTitle,, false)
        try items := flyout.FindElements({Type: 50025, Name: percentLocale, matchmode: "Substring"})
        prog.invoke()
        return (IsSet(items) && Type(items) = "Array" ? (items.length > 0) : null)
    }

    /**
     * Determines if Premiere exists and a Project is open. Can optionally require Premiere to be the active window
     * @param {Array} [additionalIgnore=[]] An array of winTitle's to also check if they exist. `mustBeActive` must be set to `true` for this parameter to do anything
     * @param {Boolean} [mustBeActive=false] Determines if Premiere must be active to return a `true` value. Defaults to `false`
     * @returns {Boolean}
     */
    static existsAndActive(additionalIgnore := [], mustBeActive := false) {
        ;// checking for save dialogue box
        dialogueClass := this.__checkDialogueClass()
        busyWindows   := this.__busyWindows()
        if !dialogueClass || busyWindows
            return false

        ;// getting window title/information
        premActive := WinActive(this.winTitle)
        if premActive && mustBeActive {
            for v in additionalIgnore {
                if WinExist(v)
                    return false
            }
        }
        premWindow   := WinGet.PremName()
        checkType    := (Type(premWindow) != "Object")
        checkTitle   := isObjHasProp(premWindow, "winTitle", false) && isObjHasProp(premWindow, "titleCheck", null) && isObjHasProp(premWindow, "saveCheck", null)
        if (mustBeActive && !premActive) || !premWindow || checkType || !checkTitle {
            errorLog(UnsetError("Unable to determine the title of the Premiere Pro window"), "The user may not have the correct year set within the settings", 1)
            return false
        }
        return premWindow
    }

    /**
     * Moves the playhead to the cursors position, then selects all clips at that position regardless of track targeting.
     * @param {Boolean} [incAudio=true] whether to include audio tracks in your selection
     * @param {Boolean} [incVideo=true] whether to include video tracks in your selection
     */
    static selectAllClipsAtCursor(incAudio := true, incVideo := true) {
        if !ogKeys := keys.allWait() {
            errorLog("Failed to determine the hotkey", -1)
            return
        }
        blocker := block_ext()
        blocker.On()

        activeExists := this.existsAndActive(["ahk_class PLUGPLUG_UI_NATIVE_WINDOW_CLASS_NAME"], true)
        coord.s()
        origMouse   := obj.MousePos()
        checkCoords := this.__checkCoords(origMouse)
        if !activeExists || (activeExists && CaretGetPos(&x, &y)) || (activeExists && !checkCoords) {
            SendInput("{" ogKeys[ogKeys.length] "}")
            blocker.Off()
            errorLog(Error("cursor isn't within the timeline", -1))
            return
        }
        if !this.__checkPremRemoteFunc(["custom/getPlayheadPosTicks", "custom/setPlayheadPosTicks", "custom/selectAllClipsAtPlayhead"]) {
            blocker.Off()
            errorLog(MethodError("Cannot determine PremiereRemote function", -1))
            return
        }
        timelineActive := premUIA_Values.__isPremPanelActive('timelineWindow')
        if !timelineActive || timelineActive == null {
            blocker.Off()
            errorLog(Error("timeline panel isn't active"))
            return
        }
        currentMousePos := obj.MousePos()
        this.__getlayerMid(, &midTop, &midBot)

        t := this.__remoteUXP('custom/getPlayheadPosTicks')
        if t = null {
            blocker.Off()
            errorLog(MethodError("Failed to retrieve playhead tick position", -1))
            return
        }
        __getOffset(cursPos) {
            origPos := this.searchPlayhead({x1: this.timelineXValue, y1: cursPos.y, x2: this.timelineXControl, y2: cursPos.y})
            return (origPos = false  ? null : Abs(origPos.x-cursPos.x))
        }
        origOffset := __getOffset(currentMousePos)
        if currentMousePos.y > midTop && currentMousePos.y < midBot
            MouseMove(currentMousePos.x, midTop-1, 0)
        if origOffset != null && origOffset < 10
            getOrigPlayhead := this.getPlayheadPosition(false)
        SendInput(KSA.prem.playheadtoCursor)
        startTick := A_TickCount
        loop {
            if A_TickCount-startTick >= 1500 {
                if origOffset != null {
                    newOffset := __getOffset(currentMousePos)
                    if newOffset != null && newOffset != origOffset
                        break
                }
                blocker.Off()
                errorLog(TimeoutError("Waiting for the playhead to move failed"))
                return
            }
            if IsSet(getOrigPlayhead) {
                newPlayhead := this.getPlayheadPosition(false)
                if newPlayhead != getOrigPlayhead
                    break
            }
            pix := this.__getPixelRegion(this.playhead, currentMousePos.x-1, currentMousePos.y, currentMousePos.x+1, currentMousePos.y,, activeExists.wintitle)
            if pix.found = true
                break
            continue
        }
        this.__remoteUXP('custom/selectAllClipsAtPlayhead', true, "restoreTicks=" t, "includeVideo=" (incVideo=true ? "true" : "false"), "includeAudio=" (incAudio=true ? "true" : "false"), "skipLocked=true")
        blocker.Off()
    }

    __Delete() {
        try this.cepIcon.destroy()
        try this.uxpIcon.destroy()
        try SetTimer(this.__checkRemote.Bind(this), 0)
        try SetTimer(this.__checkRemoteUXP.Bind(this), 0)
		try WinEvent.Stop('Exist', this.windowLocale_SaveProj A_Space this.exeTitle)
        try WinEvent.Stop('Close', this.windowLocale_SaveProj A_Space this.exeTitle)
        try WinEvent.Stop("Show", this.exeTitle " Clip Fx Editor")
        try WinEvent.Stop("Close", this.exeTitle " Clip Fx Editor")
        try WinEvent.Stop("Close", this.exeTitle)
	}

    ;//! *** ===============================================

    class Excalibur {

        static __isInstalled() {
            return DirExist(A_AppData "\Adobe\CEP\extensions\knights_of_the_editing_table.excalibur")
        }

        lockNumpadKeys := Mip("Space", ",", "Numpad0", ",", "NumpadSub", "{BackSpace}")
        /**
         * Sets or resets some numpad functionality for `lockTracks()`
         */
        __lockNumpadKeys(set_reset := "set", which := "") {
            switch set_reset, "Off" {
                case "set":
                    __set(sendHotkey, *) => SendInput(sendHotkey)
                    for k, v in this.lockNumpadKeys {
                        Hotkey(k, __set.Bind(v), "On")
                    }
                case "reset":
                    for k2, v2 in this.lockNumpadKeys {
                        try {
                            Hotkey(k2, k2)
                        } catch {
                            try Hotkey(k2, "Off")
                        }
                    }
                    try {
                        Hotkey("NumpadDiv", "NumpadDiv")
                    } catch {
                        try Hotkey("NumpadDiv", "Off")
                    }
            }
        }

        /**
         * This function allows the user to select a range of tracks to toggle instead of needing to type them one by one. It will either wait for two numbers to be input or for <kbd>NumpadEnter</kbd> to be pressed.
         */
        __divHotkey(*) {
            __finish() {
                errorLog(Error("Input value is not a number."),, true)
                tool.Wait()
            }
            tool.Cust("Type first number then press NumpadEnter", 3.0)
            ih := InputHook("L2", "{NumpadEnter}")
            ih.Start()
            ih.Wait()
            firstNum := ih.Input
            if !IsInteger(firstNum) {
                __finish()
                ExitApp()
            }

            tool.Cust("Type second number then press NumpadEnter", 3.0)
            ih2 := InputHook("L2", "{NumpadEnter}")
            ih2.Start()
            ih2.Wait()
            secondNum := ih2.input
            if !IsInteger(secondNum) {
                __finish()
                ExitApp()
            }

            startingVal := Min(firstNum, secondNum)
            arr := [startingVal]
            loop (Max(firstNum, secondNum)-Min(firstNum, secondNum)) {
                arr.Push(++startingVal)
            }
            for v in arr
                SendInput(v ",")
            SendInput("{Enter}")
        }

        /**
         * #### This function requires the premiere plugin `Excalibur` to be installed and for `KSA.excalibur.LockVid/KSA.excalibur.LockAud` to be correctly set.
         * Quickly and easily lock/unlock multiple audio/video tracks
         * @param {String} which determines which track you wish to adjust. Must be either `"video"` or `"audio"`
         */
        static lockTracks(which := "Video") {
            switch which, "Off" {
                case "audio": SendInput(KSA.excalibur.LockAud)
                case "video": SendInput(KSA.excalibur.LockVid)
                default: return
            }
            if !WinWait("Lock " StrTitle(which) " Tracks",, 3)
                return
            sleep 200
            SendInput("{Down}")
            this().__lockNumpadKeys("set", which)
            Hotkey("NumpadDiv", this().__divHotkey, "On")
        }
    }
}

class premDict extends AdobeDict {
    ;// ====== `AdobeDict` configuration ======
    static __app := "prem"

    ;// ====== `AdobeDict` hooks ======
    static __getDictDir()         => ptf.ProgFi "\Adobe\Adobe Premiere Pro " SubStr(A_YYYY, 1, 2) SubStr(prem.currentSetVer, 1, 2) "\Dictionaries\"
    static __getWinTitle()        => prem.winTitle
    static __getInstalledLocale() => prem.__getPremLocale()
    static __getActiveLocale()    => prem.__remoteUXP('properties/getLocale')
}

class premPluginDict_Universe extends PluginDict {
    static __host := premDict
    static exists() => (DirExist(this.__getPluginDir()))
    static __getPluginDir() =>  "C:\ProgramData\Maxon\Universe\translations\ccui"
}

class PremHotkeys {
    /**
     * Resets an array of keys to their original `Hotkey` functions
     * @param {Array} keyArr an array of keynames
     */
    static __HotkeyReset(keyArr) {
        for k in keyArr {
            try {
                Hotkey(k, k)
            } catch {
                try {
                    Hotkey(k, "Off")
                }
            }
        }
    }

    /**
     * Sets an array of keys to the passed in function
     * @param {Array} arr an array of keynames
     * @param {FuncObj} func a passed in function that all keynames will be passed into
     * @param {String} options allows the user to pass addition `Hotkey` options. This parameter can be omitted
     */
    static __HotkeySet(arr, func, options := "") {
        try {
            for v in arr {
                Hotkey(v, func.Bind(v), "On " options)
            }
        }
    }

    /**
     * Function for `prem.thumbScroll()` sets hotkeys on <kbd>Shift</kbd> & <kbd>Ctrl</kbd> to speed up/slow down the cursor moving
     * @param {Array} arr all keys you wish to assign a function
     */
    static __HotkeySetThumbScroll(arr) {
        this.__HotkeySet(arr, __set)

        /**
         * A function to define what each hotkey passed will do
         * @param {String} which the keyname
         */
        __set(which, *) {
            switch which {
                case "Shift":  prem.scrollSpeed += 5
                case "Ctrl":
                if prem.scrollSpeed <= 5 {
                    prem.scrollSpeed := 1
                    return
                }
                prem.scrollSpeed -= 5
            }
        }
    }
}